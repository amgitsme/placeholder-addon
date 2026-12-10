-- Sync core. Sync.New(env) builds one client. The WoW wrapper (Core.lua) passes the
-- real clock, timers, roster and AceComm transport; the tests pass fakes.
--
-- env.me            string  own character name
-- env.addonVersion  string
-- env.db            table   saved store; env.db.datasets[name].records is kept
-- env.now()         integer server time
-- env.after(s, fn)  one-shot timer
-- env.random(lo,hi) integer
-- env.isLocked()    true while chat messaging is locked down
-- env.online(name)  optional; false when the guild roster shows name offline or absent
-- env.clock()       optional; seconds, for the "player not found" line
-- env.transmit(dist, target, text, onChunk, entry)
--                   sends text through AceComm; onChunk(entry, sent, total, didSend)
local addonName, ns = ...
local Protocol = ns.Protocol

local Sync = {}
ns.SyncModule = Sync

local PREFIX = "PLACEHOLDER"
local PROTOCOL = Protocol.MAJOR
local BROADCAST_GAP = 30     -- seconds between own-change broadcasts per dataset
local LOCK_POLL = 5          -- seconds between lockdown checks while a queue waits
local RETRY_BACKOFF = 5      -- seconds before a lockdown-refused send is retried once
local NOT_FOUND_WINDOW = 5   -- seconds a "player not found" line is ours after a whisper

Sync.PREFIX = PREFIX

function Sync.New(env)
  local S = {
    env = env,
    me = env.me,
    datasets = {},
    roster = {},
    queues = { GUILD = {}, WHISPER = {} },
    inFlight = {},
    pendingNeed = {},
    lastBroadcast = {},
    broadcastArmed = {},
    helloArmed = false,
    pollArmed = false,
    counters = { ambiguous = 0, sent = 0, failed = 0, ignoredNewer = 0, ignoredRoster = 0, ignoredCodec = 0, refused = 0, requeued = 0, dropped = 0 },
    lastSync = nil,
  }
  env.db = env.db or {}
  env.db.datasets = env.db.datasets or {}
  env.db.provenance = env.db.provenance or {}

  S.identity=env.identity or ns.Identity.New({},env.realm)
  S.peers={}
  local identityAccess={realm=env.realm}
  function S.Resolve(raw)
    if not env.identity then identityAccess.roster=S.roster;S.identity=ns.Identity.ForAccess(identityAccess)end
    return S.identity.Resolve(raw)
  end
  function S.Target(key)return S.peers[key]or key end
  local function persist(name) return env.db.datasets[name] end

  -- Datasets -------------------------------------------------------------------

  function S.RegisterDataset(name, opts)
    if ns.Errors then opts=ns.Errors.Callbacks("dataset:"..name,opts)end
    local store = persist(name)
    if not store then
      env.db.datasets[name] = {}
      store = env.db.datasets[name]
    end
    S.datasets[name] = { ownOwner = opts.ownOwner, acceptRecord = opts.acceptRecord, getOwn = opts.getOwn, onChange = opts.onChange or function() end, records = store }
  end

  -- A scoped dataset owns its record and recipient policy. It shares the
  -- normal authenticated envelopes, queues, lockdown handling and transport.
  function S.RegisterScoped(name, opts)
    if ns.Errors then opts=ns.Errors.Callbacks("dataset:"..name,opts)end
    if persist(name)==nil then env.db.datasets[name]={}end
    opts.kind="scoped"
    opts.records=persist(name)
    S.datasets[name]=opts
    return opts.records
  end

  function S.ScopedSend(name, key, payload, target)
    S.Enqueue(target and "WHISPER" or "GUILD", target, "DATA:"..name..":"..key, {
      v=PROTOCOL, t="DATA", s=S.me, r=target, d=name, p=payload,
    })
  end

  local function scopedNeed(name, ds, peer, reply)
    S.Enqueue("WHISPER", peer, "NEED:"..name, {
      v=PROTOCOL, t="NEED", s=S.me, r=peer, d=name,
      p={ have=ds.inventory(peer), reply=reply },
    })
  end

  -- Separately named add-only kind. Its payloads use the existing DATA/NEED/HELLO
  -- envelopes; old clients ignore the unknown dataset (and never see records).
  -- Indexing, inventories and receipt are cooperatively scheduled, not login loops.
  local SET_BUDGET, SET_BATCH, SET_BUCKETS = 4, 8, 64
  Sync.SET_BUDGET, Sync.SET_BATCH = SET_BUDGET, SET_BATCH
  local function hash(text)
    local h = 0
    for i = 1, #text do h = (h * 33 + text:byte(i)) % 16777213 end
    return h
  end
  local jobs, jobHead, working = {}, 1, false
  S.setMaxWork = 0
  local function work(fn)
    jobs[#jobs + 1] = fn
    if working then return end
    working = true
    local function tick()
      local n = 0
      while n < SET_BUDGET and jobHead <= #jobs do
        local f = jobs[jobHead]; jobHead = jobHead + 1
        f(); n = n + 1
      end
      S.setMaxWork = math.max(S.setMaxWork, n)
      if jobHead <= #jobs then env.after(0, tick)
      else jobs, jobHead, working = {}, 1, false end
    end
    env.after(0, tick)
  end
  local function index(ds, id, blob)
    local bucket = hash(id) % SET_BUCKETS + 1
    ds.buckets[bucket][#ds.buckets[bucket] + 1] = id
    ds.sum = (ds.sum + hash(id .. "=" .. blob)) % 16777213
    ds.count = ds.count + 1
  end
  function S.RegisterAddOnly(name, opts)
    if ns.Errors then opts=ns.Errors.Callbacks("dataset:"..name,opts)end
    local store = persist(name) or {}
    env.db.datasets[name] = store
    local ds = { kind = "addOnly", records = store, buckets = {}, sum = 0, count = 0,
      scope = opts.scope or function() return "" end, accept = opts.accept, withSender = opts.withSender,
      onProvenance = opts.onProvenance or function() end,
      inventoryHas = opts.inventoryHas, needEvidence = opts.needEvidence, canRelay = opts.canRelay, onAdd = opts.onAdd or function() end, ready = false, epoch = 0 }
    for i = 1, SET_BUCKETS do ds.buckets[i] = {} end
    if ds.withSender then env.db.provenance[name] = env.db.provenance[name] or {}; ds.provenance = env.db.provenance[name] end
    S.datasets[name] = ds
    local key
    local function load()
      if ds.records ~= store then return end
      local id, blob = next(store, key); key = id
      if not id then ds.ready = true; S.Hello(); return end
      -- Keep refused saved records recoverable without advertising or applying them.
      if ds.withSender then
        local marker = { kind = "saved", provenance = ds.provenance[id] }
        local ok, evidence = ds.accept(id, blob, env.now(), marker)
        if not ok then S.counters.refused = S.counters.refused + 1;work(load);return end
        ds.provenance[id] = evidence or ds.provenance[id]
      end
      index(ds, id, blob);if ds.withSender then ds.onAdd(id,blob,ds.provenance[id])else ds.onAdd(id,blob)end;work(load)
    end
    if next(store) then work(load) else ds.ready = true end
  end
  local function setDigest(ds) return ds.scope() .. "|" .. tostring(ds.count) .. ":" .. tostring(ds.sum) end
  function S.AddOnlyPut(name, id, blob, broadcast, source)
    if env.canUse and not env.canUse()then return false end
    local ds = S.datasets[name]
    if not ds or ds.kind ~= "addOnly" then return false end
    if type(id) ~= "string" or #id > 64 or not id:match("^[^:%c]+:%w+$") or type(blob) ~= "string" or #blob > 4096 then
      S.counters.refused = S.counters.refused + 1; return false
    end
    local held = ds.records[id]
    if held then
      if held ~= blob then S.counters.refused = S.counters.refused + 1
      elseif ds.withSender then
        local ok, evidence = ds.accept(id, blob, env.now(), source or { kind = "local", sender = S.me })
        if not ok then S.counters.refused = S.counters.refused + 1
        elseif evidence then
          local old = ds.provenance[id]
          local same = type(old)=="table" and type(evidence)=="table"
          if same then
            for k,v in pairs(old)do if evidence[k]~=v then same=false;break end end
            for k,v in pairs(evidence)do if old[k]~=v then same=false;break end end
          end
          if same then S.counters.refused=S.counters.refused+1;return false end
          ds.provenance[id] = evidence
          ds.onProvenance(id, blob, evidence, old)
        end
      end
      return false
    end
    if not ds.ready then
      local epoch = ds.epoch
      work(function() if ds.epoch == epoch then S.AddOnlyPut(name, id, blob, broadcast, source) end end); return true
    end
    local ok, evidence
    if ds.withSender then ok, evidence = ds.accept(id, blob, env.now(), source or { kind = "local", sender = S.me })
    else ok = ds.accept(id, blob, env.now()) end
    if not ok then S.counters.refused = S.counters.refused + 1; return false end
    if name=="points"and env.beforePointsChange then env.beforePointsChange()end
    if ds.withSender then ds.provenance[id] = evidence end
    ds.records[id] = blob; index(ds, id, blob);if ds.withSender then ds.onAdd(id,blob,evidence)else ds.onAdd(id,blob)end
    if broadcast then
      S.Enqueue("GUILD", nil, "SET:" .. name .. ":" .. id, {
        v = PROTOCOL, t = "DATA", s = S.me, d = name, p = { scope = ds.scope(), set = { id, blob } },
      })
    end
    return true
  end
  function S.ClearAddOnly(name)
    if name=="points"or env.canUse then return false end -- no production reset action exists
    local ds = S.datasets[name]
    if not ds or ds.kind ~= "addOnly" then return end
    ds.epoch = ds.epoch + 1
    ds.records, ds.sum, ds.count, ds.buckets, ds.ready = {}, 0, 0, {}, true
    for i = 1, SET_BUCKETS do ds.buckets[i] = {} end
    env.db.datasets[name] = ds.records
    if ds.withSender then ds.provenance = {}; env.db.provenance[name] = ds.provenance end
  end
  local function setNeed(name, ds, target)
    local b, epoch = 1, ds.epoch
    local function bucket()
      if ds.epoch ~= epoch then return end
      if b > SET_BUCKETS then return end
      local number, have, i = b, {}, 1; b = b + 1
      local ids = ds.buckets[number]
      local function slice()
        if ds.epoch ~= epoch then return end
        local stop = math.min(#ids, i + SET_BUDGET - 1)
        while i <= stop do
          local id = ids[i]; if not ds.inventoryHas or ds.inventoryHas(id, target, ds.provenance and ds.provenance[id]) then have[#have + 1] = id end
          i = i + 1
        end
        if i <= #ids then work(slice); return end
        S.Enqueue("WHISPER", target, "SETNEED:" .. name .. ":" .. number, {
          v = PROTOCOL, t = "NEED", s = S.me, r = target, d = name,
          p = { scope = ds.scope(), bucket = number, have = have },
        })
        work(bucket)
      end
      work(slice)
    end
    work(bucket)
  end
  local function answerSet(msg, sender, ds)
    if msg.p.scope ~= ds.scope() then return end
    local b = msg.p.bucket
    if type(b) ~= "number" or b % 1 ~= 0 or b < 1 or b > SET_BUCKETS or type(msg.p.have) ~= "table" then return end
    local have, h, i, batch, epoch = {}, 1, 1, {}, ds.epoch
    local function send()
      if #batch == 0 then return end
      local values = batch; batch = {}
      S.Enqueue("WHISPER", sender, "SETDATA:" .. msg.d .. ":" .. b .. ":" .. i, {
        v = PROTOCOL, t = "DATA", s = S.me, r = sender, d = msg.d, p = { scope = ds.scope(), set = values },
      })
    end
    local function missing()
      if ds.epoch ~= epoch then return end
      local ids = ds.buckets[b]
      local stop = math.min(#ids, i + SET_BUDGET - 1)
      while i <= stop do
        local id = ids[i]; i = i + 1
        if not have[id] and (not ds.canRelay or ds.canRelay(id,sender,ds.provenance and ds.provenance[id]))then batch[#batch + 1] = id; batch[#batch + 1] = ds.records[id] end
        if #batch >= SET_BATCH * 2 then send() end
      end
      if i <= #ids then work(missing) else send() end
    end
    local function inventory()
      if ds.epoch ~= epoch then return end
      local stop = math.min(#msg.p.have, h + SET_BUDGET - 1)
      while h <= stop do local id = msg.p.have[h]; if type(id) == "string" then have[id] = true end; h = h + 1 end
      if h <= #msg.p.have then work(inventory) else work(missing) end
    end
    work(inventory)
  end

  function S.Records(name)
    local ds = S.datasets[name]
    if not ds then return {} end
    if not ds.omitted or next(ds.omitted) == nil then return ds.records end
    local visible = {}
    for owner, record in pairs(ds.records) do
      if not ds.omitted[owner] then visible[owner] = record end
    end
    return visible
  end

  function S.Digests()
    local out = {}
    for name, ds in pairs(S.datasets) do out[name] = ds.kind == "addOnly" and setDigest(ds) or ds.kind == "scoped" and ds.capability or Protocol.Digest(S.Records(name)) end
    return out
  end

  local function notify(name)
    local ds = S.datasets[name]
    if ds then ds.onChange(S.Records(name)) end
  end

  -- Own record: rev bumps only when getOwn() returns different data (or when forced).
  function S.OwnRefresh(name, force)
    if env.canUse and not env.canUse()then return false end
    local ds = S.datasets[name]
    if not ds then return false end
    local data = ds.getOwn()
    local current = ds.records[S.me]
    if current and not force and Protocol.SameData(current.data, data) then return false end
    ds.records[S.me] = { data = data, rev = current and current.rev + 1 or 1, at = env.now(), identityOwner=ds.ownOwner and ds.ownOwner()or current and current.identityOwner }
    notify(name)
    S.Broadcast(name)
    return true
  end

  function S.Broadcast(name)
    local now = env.now()
    local last = S.lastBroadcast[name]
    if last == nil or now - last >= BROADCAST_GAP then
      S.lastBroadcast[name] = now
      local own = S.datasets[name].records[S.me]
      S.Enqueue("GUILD", nil, "DATA:" .. name, {
        v = PROTOCOL, t = "DATA", s = S.me, d = name,
        p = { records = { { owner = own.identityOwner or S.me, rev = own.rev, at = own.at, data = own.data } } },
      })
    elseif not S.broadcastArmed[name] then
      S.broadcastArmed[name] = true
      env.after(BROADCAST_GAP - (now - last), function()
        S.broadcastArmed[name] = nil
        S.Broadcast(name)
      end)
    end
  end

  -- Roster ---------------------------------------------------------------------

  function S.SetRoster(names)
    if #names == 0 then return end           -- roster not loaded yet; keep what we have
    if not env.identity then
      local rows={};for _,name in ipairs(names)do rows[#rows+1]={key=name,fullName=name}end
      S.identity=ns.Identity.New(rows,env.realm)
    end
    local roster = {}
    for _, name in ipairs(names) do roster[name] = true end
    S.roster = roster
    for name, ds in pairs(S.datasets) do
      if not ds.kind then
        ns.Identity.Rekey(ds.records,S.identity,true)
        local omitted, changed = {}, false
        for owner in pairs(ds.records) do
          if owner ~= S.me and not roster[owner] then
            omitted[owner] = true
          end
          if (ds.omitted and ds.omitted[owner] or nil) ~= omitted[owner] then changed = true end
        end
        ds.omitted = omitted
        if changed then notify(name) end
      end
    end
  end

  -- Hello ----------------------------------------------------------------------

  function S.Hello()
    S.Enqueue("GUILD", nil, "HELLO", {
      v = PROTOCOL, t = "HELLO", s = S.me,
      p = { addon = env.addonVersion, protocol = PROTOCOL, digests = S.Digests() },
    })
  end

  -- A web link code, once, over the same prefix. Only the code and its time travel;
  -- the receiver learns who sent it from the message sender, never from the body.
  function S.SendLink(code, at)
    S.Enqueue("GUILD", nil, "LINK:" .. tostring(code), {
      v = PROTOCOL, t = "LINK", s = S.me, p = { code = code, at = at },
    })
  end

  function S.ScheduleHello()
    if S.helloArmed then return end
    S.helloArmed = true
    env.after(env.random(5, 20), function()
      S.helloArmed = false
      S.Hello()
    end)
  end

  -- Offline recipients ---------------------------------------------------------

  -- The game answers a whisper to an absent player with a chat line, so none is
  -- handed to it. Nothing is kept for later: their HELLO at login restarts sync.
  function S.CanWhisper(target)
    return not env.online or env.online(target) == true
  end

  function S.DropOffline()
    local queue, kept = S.queues.WHISPER, {}
    for _, entry in ipairs(queue) do
      if S.CanWhisper(entry.target) then kept[#kept + 1] = entry
      else S.counters.dropped = S.counters.dropped + 1 end
    end
    if #kept ~= #queue then S.queues.WHISPER = kept end
  end

  -- Names whispered lately, as sent and without the realm.
  local whispered = {}
  local function clock() return env.clock and env.clock() or env.now() end
  function S.NoteWhisper(name)
    local at = clock()
    whispered[name] = at
    whispered[name:match("^([^%-]+)") or name] = at
  end

  local notFoundFormat, notFoundPattern
  function S.HidesNotFound(message)
    if issecretvalue and issecretvalue(message) then return false end
    local format = ERR_CHAT_PLAYER_NOT_FOUND_S
    if type(message) ~= "string" or type(format) ~= "string" then return false end
    if format ~= notFoundFormat then
      local literal = format:gsub("%%%d?%$?s", "\1"):gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
      notFoundFormat, notFoundPattern = format, "^" .. literal:gsub("\1", "(.+)") .. "$"
    end
    local name = message:match(notFoundPattern)
    local at = name and whispered[name]
    return at ~= nil and clock() - at <= NOT_FOUND_WINDOW
  end

  -- Queues ---------------------------------------------------------------------

  -- One message in flight per distribution. A queued message with the same key is replaced.
  function S.Enqueue(dist, target, key, envelope)
    if env.canUse and not env.canUse()then return end
    local queue = S.queues[dist]
    local entry = { key = key, dist = dist, target = target, envelope = envelope }
    local replaced = false
    for i, existing in ipairs(queue) do
      if existing.key == key and existing.target == target then
        queue[i] = entry
        replaced = true
        break
      end
    end
    if not replaced then queue[#queue + 1] = entry end
    S.Pump(dist)
  end

  function S.Pump(dist)
    if env.canUse and not env.canUse()then return end
    local queue = S.queues[dist]
    if S.inFlight[dist] or #queue == 0 then return end
    if env.isLocked() then
      if not S.pollArmed then
        S.pollArmed = true
        env.after(LOCK_POLL, function()
          S.pollArmed = false
          S.Pump("GUILD")
          S.Pump("WHISPER")
        end)
      end
      return
    end
    local entry = table.remove(queue, 1)
    while entry and dist == "WHISPER" and not S.CanWhisper(entry.target) do
      S.counters.dropped = S.counters.dropped + 1
      entry = table.remove(queue, 1)
    end
    if not entry then return end
    local text = Protocol.Encode(entry.envelope)
    if not text then
      S.counters.failed = S.counters.failed + 1
      return S.Pump(dist)
    end
    S.inFlight[dist] = entry
    env.transmit(dist, entry.target, text, function(e, sent, total, didSend)
      S.OnChunk(dist, e, sent, total, didSend)
    end, entry)
  end

  -- AceComm calls back once per chunk; sent is the cumulative byte count.
  function S.OnChunk(dist, entry, sent, total, didSend)
    if S.inFlight[dist] ~= entry then return end
    if not didSend then entry.failed = true end
    if sent < total then return end
    S.inFlight[dist] = nil
    if entry.offline then
      -- They left between chunks; the rest was withheld.
      S.counters.dropped = S.counters.dropped + 1
    elseif not entry.failed then
      S.counters.sent = S.counters.sent + 1
      S.lastSync = env.now()
    elseif env.isLocked() and not entry.retried then
      -- AceComm reports success as a boolean only; a refusal while locked down is retried once.
      entry.retried = true
      S.counters.requeued = S.counters.requeued + 1
      env.after(RETRY_BACKOFF, function()
        for _, waiting in ipairs(S.queues[dist]) do
          if waiting.key == entry.key and waiting.target == entry.target then return S.Pump(dist) end
        end
        entry.failed = nil
        S.queues[dist][#S.queues[dist] + 1] = entry
        S.Pump(dist)
      end)
    else
      S.counters.failed = S.counters.failed + 1
    end
    S.Pump(dist)
  end

  -- Receive --------------------------------------------------------------------

  function S.Receive(sender, text, distribution)
    if env.canUse and not env.canUse()then return end
    local raw=sender
    local why;sender,why=S.Resolve(raw)
    if not sender then
      if why=="ambiguous"then S.counters.ambiguous=S.counters.ambiguous+1 end
      S.counters.ignoredRoster=S.counters.ignoredRoster+1;return
    end
    S.peers[sender]=raw
    if sender == S.me then return end
    if not S.roster[sender] then
      S.counters.ignoredRoster = S.counters.ignoredRoster + 1
      return
    end
    local msg, reason = Protocol.Decode(text)
    if not msg then
      if reason == "newer" then
        S.counters.ignoredNewer = S.counters.ignoredNewer + 1
      elseif reason == "unknown codec" then
        S.counters.ignoredCodec = S.counters.ignoredCodec + 1
      else
        S.counters.failed = S.counters.failed + 1
      end
      return
    end
    if S.Resolve(msg.s) ~= sender then
      S.counters.failed = S.counters.failed + 1
      return
    end
    if msg.r then
      local recipient,own=S.Resolve(msg.r),S.Resolve(S.me)
      if not recipient or not own or recipient~=own then return end
    end
    if ns.Errors and ns.Errors.measuring then ns.Errors.Label("addon message " .. tostring(msg.t)) end
    if msg.t == "HELLO" then S.OnHello(msg, sender)
    elseif msg.t == "NEED" then S.OnNeed(msg, sender, distribution)
    elseif msg.t == "DATA" then S.OnData(msg, sender, distribution)
    elseif msg.t == "LINK" and env.onLink then env.onLink(sender, msg.p)
    end
  end

  function S.OnHello(msg, sender)
    local digests = msg.p.digests
    if type(digests) ~= "table" then return end
    for name, ds in pairs(S.datasets) do
      local theirs = digests[name]
      if ds.kind == "addOnly" then
        local scope = ds.scope() .. "|"
        if ds.ready and type(theirs) == "string" and theirs:sub(1, #scope) == scope and (theirs ~= setDigest(ds) or ds.needEvidence and ds.needEvidence(sender)) then
          setNeed(name, ds, sender)
          -- A login HELLO must discover the online peers' union without waiting
          -- for a roster event or an unrelated peer login. Reply only to broadcasts.
          if not msg.r then
            S.Enqueue("WHISPER", sender, "SETHELLO:" .. name, {
              v = PROTOCOL, t = "HELLO", s = S.me, r = sender,
              p = { digests = { [name] = setDigest(ds) } },
            })
          end
        end
      elseif ds.kind == "scoped" then
        if theirs==ds.capability then scopedNeed(name,ds,sender,true)end
      elseif theirs ~= nil and theirs ~= Protocol.Digest(S.Records(name)) then
        local key = sender .. "|" .. name
        if not S.pendingNeed[key] then
          local waiting = { sender = sender, dataset = name, digest = theirs }
          S.pendingNeed[key] = waiting
          env.after(env.random(1, 8), function()
            if S.pendingNeed[key] ~= waiting then return end   -- someone answered inside the window
            S.pendingNeed[key] = nil
            if Protocol.Digest(S.Records(name)) == waiting.digest then return end
            S.Enqueue("WHISPER", sender, "NEED:" .. name, {
              v = PROTOCOL, t = "NEED", s = S.me, r = sender, d = name,
              p = { have = Protocol.HaveList(S.Records(name)) },
            })
          end)
        end
      end
    end
  end

  function S.OnNeed(msg, sender, distribution)
    local ds = S.datasets[msg.d]
    if ds and ds.kind == "addOnly" then if ds.ready then answerSet(msg, sender, ds) end; return end
    if ds and ds.kind == "scoped" then
      if distribution=="WHISPER"and msg.r and type(msg.p.have)=="table"and ds.onNeed(sender,msg.p.have)~=false then
        if msg.p.reply==true then scopedNeed(msg.d,ds,sender,false)end
      end
      return
    end
    if not ds or type(msg.p.have) ~= "table" then return end
    local have=Protocol.ParseHave(msg.p.have);ns.Identity.Rekey(have,S.identity)
    local records = Protocol.Newer(S.Records(msg.d), have)
    if #records == 0 then return end
    S.Enqueue("WHISPER", sender, "DATA:" .. msg.d, {
      v = PROTOCOL, t = "DATA", s = S.me, r = sender, d = msg.d,
      p = { records = records },
    })
  end

  function S.OnData(msg, sender, distribution)
    local ds = S.datasets[msg.d]
    if ds and ds.kind == "scoped" then
      if not ds.receive(msg.p,sender,distribution,msg.r~=nil)then S.counters.refused=S.counters.refused+1 end
      return
    end
    if ds and ds.kind == "addOnly" then
      if msg.p.scope ~= ds.scope() then S.counters.refused = S.counters.refused + 1; return end
      local values = msg.p.set
      if type(values) ~= "table" or #values % 2 ~= 0 or #values > SET_BATCH * 2 then S.counters.refused = S.counters.refused + 1; return end
      local keys = 0
      for key in pairs(values) do
        keys = keys + 1
        if keys > SET_BATCH * 2 or type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > #values then S.counters.refused = S.counters.refused + 1; return end
      end
      for i = 1, #values, 2 do
        local id, blob = values[i], values[i + 1]
        local epoch = ds.epoch
        work(function()
          if ds.epoch == epoch and S.roster[sender] and msg.p.scope == ds.scope() then S.AddOnlyPut(msg.d, id, blob, false, { kind = "received", sender = sender }) end
        end)
      end
      return
    end
    if not ds or type(msg.p.records) ~= "table" then return end
    local changed = false
    for _, incoming in ipairs(msg.p.records) do
      local valid = type(incoming) == "table" and type(incoming.owner) == "string"
        and type(incoming.rev) == "number" and type(incoming.data) == "table"
      if valid then
        local owner,why=S.Resolve(incoming.owner)
        if why=="ambiguous"then S.counters.ambiguous=S.counters.ambiguous+1 end
        incoming={owner=owner,identityOwner=incoming.owner,rev=incoming.rev,at=incoming.at,data=incoming.data}
        valid=owner~=nil
      end
      if valid and incoming.owner ~= S.me and Protocol.MayStore(sender, incoming.owner, S.roster) then
        if ds.acceptRecord and not ds.acceptRecord(incoming, sender) then
          S.counters.refused = S.counters.refused + 1
        elseif Protocol.Supersedes(ds.records[incoming.owner], incoming) then
          ds.records[incoming.owner] = { data = incoming.data, rev = incoming.rev, at = incoming.at, identityOwner=incoming.identityOwner~=incoming.owner and incoming.identityOwner or nil }
          changed = true
        end
      else
        S.counters.refused = S.counters.refused + 1
      end
    end
    if changed then
      notify(msg.d)
      local digest = Protocol.Digest(S.Records(msg.d))
      for key, waiting in pairs(S.pendingNeed) do
        if waiting.dataset == msg.d and waiting.digest == digest then S.pendingNeed[key] = nil end
      end
    end
  end

  -- Status ---------------------------------------------------------------------

  function S.Status()
    local queued = #S.queues.GUILD + #S.queues.WHISPER
    return {
      queued = queued,
      lastSync = S.lastSync,
      locked = env.isLocked() and true or false,
      sent = S.counters.sent,
      failed = S.counters.failed,
      ignoredNewer = S.counters.ignoredNewer,
      ignoredRoster = S.counters.ignoredRoster,
      ignoredCodec = S.counters.ignoredCodec,
      refused = S.counters.refused,
      requeued = S.counters.requeued,
    }
  end

  return S
end

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["Sync.lua"]=true end
do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["Sync.lua"]=true end
do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["Sync.lua"]=true end
do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["Sync.lua"]=true end
return Sync
