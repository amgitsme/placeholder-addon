-- Projection of accepted addon records into the companion protocol.
local _, ns = ...
local E = {}
ns.BridgeExport = E

-- SavedVariables cannot encode JSON null. The companion decodes this sentinel
-- at the nullable fields listed in the sync contract, using the field's shape.
local function null() return { __placeholderNull = true } end
local copy = ns.Stores.Copy

-- Item names for the website. A name leaves the game only when the client
-- resolved it; "Item #<id>" is an in-game display fallback, never a name.
local function realName(name)
 if type(name) ~= "string" or name:match("^Item #%d+$") then return nil end
 return name:find("%S") and name or nil
end
E.RealName = realName

-- Unloaded item data is requested once per session. Its arrival rebuilds the
-- export, at most once per five seconds, outside combat and without chat.
local awaited, requested = {}, {}
local dirty, timer, cooling = false, false, false
local REBUILD_DELAY, REBUILD_GAP = 1, 5
local function await(id)
 if type(id) ~= "number" or InCombatLockdown() then return end
 awaited[id] = true
 if requested[id] then return end
 local request = C_Item and C_Item.RequestLoadItemDataByID
 if type(request) ~= "function" then return end
 requested[id] = true
 pcall(request, id)
end
local schedule
local function rebuild()
 timer = false
 if not dirty then return end
 if InCombatLockdown() then return schedule(REBUILD_GAP) end
 dirty, cooling = false, true
 ns.Errors.Timer.After(REBUILD_GAP, function()
  cooling = false
  if dirty then schedule(REBUILD_DELAY) end
 end)
 if E.Rebuild then E.Rebuild() end
end
schedule = function(seconds)
 if timer or cooling then return end
 timer = true
 ns.Errors.Timer.After(seconds, rebuild)
end
function E.ItemLoaded(item, success)
 item = tonumber(item)
 if not item or not awaited[item] then return end
 awaited[item] = nil
 if success == false then return end
 dirty = true
 schedule(REBUILD_DELAY)
end

-- Share cached client reads (including misses) across one export. Icons are
-- skipped in combat; names are still read there, with no load request.
function E.ItemIcons()
 local get = C_Item and C_Item.GetItemInfo or GetItemInfo
 if type(get) ~= "function" then return nil, function() end end
 local facts = {}
 local function read(id)
  local fact = facts[id]
  if not fact then
   fact = {}
   local ok, name, _, _, _, _, _, _, _, _, icon = pcall(get, id)
   if ok then
    fact.name = realName(name)
    if type(icon) == "number" and icon >= 1 and icon <= 4294967295 and icon % 1 == 0 then fact.icon = icon end
    if not fact.name then await(id) end
   end
   facts[id] = fact
  end
  return fact
 end
 local function name(id) return read(id).name end
 if InCombatLockdown() then return nil, name end
 return function(id) return read(id).icon end, name
end

-- Ask the client for one item's name without building anything.
function E.Meet(id)
 local get = C_Item and C_Item.GetItemInfo or GetItemInfo
 if type(get) ~= "function" then return end
 local ok, name = pcall(get, id)
 if ok and not realName(name) then await(id) end
end

function E.Fields(row, fields)
 local out = {}
 for field in fields:gmatch("%S+") do out[field] = copy(row[field]) end
 return out
end

function E.Header()
 local view = ns.BankView
 local records, ctx = view.Records(), view.Context()
 return view.Header(records, ctx), records, ctx
end

-- The sync contract requires a name on bank slots and prices, and specifies
-- "Item #<id>" for an item the client has not resolved.
local function requiredName(name, id, known)
 return name(id) or realName(known) or "Item #"..id
end

local function scan(header, records, ctx, icon, name)
 if not header.at then return null() end
 local tabs = {}
 for _, tab in ipairs(header.tabs) do
  local slots = {}
  if tab.visible then
   for _, slot in ipairs(ns.Bank.Slots(records, ctx, tab.index).slots) do
    if not slot.empty then
     local info = ctx.itemInfo(slot.itemId) or {}
     local quality = info.quality
     if type(quality) ~= "number" or quality < 0 or quality > 8 then quality = null() end
     slots[#slots+1] = { slot = slot.slot, itemId = slot.itemId, count = slot.count,
      name = requiredName(name, slot.itemId, slot.name), quality = quality, icon = icon and icon(slot.itemId) }
    end
   end
  end
  tabs[#tabs+1] = { index = tab.index, name = tab.name, visible = tab.visible,
   at = tab.scannedAt, scanner = tab.scanner, slots = slots }
 end
 return { at = header.at, scanner = header.scanner, gold = header.gold and header.gold.copper or null(), tabs = tabs }
end

local function history(entries, ctx, gold, icon, name)
 local ledger = ns.BankLedger
 local _, latest = ledger.Dates(entries)
 local closing = gold and latest and gold.scannedAt >= latest and gold.copper or nil
 local balances, rows = {}, {}
 for _, row in ipairs(ledger.Money(entries, nil, closing)) do balances[row.id] = row.balance end
 for _, entry in ipairs(ledger.Entries(entries, nil, ctx)) do
  local row = E.Fields(entry, "id kind lo hi who tab dest item count copper")
  if entry.gap then row.kind = "gap"; row.item, row.count, row.copper = nil, nil, nil
  elseif row.copper then row.item, row.count = nil, nil end
  if row.item then row.name = name(row.item) end
  if icon and row.item then row.icon = icon(row.item) end
  row.balance = balances[row.id]
  rows[#rows+1] = row
 end
 return rows
end

local function donorRows(rows)
 local out = {}
 for _, row in ipairs(rows) do
  local entry = E.Fields(row, "rank value gold items awards")
  entry.member = row.name
  out[#out+1] = entry
 end
 return out
end

local function donors(entries, ctx, state)
 local view, boards = ns.BankView, {}
 for key, period in pairs({ ["7"] = "7 days", ["30"] = "30 days", all = "All time" }) do
  local rows, _, label = view.Donors(entries, ctx, period, nil, state, false)
  local board = { valuation = label, rows = donorRows(rows) }
  if label == "Donation points" then board.vendorRows = donorRows((view.Donors(entries, ctx, period, nil, state, true))) end
  boards[key] = board
 end
 return boards
end

local function bank(state, access, roster, icon, name)
 local points, vault = ns.Points, ns.BankVault
 local header, records, ctx = E.Header()
 local entries = ns.BankView.Entries()
 if not entries then return nil end
 local out = { scan = scan(header, records, ctx, icon, name), officers = {}, prices = {}, accounts = {}, requests = {},
  history = null(), donors = null() }
 if #entries > 0 then out.history, out.donors = history(entries, ctx, header.gold, icon, name), donors(entries, ctx, state) end
 local items = {}
 for id in pairs(ns.Points.Rules(state).rewards) do items[id] = true end
 for _, entry in ipairs(header.items) do items[entry.itemId] = true end
 for _, row in ipairs(points.Requests(state)) do
  items[row.item] = true
  out.requests[row.id] = E.Fields(row, "id member item quantity at expires price normal held fulfilled status approvedAt closedAt reason granted")
  if icon then out.requests[row.id].icon = icon(row.item) end
 end
 local ids = {}
 for id in pairs(items) do ids[#ids+1] = id end
 table.sort(ids)
 for _, id in ipairs(ids) do
  local q = points.Price(state.rules, id, 1, ctx.now)
  out.prices[id] = { name = requiredName(name, id), unit = q.price, normal = q.normal, limit = q.limit,
   eligible = q.eligible, icon = icon and icon(id) }
 end
 for _, row in ipairs(roster) do
  local name = row.name
  if points.Access(access, name).officer then out.officers[#out.officers+1] = name end
  if ns.MemberPoints.Started(state) then
   local d = vault.Facts(state, header, ctx.now, name, {})
   local account = E.Fields(points.Balance(state, name), "balance available held earned spent")
   account.history, account.weekly, account.affordable = {}, {}, {}
   for _, entry in ipairs(points.Statement(state, name)) do
    account.history[#account.history+1] = E.Fields(entry, "id kind at delta hold balance held available request entry category reason quantity price normal discount")
   end
   for _, id in ipairs(ids) do
    local used = points.WeeklyUsage(state, name, id, ctx.now)
    local q = vault.Quote(d, id)
    local max = vault.Maximum(d, id, false)
    account.weekly[id] = { used = used.reward, remaining = q.left or null(), maxQuantity = max }
    if max > 0 then account.affordable[#account.affordable+1] = id end
   end
   out.accounts[name] = account
  end
 end
 return out
end

local function calendarEvent(event)
 local row = E.Fields(event, "id organiser actor status phase rev at reason serial invitees signups roleOverrides")
 row.segments, row.exceptions = {}, {}
 local details = "title notes kind start offset duration size roleSlots"
 for i, segment in ipairs(event.segments) do
  row.segments[i] = E.Fields(segment, details.." repeatRule ends token stop")
 end
 for key, exception in pairs(event.exceptions) do
  if exception == false then row.exceptions[key] = false else row.exceptions[key] = E.Fields(exception, details) end
 end
 return row
end

-- This bridge targets WoW Forever. Use its public realm name as the fixed
-- namespace, including when the client reports an empty or internal realm name.
local realm = "Forever"

-- The hub requires a unique, complete roster. An ambiguous or incomplete
-- observation cannot replace the last usable snapshot.
function E.RosterIssue(identity)
 local names, guids = {}, {}
 for _, row in ipairs(identity.rows) do
  if not row.key or type(row.rank) ~= "number" or row.rank < 0 or row.rank > 9 or
     row.rank % 1 ~= 0 or type(row.rankName) ~= "string" or not row.rankName:find("%S") then
   return "Waiting for guild roster details"
  end
  if names[row.key] or row.guid and guids[row.guid] then
   return "Waiting for unique guild roster entries"
  end
  names[row.key] = true
  if row.guid then guids[row.guid] = true end
 end
end

function E.Snapshot(env, identity, icon, name)
 if not name then icon, name = E.ItemIcons() end
 local issue = E.RosterIssue(identity)
 if issue then return nil, issue end
 local guild = env.guild
 local cards = ns.Sync.Records("card")
 local sharers = ns.Sync.Records("prof")
 local out = { guild = { key = (realm..":"..guild):lower(), name = guild, realm = realm,
   message = C_GuildInfo.GetMOTD() },
  serverOffset = env.calendar.Offset() or null(), settings = env.calStore.settings and E.Fields(env.calStore.settings, "actor at rev ranks") or null(),
  roster = {}, rankNames = {}, events = {}, answers = {}, templates = {} }
 for _, row in ipairs(identity.rows) do
  local online = row.values[9]
  if type(online) ~= "boolean" then online = nil end
  out.roster[#out.roster+1] = { guid = row.guid, name = row.key, fullName = row.fullName,
   rankIndex = row.rank, rankName = row.rankName, online = online,
   hasAddon = cards[row.key] ~= nil or sharers[row.key] ~= nil }
  out.rankNames[row.rank] = row.rankName
 end
 for _, row in ipairs(env.calendar.RankList()) do
  out.rankNames[row.index] = row.name
 end
 for id, event in pairs(env.calStore.events) do
  if env.calendar.Visible(event) then
   out.events[id] = calendarEvent(event)
   if event.status == "private" and env.calStore.answers[id] then
    local replies = {}
    for name in pairs(env.calStore.answers[id]) do
     local answer = env.calendar.AnswerFor(event, name)
     if answer then replies[name] = E.Fields(answer, "id actor rev at value") end
    end
    out.answers[id] = replies
   end
  end
 end
 if env.calendar.Rights().Review then out.templates = copy(env.calStore.templates or {}) end
 local state = env.points.State()
 if state and env.bankReady() then out.bank = bank(state, env.access(identity), out.roster, icon, name) end
 if env.craft and env.craftEnabled and env.craftEnabled() then
  out.crafting = env.craft.Export()
  if out.crafting then
   -- An order keeps the name its requester's client had. Replace a stored
   -- placeholder when this client knows the item; the contract requires a name.
   for _, order in pairs(out.crafting.orders) do
    if not realName(order.name) then order.name = name(order.item) or order.name end
    if icon then order.icon = icon(order.item) end
    for id, reagent in pairs(order.materials) do
     if not realName(reagent.name) then reagent.name = name(id) or reagent.name end
     if icon then reagent.icon = icon(id) end
    end
   end
  end
 end
 return out
end

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["BridgeExport.lua"]=true end
