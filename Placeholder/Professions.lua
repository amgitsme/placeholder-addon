-- Professions: each character's own professions and learnt recipe IDs, shared as the "prof"
-- dataset, plus pure queries over received records. The client is only read: profession lines
-- (GetProfessions/GetProfessionInfo), C_TradeSkillUI getters and IsPlayerSpell. Nothing opens,
-- closes, filters or drives a window, and no protected call is made (source-scanned in
-- scripts/addon-test.mjs).
--
-- P.New(env) builds one client. env (WoW wiring in Core.lua, fakes in tests/professions.lua):
--   me, db (saved store), now() -> server seconds, refresh() -> sync.OwnRefresh("prof")
--   shareOn() -> bool, inCombat() -> bool, isLocked() -> bool, myClass() -> class token
--   toast(member) -> bool (true when queued), professions() -> list, complete (false = partial)
--   after(seconds, fn), inWorld() -> bool, print(text), promptChanged(note or nil)
--   baseInfo() -> profession info table | nil, recipeIDs() -> list | nil
--   recipeInfo(id) -> { learned = bool } | nil, isPlayerSpell(id) -> bool | nil
--   dataChanging() -> bool, linked() / guild() / npc() -> bool
-- Recipe names and profession names are resolved on the receiver's own client by the queries'
-- ctx.recipeName / ctx.professionName; a neutral fallback is used when a name is unknown.
local addonName, ns = ...

local P = {}
ns.Professions = P

P.VERSION = 1
P.MAX_PROFESSIONS = 8
P.MAX_RECIPES = 1000      -- learnt recipes kept per profession
P.MAX_BYTES = 4000        -- one character's whole blob
P.MAX_ID = 1073741823     -- 2^30 - 1: six base-32 digits
P.MAX_RANK = 1000
P.READ_INTERVAL = 5       -- seconds between independent drop confirmations / one retry
P.RECOVERY_SECONDS = 30 * 24 * 60 * 60
P.LOG_LIMIT = 30

-- Base-32 digits: 0-31 end a number, 32-63 continue it. All 64 characters are printable and
-- none is a control byte, quote, backslash or AceSerializer delimiter.
local ALPHABET = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ-_"
local VALUE = {}
for i = 1, #ALPHABET do VALUE[ALPHABET:sub(i, i)] = i - 1 end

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
    if count > 6 then return nil end
    acc = acc * 32 + v % 32
    pos = pos + 1
    if v < 32 then return acc, pos end
  end
end

-- Sorted, unique, valid recipe IDs.
function P.Normalize(ids)
  local seen, out = {}, {}
  for _, id in ipairs(ids or {}) do
    if type(id) == "number" and id >= 1 and id <= P.MAX_ID and id == math.floor(id) and not seen[id] then
      seen[id] = true
      out[#out + 1] = id
    end
  end
  table.sort(out)
  return out
end

-- profs: list of { line, rank, max, at (seconds), recipes (sorted IDs, or nil = no recipe scan) }.
-- Layout: version, count, then per profession: line, rank, max, scan minutes (0 = no recipe
-- scan), and when scanned: learnt count and the IDs as deltas (the first is absolute).
function P.EncodeBlob(profs)
  local list = {}
  for _, p in ipairs(profs or {}) do
    if type(p.line) == "number" and p.line >= 1 and p.line <= P.MAX_ID and p.line == math.floor(p.line) then
      list[#list + 1] = p
    end
  end
  table.sort(list, function(a, b) return a.line < b.line end)
  if #list > P.MAX_PROFESSIONS then error("too many professions") end
  local out = {}
  encodeNumber(P.VERSION, out)
  encodeNumber(#list, out)
  for _, p in ipairs(list) do
    encodeNumber(p.line, out)
    encodeNumber(math.min(P.MAX_RANK, math.max(0, math.floor(p.rank or 0))), out)
    encodeNumber(math.min(P.MAX_RANK, math.max(0, math.floor(p.max or 0))), out)
    local recipes = p.recipes and P.Normalize(p.recipes) or nil
    if recipes then
      encodeNumber(math.max(1, math.floor((p.at or 0) / 60)), out)
      encodeNumber(#recipes, out)
      local prev = 0
      for _, id in ipairs(recipes) do
        encodeNumber(id - prev, out)
        prev = id
      end
    else
      encodeNumber(0, out)
    end
  end
  return table.concat(out)
end

-- Returns the list of professions, or nil. Malformed, truncated, trailing, oversized or
-- out-of-range input returns nil and never a partial list.
function P.DecodeBlob(blob)
  if type(blob) ~= "string" or blob == "" or #blob > P.MAX_BYTES then return nil end
  local ok, result = pcall(function()
    local pos = 1
    local function need()
      local v
      v, pos = readNumber(blob, pos)
      if v == nil then error("short", 0) end
      return v
    end
    if need() ~= P.VERSION then error("version", 0) end
    local count = need()
    if count > P.MAX_PROFESSIONS then error("count", 0) end
    local profs, seen = {}, {}
    for _ = 1, count do
      local line = need()
      if line == 0 or seen[line] then error("line", 0) end
      seen[line] = true
      local rank, max = need(), need()
      if rank > P.MAX_RANK or max > P.MAX_RANK or rank > max then error("rank", 0) end
      local minutes = need()
      local prof = { line = line, rank = rank, max = max }
      if minutes > 0 then
        prof.at = minutes * 60
        local n = need()
        if n > P.MAX_RECIPES then error("recipes", 0) end
        local ids, prev = {}, 0
        for i = 1, n do
          local delta = need()
          if delta == 0 then error("delta", 0) end
          local id = prev + delta
          if id > P.MAX_ID then error("id", 0) end
          ids[i] = id
          prev = id
        end
        prof.recipes = ids
      end
      profs[#profs + 1] = prof
    end
    if pos ~= #blob + 1 then error("trailing", 0) end
    return profs
  end)
  if ok then return result end
  return nil
end

P.EMPTY_BLOB = P.EncodeBlob({})

-- Client -----------------------------------------------------------------------------------

local function contains(list, id)
  for _, v in ipairs(list) do if v == id then return true end end
  return false
end

local function sameList(a, b)
  if a == nil or b == nil then return a == b end
  if #a ~= #b then return false end
  for i = 1, #a do if a[i] ~= b[i] then return false end end
  return true
end

function P.New(env)
  local C = {}
  local db = env.db
  db.professions = db.professions or {}
  db.professionNames = db.professionNames or {}
  local cache = db.professions[env.me] or { lines = {} }
  db.professions[env.me] = cache
  cache.lines = cache.lines or {}
  cache.retired = cache.retired or {}
  cache.log = cache.log or {}
  local prompted = false
  local missing, retryPending, shrinkExplained = {}, false, false
  local lastCount = 0
  for _ in pairs(cache.lines) do lastCount = lastCount + 1 end
  local function nameOf(line) return db.professionNames[line] or ("Profession #" .. line) end
  local function log(trigger, outcome, reason, route)
    cache.log[#cache.log + 1] = { at = env.now(), trigger = trigger, outcome = outcome, reason = reason, route = route }
    while #cache.log > P.LOG_LIMIT do table.remove(cache.log, 1) end
  end
  local function retry()
    if retryPending or not env.after then return end
    retryPending = true
    env.after(P.READ_INTERVAL, function()
      retryPending = false
      C.ScanSkillLines("timer", true)
    end)
  end
  local function ignored(trigger, reason, isRetry)
    missing = {} -- invalid reads cannot participate in a drop confirmation
    log(trigger, "ignored", reason)
    if not isRetry then retry() end
    return false
  end

  local function shared() return env.shareOn() == true end

  -- What this character shares. Reads only the cache, never the client.
  function C.Own()
    if not shared() then return { blob = P.EMPTY_BLOB } end
    local profs = {}
    for line, c in pairs(cache.lines) do
      profs[#profs + 1] = { line = line, rank = c.rank, max = c.max, at = c.at, recipes = c.recipes }
    end
    return { blob = P.EncodeBlob(profs) }
  end

  -- A complete list can confirm a drop only while fully in the world. A skill event
  -- explains a shorter list; neither an unannounced shrink nor a failed read changes data.
  function C.ScanSkillLines(trigger, isRetry)
    trigger = trigger or "manual"
    if env.inWorld and not env.inWorld() then return ignored(trigger, "loading", isRetry) end
    if not shared() then log(trigger, "skipped", "sharing off");return false end
    if trigger == "SKILL_LINES_CHANGED" then shrinkExplained = true end
    local ok, list, complete = pcall(env.professions)
    if not ok then return ignored(trigger, "profession read error", isRetry) end
    if type(list) ~= "table" then return ignored(trigger, "profession list unavailable", isRetry) end
    if complete == false then return ignored(trigger, "incomplete profession slot", isRetry) end
    if #list == 0 then return ignored(trigger, "empty profession list", isRetry) end
    local present = {}
    for _, p in ipairs(list) do
      if type(p) ~= "table" or type(p.line) ~= "number" or p.line < 1 or p.line > P.MAX_ID
        or p.line ~= math.floor(p.line) or present[p.line]
        or type(p.rank) ~= "number" or type(p.max) ~= "number" or p.rank < 0 or p.max < p.rank then
        return ignored(trigger, "incomplete profession slot", isRetry)
      end
      present[p.line] = true
    end
    if #list < lastCount and not shrinkExplained then
      return ignored(trigger, "shorter profession list without skill event", isRetry)
    end
    local now = env.now()
    -- Retired scans remain recoverable; elapsed time is not a deletion instruction.
    for _, p in ipairs(list) do
      missing[p.line] = nil
      local c = cache.lines[p.line]
      if not c then
        local old = cache.retired[p.line]
        c = old and old.data or {}
        cache.retired[p.line] = nil
        cache.lines[p.line] = c
        if old then log(trigger, "restored", nameOf(p.line) .. " with cached recipes") end
      end
      local rank, max = math.min(P.MAX_RANK, math.floor(p.rank)), math.min(P.MAX_RANK, math.floor(p.max))
      if c.rank ~= rank or c.max ~= max then c.lastChange = now end
      c.rank, c.max = rank, max
      if p.name and p.name ~= "" then db.professionNames[p.line] = p.name end
    end
    local pending = false
    for line, c in pairs(cache.lines) do
      if not present[line] then
        if missing[line] and now - missing[line] >= P.READ_INTERVAL then
          cache.retired[line] = { data = c, droppedAt = now }
          cache.lines[line], missing[line] = nil, nil
          log(trigger, "dropped", nameOf(line) .. " after two confirmed reads")
        else
          missing[line] = missing[line] or now
          pending = true
        end
      end
    end
    lastCount = #list
    if pending then retry() else shrinkExplained = false end
    log(trigger, "read", #list .. " profession lines" .. (pending and "; drop confirmation pending" or ""))
    env.refresh() -- also republishes an unchanged local cache after sharing is re-enabled
    C.MaybePrompt()
    return true
  end

  -- Every attempt is observable. Only this character's unlinked, settled window is read.
  -- IDs win, then a fresh skill read, parent ID, and an unambiguous localized name.
  function C.OnTradeSkillList(trigger)
    trigger = trigger or "TRADE_SKILL_LIST_UPDATE"
    local function skipped(reason)
      log(trigger, "skipped", reason)
      return false
    end
    if not shared() then return skipped("sharing off") end
    if env.inWorld and not env.inWorld() then return skipped("loading") end
    if env.inCombat() then return skipped("in combat") end
    if env.linked() then return skipped("linked window") end
    if env.guild() then return skipped("guild window") end
    if env.npc() then return skipped("NPC window") end
    if env.dataChanging() then return skipped("data changing") end
    local info = env.baseInfo()
    if type(info) ~= "table" then return skipped("profession window unavailable") end
    local id, parent = tonumber(info.professionID), tonumber(info.parentProfessionID)
    local target, route
    if id and cache.lines[id] then target, route = id, "id" end
    if not target then
      C.ScanSkillLines("window line retry")
      if id and cache.lines[id] then target, route = id, "id after skill read"
      elseif parent and cache.lines[parent] then target, route = parent, "parent" end
    end
    if not target then
      for _, key in ipairs({ "professionName", "parentProfessionName", "name" }) do
        local name = info[key]
        if type(name) == "string" and name ~= "" then
          local matched
          for line in pairs(cache.lines) do
            if nameOf(line):lower() == name:lower() then
              if matched then return skipped("ambiguous profession name " .. name) end
              matched = line
            end
          end
          if matched then target, route = matched, "name";break end
        end
      end
    end
    if not target then return skipped("no matching line (window id " .. tostring(id or "unknown") .. ")") end
    local ids = env.recipeIDs()
    if type(ids) ~= "table" then return skipped("recipe list unavailable") end
    local learnt, all = {}, {}
    for _, recipeID in ipairs(ids) do
      if type(recipeID) ~= "number" then return skipped("incomplete recipe list") end
      all[#all + 1] = recipeID
      local recipe = env.recipeInfo(recipeID)
      local learned
      if type(recipe) == "table" then learned = recipe.learned end
      if type(learned) ~= "boolean" then learned = env.isPlayerSpell(recipeID) end
      if type(learned) ~= "boolean" then return skipped("recipe info unavailable") end
      if learned then learnt[#learnt + 1] = recipeID end
    end
    local c = cache.lines[target]
    c.all = P.Normalize(all)
    for _, recipeID in ipairs(c.recipes or {}) do learnt[#learnt + 1] = recipeID end
    local recipes = P.Normalize(learnt)
    if not sameList(c.recipes, recipes) then
      c.recipes, c.at, c.lastChange = recipes, env.now(), env.now()
    end
    c.lastScan, c.stale = env.now(), nil
    log(trigger, "scanned", #recipes .. " recipes", route)
    env.refresh()
    C.MaybePrompt()
    return true
  end

  -- A recipe learnt: attributed from the cached full recipe lists, with no rescan. When no
  -- cached list holds it, every profession is marked stale for the next open.
  function C.OnNewRecipe(id)
    if not shared() then return false end
    id = tonumber(id)
    if not id then
      for _, c in pairs(cache.lines) do c.stale = true end
      return false
    end
    local owner
    for line, c in pairs(cache.lines) do
      if c.all and contains(c.all, id) and (not owner or line < owner) then owner = line end
    end
    if not owner then
      for _, c in pairs(cache.lines) do c.stale = true end
      return false
    end
    local c = cache.lines[owner]
    if not contains(c.recipes or {}, id) then
      local recipes = { id }
      for _, known in ipairs(c.recipes or {}) do recipes[#recipes + 1] = known end
      c.recipes = P.Normalize(recipes)
      c.at = env.now()
      c.lastChange = env.now()
    end
    env.refresh()
    return true
  end

  function C.PendingNames()
    local names = {}
    for line, c in pairs(cache.lines) do
      if c.recipes == nil then names[#names + 1] = nameOf(line) end
    end
    table.sort(names)
    return names
  end

  -- The current prompt is updated/cleared even after its one toast was queued.
  function C.MaybePrompt()
    local names = shared() and C.PendingNames() or {}
    local note = #names > 0 and ("open " .. table.concat(names, ", ") .. " once so the guild can see your recipes") or nil
    if env.promptChanged then env.promptChanged(note) end
    if not note or prompted or env.inCombat() or env.isLocked() then return false end
    local queued = env.toast({ name = env.me, class = env.myClass(), note = note })
    if queued then prompted = true end
    return queued
  end

  function C.Debug()
    local out = { "Professions: " .. env.me .. (shared() and " (sharing on)" or " (sharing off)") }
    local lines = {}
    for line in pairs(cache.lines) do lines[#lines + 1] = line end
    table.sort(lines)
    for _, line in ipairs(lines) do
      local c = cache.lines[line]
      out[#out + 1] = nameOf(line) .. " (" .. line .. "): rank " .. c.rank .. "/" .. c.max
        .. ", recipes " .. (c.recipes and #c.recipes or "unscanned")
        .. ", last scan " .. tostring(c.lastScan or c.at or "never")
        .. ", last change " .. tostring(c.lastChange or c.at or "unknown")
    end
    for line, old in pairs(cache.retired) do
      out[#out + 1] = nameOf(line) .. ": dropped " .. old.droppedAt .. "; recovery cache " .. #(old.data.recipes or {}) .. " recipes"
    end
    out[#out + 1] = "Recent profession events (last 10):"
    for i = math.max(1, #cache.log - 9), #cache.log do
      local e = cache.log[i]
      out[#out + 1] = e.at .. " [" .. e.trigger .. "] " .. e.outcome .. ": " .. e.reason
        .. (e.route and (" (matched by " .. e.route .. ")") or "")
    end
    if env.print then for _, text in ipairs(out) do env.print(text) end end
    return out
  end

  -- Turning sharing on scans now; turning it off sends the empty record.
  function C.SettingChanged()
    if shared() then return C.ScanSkillLines() end
    env.refresh()
    C.MaybePrompt()
    return false
  end

  C.cache = cache
  return C
end

-- Short display age for local scan diagnostics; no timestamps or metadata added to the wire.
function P.ScanAge(seconds)
  seconds = math.max(0, seconds or 0)
  if seconds < 60 then return "just now" end
  if seconds < 3600 then return math.floor(seconds / 60) .. "m ago" end
  if seconds < 86400 then return math.floor(seconds / 3600) .. "h ago" end
  return math.floor(seconds / 86400) .. "d ago"
end

-- Queries -----------------------------------------------------------------------------------
-- Pure: they read records (owner -> { data = { blob }, rev, at }) and a ctx of
--   { me, online = { name = bool }, now = server seconds,
--     professionName(line) -> string, recipeName(id) -> string }
-- Records of members outside the guild roster are never present (the sync core drops them).

local function withDefaults(ctx)
  ctx = ctx or {}
  return {
    me = ctx.me,
    online = ctx.online or {},
    now = ctx.now or 0,
    professionName = ctx.professionName or function(line) return "Profession #" .. line end,
    recipeName = ctx.recipeName or function(id) return "Recipe #" .. id end,
  }
end

local function members(records, ctx)
  local out = {}
  for owner, record in pairs(records or {}) do
    local data = type(record) == "table" and record.data or nil
    local profs = type(data) == "table" and P.DecodeBlob(data.blob) or nil
    if profs then
      out[#out + 1] = { name = owner, online = owner == ctx.me or ctx.online[owner] == true, profs = profs }
    end
  end
  table.sort(out, function(a, b) return a.name:lower() < b.name:lower() end)
  return out
end

local function ageOf(p, ctx)
  if not p.at then return nil end
  return math.max(0, ctx.now - p.at)
end

-- Professions in the guild with the number of members who have each.
function P.Catalogue(records, ctx)
  ctx = withDefaults(ctx)
  local byLine, out = {}, {}
  for _, m in ipairs(members(records, ctx)) do
    for _, p in ipairs(m.profs) do
      local e = byLine[p.line]
      if not e then
        e = { line = p.line, name = ctx.professionName(p.line), crafters = 0 }
        byLine[p.line] = e
        out[#out + 1] = e
      end
      e.crafters = e.crafters + 1
    end
  end
  table.sort(out, function(a, b)
    if a.name:lower() == b.name:lower() then return a.line < b.line end
    return a.name:lower() < b.name:lower()
  end)
  return out
end

-- Who has a profession: rank and maximum, online state, and how old the recipe scan is.
function P.Crafters(records, ctx, line)
  ctx = withDefaults(ctx)
  local out = {}
  for _, m in ipairs(members(records, ctx)) do
    for _, p in ipairs(m.profs) do
      if p.line == line then
        out[#out + 1] = {
          name = m.name, online = m.online, rank = p.rank, max = p.max,
          scanned = p.recipes ~= nil, scanAge = ageOf(p, ctx),
          recipeCount = p.recipes and #p.recipes or nil,
        }
      end
    end
  end
  table.sort(out, function(a, b)
    if a.rank ~= b.rank then return a.rank > b.rank end
    return a.name:lower() < b.name:lower()
  end)
  return out
end

-- Recipes of one profession across the guild, with who knows each.
function P.RecipesOf(records, ctx, line)
  ctx = withDefaults(ctx)
  local byId, out = {}, {}
  for _, m in ipairs(members(records, ctx)) do
    for _, p in ipairs(m.profs) do
      if p.line == line and p.recipes then
        for _, id in ipairs(p.recipes) do
          local e = byId[id]
          if not e then
            e = { recipeId = id, name = ctx.recipeName(id), knownBy = {} }
            byId[id] = e
            out[#out + 1] = e
          end
          e.knownBy[#e.knownBy + 1] = { name = m.name, online = m.online }
        end
      end
    end
  end
  table.sort(out, function(a, b)
    if a.name:lower() == b.name:lower() then return a.recipeId < b.recipeId end
    return a.name:lower() < b.name:lower()
  end)
  return out
end

-- Who can craft: query is a recipe ID (number) or a case-insensitive name fragment (string).
function P.WhoCanCraft(records, ctx, query)
  ctx = withDefaults(ctx)
  local wantId = type(query) == "number" and query or nil
  local fragment = nil
  if type(query) == "string" then
    fragment = query:lower():match("^%s*(.-)%s*$")
    if fragment == "" then return {} end
  end
  if not wantId and not fragment then return {} end
  local byId, out = {}, {}
  for _, m in ipairs(members(records, ctx)) do
    for _, p in ipairs(m.profs) do
      for _, id in ipairs(p.recipes or {}) do
        local e = byId[id]
        if not e then
          e = { recipeId = id, name = ctx.recipeName(id), crafters = {} }
          byId[id] = e
        end
        e.crafters[#e.crafters + 1] = { name = m.name, online = m.online }
      end
    end
  end
  for _, e in pairs(byId) do
    local hit
    if wantId then hit = e.recipeId == wantId
    else hit = e.name:lower():find(fragment, 1, true) ~= nil end
    if hit then
      table.sort(e.crafters, function(a, b) return a.name:lower() < b.name:lower() end)
      out[#out + 1] = e
    end
  end
  table.sort(out, function(a, b)
    if a.name:lower() == b.name:lower() then return a.recipeId < b.recipeId end
    return a.name:lower() < b.name:lower()
  end)
  return out
end

-- One member: their professions, with recipe names where known.
function P.Member(records, ctx, name)
  ctx = withDefaults(ctx)
  for _, m in ipairs(members(records, ctx)) do
    if m.name == name then
      local profs = {}
      for _, p in ipairs(m.profs) do
        local recipes
        if p.recipes then
          recipes = {}
          for _, id in ipairs(p.recipes) do recipes[#recipes + 1] = { recipeId = id, name = ctx.recipeName(id) } end
        end
        profs[#profs + 1] = {
          line = p.line, name = ctx.professionName(p.line), rank = p.rank, max = p.max,
          scanned = p.recipes ~= nil, scanAge = ageOf(p, ctx), recipes = recipes,
        }
      end
      table.sort(profs, function(a, b) return a.name:lower() < b.name:lower() end)
      return { name = m.name, online = m.online, professions = profs }
    end
  end
  return nil
end

-- Display-only resolution. Standard skill-line IDs: installed ItemTree/Core/ViewModel.lua:240-251.
-- Keep the English fallback in one place; client/own names always win.
P.StandardNames = {
  [171] = "Alchemy", [164] = "Blacksmithing", [202] = "Engineering",
  [333] = "Enchanting", [197] = "Tailoring", [165] = "Leatherworking",
  [186] = "Mining", [182] = "Herbalism", [393] = "Skinning",
  [356] = "Fishing", [185] = "Cooking", [129] = "First Aid",
}
function P.NameResolver(db, api)
  api = api or {}
  local spells = {}
  local function plain(value)
    if type(issecretvalue) == "function" and issecretvalue(value) then return nil end
    if type(value) == "string" and value ~= "" then return value end
  end
  local function call(fn, id)
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(function() return plain(fn(id)) end)
    if ok then return value end
  end
  return {
    professionName = function(line)
      local own = plain((db.professionNames or {})[line])
      if own then return own end
      local fn = api.professionName or (C_TradeSkillUI and C_TradeSkillUI.GetTradeSkillDisplayName)
      return call(fn, line) or P.StandardNames[line] or ("Profession #" .. line)
    end,
    recipeName = function(id)
      if not spells[id] then
        local fn = api.recipeName or (C_Spell and C_Spell.GetSpellName)
        spells[id] = call(fn, id) -- Never cache a miss: next refresh tries again.
      end
      return spells[id] or ("Recipe #" .. id)
    end,
  }
end

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["Professions.lua"]=true end
do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["Professions.lua"]=true end
do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["Professions.lua"]=true end
return P
