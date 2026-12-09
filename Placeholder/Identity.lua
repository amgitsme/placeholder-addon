-- The only character spelling rule. Raw API values remain available for diagnostics.
local _,ns=...
local I={counters={ambiguous=0,unknown=0}};ns.Identity=I
local function lower(s)return type(s)=='string'and s:lower()or ''end
local function realmKey(s)return lower(s):gsub('[%s%p]','')end
-- One lexical rule for every character-bearing record. Codec delimiters are
-- excluded here; validation never trims or repairs malformed names.
function I.ValidName(s,max)
 return type(s)=='string'and #s>0 and #s<=(max or 48)
  and not s:find("[^%w_' %-\128-\255]") and not s:find('[%c]')
  and s:sub(1,1)~=' 'and s:sub(-1)~=' 'and not s:find('  ',1,true)
end
function I.Character(raw,realm)
 if not I.ValidName(raw,128)then return nil end
 -- A spaced name has an unambiguous optional realm suffix. A single hyphen
 -- can separate the two names OR a realm: only the known local realm is stripped.
 local s=raw
 local base,suffix=s:match('^(.-)%-([^%-]+)$')
 while base and realm and realm~=''and realmKey(suffix)==realmKey(realm)do
  s=base;base,suffix=s:match('^(.-)%-([^%-]+)$')
 end
 if not s:find(' ',1,true)then local first,last=s:match('^([^%-]+)%-(.+)$')
  if first then s=realmKey(last)==realmKey(realm)and first or (first..' '..last:gsub('%-',' '))end
 end
 return s
end
function I.New(rows,realm)
 local C={rows=rows or {},realm=realm,counters={ambiguous=0,unknown=0}}
 local fullIndex,firstIndex,shortIndex={},{},{}
 local function add(index,key,row)
  index[key]=index[key]or {};index[key][#index[key]+1]=row
 end
 for _,row in ipairs(C.rows)do
  local full=lower(I.Character(row.fullName or row.key,realm));local first=full:match('^([^ ]+)')
  if first then
   add(fullIndex,full,row);add(firstIndex,first,row)
   if first==full then add(shortIndex,first,row)end
  end
 end
 function C.Resolve(raw,count)
  local character=I.Character(raw,realm)
  local full=lower(character);local first=full:match('^([^ ]+)')
  local found,n=nil,0
  local function matches(list)if list then for _,row in ipairs(list)do found=row;n=n+1 end end end
  if first then
   if first==full then matches(firstIndex[first])
   else matches(fullIndex[full]);matches(shortIndex[first])end
  end
  if n==1 then return found.key,nil,found end
  local why=n>1 and 'ambiguous'or 'unknown'
  if count~=false then C.counters[why]=C.counters[why]+1;I.counters[why]=I.counters[why]+1 end
  return nil,why
 end
 return C
end
-- Access snapshots are repeatedly queried during replay. Cache compiled aliases,
-- but verify keys/full spellings each time: callers may mutate a roster in place.
local accessRules=setmetatable({},{__mode='k'})
function I.ForAccess(access)
 local cached=accessRules[access]
 -- Verify the cached rule in place. No table is built for an unchanged roster:
 -- this runs for every member lookup of a points replay.
 if cached and cached.realm==access.realm then
  local same=true
  if access.identityRows then
   local n=0
   for i,row in ipairs(access.identityRows)do
    local old=cached.rows[i];n=i
    if not old or old.key~=row.key or old.fullName~=(row.fullName or row.key)then same=false;break end
   end
   if n~=#cached.rows then same=false end
  else
   local n=0
   for key,row in pairs(access.roster or {})do
    local full=type(row)=="table"and row.fullName or key;full=full or key;n=n+1
    if cached.names[key]~=full then same=false;break end
   end
   if n~=#cached.rows then same=false end
  end
  if same then return cached.rule end
 end
 local rows={};local unchanged=false
 if access.identityRows then
  for i,row in ipairs(access.identityRows)do
   rows[i]={key=row.key,fullName=row.fullName or row.key}
   local old=cached and cached.rows[i]
   if not old or old.key~=rows[i].key or old.fullName~=rows[i].fullName then unchanged=false end
  end
 else
  local old=cached and cached.names or {}
  for key,row in pairs(access.roster or {})do
   local full=type(row)=="table"and row.fullName or key;full=full or key;rows[#rows+1]={key=key,fullName=full}
   if old[key]~=full then unchanged=false end
  end
 end
 if unchanged and #rows==#cached.rows then return cached.rule end
 local names={};for _,row in ipairs(rows)do names[row.key]=row.fullName end
 local rule=I.New(rows,access.realm)
 accessRules[access]={realm=access.realm,rows=rows,names=names,rule=rule}
 return rule
end
function I.Member(access,raw,sourceRealm)
 if type(sourceRealm)=="string"and sourceRealm~=""and realmKey(sourceRealm)~=realmKey(access.realm)then return nil,"unknown"end
 return I.ForAccess(access).Resolve(raw)
end
-- A custom client may return a surname in UnitName's second slot. Accept
-- that interpretation only when the full pair is explicitly present in the
-- roster; a foreign realm must not alias a first-only roster member.
function I.Unit(access,first,second)
 if type(second)~='string'or second==''or realmKey(second)==realmKey(access.realm)then return I.Member(access,first)end
 local character=I.Character(first,access.realm)
 if character and not character:find(' ',1,true)then
  local full=character..' '..second
  local rule=I.ForAccess(access)
  for _,row in ipairs(rule.rows)do
   if lower(I.Character(row.fullName or row.key,access.realm))==lower(full)then return rule.Resolve(full)end
  end
 end
 I.counters.unknown=I.counters.unknown+1
 return nil,'unknown'
end
function I.Same(access,a,b)
 local rule=I.ForAccess(access);local x=rule.Resolve(a);local y=rule.Resolve(b)
 return x~=nil and x==y
end
-- Previously accepted immutable history may outlive guild membership. Only exact
-- raw equality is available then; ambiguous current roster aliases never qualify.
function I.SameRecorded(access,a,b)
 local rule=I.ForAccess(access);local x,wx=rule.Resolve(a);local y,wy=rule.Resolve(b)
 if wx=='ambiguous'or wy=='ambiguous'then return false end
 if x or y then return x~=nil and x==y end
 return type(a)=='string'and a~=''and a==b
end
function I.Pack(...)return {n=select('#',...),...}end
function I.Snapshot()
 local realm=type(GetRealmName)=='function'and GetRealmName()or ''
 local rows={};local count=IsInGuild()and GetNumGuildMembers()or 0
 for index=1,count do
  local values=I.Pack(GetGuildRosterInfo(index))
  if values[1]then rows[#rows+1]={index=index,values=values,fullName=values[1],key=I.Character(values[1],realm),guid=type(values[17])=="string"and values[17]~=""and values[17]or nil,rankName=values[2],rank=values[3],note=values[7]}end
 end
 local rule=I.New(rows,realm)
 local guid=type(UnitGUID)=='function'and UnitGUID('player')or nil
 local own,method=nil,'not found'
 if guid then for _,row in ipairs(rows)do if row.guid and row.guid==guid then own=row;method='GUID';break end end end
 if not own then
  local first,second=UnitName('player');local full=first
  if type(UnitFullName)=='function'then local n,r=UnitFullName('player');if n then full=n..(r and r~=''and ('-'..r)or '')end end
  local _,_,row=rule.Resolve(full,false)
  if not row then _,_,row=rule.Resolve(first and(first..(second and second~=''and ('-'..second)or '')),false)end
  -- A returned roster GUID is authoritative, including a non-match.
  if row and not row.guid then own=row;method='name rule'end
 end
 rule.own,rule.ownMethod,rule.complete=own,method,count>0 and #rows==count
 rule.playerGUID=guid
 return rule
end
function I.Player(rule)
 rule=rule or I.Snapshot()
 if rule.own then return rule.own.key end
 local raw=UnitName('player')
 return rule.Resolve(raw,false)or I.Character(raw,rule.realm)
end
-- Owner-indexed stores only. Immutable action/scan IDs and bytes never change.
function I.Rekey(store,rule,revision)
 local changes={}
 for raw,value in pairs(store or {})do local key=rule.Resolve(raw,false)
  if key and key~=raw then
   if revision and type(value)=="table"then value.identityOwner=value.identityOwner or raw end
   changes[#changes+1]={raw=raw,key=key,value=value}end
 end
 table.sort(changes,function(a,b)return a.raw<b.raw end)
 for _,c in ipairs(changes)do
  local held=store[c.key]
  if held==nil or revision and (c.value.rev or 0)>(held.rev or 0)or type(held)=='number'and type(c.value)=='number'and c.value>held then store[c.key]=c.value end
  store[c.raw]=nil
 end
end

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["Identity.lua"]=true end
