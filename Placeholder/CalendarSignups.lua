-- The schedule owns occurrence keys. Each member owns their response stream;
-- bench and attendance are independent leader streams for the same character.
local _,ns=...
local C=ns.Calendar
local B={
 roles={"Tank","Healer","Damage"},
 statuses={"Going","Tentative","Late","Can't make it"},
 attendance={"Attended","Late","No-show"},
}
ns.CalendarSignups=B

local EQUIPPED={
 "Head","Neck","Shoulders","Shirt","Chest","Waist","Legs","Feet","Wrists","Hands",
 "Ring 1","Ring 2","Trinket 1","Trinket 2","Back","Main hand","Off hand","Ranged","Tabard",
}
B.slots=EQUIPPED
local LEAD=15*60
local STREAMS={"response","bench","attendance"}
local MAX_DEFERRED=256
local MAX_SLEEP=24*60*60
local MAX_DATE=4102444800.0

local function integer(value,low,high)
 return type(value)=="number" and value>=low and value<=high and value%1==0
end
local function plain(value,limit)
 return type(value)=="string" and #value<=limit and not value:find("[%c|]")
end
local function clean(value)
 return type(value)=="string" and (value:gsub("[%c|]"," "):gsub("^%s+",""):gsub("%s+$","")) or ""
end
local function has(list,value)
 for _,entry in ipairs(list)do if entry==value then return true end end
 return false
end
local function selectFields(record,fields)
 local out={}
 for _,key in ipairs(fields)do out[key]=record[key] end
 return out
end

function B.ValidSlots(slots,size)
 if slots==nil then return true end
 if type(slots)~="table" then return false end
 local total=0
 for role,count in pairs(slots)do
  if not has(B.roles,role) or not integer(count,0,1000) then return false end
  total=total+count
 end
 return size==nil or total<=size
end
function B.InputSlots(values,size)
 local slots={}
 for _,role in ipairs(B.roles)do
  if clean(values[role])~="" then
   local count=tonumber(values[role])
   if not integer(count,0,1000) then return nil,"Enter whole role counts from 0 to 1000, or leave them blank." end
   slots[role]=count
  end
 end
 if not B.ValidSlots(slots,size) then return nil,"Role slots must fit within the event maximum." end
 return next(slots) and slots or nil
end

local function api(fn,...)
 if type(fn)~="function" then return nil end
 local ok,a,b,d,e,f=pcall(fn,...)
 if ok then return a,b,d,e,f end
end
local function readable(value)
 return type(issecretvalue)~="function" or not issecretvalue(value)
end
function B.ReadSpec()
 local legacyIndex=type(GetSpecialization)=="function" and GetSpecialization
 local legacyInfo=type(GetSpecializationInfo)=="function" and GetSpecializationInfo
 local spec=C_SpecializationInfo
 local index=api(spec and spec.GetSpecialization) or api(legacyIndex)
 if type(index)~="number" or not readable(index) or index<1 then return nil end
 local id,name,_,_,role=api(spec and spec.GetSpecializationInfo,index)
 if not id then id,name,_,_,role=api(legacyInfo,index) end
 if readable(name) and plain(name,60) then
  return name,readable(role) and ({TANK="Tank",HEALER="Healer",DAMAGER="Damage"})[role] or nil
 end
end
function B.ReadGear()
 if type(GetInventoryItemLink)~="function" then return nil end
 local items={}
 for slot in ipairs(EQUIPPED)do
  local link=api(GetInventoryItemLink,"player",slot)
  if type(link)=="string" and readable(link) then
   local id=tonumber(link:match("|Hitem:(%d+)[:|]"))
   if integer(id,1,2147483647) then
    local name=clean(link:match("|h%[(.-)%]|h"))
    items[slot]={id,name~="" and plain(name,120) and name or nil}
   end
  end
 end
 if not next(items) then return nil end
 local _,equipped=api(GetAverageItemLevel)
 local average=type(equipped)=="number" and readable(equipped) and equipped>0 and equipped<=10000 and math.floor(equipped*10+.5)/10 or nil
 return {items=items,average=average}
end
function B.InviteAPI()
 if C_PartyInfo and type(C_PartyInfo.InviteUnit)=="function" then return C_PartyInfo.InviteUnit end
 if type(InviteUnit)=="function" then return InviteUnit end
end

local examples={
 {"Raid","Guild raid",25,{Tank=2,Healer=5,Damage=18},"Weekly","Meet at the raid entrance ten minutes before the start.",120},
 {"Dungeon","Guild dungeon",5,{Tank=1,Healer=1,Damage=3},"None","Meet at the dungeon entrance.",60},
 {"PvP","Battleground group",10,nil,"None","Meet in voice chat before queueing.",60},
 {"Social","Guild meetup",nil,nil,"None","Share the meeting place in the event description.",60},
 {"Other","Guild activity",nil,nil,"None","Add the meeting place and any preparation here.",60},
}
local TEMPLATE_FIELDS={"title","kind","size","roleSlots","repeatRule","notes","duration"}
local function example(kind)
 for _,row in ipairs(examples)do
  if row[1]==kind then
   return {id="example:"..kind,kind=kind,title=row[2],size=row[3],roleSlots=row[4],repeatRule=row[5],notes=row[6],duration=row[7]}
  end
 end
end
local function ordinarySize(n)
 return n==nil or integer(n,1,1000)
end
local function validTemplate(r)
 return plain(r.title,80) and r.title:find("%S") and has(C.types,r.kind) and ordinarySize(r.size)
  and B.ValidSlots(r.roleSlots,r.size) and has(C.repeats,r.repeatRule) and plain(r.notes,480)
  and (r.duration==nil or integer(r.duration,1,10080))
end

local function validProfessions(list)
 if type(list)~="table" or #list>20 then return false end
 for key,value in pairs(list)do
  if not integer(key,1,#list) or not plain(value,90) or value=="" then return false end
 end
 return true
end
local function validGear(gear)
 if gear==nil then return true end
 if type(gear)~="table" or type(gear.items)~="table" or not next(gear.items) then return false end
 if gear.average~=nil and (type(gear.average)~="number" or not (gear.average>0 and gear.average<=10000)) then return false end
 for slot,item in pairs(gear.items)do
  if not integer(slot,1,#EQUIPPED) or type(item)~="table" or not integer(item[1],1,2147483647)
   or item[2]~=nil and not plain(item[2],120) then return false end
 end
 return true
end
local RESPONSE_FIELDS={"role","status","spec","note","level","class","rank","professions","gear","joined","eligibleSince","withdrawn"}
local function validResponse(r)
 if r.withdrawn==true then return true end
 return r.withdrawn==nil and has(B.roles,r.role) and has(B.statuses,r.status)
  and plain(r.spec,60) and plain(r.note,160) and integer(r.level,1,1000)
  and plain(r.class,24) and r.class:match("^[A-Z]+$") and plain(r.rank,120)
  and validProfessions(r.professions) and validGear(r.gear)
  and integer(r.joined,0,r.at) and integer(r.eligibleSince,r.joined,r.at)
end
local function copyResponse(r)
 if r.withdrawn then return {withdrawn=true} end
 local out=selectFields(r,RESPONSE_FIELDS)
 out.professions=ns.Stores.Copy(r.professions)
 if r.gear then
  out.gear={items={},average=r.gear.average}
  for slot,item in pairs(r.gear.items)do out.gear.items[slot]={item[1],item[2]} end
 end
 return out
end
local function newer(r,old)
 if not old then return true end
 if r.rev~=old.rev then return r.rev>old.rev end
 if r.at~=old.at then return r.at>old.at end
 return r.actor>old.actor
end
local function version(r)
 return r.rev..":"..r.at..":"..r.actor
end
local function seat(status)
 return status=="Going" or status=="Late"
end
local function rosterEntry(event,key,who)
 return event.signups[key] and event.signups[key][who]
end
local function authorKey(kind,r)
 return kind..":"..r.id..":"..r.key..":"..r.character
end
local function metadata(r)
 return type(r)=="table" and plain(r.actor,120) and r.actor~=""
  and integer(r.rev,1,1000000) and integer(r.at,0,MAX_DATE)
end

function B.Attach(service,env,changed,wire,member)
 local store=env.store
 store.templates=store.templates or {}
 store.templateSerial=store.templateSerial or 0
 store.signupNotices=store.signupNotices or {}
 local queued,scheduled,deferred,deferredCount={},nil,{},0
 local hooks={}

 local function get(id,key)
  local e=service.Event(id)
  return e and e.status=="live" and C.GetOccurrence(e,key) or nil
 end
 local function leader(e,who,access)
  return access.roster[who]~=nil and
   (member(access,e.organiser)==who or service.Rights(who,access).Review==true)
 end
 function service.CanLead(e)
  return e~=nil and e.status=="live" and service.Visible(e) and leader(e,env.me(),env.access())
 end
 function service.SetRoleSlots(id,key,slots)
  local row=get(id,key)
  if not row or not service.CanLead(row.event) then return false,"Only the organiser or an officer can set role slots." end
  local now=env.now()
  if now>=row.at then return false,"Role slots close when the event starts." end
  if not B.ValidSlots(slots,row.size) then return false,"Check the role slots and event maximum." end
  local e=row.event
  e.roleOverrides=e.roleOverrides or {}
  local old=e.roleOverrides[key]
  local r={id=id,key=key,actor=env.me(),at=now,rev=(old and old.rev or 0)+1,
   start=row.at,schedule=row.event.rev,slots=ns.Stores.Copy(slots or {})}
  e.roleOverrides[key]=r
  env.send("roles:"..id..":"..key,wire("roles",r))
  changed()
  return true
 end
 function service.CanSign(row)
  return row~=nil and service.Ready() and row.event.status=="live" and env.now()<row.at
   and env.access().roster[env.me()]~=nil
 end
 function service.SignupDefaults()
  local spec,role=B.ReadSpec()
  return {role=role or "Damage",status="Going",spec=spec or "",note=""}
 end
 function service.RosterFor(row,sort)
  local rows,roles,classes,used={}, {}, {}, {}
  local access=env.access()
  for who,bundle in pairs(row.event.signups[row.key] or {})do
   local r=bundle.response
   if r and not r.withdrawn then
    local entry=selectFields(r,RESPONSE_FIELDS)
    entry.name=who
    local current=access.roster[who]
    entry.online=current~=nil and (who==env.me() or current.values and current.values[9]==true) or false
    entry.benched=bundle.bench and bundle.bench.value==true or false
    entry.attendance=bundle.attendance and bundle.attendance.value
    rows[#rows+1]=entry
    roles[r.role]=(roles[r.role] or 0)+1
    classes[r.class]=(classes[r.class] or 0)+1
   end
  end
  table.sort(rows,function(a,b)
   if a.eligibleSince~=b.eligibleSince then return a.eligibleSince<b.eligibleSince end
   return a.name<b.name
  end)
  local reserved=0
  for _,cap in pairs(row.roleSlots or {})do reserved=reserved+cap end
  local shared=row.size and math.max(0,row.size-reserved)
  local seated,waiting,unassigned=0,0,0
  for _,r in ipairs(rows)do
   if seat(r.status) then
    local cap=row.roleSlots and row.roleSlots[r.role]
    local count=used[r.role] or 0
    r.waitlisted=(cap~=nil and count>=cap) or (cap==nil and shared~=nil and unassigned>=shared) or false
    if r.waitlisted then waiting=waiting+1
    else
     seated=seated+1;used[r.role]=count+1
     if cap==nil then unassigned=unassigned+1 end
    end
   end
  end
  local roleOrder={Tank=1,Healer=2,Damage=3}
  table.sort(rows,function(a,b)
   if a.benched~=b.benched then return not a.benched end
   if sort=="Class" and a.class~=b.class then return a.class<b.class end
   if sort~="Class" and sort~="Sign-up time" and a.role~=b.role then return roleOrder[a.role]<roleOrder[b.role] end
   if a.joined~=b.joined then return a.joined<b.joined end
   return a.name<b.name
  end)
  return {rows=rows,roles=roles,classes=classes,used=used,seated=seated,waiting=waiting}
 end
 function service.MySignup(row)
  local bundle=row and rosterEntry(row.event,row.key,env.me())
  if not bundle or not bundle.response or bundle.response.withdrawn then return nil end
  for _,r in ipairs(service.RosterFor(row).rows)do if r.name==env.me() then return r end end
 end
 function service.SignupStatus(row)
  local own=service.MySignup(row)
  if not own then return "Not signed up" end
  if own.benched then return "Benched" end
  if own.waitlisted then return "Waitlisted · "..own.role end
  return own.status
 end

 local function merge(event,kind,r)
  local occurrence=event.signups[r.key] or {}
  local bundle=occurrence[r.character] or {}
  if not newer(r,bundle[kind]) then return false end
  bundle[kind]=r
  occurrence[r.character]=bundle
  event.signups[r.key]=occurrence
  return true
 end
 local function publish(row,kind,r)
  local old=rosterEntry(row.event,row.key,r.character)
  old=old and old[kind]
  local now=env.now()
  if kind=="response" and now>=row.at then return false,"Sign-ups close when the event starts." end
  r.id,r.key,r.actor,r.at,r.rev=row.id,row.key,env.me(),now,(old and old.rev or 0)+1
  r.start,r.schedule=row.at,row.event.rev
  merge(row.event,kind,r)
  env.send(authorKey(kind,r),wire(kind,r))
  changed()
  return true
 end
 function service.Sign(id,key,values)
  local row=get(id,key)
  if not service.CanSign(row) then return false,"Sign-ups close when the event starts." end
  local own=env.me()
  local previous=rosterEntry(row.event,key,own)
  previous=previous and previous.response
  if previous and previous.withdrawn then previous=nil end
  if values~=nil and type(values)~="table" then return false,"Check the sign-up fields." end
  values=values or service.SignupDefaults()
  local roster=env.access().roster[own]
  local snapshot=env.profile and env.profile() or {}
  local now=env.now()
  local record={
   character=own,role=values.role,status=values.status,spec=clean(values.spec),note=clean(values.note),
   level=snapshot.level or roster.values and roster.values[4],class=snapshot.class or roster.values and roster.values[11],
   rank=clean(roster.rankName),professions=snapshot.professions or {},gear=B.ReadGear(),
   at=now,joined=previous and previous.joined or now,eligibleSince=now,
  }
  if previous and previous.role==record.role and seat(previous.status) and seat(record.status) then
   record.eligibleSince=previous.eligibleSince
  end
  if not validResponse(record) then return false,"Check the character details, role, status, spec and note." end
  return publish(row,"response",record)
 end
 function service.Withdraw(id,key)
  local row=get(id,key)
  if not service.CanSign(row) then return false,"Sign-ups close when the event starts." end
  local bundle=rosterEntry(row.event,key,env.me())
  if not bundle or not bundle.response or bundle.response.withdrawn then return false,"You have no sign-up to withdraw." end
  return publish(row,"response",{character=env.me(),withdrawn=true})
 end
 function service.SetBench(id,key,who,benched)
  local row=get(id,key)
  if not row or not service.CanLead(row.event) then return false,"Only the organiser or an officer can change the bench." end
  local bundle=rosterEntry(row.event,key,who)
  if not bundle or not bundle.response or bundle.response.withdrawn or type(benched)~="boolean" then
   return false,"Choose a signed-up character."
  end
  return publish(row,"bench",{character=who,value=benched})
 end
 function service.SetAttendance(id,key,who,value)
  local row=get(id,key)
  if not row or not service.CanLead(row.event) then return false,"Only the organiser or an officer can record attendance." end
  if env.now()<row.at then return false,"Attendance opens at the start time." end
  local bundle=rosterEntry(row.event,key,who)
  if not bundle or not bundle.response or bundle.response.withdrawn or not has(B.attendance,value) then
   return false,"Choose a signed-up character and attendance status."
  end
  return publish(row,"attendance",{character=who,value=value})
 end
 function service.InviteGroup(id,key)
  local row=get(id,key)
  if not row or not service.CanLead(row.event) then return false,"Only the organiser or an officer can invite the group." end
  local invite=B.InviteAPI()
  if not invite then return false,"Group invitations are unavailable in this client." end
  local roster=env.access().roster
  local count=0
  for _,r in ipairs(service.RosterFor(row).rows)do
   if r.online and r.name~=env.me() and r.status=="Going" and not r.waitlisted and not r.benched then
    local ok,accepted=pcall(invite,roster[r.name].fullName or r.name)
    if ok and accepted~=false then count=count+1 end
   end
  end
  return true,count
 end

 function service.Templates()
  if not service.Rights().Review then return {} end
  local rows={}
  for _,row in ipairs(examples)do
   local base=example(row[1])
   rows[#rows+1]=ns.Stores.Copy(store.templates[base.id] or base)
  end
  local custom={}
  for id,r in pairs(store.templates)do if id:sub(1,8)~="example:" then custom[#custom+1]=r end end
  table.sort(custom,function(a,b)if a.title~=b.title then return a.title<b.title end;return a.id<b.id end)
  for _,r in ipairs(custom)do rows[#rows+1]=ns.Stores.Copy(r) end
  return rows
 end
 function service.SaveTemplate(snapshot,id)
  if not service.Rights().Review then return false,"Only officers can save event templates." end
  if not validTemplate(snapshot) then return false,"Check the template fields." end
  if id and not store.templates[id] and not example(id:match("^example:(.+)$")) then return false,"This template is unavailable." end
  local now=env.now()
  if not id then
   store.templateSerial=store.templateSerial+1
   id=env.me()..":"..string.format("%.0f.%d",now,store.templateSerial)
  end
  local r=ns.Stores.Copy(selectFields(snapshot,TEMPLATE_FIELDS))
  r.id,r.actor,r.at,r.rev=id,env.me(),now,(store.templates[id] and store.templates[id].rev or 0)+1
  store.templates[id]=r
  env.send("template:"..id,wire("template",r))
  changed()
  return true,id
 end
 local function receiveTemplate(r,sender)
  if not service.Rights(sender).Review or not service.Rights().Review then return false end
  if not metadata(r) or r.actor~=sender or not plain(r.id,164) or not validTemplate(r) then return false end
  local kind=r.id:match("^example:(.+)$")
  if kind and not example(kind) or not kind and not r.id:match("^.+:%d+%.%d+$") then return false end
  if r.rev==1 and not kind and r.id:sub(1,#sender+1)~=sender..":" then return false end
  if newer(r,store.templates[r.id]) then
   local value=ns.Stores.Copy(selectFields(r,TEMPLATE_FIELDS))
   value.id,value.actor,value.at,value.rev=r.id,r.actor,r.at,r.rev
   store.templates[r.id]=value
   changed()
  end
  return true
 end
 local function each(fn,roleFn)
  for _,e in pairs(store.events)do
   if e.status=="live" or e.status=="cancelled" then
    for _,r in pairs(e.roleOverrides or {})do roleFn(r) end
    for _,occurrence in pairs(e.signups)do
     for _,bundle in pairs(occurrence)do
      for _,kind in ipairs(STREAMS)do if bundle[kind] then fn(kind,bundle[kind]) end end
     end
    end
   end
  end
 end
 function hooks.Inventory(target,have)
  if not env.access().roster[target] then return end
  each(function(kind,r)
   if r.actor==target then have[authorKey(kind,r)]=version(r) end
  end,function(r)
   if r.actor==target then have["roles:"..r.id..":"..r.key]=version(r) end
  end)
  if service.Rights(target).Review then
   for id,r in pairs(store.templates)do have["template:"..id]=version(r) end
  end
 end
 function hooks.OnNeed(target,have)
  if not env.access().roster[target] then return end
  each(function(kind,r)
   local key=authorKey(kind,r)
   if r.actor==env.me() and have[key]~=version(r) then env.send(key,wire(kind,r),target) end
  end,function(r)
   local key="roles:"..r.id..":"..r.key
   if r.actor==env.me() and have[key]~=version(r) then env.send(key,wire("roles",r),target) end
  end)
  if service.Rights(target).Review and service.Rights().Review then
   for id,r in pairs(store.templates)do
    local key="template:"..id
    if r.actor==env.me() and have[key]~=version(r) then env.send(key,wire("template",r),target) end
   end
  end
 end
 local function receive(kind,r,sender)
  local access=env.access()
  if not access.roster[sender] or not metadata(r) or r.actor~=sender or not plain(r.id,164)
   or not r.id:match("^.+:%d+%.%d+$") or not plain(r.key,32)
   or not integer(r.start,0,MAX_DATE) or r.start%60~=0 or not integer(r.schedule,1,1000000)
   or r.at>env.now()+15 then return false end
  local token,index=r.key:match("^(%d+):(%d+)$")
  token,index=tonumber(token),tonumber(index)
  if not integer(token,1,1000000) or not integer(index,0,40000) or r.key~=token..":"..index then return false end
  local value
  if kind=="roles" then
   if type(r.slots)~="table" or not B.ValidSlots(r.slots) then return false end
   value={slots=ns.Stores.Copy(r.slots)}
  else
   if not ns.Identity.ValidName(r.character,120) then return false end
   if kind=="response" then
    if r.character~=sender or not validResponse(r) then return false end
    value=copyResponse(r)
   elseif kind=="bench" then
    if type(r.value)~="boolean" then return false end
    value={value=r.value}
   elseif has(B.attendance,r.value) then value={value=r.value}
   else return false end
  end
  local subject=kind~="roles" and r.character or nil
  value.id,value.key,value.actor,value.at,value.rev,value.character=r.id,r.key,r.actor,r.at,r.rev,subject
  value.start,value.schedule=r.start,r.schedule
  local event=store.events[r.id]
  local row=event and C.RecordOccurrence(event,r.key)
  if not event or event.status=="pending" or r.schedule>event.rev then
   if event and event.status~="live" and event.status~="pending" then return false end
   if event and kind~="response" and not leader(event,sender,access) then return false end
   local key=kind..":"..r.id..":"..r.key..":"..(subject or "")..":"..sender
   local old=deferred[key]
   if not old and deferredCount>=MAX_DEFERRED then return false end
   if not old then deferredCount=deferredCount+1 end
   if not old or newer(r,old.record) then deferred[key]={kind=kind,record=value} end
   return true
  end
  if event.status~="live" and event.status~="cancelled" then return false end
  local created=tonumber(event.id:match(":(%d+)%.%d+$"))
  if not created or r.at<created or token>event.serial then return false end
  -- A later schedule can move or retire a key. Old responses retain their
  -- authoring window and stay attached to that key, even on a new peer.
  if (not row or r.start~=row.at) and (r.schedule>=event.rev or r.at>event.at) then return false end
  if kind=="response" then
   if r.at>=r.start or not r.withdrawn and r.joined<created then return false end
  elseif not leader(event,sender,access) then return false
  elseif kind=="attendance" and r.at<r.start or kind=="roles" and r.at>=r.start then return false end
  if kind=="roles" then
   if row and r.schedule==event.rev and not B.ValidSlots(r.slots,row.size) then return false end
   event.roleOverrides=event.roleOverrides or {}
   if newer(r,event.roleOverrides[r.key]) then event.roleOverrides[r.key]=value;changed() end
  elseif merge(event,kind,value) then changed() end
  return true
 end
 function hooks.Receive(kind,value,sender)
  if kind=="template" then return receiveTemplate(value,sender) end
  if kind~="roles" and not has(STREAMS,kind) then return false end
  return receive(kind,value,sender)
 end
 function hooks.ScheduleChanged(event)
  local pendingEvent={}
  for key,pending in pairs(deferred)do
   if pending.record.id==event.id then
    deferred[key]=nil;deferredCount=deferredCount-1
    pendingEvent[#pendingEvent+1]=pending
   end
  end
  for _,pending in ipairs(pendingEvent)do receive(pending.kind,pending.record,pending.record.actor) end
 end
 function hooks.Observe()
  if not env.notice then return end
  local now,me=env.now(),env.me()
  local nextWake
  local function wake(at)
   if not nextWake or at<nextWake then nextWake=at end
  end
  local function notify(row,marks,id,tag,value,note)
   local token=id..":"..tag
   if queued[token] then return end
   queued[token]=true
   local function finished(delivered)
    queued[token]=nil
    if delivered and service.Ready() then marks[tag]=value end
   end
   if not env.notice(row,note,finished) then finished(false);wake(now+30) end
  end
  for id,event in pairs(store.events)do
   if event.status=="live" then
    for key,entries in pairs(event.signups)do
     local own=entries[me] and entries[me].response
     local occurrence=own and C.GetOccurrence(event,key)
     if occurrence and now<occurrence.at then
      local noticeId=id..":"..key..":"..me
      local marks=store.signupNotices[noticeId]
      if not marks then marks={};store.signupNotices[noticeId]=marks end
      local response=not own.withdrawn and service.MySignup(occurrence)
      if response and response.waitlisted then marks.waiting=true
      elseif marks.waiting and response and seat(response.status) then
       notify(occurrence,marks,noticeId,"waiting",false,"A "..response.role:lower().." spot opened. You're off the waitlist.")
      else marks.waiting=nil end
      if response and response.status~="Can't make it" and marks.reminded~=occurrence.at then
       local reminder=occurrence.at-LEAD
       if now>=reminder then
        notify(occurrence,marks,noticeId,"reminded",occurrence.at,"Starts in "..math.ceil((occurrence.at-now)/60).." min · "..service.SignupStatus(occurrence))
       else wake(reminder) end
      end
      wake(occurrence.at)
     end
    end
   end
  end
  if nextWake then nextWake=math.min(nextWake,now+MAX_SLEEP) end
  if nextWake and env.after and (not scheduled or nextWake<scheduled.at) then
   local ticket={at=nextWake}
   scheduled=ticket
   env.after(math.max(1,nextWake-now),function()
    if ns.Errors and ns.Errors.measuring then ns.Errors.Label("timer calendar sign-ups") end
    if scheduled~=ticket then return end
    scheduled=nil
    if service.Ready() then changed() end
   end)
  end
 end
 return hooks
end
do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["CalendarSignups.lua"]=true end
