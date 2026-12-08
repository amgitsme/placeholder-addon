-- A local preparation model and resumable, acknowledged save queue.
local _,ns=...
local P=ns.Points
local T=ns.Theme
local G={};ns.PointsGuide=G
-- Presentation helpers only: stored values and encoded limits are unchanged.
function G.Count(n,noun,plural)
 return tostring(n).." "..(math.abs(tonumber(n)or 0)==1 and noun or plural or noun.."s")
end
function G.Duration(value)
 local left=math.max(0,math.floor(tonumber(value)or 0));local out={}
 for _,u in ipairs({{86400,"day"},{3600,"hour"},{60,"minute"}})do
  local n=math.floor(left/u[1]);if n>0 then out[#out+1]=G.Count(n,u[2]);left=left%u[1]end
  if #out==2 then break end
 end
 return #out>0 and table.concat(out," ")or "less than a minute"
end
function G.ParseDuration(text)
 local total=0;local found=false;local input=tostring(text)
 if not input:gsub("%d+%s*%a+",""):match("^%s*$")then return nil end
 for n,word in input:gmatch("(%d+)%s*(%a+)")do
  local units={day=86400,days=86400,hour=3600,hours=3600,minute=60,minutes=60}
  if not units[word]then return nil end;found=true;total=total+tonumber(n)*units[word]
 end
 return found and total or nil
end
local function characters(text)
 local n=0;for c in text:gmatch("[\1-\127\194-\244][\128-\191]*")do n=n+1 end;return n
end
function G.LengthHint(text,limit)
 text=text or "";local count=characters(text)
 if #text>limit then
  -- A complete final character fits; discard only a truncated UTF-8 tail.
  local prefix="";local used=0
  for c in text:gmatch("[\1-\127\194-\244][\128-\191]*")do if used+#c>limit then break end;prefix=prefix..c;used=used+#c end
  return "Too long by "..(count-characters(prefix))
 end
 local last=text:match("([\1-\127\194-\244][\128-\191]*)$")or "a"
 local remaining=math.floor((limit-#text)/#last)
 return remaining<=12 and (G.Count(remaining,"character").." left")or ""
end
function G.Was(value,old,format)
 if type(old)=="number"then value=tonumber(value)or value end
 return old~=nil and tostring(value)~=tostring(old)and (" · was "..(format and format(old)or old))or ""
end
-- ValidName's existing 48-byte record bound; the direct guard test ties the
-- presentation hint to Identity.ValidName without changing that validator.
G.EditorLimits={reason=P.REASON_MAX,category=P.REASON_MAX,categories=P.REASON_MAX,mode=P.REASON_MAX,member=48}
G.ruleOrder="A value set for one item beats its kind; anything else earns the everything-else value."
function G.Weekly(n)return tonumber(n)==0 and "no weekly limit"or ("weekly limit "..n)end
function G.EndTime(value)
 return tonumber(value)==0 and "no end date"or ns.MemberPoints.Time(value) or "Scheduled end"
end
function G.NoLimitField(edit,value,label)
 edit:SetText(tonumber(value)==0 and ""or tostring(value or ""))
 if not edit.noLimit then edit.noLimit=ns.Widgets.Label(edit,"no limit","small");edit.noLimit:SetPoint("LEFT",edit,"LEFT",ns.Theme.s.rowGap,ns.Theme.s.zero)end
 edit.noLimit:SetWidth(edit:GetWidth()-ns.Theme.s.rowGap-ns.Theme.s.rowGap);edit.noLimit:SetWordWrap(false)
 edit.noLimit:SetText(label or "no limit");edit.noLimit:SetShown(edit:GetText()=="")
end
function G.PlainError(message)
 local text=tostring(message or "Could not save. Try again.")
 if text:lower():find("bytes",1,true)then return "Shorten the text or choose fewer members."end
 for word,replacement in pairs({action="change",actions="changes",tag="officer list",draft="unfinished settings",dataset="saved information",reconciling="saving",union="combined",record="entry",payload="details",queue="waiting list",index="position",subclass="kind",class="kind"})do text=text:gsub("%f[%a]"..word.."%f[%A]",replacement)end
 return text
end
G.questions={"Who runs it?","What earns points?","What do points buy?","Ready to turn points on?"}
function G.New(access,state)
 local tag=access.actionTag or access.tag
 local ranks=P.Copy(tag and tag.ranks or {});local names=P.Copy(tag and tag.names or {})
 if not access.configurationReplace then for i,v in pairs(access.tag and access.tag.ranks or {})do if v then ranks[i]=true end end;for n,v in pairs(access.tag and access.tag.names or {})do if v then names[n]=true end end end
 if not next(ranks)then ranks=P.DefaultRanks(access.roster,access.rankNames)end;ranks[0]=true
 return {ranks=ranks,names=names,rules=P.Copy(state.rules),step=1}
end

function G.HasRewards(rules)
 if next(rules.rewards)then return true end
 for _,r in pairs(rules.itemCategories or {})do if r.buy==1 then return true end end
 return false
end
function G.Summary(d)
 local names={};for n in pairs(d.names)do names[#names+1]=n end;table.sort(names)
 local ranks={};local access=ns.PointsAccess();for i in pairs(d.ranks)do if d.ranks[i]then local label=access.rankNames and access.rankNames[i];for _,r in pairs(access.roster)do if r.rank==i then label=r.rankName or label;break end end;ranks[#ranks+1]=label or "Guild Master"end end;table.sort(ranks)
 local earns,rewards={},{}
 for id,r in pairs(d.rules.wanted)do earns[#earns+1]=ns.Officers.Item(id).name..": "..r.points.." each"end
 for id,r in pairs(d.rules.rewards)do rewards[#rewards+1]=ns.Officers.Item(id).name..": "..r.cost.." each"end
 for _,r in pairs(d.rules.itemCategories or {})do if r.earn==1 then earns[#earns+1]=r.label..": "..r.points.." each"end;if r.buy==1 then rewards[#rewards+1]=r.label..": "..r.cost.." each"end end
 table.sort(earns);table.sort(rewards)
 local example="Gold: 20 gold earns "..G.Count(20*d.rules.gold,"point").."."
 local herb=d.rules.itemCategories and d.rules.itemCategories['7:9']
 if herb and herb.earn==1 then local own=d.rules.wanted[13463];example="20 Dreamfoil earns "..G.Count(20*(own and own.points or herb.points),"point").."."end
 if #rewards>0 then local id=ns.Officers.Keys(d.rules.rewards)[1];if id then example=example.." A "..ns.Officers.Item(id).name.." costs "..G.Count(d.rules.rewards[id].cost,"point").."."else example=example.." "..rewards[1].."."end else example=example.." No rewards yet: members will have nothing to claim."end
 return {"Officers: "..table.concat(ranks,", ")..(#names>0 and ("; "..table.concat(names,", "))or "")..". Guild Master and Amg Forever always have access.",
  "Donations earn "..G.Count(d.rules.gold,"point").." per gold. Other items earn "..d.rules.itemDefault.." each. "..table.concat(earns,"; "),
  #rewards>0 and ("Rewards: "..table.concat(rewards,"; "))or "No rewards yet. Members will have nothing to claim.",example,
  "Points count from now; earlier donations earn nothing. Future changes apply to future donations and requests."}
end
function G.Changes(d,s)
 local rows={}
 local function change(label,old,new,weekly)if P.Canonical(old)~=P.Canonical(new)then local function display(v)return v==nil and "none"or weekly and G.Weekly(v)or tostring(v)end;rows[#rows+1]=label..": "..display(old).." to "..display(new)end end
 change("Points per gold",s.rules.gold,d.rules.gold);change("Everything else",s.rules.itemDefault,d.rules.itemDefault)
 for _,list in ipairs({"wanted","rewards"})do
  local value=list=="wanted"and "points"or "cost";local seen={}
  for id,r in pairs(d.rules[list])do local old=s.rules[list][id];seen[id]=true;change(ns.Officers.Item(id).name,old and old[value],r[value])end
  for id,r in pairs(s.rules[list])do if not seen[id]then change(ns.Officers.Item(id).name,r[value],nil)end end
 end
 for key,r in pairs(d.rules.itemCategories or {})do local old=(s.rules.itemCategories or {})[key]or {};for _,v in ipairs({"points","cost","cap","limit","earn","buy"})do local labels={points="donation points",cost="reward cost",cap="donation limit",limit="reward limit",earn="accept donations",buy="offer rewards"};if v=="earn"or v=="buy"then change(r.label.." "..labels[v],old[v]==1 and "yes"or "no",r[v]==1 and "yes"or "no")else change(r.label.." "..labels[v],old[v],r[v],v=="cap"or v=="limit")end end end
 table.sort(rows);return rows
end
local function same(a,b)return P.Canonical(a)==P.Canonical(b)end
function G.Plan(d,access,s,turnOn,now)
 local plan={};local function add(kind,p,title)p.reason="Points settings";plan[#plan+1]={kind=kind,payload=p,title=title}end
 local oldTag=access.actionTag or access.tag
 local tag,why=P.BuildTag(d.ranks,d.names,s.start or 0);if not tag then return nil,why end
 if not oldTag or not same(d.ranks,oldTag.ranks)or not same(d.names,oldTag.names)or not access.configuration or not access.configurationReplace then add("access",{tag=tag,replace=1},"Save officers")end
 local fields={"gold","itemDefault","takeback","expiry"};local changed=false;local r={}
 for _,k in ipairs(fields)do r[k]=d.rules[k];if r[k]~=s.rules[k]then changed=true end end
 if changed then add("rules",r,"Save donation values")end
 for _,list in ipairs({"wanted","rewards"})do
  local ids={};for id in pairs(d.rules[list])do ids[#ids+1]=id end;table.sort(ids)
  for _,id in ipairs(ids)do local v=d.rules[list][id];local old=s.rules[list][id]
   local value=list=="wanted"and "points"or "cost";local cap=list=="wanted"and "cap"or "limit"
   if not old or old[value]~=v[value]or old[cap]~=v[cap]then add(list=="wanted"and "wanted"or "reward",{item=id,[value]=v[value],[cap]=v[cap]},"Save "..ns.Officers.Item(id).name)end
  end
  for id in pairs(s.rules[list])do if not d.rules[list][id]then add("remove",{list=list,item=id},"Remove "..ns.Officers.Item(id).name)end end
 end
 local keys={};for key in pairs(d.rules.itemCategories or {})do keys[#keys+1]=key end;table.sort(keys)
 for _,key in ipairs(keys)do local v=d.rules.itemCategories[key];local old=(s.rules.itemCategories or {})[key]
  if not same(v,old)then add("itemcategory",P.Copy(v),"Save "..v.label)end
 end
 if turnOn and s.start==0 then add("start",{start=now},"Turn points on")end
 return plan
end
function G.Queue(plan,turnOn)return {plan=plan,index=1,turnOn=turnOn}end
function G.Advance(job,client)
 if job.failed or job.done then return end
 local state=client.State();if not state then return end
 if job.pending then
  local found;for _,a in ipairs(state.audit)do if a.id==job.pending then found=a;break end end
  if not found then if GetServerTime()-(job.waitSince or GetServerTime())>=15 then job.failed="Still waiting for this save. Retry to check again."end;return end
  if not found.accepted then job.failed=found.reason or "The server refused these settings.";job.pending=nil;return end
  job.plan[job.index].done=true;job.pending=nil;job.index=job.index+1
 end
 local row=job.plan[job.index]
 if not row then job.done=true;return end
 if row.kind=="start"then row.payload.start=GetServerTime()end
 local ok,id=client.Emit(row.kind,row.payload)
 if not ok then job.failed=id or "Could not save. Try again.";return end
 job.pending=id;job.waitSince=GetServerTime()
end
function G.Progress(job)
 local lines={};for i,r in ipairs(job.plan)do lines[#lines+1]=(r.done and (T.SymbolText("check",nil,T.color.online).." ")or i==job.index and (job.failed and "! "or "… ")or (T.SymbolText("bullet").." "))..r.title end
 return table.concat(lines,"\n")
end

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["PointsGuide.lua"]=true end
