-- Local presentation state only. Never registered or transmitted as a dataset.
local _,ns=...
local M={ online={},previous={},feed={},initialized=false };ns.Model=M
function M.Relative(at,now)
 if not at or at==0 then return "Not seen yet" end
 local seconds=math.max(0,(now or GetServerTime())-at)
 if seconds<60 then return "Just now" end
 if seconds<3600 then return math.floor(seconds/60).." min ago" end
 if seconds<86400 then return math.floor(seconds/3600).." h ago" end
 if seconds<172800 then return "Yesterday"end
 return math.floor(seconds/86400).." days ago"
end
function M.Older(a,b)
 local aa,bb={},{}
 for n in tostring(a):gmatch("%d+") do aa[#aa+1]=tonumber(n) end
 for n in tostring(b):gmatch("%d+") do bb[#bb+1]=tonumber(n) end
 for i=1,math.max(#aa,#bb) do if (aa[i] or 0)~=(bb[i] or 0) then return (aa[i] or 0)<(bb[i] or 0) end end
 return false
end
function M.Members(records,opts)
 opts=opts or {};local out={}
 for name,r in pairs(records) do
  local d=r.data;local online=name==ns.Sync.me or M.online[name]==true
  if (not opts.online or online) and (not opts.class or opts.class==d.class) then
   out[#out+1]={ name=name,class=d.class,level=d.level or 0,addon=d.addon or "?",seen=math.max(d.seen or r.at or 0,(ns.DB.ui.lastSeen or {})[name] or 0),online=online,older=M.Older(d.addon,ns.VERSION) }
  end
 end
 local key=opts.sort or "name"
 table.sort(out,function(a,b)
  if a[key]==b[key] then return a.name:lower()<b.name:lower() end
  if key=="seen" or key=="level" then return a[key]>b[key] end
  return a[key]:lower()<b[key]:lower()
 end);return out
end
function M.Records() return ns.Sync.Records("card") end
function M.All(opts) return M.Members(M.Records(),opts) end
local function rosterSeen(index,online,now)
 if online then return now end
 if type(GetGuildRosterLastOnline)~="function" then return nil end
 local years,months,days,hours=GetGuildRosterLastOnline(index)
 if type(years)~="number" then return nil end
 return now-((((years*12+(months or 0))*30+(days or 0))*24+(hours or 0))*3600)
end
function M.ClassName(class)
 local names=LOCALIZED_CLASS_NAMES_MALE
 if names and names[class] then return names[class] end
 if class=="DEATHKNIGHT" then return "Death knight" end
 if class=="DEMONHUNTER" then return "Demon hunter" end
 return class:sub(1,1)..class:sub(2):lower()
end
-- Roster facts lead. Cards provide version and a last-seen fallback during roster loading.
local noCard,noOptions={},{}
function M.GuildMembers(opts)
 opts=opts or noOptions
 local cards,byName={},{}
 local sharers=ns.Sync.Records("prof")
 for _,card in ipairs(M.All()) do cards[card.name]=card end
 local now,realm=GetServerTime(),GetRealmName and GetRealmName()
 for index=1,GetNumGuildMembers() do
  local raw,rank,rankIndex,level,className,zone,_,_,online,_,class=GetGuildRosterInfo(index)
  local name=ns.Identity.Character(raw,realm)
  if name then
   local card=cards[name] or noCard
   local token=class or card.class or "UNKNOWN"
   byName[name]={name=name,class=token,className=className or M.ClassName(token),level=level or card.level,
    rank=rank,rankIndex=rankIndex,zone=zone,online=online==true,seen=rosterSeen(index,online,now) or card.seen,
    addon=card.addon,older=card.older,hasAddon=sharers[name]~=nil}
  end
 end
 if not next(byName) then byName=cards end
 local out,totals={}, {members=0,online=0,addon=0}
 for _,member in pairs(byName) do
  totals.members=totals.members+1
  if member.online then totals.online=totals.online+1 end
  local hasAddon=member.addon or member.hasAddon
  if hasAddon then totals.addon=totals.addon+1 end
  if (opts.presence~="Online" or member.online) and (opts.presence~="With addon" or hasAddon)
   and (not opts.class or opts.class==member.class) then out[#out+1]=member end
 end
 local key=opts.sort or "Name"
 table.sort(out,function(a,b)
  if key=="Last seen" and a.online~=b.online then return a.online end
  if key=="Last seen" and (a.seen or 0)~=(b.seen or 0) then return (a.seen or 0)>(b.seen or 0) end
  if key=="Level" and (a.level or 0)~=(b.level or 0) then return (a.level or 0)>(b.level or 0) end
  if key=="Rank" and (a.rankIndex or math.huge)~=(b.rankIndex or math.huge) then
   return (a.rankIndex or math.huge)<(b.rankIndex or math.huge)
  end
  return a.name:lower()<b.name:lower()
 end)
 return out,totals
end
function M.Home()
 local all=M.All();local online=M.All({online=true})
 return { first=#all==1 and all[1].name==ns.Sync.me,empty=#all==0,online=online,feed=M.feed }
end
local function add(name,kind,data,at)
 table.insert(M.feed,1,{name=name,kind=kind,class=data.class,at=at or GetServerTime()})
end
function M.Seed()
 M.previous={};M.feed={}
 for name,r in pairs(M.Records()) do
  M.previous[name]={level=r.data.level,addon=r.data.addon}
  if name~=ns.Sync.me then add(name,"last seen",r.data,ns.DB.ui.lastSeen[name] or r.data.seen or r.at) end
 end
 table.sort(M.feed,function(a,b) return a.at>b.at end)
end
function M.Changed(records,defer)
 ns.DB.ui.lastSeen=ns.DB.ui.lastSeen or {}
 for name,r in pairs(records) do
  local d=r.data;local prev=M.previous[name]
  if prev and d.level~=prev.level then add(name,"reached level "..d.level,d) end
  if prev and d.addon~=prev.addon then add(name,"updated to v"..d.addon,d) end
  if not prev and name~=ns.Sync.me then add(name,"shared their card",d,d.seen or r.at) end
  M.previous[name]={level=d.level,addon=d.addon}
  ns.DB.ui.lastSeen[name]=math.max(ns.DB.ui.lastSeen[name] or 0,d.seen or r.at or 0)
 end
 for name in pairs(M.previous) do if not records[name] then M.previous[name]=nil end end
 table.sort(M.feed,function(a,b) return a.at>b.at end)
 -- A card record is a change notice like any other: the shell paces the redraw.
 if ns.UI then ns.UI.RequestRefresh() end
end
function M.Roster(rows)
 local online={}
 local held=rows -- the roster rows the caller has just read: no second roster read
 if held then
  for _,row in ipairs(held)do if row.key then online[row.key]=row.values[9]==true end end
 else
  for i=1,GetNumGuildMembers() do
   local name,_,_,_,_,_,_,_,isOnline=GetGuildRosterInfo(i)
   if name then online[ns.Identity.Character(name,GetRealmName and GetRealmName())]=isOnline==true end
  end
 end
 for name in pairs(M.Records()) do
  if name~=ns.Sync.me and online[name] and not M.online[name] then
   local d=M.Records()[name].data
   if M.initialized then add(name,"came online",d);ns.Toast.Enqueue({name=name,class=d.class}) end
  end
  if online[name] then ns.DB.ui.lastSeen[name]=math.max(ns.DB.ui.lastSeen[name] or 0,GetServerTime()) end
 end
 M.online=online;M.initialized=true;M.Changed(M.Records(),true)
end
function M.TellGuild()
 local openChat=ChatFrameUtil and ChatFrameUtil.OpenChat or ChatFrame_OpenChat
 openChat("/g I'm using <placeholder> — install it to see our guild's shared member cards.")
end

function M.SyncRelative(seconds)
 if seconds<60 then return "just now" end
 if seconds<3600 then return math.floor(seconds/60).." min ago" end
 if seconds<86400 then return math.floor(seconds/3600).." hr ago" end
 return math.floor(seconds/86400).." days ago"
end
-- Pure roster aggregation; the caller supplies the currently exposed roster rows.
function M.GuildOverview(roster)
 local d={online=0,total=0,classes={},roles={},onlineNames={}}
 for _,r in pairs(roster) do
  d.total=d.total+1
  if r.online then
   d.online=d.online+1
   if r.name then
    local role=r.role or "";local names=d.roles[role] or {}
    names[#names+1]=r.name
    d.onlineNames[#d.onlineNames+1]={name=r.name,class=r.class};d.roles[role]=names
   end
  end
  local class=r.class or "UNKNOWN";d.classes[class]=(d.classes[class]or 0)+1
 end
 return d
end
function M.GuildAtGlance()
 local rows={}
 for i=1,GetNumGuildMembers()do
  local name,rank,_,_,_,_,_,_,online,_,class=GetGuildRosterInfo(i)
  if name then rows[#rows+1]={name=name,role=rank,online=online==true,class=class}end
 end
 return M.GuildOverview(rows)
end

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["Model.lua"]=true end
