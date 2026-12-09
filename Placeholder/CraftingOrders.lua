-- Each operation is sent by its author on the existing authenticated guild transport.
-- Requester revisions order changes to terms and allocations. Crafter responses
-- and completion records are independent streams with explicit dependencies.
local _, ns = ...
local C = {}
ns.CraftingOrders = C
local copy = ns.Stores.Copy
local DAY, MAX, MAX_TIME = 86400, 10000, 4102444800
C.Day, C.Hour, C.Minute=DAY,3600,60
C.Limits={quantity=MAX,quantityDigits=5,tip=999999,tipDigits=6,note=240,name=120,reason=160,chat=255}
local ownerKinds={create=true,edit=true,cancel=true,pick=true,received=true,thanks=true}
local kinds = {create=true, edit=true, cancel=true, offer=true, decline=true,
 pick=true, crafted=true, received=true, thanks=true, remove=true, availability=true}

local function integer(n, lo, hi)
 return type(n)=="number" and n>=lo and n<=hi and n%1==0
end
local function plain(s, max)
 return type(s)=="string" and #s<=max and not s:find("[|%c]")
end
local function label(s, max)
 return plain(s,max) and s:find("%S")~=nil
end
local function orderId(id)
 return label(id,160) and id:match("^.+:%d+%.%d+$")~=nil
end
local function allocated(order)
 local count=0
 for _, row in pairs(order.allocations) do count=count+row.quantity end
 return count
end
local function delivered(order)
 local count=order.externalReceipt and order.quantity or 0
 for _, row in pairs(order.allocations) do
  if row.received then count=count+row.quantity end
 end
 return count
end
function C.Remaining(order) return order.quantity-allocated(order)-(order.externalReceipt and order.quantity or 0) end
function C.MaterialNeed(quantity, yield, perCraft) return math.ceil(quantity/yield)*perCraft end
local function expires(order)
 return order.dueAt and order.dueAt+7*DAY or order.termsAt+14*DAY
end
local function hasOffer(order)
 for _, row in pairs(order.offers) do
  if row.kind=="offer" and row.at<=expires(order) then return true end
 end
 return false
end
function C.State(order, now)
 if order.removed then return "Removed" end
 if order.cancelled then return "Cancelled" end
 if delivered(order)==order.quantity then return "Delivered" end
 if order.crafter and order.offers[order.crafter] and order.offers[order.crafter].kind=="decline" then return "Declined" end
 if allocated(order)>0 then
  for _, row in pairs(order.allocations) do if not row.crafted then return "Accepted" end end
  return "Crafted"
 end
 if hasOffer(order) then return "Offered" end
 if now>expires(order) then return "Expired" end
 return "Open"
end
function C.Closed(order, now)
 local state=C.State(order,now)
 return state=="Delivered" or state=="Declined" or state=="Expired" or state=="Cancelled" or state=="Removed"
end
function C.Code(id)
 local hash=0
 for i=1,#id do hash=(hash*131+id:byte(i))%16777216 end
 return string.format("%06X",hash)
end
function C.ChatLine(order, link)
 local bringing,total=0,0
 for _, row in pairs(order.materials) do
  total=total+1
  if row.bring then bringing=bringing+1 end
 end
 local mats=total==0 and "no mats listed" or bringing==total and "mats provided" or bringing==0 and "crafter brings mats" or "some mats provided"
 local prefix="Crafting order #"..C.Code(order.id)..": "
 local tail=" x"..order.quantity.." — "..mats..(order.tip and ", tip "..order.tip.."g" or "").." — whisper "..order.requester
 local name="["..order.name.."]"
 if link and #prefix+#link+#tail<=C.Limits.chat then return prefix..link..tail end
 if #prefix+#name+#tail>C.Limits.chat then name="Item #"..order.item end
 return prefix..name..tail
end

local function terms(value, at)
 if type(value)~="table" or not integer(value.recipe,1,1073741823) or not integer(value.item,1,1073741823)
  or not label(value.name,120) or not integer(value.quantity,1,MAX) or not integer(value.yield,1,MAX)
  or (value.crafter~=nil and not label(value.crafter,120)) or (value.external~=nil and value.external~=true)
  or (value.external and not value.crafter) or (value.tip~=nil and not integer(value.tip,1,999999))
  or (value.dueAt~=nil and not integer(value.dueAt,at,at+7*DAY)) or not plain(value.note,240)
  or type(value.materials)~="table" then return end
 local materials,n={},0
 for id, row in pairs(value.materials) do
  n=n+1
  if n>32 or not integer(id,1,1073741823) or type(row)~="table" or not label(row.name,120)
   or not integer(row.perCraft,1,MAX) or type(row.bring)~="boolean"
   or not integer(row.bags,0,100000000) or (row.bank~=nil and not integer(row.bank,0,100000000)) then return end
  materials[id]={name=row.name,perCraft=row.perCraft,bring=row.bring,bags=row.bags,bank=row.bank}
 end
 return {recipe=value.recipe,item=value.item,name=value.name,quantity=value.quantity,yield=value.yield,
  crafter=value.crafter,external=value.external,tip=value.tip,dueAt=value.dueAt,note=value.note,materials=materials}
end
local function holdings(value)
 if type(value)~="table" then return end
 local out,n={},0
 for id, row in pairs(value) do
  n=n+1
  if n>32 or not integer(id,1,1073741823) or type(row)~="table"
   or not integer(row.bags,0,100000000) or (row.bank~=nil and not integer(row.bank,0,100000000)) then return end
  out[id]={bags=row.bags,bank=row.bank}
 end
 return out
end
local function normalize(r, sender, now)
 if type(r)~="table" or not kinds[r.kind] or r.actor~=sender or not label(sender,120)
  or not integer(r.at,1,math.min(MAX_TIME,now+300)) or not integer(r.rev,1,MAX) then return end
 local value={kind=r.kind,actor=sender,at=r.at,rev=r.rev}
 local kind=r.kind
 if kind=="availability" then
  if type(r.open)~="boolean" or type(r.flags)~="table" then return end
  value.open,value.flags=r.open,{}
  local n=0
  for recipe, enabled in pairs(r.flags) do
   n=n+1
   if n>1000 or enabled~=true or not integer(recipe,1,1073741823) then return end
   value.flags[recipe]=true
  end
  return value,"availability:"..sender
 end
 if not orderId(r.id) or (ownerKinds[kind] and r.id:match("^(.*):%d+%.%d+$")~=sender) then return end
 value.id=r.id
 if kind=="crafted" or kind=="received" or kind=="thanks" then
  if (kind~="received" and r.rev~=1) or not integer(r.termsRev,1,MAX) then return end
  value.termsRev=r.termsRev
 end
 if kind=="create" then
  local expected=sender..":"..r.at.."."
  if r.rev~=1 or r.id:sub(1,#expected)~=expected then return end
  value.terms=terms(r.terms,r.at)
 elseif kind=="edit" then
  value.terms=terms(r.terms,r.at)
 elseif kind=="offer" or kind=="decline" then
  if r.rev~=1 or not integer(r.termsRev,1,MAX) then return end
  value.termsRev=r.termsRev
  if kind=="offer" then
   if not integer(r.quantity,1,MAX) then return end
   value.quantity,value.have=r.quantity,holdings(r.have)
   if not value.have then return end
  end
 elseif kind=="pick" or kind=="received" or kind=="thanks" then
  if not label(r.crafter,120) then return end
  value.crafter=r.crafter
  if kind=="received" then
   if r.method~="trade" and r.method~="confirmed" then return end
   value.method=r.method
  end
 elseif kind=="remove" then
  if not label(r.reason,160) then return end
  value.reason=r.reason
 end
 if (kind=="create" or kind=="edit") and not value.terms then return end
 local key
 if kind=="offer" or kind=="decline" then key="response:"..r.id..":"..r.termsRev..":"..sender
 elseif kind=="remove" then key=kind..":"..r.id..":"..sender
 elseif kind=="crafted" then key=kind..":"..r.id..":"..r.termsRev..":"..sender
 elseif kind=="thanks" then key=kind..":"..r.id..":"..r.termsRev..":"..value.crafter
 else key="request:"..r.id..":"..r.rev end
 return value,key
end

local function fit(order, amount)
 local left=C.Remaining(order)
 return amount<=left and (amount==left or amount%order.yield==0)
end

function C.New(env)
 local store=env.store
 store.journal,store.notices,store.serial=store.journal or {},store.notices or {},store.serial or 0
 local orders,prefs,pending,queued={},{},store.pending or {},{}
 store.pending=pending
 local retryNotice
 local service={}
 local function me() return env.me() end
 local function ready() return env.live() and env.member(me()) end
 service.Ready=ready
 service.Orders=function() return orders end
 service.Preference=function(name) return prefs[name] or {open=true,flags={}} end
 service.CanModerate=function() return ready() and env.officer(me()) end
 local function setTerms(order, r)
  local t=r.terms
  for _, field in ipairs({"recipe","item","name","quantity","yield","crafter","external","tip","dueAt","note","materials"}) do
   order[field]=t[field]
  end
  order.termsRev,order.termsAt,order.offers=r.rev,r.at,{}
 end
 local function selectOffer(order, offer, at)
  order.allocations[offer.actor]={quantity=offer.quantity,acceptedAt=at,have=offer.have}
 end

 -- nil means a dependency is missing. False means this actor or operation
 -- can never apply to the known history. Only applied operations are exported.
 local function apply(r,trusted)
  local kind, actor=r.kind,r.actor
  if kind=="availability" then
   local old=prefs[actor]
   if not old or r.rev>old.rev or r.rev==old.rev and r.at>old.at then prefs[actor]=r end
   return true
  end
  local order=orders[r.id]
  if kind=="create" then
   if order or r.terms.crafter==actor then return false end
   order={id=r.id,requester=actor,createdAt=r.at,at=r.at,rev=1,allocations={}}
   setTerms(order,r);orders[r.id]=order
   return true
  end
  if not order then return nil end
  if r.at<order.createdAt then return false end
  if kind=="remove" then
   local old=order.removed
   if not old or r.at>old.at or r.at==old.at and actor<old.actor then order.removed=r end
   return true
  end
  if kind=="offer" or kind=="decline" then
   if actor==order.requester then return false end
   if r.termsRev>order.termsRev then return nil end
   -- Old-term offers remain in the journal for other clients' dependency replay.
   local prior=store.journal["request:"..order.id..":"..r.termsRev]
   local t=prior and prior.terms
   if not t or t.external or (t.crafter and t.crafter~=actor) or (kind=="decline" and not t.crafter)
    or r.at<prior.at or r.at>(t.dueAt and t.dueAt+7*DAY or prior.at+14*DAY) then return false end
   if kind=="offer" then
    if not trusted and not t.crafter and not env.knows(actor,t.recipe) then return nil end
    if r.quantity>t.quantity or (r.quantity~=t.quantity and (t.crafter or r.quantity%t.yield~=0)) then return false end
    for item in pairs(r.have) do if not t.materials[item] then return false end end
   end
   if r.termsRev==order.termsRev and not order.cancelled then
    order.offers[actor]=r
    if order.crafter and kind=="offer" then selectOffer(order,r,r.at) end
   end
   return true
  end
  if kind=="crafted" then
   if actor==order.requester then return false end
   if r.termsRev>order.termsRev then return nil end
   if r.termsRev<order.termsRev or order.cancelled or (order.crafter and actor~=order.crafter) or order.external then return false end
   local pick=order.allocations[actor]
   if not pick then return nil end
   if r.rev~=1 or r.at<pick.acceptedAt or pick.crafted then return false end
   pick.crafted=r
   return true
  end
  if actor~=order.requester then return false end
  if kind=="received" or kind=="thanks" then
   if kind=="received" then
    if r.rev>order.rev+1 then return nil end
    if r.rev~=order.rev+1 or r.at<order.at then return false end
   end
   if r.termsRev>order.termsRev then return nil end
   if r.termsRev<order.termsRev or order.cancelled then return false end
   local pick=order.allocations[r.crafter]
   if kind=="received" and order.external then
    if r.crafter~=order.crafter or order.externalReceipt or r.at>expires(order) then return false end
    order.externalReceipt=r
   elseif kind=="thanks" and order.externalReceipt and r.crafter==order.crafter then
    order.externalThanks=r
   elseif not pick or not pick.crafted or (kind=="thanks" and not pick.received) then return nil
   elseif kind=="received" then
    if pick.received or r.at<pick.crafted.at then return false end
    pick.received=r
   else
    if r.at<pick.received.at then return false end
    pick.thanks=r
   end
   if kind=="received" then order.rev,order.at=r.rev,r.at end
   return true
  end
  if r.rev>order.rev+1 then return nil end
  if r.rev~=order.rev+1 or r.at<order.at or order.cancelled then return false end
  if kind=="pick" then
   if order.crafter then return false end
   local offer=order.offers[r.crafter]
   if not offer then return nil end
   if offer.kind~="offer" or order.allocations[r.crafter] or not fit(order,offer.quantity) or r.at<offer.at then return false end
   selectOffer(order,offer,r.at)
  elseif kind=="edit" then
   -- A requester edit supersedes responses to the previous terms.
   if r.terms.item~=order.item or r.terms.recipe~=order.recipe or r.terms.crafter==actor then return false end
   if delivered(order)>0 or (not order.crafter and allocated(order)>0) then return false end
   order.allocations,order.externalReceipt,order.externalThanks={},nil,nil
   setTerms(order,r)
  elseif kind=="cancel" then
   if delivered(order)>0 or (not order.crafter and allocated(order)>0) then return false end
   order.cancelled,order.offers,order.allocations=r,{},{}
   order.externalReceipt,order.externalThanks=nil,nil
  else return false end
  order.rev,order.at=r.rev,r.at
  return true
 end

 local function retry(trusted)
  local changed=false
  local progressed=true
  while progressed do
   progressed=false
   for key, r in pairs(pending) do
    local ok=apply(r,trusted and trusted[key]~=nil)
    if ok~=nil then
     pending[key]=nil
     if ok then store.journal[key]=r;progressed=true;changed=true end
    end
   end
  end
  return changed
 end
 -- Rebuild the view from the same operations after /reload. No network or
 -- current roster decisions participate in restoring previously accepted data.
 local journal=store.journal
 store.journal={}
 for key,r in pairs(journal) do pending[key]=r end
 retry(journal)

 function service.CanOffer(order) return not C.Closed(order,env.now()) and env.now()<=expires(order) end

 function service.Incoming(order)
  local who=me()
  if order.requester==who or C.Closed(order,env.now()) then return false end
  if order.crafter then return order.crafter==who end
  if order.allocations[who] or order.offers[who] then return true end
  return C.Remaining(order)>0 and service.Preference(who).open and env.knows(who,order.recipe)
 end

 local function notice(r)
  local order=r.id and orders[r.id]
  if not order or order.removed or order.cancelled or (r.termsRev and r.termsRev~=order.termsRev) then return end
  local who,kind=me(),r.kind
  local buyer=order.requester==who
  local online=env.online or function() return false end
  if kind=="create" and service.Incoming(order) then return order.requester.." asks for "..order.quantity.." × "..order.name end
  if kind=="offer" and buyer and order.offers[r.actor]==r then
   if order.crafter then return r.actor.." accepted your "..order.name.." order" end
   return r.actor.." offered "..r.quantity.." × "..order.name
  end
  if kind=="pick" and r.crafter==who then return order.requester.." picked your offer for "..order.name end
  if kind=="crafted" and buyer then
   return r.actor.." finished your "..order.name..(online(r.actor) and " · Both online now: Whisper" or " · Ready for pickup")
  end
  if kind=="received" and (buyer or r.crafter==who) then
   return order.name..(C.State(order,env.now())=="Delivered" and " · Delivered" or " · Part of the order delivered")
  end
 end

 function service.Observe()
  if not ready() or not env.notice or env.muted() or env.blocked() then return end
  local who=me()
  local marks=store.notices[who] or {}
  store.notices[who]=marks
  local keys={}
  for key,r in pairs(store.journal) do
   if not marks[key] and not queued[key] and r.at>=env.now()-DAY then keys[#keys+1]=key end
  end
  table.sort(keys,function(a,b)
   local left,right=store.journal[a],store.journal[b]
   return left.at<right.at or left.at==right.at and a<b
  end)
  for _,key in ipairs(keys) do
   local message=notice(store.journal[key])
   if message then
    queued[key]=true
    if not env.notice(orders[store.journal[key].id],message,function(shown)
     queued[key]=nil
     if shown then marks[key]=true end
    end) then
     queued[key]=nil
     if env.after and not retryNotice then
      retryNotice=true
      env.after(3,function() if ns.Errors and ns.Errors.measuring then ns.Errors.Label("timer crafting notice retry") end; retryNotice=nil;service.Observe() end)
     end
     break
    end
   end
  end
 end

 local function change()
  if env.changed then env.changed() end
  service.Observe()
 end
 function service.Reconcile()
  if not ready() then return end
  if retry() then change() else service.Observe() end
 end
 local function put(r,key)
  local old=store.journal[key]
  if old then
   if old.actor~=r.actor then return false end
   if r.kind~="availability" or r.rev<old.rev or r.rev==old.rev and r.at<=old.at then return true end
  end
  local ok=apply(r)
  if ok then
   store.journal[key]=r
   pending[key]=nil
   retry()
   change()
  end
  return ok
 end
 local function packet(r) return {guild=env.guild,value=r} end
 local function send(key,r,target) env.send(key,packet(r),target) end
 local function emit(r)
  if not ready() then return false,"Wait for your guild roster." end
  r.actor,r.at=me(),r.at or env.now()
  local record,key=normalize(r,r.actor,r.at)
  if not record or not put(record,key) then return false,"This action is unavailable. Refresh the order and try again." end
  send(key,record)
  return true,r.id
 end

 function service.Inventory(peer)
  local have={guild=env.guild}
  for key,r in pairs(store.journal) do
   if r.actor==peer then have[key]=r.rev..":"..r.at end
  end
  return have
 end
 function service.OnNeed(peer,have)
  if not ready() or not env.member(peer) or have.guild~=env.guild then return false end
  local keys={}
  for key,r in pairs(store.journal) do
   if r.actor==me() and have[key]~=r.rev..":"..r.at
    and (r.kind~="remove" or env.officer(me())) then keys[#keys+1]=key end
  end
  table.sort(keys,function(a,b)
   local x,y=store.journal[a],store.journal[b]
   return x.at<y.at or x.at==y.at and a<b
  end)
  for _,key in ipairs(keys) do send(key,store.journal[key],peer) end
  return true
 end
 function service.Receive(payload,sender,dist,addressed)
  if not ready() or sender==me() or not env.member(sender) or type(payload)~="table" or payload.guild~=env.guild
   or (dist~="GUILD" and (dist~="WHISPER" or not addressed)) then return false end
  local r,key=normalize(payload.value,sender,env.now())
  if not r or r.kind=="remove" and not env.officer(sender) then return false end
  local ok=put(r,key)
  if ok==nil and not pending[key] and ns.Stores.Count(pending)<300 then pending[key]=r end
  return ok~=false
 end

 function service.Create(value)
  if not ready() then return false,"Wait for your guild roster." end
  local at=env.now()
  local t=terms(value,at)
  if not t or (t.crafter and (t.crafter==me() or not env.member(t.crafter)))
   or not env.recipe(t) then return false,"Choose a craftable item and a guild crafter." end
  store.serial=store.serial+1
  local id=me()..":"..at.."."..store.serial
  return emit({kind="create",id=id,rev=1,terms=t,at=at})
 end
 local function owner(id,rev)
  local order=orders[id]
  if order and order.requester==me() and (rev==nil or rev==order.rev) and not C.Closed(order,env.now()) then return order end
 end
 function service.Edit(id,rev,value)
  local order=owner(id,rev)
  local t=terms(value,env.now())
  if not order or allocated(order)>0 or not t or not env.recipe(t) or (t.crafter and (t.crafter==me() or not env.member(t.crafter))) then return false,"Only the requester can edit a current order." end
  return emit({kind="edit",id=id,rev=order.rev+1,terms=t})
 end
 function service.Cancel(id,rev)
  local order=owner(id,rev)
  if not order or allocated(order)>0 then return false,"Only the requester can cancel an unaccepted order." end
  return emit({kind="cancel",id=id,rev=order.rev+1})
 end
 function service.Offer(id,quantity,termsRev)
  local order=orders[id]
  if not order or not service.Incoming(order) or not env.knows(me(),order.recipe) or order.external
   or env.now()>expires(order) or order.offers[me()] or termsRev and termsRev~=order.termsRev
   or not integer(quantity,1,MAX) or not fit(order,quantity) then return false,"Choose an available quantity you can craft." end
  local have={}
  for item in pairs(order.materials) do
   if env.count then
    local bags,bank=env.count(item)
    have[item]={bags=bags or 0,bank=bank}
   end
  end
  return emit({kind="offer",id=id,rev=1,termsRev=order.termsRev,quantity=quantity,have=have})
 end
 function service.Decline(id)
  local order=orders[id]
  if not order or order.crafter~=me() or order.external or not service.Incoming(order) or not service.CanOffer(order) or order.offers[me()] then
   return false,"Only the named crafter can decline this order."
  end
  return emit({kind="decline",id=id,rev=1,termsRev=order.termsRev})
 end
 function service.Pick(id,crafter,rev)
  local order=owner(id,rev)
  local offer=order and order.offers[crafter]
  if not offer or offer.kind~="offer" or order.allocations[crafter] or not fit(order,offer.quantity) then
   return false,"Only the requester can pick an available offer."
  end
  return emit({kind="pick",id=id,rev=order.rev+1,crafter=crafter})
 end
 function service.Crafted(id)
  local order=orders[id]
  local pick=order and order.allocations[me()]
  if not pick or pick.crafted or C.Closed(order,env.now()) then return false,"Only the chosen crafter can mark this ready." end
  return emit({kind="crafted",id=id,termsRev=order.termsRev,rev=1})
 end
 local function recipient(id,crafter)
  local order=orders[id]
  if order and order.requester==me() and not order.removed and not order.cancelled then
   return order,order.allocations[crafter]
  end
 end
 function service.Received(id,crafter,method)
  local order,pick=recipient(id,crafter)
  if not order or not (pick and pick.crafted and not pick.received or order.external and order.crafter==crafter and not order.externalReceipt and service.CanOffer(order)) then
   return false,"Only the requester can confirm this pickup."
  end
  return emit({kind="received",id=id,rev=order.rev+1,termsRev=order.termsRev,crafter=crafter,method=method or "confirmed"})
 end
 function service.Thanks(id,crafter)
  local order,pick=recipient(id,crafter)
  if not order or not (pick and pick.received and not pick.thanks or order.externalReceipt and order.crafter==crafter and not order.externalThanks) then
   return false,"Only the requester can thank a crafter after pickup."
  end
  return emit({kind="thanks",id=id,rev=1,termsRev=order.termsRev,crafter=crafter})
 end
 function service.Remove(id,reason)
  if not orders[id] or orders[id].removed or not service.CanModerate() then return false,"Officer access required." end
  return emit({kind="remove",id=id,rev=1,reason=reason})
 end
 function service.Availability(open,recipe,flag)
  local old=service.Preference(me())
  local flags=copy(old.flags)
  if recipe then
   if not env.knows(me(),recipe) then return false,"Choose a recipe you know." end
   flags[recipe]=flag and true or nil
  end
  return emit({kind="availability",rev=(old.rev or 0)+1,open=open,flags=flags})
 end

 function service.Trade(partner, items)
  if not ready() or not env.member(partner) then return 0 end
  local matches={}
  for id,order in pairs(orders) do
   local own,pick=recipient(id,partner)
   if own and (pick and pick.crafted and not pick.received or order.external and order.crafter==partner and not order.externalReceipt and service.CanOffer(order)) then
    local list=matches[order.item] or {}
    list[#list+1]={id=id,quantity=pick and pick.quantity or order.quantity}
    matches[order.item]=list
   end
  end
  local count=0
  for item,list in pairs(matches) do
   -- Two plausible orders for the same item and partner need explicit selection.
   if #list==1 and (items[item] or 0)>=list[1].quantity then
    if service.Received(list[1].id,partner,"trade") then count=count+1 end
   end
  end
  return count
 end

 function service.Stats(crafter)
  local times,week,thanks={},0,0
  local cutoff=env.now()-7*DAY
  local function add(receipt,start,thanked)
   times[#times+1]=math.max(0,receipt.at-start)
   if receipt.at>=cutoff then week=week+1 end
   if thanked then thanks=thanks+1 end
  end
  for _,order in pairs(orders) do
   if not order.removed and not order.cancelled then
    for name,row in pairs(order.allocations) do
     if row.received and (not crafter or name==crafter) then add(row.received,order.createdAt,row.thanks) end
    end
    if order.externalReceipt and (not crafter or order.crafter==crafter) then add(order.externalReceipt,order.createdAt,order.externalThanks) end
   end
  end
  table.sort(times)
  local mid=math.ceil(#times/2)
  local median=times[mid]
  if median and #times%2==0 then median=(median+times[mid+1])/2 end
  return {week=week,total=#times,median=median,thanks=thanks}
 end
 function service.GuildTotals()
  local total,completed=0,0
  for _,order in pairs(orders) do
   if not order.removed then
    total=total+1
    if C.State(order,env.now())=="Delivered" then completed=completed+1 end
   end
  end
  return total,completed
 end
 function service.Export()
  if not ready() then return nil end
  local out={orders={},availability={}}
  for id,row in pairs(orders) do
   local record=copy(row)
   record.state,record.unallocated,record.delivered=C.State(row,env.now()),C.Remaining(row),delivered(row)
   out.orders[id]=record
  end
  for name,row in pairs(prefs) do out.availability[name]=copy(row) end
  return out
 end
 return service
end
do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["CraftingOrders.lua"]=true end
