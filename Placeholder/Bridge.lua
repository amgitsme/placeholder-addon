-- Guild-local inbox journal and the two SavedVariables handoff views.
local _, ns = ...
local B = {}
ns.Bridge = B
local copy = ns.Stores.Copy
local exportSessions = {}
local CLAIM_SECONDS = 86400

local function trim(s) return type(s) == "string" and s:match("^%s*(.-)%s*$") or "" end
local function id(s)
 return type(s) == "string" and #s <= 128 and s:match("^[A-Za-z0-9][A-Za-z0-9._:-]*$")
end
local function text(s, max)
 return type(s) == "string" and #s > 0 and #s <= max and not s:find("[|%c]") and s:find("%S")
end
local function integer(v, max) return type(v) == "number" and v >= 1 and v <= max and v % 1 == 0 end
local function current(identity)
 local row = identity.complete and identity.own
 if identity.ownMethod ~= "GUID" or not row or not id(row.guid) or not row.key or
    not text(row.rankName, 120) or (row.rank ~= 0 and not integer(row.rank, 9)) then return nil end
 local key, _, resolved = identity.Resolve(row.fullName, false)
 if key ~= row.key or resolved ~= row then return nil end
 for _, other in ipairs(identity.rows) do
  if other ~= row and other.guid == row.guid then return nil end
 end
 return row
end
local function result(action, ok, reason, items)
 local r = { id = action, status = ok and "accepted" or "rejected", items = items }
 if not ok then
  local message = trim((tostring(reason or ""):gsub("[|%c]", " ")))
  r.reason = text(message, 480) and message or "The addon refused this action."
 end
 return r
end
local function status(action, reason, state)
 return { id = action, status = state or "pending", reason = reason }
end

-- A game method may update a store before an unexpected callback error.
-- Retain the attempt marker across that error and never blindly replay it.
local function invoke(job, fn, ...)
 job.calling = true
 local ok, detail = fn(...)
 job.calling = nil
 return ok, detail
end

local changes = { ["event.approve"] = "approve", ["event.edit-approve"] = "approve",
 ["event.decline"] = "decline", ["event.edit"] = "edit", ["event.cancel"] = "cancel",
 ["event.skip"] = "skip", ["event.move"] = "one", ["event.edit-future"] = "future" }
local details = "title notes kind start offset duration size roleSlots"
local schedule = details.." repeatRule ends"

local function calendarAction(cal, kind, p)
 if kind == "event.create" or kind == "event.propose" or kind == "invite.create" then
  local rights = cal.Rights()
  local allowed = kind == "event.create" and rights.Create or kind == "event.propose" and rights.Propose and
   not rights.Create or kind == "invite.create" and rights.Invite
  if not allowed then return false, "Current calendar rights do not allow this action." end
  if type(p.event) ~= "table" then return false, "Missing event fields." end
  local event = ns.BridgeExport.Fields(p.event, schedule)
  if kind ~= "invite.create" then return cal.Create(event, false) end
  if type(p.invitees) ~= "table" or #p.invitees < 1 or #p.invitees > 40 then return false, "Invalid invitees." end
  local names = {}
  for _, name in ipairs(p.invitees) do
   if not text(name, 120) or names[name] then return false, "Invalid invitees." end
   names[name] = true
  end
  return cal.Create(event, true, names)
 elseif kind == "template.save" then
  if type(p.template) ~= "table" or (p.templateId ~= nil and not text(p.templateId, 164)) then
   return false, "Invalid template fields."
  end
  return cal.SaveTemplate(p.template, p.templateId)
 end
 if not text(p.eventId, 164) then return false, "Invalid event ID." end
 if kind == "invite.answer" then return cal.Answer(p.eventId, p.value) end
 if kind == "signup.save" then return cal.Sign(p.eventId, p.key, p) end
 if kind == "signup.withdraw" then return cal.Withdraw(p.eventId, p.key) end
 local change = changes[kind]
 if not change or not integer(p.rev, 1000000) then return false, "Invalid calendar action or revision." end
 local event
 if kind == "event.edit-approve" or change == "edit" or change == "one" or change == "future" then
  if type(p.event) ~= "table" then return false, "Missing event fields." end
  event = ns.BridgeExport.Fields(p.event, change == "one" and details or schedule)
 end
 return cal.Change(p.eventId, p.rev, change, event, p.key, p.reason)
end

local function filingResult(job, why)
 if not why then return result(job.id, true, nil, job.items) end
 if #job.items == 0 then return result(job.id, false, why) end
 for i = #job.items + 1, #job.cart do
  job.items[i] = { itemId = job.cart[i].item, reason = result(job.id, false, why).reason }
  why = "Checkout stopped."
 end
 return result(job.id, false, "Checkout stopped before all items were filed.", job.items)
end

local function checkout(env, job, payload, state, own)
 local vault = ns.BankVault
 if not job.cart then
  local items, seen, cart = payload.items, {}, {}
  if type(items) ~= "table" or #items < 1 or #items > 50 then return result(job.id, false, "Invalid checkout lines.") end
  for i = 1, #items do
   local row = items[i]
   if type(row) ~= "table" or not integer(row.itemId, 10000000) or not integer(row.quantity, ns.Points.REQUEST_MAX) or seen[row.itemId] then
    return result(job.id, false, "Invalid checkout lines.")
   end
   cart[i] = { item = row.itemId, quantity = row.quantity }
   seen[row.itemId] = true
  end
  job.cart, job.items = cart, {}
 end
 local i = #job.items + 1
 if job.operation then
  local request = state.requests[job.operation]
  if not request or request.member ~= own or request.item ~= job.cart[i].item or request.quantity ~= job.cart[i].quantity then
   if not env.points.memberEvents[job.operation] then return nil, "Waiting for the filed request to reconcile." end
   return filingResult(job, "The filed line did not materialize in the points record.")
  end
  job.items[i] = { itemId = request.item, requestId = request.id }
  job.operation = nil
  i = i + 1
 end
 if i > #job.cart then return filingResult(job) end
 local remaining = {}
 for n = i, #job.cart do remaining[#remaining+1] = job.cart[n] end
 local header = ns.BridgeExport.Header()
 if not header.viewable then return nil, "Waiting for a viewable guild bank scan." end
 local d = vault.Facts(state, header, env.now(), own, remaining)
 local total = vault.Totals(d)
 if total.reason then return filingResult(job, total.reason) end
 local prices = {}
 for n, row in ipairs(total.rows) do
  local index = i+n-1
  if job.prices and job.prices[index] ~= row.price then return filingResult(job, "The price changed. Review the remaining items.") end
  prices[index] = row.price
 end
 job.prices = prices
 local line = job.cart[i]
 local ok, operation = invoke(job, env.points.File, line.item, line.quantity)
 if not ok then return filingResult(job, operation) end
 job.operation = operation
 return nil, "Waiting for the filed request to reconcile."
end

local function nextCancellation(job, reason)
 job.cancelFailure = job.cancelFailure or reason
 job.operation, job.nextTarget = nil, job.nextTarget + 1
end

local function cancel(env, jobs, job, payload, state, own)
 if not job.targets then
  if text(payload.requestId, 72) and payload.actionId == nil then job.targets = { payload.requestId }
  elseif id(payload.actionId) and payload.requestId == nil then
   if payload.actionId == job.id then return result(job.id, false, "Invalid request receipt.") end
   local filing = jobs[payload.actionId]
   if not filing then return nil, "Waiting for the original filing on this client." end
   if filing.guid ~= job.guid or filing.kind ~= "bank.request" then
    return result(job.id, false, "Only your own filing can be cancelled.")
   end
   if not filing.final then return nil, "Waiting for the original filing to finish." end
   local targets = {}
   for _, row in ipairs(filing.final.items or {}) do
    if row.requestId then targets[#targets+1] = row.requestId end
   end
   if #targets == 0 then return result(job.id, false, "The original checkout filed no requests.") end
   job.targets = targets
  else return result(job.id, false, "Invalid request identifier.") end
  job.nextTarget = 1
 end
 if job.operation then
  if not env.points.memberEvents[job.operation] then return nil, "Waiting for the cancellation to reconcile." end
  local row = state.requests[job.targets[job.nextTarget]]
  -- A matching statement proves this cancellation, even if the row changed later.
  local applied
  if row and row.member == own then
   for _, entry in ipairs(state.statements[own] or {}) do
    if entry.id == job.operation and entry.kind == "cancelled" then applied = true; break end
   end
  end
  nextCancellation(job, not applied and "A cancellation was refused by the points record." or nil)
 end
 while job.targets[job.nextTarget] do
  local target = job.targets[job.nextTarget]
  local row = state.requests[target]
  if not row then return nil, "Waiting for the request on this client." end
  if row.member == own and row.status == "open" then
   local ok, operation = invoke(job, env.points.CancelOwn, target)
   if ok then
    job.operation = operation
    return nil, "Waiting for the cancellation to reconcile."
   end
   nextCancellation(job, operation)
  else nextCancellation(job, "Only your own open requests can be cancelled.") end
 end
 return result(job.id, not job.cancelFailure, job.cancelFailure)
end

local function decide(env, job, payload, state, own)
 if job.operation then
  for _, row in ipairs(state.audit) do
   if row.id == job.operation then return result(job.id, row.accepted, row.reason) end
  end
  return nil, "Waiting for the officer action to reconcile."
 end
 local points = env.points
 if not ns.Points.Access(env.access(), own).officer then return result(job.id, false, "Officer access required.") end
 local requestId = payload.requestId
 if not text(requestId, 72) then return result(job.id, false, "Invalid request ID.") end
 local row = state.requests[requestId]
 if not row then return nil, "Waiting for the request on this client." end
 if row.status ~= "open" then return result(job.id, false, "The request is no longer open.") end
 local ok, operation
 if job.kind == "bank.approve" then
  ok, operation = invoke(job, points.Emit, "approve", { request = row.id, price = row.price, reason = "Approved" })
 else
  local reason = trim(payload.reason)
  if not text(payload.reason, 72) or not text(reason, 72) then return result(job.id, false, "Enter a reason of up to 72 bytes.") end
  ok, operation = invoke(job, points.Emit, "deny", { request = row.id, reason = reason })
 end
 if not ok then return result(job.id, false, operation) end
 job.operation = operation
 return nil, "Waiting for the officer action to reconcile."
end

local function craftAction(service,kind,p)
 if kind=="craft.order" then
  if not integer(p.recipe,1073741823) or not integer(p.item,1073741823) or not integer(p.quantity,10000)
   or (p.crafter~=nil and not text(p.crafter,120)) or (p.tip~=nil and not integer(p.tip,999999))
   or (p.external~=nil and p.external~=true) or (p.note~=nil and (type(p.note)~="string" or #p.note>240 or p.note:find("[|%c]")))
   or (p.neededBy~=nil and p.neededBy~="Today" and p.neededBy~="This week" and p.neededBy~="No rush")
   or (p.bring~=nil and type(p.bring)~="table") then return false,"Invalid order details." end
  local bring={}
  for key,value in pairs(p.bring or {}) do
   local id=tonumber(key)
   if not integer(id,1073741823) or type(value)~="boolean" or bring[id]~=nil then return false,"Invalid material choices." end
   bring[id]=value
  end
  local terms,why=ns.CraftingRuntime.Draft(p.recipe,p.quantity,p.crafter,bring,p.tip,p.neededBy,p.note,p.external)
  if not terms then return nil,why end
  if terms.item~=p.item then return false,"The recipe no longer makes that item." end
  for id in pairs(bring) do if not terms.materials[id] then return false,"Unknown reagent." end end
  return service.Create(terms)
 end
 local order=service.Orders()[p.orderId]
 if not order or integer(p.rev,10000) and p.rev>order.rev or
  integer(p.termsRev,10000) and p.termsRev>order.termsRev then
  return nil,"Waiting for the crafting order revision on this client."
 end
 if kind=="craft.cancel" and integer(p.rev,10000) then return service.Cancel(p.orderId,p.rev) end
 if kind=="craft.offer" and integer(p.quantity,10000) and integer(p.termsRev,10000) then
  return service.Offer(p.orderId,p.quantity,p.termsRev)
 end
 if kind=="craft.pick" and text(p.crafter,120) and integer(p.rev,10000) then return service.Pick(p.orderId,p.crafter,p.rev) end
 if (kind=="craft.crafted" or kind=="craft.received") and p.termsRev==order.termsRev then
  if kind=="craft.crafted" then return service.Crafted(p.orderId) end
  if text(p.crafter,120) then return service.Received(p.orderId,p.crafter) end
 end
 return false,"Invalid crafting action or stale revision."
end
local craftKinds={["craft.order"]=true,["craft.cancel"]=true,["craft.offer"]=true,
 ["craft.pick"]=true,["craft.crafted"]=true,["craft.received"]=true}

local function apply(env, jobs, job, p, own)
 if job.calling then return nil, "An earlier attempt stopped inside the game. Its outcome needs reconciliation." end
 if job.kind:sub(1, 6)=="craft." then
  if not craftKinds[job.kind] then return result(job.id,false,"Unknown crafting action.") end
  if not env.craft or not env.craftEnabled or not env.craftEnabled() or not env.craft.Ready() then
   return nil,"Waiting for a crafting-capable companion and order data."
  end
  if job.actorName~=own then return result(job.id,false,"The character name changed. Submit a new action.") end
  if job.kind~="craft.order" and not text(p.orderId,160) then return result(job.id,false,"Invalid order ID.") end
  local ok,detail=invoke(job,craftAction,env.craft,job.kind,p)
  if ok==nil then return nil,detail end
  local final=result(job.id,ok,detail)
  if ok then final.orderId=detail end
  return final
 end
 if job.kind:sub(1, 5) ~= "bank." then
  if (changes[job.kind] or job.kind == "invite.answer" or job.kind == "signup.save" or job.kind == "signup.withdraw") and text(p.eventId, 164) then
   local event = env.calStore.events[p.eventId]
   if not event or changes[job.kind] and integer(p.rev, 1000000) and p.rev > event.rev then
    return nil, "Waiting for this calendar revision on this client."
   end
  end
  local ok, why = invoke(job, calendarAction, env.calendar, job.kind, p)
  return result(job.id, ok, why)
 end
 local state = env.points.State()
 if not state or not env.bankReady() then return nil, "Waiting for bank and points records to reconcile." end
 if job.kind == "bank.request" or job.kind == "bank.cancel" then
  -- Older account-wide points stores can retain another alt's request owner.
  -- The UI functions append to that stream, so it must resolve to this actor.
  if not ns.Identity.Same(env.access(), env.points.RequestOwner(), own) then
   return nil, "The local request stream belongs to another character."
  end
  if job.kind == "bank.request" then
   -- The hub validates filed result rows against the queued name. A changed
   -- name cannot freshly file a hold whose receipt the hub would refuse.
   if job.actorName ~= own then
    if job.operation or job.items and #job.items > 0 then return nil, "The character name changed while this checkout was filing." end
    return result(job.id, false, "The character name changed. Submit a new checkout from the current roster.")
   end
   return checkout(env, job, p, state, own)
  end
  return cancel(env, jobs, job, p, state, own)
 end
 if job.kind == "bank.approve" or job.kind == "bank.decline" then return decide(env, job, p, state, own) end
 return result(job.id, false, "Unknown inbox action.")
end

function B.New(saved, env)
 local service = {}
 saved.claims, saved.jobs, saved.completed = saved.claims or {}, saved.jobs or {}, saved.completed or {}
 local jobs = saved.jobs
 local function actor()
  if not env.live() then return end
  local identity = env.identity()
  return current(identity)
 end
 local function pendingClaim(guid, now)
  if not id(guid) then return end
  for _, claim in ipairs(saved.claims) do
   if claim.guid == guid and claim.at+CLAIM_SECONDS >= now then return claim end
  end
 end
 local function exportIdentity()
  if not env.live() then return nil, "Waiting for the guild roster" end
  local identity = env.identity()
  if not identity.complete then return identity, "Waiting for the guild roster" end
  if not identity.own then return identity, "Waiting for your character in the roster" end
  return identity
 end
 local function playerGUID(identity)
  return identity and identity.playerGUID or (type(UnitGUID) == "function" and UnitGUID("player"))
 end
 -- The guild service can be rebuilt after zoning. Keep one diagnostic
 -- observation baseline per guild for the life of this addon load.
 local sessionKey = env.guild or saved
 local exportSession = exportSessions[sessionKey]
 if not exportSession then
  exportSession = { previous = saved.exportSkip }
  exportSessions[sessionKey] = exportSession
 end
 local function skipExport(identity, issue)
  local previous = exportSession.previous
  local sessions = previous and previous.reason == issue and previous.sessions + 1 or 1
  saved.exportSkip = { reason = issue, sessions = sessions }
  if sessions == 2 and not exportSession.logged then
   exportSession.logged = true
   local pending = pendingClaim(playerGUID(identity), env.now())
   ns.Errors.Record("bridge:export", issue..(pending and " · Link code pending" or ""))
  end
  return nil, issue
 end

 function service.Link(input)
  local code = trim(input):upper()
  if #code ~= 8 or code:find("[^23456789ABCDEFGHJKLMNPQRSTUVWXYZ]") then
   return "Enter the eight-character web code with /placeholder link CODE."
  end
  local own = actor()
  if not own then return "Wait for your guild roster and try the link code again." end
  local now, claims = env.now(), {}
  for _, claim in ipairs(saved.claims) do
   if claim.at+CLAIM_SECONDS >= now and claim.guid ~= own.guid then claims[#claims+1] = claim end
  end
  if #claims >= 500 then return "Too many pending link codes. Wait for an earlier code to expire." end
  claims[#claims+1] = { code = code, guid = own.guid, name = own.key, fullName = own.fullName, rankIndex = own.rank, at = now }
  saved.claims = claims
  if env.send then env.send(code, now) end
  return "Link code sent to the guild. It reaches the website the next time "..
   (env.companion and env.companion() and "you reload or log out." or "the guild's website uploader reloads or logs out.")
 end

 -- A claim relayed by a guild member. Who the claimant is comes from the message
 -- sender's own roster row; only the code and its time come from the body.
 local RELAYED = 50
 local function relayedClaims(now, own)
  local list = {}
  for _, claim in ipairs(saved.claims) do
   if claim.guid ~= own and claim.at+CLAIM_SECONDS >= now then list[#list+1] = claim end
  end
  return list
 end
 function service.Relay(sender, body)
  if type(body) ~= "table" or type(sender) ~= "string" then return end
  local code, at = body.code, body.at
  if type(code) ~= "string" or #code ~= 8 or code:find("[^23456789ABCDEFGHJKLMNPQRSTUVWXYZ]") then return end
  local now = env.now()
  if type(at) ~= "number" or at ~= at or at+CLAIM_SECONDS < now or at > now+300 then return end
  local row = env.rosterRow and env.rosterRow(sender)
  if not row or not id(row.guid) or not row.key or not text(row.fullName, 120) or
     (row.rank ~= 0 and not integer(row.rank, 9)) then return end
  local own = type(UnitGUID) == "function" and UnitGUID("player")
  if row.guid == own then return end
  for _, claim in ipairs(saved.claims) do
   if claim.code == code and claim.at+CLAIM_SECONDS >= now then return end
  end
  local kept = {}
  for _, claim in ipairs(relayedClaims(now, own)) do
   if claim.guid ~= row.guid then kept[#kept+1] = claim end
  end
  table.sort(kept, function(a, b) return a.at < b.at end)
  while #kept >= RELAYED do table.remove(kept, 1) end
  local claims = {}
  for _, claim in ipairs(saved.claims) do
   if claim.guid == own and claim.at+CLAIM_SECONDS >= now then claims[#claims+1] = claim end
  end
  for _, claim in ipairs(kept) do claims[#claims+1] = claim end
  claims[#claims+1] = { code = code, guid = row.guid, name = row.key, fullName = row.fullName, rankIndex = row.rank, at = at }
  saved.claims = claims
  if env.noticed then env.noticed(row.key) end
  return true
 end

 -- Once per login or reload: send this player's own claims that are under a day old.
 function service.Resend()
  if #saved.claims == 0 or not env.send then return end
  local own = actor()
  if not own then return false end
  local now = env.now()
  for _, claim in ipairs(saved.claims) do
   if claim.guid == own.guid and claim.at+CLAIM_SECONDS >= now then env.send(claim.code, claim.at) end
  end
  return true
 end

 function service.ClaimText()
  local identity, issue = exportIdentity()
  if not issue then issue = ns.BridgeExport.RosterIssue(identity) end
  local guid = playerGUID(identity)
  local claim = pendingClaim(guid, env.now())
  local status
  if claim then
   status = claim.code.." · Pending web sync"
  elseif saved.webActors and saved.webActors[guid] then
   status = "Linked to the web"
  end
  if issue then return status and status.."\n"..issue or issue end
  status = status or "Enter /placeholder link CODE with your web code."
  if saved.exportSkip then return status.."\nLast export skipped · "..saved.exportSkip.reason end
  return status
 end

 local delivery, polled = {}, {}
 function service.Tick(actions)
  local own = actor()
  if type(actions) ~= "table" then return false end
  if not own then return #actions > 0 end
  delivery, polled = {}, {}
  local seen, waiting = {}, false
  for _, a in ipairs(actions) do
   if type(a) == "table" and id(a.id) and not seen[a.id] then
    seen[a.id] = true
    local job = jobs[a.id]
    local forPlayer = type(a.actor) == "table" and a.actor.guid == own.guid and (not job or job.guid == own.guid)
    -- The current inbox has actions from linked accounts, without link receipts.
    if forPlayer then
     saved.webActors = saved.webActors or {}
     saved.webActors[own.guid] = true
    end
    if not forPlayer then
     delivery[#delivery+1] = status(a.id, "Action belongs to another character.", "not_applicable")
    elseif job and job.final then polled[#polled+1] = a.id
    elseif waiting or env.blocked() then
     waiting = true
     delivery[#delivery+1] = status(a.id, "Waiting for earlier work or for the game to be ready.")
    else
     if not job then
      job = { id = a.id, guid = own.guid, kind = type(a.kind) == "string" and a.kind or "",
       actorName = type(a.actor.name) == "string" and a.actor.name or nil,
       payload = type(a.payload) == "table" and copy(a.payload) or nil }
      jobs[a.id] = job
     end
     local final, why
     if job.payload then final, why = apply(env, jobs, job, job.payload, own.key)
     else final = result(a.id, false, "Invalid action payload.") end
     if final then
      job.final, job.payload, job.cart, job.prices, job.items, job.targets, job.operation = final, nil, nil, nil, nil, nil, nil
      job.nextTarget, job.cancelFailure = nil, nil
      saved.completed[#saved.completed+1] = a.id
      polled[#polled+1] = a.id
     else
      waiting = true
      delivery[#delivery+1] = status(a.id, why)
     end
    end
   end
  end
  return waiting
 end

 function service.Export()
  local identity, issue = exportIdentity()
  if issue then return skipExport(identity, issue) end
  local icon, name = ns.BridgeExport.ItemIcons()
  -- Every item id this export asks the client about, for the next session's prime.
  local met = {}
  do
   local readIcon, readName = icon, name
   if readIcon then icon = function(id) met[id] = true; return readIcon(id) end end
   name = function(id) met[id] = true; return readName(id) end
  end
  local snapshot, snapshotIssue = ns.BridgeExport.Snapshot(env, identity, icon, name)
  if not snapshot then return skipExport(identity, snapshotIssue) end
  do
   local ids = {}
   for id in pairs(met) do if type(id) == "number" then ids[#ids+1] = id end end
   table.sort(ids)
   saved.itemIds = table.concat(ids, ",")
  end
  local export = { version = 1, snapshot = snapshot, links = {}, results = {} }
  local now = env.now()
  for _, claim in ipairs(saved.claims) do
   if claim.at+CLAIM_SECONDS >= now then
    export.links[#export.links+1] = ns.BridgeExport.Fields(claim, "code guid name rankIndex")
   end
  end
  local seen = {}
  local function append(action)
   local job = jobs[action]
   if seen[action] or #export.results >= 5000 then return end
   for _, row in ipairs(job.final.items or {}) do
    if row.requestId and (not snapshot.bank or not snapshot.bank.requests[row.requestId] or
      snapshot.bank.requests[row.requestId].item ~= row.itemId or
      snapshot.bank.requests[row.requestId].member ~= job.actorName) then return end
   end
   if job.kind:sub(1, 5) == "bank." and job.final.status == "accepted" and not snapshot.bank then return end
   if job.kind:sub(1, 6)=="craft." and
    (not snapshot.crafting or job.final.orderId and not snapshot.crafting.orders[job.final.orderId]) then return end
   seen[action] = true
   local receipt = copy(job.final)
   if icon and receipt.items then
    for _, row in ipairs(receipt.items) do row.icon = icon(row.itemId) end
   end
   export.results[#export.results+1] = receipt
  end
  for _, action in ipairs(polled) do append(action) end
  for i = math.max(1, #saved.completed-4999), #saved.completed do append(saved.completed[i]) end
  env.publish(export, copy(delivery))
  saved.exportSkip, exportSession.previous = nil, nil
  return export
 end

 -- Meet the export's item ids early in the session, so the client has their
 -- names before the /reload or logout that writes the file. Publishes nothing.
 function service.Prime()
  local identity, issue = exportIdentity()
  if issue or InCombatLockdown() then return false end
  -- The ids of the last export are the ids of the next one, near enough: ask
  -- the client for those and build nothing.
  if type(saved.itemIds) == "string" then
   for id in saved.itemIds:gmatch("%d+") do ns.BridgeExport.Meet(tonumber(id)) end
   return true
  end
  local icon, name = ns.BridgeExport.ItemIcons()
  return ns.BridgeExport.Snapshot(env, identity, icon, name) ~= nil
 end
 return service
end

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["Bridge.lua"]=true end
