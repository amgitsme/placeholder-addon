-- Points is a data service. Server roster plus accepted admin configuration govern access.
-- No frames, inventory mutations, cryptography, or additional wire messages.
local _, ns = ...
local P = {}; ns.Points = P
P.TAG_MAX, P.FRAME_STEPS, P.FUTURE = 240, 128, 0
P.MAX_RANK = 9
P.REQUEST_MAX = 10000
P.BUILTIN_ADMINS = {"Amg Forever"}
P.REASON_MAX, P.MEMBERS_MAX = 72, 240
P.TAKEBACK, P.EXPIRY, P.WEEK = 86400, 1209600, 604800
local function integer(n, max) return type(n)=="number" and n==math.floor(n) and n>=0 and n<=(max or 2147483647) end
local function name(s) return ns.Identity.ValidName(s) end
local function copy(t) if type(t)~="table" then return t end; local r={};for k,v in pairs(t)do r[k]=copy(v)end;return r end
local function keys(t) local r={};for k in pairs(t or {})do r[#r+1]=k end;table.sort(r);return r end
local function split(s,d) local r,p={},1;while true do local i=s:find(d,p,true);if not i then r[#r+1]=s:sub(p);return r end;r[#r+1]=s:sub(p,i-1);p=i+#d end end
local function norm(s) return (s or ""):lower():gsub("[%s%p]","") end
local function member(access,who)
 local key,why=ns.Identity.Member(access,who)
 if key and access.playerKey and access.ownMethod=="not found"and ns.Identity.Member(access,access.playerKey)==key then return nil end
 return key,why
end
function P.Builtin(access,who)
 local key=member(access,who);local row=key and access.roster[key];if not row then return false end
 local character=ns.Identity.Character(row.fullName or key,access.realm)
 character=character and character:lower()
 return character=="amg forever"or character=="amg"
end
function P.IsAdmin(access,who)
 local key=member(access,who);local row=key and access.roster[key]
 return row and (row.rank==0 or P.Builtin(access,key))or false
end
local defaults={guildmaster=true,officer=true,altofficer=true,officeralt=true}
P.Copy=copy
function P.DefaultRanks(roster,rankNames)
 local r={};for i,v in pairs(rankNames or {})do if defaults[norm(v)]then r[i]=true end end;for _,v in pairs(roster or {})do if defaults[norm(v.rankName)] then r[v.rank]=true end end;r[0]=true;return r
end
-- Exactly one tag; decimal canonical integers, sorted unique indexes/names. Empty
-- n is allowed, t=0 means not started. Malformed presence never uses fallback.
function P.ParseTag(text)
 if type(text)~="string" or text=="" then return nil,"unavailable" end
 local start=text:find("[ph",1,true);if not start then return {ranks={},names={},start=0},"missing" end
 local finish=text:find("]",start,true)
 if not finish or text:find("[ph",start+1,true) then return nil,"malformed" end
 local tag=text:sub(start,finish)
 if #tag>P.TAG_MAX then return nil,"over-long" end
 local ranks,names,t=tag:match("^%[ph o=([%d%.]+) n=([^%]]*) t=(%d+)%]$")
 if not ranks or tostring(tonumber(t))~=t or not integer(tonumber(t)) then return nil,"malformed" end
 local out={ranks={},names={},start=tonumber(t),first=start,last=finish,tag=tag};local prev=-1
 for _,v in ipairs(split(ranks,"."))do local n=tonumber(v);if not integer(n,9) or tostring(n)~=v or n<=prev then return nil,"malformed" end;out.ranks[n]=true;prev=n end
 local last="";if names~="" then for _,v in ipairs(split(names,","))do if not name(v) or v<=last then return nil,"malformed" end;out.names[v]=true;last=v end end
 return out,"tag"
end
function P.BuildTag(ranks,names,start)
 if not integer(start or 0) then return nil,"invalid start" end
 local rr,nn={},{};for _,i in ipairs(keys(ranks))do if ranks[i] then if not integer(i,9) then return nil,"invalid rank" end;rr[#rr+1]=tostring(i)end end
 if #rr==0 then rr={"0"} end
 for _,n in ipairs(keys(names))do if names[n] and not (function()for _,v in ipairs(P.BUILTIN_ADMINS)do if (function()local c=ns.Identity.Character(n);return c and(c:lower()==v:lower()or c:lower()=="amg")end)()then return true end end end)() then if not name(n) then return nil,"invalid name" end;nn[#nn+1]=n end end
 local tag="[ph o="..table.concat(rr,".").." n="..table.concat(nn,",").." t="..tostring(start or 0).."]"
 if #tag>P.TAG_MAX then return nil,"tag exceeds "..P.TAG_MAX.." bytes" end
 return tag
end
function P.ReplaceTag(text,tag)
 local valid,source=P.ParseTag(tag);if not valid or source~="tag"then return nil,"invalid tag" end
 text=text or "";local first=text:find("[ph",1,true)
 if first then local last=text:find("]",first,true);if not last or text:find("[ph",first+1,true)then return nil,"repair malformed existing tag manually" end;return text:sub(1,first-1)..tag..text:sub(last+1) end
 return text..(text~="" and "\n" or "")..tag
end
function P.AccessSource(roster,text,fallbackStart)
 local tag,source=P.ParseTag(text)
 if source=="unavailable" then
  tag={ranks=P.DefaultRanks(roster),names={},start=fallbackStart or 0};source="public notes"
  for n,v in pairs(roster)do if (v.note or ""):find("[ph-officer]",1,true)then tag.names[n]=true end end
 end
 return {roster=roster or {},tag=tag,source=source,error=not tag and source or nil}
end
function P.Access(access,who)
 who=member(access,who)
 local status=(access.start or (access.tag and access.tag.start)or 0)>0 and "started"or "not started"
 local row=access.roster[who];if not row then return {status=status,kind="none",why="not in guild roster"} end
 if P.Builtin(access,who)then return {status=status,kind="built-in admin",why="built-in admin",officer=true,admin=true}end
 if row.rank==0 then return {status=status,kind="guild master",why="server rank index 0",officer=true,admin=true} end
 if access.configurationReplace and access.actionTag then
  local selected=access.actionTag
  if selected.ranks[row.rank]then return {status=status,kind="rank",officer=true,why="Selected officer rank"}end
  for n in pairs(selected.names)do if member(access,n)==who then return {status=status,kind="name",officer=true,why="Named officer"}end end
  return {status=status,kind="none",why="Not selected as an officer"}
 end
 if not access.tag then access=copy(access);access.tag={ranks={},names={},start=0}end
 if access.tag.ranks[row.rank] then return {status=status,kind="rank",officer=true,why="server rank "..row.rank.." ("..(row.rankName or "?")..")"} end
 if (function()for n in pairs(access.tag.names)do if member(access,n)==who then return true end end end)() then return {status=status,kind="name",officer=true,why=access.source=="public notes" and "server public note [ph-officer]" or "named in server Guild Information"} end
 if access.actionTag then
  if access.actionTag.ranks[row.rank]then return {status=status,kind="rank",officer=true,why="rank by action"}end
  if (function()for n in pairs(access.actionTag.names)do if member(access,n)==who then return true end end end)()then return {status=status,kind="name",officer=true,why="name by action"}end
 end
 return {status=status,kind="none",why="not designated by server access source"}
end
function P.AccessList(access,lastRanks)
 local out={status=(access.start or (access.tag and access.tag.start)or 0)>0 and "started"or "not started",source=access.source,error=access.error,members={},absent={},ranks={},warning=false}
 for _,n in ipairs(keys(access.roster))do local a=P.Access(access,n);a.name=n;out.members[#out.members+1]=a end
 local selected=access.configurationReplace and access.actionTag or access.tag
 local ranks=copy(selected and selected.ranks or {});local names=copy(selected and selected.names or {})
 for i in pairs(not access.configurationReplace and access.actionTag and access.actionTag.ranks or {})do ranks[i]=true end
 for n in pairs(not access.configurationReplace and access.actionTag and access.actionTag.names or {})do names[n]=true end
 for _,i in ipairs(keys(ranks))do local current=access.rankNames and access.rankNames[i]
  for _,v in pairs(access.roster)do if v.rank==i then current=v.rankName;break end end
  local changed=lastRanks and lastRanks[i] and current~=lastRanks[i];out.warning=out.warning or not not changed
  out.ranks[#out.ranks+1]={index=i,name=current or "Unknown rank",changed=not not changed,previous=lastRanks and lastRanks[i]}
 end
 for _,n in ipairs(keys(names))do if not access.roster[n]then out.absent[#out.absent+1]=n end end
 return out
end
function P.DefaultRules() return {gold=1,itemDefault=0,takeback=P.TAKEBACK,expiry=P.EXPIRY,wanted={},rewards={},discounts={},categoryDiscounts={},itemCategories={},itemKinds={},categories={"Raid help","Crafting","Recruiting","Event","Correction","Other"}} end
-- Classification is shared officer evidence, never a replay-time client API call.
P.KindSuggestions={
 {class=7,subclass=9,label="Herbs",points=2},{class=7,subclass=7,label="Metal and stone",points=1},
 {class=7,subclass=5,label="Cloth",points=1},{class=7,subclass=6,label="Leather",points=1},
 {class=7,subclass=12,label="Enchanting",points=2},{class=0,subclass=2,label="Elixirs",points=5},
 {class=0,subclass=3,label="Flasks",points=15},{class=0,subclass=1,label="Potions",points=3},
 {class=0,subclass=5,label="Food and drink",points=1},{class=3,subclass=255,label="Gems",points=5},
}
-- Enumerate only labels the running client supplies. IDs remain the stored keys.
function P.KindOptions()
 local out={};local classInfo=C_Item and C_Item.GetItemClassInfo or GetItemClassInfo
 local subInfo=C_Item and C_Item.GetItemSubClassInfo or GetItemSubClassInfo
 if type(classInfo)~="function"then return out end
 for class=0,20 do
  local ok,label=pcall(classInfo,class)
  if ok and type(label)=="string"and label~=""then
   out[#out+1]={class=class,subclass=255,label=label,points=0}
   if type(subInfo)=="function"then for sub=0,64 do local yes,name=pcall(subInfo,class,sub);if yes and type(name)=="string"and name~=""then out[#out+1]={class=class,subclass=sub,label=name,points=0}end end end
  end
 end
 return out
end
function P.CategoryKey(class,subclass)return class..":"..subclass end
function P.ItemRule(rules,item,buy)
 local entry=(buy and rules.rewards or rules.wanted)[item]
 if entry and not entry.inherited then return entry,"Item "..item,"item:"..item end
 local facts=(rules.itemKinds or {})[item]
 if facts and facts.class~=255 then
  for _,sub in ipairs({facts.subclass,255})do
   local key=P.CategoryKey(facts.class,sub);local r=(rules.itemCategories or {})[key]
   if r and (buy and r.buy==1 or not buy and r.earn==1)then return r,r.label,"kind:"..key end
  end
 end
 return nil,"Everything else","default"
end
function P.RuleDescription(rules,item,buy)
 local r,label=P.ItemRule(rules,item,buy)
 return label..": "..(r and (buy and r.cost or r.points)or rules.itemDefault).." each"
end
local function kindFacts(actions)
 local ordered={};for _,a in pairs(actions or {})do if a.type=="itemkind"and a.entitlement and not a.invalidSequence then ordered[#ordered+1]=a end end
 table.sort(ordered,function(a,b)if (a.payload.class==255)~=(b.payload.class==255)then return a.payload.class~=255 end;return a.at<b.at or a.at==b.at and a.id<b.id end)
 local facts={};for _,a in ipairs(ordered)do local p=a.payload;if not facts[p.item]then facts[p.item]={class=p.class,subclass=p.subclass}end end
 return facts
end
function P.Price(rules,item,count,at)
 local reward,label,source=P.ItemRule(rules,item,true);local eligible=reward~=nil;reward=reward or {cost=rules.itemDefault,limit=0}
 local unit=reward.cost;local normal=unit*count;local ends,description
 local d=rules.discounts[item]
 if not d or d.ends>0 and at>=d.ends then
  d=nil;local fact=(rules.itemKinds or {})[item]
  if fact then for _,sub in ipairs({fact.subclass,255})do local candidate=(rules.categoryDiscounts or {})[P.CategoryKey(fact.class,sub)];if candidate and(candidate.ends==0 or at<candidate.ends)then d=candidate;break end end end
 end
 if d and (d.ends==0 or at<d.ends) then
  unit=d.mode=="percent" and math.floor(unit*(100-d.value)/100) or math.min(unit,d.value)
  ends=d.ends;description="item "..d.mode
 end
 if rules.sale and at<rules.sale.ends then
  unit=math.floor(unit*(100-rules.sale.value)/100);ends=ends and ends>0 and math.min(ends,rules.sale.ends) or rules.sale.ends;description=(description and description.." + " or "").."guild sale"
 end
 local paid=math.max(0,unit)*count
 return {eligible=eligible,item=item,quantity=count,normal=normal,discount=normal-paid,price=paid,ends=ends,rule=label,source=source,limit=reward.limit,ruleDescription=label..": "..reward.cost.." each",description=description or "normal price"}
end
function P.DepositValue(rules,item,count,copper)
 if copper then return math.floor(copper*rules.gold/10000) end
 local rule=P.ItemRule(rules,item,false)
 return (rule and rule.points or rules.itemDefault)*count
end
-- Compact schema: author/sequence come from immutable ID, not duplicate fields.
-- All user text is short and excludes codec separators. One action envelope <400 B.
local schemas={
 categorydiscount={"class","subclass","label","mode","value","ends","reason"},itemcategory={"class","subclass","label","earn","points","cap","buy","cost","limit","reason"},itemkind={"item","class","subclass","reason"},
 rules={"gold","itemDefault","takeback","expiry","reason"},wanted={"item","points","cap","reason"},reward={"item","cost","limit","reason"},
 remove={"list","item","reason"},categories={"categories","reason"},adjust={"members","amount","category","reason"},discount={"item","mode","value","ends","reason"},sale={"value","ends","reason"},
 approve={"request","member","item","quantity","filed","expires","normal","price","reason"},deny={"request","reason"},cancel={"request","reason"},handover={"request","quantity","reason"},
 grant={"member","item","quantity","price","reason"},refund={"member","amount","reason"},review={"entry","member","amount","reason"},confirm={"entry","reason"},access={"tag","reason"},start={"start","reason"},
}
local accessReplacement={"tag","replace","reason"}
local function schemaFor(kind,p)return kind=="access"and p.replace~=nil and accessReplacement or schemas[kind]end
local numeric={replace=true,class=true,subclass=true,earn=true,buy=true,gold=true,itemDefault=true,takeback=true,expiry=true,item=true,points=true,cap=true,cost=true,limit=true,value=true,ends=true,price=true,quantity=true,amount=true,start=true,filed=true,expires=true,normal=true}
local function text(s,max) return type(s)=="string" and #s>0 and #s<=(max or 72) and not s:find("[|%c]") end
local function validPayload(kind,p)
 if type(p)~="table"then return false end;local schema=schemaFor(kind,p);if not schema then return false end
 local allowed={};for _,k in ipairs(schema)do allowed[k]=true;local v=p[k]
  if numeric[k] then
   if k=="amount" then if type(v)~="number" or v~=math.floor(v) or math.abs(v)>100000000 then return false end
   elseif not integer(v,(k=="ends"or k=="start"or k=="filed"or k=="expires")and 2147483647 or 100000000) then return false end
  elseif not (kind=="review"and k=="member"and v==""and p.amount==0)and not text(v,(k=="members"or k=="tag") and 240 or 72)then return false end
 end
 for k in pairs(p)do if not allowed[k]then return false end end
 if (kind=="itemcategory"or kind=="itemkind"or kind=="categorydiscount")and(p.class>255 or p.subclass>255)then return false end
 if kind=="itemcategory"and(p.earn>1 or p.buy>1 or #p.label>24)then return false end
 if p.reason and not p.reason:find("%S")then return false end
 if p.member and not (kind=="review"and p.member==""and p.amount==0)and not name(p.member)then return false end
 if p.members then local seen={};for _,n in ipairs(split(p.members,","))do if not name(n) or seen[n]then return false end;seen[n]=true end end
 if p.quantity and (p.quantity==0 or p.quantity>10000)or p.item and (p.item==0 or p.item>10000000)then return false end
 if kind=="access"and p.replace~=nil and p.replace~=1 then return false end
 if kind=="access"then local parsed,source=P.ParseTag(p.tag);if not parsed or source~="tag"then return false end end
 if kind=="remove"and p.list~="wanted"and p.list~="rewards"and p.list~="discounts"then return false end
 if (kind=="discount"or kind=="categorydiscount") and (p.mode~="percent" and p.mode~="fixed" or p.mode=="percent" and p.value>100)then return false end
 if kind=="sale" and (p.value>100 or p.ends==0)then return false end
 if kind=="categories" then local seen={};for _,c in ipairs(split(p.categories,","))do if not text(c,24)or not c:find("%S")or seen[c]then return false end;seen[c]=true end;if #split(p.categories,",")>12 then return false end end
 if kind=="rules" and (p.takeback>604800 or p.expiry<60 or p.expiry>7776000)then return false end
 return true
end
function P.Encode(a)
 if not name(a.author) or not integer(a.seq) or a.seq<1 or not integer(a.at) or not validPayload(a.type,a.payload)then return nil end
 local version=a.type=="access"and a.payload.replace==1 and "2"or "1"
 local out={version,tostring(a.at),a.type};for _,k in ipairs(schemaFor(a.type,a.payload))do out[#out+1]=tostring(a.payload[k])end
 local blob=table.concat(out,"|");if #blob>300 then return nil end;return blob
end
function P.Decode(id,blob,now)
 if type(id)~="string" or type(blob)~="string" or #blob>300 then return nil end
 local author,seq=id:match("^([^:]+):(%d+)$");seq=tonumber(seq)
 if not name(author)or not integer(seq)or seq<1 or id~=author..":"..tostring(seq)then return nil end
 local f=split(blob,"|");local at=tonumber(f[2]);local schema=f[1]=="2"and f[3]=="access"and accessReplacement or schemas[f[3]]
 if not(f[1]=="1"or f[1]=="2"and f[3]=="access") or not integer(at)or tostring(at)~=f[2]or at>(now or 2147483647)+P.FUTURE or not schema or #f~=#schema+3 then return nil end
 local payload={};for i,k in ipairs(schema)do payload[k]=numeric[k]and tonumber(f[i+3])or f[i+3];if numeric[k]and tostring(payload[k])~=f[i+3]then return nil end end
 if not validPayload(f[3],payload)then return nil end
 return {id=id,author=author,seq=seq,at=at,type=f[3],payload=payload}
end
-- Stable serialization is also used by tests, snapshots and checksum validation.
function P.Canonical(v)
 if type(v)~="table" then return type(v)..":"..tostring(v) end
 local sorted={};for k in pairs(v)do sorted[#sorted+1]=k end;table.sort(sorted,function(a,b)return tostring(a)<tostring(b)end)
 local out={"{"};for _,k in ipairs(sorted)do out[#out+1]=P.Canonical(k).."="..P.Canonical(v[k])..";" end;out[#out+1]="}";return table.concat(out)
end
function P.Checksum(v,step)
 local s=type(v)=="string"and v or P.Canonical(v);local h=0.0
 for i=1,#s do h=(h*33+s:byte(i))%16777213;if step and i%1024==0 then step()end end
 return h
end
local function shallow(t)local r={};for k,v in pairs(t)do r[k]=v end;return r end
local function previewState(s)
 local r=shallow(s);r.__preview=true
 local function proxy(source,clone)
  return setmetatable({},{__index=function(t,k)local v=source[k];if v~=nil then v=clone and shallow(v)or v;rawset(t,k,v)end;return v end})
 end
 r.balances=proxy(s.balances,true);r.statements=setmetatable({},{__index=function(t,k)local v={};rawset(t,k,v);return v end})
 r.requests=proxy(s.requests,true);r.expiry=s.expiry;r.deposits=proxy(s.deposits,true);r.reviews=proxy(s.reviews,true)
 r.aliases=proxy(s.aliases);r.weekly=proxy(s.weekly);r.requestWeekly=proxy(s.requestWeekly);r.values=proxy(s.values)
 r.rules=shallow(s.rules);r.rules.wanted=proxy(s.rules.wanted);r.rules.rewards=proxy(s.rules.rewards);r.rules.discounts=proxy(s.rules.discounts);r.rules.itemCategories=proxy(s.rules.itemCategories or {});r.rules.categoryDiscounts=proxy(s.rules.categoryDiscounts or {})
 return r
end
local function cooperativeSort(list,less,step)
 if not step then table.sort(list,less);return end
 local n=#list;local width=1;local temp={}
 while width<n do
  for first=1,n,width*2 do
   local mid=math.min(first+width,n+1);local finish=math.min(first+width*2,n+1);local i,j=first,mid
   for k=first,finish-1 do
    if i<mid and (j>=finish or not less(list[j],list[i]))then temp[k]=list[i];i=i+1 else temp[k]=list[j];j=j+1 end;step()
   end
  end
  for i=1,n do list[i]=temp[i];step()end;width=width*2
 end
end
local function newState(start)
 return {start=start or 0,rules=P.DefaultRules(),balances={},statements={},requests={},expiry={},reviews={},audit={},deposits={},aliases={},weekly={},requestWeekly={},lastSequence={},seenActions={},rejected=0,values={}}
end
-- Per-state mutation journals are runtime-only (never SavedVariables/functions).
local steppers=setmetatable({},{__mode="k"})
local function maybeStep(s)local fn=steppers[s];if fn then fn()end end
local function account(s,n)
 if not s.balances[n]then s.balances[n]={name=n,balance=0,held=0,available=0,earned=0,spent=0,overdrawn=false};s.statements[n]={};  end
 return s.balances[n]
end
local function statement(s,n,kind,delta,hold,e,extra)
 local b=account(s,n);b.balance=b.balance+delta;b.held=b.held+hold;b.available=b.balance-b.held;b.overdrawn=b.balance<0
 if kind=="earn"or kind=="award"then b.earned=b.earned+math.max(0,delta)end
 if kind=="spend"or kind=="unrequested withdrawal"then b.spent=b.spent-delta end
 if kind=="refund"then b.spent=math.max(0,b.spent-delta)end
 local r={kind=kind,delta=delta,hold=hold,balance=b.balance,held=b.held,available=b.available,at=e.at,id=e.id}
 for k,v in pairs(extra or {})do r[k]=v end
 s.statements[n][#s.statements[n]+1]=r
    
end
local function release(s,r,status,e)
 statement(s,r.member,status,0,-r.held,e);if r.weeklyKey then s.requestWeekly[r.weeklyKey]=math.max(0,(s.requestWeekly[r.weeklyKey]or 0)-(r.quantity-r.fulfilled)); end;r.held=0;r.status=status;r.closedAt=e.at; 
end
local function fulfil(s,r,quantity,e)
 local q=math.min(quantity,r.quantity-r.fulfilled);if q<=0 then return 0 end
 -- Total quote is divided cumulatively so split fulfilments cannot round twice.
 local amount=math.floor(r.price*(r.fulfilled+q)/r.quantity)-math.floor(r.price*r.fulfilled/r.quantity)
 r.fulfilled=r.fulfilled+q;r.held=r.held-amount
 local normal=math.floor(r.normal*r.fulfilled/r.quantity)-math.floor(r.normal*(r.fulfilled-q)/r.quantity)
 statement(s,r.member,"spend",-amount,-amount,e,{request=r.id,quantity=q,normal=normal,discount=normal-amount,price=amount})
 if r.fulfilled==r.quantity then r.status="fulfilled";r.closedAt=e.at end; 
 return q
end
local function expiryBefore(a,b)return a.at<b.at or a.at==b.at and a.id<b.id end
local function expiryPush(s,r)
 if s.__preview then return end
 local h=s.expiry;local node={id=r.id,at=r.expires};local i=#h+1
 while i>1 do local parent=math.floor(i/2);if not expiryBefore(node,h[parent])then break end;h[i]=h[parent]; i=parent end
 h[i]=node;  
end
local function expiryPop(s)
 local h=s.expiry;local first,last=h[1],h[#h];local old=#h;h[old]=nil; 
 if old>1 then
  local i=1
  while i*2<=#h do
   local child=i*2;if child+1<=#h and expiryBefore(h[child+1],h[child])then child=child+1 end
   if not expiryBefore(h[child],last)then break end
   h[i]=h[child]; i=child
  end
  h[i]=last; 
 end
  return first
end
local function expire(s,at,e)
 while s.expiry[1]and s.expiry[1].at<=at do
  local node=expiryPop(s);local r=s.requests[node.id]
  if r and r.expires==node.at and(r.status=="open"or r.status=="approved")then release(s,r,"expired",{id="expiry:"..r.id,at=r.expires})end
  maybeStep(s)
 end
end
local function review(s,e,kind)
 local id=e.id..":"..kind
 s.reviews[id]=s.reviews[id]or {id=id,entry=e.id,kind=kind,member=e.who,at=e.at,status="open"}; 
end
local function request(s,id,member,item,quantity,at,price,normal,granted,e)
 if s.requests[id]then return false,"duplicate request"end
 if not integer(quantity,P.REQUEST_MAX)or quantity==0 then return false,"invalid quantity"end
 if not P.ItemRule(s.rules,item,true)then return false,"not a reward"end
 local b=account(s,member)
 if b.available<price and not granted then return false,"insufficient points"end
 local week=math.floor(at/P.WEEK);local _,_,rk=P.ItemRule(s.rules,item,true);local key=member..":"..(rk and rk:match("^kind:")and rk or item)..":"..week
 local used=s.requestWeekly[key]or 0;local limit=P.ItemRule(s.rules,item,true).limit
 if limit>0 and used+quantity>limit then return false,"weekly reward limit"end
 s.requestWeekly[key]=used+quantity; 
 local r={weeklyKey=key,id=id,member=member,item=item,quantity=quantity,at=at,expires=at+s.rules.expiry,price=price,normal=normal,held=price,fulfilled=0,status=granted and "approved"or "open",granted=granted or false}
 s.requests[id]=r;expiryPush(s,r); statement(s,member,"hold",0,price,e,{request=id,normal=normal,discount=normal-price,price=price});return true
end
local configActions={categorydiscount=true,itemcategory=true,itemkind=true,rules=true,wanted=true,reward=true,remove=true,categories=true,discount=true,sale=true}
local function reduceAction(s,a,access)
 local p,k=a.payload,a.type
 if k=="access"or k=="start"then
  if a.entitlement~="guild master"and a.entitlement~="built-in admin"then return false,"admin or Guild Master required"end
  if k=="access"then return true end
  if p.start==0 or p.start>a.at then return false,"invalid start moment"end
  s.start=s.start==0 and p.start or math.min(s.start,p.start); return true
 end
 if not configActions[k]and(s.start==0 or a.at<s.start)then return false,"not started"end
 if k=="itemkind"then return true
 elseif k=="categorydiscount"then local key=P.CategoryKey(p.class,p.subclass);s.rules.categoryDiscounts[key]=copy(p);s.rules.categoryDiscounts[key].reason=nil; 
 elseif k=="itemcategory"then local key=P.CategoryKey(p.class,p.subclass);local r=copy(p);r.reason=nil;s.rules.itemCategories[key]=r; 
 elseif k=="rules"then for _,key in ipairs({"gold","itemDefault","takeback","expiry"})do s.rules[key]=p[key]; end
 elseif k=="remove"then s.rules[p.list][p.item]=nil; 
 elseif k=="wanted"then s.rules.wanted[p.item]={points=p.points,cap=p.cap}; 
 elseif k=="reward"then s.rules.rewards[p.item]={cost=p.cost,limit=p.limit}; 
 elseif k=="categories"then s.rules.categories=split(p.categories,","); 
 elseif k=="discount"then s.rules.discounts[p.item]={mode=p.mode,value=p.value,ends=p.ends}; 
 elseif k=="sale"then s.rules.sale={value=p.value,ends=p.ends}; 
 elseif k=="adjust"then
  local found=false;for _,v in ipairs(s.rules.categories)do if v==p.category then found=true end end
  if not found then return false,"unknown category"end
  for _,n in ipairs(split(p.members,","))do statement(s,n,p.amount>=0 and "award"or "adjustment",p.amount,0,a,{category=p.category,reason=p.reason});if n==a.author then a.self=true end end
 elseif k=="refund"then
  if p.amount<0 then return false,"negative refund"end
  statement(s,p.member,"refund",p.amount,0,a,{reason=p.reason});a.self=p.member==a.author
 elseif k=="confirm"then
  local d=s.deposits[s.aliases[p.entry]or p.entry];if not d then return false,"unknown deposit"end
  a.self=d.member==a.author
  if not d.confirmed then d.confirmed=true;statement(s,d.member,"earn",d.remainingPoints,0,a,{entry=d.id,reason=p.reason});s.values[d.id]=d.remainingPoints;  end
  local r=s.reviews[d.id..":unconfirmed"];if r then r.status="confirmed"; end
 elseif k=="review"then
  local r=s.reviews[p.entry]
  if not r then local ref,kind=p.entry:match("^(.*):([^:]+)$");local canonical=ref and s.aliases[ref];if canonical then r=s.reviews[canonical..":"..kind]end end
  if not r or (r.status~="open"and not(r.kind=="unconfirmed"and r.status=="confirmed"))then return false,"unknown review"end
  if r.kind=="item kind pending"then return false,"Item details are still loading. Try again when they arrive."end
  if p.amount<0 then return false,"negative review credit"end
  local member=p.member~=""and p.member or r.member
  a.self=member==a.author
  if p.amount>0 and not member then return false,"choose a guild member for review credit"end
  if r.kind=="unconfirmed"then
   local d=s.deposits[r.entry];if not d then return false,"unknown deposit"end
   if member and member~=d.member then return false,"deposit review credit belongs to depositor"end
   local delta=p.amount-(s.values[d.id]or 0)
   if delta~=0 then statement(s,d.member,"adjustment",delta,0,a,{reason=p.reason,entry=r.entry});local b=account(s,d.member);b.earned=b.earned+delta; end
   d.confirmed=true;d.remainingPoints=p.amount;d.basisPoints=p.amount;d.basisCount=d.remaining;d.basisTaken=0
   s.values[d.id]=p.amount;  
  elseif p.amount>0 then statement(s,member,"adjustment",p.amount,0,a,{reason=p.reason,entry=r.entry})end
  r.status=p.amount>0 and "credited"or "dismissed";r.reason=p.reason; 
 elseif k=="grant"then
  local quote=P.Price(s.rules,p.item,p.quantity,a.at);if not quote then return false,"not a reward"end
  if p.price>quote.normal then return false,"grant price exceeds normal cost"end
  local ok,why=request(s,"grant:"..a.id,p.member,p.item,p.quantity,a.at,p.price,quote.normal,true,a);if not ok then return false,why end
  a.self=p.member==a.author
 else
  local r=s.requests[p.request]
  if k=="approve"and p.member then
   if r and r.status~="open"then return false,"request not open"end
   if p.price>p.normal or p.filed>a.at then return false,"invalid approval quote"end
   if p.expires<=a.at then return false,"request expired"end
   if not r or r.member~=p.member or r.item~=p.item or r.quantity~=p.quantity or r.at~=p.filed then
    local reward=P.ItemRule(s.rules,p.item,true);if not reward then return false,"not a reward"end
    local _,_,rk=P.ItemRule(s.rules,p.item,true);local key=p.member..":"..(rk and rk:match("^kind:")and rk or p.item)..":"..math.floor(p.filed/P.WEEK)
    local used=(s.requestWeekly[key]or 0)-(r and r.weeklyKey==key and (r.quantity-r.fulfilled)or 0)
    if reward.limit>0 and used+p.quantity>reward.limit then return false,"weekly reward limit"end
    if r and r.status=="open"then release(s,r,"cancelled",a)end
    s.requests[p.request]=nil
    local ok,why=request(s,p.request,p.member,p.item,p.quantity,p.filed,p.price,p.normal,true,a)
    if not ok then return false,why end
    r=s.requests[p.request];if r.expires~=p.expires then r.expires=p.expires;expiryPush(s,r)end;r.status="open"
   end
   if p.price>r.price then return false,"approval price exceeds filed quote"end
   r.normal=p.normal
  end
  if not r then return false,"unknown request"end
  a.self=r.member==a.author
  if k=="approve"then
   if r.status~="open"then return false,"request not open"end
   if p.price>r.price then return false,"approval price exceeds filed quote"end
   local extra=p.price-r.price
   if account(s,r.member).available<extra then return false,"insufficient points"end
   statement(s,r.member,"approval price",0,extra,a,{request=r.id,normal=r.normal,discount=r.normal-p.price,price=p.price});r.price=p.price;r.held=p.price;r.status="approved";r.approvedAt=a.at
  elseif k=="deny"then if r.status~="open"then return false,"request not open"end;release(s,r,"denied",a);r.reason=p.reason
  elseif k=="cancel"then if r.status~="open"and r.status~="approved"then return false,"request closed"end;release(s,r,"cancelled",a);r.reason=p.reason
  elseif k=="handover"then if r.status~="approved"then return false,"not approved"end;if p.quantity>r.quantity-r.fulfilled then return false,"quantity exceeds remaining"end;fulfil(s,r,p.quantity,a)
  else return false,"unknown action"end
   
 end
 return true
end
local function reduceLedger(s,e,access,witness)
 for alias in pairs(e.aliases or {[e.id]=true})do s.aliases[alias]=e.id; end
 if s.start==0 or e.at<s.start then return end
 if e.lo and e.lo<s.start then review(s,e,"start boundary uncertain");return end
 if e.gap then review(s,e,"gap");return end
 if e.ambiguous then review(s,e,"ambiguous")end
 if not e.who or not access.roster[e.who]then return end
 if e.kind=="deposit"then
  local count=e.count or 0;local rule,_,ruleKey=P.ItemRule(s.rules,e.item,false)
  local facts=(s.rules.itemKinds or {})[e.item]
  if not e.copper and not rule and next(s.rules.itemCategories or {})and not facts then review(s,e,"item kind pending");return end
  if facts and facts.class==255 then review(s,e,"item kind unavailable")end
  if rule and rule.cap>0 then local key=e.who..":"..(ruleKey and ruleKey:match("^kind:")and ruleKey or e.item)..":"..math.floor(e.at/P.WEEK);local used=s.weekly[key]or 0;count=math.min(count,math.max(0,rule.cap-used));s.weekly[key]=used+count; end
  local value=P.DepositValue(s.rules,e.item,count,e.copper)
  local confirmed=witness(e)
  local d={basisPoints=value,basisCount=e.count or 0,basisTaken=0,aliases=copy(e.aliases),id=e.id,member=e.who,item=e.item,count=e.count or 0,remaining=e.count or 0,points=value,remainingPoints=value,at=e.at,window=s.rules.takeback,confirmed=not not confirmed}
  s.deposits[e.id]=d;s.values[e.id]=confirmed and value or 0;  
  review(s,e,"unconfirmed");if confirmed then statement(s,e.who,"earn",value,0,e,{entry=e.id});local r=s.reviews[e.id..":unconfirmed"];r.status="confirmed"; end
 elseif e.kind=="withdraw"and not e.copper then
  if not witness(e,true)then review(s,e,"unconfirmed withdrawal");return end
  local remaining=e.count
  local approved={};for _,r in pairs(s.requests)do if r.member==e.who and r.item==e.item and r.status=="approved"then approved[#approved+1]=r end;maybeStep(s)end
   cooperativeSort(approved,function(a,b)return a.at<b.at or a.at==b.at and a.id<b.id end,steppers[s])
   for _,r in ipairs(approved)do remaining=remaining-fulfil(s,r,remaining,e);if remaining==0 then break end end
  if remaining==0 then return end
  if P.ItemRule(s.rules,e.item,true)then
   if remaining>0 then local q=P.Price(s.rules,e.item,remaining,e.at);statement(s,e.who,"unrequested withdrawal",-q.price,0,e,{quantity=remaining,normal=q.normal,discount=q.discount,price=q.price});review(s,e,"unrequested withdrawal")end
  else
   local deposits={};for _,d in pairs(s.deposits)do if d.member==e.who and d.item==e.item and d.remaining>0 and e.at>=d.at and e.at-d.at<=d.window then deposits[#deposits+1]=d end;maybeStep(s)end
   cooperativeSort(deposits,function(a,b)return a.at<b.at or a.at==b.at and a.id<b.id end,steppers[s])
   for _,d in ipairs(deposits)do
    local q=math.min(remaining,d.remaining);local points=math.floor(d.basisPoints*(d.basisTaken+q)/d.basisCount)-math.floor(d.basisPoints*d.basisTaken/d.basisCount)
    d.basisTaken=d.basisTaken+q
    d.remaining=d.remaining-q;d.remainingPoints=d.remainingPoints-points;remaining=remaining-q
    if d.confirmed then statement(s,e.who,"reversal",-points,0,e,{entry=d.id});s.values[d.id]=s.values[d.id]-points; end
     
    if remaining==0 then break end
   end
  end
 end
end
local requestActs={approve=true,deny=true,cancel=true,handover=true,grant=true}
local function priority(e)
 if e.order==1 then return 1 end
 if e.order==2 then return 3 end
 if e.type=="confirm"or e.type=="review"then return 4 end
 return requestActs[e.type]and 2 or 0
end
local function before(a,b)
 if a.at~=b.at then return a.at<b.at end
 local ap,bp=priority(a),priority(b);if ap~=bp then return ap<bp end
 if a.order==0 and b.order==0 and a.author==b.author then return a.seq<b.seq end
 if a.order==1 and b.order==1 and a.member==b.member and a.seq and b.seq then return a.seq<b.seq end
 return a.id<b.id
end
P.Before=before
local function applyEvent(s,e,access,witness)
  expire(s,e.at,e)
  if e.order==0 then
   local last=s.lastSequence[e.author]
   local ok,why
   if e.invalidSequence then ok,why=false,"out of sequence"
   elseif s.seenActions[e.id]then ok,why=false,"replayed action"else ok,why=reduceAction(s,e,access)end
   s.seenActions[e.id]=true; 
   if not last or e.seq>last.seq then s.lastSequence[e.author]={seq=e.seq,at=e.at}; end
   local row={ordinal=#s.audit+1,id=e.id,authorName=e.author,author=e.voucher and (e.author.." per "..e.voucher)or e.author,voucher=e.voucher,at=e.at,type=e.type,payload=copy(e.payload),self=not not e.self,accepted=not not ok,reason=why}
   s.audit[#s.audit+1]=row;  if not ok then s.rejected=s.rejected+1; end
  elseif e.order==1 then
   if s.start>0 and e.at>=s.start and access.roster[e.member]then
    if e.type=="file"then local q=P.Price(s.rules,e.item,e.quantity,e.at);if q and q.eligible then local ok=request(s,e.id,e.member,e.item,e.quantity,e.at,q.price,q.normal,false,e);if not ok then s.rejected=s.rejected+1; end end
    elseif e.type=="cancel"then local r=s.requests[e.request];if r and r.member==e.member and r.status=="open"then release(s,r,"cancelled",e)else s.rejected=s.rejected+1; end end
   end
  else reduceLedger(s,e,access,witness or function()return false end)end
end

local function sequenceCheck(events,step)
 local authors={}
 for _,e in ipairs(events)do if e.order==0 then authors[e.author]=authors[e.author]or {};authors[e.author][#authors[e.author]+1]=e end end
 for _,list in pairs(authors)do
  cooperativeSort(list,function(a,b)return a.seq<b.seq end,step);local at=-1
  for _,e in ipairs(list)do e.invalidSequence=e.at<at or nil;if not e.invalidSequence then at=e.at end end
 end
end
-- Normalize only the replay view. Immutable IDs and encoded bytes stay untouched.
local function eventIdentity(e,access)
 e=copy(e)
 local function key(raw)
  if raw==nil or raw==""then return raw end
  local resolved,why=member(access,raw)
  if why=="ambiguous"then return nil end
  return resolved or raw
 end
 if e.author then e.author=key(e.author);if not e.author then return nil end end
 if e.member then e.member=key(e.member);if not e.member then return nil end end
 if e.who then e.who=key(e.who);if not e.who then return nil end end
 if e.payload then
  if e.payload.member then e.payload.member=key(e.payload.member);if not e.payload.member then return nil end end
  if e.payload.members then local list,seen={},{}
   for _,raw in ipairs(split(e.payload.members,","))do local n=key(raw);if not n or seen[n]then return nil end;seen[n]=true;list[#list+1]=n end
   e.payload.members=table.concat(list,",")
  end
 end
 return e
end
-- Pure full reference replay. Caller supplies accepted actions, canonical ledger,
-- immutable member request events, and trusted scan witnesses. Identical inputs
-- give identical bytes. Expiry is evaluated against the supplied server time.
function P.CombineAccess(base,actions)
 local out=copy(base);out.actionTag=nil;out.configurationReplace=nil
 local latest
 local start=out.tag and out.tag.start or 0
 for _,a in pairs(actions or {})do
  if (a.entitlement=="guild master"or a.entitlement=="built-in admin")and not a.invalidSequence then
   if a.type=="access"and (not latest or before(latest,a))then latest=a end
   if a.type=="start"and a.payload.start>0 and a.payload.start<=a.at then start=start==0 and a.payload.start or math.min(start,a.payload.start)end
  end
 end
 if latest then out.actionTag=P.ParseTag(latest.payload.tag);out.configuration=latest.id;out.configurationReplace=latest.payload.replace==1 or nil end
 out.start=start
 return out
end
function P.Replay(actions,ledger,memberEvents,access,now,witness,yieldStep)
 access=P.CombineAccess(access,actions)
 local s=newState(access.start or 0);local events={}
 for _,a in pairs(actions or {})do local e=eventIdentity(a,access);if e then e.order=0;events[#events+1]=e end end
 for _,r in pairs(memberEvents or {})do local e=eventIdentity(r,access);if e then e.order=1;events[#events+1]=e end end
 for _,l in ipairs(ledger or {})do local e=eventIdentity(l,access);if e then e.at=e.hi;e.order=2;events[#events+1]=e end end
 sequenceCheck(events)
 s.rules.itemKinds=kindFacts(events)
 access=P.CombineAccess(access,events);s.start=access.start or 0
 table.sort(events,before)
 for _,e in ipairs(events)do applyEvent(s,e,access,witness or function()return false end);if yieldStep then yieldStep()end end
 expire(s,now,{at=now,id="expiry"});return s
end
-- Pure query contract. Every view explicitly reports the activation status.
function P.Status(s)return s.start>0 and "started"or "not started"end
function P.Balance(s,member)local b=copy(s.balances[member]or {name=member,balance=0,held=0,available=0,earned=0,spent=0,overdrawn=false});b.status=P.Status(s);b.lifetimeEarned=b.earned;b.lifetimeSpent=b.spent;return b end
function P.Statement(s,member)return copy(s.statements[member]or {}),P.Status(s)end
function P.Balances(s,sortBy,descending,access)
 local out,seen={},{};for n in pairs(s.balances)do seen[n]=true end
 for n in pairs(access and access.roster or {})do seen[n]=true end
 for n in pairs(seen)do local b=P.Balance(s,n);if access then b.inGuild=access.roster[n]~=nil end;out[#out+1]=b end;sortBy=sortBy or "balance"
 table.sort(out,function(a,b)if a[sortBy]==b[sortBy]then return a.name<b.name end;if descending==false then return a[sortBy]<b[sortBy]end;return a[sortBy]>b[sortBy]end);return out,P.Status(s)
end
local function filtered(rows,q)
 local out={};for _,r in pairs(rows)do local yes=true;for k,v in pairs(q or {})do if k=="from"then yes=yes and r.at>=v elseif k=="to"then yes=yes and r.at<=v else yes=yes and r[k]==v end end;if yes then out[#out+1]=copy(r)end end
 table.sort(out,function(a,b)return a.at<b.at or a.at==b.at and a.id<b.id end);return out
end
function P.Requests(s,q)return filtered(s.requests,q),P.Status(s)end
function P.Reviews(s,q)return filtered(s.reviews,q or {status="open"}),P.Status(s)end
function P.Audit(s,q)local rows=filtered(s.audit,q);table.sort(rows,function(a,b)return a.ordinal<b.ordinal end);return rows,P.Status(s)end
function P.Rules(s,stock)
 local r=copy(s.rules)
 for _,list in ipairs({"wanted","rewards"})do
  for item in pairs(r.itemKinds or {})do
   if not r[list][item]then local v=P.ItemRule(r,item,list=="rewards");if v then r[list][item]=copy(v);r[list][item].inherited=true end end
  end
  for id,v in pairs(r[list])do v.stock=stock and(stock[id]or 0)or nil;v.stockKnown=stock~=nil;v.ruleDescription=P.RuleDescription(r,id,list=="rewards")end
 end
 r.status=P.Status(s);return r
end
function P.Categories(s)return copy(s.rules.categories),P.Status(s)end
function P.Discounts(s,at)
 local out={};for id,d in pairs(s.rules.discounts)do if d.ends==0 or at<d.ends then local row=copy(d);row.item=id;out[#out+1]=row end end
 table.sort(out,function(a,b)return a.item<b.item end);return out,s.rules.sale and at<s.rules.sale.ends and copy(s.rules.sale)or nil,P.Status(s)
end
function P.Badges(s)local r={openRequests=0,reviewItems=0,status=P.Status(s)};for _,v in pairs(s.requests)do if v.status=="open"then r.openRequests=r.openRequests+1 end end;for _,v in pairs(s.reviews)do if v.status=="open"then r.reviewItems=r.reviewItems+1 end end;return r end
function P.Leaderboard(s,from,to)
 local out={};for n,rows in pairs(s.statements)do local value=0;for _,r in ipairs(rows)do if (not from or r.at>=from)and(not to or r.at<=to)and(r.kind=="earn"or r.kind=="award"or r.kind=="reversal"or r.kind=="adjustment")then value=value+r.delta end end;out[#out+1]={name=n,value=value}end
 table.sort(out,function(a,b)return a.value>b.value or a.value==b.value and a.name<b.name end);return out,P.Status(s)
end
function P.ValueFunction(s)return function(e)return s.values[e.id]or 0 end,P.Status(s)end
function P.WhatWouldEarn(s,item,count,copper)
 if s.start==0 then return nil,"not started"end
 if not copper and not P.ItemRule(s.rules,item,false)and next(s.rules.itemCategories or {})and not(s.rules.itemKinds or {})[item]then return nil,"item details loading","Checking item kind"end
 return P.DepositValue(s.rules,item,count,copper),"started",copper and (ns.PointsGuide.Count(s.rules.gold,"point").." per gold")or P.RuleDescription(s.rules,item,false)
end
-- Presentation queries expose weekly usage without teaching screens accounting keys.
function P.WeeklyUsage(s,member,item,at)
 local _,_,rk=P.ItemRule(s.rules,item,true);local key=member..":"..(rk and rk:match("^kind:")and rk or item)..":"..math.floor(at/P.WEEK)
 local used=s.requestWeekly[key]or 0;local rule=P.ItemRule(s.rules,item,true)
 local maximum=rule and rule.limit>0 and math.max(0,rule.limit-used)or P.REQUEST_MAX
 local _,_,wk=P.ItemRule(s.rules,item,false);local earnKey=member..":"..(wk and wk:match("^kind:")and wk or item)..":"..math.floor(at/P.WEEK)
 return {wanted=s.weekly[earnKey]or 0,reward=used,maxQuantity=math.min(P.REQUEST_MAX,maximum)},P.Status(s)
end
function P.Awards(s,member,from,to)
 local total=0
 for _,r in ipairs(s.statements[member]or {})do
  if r.kind=="award"and(not from or r.at>=from)and(not to or r.at<=to)then total=total+r.delta end
 end
 return total,P.Status(s)
end
function P.PriceNow(s,member,item,quantity,at)
 if s.start==0 then return nil,"not started"end
 local q,why=P.Price(s.rules,item,quantity,at);if q then q.available=P.Balance(s,member).available;q.affordable=q.available>=q.price end;return q,why
end
P.AWARD_MAX=25
-- Pure bounded batch planner. Conservative sequence width also budgets catch-up
-- through the longest roster name; no action is sent while planning.
function P.AwardPlan(access,author,members,amount,category,reason,at,guild)
 if not text(reason,P.REASON_MAX)or not reason:find("%S")then return nil,"Add a short reason first."end
 local names={};for n,selected in pairs(members)do if selected then if not access.roster[n]then return nil,"Member left the guild: "..n end;names[#names+1]=n end end;table.sort(names)
 if #names==0 then return nil,"Select at least one guild member."end
 local longest=author;for n in pairs(access.roster)do if #n>#longest then longest=n end end
 local batches,current={},{}
 local function payload(list)return {members=table.concat(list,","),amount=amount,category=category,reason=reason}end
 local function fits(list)
  if #list>P.AWARD_MAX then return false end
  local blob=P.Encode({author=author,seq=2147483647,at=at,type="adjust",payload=payload(list)})
  if not blob then return false end
  local wire=ns.Protocol.Encode({v=ns.Protocol.MAJOR,t="DATA",s=longest,r=longest,d="points",p={scope=guild or "",set={author..":2147483647",blob}}})
  return wire and #wire<400
 end
 for _,n in ipairs(names)do
  current[#current+1]=n
  if not fits(current)then
   table.remove(current)
   if #current>0 then batches[#batches+1]=payload(current)end
   current={n};if not fits(current)then return nil,"Shorten the reason or category."end
  end
 end
 if #current>0 then batches[#batches+1]=payload(current)end
 return batches,names
end
-- Sender provenance is local saved evidence, never read from action bytes.
function P.Authorize(access,a,source,previous)
 if not source then return false end
 if source.kind=="saved"then local p=source.provenance;if type(p)~="table"or not p.entitled then return false end;return true,copy(p)end
 if previous and previous.entitled and ns.Identity.SameRecorded(access,source.sender,a.author)then
  return true,{entitled=true,entitlement=previous.entitlement}
 end
 local authorKey,authorWhy=member(access,a.author)
 local senderKey=member(access,source.sender)
 if authorWhy=="ambiguous"or not senderKey then return false end
 authorKey=authorKey or a.author
 source=copy(source);source.sender=senderKey
 a=copy(a);a.author=authorKey
 if previous and previous.entitled and source.sender==a.author then
  return true,{entitled=true,entitlement=previous.entitlement}
 end
 local author=P.Access(access,a.author);local sender=P.Access(access,source.sender)
 if (a.type=="start"or a.type=="access")and not author.admin then return false end
 if not author.officer and not sender.officer then return false end
 if source.sender~=a.author and not sender.officer then return false end
 if source.sender==a.author and not author.officer then return false end
 local evidence={entitled=true,entitlement=author.kind}
 if source.sender~=a.author then evidence.voucher=source.sender;evidence.entitlement=author.officer and author.kind or sender.kind end
 if previous and previous.entitled then
  if not previous.voucher then return true,copy(previous)end
  if evidence.voucher and previous.voucher<evidence.voucher then return true,copy(previous)end
 end
 return true,evidence
end
-- Unvouched scan relays remain readable history, never donation witnesses.
function P.ScanEvidence(access,id,source,previous)
 if source and source.kind=="saved"then return source.provenance or {trusted=false}end
 local scanner=member(access,id:match("^(.-):"));local sender=member(access,source and source.sender)
 local evidence={trusted=sender~=nil and scanner~=nil and (sender==scanner or not not P.Access(access,sender).officer),scanner=scanner}
 if evidence.trusted and sender~=scanner then evidence.voucher=sender end
 if previous and previous.trusted then return copy(previous)end
 return evidence
end
function P.Witness(entry,scanEvidence,access,allowOwn,step)
 for alias in pairs(entry.aliases or {[entry.id]=true})do local id=alias:match("^(.-)/");local p=id and scanEvidence[id]
  local scanner=p and member(access,p.scanner)
  local actor=member(access,entry.who)
  if p and p.trusted and scanner and actor and (allowOwn or scanner~=actor or P.Access(access,scanner).officer)then return true end
  if step then step()end
 end
 return false
end
-- One table as one compact string, and back. A parked string costs a fraction of
-- the same data held as live tables. Records that share a set of field names are
-- written through one constructor per set, so a field name is stored once.
-- Returns nil for anything that would not round-trip; the caller keeps the table.
local reserved={["and"]=true,["break"]=true,["do"]=true,["else"]=true,["elseif"]=true,["end"]=true,["false"]=true,["for"]=true,["function"]=true,["if"]=true,["in"]=true,["local"]=true,["nil"]=true,["not"]=true,["or"]=true,["repeat"]=true,["return"]=true,["then"]=true,["true"]=true,["until"]=true,["while"]=true}
local function identifier(k)return type(k)=="string"and k:match("^[%a_][%w_]*$")~=nil and not reserved[k]end
local compile=loadstring or load
P.PACK_SHAPES=150
function P.Pack(value,step)
 local out,n,ok,work={},0,true,0
 local shapes,shapeList,scratch={}, {}, {}
 local function put(text)n=n+1;out[n]=text;if step and n%512==0 then step()end end
 local function tick()if step then work=work+1;if work%8==0 then step()end end end
 local pack
 local function scalar(v)
  local t=type(v)
  if t=="string"then put(("%q"):format(v))
  elseif t=="number"then if v~=v or v==math.huge or v==-math.huge then ok=false else put(("%.17g"):format(v))end
  elseif t=="boolean"then put(v and "true"or "false")
  else ok=false end
 end
 -- A record: at least two fields, every key a plain field name, no array part.
 local function shapeOf(v)
  local count=0
  for k in pairs(v)do if not identifier(k)then return nil end;count=count+1;scratch[count]=k end
  if count<2 or count>40 then return nil end
  for i=count+1,#scratch do scratch[i]=nil end
  table.sort(scratch)
  local key=table.concat(scratch,",",1,count)
  local shape=shapes[key]
  if not shape then
   if #shapeList>=P.PACK_SHAPES then return nil end
   local fields={};for i=1,count do fields[i]=scratch[i]end
   shape={name="f"..(#shapeList+1),fields=fields};shapes[key]=shape;shapeList[#shapeList+1]=shape
  end
  return shape
 end
 -- A set of names that share a prefix ending in a colon (scan sightings,
 -- action ids): the prefix once, then each remainder.
 local usesSets=false
 local function setOf(v)
  local count=0
  for k,x in pairs(v)do
   if x~=true or type(k)~="string"or not k:find(":",1,true)then return false end
   count=count+1;scratch[count]=k
   if count>120 then return false end
  end
  if count==0 then return false end
  for i=count+1,#scratch do scratch[i]=nil end
  table.sort(scratch)
  put("S(");local last
  for i=1,count do
   local prefix,rest=scratch[i]:match("^(.*:)([^:]*)$")
   if prefix~=last then put(("%q"):format(prefix));put(",");last=prefix end
   put(("%q"):format(rest));if i<count then put(",")end
  end
  put(")");usesSets=true
  return true
 end
 function pack(v,depth)
  if type(v)~="table"then return scalar(v)end
  if depth>=60 or getmetatable(v)~=nil then ok=false;return end
  tick()
  if setOf(v)then return end
  local shape=shapeOf(v)
  if shape then
   put(shape.name);put("(")
   for i,field in ipairs(shape.fields)do if i>1 then put(",")end;pack(v[field],depth+1)end
   put(")");return
  end
  put("{")
  -- The run from 1 with no hole (the length of a table with holes is any border).
  local count=0;while v[count+1]~=nil do count=count+1 end
  for i=1,count do pack(v[i],depth+1);put(",")end
  for k,x in pairs(v)do
   local kt=type(k)
   if not(kt=="number"and k>=1 and k<=count and k==math.floor(k))then
    if identifier(k)then put(k);put("=")
    elseif kt=="string"or kt=="number"or kt=="boolean"then put("[");scalar(k);put("]=")
    else ok=false end
    pack(x,depth+1);put(",")
   end
  end
  put("}")
 end
 pack(value,0)
 if not ok then return nil end
 local head={}
 if usesSets then head[1]='local function S(...)local t,o={},"";for i=1,select("#",...)do local v=select(i,...);if v:sub(-1)==":"then o=v else t[o..v]=true end end;return t end\n'end
 for _,shape in ipairs(shapeList)do
  local args={};for i=1,#shape.fields do args[i]="a"..i end
  local body={};for i,field in ipairs(shape.fields)do body[i]=field.."=a"..i end
  head[#head+1]="local function "..shape.name.."("..table.concat(args,",")..")return{"..table.concat(body,",").."}end\n"
 end
 local parts={}
 for i=1,n,300 do parts[#parts+1]=table.concat(out,"",i,math.min(i+299,n));if step then step()end end
 local text=table.concat(head).."return "..table.concat(parts)
 -- Not compiled here: a whole-text parse is one long run. P.Unpack compiles it on
 -- waking and a text that does not read is rebuilt from the saved records.
 return text
end
-- The same plain data, compared in place: nothing is built.
local function sameData(a,b,depth)
 if a==b then return true end
 if type(a)~="table"or type(b)~="table"or depth>40 then return false end
 local n=0
 for k,v in pairs(a)do
  if type(k)=="table"or not sameData(v,b[k],depth+1)then return false end
  n=n+1
 end
 for _ in pairs(b)do n=n-1 end
 return n==0
end
P.SameData=function(a,b)return sameData(a,b,0)end
function P.Unpack(text)
 local chunk=type(text)=="string"and compile(text)
 if not chunk then return nil end
 local ok,value=pcall(chunk)
 if ok and type(value)=="table"then return value end
end
P.PARK_DELAY=20
P.PARK_TRIES=6
-- Work spread across frames stops for this frame after so many milliseconds
-- (the client's own clock; without one, after FRAME_STEPS steps as before).
P.FRAME_MS=4
P.REBUILD_SETTLE=0.5
function P.Clock()return type(debugprofilestop)=="function"and debugprofilestop()or nil end
-- For /ph mem: the first file and line outside the stores that asked for them.
function P.Caller()
 local text=""
 if type(debugstack)=="function"then text=debugstack(3,12,0)or ""
 elseif type(debug)=="table"and type(debug.traceback)=="function"then text=debug.traceback("",3)or ""end
 for file,line in text:gmatch("([%w_]+%.lua)[^:\n]*:(%d+)")do
  if file~="Points.lua"and file~="BankLedger.lua"and file~="Errors.lua"then return file..":"..line end
 end
 return "the addon"
end
-- For /ph mem: how often a store was brought back, put away or rebuilt, and the
-- longest single uninterrupted run of each kind in milliseconds.
function P.Tally()
 local T={wakes=0,parks=0,rebuilds=0,requests=0,causes={},longest=0,what=nil,by={}}
 function T.Add(kind,what,started)
  T[kind]=(T[kind]or 0)+1
  T.Time(what,started)
 end
 function T.Time(what,started)
  local now=started and P.Clock()
  if not now then return end
  local ran=now-started
  if ran>(T.by[what]or 0)then T.by[what]=ran end
  if ran>T.longest then T.longest=ran;T.what=what end
 end
 return T
end
-- Cooperative live service. Common chronological insertion applies one event;
-- a late event rebuilds the affected suffix from the preceding checkpoint.
function P.New(env)
 local function loading()return env.canUse and not env.canUse()end
 local C={actions={},authorityActions={},memberEvents={},evidence={},counters={rejected=0},maxWork=0,applied=0,replayed=0,cacheHits=0}
 local tally=P.Tally();C.tally=tally
 local wokenBy,wokenAt,readAt
 env.db.points=env.db.points or {};local saved=env.db.points
 saved.memberOwner=saved.memberOwner or env.requestOwner or env.me
 saved.serial=saved.serial or 0;saved.memberSerial=saved.memberSerial or 0;saved.memberBlob=saved.memberBlob or ""
 local access=P.CombineAccess(env.access(),{});local state=newState(access.tag and access.tag.start or 0)
 local events,eventById,ledgerById={}, {}, {};local checkpoints={};local queue,head,busy={},1,false;local cacheDirty=false
 -- Parked: the whole state and event list is one string (also the saved cache) and
 -- no table is held. The first reader wakes it; it parks again when nothing reads.
 local shared=env.ledgerRows~=nil -- bank rows are held once, by the bank ledger
 local cold,packed,packFailed,appliedLedger,appliedMembers
 local summary={start=state.start,categories=false}
 local touched,parkTimer=false,false
 local pendingFirst,stateChanged=nil,false
 local idleArms=0
 local comparedAccess
 local snapshot=setmetatable({},{__mode="v"});local revision,snapshotRevision,snapshotAt,snapshotDue=0,-1,-1,nil
 local function step()coroutine.yield()end
 local function attach()steppers[state]=step end
 local function dirty()cacheDirty=true;stateChanged=true;packed=nil;packFailed=false end
 local wake,park,schedulePark,rebuild
 attach()
 local function deep(t)
  if type(t)~="table"then return t end
  local r={};for k,v in pairs(t)do r[k]=deep(v);step()end;return r
 end
 -- A requested rebuild waits once for P.REBUILD_SETTLE seconds after the queue
 -- empties, so bursts of causes in the next few frames cost one pass; readers see
 -- "reconciling" meanwhile. The pass then rebuilds once from the lowest index asked.
 local settled,settling,settleToken,restarts=false,false,0,0
 local tick
 local function finish()
  settled=false;queue,head,busy={},1,false;if stateChanged then revision=revision+1;stateChanged=false end;if cacheDirty then cacheDirty=false;C.Save()end;schedulePark();if env.changed then env.changed()end
 end
 local function rebuildPass()
  while not wake()do step()end
  local from=pendingFirst;pendingFirst=nil
  if from then dirty();rebuild(from)end
 end
 function tick()
  settling=false
  local n=0
  local started,wakes=P.Clock(),tally.wakes
  while n<P.FRAME_STEPS and head<=#queue do
   local co=queue[head];local ok,err=coroutine.resume(co);if not ok then error(err)end
   n=n+1;if coroutine.status(co)=="dead"then head=head+1 end
   if started and P.Clock()-started>=P.FRAME_MS then break end
  end
  if tally.wakes==wakes then tally.Time("one step of a rebuild",started)end
  C.maxWork=math.max(C.maxWork,n)
  if head<=#queue then env.after(0,tick);return end
  if pendingFirst then
   if settled then
    settled=false;restarts=0;queue[#queue+1]=coroutine.create(rebuildPass);env.after(0,tick)
   else
    settled=true;settling=true;settleToken=settleToken+1;local mine=settleToken
    env.after(P.REBUILD_SETTLE,function()if settling and settleToken==mine then tick()end end)
   end
   return
  end
  settled=false
  finish()
 end
 local function enqueue(fn)
  queue[#queue+1]=coroutine.create(fn)
  if busy then
   -- Work that arrives while a rebuild settles runs now; the pass still follows it.
   if settling then settling=false;if restarts<4 then restarts=restarts+1;settled=false end;env.after(0,tick)end
   return
  end
  busy=true;env.after(0,tick)
 end
 -- Every request to rebuild is recorded as "dirty from index N" and returns. One
 -- deferred pass rebuilds once from the lowest index asked for; a request made
 -- while it runs starts one more pass after it.
 local function ask(first,cause)
  tally.requests=tally.requests+1;tally.causes[cause]=(tally.causes[cause]or 0)+1
  if not pendingFirst or first<pendingFirst then pendingFirst=first end
  if not busy then enqueue(function()end)end
 end
 local function witness(e,allowOwn)return P.Witness(e,C.evidence,access,allowOwn,step)end
 local function checkpoint(i)
  -- Keep sparse checkpoints. Historical insertion may require an older replay;
  -- no checkpoint is required for the ordinary append path.
  if i%4096==0 then checkpoints[i]=deep(state)end
 end
 -- What a saved action record must still say for the cache to stand.
 local function actionBase(a)return a.at.."|"..a.type.."|"..P.Canonical(a.payload).."|"end
 local function actionPrint(a)return actionBase(a)..tostring(a.entitlement).."|"..tostring(a.voucher)end
 local function headSum(h,step)
  return P.Checksum(table.concat({P.Checksum(h.blob,step),h.access,P.Canonical(h.actions),P.Canonical(h.authority),tostring(h.ledger),tostring(h.members),tostring(h.count),tostring(h.shared),P.Canonical(h.summary)},"\n"))
 end
 local function index()
  eventById,ledgerById={}, {};C.actions,C.memberEvents,C.authorityActions={}, {}, {}
  for _,e in ipairs(events)do
   eventById[e.order..":"..e.id]=e
   if e.order==0 then C.actions[e.id]=e;if e.type=="access"or e.type=="start"then C.authorityActions[e.id]=e end
   elseif e.order==1 then C.memberEvents[e.id]=e else ledgerById["2:"..e.id]=e end
  end
  C.AuthorityChanged()
 end
 -- What tooltips, bag markers and the notice check need, kept while parked:
 -- the start, the rules and this character's own balance.
 local function summarize()
  summary={start=state.start,categories=next(state.rules.itemCategories or {})~=nil or next(state.rules.categoryDiscounts or {})~=nil,
   me=env.me,rules=state.rules,own=state.balances[env.me],due=state.expiry[1]and state.expiry[1].at}
 end
 local function pack(yield)
  if packed then return packed end
  local list=events
  if shared then list={};for i,e in ipairs(events)do if e.order~=2 then list[#list+1]=e end;if yield and i%256==0 then yield()end end end
  -- Every alias in the state comes from a bank event that is held anyway. When
  -- that is exactly true they are left out and put back on waking.
  local derived,same={},true
  for i,e in ipairs(events)do if e.order==2 then
   if e.aliases then for alias in pairs(e.aliases)do derived[alias]=e.id end else derived[e.id]=e.id end
  end;if yield and i%256==0 then yield()end end
  for alias,id in pairs(state.aliases)do if derived[alias]~=id then same=false;break end end
  if same then for alias in pairs(derived)do if state.aliases[alias]==nil then same=false;break end end end
  derived=nil
  local aliases,held=state.aliases,{}
  if same then
   state.aliases=nil
   for id,d in pairs(state.deposits)do
    local e=ledgerById["2:"..id];local a,b=d.aliases,e and e.aliases
    local equal=a~=nil and b~=nil
    if equal and a~=b then
     for k in pairs(a)do if not b[k]then equal=false;break end end
     if equal then for k in pairs(b)do if not a[k]then equal=false;break end end end
    end
    if equal then held[id]=a;d.aliases=nil end
   end
  end
  local blob=P.Pack({state=state,events=list,evidence=C.evidence,derived=same or nil},yield)
  state.aliases=aliases
  for id,a in pairs(held)do state.deposits[id].aliases=a end
  if not blob then packFailed=true;return nil end
  summarize()
  local actions,authority={}, {}
  for id,a in pairs(C.actions)do actions[id]=actionPrint(a)end
  for id,a in pairs(C.authorityActions)do authority[id]=copy(a)end
  local h={v=2,blob=blob,access=P.Canonical(access),actions=actions,authority=authority,ledger=shared and appliedLedger or nil,members=appliedMembers,count=#events,shared=shared,summary=summary}
  h.checksum=headSum(h,yield);packed=h;return h
 end
 function park()
  if cold or busy or loading()or not packed then return false end
  cold=packed
  state=nil;events,eventById,ledgerById,checkpoints={}, {}, {}, {};C.actions,C.memberEvents,C.evidence={}, {}, {};snapshot.state=nil
  tally.parks=tally.parks+1
  return true
 end
 function schedulePark()
  if parkTimer or not env.parks then return end
  parkTimer=true
  env.after(P.PARK_DELAY,function()
   parkTimer=false
   if cold then return end
   if busy or touched then touched=false;idleArms=0;schedulePark();return end
   -- Held awake with nothing reading it (the window is open), or not able to
   -- park yet: try a few more times, then wait for the next use or roster
   -- update to start the timer again. Never a timer that runs for ever.
   idleArms=idleArms+1
   if env.keepAwake and env.keepAwake()then if idleArms<=P.PARK_TRIES then schedulePark()end;return end
   -- Nothing recorded: nothing to park and no cache to write.
   if #events==0 and next(C.actions)==nil then return end
   if park()then return end
   if packFailed then return end
   if not packed and not cacheDirty then C.Save()end
   if idleArms<=P.PARK_TRIES then schedulePark()end
  end)
 end
 -- Bring the parked state back. Bank rows come from the bank ledger, which holds
 -- them once; a row is referenced as the event unless its member has to be re-read.
 function wake()
  if not cold then return true end
  local started=P.Clock()
  local rows,print,immutable,evidence
  if shared then rows,print,immutable,evidence=env.ledgerRows();if not rows then return false end end
  local data=P.Unpack(cold.blob)
  local stale=cold.rebuild or not data
  if not data then
   -- The parked string is unreadable: start again from the saved records.
   data={state=newState(access.start or 0),events={},evidence={}};saved.cache=nil;appliedMembers=nil
  end
  state,events,C.evidence,checkpoints=data.state,data.events,data.evidence,{}
  if shared then
   local ledger={}
   for _,row in ipairs(rows)do
    local v=row
    local resolved,why
    if row.who~=nil and row.who~=""then resolved,why=member(access,row.who)end
    if why=="ambiguous"then v={id=row.id,hi=row.hi,kind="unknown"}
    elseif resolved and resolved~=row.who then v=copy(row);v.who=resolved
    elseif not immutable then v=copy(row)end
    v.at=row.hi;v.order=2;ledger[#ledger+1]=v
   end
   table.sort(ledger,before)
   local merged,i,j={},1,1
   while i<=#events or j<=#ledger do
    if j>#ledger or i<=#events and not before(ledger[j],events[i])then merged[#merged+1]=events[i];i=i+1 else merged[#merged+1]=ledger[j];j=j+1 end
   end
   events=merged
   if print~=cold.ledger then stale=true;C.evidence=copy(evidence or {})end
   appliedLedger=print
  end
  index()
  if data.derived then
   local aliases={}
   for _,e in ipairs(events)do if e.order==2 then
    if e.aliases then for alias in pairs(e.aliases)do aliases[alias]=e.id end else aliases[e.id]=e.id end
   end end
   state.aliases=aliases
   for id,d in pairs(state.deposits)do if d.aliases==nil then local e=ledgerById["2:"..id];d.aliases=e and e.aliases end end
  end
  attach();cold=nil;touched=true;C.applied=#events
  wokenBy,wokenAt=P.Caller(),env.now()
  tally.Add("wakes","a wake",started)
  if stale then
   dirty()
   enqueue(function()
    if env.records and not next(C.actions)then for id,blob in pairs(env.records())do local ev=env.provenance and env.provenance(id);if ev and ev.entitled then C.Receive(id,blob,ev)end end end
    ask(1,"saved cache refused")
   end)
  end
  schedulePark()
  return true
 end
 function rebuild(first)
  tally.rebuilds=tally.rebuilds+1
  sequenceCheck(events,step);C.AuthorityChanged()
  access=C.EffectiveAccess(env.access())
  local base=0;for i in pairs(checkpoints)do if i<first and i>base then base=i end end
  if base>0 then state=deep(checkpoints[base])else state=newState(access.start or (access.tag and access.tag.start)or 0)end
  state.rules.itemKinds=kindFacts(C.actions)
  attach()
  for i in pairs(checkpoints)do if i>base then checkpoints[i]=nil end end
  for i=base+1,#events do applyEvent(state,events[i],access,witness);C.replayed=C.replayed+1;checkpoint(i);step()end
  C.applied=#events
 end
 local function insert(e)
  local key=e.order..":"..e.id;local existing=eventById[key]
  if existing and e.order==0 then e.self=existing.self;e.invalidSequence=existing.invalidSequence end
  if existing and P.Canonical(existing)==P.Canonical(e)then return false,existing end
  dirty()
  local first=#events+1
  if existing then for i,v in ipairs(events)do if v==existing then first=i;table.remove(events,i);break end;step()end end
  local lo,hi=1,#events+1
  while lo<hi do local m=math.floor((lo+hi)/2);if before(events[m],e)then lo=m+1 else hi=m end;step()end
  first=math.min(first,lo)
  for i=#events,lo,-1 do events[i+1]=events[i];step()end;events[lo]=e;eventById[key]=e
  local last=e.order==0 and state.lastSequence[e.author]
  local inversion=last and e.seq<last.seq and e.at>last.at
  if not existing and first==#events and not inversion and not pendingFirst then
   applyEvent(state,e,access,witness);C.applied=#events;checkpoint(#events)
  else ask(inversion and 1 or first,inversion and "action out of order"or "late event")end
  return true
 end
 function C.Busy()return loading()or busy end
 -- A user action (a click, a slash command, a page opening) runs the pending
 -- work now and pays for it; background events never call this. The cache write
 -- that follows is left for the next frame, so the caller finds the service idle.
 local flushing=false
 function C.Flush()
  if loading()or not busy or flushing then return end
  -- Bank rows not available yet: nothing can run, readers keep "reconciling".
  if cold and not wake()then return end
  flushing=true;settling=false;settleToken=settleToken+1
  local guard=0
  while(head<=#queue or pendingFirst)and guard<1000000 do
   guard=guard+1
   if head>#queue then queue[#queue+1]=coroutine.create(rebuildPass)end
   local co=queue[head];local ok,err=coroutine.resume(co);if not ok then flushing=false;error(err)end
   if coroutine.status(co)=="dead"then head=head+1 end
  end
  flushing=false
  if head<=#queue or pendingFirst then env.after(0,tick);return end
  local save=cacheDirty;cacheDirty=false
  finish()
  if save then env.after(0,C.Save)end
 end
 -- Before a user action validates or writes: bring the state back and up to date.
 local function current()
  if loading()then return end
  if not busy then wake()end
  C.Flush()
 end
 -- Record times are whole seconds.
 local function stamp()return math.floor(env.now())end
 -- Test and /ph mem hook: the tables only this service's closures keep.
 function C.MemoryOwners()return {["Points: bank and points events"]=events,["Points: live balances and statements"]=state or {},["Points: event index"]=eventById,["Points: ledger index"]=ledgerById,["Points: bank scan evidence"]=C.evidence}end
 function C.Parked()return cold~=nil,cold and #cold.blob or 0 end
 -- For /ph mem: parked, or awake and why.
 function C.Status()
  if cold then return ("parked (%d KB as one text)"):format(math.floor(#cold.blob/1024+.5))end
  if loading()then return "awake: the guild is still loading"end
  if busy then return "awake: busy (a rebuild is running)"end
  if env.keepAwake and env.keepAwake()then return "awake: the window is open"end
  if not env.parks then return "awake: parking is off"end
  if #events==0 and next(C.actions)==nil then return "awake: nothing recorded yet, nothing to park"end
  if packFailed then return "awake: pack failed"end
  local now=env.now()
  local by=wokenBy and (" (woken %d s ago by %s)"):format(now-(wokenAt or now),wokenBy)or ""
  if not packed then return "awake: no cache yet"..by end
  if readAt then return ("awake: read %d s ago%s"):format(now-readAt,by)end
  return "awake: not read yet"..by
 end
 -- Answers that do not need the state brought back.
 function C.Start()if state then return state.start end;return summary.start end
 function C.HasCategories()if state then return next(state.rules.itemCategories or {})~=nil or next(state.rules.categoryDiscounts or {})~=nil end;return summary.categories end
 function C.LedgerApplied()return appliedLedger end
 -- The identity of the saved state: the same value means nothing in it changed.
 function C.Mark()return packed and not cacheDirty and packed.checksum or nil end
 -- A small read-only view for readers that need only the rules, the start and
 -- this character's balance. Never brings the parked state back. Nil when a
 -- request is due to expire or the view is not known: the caller reads State().
 local lite,liteOf
 function C.Lite()
  if loading()or busy then return nil end
  local now=env.now()
  if state then
   local due=state.expiry[1]and state.expiry[1].at
   if due and now>=due then return nil end
   if liteOf~=state or lite.start~=state.start or lite.balances[env.me]~=state.balances[env.me]then
    lite={start=state.start,rules=state.rules,balances={[env.me]=state.balances[env.me]}};liteOf=state
   end
   return lite
  end
  if type(summary.rules)~="table"or summary.me~=env.me or summary.due and now>=summary.due then return nil end
  if liteOf~=summary then lite={start=summary.start,rules=summary.rules,balances={[env.me]=summary.own}};liteOf=summary end
  return lite
 end
 -- Called before the bank ledger replaces its rows, while the old rows still exist.
 function C.Hold()if cold and not busy then wake()end end
 -- One read-only snapshot per state revision and server second. A page refresh
 -- asks for the state some twenty times; each used to be a full copy. The holder
 -- is weak, so a snapshot nobody is showing costs nothing once collected.
 function C.State()
  if loading()then return nil,"loading guild"end;if busy then return nil,"reconciling"end
  if not wake()or busy then return nil,"reconciling"end
  touched=true;idleArms=0;schedulePark()
  local now=env.now();local s=snapshot.state
  readAt=now
  -- Time changes a snapshot only when a request expires: until the next one is
  -- due, every reader of this revision shares one table.
  if s and snapshotRevision==revision and now>=snapshotAt and(snapshotAt==now or not snapshotDue or now<snapshotDue)then return s end
  s=copy(state);expire(s,now,{at=now,id="expiry"})
  snapshot.state=s;snapshotRevision,snapshotAt,snapshotDue=revision,now,s.expiry[1]and s.expiry[1].at
  return s
 end
 function C.Access()return access end
 -- One effective access per roster access and set of officer-setting actions.
 -- The result is read-only and is its own effective access.
 local effective,isEffective,authorityRevision=setmetatable({},{__mode="k"}),setmetatable({},{__mode="k"}),0
 local function authorityChanged()authorityRevision=authorityRevision+1 end
 C.AuthorityChanged=authorityChanged
 function C.EffectiveAccess(base)
  if isEffective[base]==authorityRevision then return base end
  return P.CombineAccess(base,C.authorityActions)
 end
 -- The same, remembered per base table. Only for a caller whose base table is
 -- never changed in place (the client core holds one per roster state).
 function C.HeldAccess(base)
  if isEffective[base]==authorityRevision then return base end
  local hit=effective[base]
  if hit and hit.revision==authorityRevision then return hit.access end
  local out=P.CombineAccess(base,C.authorityActions)
  effective[base]={revision=authorityRevision,access=out};isEffective[out]=authorityRevision
  return out
 end
 function C.Accept(id,blob,now,source)
  local a=P.Decode(id,blob,now);if not a then C.counters.rejected=C.counters.rejected+1;return false end
  local previous=env.provenance and env.provenance(id)
  local authority=source and source.kind=="saved"and access or C.EffectiveAccess(env.access())
  local ok,evidence=P.Authorize(authority,a,source,previous)
  if not ok then C.counters.rejected=C.counters.rejected+1;return false end

  return true,evidence
 end
 function C.Receive(id,blob,evidence)
  enqueue(function()
   local a=P.Decode(id,blob,env.now());if not a or not evidence or not evidence.entitled then return end
   a=eventIdentity(a,C.EffectiveAccess(env.access()));if not a then C.counters.rejected=C.counters.rejected+1;return end
   if ns.Identity.Same(access,a.author,env.me)then saved.serial=math.max(saved.serial,a.seq)end
   a.entitlement=evidence.entitlement;a.voucher=evidence.voucher;a.order=0
   -- A saved record the parked cache already holds exactly: nothing to do.
   if cold and cold.actions[id]==actionPrint(a)then return end
   while not wake()do step()end
   C.actions[id]=a
   local authority=a.type=="access"or a.type=="start"
   if authority then C.authorityActions[id]=a;C.AuthorityChanged()end
   local changed,existing=insert(a)
   if not changed then C.actions[id]=existing;if authority then C.authorityActions[id]=existing;C.AuthorityChanged()end
   elseif authority then access=C.EffectiveAccess(env.access());ask(1,"officer setting")
   elseif a.type=="itemkind"then checkpoints={};ask(1,"item class")end
   if a.type=="itemcategory"or a.type=="categorydiscount"then for _,entry in pairs(ledgerById)do if entry.item then C.ResolveItem(entry.item)end end end
  end)
 end
 function C.Emit(kind,payload)
  if loading()then return false,"Loading guild…"end
  current()
  if busy or not wake()or busy then return false,"reconciling"end
  if (kind=="access"or kind=="start")and not P.IsAdmin(C.EffectiveAccess(env.access()),env.me)then C.counters.rejected=C.counters.rejected+1;return false,"Admin or Guild Master required"end
  if not P.Access(C.EffectiveAccess(env.access()),env.me).officer then return false,"officer access required"end
  payload=copy(payload)
  local authority=C.EffectiveAccess(env.access())
  if kind=="adjust"then for _,n in ipairs(split(payload.members or "",","))do if not authority.roster[n]then return false,"member absent"end end end
  if (kind=="grant"or kind=="refund"or kind=="review"and payload.amount and payload.amount>0)and payload.member and not authority.roster[payload.member]then return false,"member absent"end
  if kind=="approve"then
   local r=state.requests[payload.request];if not r or r.status~="open"then return false,"request not open"end
   payload.member,payload.item,payload.quantity,payload.filed,payload.expires,payload.normal=r.member,r.item,r.quantity,r.at,r.expires,r.normal
  end
  if kind=="review"and not payload.member then
   local r=state.reviews[payload.entry]
   payload.member=r and r.member or (payload.amount==0 and ""or nil)
   if not payload.member then return false,"choose a guild member for review credit"end
  end
  local a={author=env.me,seq=saved.serial+1,at=stamp(),type=kind,payload=payload}
  local blob=P.Encode(a);if not blob then return false,"invalid action or required reason"end
  local id=a.author..":"..a.seq
  local wire=ns.Protocol.Encode({v=ns.Protocol.MAJOR,t="DATA",s=env.me,d="points",p={scope=env.guild(),set={id,blob}}})
  local longest=env.me
  for who in pairs(access.roster)do if #who>#longest then longest=who end end
  local relay=ns.Protocol.Encode({v=ns.Protocol.MAJOR,t="DATA",s=longest,r=longest,d="points",p={scope=env.guild(),set={id,blob}}})
  if not wire or #wire>=400 or not relay or #relay>=400 then return false,"Shorten the reason or choose fewer members."end
  -- Validate semantic consequences before publishing an immutable action.
  local preview=previewState(state);a.id=id;a.entitlement=P.Access(authority,env.me).kind
  local ok,why=reduceAction(preview,a,access)
  if not ok then return false,why end
  saved.serial=a.seq
  local ok=env.put(id,blob,true);if not ok then return false,"action refused"end
  return true,id,kind=="grant"and("grant:"..id)or nil
 end
 function C.SetAccess(nextAccess)
  if not cold then idleArms=0;schedulePark()end
  nextAccess=C.EffectiveAccess(nextAccess)
  -- The same read-only table as the one in use or the one last compared.
  if nextAccess==access or nextAccess==comparedAccess then return end
  -- Equal content: hold the newer table as the one in use, so one copy stays.
  if P.SameData(access,nextAccess)then
   if not busy then access=nextAccess;comparedAccess=nil else comparedAccess=nextAccess end
   return
  end
  comparedAccess=nil
  access=nextAccess;ask(1,"roster or access change")
 end
 -- Only an officer publishes item classification. Other clients wait for that fact.
 local resolving={};local resolutionQueue={};local resolutionScheduled=false
 function C.ResolveItem(item,failed)
  if not env.classify or not item or item==0 or not C.HasCategories()then return end
  resolutionQueue[item]=failed==true and "failed"or resolutionQueue[item]or "read"
  if resolutionScheduled then return end;resolutionScheduled=true
  env.after(.1,function()
   resolutionScheduled=false
   if busy or not wake()or busy then C.ResolveItem(item,failed);return end
   if not P.Access(C.EffectiveAccess(env.access()),env.me).officer then resolutionQueue={};return end
   local ids=keys(resolutionQueue)
   for _,id in ipairs(ids)do
    local mode=resolutionQueue[id];resolutionQueue[id]=nil
    local prior=(state.rules.itemKinds or {})[id]
    if not prior or prior.class==255 then
     local class,subclass=env.classify(id)
     if class~=nil and subclass~=nil or mode=="failed"and not prior then
      local ok=C.Emit("itemkind",{item=id,class=class or 255,subclass=subclass or 255,reason="Client item classification"})
      if not ok then resolutionQueue[id]=mode else resolving[id]=nil end
      if next(resolutionQueue)then C.ResolveItem(next(resolutionQueue))end
      return
     elseif not prior and not resolving[id]and env.requestItem then
      resolving[id]=true;if env.requestItem(id)==false then C.ResolveItem(id,true)else env.after(15,function()if resolving[id]then C.ItemLoaded(id)end end)end
     end
    end
   end
  end)
 end
 function C.ItemLoaded(item)if resolving[item]then C.ResolveItem(item,true)end end
 function C.SetLedger(entries,evidence,print)
  -- The same bank records and evidence as the ones already applied.
  if shared and print~=nil and print==appliedLedger then return end
  for _,e in ipairs(entries)do if e.item then C.ResolveItem(e.item)end end
  enqueue(function()
   while not wake()do step()end
   C.ApplyLedger(entries,evidence)
   if shared and appliedLedger~=print then appliedLedger=print;dirty()end
  end)
 end
 function C.ApplyLedger(entries,evidence)
  do
   local changedScans={};local evidenceChanged=false
   for id,p in pairs(evidence or {})do if P.Canonical(C.evidence[id])~=P.Canonical(p)then changedScans[id]=true;evidenceChanged=true end;step()end
   for id in pairs(C.evidence)do if not(evidence or {})[id]then changedScans[id]=true;evidenceChanged=true end;step()end
   local witnessFirst
   if evidenceChanged then for i,e in ipairs(events)do if e.order==2 then
    for alias in pairs(e.aliases or {[e.id]=true})do if changedScans[alias:match("^(.-)/")]then witnessFirst=math.min(witnessFirst or i,i)end;step()end
   end;step()end end
   local nextLedger,changed={},false
   for _,entry in ipairs(entries)do
    local key="2:"..entry.id;local prior=ledgerById[key]
    local v=eventIdentity(entry,access);if not v then C.counters.rejected=C.counters.rejected+1;v={id=entry.id,hi=entry.hi,kind="unknown"}end;v.at=entry.hi;v.order=2
    if prior and P.Canonical(prior)==P.Canonical(v)then nextLedger[key]=prior else nextLedger[key]=v;changed=true end;step()
   end
   for key in pairs(ledgerById)do if not nextLedger[key]then changed=true end;step()end
   if not changed and not evidenceChanged then return end
   C.evidence=deep(evidence or {});dirty()
   if not changed then if witnessFirst then ask(witnessFirst,"bank scan")end;return end
   local nextEvents={}
   for _,e in ipairs(events)do if e.order~=2 then nextEvents[#nextEvents+1]=e end;step()end
   for _,e in pairs(nextLedger)do nextEvents[#nextEvents+1]=e;step()end
   cooperativeSort(nextEvents,before,step)
   local first=1
   while first<=#events and events[first]==nextEvents[first]do first=first+1;step()end
   if witnessFirst then first=math.min(first,witnessFirst)end
   local append=first==#events+1
   local oldCount=#events;events=nextEvents;ledgerById=nextLedger;eventById={}
   for i,e in ipairs(events)do eventById[e.order..":"..e.id]=e;step()end
   if append and not pendingFirst then for i=oldCount+1,#events do applyEvent(state,events[i],access,witness);C.applied=i;checkpoint(i);step()end
   else ask(first,"bank rows")end
  end
 end
 -- The ordinary per-member dataset holds an append-only *member-owned* operation
 -- list. Cancellation is an operation; it cannot cancel an approved request.
 local function memberDecode(owner,blob,now)
  if not name(owner)or type(blob)~="string"or #blob>32768 then return nil end
  local out={};local last=0
  if blob==""then return out end
  for _,line in ipairs(split(blob,"\n"))do
   local f=split(line,"|");local seq,at=tonumber(f[1]),tonumber(f[2])
   if not integer(seq)or seq~=last+1 or not integer(at)or at>now+P.FUTURE then return nil end;last=seq
   local e={id=owner..":r"..seq,member=member(access,owner)or owner,seq=seq,at=at,type=f[3],order=1}
   if e.type=="file"and #f==5 then e.item,e.quantity=tonumber(f[4]),tonumber(f[5]);if not integer(e.item,10000000)or e.item==0 or not integer(e.quantity,P.REQUEST_MAX)or e.quantity==0 then return nil end
   elseif e.type=="cancel"and #f==4 then e.request=f[4];local who=e.request:match("^(.-):r%d+$");if not who or not ns.Identity.Same(access,who,owner)then return nil end
   else return nil end
   out[#out+1]=e
  end
  return out
 end
 function C.OwnRequests()return {blob=saved.memberBlob}end
 function C.RequestOwner()return saved.memberOwner end
 function C.RequestRecords(records)
  -- The same member request records as the ones already applied.
  local parts={}
  for _,owner in ipairs(keys(records))do local r=records[owner];parts[#parts+1]=owner.."\n"..tostring(r.identityOwner).."\n"..tostring(r.data and r.data.blob)end
  local print=#parts..":"..P.Checksum(table.concat(parts,"\n"))
  if print==appliedMembers then return end
  enqueue(function()
   while not wake()do step()end
   local nextEvents={};local clean=true
   for _,owner in ipairs(keys(records))do local r=records[owner];local list=memberDecode(r.identityOwner or owner,r.data and r.data.blob,env.now())
    if list then for _,e in ipairs(list)do nextEvents[e.id]=e;insert(e);step()end else clean=false;C.counters.rejected=C.counters.rejected+1 end
   end
   local first=#events+1
   for i=#events,1,-1 do local e=events[i];if e.order==1 and not nextEvents[e.id]then first=math.min(first,i);eventById["1:"..e.id]=nil;table.remove(events,i);dirty()end;step()end
   C.memberEvents=nextEvents;if first<=#events then ask(first,"member requests")end
   -- A list refused now (a record dated ahead of this client) is read again next time.
   local applied=clean and print or nil
   if appliedMembers~=applied then appliedMembers=applied;dirty()end
  end)
 end
 function C.File(item,quantity)
  if loading()then return false,"Loading guild…"end
  current()
  if busy or not wake()or busy then return false,"reconciling"end
  if state.start==0 or env.now()<state.start then return false,"not started"end
  if not access.roster[env.me]then return false,"not in guild roster"end
  if not integer(quantity,P.REQUEST_MAX)or quantity==0 then return false,"invalid quantity"end
  local q,why=P.Price(state.rules,item,quantity,env.now());if not q or not q.eligible then return false,why or "not a reward"end
  local preview=previewState(state);local id=saved.memberOwner..":r"..(saved.memberSerial+1)
  local ok,err=request(preview,id,env.me,item,quantity,env.now(),q.price,q.normal,false,{at=env.now(),id=id});if not ok then return false,err end
  local line=table.concat({saved.memberSerial+1,stamp(),"file",item,quantity},"|")
  if #saved.memberBlob+#line+1>32768 then return false,"member request history full"end
  saved.memberSerial=saved.memberSerial+1;saved.memberBlob=saved.memberBlob..(saved.memberBlob~=""and "\n"or "")..line;env.refreshRequests();return true,id,q
 end
 function C.CancelOwn(id)
  current()
  if busy or not wake()or busy then return false,"reconciling"end
  local r=state.requests[id];if not r or r.member~=env.me or r.status~="open"then return false,"only own open request"end
  local line=table.concat({saved.memberSerial+1,stamp(),"cancel",id},"|")
  if #saved.memberBlob+#line+1>32768 then return false,"member request history full"end
  saved.memberSerial=saved.memberSerial+1;saved.memberBlob=saved.memberBlob.."\n"..line;env.refreshRequests();return true,saved.memberOwner..":r"..saved.memberSerial
 end
 local function partitions(candidate,emit)
  local st=candidate.state
  for field,values in pairs(st)do
   if field=="rules"then
    for k,v in pairs(values)do
     if k=="wanted"or k=="rewards"or k=="discounts"then
      for id,row in pairs(v)do emit("rules/"..k.."/"..id,row)end
     else emit("rules/"..k,v)end
    end
   elseif field=="statements"then
    for member,rows in pairs(values)do emit("statements/"..member.."/@",#rows);for i,row in ipairs(rows)do emit("statements/"..member.."/"..i,row)end end
   elseif field=="expiry"then emit("expiry/@",#values);for i,row in ipairs(values)do emit("expiry/"..i,row)end
   elseif field=="audit"then emit("audit/@",#values);for i,row in ipairs(values)do emit("audit/"..i,row)end
   elseif type(values)=="table"then for k,row in pairs(values)do emit(field.."/"..k,row)end
   else emit("state/"..field,values)end
  end
  emit("events/@",#candidate.events);for i,e in ipairs(candidate.events)do emit("events/"..i,e)end
  emit("access",candidate.access)
  for id,p in pairs(candidate.evidence)do emit("evidence/"..id,p)end
 end
 local function partHash(path,value)return value~=nil and P.Checksum(path.."="..P.Canonical(value))or nil end
 -- The cache is the parked form: one string plus what must still hold for it to
 -- be trusted. One checksum over all of it, computed when it is written.
 function C.Save()
  enqueue(function()
   -- Nothing recorded: there is nothing to cache, as before.
   if not cold and #events==0 and next(C.actions)==nil then saved.cache=nil;return end
   saved.cache=pack(step)
  end)
 end
 -- A cache written before 0.11.6: the state and events as tables, a checksum per part.
 local function loadTables(candidate)
   if type(candidate.state)~="table"or type(candidate.events)~="table"or type(candidate.access)~="table"or type(candidate.evidence)~="table"then saved.cache=nil;return end
   -- Officer settings made by actions are part of the access the cache was saved under.
   local authority={}
   for _,e in ipairs(candidate.events)do if type(e)~="table"then saved.cache=nil;return end;if e.order==0 and(e.type=="access"or e.type=="start")then authority[e.id]=e end;step()end
   local effective=P.CombineAccess((env.heldAccess or env.access)(),authority)
   if env.records then
    local cached={};for _,e in ipairs(candidate.events)do if e.order==0 then cached[e.id]=e end;step()end
    for id,blob in pairs(env.records())do
     local a=P.Decode(id,blob,env.now())
     local evidence=env.provenance and env.provenance(id)
     local e=cached[id]
     if not a then saved.cache=nil;return end
     a=eventIdentity(a,effective)
     if e and (not a or e.at~=a.at or e.type~=a.type or P.Canonical(e.payload)~=P.Canonical(a.payload))then saved.cache=nil;return end
     if evidence and evidence.entitled and not e then saved.cache=nil;return end
     cached[id]=nil;step()
    end
    if next(cached)then saved.cache=nil;return end
   end
   local st=candidate.state
   for _,field in ipairs({"balances","statements","requests","expiry","reviews","audit","deposits","aliases","weekly","requestWeekly","lastSequence","seenActions","values","rules"})do
    if type(st[field])~="table"then saved.cache=nil;return end
   end
   for _,field in ipairs({"wanted","rewards","discounts","categories","itemCategories","itemKinds","categoryDiscounts"})do if type(st.rules[field])~="table"then saved.cache=nil;return end end
   for _,rows in pairs(st.statements)do if type(rows)~="table"then saved.cache=nil;return end;step()end
   local sum=0.0
   partitions(candidate,function(path,value)local h=partHash(path,value);sum=(sum+(h or 0))%16777213;step()end)
   if candidate.checksum~=sum or P.Canonical(candidate.access)~=P.Canonical(effective)then saved.cache=nil;return end
   state=candidate.state;events=candidate.events;C.evidence=candidate.evidence;access=effective;attach()
   C.cacheHits=C.cacheHits+1;C.applied=#events
   index();summarize()
   -- Written again in the new form once this queue drains.
   appliedLedger,appliedMembers=nil,nil;dirty()
 end
 function C.LoadCache()
  enqueue(function()
   local c=saved.cache;if type(c)~="table"then return end
   if c.v~=2 then return loadTables(c)end
   local function reject()saved.cache=nil end
   if type(c.blob)~="string"or type(c.access)~="string"or type(c.actions)~="table"or type(c.authority)~="table"or type(c.count)~="number"or type(c.summary)~="table"or c.shared~=shared then return reject()end
   for id,a in pairs(c.authority)do if type(a)~="table"or type(a.payload)~="table"or type(a.at)~="number"or type(a.type)~="string"or c.actions[id]~=actionPrint(a)then return reject()end end
   if c.checksum~=headSum(c)then return reject()end
   -- The same effective access on both sides: the roster and Guild Information as
   -- the server gives them now, with the officer settings the cached actions made.
   local effective=P.CombineAccess((env.heldAccess or env.access)(),c.authority)
   if P.Canonical(effective)~=c.access then return reject()end
   if env.records then
    local seen={}
    for id,blob in pairs(env.records())do
     local a=P.Decode(id,blob,env.now());if not a then return reject()end
     local evidence=env.provenance and env.provenance(id)
     local held=c.actions[id]
     a=eventIdentity(a,effective)
     if held then
      if not a then return reject()end
      local base=actionBase(a)
      if held:sub(1,#base)~=base then return reject()end
      if evidence and evidence.entitled and held~=base..tostring(evidence.entitlement).."|"..tostring(evidence.voucher)then return reject()end
      seen[id]=true
     elseif evidence and evidence.entitled then return reject()end
     step()
    end
    for id in pairs(c.actions)do if not seen[id]then return reject()end end
   end
   if shared and c.ledger~=(env.ledgerPrint and env.ledgerPrint())then return reject()end
   cold,packed,cacheDirty,packFailed=c,c,false,false
   appliedLedger,appliedMembers,summary=c.ledger,c.members,c.summary
   C.authorityActions={};for id,a in pairs(c.authority)do C.authorityActions[id]=a end;C.AuthorityChanged()
   access=effective;state=nil
   C.cacheHits=C.cacheHits+1;C.applied=c.count
  end)
 end
 C.LoadCache()
 return C
end
-- GM setup controller. No write occurs while building or previewing a draft.
function P.Setup(env)
 local C={}
 function C.Ready()return not env.ready or env.ready()end
 function C.Backup()
  local access=env.access();if not P.IsAdmin(access,env.me)then return false,"Admin or Guild Master only"end
  if not env.canEdit()or not env.write then return false,"This character cannot edit Guild Information. Your points settings are already saved."end
  local selected=access.actionTag or access.tag;local tag,why=P.BuildTag(selected and selected.ranks or {},selected and selected.names or {},access.start or 0)
  if not tag then return false,why end
  local text,err=P.ReplaceTag(env.read()or "",tag);if not text then return false,"Guild Information needs repair before it can be updated."end
  local ok=env.write(text);return ok,ok and "Guild Information backup submitted."or "Could not update Guild Information. Your points settings are already saved."
 end
 function C.Draft(ranks,names,turnOn)
  local access=env.access();if not P.IsAdmin(access,env.me)then return nil,"Admin or Guild Master only"end
  local original=env.read();local start=access.start or (access.tag and access.tag.start)or 0;local needsStart=turnOn and start==0
  if turnOn and start==0 then start=env.now()end
  local tag,why=P.BuildTag(ranks,names,start);if not tag then return nil,why end
  local text,err=P.ReplaceTag(original or "",tag)
  local rankNames={};for i,rankName in pairs(access.rankNames or {})do if ranks[i]then rankNames[i]=rankName end end;for _,r in pairs(access.roster)do if ranks[r.rank]then rankNames[r.rank]=r.rankName end end
  return {needsStart=needsStart,original=original,text=text,tag=tag,start=start,source=access.source,rankNames=rankNames,tagError=err,
   warning="Any non-GM rank permitted to edit Guild Information can change points access and the start moment. In fallback mode, ranks permitted to edit public notes can name officers.",
   confirmation=start>0 and ("Confirm points start: "..start.." server time. Earlier donations earn nothing.")or "Save officer access; points remain not started."}
 end
 function C.Confirm(draft)
  if not P.IsAdmin(env.access(),env.me)then return false,"Admin or Guild Master only"end
  if env.read()~=draft.original then return false,"Guild Information changed; preview again"end
  local parsed=P.ParseTag(draft.tag);if not parsed or not parsed.tag or parsed.start~=draft.start then return false,"invalid draft"end
  if not draft.tagError and P.ReplaceTag(draft.original or "",draft.tag)~=draft.text then return false,"draft changed surrounding text"end
  if draft.configuredId and env.accepted then
   local accepted,why=env.accepted(draft.configuredId)
   if not accepted then return false,why or "Access action pending; waiting for accepted state.",draft.tag,accepted==nil end
  end
  if env.configure and not draft.configured then
   local ok,id=env.configure(draft.tag);if not ok then return false,id end
   draft.configured=true;draft.configuredId=id
   return false,"Access action pending; waiting for accepted state.",draft.tag,true
  end
  if draft.startedId and env.accepted then
   local accepted,why=env.accepted(draft.startedId)
   if not accepted then return false,why or "Start action pending; waiting for accepted state.",draft.tag,accepted==nil end
  end
  if draft.needsStart then
   local ok,id=env.start(draft.start);if not ok then return false,id end
   draft.needsStart=false;draft.startedId=id
   if env.accepted then return false,"Start action pending; waiting for accepted state.",draft.tag,true end
  end
  if draft.text and draft.original and env.canEdit()and env.write then
   local ok=env.write(draft.text);if ok then env.remember(draft.rankNames);return true,"Submitted to server; waiting for Guild Information refresh",draft.tag end
  end
  if env.pending then env.pending(draft)end
  return true,"Access saved in points. Optional extra: Paste this exact tag into Guild Information, preserving the other text: "..draft.tag,draft.tag
 end
 return C
end
do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["Points.lua"]=true end
do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["Points.lua"]=true end
do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["Points.lua"]=true end
return P
