-- Read-only diagnostics deliberately independent of the points service and saved data.
local _,ns=...
local function norm(s)return tostring(s or ''):lower():gsub('[%s%p]','')end
function ns.AccessReport()
 local function say(text)print('<placeholder> '..text)end
 local identity=ns.Identity.Snapshot()
 local raw=UnitName('player')or ''
 local me=ns.Identity.Player(identity)
 local realm=identity.realm
 local count=IsInGuild()and GetNumGuildMembers()or 0
 local roster,own,reported={},identity.own,#identity.rows
 for _,row in ipairs(identity.rows)do roster[row.key]=row end
 local info
 if type(GetGuildInfoText)=='function'then local ok,text=pcall(GetGuildInfoText);if ok and type(text)=='string'then info=text end end
 local access=ns.Points.AccessSource(roster,info);access.realm=realm
 access.playerKey=me;access.ownMethod=identity.ownMethod;access.ownKey=own and own.key
 access.identityRows={};for _,row in ipairs(identity.rows)do access.identityRows[#access.identityRows+1]={key=row.key,fullName=row.fullName}end
 -- Effective configuration can add access, but must never be required to diagnose it.
 if ns.PointsClient and ns.PointsClient.EffectiveAccess then access=ns.PointsClient.EffectiveAccess(access)end
 local builtin=ns.Points.Builtin(access,me)
 local reason='matched'
 if not own then reason='not in roster'
 else
  local character=ns.Identity.Character(own.fullName,realm)
  local matches=character and (character:lower()=='amg forever'or character:lower()=='amg')
  local rowRealm=own.fullName:match('^[^%-]+%-(.+)$')
  if not matches then reason='name differs: '..tostring(character)..' / '..table.concat(ns.Points.BUILTIN_ADMINS,', ')
   if rowRealm and norm(rowRealm)~=norm(realm)and character:lower()~='amg forever'then reason='realm differs: roster="'..rowRealm..'" client="'..realm..'"'end
  end
 end
 local result=ns.Points.Access(access,me)
 local registered=ns.UI and ns.UI.pages.officers~=nil
 local why=registered and 'registered'or (not ns.ready and 'addon still loading'or not result.officer and ('no officer access: '..reason)or ns.Widgets.Blocked()and 'combat or messaging lockdown; deferred'or 'eligible; registration pending')
 say('Addon version: '..tostring(ns.VERSION or 'loading'))
 say('Player name: "'..me..'" (UnitName="'..raw..'"); realm: "'..realm..'"')
 say('Roster loaded: '..tostring(count>0 and reported==count)..'; members: '..count)
 if own then say('Own roster row: full name="'..own.fullName..'"; rank index='..tostring(own.rank)..'; rank name="'..tostring(own.rankName)..'"')
 else say('Own roster row: not found in roster')end
 say('Own roster row found by: '..identity.ownMethod)
 say('Built-in admin: '..tostring(builtin)..'; '..reason)
 say('Guild Information readable: '..tostring(info~=nil))
 say('Access kind: '..tostring(result.kind or result.why or 'none'))
 say('Points service ready: '..tostring(ns.PointsClient~=nil))
 say('Officers entry registered: '..tostring(registered)..'; '..why)
 for _,row in ipairs(ns.Points.AccessList(access).members)do
  if row.officer then say(row.name..': '..row.why)end
 end
end

-- Capture transport spellings before normalization, including a self echo.
local peers={}
function ns.ObserveSender(raw)
 if type(raw)~='string'then return end
 local rule=ns.Identity.Snapshot();local key=rule.Resolve(raw,false)
 local own=key and rule.own and key==rule.own.key
 if own then peers.self=raw;return end
 local id=key or raw
 if peers[id]then peers[id]=raw;return end
 local n=0;for k in pairs(peers)do if k~='self'then n=n+1 end end
 if n<3 then peers[id]=raw end
end
local function quoted(v)return string.format('%q',tostring(v))end
function ns.WhoReport()
 local lines={}
 local function line(s)lines[#lines+1]=s end
 local function values(label,packed)
  local parts={}
  for i=1,packed.n do parts[#parts+1]=i..':'..type(packed[i])..'='..quoted(packed[i])end
  line(label..' '..table.concat(parts,'; '))
 end
 local function api(label,fn,...)
  if type(fn)~='function'then line(label..' unavailable');local missing=ns.Identity.Pack(nil,nil);values(label,missing);return missing end
  local args=ns.Identity.Pack(...)
  local result=ns.Identity.Pack(fn(unpack(args,1,args.n)))
  if label=='UnitName(player)'or label=='UnitFullName(player)'then result.n=math.max(result.n,2)end
  values(label,result);return result
 end
 local rule=ns.Identity.Snapshot()
 local unit=api('UnitName(player)',UnitName,'player')
 local full=api('UnitFullName(player)',UnitFullName,'player')
 api('GetRealmName',GetRealmName)
 api('GetNormalizedRealmName',GetNormalizedRealmName)
 api('UnitGUID(player)',UnitGUID,'player')
 local fullName=full[1]or unit[1]
 local suffix=full[2]
 if fullName and suffix and suffix~=''then fullName=fullName..'-'..suffix end
 api('Ambiguate(full, none)',Ambiguate,fullName or '','none')
 api('Ambiguate(full, short)',Ambiguate,fullName or '','short')
 line('Player key='..quoted(ns.Sync and ns.Sync.me or ns.Identity.Player(rule))..'; own row found by='..quoted(rule.ownMethod))
 local function row(r,label)
  values(label..' index='..quoted(r.index),r.values)
  local key,why=rule.Resolve(r.fullName,false)
  line(label..' raw='..quoted(r.fullName)..'; key='..quoted(key)..'; result='..quoted(why or 'known'))
 end
 if rule.own then row(rule.own,'Own roster row')else line('Own roster row "not found"')end
 local n=0;for _,r in ipairs(rule.rows)do if r~=rule.own and n<3 then row(r,'Other roster row');n=n+1 end end
 local names={};for k in pairs(peers)do names[#names+1]=k end;table.sort(names)
 for _,id in ipairs(names)do local raw=peers[id];local key,why=rule.Resolve(raw,false)
  line('Addon sender'..(id=='self'and ' (own echo)'or '')..' raw='..quoted(raw)..'; key='..quoted(key)..'; result='..quoted(why or 'known'))
 end
 if #names==0 then line('Addon senders "none received"')end
 local path='C:\\Program Files (x86)\\World of Warcraft\\_forever_\\WTF\\Account\\<account>\\SavedVariables\\Placeholder.lua'
 line('Saved as PlaceholderDB.debug.who in '..path..' after logout or /reload.')
 local text=table.concat(lines,'\n')
 if ns.DB then ns.DB.debug=type(ns.DB.debug)=='table'and ns.DB.debug or {};ns.DB.debug.who=text else ns.pendingWho=text end
 if ns.GuildLoading then ns.pendingWho=text end
 for _,s in ipairs(lines)do print('<placeholder> '..s)end
 return text
end

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["Access.lua"]=true end
