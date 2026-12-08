-- Calendar records, recurrence and authority. The client injects the guild roster and transport.
local _,ns=...
local C={types={"Raid","Dungeon","PvP","Social","Other"},
 repeats={"None","Weekly","Every 2 weeks","Monthly"},answers={"Accept","Tentative","Decline"},
 rights={"Propose","Create","Review","Invite"}}
ns.Calendar=C
local D=ns.CalendarTime
local EPOCH=946684800 -- 2000-01-01
local MAX_DATE=4102444800.0 -- 2100-01-01
local MAX_INVITEES=40
local function member(access,name)
 return (access.resolve or ns.Identity.ForAccess(access).Resolve)(name,false)
end
local function integer(v,lo,hi)return type(v)=="number"and v%1==0 and v>=lo and v<=hi end
local function text(v,max,empty)
 return type(v)=="string"and #v<=max and not v:find("[%c|]") and (empty or v:find("%S"))
end
local function clean(v)
 v=tostring(v or ""):gsub("[%c|]"," ")
 return (v:gsub("^%s+",""):gsub("%s+$",""))
end
local function contains(list,v)
 for _,value in ipairs(list)do if value==v then return true end end
 return false
end
local function bounded(t,limit)
 if type(t)~="table"then return false end
 local n=0
 for _ in pairs(t)do n=n+1;if n>limit then return false end end
 return true
end
local function rankNames(access)
 local names={}
 for i,name in pairs(access.rankNames or {})do names[i]=name end
 for _,row in pairs(access.roster)do names[row.rank]=row.rankName end
 return names
end
function C.DefaultRights(access)
 local names=rankNames(access)
 local officers=ns.Points.DefaultRanks(access.roster,names)
 local minimum
 for index,name in pairs(names)do
  local label=tostring(name):lower():gsub("[%s%p]","")
  if label=="member"then minimum=not minimum and index or math.min(index,minimum)end
  if label=="veteranexpeditionofficer"then officers[index]=true end
 end
 local ranks={[0]={Propose=true,Create=true,Review=true,Invite=true}}
 for index in pairs(names)do
  if index~=0 then
   local eligible=minimum~=nil and index<=minimum
   ranks[index]={Propose=eligible,Create=officers[index]==true,Review=officers[index]==true,Invite=eligible}
  end
 end
 return ranks
end
function C.Access(access,settings,name)
 local who=member(access,name)
 local row=who and access.roster[who]
 if not row then return nil end
 local rank=row.rank
 local selected=rank~=0 and settings and settings.ranks[rank]
 return selected or C.DefaultRights(access)[rank],rank
end
function C.AccessList(access,settings)
 local out,names,defaults={},rankNames(access),C.DefaultRights(access)
 for i=0,ns.Points.MAX_RANK do
  if names[i]then out[#out+1]={index=i,name=names[i],rights=i~=0 and settings and settings.ranks[i] or defaults[i]}end
 end
 return out
end

local function detail(v)
 return type(v)=="table" and text(v.title,80) and text(v.notes,480,true) and contains(C.types,v.kind)
  and integer(v.start,EPOCH,MAX_DATE) and v.start%60==0 and integer(v.offset,-54000,54000)
  and (v.duration==nil or integer(v.duration,1,10080)) and (v.size==nil or integer(v.size,1,1000))
  and (v.roleSlots==nil or ns.CalendarSignups and ns.CalendarSignups.ValidSlots(v.roleSlots,v.size))
end
local function schedule(v)
 return detail(v) and contains(C.repeats,v.repeatRule)
  and (v.ends==nil or integer(v.ends,v.start+v.offset-(v.start+v.offset)%D.day,MAX_DATE) and v.ends%D.day==0)
end
function C.Input(values,offset)
 if offset==nil then return nil,"Server calendar time is unavailable. Try again after the guild loads."end
 local day,clock=D.ParseDate(values.day),D.ParseClock(values.clock)
 if not day or not clock then return nil,"Enter a server date as YYYY-MM-DD and a time as HH:MM."end
 local ends=values.repeatRule~="None"and clean(values.ends)or ""
 local v={title=clean(values.title),notes=clean(values.notes),kind=values.kind,start=day+clock-offset,offset=offset,
  duration=tonumber(values.duration),size=tonumber(values.size),repeatRule=values.repeatRule,ends=D.ParseDate(ends)}
 if not text(v.title,80)then return nil,"Enter a title of up to 80 bytes."end
 if ends~=""and (not v.ends or v.ends<day)then return nil,"Enter an end date on or after the first occurrence."end
 if clean(values.duration)~=""and not integer(v.duration,1,10080)then return nil,"Enter a duration from 1 to 10080 minutes."end
 if clean(values.size)~=""and not integer(v.size,1,1000)then return nil,"Enter a maximum size from 1 to 1000."end
 if values.roleSlots and ns.CalendarSignups then
  local slots,err=ns.CalendarSignups.InputSlots(values.roleSlots,v.size)
  if err then return nil,err end
  v.roleSlots=slots
 end
 if not schedule(v)then return nil,"Check the event fields. Notes can contain up to 480 bytes."end
 return v
end
local function atIndex(segment,index,ignoreBound)
 if not integer(index,0,40000)or not ignoreBound and segment.stop and index>=segment.stop then return nil end
 local civil=segment.start+segment.offset
 if index>0 then
  if segment.repeatRule=="None"then return nil
  elseif segment.repeatRule=="Monthly"then
   local y,m,d,h,min=D.Parts(civil)
   y,m=D.AddMonth(y,m,index)
   civil=D.Civil(y,m,math.min(d,D.Days(y,m)),h,min)
   if not civil then return nil end
  else civil=civil+index*D.day*(segment.repeatRule=="Weekly"and 7 or 14)end
 end
 if civil>MAX_DATE or segment.ends and civil>=segment.ends+D.day then return nil end
 return civil-segment.offset
end
local function key(segment,index)return segment.token..":"..index end
local function occurrence(event,segment,index,at,override)
 local v=override or segment
 local capacity=type(event.roleOverrides)=="table" and event.roleOverrides[key(segment,index)]
 if type(capacity)~="table"or type(capacity.slots)~="table"or not ns.CalendarSignups
  or not ns.CalendarSignups.ValidSlots(capacity.slots,v.size)then capacity=nil end
 return {id=event.id,key=key(segment,index),token=segment.token,index=index,at=override and v.start or at,
  offset=v.offset,title=v.title,kind=v.kind,notes=v.notes,duration=v.duration,size=v.size,roleSlots=capacity and capacity.slots or v.roleSlots,roleOverride=capacity~=nil,
  repeatRule=segment.repeatRule,ends=segment.ends,event=event,moved=override~=nil}
end
local function findOccurrence(event,k,historical)
 local token,index=tostring(k):match("^(%d+):(%d+)$")
 index=tonumber(index)
 if not token then return nil end
 for _,segment in ipairs(event.segments)do
  if segment.token==tonumber(token)then
   local at=atIndex(segment,index,historical)
   if not at then return nil end
   local override=event.exceptions[k]
   if override~=false or historical then return occurrence(event,segment,index,at,override or nil)end
  end
 end
end
function C.GetOccurrence(event,k)return findOccurrence(event,k,false)end
-- A skip or a truncated segment can still have archived sign-up records.
function C.RecordOccurrence(event,k)return findOccurrence(event,k,true)end
function C.Occurrences(event,first,last,civil,limit)
 local out={}
 local function add(row)
  local at=row.at+(civil and row.offset or 0)
  if at>=first and at<last then out[#out+1]=row end
 end
 for _,segment in ipairs(event.segments)do
  local count=0
  local start=segment.start+(civil and segment.offset or 0)
  local index=0
  if segment.repeatRule=="Monthly"and start<first then
   local sy,sm=D.Parts(segment.start+segment.offset)
   local y,m=D.Parts(first+(civil and 0 or segment.offset))
   index=math.max(0,(y-sy)*12+m-sm)
  elseif segment.repeatRule~="None"then
   local step=D.day*(segment.repeatRule=="Weekly"and 7 or 14)
   index=math.max(0,math.ceil((first-start)/step))
  end
  while true do
   local at=atIndex(segment,index,historical)
   if not at or at+(civil and segment.offset or 0)>=last then break end
   if event.exceptions[key(segment,index)]==nil then
    local before=#out
    add(occurrence(event,segment,index,at))
    count=count+#out-before
    if limit and count>=limit then break end
   end
   index=index+1
  end
 end
 for k,v in pairs(event.exceptions)do
  if v then
   local row=C.GetOccurrence(event,k)
   if row then add(row)end
  end
 end
 return out
end

local function validEvent(e)
 if type(e)~="table"or not text(e.organiser,120)or not text(e.id,164)or not text(e.actor,120)
  or e.id:sub(1,#e.organiser+1)~=e.organiser..":" or not e.id:sub(#e.organiser+2):match("^%d+%.%d+$")
  or not integer(e.rev,1,1000000) or not integer(e.at,0,MAX_DATE) or not integer(e.serial,1,1000000)
  or not bounded(e.segments,128)or #e.segments<1 or not bounded(e.exceptions,256)
  or not bounded(e.invitees,MAX_INVITEES)or type(e.signups)~="table"then return false end
 local expected={pending="proposal",declined="review",cancelled="review",private="invite"}
 if e.status=="live"then
  if e.phase~="direct"and e.phase~="review"then return false end
 elseif expected[e.status]~=e.phase or not expected[e.status]then return false end
 if not text(e.reason,240,e.status~="declined")then return false end
 if e.phase~="review"and e.actor~=e.organiser then return false end
 if (e.phase=="direct"or e.phase=="invite")and e.rev~=1 then return false end
 if (e.status=="private")~=(next(e.invitees)~=nil)then return false end
 for who,value in pairs(e.invitees)do if not text(who,120)or who==e.organiser or value~=true then return false end end
 local tokens={}
 for i,segment in pairs(e.segments)do
  if not integer(i,1,#e.segments)or not schedule(segment)or not integer(segment.token,1,e.serial)
   or tokens[segment.token]or segment.stop~=nil and not integer(segment.stop,0,40001)then return false end
  if i<#e.segments and not segment.stop or i==#e.segments and segment.stop then return false end
  tokens[segment.token]=true
 end
 for k,v in pairs(e.exceptions)do
  if not text(k,32)or not k:match("^%d+:%d+$")or v~=false and not detail(v)then return false end
 end
 return true
end

local function validSettings(value)
 if type(value)~="table"or not integer(value.rev,1,1000000)or not integer(value.at,0,MAX_DATE)
  or not text(value.actor,120)or not bounded(value.ranks,10)or value.ranks[0]~=nil then return false end
 for i,row in pairs(value.ranks)do
  if not integer(i,1,ns.Points.MAX_RANK)or not bounded(row,#C.rights)then return false end
  for _,right in ipairs(C.rights)do if type(row[right])~="boolean"then return false end end
 end
 return true
end
local function newer(value,old)
 if not old then return true end
 -- Moderation permanently closes the organiser's provisional revision stream.
 if (value.phase=="review")~=(old.phase=="review")then return value.phase=="review"end
 if value.phase=="review"and old.phase=="review"and (value.status=="declined")~=(old.status=="declined")then
  return value.status~="declined"
 end
 if value.phase=="review"and old.phase=="review"and (value.status=="cancelled")~=(old.status=="cancelled")then
  return value.status=="cancelled"
 end
 if value.rev~=old.rev then return value.rev>old.rev end
 if value.at~=old.at then return value.at>old.at end
 return (value.actor or "")>(old.actor or "")
end
local function sorted(rows)
 table.sort(rows,function(a,b)
  if a.at~=b.at then return a.at<b.at end
  if a.title~=b.title then return a.title<b.title end
  if a.id~=b.id then return a.id<b.id end
  return a.key<b.key
 end)
 return rows
end
function C.New(env)
 local hasStore=env.store
 hasStore.events=hasStore.events or {}
 hasStore.answers=hasStore.answers or {}
 hasStore.seen=hasStore.seen or {}
 local service={}
 local function mine()return env.me()end
 function service.Ready()return env.live()end
 function service.Rights(who,access)
  if not env.live()then return {}end
  return C.Access(access or env.access(),hasStore.settings,who or mine())or {}
 end
 function service.RankList(defaults)
  local settings=not defaults and hasStore.settings or nil
  return C.AccessList(env.access(),settings)
 end
 function service.Roster()return env.access().roster end
 function service.CanSetRights()
  return env.live()and ns.Points.IsAdmin(env.access(),mine())
 end
 function service.Offset()return env.offset(env.now())end
 function service.Now()return env.now()end
 local function is(e,who,access)return member(access,e.organiser)==who end
 local function invited(e,who,access)
  for name in pairs(e.invitees)do if member(access,name)==who then return true end end
  return false
 end
 local function visible(e,who,access,review)
  if e.status=="private"then return is(e,who,access)or invited(e,who,access)end
  if e.status=="pending"or e.status=="declined"then return is(e,who,access)or review end
  return true
 end
 function service.Visible(e)
  if not env.live()then return false end
  local access=env.access()
  return visible(e,mine(),access,service.Rights(nil,access).Review)
 end
 function service.Event(id)
  local e=hasStore.events[id]
  return e and service.Visible(e)and e or nil
 end
 function service.IsOrganiser(event)
  return is(event,mine(),env.access())
 end
 function service.AnswerFor(event,who)
  if not service.Visible(event)then return nil end
  local access=env.access()
  local name=member(access,who or mine())
  if not name or name~=mine()and not is(event,mine(),access)then return nil end
  local answers=hasStore.answers[event.id]or {}
  return answers[name]
 end
 function service.Status(event)
  if event.status=="private"then
   local a=service.AnswerFor(event)
   return a and ({Accept="Accepted",Decline="Declined",Tentative="Tentative"})[a.value]or
    (is(event,mine(),env.access())and "Organising"or "Invitation")
  end
  return ({pending="Pending",live="Approved",declined="Declined",cancelled="Cancelled"})[event.status]
 end
 function service.Rows(first,last,mode,limit)
  local rows={}
  if not env.live()then return rows end
  local access=env.access()
  local who=mine()
  local review=service.Rights(who,access).Review
  for _,e in pairs(hasStore.events)do
   if visible(e,who,access,review)and not (mode=="next"and (e.status=="cancelled"or e.status=="declined"or
    e.status=="pending"and not is(e,who,access)or e.status=="private"and
    (hasStore.answers[e.id]or {})[who]and hasStore.answers[e.id][who].value=="Decline"))then
    for _,row in ipairs(C.Occurrences(e,first,last,mode=="month",limit))do rows[#rows+1]=row end
   end
  end
  return sorted(rows)
 end
 function service.Next()
  return service.Rows(env.now(),MAX_DATE,"next",1)[1]
 end
 function service.Pending()
  local out={}
  if not service.Rights().Review then return out end
  for _,e in pairs(hasStore.events)do
   if e.status=="pending"then
    local row=C.GetOccurrence(e,key(e.segments[1],0))
    if row then out[#out+1]=row end
   end
  end
  return sorted(out)
 end
 function service.Unanswered()
  local rows={}
  if not env.live()then return rows end
  local access=env.access()
  local who=mine()
  for _,e in pairs(hasStore.events)do
   if e.status=="private"and invited(e,who,access)and not (hasStore.answers[e.id]or {})[who]then
    local row=sorted(C.Occurrences(e,env.now(),MAX_DATE,false,1))[1]
    if row then rows[#rows+1]=row end
   end
  end
  return sorted(rows)
 end
 local queuedNotices={}
 local signups
 function service.Observe()
  if not env.live()then return end
  if signups then signups.Observe()end
  for _,row in ipairs(service.Unanswered())do
   local id=row.id
   if not hasStore.seen[id]and not queuedNotices[id]then
    queuedNotices[id]=true
    local function finished(delivered)
     queuedNotices[id]=nil
     if delivered and env.live()then hasStore.seen[id]=true end
    end
    if not env.toast(row,finished)then finished(false)end
   end
  end
 end
 local function changed()
  env.changed()
  service.Observe()
 end
 local function wire(kind,value)
  return {guild=env.guild,kind=kind,value=ns.Stores.Copy(value)}
 end
 if ns.CalendarSignups then signups=ns.CalendarSignups.Attach(service,env,changed,wire,member)end
 local function schedulePacket(e)
  local snapshot={}
  for k,v in pairs(e)do if k~="signups"and k~="roleOverrides"then snapshot[k]=v end end
  snapshot.signups={}
  return wire("event",snapshot)
 end
 local function writable(e,access,who)
  local rights=service.Rights(who,access)
  if e.phase=="review"then return rights.Review end
  if not is(e,who,access)then return false end
  if e.phase=="proposal"then return rights.Propose end
  if e.phase=="direct"then return rights.Create end
  return rights.Invite
 end
 local function sendEvent(e,target)
  local access=env.access()
  if not writable(e,access,mine())then return end
  local public=e.status=="live"or e.status=="cancelled"
  if not target and public then env.send("event:"..e.id,schedulePacket(e));return end
  local function sendTo(who)
   if who~=mine()and visible(e,who,access,service.Rights(who,access).Review)then
    env.send("event:"..e.id,schedulePacket(e),who)
   end
  end
  if target then sendTo(target)
  elseif e.status=="private"then
   for name in pairs(e.invitees)do
    local who=member(access,name)
    if who then sendTo(who)end
   end
  else
   for who in pairs(access.roster)do sendTo(who)end
  end
 end
 local function sendAnswer(e,a)
  local organiser=member(env.access(),e.organiser)
  if organiser and organiser~=mine()then env.send("answer:"..e.id,wire("answer",a),organiser)end
 end
 local function version(v)return v.rev..":"..v.at..":"..(v.phase or "")..":"..(v.actor or "")end
 function service.Inventory(target)
  local have={guild=env.guild}
  local access=env.access()
  local review=service.Rights(target,access).Review
  for id,e in pairs(hasStore.events)do
   if visible(e,target,access,review) then have["event:"..id]=version(e)end
   local a=(hasStore.answers[id]or {})[target]
   if a and e.status=="private"and is(e,mine(),access)and invited(e,target,access)then have["answer:"..id]=version(a)end
  end
  if hasStore.settings then have.settings=version(hasStore.settings)end
  if signups then signups.Inventory(target,have)end
  return have
 end
 function service.OnNeed(target,have)
  if not env.live()or have.guild~=env.guild then return false end
  local settings=hasStore.settings
  if settings and service.CanSetRights()and member(env.access(),settings.actor)==mine()and have.settings~=version(settings)then
   env.send("settings",wire("settings",settings),target)
  end
  for id,e in pairs(hasStore.events)do
   if have["event:"..id]~=version(e)then sendEvent(e,target)end
   local a=(hasStore.answers[id]or {})[mine()]
   if a and have["answer:"..id]~=version(a)and is(e,target,env.access())then sendAnswer(e,a)end
  end
  if signups then signups.OnNeed(target,have)end
 end
 function service.Receive(packet,sender,distribution,addressed)
  if not env.live()or packet.guild~=env.guild then return false end
  local access=env.access()
  local who=mine()
  local e=packet.value
  local whisper=distribution=="WHISPER"and addressed
  if not whisper and distribution~="GUILD"then return false end
  if packet.kind=="settings"then
   if not validSettings(e)or not ns.Points.IsAdmin(access,sender)or member(access,e.actor)~=sender then return false end
   if newer(e,hasStore.settings)then hasStore.settings=e;changed()end
  elseif packet.kind=="event"then
   if not validEvent(e) or not writable(e,access,sender)then return false end
   if (e.status~="live"and e.status~="cancelled")and not whisper then return false end
   if not visible(e,who,access,service.Rights(who,access).Review)then return false end
   local old=hasStore.events[e.id]
   if old and ((old.status=="private")~=(e.status=="private")or e.organiser~=old.organiser)then return false end
   if newer(e,old)then
    -- Schedule packets cannot author or roll back any occurrence response.
    e.signups=old and old.signups or {}
    e.roleOverrides=old and old.roleOverrides or nil
    hasStore.events[e.id]=e
    if signups then signups.ScheduleChanged(e)end
    changed()
   end
  elseif packet.kind=="answer"then
   if not whisper or type(e)~="table"or not text(e.id,164)or not text(e.actor,120)
    or not integer(e.rev,1,1000000)or not integer(e.at,0,MAX_DATE)or not contains(C.answers,e.value)
    or member(access,e.actor)~=sender then return false end
   local event=hasStore.events[e.id]
   if not event or event.status~="private"or not is(event,who,access)or not invited(event,sender,access)then return false end
   local replies=hasStore.answers[e.id]or {}
   if newer(e,replies[sender])then replies[sender]=e;hasStore.answers[e.id]=replies;changed()end
  elseif signups then return signups.Receive(packet.kind,e,sender)
  else return false end
  return true
 end
 function service.SetAccess(ranks,reset)
  if not service.CanSetRights()then return false,"Only the Guild Master or a points administrator can change calendar access."end
  local old=hasStore.settings
  local settings=ns.Stores.Copy(not reset and old and old.ranks or {})
  for i,row in pairs(ranks)do settings[i]=ns.Stores.Copy(row)end
  local config={ranks=settings,actor=mine(),at=env.now(),rev=(old and old.rev or 0)+1}
  if not validSettings(config)then return false,"Check the selected rank rights."end
  hasStore.settings=config
  env.send("settings",wire("settings",config))
  changed()
  return true
 end
 local function save(e)
  if not validEvent(e)then return false,"The event exceeds the supported calendar limits."end
  hasStore.events[e.id]=e
  sendEvent(e)
  changed()
  return true,e.id
 end
 function service.Create(v,personal,invitees)
  if not schedule(v)then return false,"Check the event fields."end
  local rights=service.Rights()
  local phase,status
  if personal then
   if not rights.Invite then return false,"Your rank cannot send personal invitations."end
   if not bounded(invitees,MAX_INVITEES)or not next(invitees)then return false,"Pick between 1 and 40 guild members."end
   local roster=service.Roster()
   for who in pairs(invitees)do if not roster[who]or who==mine()then return false,"Pick other characters from the guild roster."end end
   phase,status="invite","private"
  elseif rights.Create then phase,status="direct","live"
  elseif rights.Propose then phase,status="proposal","pending"
  else return false,"Your rank cannot propose or create events."end
  local now=env.now()
  local seq=(hasStore.serial or 0)+1
  hasStore.serial=seq
  local id=mine()..":"..string.format("%.0f.%d",now,seq)
  v=ns.Stores.Copy(v);v.token=1
  return save({id=id,organiser=mine(),actor=mine(),status=status,phase=phase,rev=1,at=now,reason="",serial=1,
   segments={v},exceptions={},invitees=personal and ns.Stores.Copy(invitees)or {},signups={}})
 end
 function service.CanEdit(event)
  if not event or not service.Visible(event)then return false end
  local rights=service.Rights()
  return event.status=="live"and rights.Review or event.status=="pending"and
   (rights.Review or rights.Propose and is(event,mine(),env.access()))
 end
 function service.Change(id,rev,action,v,k,reason)
  local old=service.Event(id)
  if not old or old.rev~=rev then return false,"This event changed. Reopen it to see the latest details."end
  if not service.CanEdit(old)then return false,"Your rank cannot change this event."end
  local rights=service.Rights()
  local e={}
  for field,value in pairs(old)do e[field]=field=="signups"and value or ns.Stores.Copy(value)end
  e.rev,e.at,e.actor=old.rev+1,env.now(),mine()
  if rights.Review and (old.status=="live"or action~="edit")then e.phase="review"end
  if action=="approve"or action=="decline"then
   if not rights.Review or old.status~="pending"then return false,"Only an event reviewer can decide a pending proposal."end
   if action=="decline"then
    reason=clean(reason)
    if not text(reason,240)then return false,"Enter a reason of up to 240 bytes."end
    e.reason,e.status=reason,"declined"
   else
    if v then
     if not schedule(v)then return false,"Check the event fields."end
     v=ns.Stores.Copy(v);v.token=1;e.segments={v}
    end
    e.status="live"
   end
  elseif action=="edit"then
   if old.status~="pending"or not is(old,mine(),env.access())then return false,"Only the organiser can revise a pending proposal."end
   if not schedule(v)then return false,"Check the event fields."end
   v=ns.Stores.Copy(v);v.token=1;e.segments={v}
  elseif not rights.Review or old.status~="live"then return false,"Only an event reviewer can manage an approved event."
  elseif action=="cancel"then e.status="cancelled"
  else
   local row=C.GetOccurrence(old,k)
   if not row then return false,"This occurrence changed. Reopen it to continue."end
   if action=="skip"then e.exceptions[k]=false
   elseif action=="one"then
    if not detail(v)then return false,"Check the occurrence fields."end
    if row.roleOverride and not ns.CalendarSignups.ValidSlots(row.roleSlots,v.size)then
     return false,"Lower the role slots before reducing the maximum size."
    end
    e.exceptions[k]={title=v.title,kind=v.kind,start=v.start,offset=v.offset,notes=v.notes,duration=v.duration,size=v.size,roleSlots=ns.Stores.Copy(v.roleSlots)}
   elseif action=="future"then
    if not schedule(v)then return false,"Check the event fields."end
    for i,segment in ipairs(e.segments)do
     if row.token==segment.token then
      for j=#e.segments,i+1,-1 do table.remove(e.segments,j)end
      segment.stop=row.index
      e.serial=e.serial+1
      v=ns.Stores.Copy(v);v.token=e.serial;e.segments[#e.segments+1]=v
      break
     end
    end
   else return false,"Choose an event action."end
  end
  return save(e)
 end
 function service.Answer(id,value)
  local e=service.Event(id)
  if not e or e.status~="private"or not contains(C.answers,value)or not invited(e,mine(),env.access())then return false,"This invitation is unavailable."end
  local replies=hasStore.answers[id]or {}
  local previous=replies[mine()]
  if previous and previous.value==value then return true end
  local a={id=id,actor=mine(),rev=(previous and previous.rev or 0)+1,at=env.now(),value=value}
  replies[mine()]=a;hasStore.answers[id]=replies
  sendAnswer(e,a);changed()
  return true
 end
 return service
end

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["Calendar.lua"]=true end
