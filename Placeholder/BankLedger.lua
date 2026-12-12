-- Permanent bank observations and pure ledger queries. No UI or transaction actions.
-- Wire records are immutable, compressed scan patches. A patch refers only to an
-- earlier scan, retains its suffix and supplies the new rows and ALL elapsed ages.
-- Replay in (scan time, observation id) order makes reconciliation receipt-order
-- independent. Client row order is assumed newest-first; see live-proof checklist.
local _, ns = ...
local L = {}; ns.BankLedger = L
L.FRAME_STEPS, L.FUTURE_TOLERANCE, L.QUERY_GAP = 128, 300, 2
L.LOG_CAPACITY, L.MAX_TABS = 25, 8
L.SLEEP_DELAY = 20
L.SLEEP_TRIES = 6
-- Matching rules the ledger rows are built under. Part of the print, so rows
-- cached under older rules are rebuilt from the stored scans.
L.RULES = 3
-- logOrder is a row's position in its log plus SEGMENT for every history gap
-- older than it, so rows after a gap sort as newer than rows before it.
local SEGMENT = 1000000
local kinds = { "deposit", "withdraw", "move", "repair", "withdrawForTab", "unlockTab", "buyTab", "depositSummary" }
local kindID = {}; for i, k in ipairs(kinds) do kindID[k] = i end
local alphabet = "0123456789abcdefghijklmnopqrstuv"
local function uint(n, max) return type(n) == "number" and n >= 0 and n % 1 == 0 and n <= (max or 9007199254740991) end
local function enc(n)
  if n == 0 then return "0" end
  local s = ""
  while n > 0 do local d = n % 32; s = alphabet:sub(d + 1, d + 1) .. s; n = math.floor(n / 32) end
  return s
end
local function dec(s)
  if type(s) ~= "string" or #s == 0 or #s > 11 or (#s > 1 and s:sub(1, 1) == "0") then return nil end
  local n = 0.0
  for i = 1, #s do local p = alphabet:find(s:sub(i, i), 1, true); if not p then return nil end; n = n * 32 + p - 1 end
  if not uint(n) then return nil end
  return n
end
local function split(s, sep)
  local out, pos = {}, 1
  while true do
    local p = s:find(sep, pos, true)
    if not p then out[#out + 1] = s:sub(pos); return out end
    out[#out + 1] = s:sub(pos, p - 1); pos = p + #sep
  end
end
local function validName(s) return ns.Identity.ValidName(s) end
local function validID(s)
  if type(s) ~= "string" or #s > 64 then return false end
  local owner, serial = s:match("^(.-):(%w+)$")
  return validName(owner) and dec(serial) ~= nil and dec(serial) > 0
end
local function fields(e)
  return enc(kindID[e.kind]) .. "," .. (e.who or "") .. "," .. enc(e.item or 0) .. "," .. enc(e.count or e.copper or 0) .. "," .. enc(e.tab or 0) .. "," .. enc(e.dest or 0)
end
-- Everything but the name. The game returns no name until it has loaded that
-- character, so a blank name matches any name; two different names never match.
local function nameless(e)
  -- The game reports one repair as "repair" in some reads and "withdraw" in others.
  return enc(kindID[e.kind == "repair" and "withdraw" or e.kind]) .. "," .. enc(e.item or 0) .. "," .. enc(e.count or e.copper or 0) .. "," .. enc(e.tab or 0) .. "," .. enc(e.dest or 0)
end
-- Across the two kinds the member must be known and equal.
local function same(a, b)
  if a.kind ~= b.kind then return a.who ~= nil and a.who == b.who and nameless(a) == nameless(b) end
  return (a.who == nil or b.who == nil or a.who == b.who) and nameless(a) == nameless(b)
end
-- A gap sits at the oldest row read after it: same time, listed just below it.
local function lower(gap, row)
  if gap and (row.hi < gap.hi or row.hi == gap.hi and row.lo < gap.lo) then gap.lo, gap.hi = row.lo, row.hi end
end
local function compatible(a, b) return same(a, b) and math.max(a.lo, b.lo) <= math.min(a.hi, b.hi) end
local function clone(e)
  local c = {}
  for k, v in pairs(e) do
    if type(v) == "table" then local copy = {}; for key, value in pairs(v) do copy[key] = value end; c[k] = copy
    else c[k] = v end
  end
  return c
end
-- Calendar components have variable durations. These deliberately conservative
-- bounds do not claim calendar-month precision, nor use an estimated date as ID.
function L.AgeBounds(y, m, d, h)
  if not uint(y, 100) or not uint(m, 12) or not uint(d, 31) or not uint(h, 24) then return nil end
  return y * 365 * 24 + m * 28 * 24 + d * 24 + h,
    y * 366 * 24 + m * 31 * 24 + d * 24 + h + 1
end
function L.Encode(scan)
  local rows, ages = {}, {}
  for _, e in ipairs(scan.new) do
    if e.who ~= nil and not validName(e.who) then return nil end
    if e.copper then rows[#rows + 1] = table.concat({enc(kindID[e.kind]), (e.who or ""), enc(e.copper)}, ",")
    elseif e.kind == "move" then rows[#rows + 1] = fields(e)
    else rows[#rows + 1] = table.concat({enc(kindID[e.kind]), (e.who or ""), enc(e.item), enc(e.count)}, ",") end
  end
  local last, n
  local function flush() if last then ages[#ages + 1] = last .. "," .. enc(n) end end
  for _, a in ipairs(scan.ages) do
    local value = enc(a[1]) .. "," .. enc(a[2])
    if value == last then n = n + 1 else flush(); last, n = value, 1 end
  end
  flush()
  return table.concat({ "1", enc(scan.log), enc(scan.at), scan.base and (":" .. scan.base:match(":(%w+)$")) or "", enc(scan.keep or 0), table.concat(rows, ";"), table.concat(ages, ";") }, "|")
end
function L.Decode(blob, now)
  if type(blob) ~= "string" or #blob > 4096 then return nil end
  local p = split(blob, "|")
  if #p ~= 7 or p[1] ~= "1" then return nil end
  local log, at, keep = dec(p[2]), dec(p[3]), dec(p[5])
  if not uint(log, L.MAX_TABS) or not uint(at, now + L.FUTURE_TOLERANCE) or not uint(keep, L.LOG_CAPACITY) then return nil end
  if p[4] ~= "" and (not p[4]:match("^:%w+$") or not dec(p[4]:sub(2)) or dec(p[4]:sub(2)) == 0) then return nil end
  if keep > 0 and p[4] == "" then return nil end
  local scan = { log = log, at = at, base = p[4] ~= "" and p[4] or nil, keep = keep, new = {}, ages = {} }
  if p[6] ~= "" then
    for _, raw in ipairs(split(p[6], ";")) do
      local f = split(raw, ",")
      local k = dec(f[1])
      if not k or not kinds[k] or (f[2] ~= "" and not validName(f[2])) then return nil end
      local money = log == 0
      local expected = money and 3 or (k == 3 and 6 or 4)
      if #f ~= expected then return nil end
      local item = money and 0 or dec(f[3])
      local amount = dec(f[money and 3 or 4])
      local tab, dest = log, 0
      if k == 3 then tab, dest = dec(f[5]), dec(f[6]) end
      if not uint(item, 10000000) or not uint(amount, 1000000000000) or not uint(tab, L.MAX_TABS) or not uint(dest, L.MAX_TABS) then return nil end
      if log > 0 and (k > 3 or item == 0 or amount == 0 or tab == 0 or (k == 3 and dest == 0)) then return nil end
      if money and k == 3 then return nil end
      local e = { kind = kinds[k], who = f[2] ~= "" and f[2] or nil, item = item, tab = tab, dest = dest }
      if money then e.copper = amount else e.count = amount end
      e.signature = fields(e)
      scan.new[#scan.new + 1] = e
      if #scan.new + keep > L.LOG_CAPACITY then return nil end
    end
  end
  if p[7] ~= "" then
    for _, raw in ipairs(split(p[7], ";")) do
      local f = split(raw, ","); if #f ~= 3 then return nil end
      local lo, hi, n = dec(f[1]), dec(f[2]), dec(f[3])
      if not uint(lo, 1000000) or not uint(hi, 1000000) or hi <= lo or not uint(n, L.LOG_CAPACITY) or n == 0 then return nil end
      for i = 1, n do scan.ages[#scan.ages + 1] = { lo, hi }; if #scan.ages > L.LOG_CAPACITY then return nil end end
    end
  end
  if #scan.ages ~= keep + #scan.new or #scan.ages == 0 then return nil end
  return scan
end

-- Cooperative reconciliation. Every potentially unbounded iteration yields a
-- work unit. No frame, sort of a whole history, or synchronous login pass.
function L.New(env)
  local C = { entries = {}, logs = {}, scans = {}, ordered = {}, counters = { ambiguous = 0, gaps = 0, rejected = 0 }, maxWork = 0, generation = 0 }
  env.db.ledger = env.db.ledger or { serial = 0 }
  local saved = env.db.ledger
  saved.serial = saved.serial or 0
  local queue, head, active = {}, 1, false
  local waiters, indexes, gapRows = {}, {}, {}
  local orderedRoot, latestScan, dirty, rebuilding, replay = nil, nil, false, false, nil
  C.replayCount = 0
  local tally = ns.Points.Tally(); C.tally = tally
  local wokenBy, wokenAt, readAt, packFailed
  -- Asleep, the ledger is one packed string of its rows (also saved, with a print
  -- of the records and evidence it was built from) and holds no table. A reader
  -- gets the rows back ("rows"); a new record replays every scan ("full").
  local mode, cold = "full", nil
  local used, sleepTimer, scheduleSleep, reload = false, false, nil, nil
  local idle = 0
  local printMemo, printCount, printStale
  local function currentPrint()
    if not env.records then return nil end
    local records = env.records()
    local n = 0
    for _ in pairs(records) do n = n + 1 end
    if printMemo and n == printCount and not printStale then return printMemo end
    local ids = {}
    for id in pairs(records) do ids[#ids + 1] = id end
    table.sort(ids)
    local evidence = env.evidence and env.evidence() or {}
    local a, b = 0, 0
    for _, id in ipairs(ids) do
      local p = evidence[id]
      local mark = id .. "|" .. (type(p) == "table" and ((p.trusted and "T" or "F") .. tostring(p.scanner or "") .. ">" .. tostring(p.voucher or "")) or "F>")
      a = (a * 33 + ns.Points.Checksum(id .. "=" .. records[id])) % 16777213
      for i = 1, #mark do b = (b * 131 + mark:byte(i)) % 16777199 end
    end
    printMemo, printCount, printStale = n .. ":" .. a .. ":" .. b .. ":" .. tostring(env.identityPrint or 0) .. ":r" .. L.RULES, n, false
    return printMemo
  end
  C.Print = currentPrint
  function C.Immutable() return mode ~= "full" end
  -- A row's first-sighting reference and its match signature repeat what the
  -- row already says, so the packed rows leave them out.
  local function unpackRows(text)
    local rows = ns.Points.Unpack(text)
    if not rows then return nil end
    for _, e in ipairs(rows) do
      if not e.gap then
        if e.ref == nil then e.ref = e.id end
        if e.signature == nil then e.signature = fields(e) end
      end
    end
    return rows
  end
  function C.Mode() return mode end
  local function step() coroutine.yield() end
  local function schedule(fn)
    queue[#queue + 1] = coroutine.create(fn)
    if active then return end
    active = true
    local function tick()
      local work = 0
      local started = ns.Points.Clock()
      while work < L.FRAME_STEPS and head <= #queue do
        local co = queue[head]
        local ok, err = coroutine.resume(co)
        if not ok then error(err) end
        work = work + 1
        if coroutine.status(co) == "dead" then head = head + 1 end
        if started and ns.Points.Clock() - started >= ns.Points.FRAME_MS then break end
      end
      tally.Time("one step of a replay", started)
      C.maxWork = math.max(C.maxWork, work)
      if head <= #queue then env.after(0, tick)
      elseif dirty and not rebuilding then
        -- Coalesce a batch of out-of-order receipts into ONE canonical replay.
        dirty, rebuilding = false, true
        queue[#queue + 1] = coroutine.create(function() replay(); rebuilding = false end)
        env.after(0, tick)
      else queue, head, active = {}, 1, false; scheduleSleep(); if env.changed then env.changed() end end
    end
    env.after(0, tick)
  end
  function C.Busy() return active end
  function C.View()
    if not env.inGuild() or saved.guild ~= env.guild() then return nil, "guild unavailable" end
    if active then return nil, "reconciling" end
    if mode == "cold" then
      local started = ns.Points.Clock()
      local rows = unpackRows(cold.rows)
      if not rows then reload(); return nil, "reconciling" end
      rawset(C, "entries", rows); mode = "rows"
      wokenBy, wokenAt = ns.Points.Caller(), env.now()
      tally.Add("wakes", "a wake", started)
    end
    used = true; idle = 0; scheduleSleep()
    readAt = env.now()
    return C.entries, C.generation
  end
  -- A scan's rows are its base's last kept rows plus its own new rows. They are
  -- pure functions of the scan and its base, so only a scan nothing builds on
  -- yet keeps them; any other scan rebuilds them when a replay asks.
  local rowsOf
  local function buildRows(id, s, base)
    local rows = {}
    if base then
      local held = rowsOf(base)
      for i = #held - s.keep + 1, #held do rows[#rows + 1] = clone(held[i]); step() end
    end
    for i, e in ipairs(s.new) do rows[#rows + 1] = clone(e); step() end
    for i, e in ipairs(rows) do
      e.lo = s.at - s.ages[i][2] * 3600.0; e.hi = s.at - s.ages[i][1] * 3600.0
      e.signature = fields(e); e.ref = id .. "/" .. i; step()
    end
    return rows
  end
  rowsOf = function(s)
    if not s.rows then s.rows = buildRows(s.id, s, s.base and C.scans[s.base]) end
    return s.rows
  end
  local function addScan(id, s)
    local base
    if s.base then
      base = C.scans[s.base]
      if not base or not base.resolved then return false end
      if base.log ~= s.log or base.at > s.at or s.keep > base.count then C.counters.rejected = C.counters.rejected + 1; return "invalid" end
    end
    s.rows = buildRows(id, s, base)
    s.count, s.resolved = #s.rows, true
    return true
  end
  -- A new scan builds on one of the newest few. Those keep their rows.
  local KEEP_ROWS = 8
  local function releaseRows()
    for i = 1, #C.ordered - KEEP_ROWS do
      local s = C.scans[C.ordered[i]]; if s then s.rows = nil end; step()
    end
  end
  local function apply(s)
    local known = C.logs[s.log] or {}; C.logs[s.log] = known
    local rows, best, choices, overlap = rowsOf(s), nil, 0, -1
    local involved = {}
    -- Search backwards; eliminate mismatches on the first field/time comparison.
    -- Any position with >=1 overlap is possible; containment handles old sightings.
    local signatures = indexes[s.log] or {}; indexes[s.log] = signatures
    local candidates = {}
    -- Every positive-offset overlap includes the incoming first row. The index
    -- enumerates ALL possible matches, even far from the current tail.
    local positions = signatures[nameless(rows[1])] or {}
    for i = #positions, 1, -1 do candidates[#candidates + 1] = positions[i]; step() end
    -- Also consider scans containing a prefix of the known sequence.
    if known[1] then
      for i = 2, #rows do if compatible(known[1], rows[i]) then candidates[#candidates + 1] = 2 - i end end
    end
    for _, start in ipairs(candidates) do
      local hits, good = 0, true
      for i, e in ipairs(rows) do
        local k = known[start + i - 1]
        if k then
          if not compatible(k, e) then good = false; break end
          hits = hits + 1
        end
        step()
      end
      if good and hits > 0 then
        choices = choices + 1
        for i = math.max(1, start), math.min(#known, start + #rows - 1) do involved[i] = true; step() end
        if hits > overlap or (hits == overlap and (not best or start > best)) then overlap, best = hits, start end
      end
      step()
    end
    local front = known[1] and math.floor(known[1].logOrder / SEGMENT) or 0
    local back = known[1] and math.floor(known[#known].logOrder / SEGMENT) or 0
    if not best then
      best = #known + 1
      if #known > 0 and #rows == L.LOG_CAPACITY then
        C.counters.gaps = C.counters.gaps + 1
        front = front + 1
        -- Missing entries lie between the newest row already known and the
        -- oldest row of this scan. Appended before the scan's rows, so the
        -- list shows it below them when the times are equal.
        local since
        for _, e in ipairs(known) do since = math.max(since or e.hi, e.hi); step() end
        local gap = { id = s.id .. "/gap", kind = "gap", tab = s.log, lo = rows[1].lo, hi = rows[1].hi, since = since, gap = true, logOrder = front * SEGMENT }
        for _, row in ipairs(rows) do lower(gap, row) end
        C.entries[#C.entries + 1] = gap
        gapRows[s.log .. ":" .. front] = gap
        -- Rows are newest first: the unconnected newer block goes in front, so
        -- the next scan can line up with it.
        best = 1 - #rows
      end
    end
    -- Distinct consistent offsets, including shorter overlaps in identical runs,
    -- are counted separately below; best always adds the fewest rows.
    local ambiguous = choices > 1 or s.alternatives == true
    if ambiguous then
      C.counters.ambiguous = C.counters.ambiguous + 1
      for i in pairs(involved) do known[i].ambiguous = true; step() end
    end
    local added = 0
    if best < 1 then
      local prefix, oldCount = 1 - best, #known
      added = prefix
      for i = oldCount, 1, -1 do local e = known[i]; known[i + prefix] = e; e.logOrder = e.logOrder + prefix; step() end
      for i = 1, prefix do known[i] = nil end
      signatures = {}; indexes[s.log] = signatures
      for i = prefix + 1, oldCount + prefix do
        local signature = nameless(known[i])
        signatures[signature] = signatures[signature] or {}; signatures[signature][#signatures[signature] + 1] = i; step()
      end
      best = 1
    end
    for i, row in ipairs(rows) do
      local pos = best + i - 1
      local held = known[pos]
      if held then
        held.lo, held.hi = math.max(held.lo, row.lo), math.min(held.hi, row.hi)
        held.aliases[row.ref] = true
        if held.who == nil and row.who then held.who = row.who; held.signature = fields(held) end
        if held.kind == "withdraw" and row.kind == "repair" then held.kind = "repair"; held.signature = fields(held) end
        held.ambiguous = held.ambiguous or ambiguous
        lower(gapRows[s.log .. ":" .. math.floor(held.logOrder / SEGMENT)], held)
      else
        local e = clone(row); e.logOrder = pos + (pos <= added and front or back) * SEGMENT; e.id = row.ref; e.aliases = { [row.ref] = true }; e.ambiguous = ambiguous
        known[pos] = e; C.entries[#C.entries + 1] = e
        lower(gapRows[s.log .. ":" .. math.floor(e.logOrder / SEGMENT)], e)
        local signature = nameless(e)
        signatures[signature] = signatures[signature] or {}
        signatures[signature][#signatures[signature] + 1] = pos
      end
      step()
    end
  end
  local function before(a, b) return a.at < b.at or a.at == b.at and a.id < b.id end
  local function height(node) return node and node.height or 0 end
  local function update(node) node.height = math.max(height(node.left), height(node.right)) + 1; return node end
  local function left(node)
    local top = node.right; node.right = top.left; top.left = update(node); return update(top)
  end
  local function right(node)
    local top = node.left; node.left = top.right; top.right = update(node); return update(top)
  end
  local function insert(root, node)
    step()
    if not root then node.height = 1; return node end
    if before(node, root) then root.left = insert(root.left, node) else root.right = insert(root.right, node) end
    update(root)
    local balance = height(root.left) - height(root.right)
    if balance > 1 then
      if height(root.left.left) < height(root.left.right) then root.left = left(root.left) end
      return right(root)
    elseif balance < -1 then
      if height(root.right.right) < height(root.right.left) then root.right = right(root.right) end
      return left(root)
    end
    return root
  end
  replay = function()
    C.entries, C.logs, C.ordered, indexes, gapRows = {}, {}, {}, {}, {}
    C.counters.ambiguous, C.counters.gaps = 0, 0
    local stack, node = {}, orderedRoot
    while node or #stack > 0 do
      while node do stack[#stack + 1] = node; node = node.left; step() end
      node = table.remove(stack)
      C.ordered[#C.ordered + 1] = node.id
      if node.resolved then apply(node) end
      node = node.right; step()
    end
    releaseRows()
    C.generation, C.replayCount = C.generation + 1, C.replayCount + 1
  end
  local function resolveActors(scan)
    if not env.resolve then return true end
    for _,row in ipairs(scan.new)do if row.who then
      local key,why=env.resolve(row.who)
      if why=="ambiguous"then C.counters.ambiguous=C.counters.ambiguous+1;C.counters.rejected=C.counters.rejected+1;return false end
      row.who=key or row.who;row.signature=fields(row)
    end end
    return true
  end
  function C.Accept(id, blob, now)
    if not env.inGuild() or not env.guild() or saved.guild ~= env.guild() then C.counters.rejected = C.counters.rejected + 1; return false end
    if not validID(id) then C.counters.rejected = C.counters.rejected + 1; return false end
    local scan = L.Decode(blob, now)
    if scan and scan.base then
      local owner, serial = id:match("^(.-):(%w+)$")
      local baseSerial = scan.base:sub(2)
      if not dec(serial) or not dec(baseSerial) or dec(baseSerial) >= dec(serial) then return false end
      scan.base = owner .. ":" .. baseSerial
    end
    if scan and not resolveActors(scan)then return false end
    if not scan or (scan.base and scan.base == id) then C.counters.rejected = C.counters.rejected + 1; return false end
    local base = scan.base and C.scans[scan.base]
    if base and (base.log ~= scan.log or base.at > scan.at) then C.counters.rejected = C.counters.rejected + 1; return false end
    return true
  end
  local receive
  -- Every saved record again, exactly as a session start feeds them.
  reload = function()
    mode, cold, saved.cache = "full", nil, nil
    rawset(C, "entries", {})
    C.logs, C.scans, C.ordered, indexes, waiters, gapRows = {}, {}, {}, {}, {}, {}
    orderedRoot, latestScan, dirty = nil, nil, false
    C.counters.ambiguous, C.counters.gaps = 0, 0
    local rejected = C.counters.rejected
    for id, blob in pairs(env.records()) do if C.Accept(id, blob, env.now()) then receive(id, blob) end end
    C.counters.rejected = rejected
  end
  function C.Receive(id, blob)
    if mode ~= "full" then
      -- A saved record the cached rows were built from.
      if cold.print == currentPrint() then return end
      if env.beforeChange then env.beforeChange() end
      return reload()
    end
    receive(id, blob)
  end
  -- Evidence does not change a row. Asleep, only the print moves.
  function C.EvidenceChanged()
    printStale = true
    if mode ~= "full" and cold then cold.print = currentPrint() end
  end
  receive = function(id, blob)
    schedule(function()
      if C.scans[id] then return end
      local s = L.Decode(blob, env.now());if s and not resolveActors(s)then return end; if not s then C.counters.rejected = C.counters.rejected + 1; return end
      if s.base then s.base = id:match("^(.-):") .. s.base end
      s.id = id; C.scans[id] = s
      -- AVL insertion is logarithmic even for reverse-ordered saved variables.
      local append = not latestScan or before(latestScan, s)
      if append then latestScan = s end
      orderedRoot = insert(orderedRoot, s)
      C.ordered[#C.ordered + 1] = id
      local resolved = addScan(id, s)
      if not resolved then
        waiters[s.base] = waiters[s.base] or {}; waiters[s.base][#waiters[s.base] + 1] = id
      end
      local pending, keys, index = false, { id }, 1
      while index <= #keys do
        local key = keys[index]; index = index + 1
        for _, child in ipairs(waiters[key] or {}) do
          if addScan(child, C.scans[child]) == true then pending = true; keys[#keys + 1] = child end
          step()
        end
        waiters[key] = nil; step()
      end
      if not dirty and append and resolved == true and not pending then
        apply(s); C.generation = C.generation + 1
        local old = C.scans[C.ordered[#C.ordered - KEEP_ROWS]]; if old then old.rows = nil end
      else dirty = true end
    end)
  end
  local function sleep()
    if mode == "cold" or active or not env.records or not (ns.Points and ns.Points.Pack) then return end
    local started = ns.Points.Clock()
    if mode == "full" then
      for _, e in ipairs(C.entries) do
        if not e.gap then
          if e.ref == e.id then e.ref = nil end
          if e.signature == fields(e) then e.signature = nil end
        end
      end
      local rows = ns.Points.Pack(C.entries)
      if not rows then
        for _, e in ipairs(C.entries) do if not e.gap then e.ref = e.ref or e.id; e.signature = e.signature or fields(e) end end
        packFailed = true
        return
      end
      packFailed = false
      cold = { print = currentPrint(), rows = rows, sum = ns.Points.Checksum(rows), ambiguous = C.counters.ambiguous, gaps = C.counters.gaps }
      saved.cache = cold
    end
    mode = "cold"
    rawset(C, "entries", nil)
    C.logs, C.scans, C.ordered, indexes, waiters, gapRows = {}, {}, {}, {}, {}, {}
    orderedRoot, latestScan = nil, nil
    tally.Add("parks", "a park", started)
  end
  C.Sleep = sleep
  -- For /ph mem: parked, or awake and why.
  function C.Status()
    if mode == "cold" then return ("parked (%d KB as one text)"):format(math.floor(#cold.rows / 1024 + .5)) end
    if active then return "awake: busy (a replay is running)" end
    if C.BankIsOpen() then return "awake: the guild bank is open" end
    if env.keepAwake and env.keepAwake() then return "awake: the window is open" end
    if not env.sleeps or not env.records then return "awake: parking is off" end
    if packFailed then return "awake: pack failed" end
    local now = env.now()
    local by = wokenBy and (" (woken %d s ago by %s)"):format(now - (wokenAt or now), wokenBy) or ""
    if readAt then return ("awake: read %d s ago%s"):format(now - readAt, by) end
    return "awake: rows not packed yet" .. by
  end
  local bankOpen = function() return false end
  function C.BankIsOpen() return bankOpen() == true end
  scheduleSleep = function()
    if sleepTimer or not env.sleeps then return end
    sleepTimer = true
    env.after(L.SLEEP_DELAY, function()
      sleepTimer = false
      if mode == "cold" then return end
      if active or used then used = false; idle = 0; scheduleSleep(); return end
      -- Held awake by an open window or bank with nothing reading: a few more
      -- tries, then the next use or C.Rest starts the timer again.
      idle = idle + 1
      if bankOpen() or env.keepAwake and env.keepAwake() then if idle <= L.SLEEP_TRIES then scheduleSleep() end; return end
      sleep()
    end)
  end
  -- Called on routine events: restart the sleep timer if the rows are awake.
  function C.Rest() if mode ~= "cold" then idle = 0; scheduleSleep() end end
  -- A reader of the rows field itself wakes them the same way View does.
  setmetatable(C, { __index = function(_, key)
    if key == "entries" and mode == "cold" then
      local started = ns.Points.Clock()
      local rows = unpackRows(cold.rows) or {}
      rawset(C, "entries", rows); mode = "rows"; used = true; idle = 0; scheduleSleep()
      wokenBy, wokenAt, readAt = ns.Points.Caller(), env.now(), env.now()
      tally.Add("wakes", "a wake", started)
      return rows
    end
  end })
  -- The saved rows stand while the records, evidence and roster names they were
  -- built from are the ones in the file now. Anything else replays every scan.
  do
    local c = saved.cache
    if env.records and type(c) == "table" and type(c.rows) == "string" and c.print == currentPrint() and c.sum == ns.Points.Checksum(c.rows) then
      cold, mode = c, "cold"
      rawset(C, "entries", nil)
      C.counters.ambiguous, C.counters.gaps = tonumber(c.ambiguous) or 0, tonumber(c.gaps) or 0
      C.generation = 1
    else saved.cache = nil end
  end
  -- Raw API diagnostic preserves nil positions and unconsumed extra values.
  local function packed(...)
    local out = { n = select("#", ...) }
    for i = 1, out.n do local v = select(i, ...); out[i] = { type = type(v), value = (type(v) == "function" or type(v) == "userdata" or type(v) == "thread") and tostring(v) or v } end
    return out
  end
  local open, session, last, requested = false, 0, {}, nil
  bankOpen = function() return open end
  local function allowed() return open and (not env.isOpen or env.isOpen()) and env.shareOn() and env.inGuild() and saved.guild == env.guild() and not env.inCombat() and not env.isLocked() end
  local rereads = {}
  local function read(log, again)
    if not allowed() then return end
    -- A second read is already due; it will see whatever this one would.
    if not again and rereads[log] == session then return end
    local n
    if log == 0 then n = env.moneyCount() else n = env.itemCount(log) end
    if not uint(n, L.LOG_CAPACITY) or n == 0 then return end
    local rows, ages = {}, {}
    for i = n, 1, -1 do
      local r = log == 0 and packed(env.moneyRow(i)) or packed(env.itemRow(log, i))
      local function v(p) return r[p] and r[p].value end
      local e = { kind = v(1), who = v(2), tab = log, dest = 0, item = 0 }
      local y, m, d, h
      if log == 0 then e.copper = v(3); y, m, d, h = v(4), v(5), v(6), v(7)
      else
        e.item = tonumber(tostring(v(3)):match("item:(%d+)")); e.count = v(4)
        if e.kind == "move" then e.tab, e.dest = v(5), v(6) end
        y, m, d, h = v(7), v(8), v(9), v(10)
      end
      local a, b = L.AgeBounds(y, m, d, h)
      if not kindID[e.kind] or (e.who ~= nil and not validName(e.who)) or not a or not uint(e.item, 10000000) or not uint(e.count or e.copper, 1000000000000) or not uint(e.tab, L.MAX_TABS) or not uint(e.dest, L.MAX_TABS) or (e.kind == "move" and (e.tab == 0 or e.dest == 0)) then C.counters.rejected = C.counters.rejected + 1; return end
      e.signature = fields(e); rows[#rows + 1] = e; ages[#ages + 1] = { a, b }
    end
    if not again then
      for _, e in ipairs(rows) do
        if e.who == nil then
          local token = session
          rereads[log] = token
          env.after(L.QUERY_GAP, function()
            if session == token then rereads[log] = nil; read(log, true) end
          end)
          return
        end
      end
    end
    for i, e in ipairs(rows) do
      e.lo, e.hi = env.now() - ages[i][2] * 3600.0, env.now() - ages[i][1] * 3600.0
    end
    local previous, keep = last[log], 0
    if previous then
      for k = math.min(#previous.rows, #rows), 1, -1 do
        local ok = true
        for i = 1, k do
          local old = previous.rows[#previous.rows - k + i]
          -- A kept row is read back from the base, so a base row without a name
          -- cannot stand in for a sighting that now has one.
          if not compatible(old, rows[i]) or (old.who == nil and rows[i].who ~= nil)
            or (old.kind == "withdraw" and rows[i].kind == "repair") then ok = false; break end
        end
        if ok then keep = k; break end
      end
    end
    local unchanged = previous and keep == #rows and keep == #previous.rows
    if unchanged then
      for i, e in ipairs(rows) do
        local old = previous.rows[i]
        if not old.lo or e.lo > old.lo or e.hi < old.hi then unchanged = false; break end
      end
      if unchanged then return end
    end
    for i = 1, keep do
      local e, old = rows[i], previous.rows[#previous.rows - keep + i]
      e.lo, e.hi = math.max(e.lo, old.lo), math.min(e.hi, old.hi)
      if e.who == nil and old.who then e.who = old.who; e.signature = fields(e) end
      if old.kind == "repair" then e.kind = "repair"; e.signature = fields(e) end
    end
    local fresh = {}; for i = keep + 1, #rows do fresh[#fresh + 1] = rows[i] end
    local s = { log = log, at = env.now(), base = keep > 0 and previous.id or nil, keep = keep, new = fresh, ages = ages }
    local blob = L.Encode(s)
    -- Avoid recording an identical sighting at the same instant.
    if previous and previous.blob == blob then return end
    saved.serial = saved.serial + 1
    local id = env.me .. ":" .. enc(saved.serial)
    if C.Accept(id, blob, env.now()) and env.put(id, blob) then last[log] = { id = id, rows = rows, blob = blob } end
  end
  local round, dirty = false, false
  local function startRound()
    if not allowed() or round then return false end
    round, dirty, requested = true, false, nil
    local token, list = session, {}
    local n = env.numTabs()
    if not uint(n, L.MAX_TABS) then round = false; return false end
    for tab = 1, n do local _, _, view = env.tabInfo(tab); if view then list[#list + 1] = tab end end
    list[#list + 1] = 0
    for i, log in ipairs(list) do
      env.after((i - 1) * L.QUERY_GAP, function()
        if session ~= token or not allowed() then return end
        requested = log
        env.query(log == 0 and (env.maxTabs or L.MAX_TABS) + 1 or log)
        env.after(L.QUERY_GAP, function() if session == token then read(log) end end)
      end)
    end
    env.after(#list * L.QUERY_GAP, function()
      if session ~= token then return end
      round = false
      if dirty and allowed() then startRound() end
    end)
    return true
  end
  function C.Open()
    open, session, round, dirty = true, session + 1, false, false
    return startRound()
  end
  function C.Loaded(event)
    if not allowed() then return end
    if event == "GUILDBANKLOG_UPDATE" then
      if requested ~= nil then read(requested) end
    elseif event == "GUILDBANKBAGSLOTS_CHANGED" or event == "GUILDBANK_UPDATE_MONEY" or event == "GUILDBANK_UPDATE_TABS" then
      dirty = requested ~= nil
      if not round then startRound() end
    end
  end
  function C.SettingChanged()
    session, round, dirty, requested = session + 1, false, false, nil
    if open and allowed() then startRound() end
  end
  function C.Close()
    open, session, requested, round, dirty = false, session + 1, nil, false, false
  end
  function C.Debug()
    if not allowed() then return false end
    local debug = { at = env.now(), items = {}, money = {} }
    local tab = env.currentTab()
    for i = 1, math.min(5, env.itemCount(tab) or 0) do debug.items[i] = packed(env.itemRow(tab, i)) end
    for i = 1, math.min(5, env.moneyCount() or 0) do debug.money[i] = packed(env.moneyRow(i)) end
    saved.debug = debug
    env.print("Raw returns: PlaceholderDB.ledger.debug in _forever_/WTF/Account/<account>/SavedVariables/Placeholder.lua after logout or /reload")
    return true
  end
  function C.GuildChanged()
    local guild = env.inGuild() and env.guild() or nil
    if guild and not saved.guild then saved.guild = guild end
    -- Selection belongs to Core's confirmed guild transaction, never a wipe.
    if not guild or saved.guild~=guild then C.Close();return false end
  end
  return C
end

-- Pure queries consume the materialized entries and return copies, never frames.
local function matches(e, q, ctx)
  if q.kind and e.kind ~= q.kind or q.tab and e.tab ~= q.tab or q.member and e.who ~= q.member or q.item and e.item ~= q.item then return false end
  -- Date filters intersect the possible-time interval rather than invent a timestamp.
  if q.from and e.hi < q.from or q.to and e.lo > q.to then return false end
  if q.text then
    local name = e.item and e.item > 0 and ctx and ctx.itemName and ctx.itemName(e.item) or (e.copper and "gold money" or "Item #" .. tostring(e.item or 0))
    if not (string.lower((e.who or "") .. " " .. e.kind .. " " .. name .. " " .. tostring(e.item or "")):find(string.lower(q.text), 1, true)) then return false end
  end
  return true
end
function L.Entries(entries, q, ctx)
  q = q or {}; local matchesList, out = {}, {}
  for i, e in ipairs(entries) do
    if matches(e, q, ctx) then matchesList[#matchesList + 1] = { entry = e, ordinal = i } end
  end
  -- Latest possible date first; overlapping intervals are explicitly approximate.
  -- Equal intervals use the ledger's deterministic discovery order.
  table.sort(matchesList, function(a, b)
    local x, y = a.entry, b.entry
    return x.hi > y.hi or x.hi == y.hi and (x.lo > y.lo or x.lo == y.lo and a.ordinal > b.ordinal)
  end)
  for i = (q.offset or 0) + 1, math.min(#matchesList, (q.offset or 0) + (q.limit or #matchesList)) do
    local row = clone(matchesList[i].entry)
    if row.item and row.item > 0 then
      local name = ctx and ctx.itemName and ctx.itemName(row.item)
      row.name, row.resolved = name or ("Item #" .. row.item), name ~= nil
    end
    out[#out + 1] = row
  end
  return out, #matchesList
end
function L.Money(entries, q, closingBalance)
  local out, balance, money = {}, closingBalance, {}
  for i, e in ipairs(entries) do
    if e.copper or (e.gap and e.tab == 0) then money[#money + 1] = { entry = e, order = e.logOrder or i } end
  end
  table.sort(money, function(a, b) return a.order > b.order end)
  for _, r in ipairs(money) do
    local e = r.entry
    if e.gap then
      balance = nil
      if matches(e, q or {}) then out[#out + 1] = clone(e) end
    else
      local row = clone(e); row.balance = balance
      if balance ~= nil then
        if e.kind == "deposit" or e.kind == "depositSummary" then balance = balance - e.copper
        elseif e.kind == "withdraw" or e.kind == "repair" or e.kind == "withdrawForTab" or e.kind == "buyTab" then balance = balance + e.copper
        elseif e.kind ~= "unlockTab" then balance = nil end
      end
      if matches(e, q or {}) then out[#out + 1] = row end
    end
  end
  return out
end
function L.Totals(entries, q)
  local out = {}
  for _, e in ipairs(entries) do
    if e.who and matches(e, q or {}) and (e.kind == "deposit" or e.kind == "withdraw") then
      local m = out[e.who] or { deposited = {}, withdrawn = {}, goldDeposited = 0, goldWithdrawn = 0 }; out[e.who] = m
      if e.copper then
        local key = e.kind == "deposit" and "goldDeposited" or "goldWithdrawn"; m[key] = m[key] + e.copper
      else local bag = e.kind == "deposit" and m.deposited or m.withdrawn; bag[e.item] = (bag[e.item] or 0) + e.count end
    end
  end
  return out
end
function L.Leaderboard(entries, q, value, ctx)
  local totals, out = {}, {}
  value = value or function(e) return e.copper or ((ctx and ctx.vendorValue and ctx.vendorValue(e.item) or 0) * (e.count or 0)) end
  for _, e in ipairs(entries) do if e.kind == "deposit" and e.who and matches(e, q or {}, ctx) then totals[e.who] = (totals[e.who] or 0) + value(e) end end
  for name, score in pairs(totals) do out[#out + 1] = { name = name, value = score } end
  table.sort(out, function(a, b) return a.value > b.value or a.value == b.value and a.name < b.name end)
  return out
end
function L.Dates(entries)
  local first, last
  for _, e in ipairs(entries) do if not e.gap then first = math.min(first or e.lo, e.lo); last = math.max(last or e.hi, e.hi) end end
  return first, last
end
-- Cursor is a durable set of observation aliases, rather than an ordinal which
-- would shift on a late old scan. Caller persists the returned cursor with awards.
function L.Since(entries, cursor)
  local seen, out = {}, {}
  if type(cursor) == "string" then
    local found = false
    for _, e in ipairs(entries) do
      seen[e.id] = true
      for alias in pairs(e.aliases or {}) do seen[alias] = true end
      if e.id == cursor or (e.aliases and e.aliases[cursor]) then found = true; break end
    end
    if not found then return nil, "unknown entry" end
  else
    for key in pairs(cursor or {}) do seen[key] = true end
  end
  for _, e in ipairs(entries) do
    if not e.gap then
      local held = seen[e.id]
      for alias in pairs(e.aliases or {}) do if seen[alias] then held = true end end
      if not held then out[#out + 1] = clone(e) end
      seen[e.id] = true; for alias in pairs(e.aliases or {}) do seen[alias] = true end
    end
  end
  return out, seen
end
do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["BankLedger.lua"]=true end
do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["BankLedger.lua"]=true end
do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["BankLedger.lua"]=true end
return L
