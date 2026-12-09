-- Guild bank contents. A member at the vault reads each tab they may view, and the bank's gold,
-- and shares them as the "bank" dataset. A member's record holds only the tabs and gold they
-- scanned themselves and that no other member holds a fresher scan of. Every client shows, per
-- tab, the freshest scan among the records it holds. Pure codec and queries here; Bank.New(env)
-- is the client, and Core.lua wires the game reads. The file moves, splits, withdraws, deposits,
-- buys and changes nothing (source-scanned in scripts/addon-test.mjs).
--
-- Bank.New(env) env (WoW wiring in Core.lua, fakes in tests/bank-contents.lua):
--   me, db (saved store), now() -> server seconds, refresh() -> sync.OwnRefresh("bank") (bool)
--   records() -> the bank dataset's records, dropRecords() -> clears them
--   shareOn() -> bool, inCombat() -> bool, isLocked() -> bool, after(s, fn)
--   inGuild() -> bool, guild() -> name | nil
--   numTabs() -> n | nil, currentTab() -> n | nil, tabInfo(tab) -> name, icon, viewable (boolean)
--   slotLink(tab, slot) -> link | nil, slotCount(tab, slot) -> n | nil
--   money() -> copper | nil, query(tab)   (query asks the client to load that tab's contents)
-- Queries take records (owner -> { data = { blob }, rev, at }) and a ctx of
--   { me, now, itemName(id) -> string, itemInfo(id) -> { name, quality, class, subclass, usable } | nil }
-- Only item IDs and link fields travel; names are resolved on the viewer's client.
local addonName, ns = ...

local B = {}
ns.Bank = B

B.VERSION = 1
B.MAX_TABS = 8
B.SLOTS = 98                  -- MAX_GUILDBANK_SLOTS_PER_TAB (installed ItemEra Filters_GuildBank.lua:10)
B.MAX_ID = 1073741823         -- 2^30 - 1: six base-32 digits
B.MAX_COUNT = 1000000
B.MAX_SUFFIX = 2147483647
B.MAX_ZIGZAG = 4294967295       -- zigzag of a suffix in [-MAX_SUFFIX, MAX_SUFFIX]
B.MAX_GOLD = 9007199254740991 -- 2^53 - 1, exact in a Lua double
B.MAX_TIME = 34359738367      -- 2^35 - 1: seven base-32 digits
B.MAX_NAME = 24
B.MAX_BYTES = 7000
B.FUTURE_TOLERANCE = 300      -- seconds a scan time may lead the local clock
B.STALE_AFTER = 259200        -- 72 hours without a changed scan
B.QUERY_GAP = 2               -- seconds between tab query calls, so they never burst
B.QUIET = 60                  -- seconds without a change before a mid-session share

-- Base-32 digits: 0-31 end a number, 32-63 continue it. Same alphabet as Professions.lua.
local ALPHABET = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ-_"
local VALUE = {}
for i = 1, #ALPHABET do VALUE[ALPHABET:sub(i, i)] = i - 1 end
local MAX_DIGITS = 12

local function encodeNumber(n, out)
  local digits = {}
  repeat
    digits[#digits + 1] = n % 32
    n = math.floor(n / 32)
  until n == 0
  for i = #digits, 1, -1 do
    local v = digits[i] + (i > 1 and 32 or 0)
    out[#out + 1] = ALPHABET:sub(v + 1, v + 1)
  end
end

-- Returns the number and the next position, or nil where the input ends or breaks off.
local function readNumber(blob, pos)
  local acc, count = 0, 0
  while true do
    local v = VALUE[blob:sub(pos, pos)]
    if v == nil then return nil end
    count = count + 1
    if count > MAX_DIGITS then return nil end
    acc = acc * 32 + v % 32
    pos = pos + 1
    if v < 32 then return acc, pos end
  end
end

-- Tab names are plain letters, digits, space, apostrophe, hyphen and period. Anything else is
-- dropped, and the name is cut to MAX_NAME. Names are sent raw behind a length digit.
local function cleanName(s)
  if type(s) ~= "string" then return "" end
  local kept = s:gsub("[^A-Za-z0-9 '%-%.]", "")
  return kept:sub(1, B.MAX_NAME)
end

local function zigzag(n)
  if n >= 0 then return n * 2 end
  return -n * 2 - 1
end

local function unzigzag(z)
  if z % 2 == 0 then return z / 2 end
  return -(z + 1) / 2
end

-- Slot tokens: item ID (0 = empty). Then count*2 + extra, where extra = 1 means the link has an
-- enchant, gems or a suffix: enchant, four gems and the zigzag suffix follow. Items are read
-- from the link fields item:ID:enchant:gem1:gem2:gem3:gem4:suffix.
local NO_GEMS = {}
local function hasExtras(e)
  if (e.enchant or 0) ~= 0 or (e.suffix or 0) ~= 0 then return true end
  for i = 1, 4 do
    if ((e.gems or NO_GEMS)[i] or 0) ~= 0 then return true end
  end
  return false
end

local function writeSlots(out, slots)
  for s = 1, B.SLOTS do
    local e = slots and slots[s]
    if not e then
      encodeNumber(0, out)
    else
      local extra = hasExtras(e)
      encodeNumber(e.id, out)
      encodeNumber(e.count * 2 + (extra and 1 or 0), out)
      if extra then
        encodeNumber(e.enchant or 0, out)
        for i = 1, 4 do encodeNumber((e.gems or NO_GEMS)[i] or 0, out) end
        encodeNumber(zigzag(e.suffix or 0), out)
      end
    end
  end
end

local function slotsKey(slots)
  local out = {}
  writeSlots(out, slots)
  return table.concat(out)
end

-- snap: { gold = { copper, at } | nil, tabs = { { index, visible, at, name, icon, slots } } }
local function writeBlob(snap)
  local out = {}
  encodeNumber(B.VERSION, out)
  local gold = snap.gold
  if gold and gold.at > 0 then
    encodeNumber(gold.at, out)
    encodeNumber(gold.copper, out)
  else
    encodeNumber(0, out)
  end
  encodeNumber(#snap.tabs, out)
  for _, t in ipairs(snap.tabs) do
    encodeNumber(t.index, out)
    encodeNumber(t.at, out)
    encodeNumber(t.visible and 1 or 0, out)
    local name = cleanName(t.name)
    encodeNumber(#name, out)
    if #name > 0 then out[#out + 1] = name end
    encodeNumber(t.icon or 0, out)
    if t.visible then writeSlots(out, t.slots) end
  end
  return table.concat(out)
end

-- Sorted, valid tabs only. Returns the blob text.
function B.EncodeBlob(snap)
  local tabs = {}
  for _, t in ipairs(snap and snap.tabs or {}) do
    if math.floor(t.index) == t.index and t.index >= 1 and t.index <= B.MAX_TABS then tabs[#tabs + 1] = t end
  end
  table.sort(tabs, function(a, b) return a.index < b.index end)
  return writeBlob({ gold = snap and snap.gold, tabs = tabs })
end

B.EMPTY = B.EncodeBlob({ tabs = {} })

-- Returns { gold, tabs } or nil. Malformed, truncated, oversized, trailing or future-dated input
-- returns nil and never a partial snapshot. now (optional) bounds scan times.
function B.DecodeBlob(blob, now)
  if type(blob) ~= "string" or blob == "" or #blob > B.MAX_BYTES then return nil end
  local ok, result = pcall(function()
    local pos = 1
    local function num(max)
      local v
      v, pos = readNumber(blob, pos)
      if v == nil or v > max then error("bad", 0) end
      return v
    end
    local function when()
      local t = num(B.MAX_TIME)
      if now and t > now + B.FUTURE_TOLERANCE then error("future", 0) end
      return t
    end
    if num(B.VERSION) ~= B.VERSION then error("version", 0) end
    local snap = { tabs = {} }
    local goldAt = when()
    if goldAt > 0 then snap.gold = { copper = num(B.MAX_GOLD), at = goldAt } end
    local count = num(B.MAX_TABS)
    local seen = {}
    for _ = 1, count do
      local index = num(B.MAX_TABS)
      if index < 1 or seen[index] then error("index", 0) end
      seen[index] = true
      local t = { index = index, at = when() }
      if t.at < 1 then error("time", 0) end
      local visible = num(1)
      t.visible = visible == 1
      local len = num(B.MAX_NAME)
      local name = blob:sub(pos, pos + len - 1)
      if #name ~= len or name:find("[^A-Za-z0-9 '%-%.]") then error("name", 0) end
      pos = pos + len
      t.name = name
      t.icon = num(B.MAX_ID)
      if t.visible then
        t.slots = {}
        for s = 1, B.SLOTS do
          local id = num(B.MAX_ID)
          if id > 0 then
            local cc = num(B.MAX_COUNT * 2 + 1)
            local e = { id = id, count = math.floor(cc / 2) }
            if e.count < 1 then error("count", 0) end
            if cc % 2 == 1 then
              e.enchant = num(B.MAX_ID)
              e.gems = {}
              for i = 1, 4 do e.gems[i] = num(B.MAX_ID) end
              e.suffix = unzigzag(num(B.MAX_ZIGZAG))
            end
            t.slots[s] = e
          end
        end
      end
      snap.tabs[#snap.tabs + 1] = t
    end
    if pos ~= #blob + 1 then error("trailing", 0) end
    return snap
  end)
  if ok then return result end
  return nil
end

local function named(tab)
  return type(tab.name) == "string" and tab.name:find("%S") ~= nil
    and not ((tab.icon or 0) == 0 and tab.name:match("^Tab %d+$"))
end

local function stocked(tab)
  return type(tab.slots) == "table" and next(tab.slots) ~= nil
end

local function usable(snap)
  if type(snap) ~= "table" then return false end
  if type(snap.gold) == "table" and (tonumber(snap.gold.copper) or 0) > 0 then return true end
  for _, tab in pairs(type(snap.tabs) == "table" and snap.tabs or {}) do
    if type(tab) == "table" and (named(tab) or stocked(tab)) then return true end
  end
  return false
end

local function recordScan(record, now)
  local data = type(record) == "table" and record.data
  local snap = type(data) == "table" and B.DecodeBlob(data.blob, now)
  if usable(snap) then return snap end
end

function B.AcceptRecord(incoming, sender)
  local data = incoming.data
  -- Turning off sharing withdraws the sender's contribution explicitly.
  if data.blob == B.EMPTY and data.withdrawn == true then return incoming.owner == sender end
  local snap = recordScan(incoming)
  if not snap then return false end
  for _, tab in ipairs(snap.tabs) do
    if not named(tab) then return false end
  end
  return true
end

-- Repair from saved copies for this guild only. A peer's scan keeps its owner.
function B.Recover(db, loaded, guild, me, identity, now)
  local cache, records = db.bank, db.datasets.bank or {}
  db.datasets.bank = records
  local function putOwn(blob)
    local held = records[me]
    records[me] = { data = { blob = blob }, rev = ((held and tonumber(held.rev)) or 0) + 1, at = now }
  end
  local function restore(source)
    if type(source) ~= "table" then return end
    local localBank = source.bank
    local datasets = source.datasets
    local copies = type(datasets) == "table" and datasets.bank
    if type(copies) == "table" then
      copies = ns.Stores.Copy(copies)
      ns.Identity.Rekey(copies, identity, true)
      for owner, record in pairs(copies) do
        local held = records[owner]
        local data = type(held) == "table" and held.data
        if recordScan(record, now) and not recordScan(held, now)
           and not (type(data) == "table" and data.blob == B.EMPTY and data.withdrawn == true) then
          if owner == me and held then putOwn(record.data.blob) else records[owner] = record end
        end
      end
    end
    if not usable(cache) and usable(localBank) then
      cache.tabs, cache.gold = ns.Stores.Copy(localBank.tabs or {}), ns.Stores.Copy(localBank.gold)
    end
  end
  if type(loaded) == "table" then
    local bankGuild = type(loaded.bank) == "table" and loaded.bank.guild
    if bankGuild == guild or not bankGuild and loaded.activeGuild == guild then restore(loaded) end
    local legacy = db.legacyStores
    if legacy and type(legacy.bank) == "table" and legacy.bank.guild == guild then restore(legacy) end
  end
  local own = recordScan(records[me], now)
  if usable(cache) then
    local held = records[me]
    local data = type(held) == "table" and held.data
    if held and not own and db.ui.shareBankScans ~= false
       and not (type(data) == "table" and data.blob == B.EMPTY and data.withdrawn == true) then
      local tabs = {}
      for index, tab in pairs(cache.tabs) do
        if named(tab) or stocked(tab) then
          local copy = ns.Stores.Copy(tab)
          copy.index = index
          tabs[#tabs + 1] = copy
        end
      end
      putOwn(B.EncodeBlob({ tabs = tabs, gold = cache.gold }))
    end
  elseif own then
    cache.tabs, cache.gold = {}, own.gold
    for _, tab in ipairs(own.tabs) do
      tab.key = tab.visible and slotsKey(tab.slots) or ""
      cache.tabs[tab.index] = tab
    end
  end
end

-- Freshness: a visible scan beats a not-visible one; then the later scan time; then the smaller
-- name. Every client applies the same order, so one tab has one winner everywhere.
local function better(a, b)
  if a.visible ~= b.visible then return a.visible end
  if a.at ~= b.at then return a.at > b.at end
  return a.owner < b.owner
end

local function isStale(at, now)
  return now - at > B.STALE_AFTER
end

-- Client ---------------------------------------------------------------------------------

function B.New(env)
  local C = {}
  local db = env.db
  local cache
  local session = nil
  local armed = 0
  local status = { slots = {}, money = false }
  function C.Status() return status end
  local function notify() if env.changed then env.changed() end end

  local function shared() return env.shareOn() == true end
  local function blocked() return env.inCombat() == true or env.isLocked() == true or env.isOpen and not env.isOpen() end
  local function currentGuild()
    if not env.inGuild() then return "" end
    return env.guild()
  end

  -- Core supplies one confirmed partition. An unavailable or different guild cannot rebind it.
  local function bind(name)
    if not name or name==""or db.bank and db.bank.guild and db.bank.guild~=name then return false end
    db.bank=db.bank or {guild=name,tabs={}}
    db.bank.guild=name
    cache = db.bank
    cache.tabs = cache.tabs or {}
    return true
  end

  db.bank = db.bank or { tabs = {} }
  cache = db.bank
  cache.tabs = cache.tabs or {}
  local initial = currentGuild()
  if initial then bind(initial) end

  -- The shared snapshot: this member's own scans that no other member's record beats.
  local function others(recs)
    local out = {}
    for owner, record in pairs(recs or {}) do
      if owner ~= env.me then
        local snap = recordScan(record, env.now())
        if snap then out[#out + 1] = { owner = owner, snap = snap } end
      end
    end
    return out
  end

  function C.Own()
    if not shared() then return { blob = B.EMPTY, withdrawn = true } end
    if not usable(cache) then return { blob = B.EMPTY } end
    local rest = others(env.records())
    local tabs = {}
    for index, t in pairs(cache.tabs) do
      local mine = { visible = t.visible, at = t.at, owner = env.me }
      local beaten = false
      for _, o in ipairs(rest) do
        for _, ot in ipairs(o.snap.tabs) do
          if ot.index == index and named(ot) and better({ visible = ot.visible, at = ot.at, owner = o.owner }, mine) then beaten = true end
        end
      end
      if not beaten and (named(t) or stocked(t)) then
        tabs[#tabs + 1] = { index = index, visible = t.visible, at = t.at, name = t.name, icon = t.icon, slots = t.slots }
      end
    end
    local gold
    if cache.gold then
      local mine = { visible = true, at = cache.gold.at, owner = env.me }
      local beaten = false
      for _, o in ipairs(rest) do
        if o.snap.gold and better({ visible = true, at = o.snap.gold.at, owner = o.owner }, mine) then beaten = true end
      end
      if not beaten then gold = cache.gold end
    end
    if gold and gold.copper == 0 and #tabs == 0 then
      -- A gold-only zero is indistinguishable from the old early-open read.
      for index = 1, B.MAX_TABS do
        local tab = cache.tabs[index]
        if tab and named(tab) then
          tabs[1] = { index = index, visible = tab.visible, at = tab.at, name = tab.name, icon = tab.icon, slots = tab.slots }
          break
        end
      end
    end
    return { blob = B.EncodeBlob({ gold = gold, tabs = tabs }) }
  end

  -- Records as a viewer sees them, with this member's live scans in place of the shared copy.
  function C.Merged(recs)
    local out = {}
    for k, v in pairs(recs or {}) do out[k] = v end
    out[env.me] = { data = C.Own(), rev = 0, at = env.now() }
    return out
  end

  local function commit() return env.refresh() end

  local function quiet()
    armed = armed + 1
    local mine = armed
    env.after(B.QUIET, function()
      if mine == armed then commit() end
    end)
  end

  -- Reads -------------------------------------------------------------------------------

  local function readSlot(tab, slot)
    local link = env.slotLink(tab, slot)
    if type(link) ~= "string" then return nil end
    local body = link:match("item:([%-%d:]+)")
    if not body then return nil end
    local f = {}
    for piece in (body .. ":"):gmatch("([^:]*):") do f[#f + 1] = tonumber(piece) or 0 end
    local id = f[1]
    if not id or id < 1 or id > B.MAX_ID or id ~= math.floor(id) then return nil end
    local count = env.slotCount(tab, slot)
    if type(count) ~= "number" or count < 1 or count > B.MAX_COUNT then count = 1 end
    local e = { id = id, count = math.floor(count) }
    local enchant, g1, g2, g3, g4, suffix = f[2] or 0, f[3] or 0, f[4] or 0, f[5] or 0, f[6] or 0, f[7] or 0
    if enchant < 0 or enchant > B.MAX_ID or suffix > B.MAX_SUFFIX or suffix < -B.MAX_SUFFIX then return nil end
    for _, g in ipairs({ g1, g2, g3, g4 }) do
      if g < 0 or g > B.MAX_ID then return nil end
    end
    if enchant ~= 0 or suffix ~= 0 or g1 ~= 0 or g2 ~= 0 or g3 ~= 0 or g4 ~= 0 then
      e.enchant = enchant
      e.gems = { g1, g2, g3, g4 }
      e.suffix = suffix
    end
    return e
  end

  local function tabInfo(index)
    local name, icon, visible = env.tabInfo(index)
    if type(name) ~= "string" or not name:find("%S") or type(visible) ~= "boolean" then return nil end
    local iconId = type(icon) == "number" and icon >= 0 and icon <= B.MAX_ID and math.floor(icon) or 0
    local text = cleanName(name)
    -- The wire codec only carries ASCII tab names.
    if not text:find("%S") then text = "Tab " .. index end
    local tab = { name = text, icon = iconId, visible = visible }
    if not named(tab) or (visible and iconId == 0) then return nil end
    return tab
  end

  local function readTab(tab)
    local slots = {}
    for slot = 1, B.SLOTS do slots[slot] = readSlot(tab, slot) end
    return slots
  end

  -- Only one tab query is outstanding. The slot event has no documented tab
  -- identity on Forever, so it completes that query before another is sent.
  local function queryNext(scan)
    if scan.querying or scan.cooldown then return end
    for index, tab in ipairs(scan.info) do
      if tab.visible and not scan.slots[index] then
        scan.querying = index
        env.after(0, function()
          if session ~= scan or blocked() or not shared() then return end
          status.text = "Reading tab " .. index .. " of " .. #scan.info .. "…"
          scan.sent = true
          scan.cooldown = true
          env.query(index)
          notify()
          env.after(B.QUERY_GAP, function()
            if session ~= scan then return end
            scan.cooldown = false
            if not blocked() and shared() then queryNext(scan) end
          end)
        end)
        return
      end
    end
  end

  local function store(scan)
    for index, info in ipairs(scan.info) do
      if info.visible and not scan.slots[index] then return false end
    end
    local copper = env.money()
    if type(copper) ~= "number" or copper < 0 or copper > B.MAX_GOLD or copper ~= math.floor(copper)
       or (copper == 0 and not scan.moneyEvent) then return false end

    local tabs, items, count = {}, {}, 0
    for index, info in ipairs(scan.info) do
      local result = scan.slots[index]
      local slots = result and result.slots
      if info.visible then
        count = count + 1
        for _, item in pairs(slots) do items[item.id] = true end
      end
      local key = slots and slotsKey(slots) or ""
      local prev = cache.tabs[index]
      if prev and prev.visible == info.visible and prev.key == key and prev.name == info.name and prev.icon == info.icon then
        tabs[index] = prev
      else
        tabs[index] = { visible = info.visible, at = result and result.at or env.now(), name = info.name, icon = info.icon, key = key, slots = slots }
      end
    end
    local changed = not cache.gold or cache.gold.copper ~= copper
    for index, tab in pairs(tabs) do if cache.tabs[index] ~= tab then changed = true end end
    for index, tab in pairs(cache.tabs) do if index > #scan.info then tabs[index] = tab end end
    if changed then
      cache.tabs = tabs
      if not cache.gold or cache.gold.copper ~= copper then cache.gold = { copper = copper, at = env.now() } end
      scan.changed = true
      quiet()
    end
    local distinct = 0
    for _ in pairs(items) do distinct = distinct + 1 end
    status.money, status.copper = true, copper
    if count > 0 then
      status.at = env.now()
      status.text = "Scanned just now · " .. count .. (count == 1 and " tab · " or " tabs · ")
        .. distinct .. (distinct == 1 and " item" or " items")
      status.done, status.result = true, status.text
    end
    return changed
  end

  function C.Open()
    status = { slots = {}, money = false, at = status.at, started = env.now(), result = status.result, text = "Reading the guild bank…" }
    if not shared() or blocked() then
      status.text = not shared() and "Bank scan sharing is off." or "The bank scan is waiting for combat to end."
      notify();return false
    end
    C.GuildChanged()
    session = { info = {}, slots = {}, changed = session and session.changed }
    C.Loaded()
    return true
  end

  function C.Loaded(event)
    if not session or not shared() or blocked() then return false end
    local scan = session
    if event == "GUILDBANK_UPDATE_MONEY" then scan.moneyEvent = true end
    local n = math.min(env.numTabs() or 0, B.MAX_TABS)
    local function reset(info)
      session = { info = info, slots = {}, moneyEvent = scan.moneyEvent, changed = scan.changed }
      status.slots, status.money, status.done = {}, false, nil
      return session
    end
    local info, visible = {}, false
    for index = 1, n do
      info[index] = tabInfo(index)
      if not info[index] then
        if #scan.info > 0 then reset({}) end
        return false
      end
      visible = visible or info[index].visible
    end
    if n == 0 then
      if #scan.info > 0 then reset({}) end
      return false
    end

    -- Metadata can change while the bank is loading. Discard the staged slots
    -- and any scheduled callbacks when they describe a different set of tabs.
    local same = #scan.info == n
    for index, tab in ipairs(info) do
      local prior = scan.info[index]
      if not prior or tab.name ~= prior.name or tab.icon ~= prior.icon or tab.visible ~= prior.visible then same = false end
    end
    if not same then
      scan = reset(info)
    end
    if event == "GUILDBANKBAGSLOTS_CHANGED" and same then
      local index = scan.querying or status.done and env.currentTab()
      if index and (scan.sent or status.done) and info[index] and info[index].visible then
        scan.slots[index] = { slots = readTab(index), at = env.now() }
        status.slots[index] = B.SLOTS
        scan.querying, scan.sent = nil, nil
      end
    end
    if not visible then status.text = "No tabs are visible to your rank." end
    queryNext(scan)
    local changed = store(scan)
    notify()
    return changed
  end

  -- Session close shares the record once, at once.
  function C.Close()
    if session == nil then return false end
    local changed = session.changed
    session = nil
    if not status.done then status.result="Closed before the bank scan finished." end
    armed = armed + 1
    return changed and commit() or false
  end

  -- Records changed (a member joined, left or shared): the own record drops or restores tabs.
  function C.Changed()
    if not usable(cache) then return false end
    return commit()
  end

  -- Core selects a confirmed partition. A mismatch never changes this store.
  function C.GuildChanged()
    local name = currentGuild()
    if name == nil or (db.bank and db.bank.guild == name) then return false end
    if not bind(name)then return false end
    session = nil
    if usable(cache) then commit() end
    return true
  end

  function C.SettingChanged()
    if not shared() or usable(cache) then commit() end
    if env.isOpen and env.isOpen() and shared() and not blocked() then C.Open() end
    return shared()
  end

  return C
end

-- Queries -----------------------------------------------------------------------------------

local function withDefaults(ctx)
  ctx = ctx or {}
  return {
    me = ctx.me,
    now = ctx.now or 0,
    itemName = ctx.itemName or function(id) return "Item #" .. id end,
    itemInfo = ctx.itemInfo or function() return nil end,
  }
end

local function collect(records, now)
  local views = {}
  for owner, record in pairs(records or {}) do
    local snap = recordScan(record, now)
    if snap then views[#views + 1] = { owner = owner, snap = snap } end
  end
  table.sort(views, function(a, b) return a.owner:lower() < b.owner:lower() end)
  return views
end

-- The winning entry per tab index.
local function bestTabs(views)
  local best = {}
  for _, v in ipairs(views) do
    for _, t in ipairs(v.snap.tabs) do
      local cand = { owner = v.owner, index = t.index, visible = t.visible, at = t.at, name = t.name, icon = t.icon, slots = t.slots }
      local cur = best[t.index]
      if named(t) or stocked(t) then
        if not cur or (named(t) and not named(cur)) or (named(t) == named(cur) and better(cand, cur)) then
          best[t.index] = cand
        end
      end
    end
  end
  return best
end

local function bestGold(views)
  local best
  for _, v in ipairs(views) do
    if v.snap.gold then
      local cand = { owner = v.owner, visible = true, at = v.snap.gold.at, copper = v.snap.gold.copper }
      if not best or better(cand, best) then best = cand end
    end
  end
  return best
end

-- Tabs: name, icon, slot use, scanner and scan age. A tab no scanner could view is visible=false.
function B.Tabs(records, ctx)
  ctx = withDefaults(ctx)
  local best = bestTabs(collect(records, ctx.now))
  local out = {}
  for index = 1, B.MAX_TABS do
    local b = best[index]
    if b then
      local used = 0
      if b.visible then
        for s = 1, B.SLOTS do if b.slots and b.slots[s] then used = used + 1 end end
      end
      out[#out + 1] = {
        index = index, name = b.name, icon = b.icon ~= 0 and b.icon or nil, visible = b.visible,
        used = b.visible and used or nil, slotCount = B.SLOTS,
        scanner = b.owner, scannedAt = b.at, age = math.max(0, ctx.now - b.at),
        stale = isStale(b.at, ctx.now),
      }
    end
  end
  return out
end

-- The slot grid of one tab: 98 entries, each { slot, empty = true } or an item with id, count,
-- enchant, gems (four), suffix, and name. visible=false when no scanner could view the tab.
function B.Slots(records, ctx, index)
  ctx = withDefaults(ctx)
  local b = bestTabs(collect(records, ctx.now))[index]
  if not b then return { index = index, known = false, visible = false } end
  local head = {
    index = index, known = true, name = b.name, visible = b.visible, scanner = b.owner,
    scannedAt = b.at, age = math.max(0, ctx.now - b.at), stale = isStale(b.at, ctx.now),
  }
  if not b.visible then return head end
  head.slots = {}
  for s = 1, B.SLOTS do
    local e = b.slots and b.slots[s]
    if e then
      head.slots[s] = {
        slot = s, itemId = e.id, count = e.count, enchant = e.enchant or 0,
        gems = e.gems or { 0, 0, 0, 0 }, suffix = e.suffix or 0, name = ctx.itemName(e.id),
      }
    else
      head.slots[s] = { slot = s, empty = true }
    end
  end
  return head
end

-- Link text that rebuilds an item slot exactly on another client (no name, no colour).
function B.ItemString(entry)
  local g = entry.gems or { 0, 0, 0, 0 }
  return string.format("item:%d:%d:%d:%d:%d:%d:%d", entry.itemId, entry.enchant or 0, g[1] or 0, g[2] or 0, g[3] or 0, g[4] or 0, entry.suffix or 0)
end

-- Every item in the bank, from each tab's winning scan, with its total and where it is.
-- query (optional): text (name fragment), tab, quality, class, subclass, slot, usable (boolean).
-- A filter that the viewer's client cannot answer for an item leaves that item out.
local function gather(records, ctx, query)
  query = query or {}
  local best = bestTabs(collect(records, ctx.now))
  local byId, all = {}, {}
  for index = 1, B.MAX_TABS do
    local b = best[index]
    if b and b.visible and (query.tab == nil or query.tab == index) then
      for s = 1, B.SLOTS do
        local e = b.slots and b.slots[s]
        if e then
          local g = byId[e.id]
          if not g then
            g = { itemId = e.id, total = 0, where = {} }
            byId[e.id] = g
            all[#all + 1] = g
          end
          g.total = g.total + e.count
          local w = g.where[#g.where]
          if not w or w.tab ~= index then
            w = { tab = index, count = 0, slots = {}, scanner = b.owner, scannedAt = b.at }
            g.where[#g.where + 1] = w
          end
          w.count = w.count + e.count
          w.slots[#w.slots + 1] = s
        end
      end
    end
  end
  local fragment = type(query.text) == "string" and query.text:lower():match("^%s*(.-)%s*$") or ""
  local out = {}
  for _, g in ipairs(all) do
    local info = ctx.itemInfo(g.itemId)
    local name = (info and info.name) or ctx.itemName(g.itemId) or ("Item #" .. g.itemId)
    local keep = true
    if fragment ~= "" and not name:lower():find(fragment, 1, true) then keep = false end
    if query.quality ~= nil and (not info or info.quality ~= query.quality) then keep = false end
    if query.class ~= nil and (not info or info.class ~= query.class) then keep = false end
    if query.subclass ~= nil and (not info or info.subclass ~= query.subclass) then keep = false end
    if query.slot ~= nil and (not info or info.slot ~= query.slot) then keep = false end
    if query.usable ~= nil and (not info or info.usable ~= query.usable) then keep = false end
    if keep then
      g.name = name
      g.resolved = info ~= nil
      g.quality = info and info.quality or nil
      g.class = info and info.class or nil
      g.subclass = info and info.subclass or nil
      g.slot = info and info.slot or nil
      out[#out + 1] = g
    end
  end
  table.sort(out, function(a, b)
    if a.name:lower() == b.name:lower() then return a.itemId < b.itemId end
    return a.name:lower() < b.name:lower()
  end)
  return out
end

function B.Items(records, ctx)
  return gather(records, withDefaults(ctx), nil)
end

function B.Search(records, ctx, query)
  return gather(records, withDefaults(ctx), query)
end

-- The bank's gold with its scanner and age. nil when no scan holds gold.
function B.Gold(records, ctx)
  ctx = withDefaults(ctx)
  local best = bestGold(collect(records, ctx.now))
  if not best then return nil end
  return {
    copper = best.copper, scanner = best.owner, scannedAt = best.at,
    age = math.max(0, ctx.now - best.at), stale = isStale(best.at, ctx.now),
  }
end

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["Bank.lua"]=true end
do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["Bank.lua"]=true end
do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["Bank.lua"]=true end
return B
