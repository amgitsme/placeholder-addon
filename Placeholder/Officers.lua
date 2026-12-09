-- Officers presentation model. All mutations go through PointsClient.Emit.
local _,ns=...
local O={state={view="Requests",text="",requestMode="Open",sort="name",selected={},filters={}},views={"Requests","Members","Award","Rules","Discounts","Review","Audit and access"}}
ns.Officers=O
local P=ns.Points
local S=ns.Theme.s
local function contains(s,q)return tostring(s or ""):lower():find((q or ""):lower(),1,true)~=nil end
local function sorted(t)local a={};for k in pairs(t or {})do a[#a+1]=k end;table.sort(a);return a end
O.Keys=sorted
function O.PointsEntitled()return ns.PointsAccess and ns.Sync and not not P.Access(ns.PointsAccess(),ns.Sync.me).officer end
function O.Entitled()return O.PointsEntitled()or (ns.CalendarPage and ns.CalendarPage.OfficerReview())end
function O.Admin()return ns.PointsAccess and P.IsAdmin(ns.PointsAccess(),ns.Sync.me)end
function O.Badge()
 local s=ns.PointsClient and ns.PointsClient.State()
 if s then local b=P.Badges(s);O.badge=b.openRequests+b.reviewItems end
 local points=O.PointsEntitled()and O.badge or ns.Theme.s.zero
 return tostring((points or 0)+(ns.CalendarPage and ns.CalendarPage.PendingCount()or 0))
end
function O.Stock()
 local stock,items={},{}
 if not ns.BankContext or not ns.BankClient or not ns.Sync.datasets.bank then return nil,items end
 local records=ns.BankClient.Merged(ns.Sync.Records("bank"));local ctx=ns.BankContext()
 local tabs=ns.Bank.Tabs(records,ctx);local known=false;for _,t in ipairs(tabs)do known=known or t.visible end
 for _,r in ipairs(ns.Bank.Items(records,ctx))do stock[r.itemId]=r.total;items[#items+1]=r end
 return known and stock or nil,items
end
function O.Item(id)
 local ctx=ns.BankContext and ns.BankContext();local info=ctx and ctx.itemInfo and ctx.itemInfo(id)or {}
 local get=C_Item and C_Item.GetItemInfo or GetItemInfo
 if get then local ok,n,link,q,_,_,_,_,_,_,icon=pcall(get,id);if ok then info.name=info.name or n;info.link=link;info.quality=info.quality or q;info.icon=icon or info.icon end end
 info.name=info.name or ("Item "..tostring(id));return info
end
function O.Group(access,api)
 api=api or _G
 local units={};local raid=api.IsInRaid and api.IsInRaid()
 if raid then for i=1,(api.GetNumGroupMembers and api.GetNumGroupMembers()or 0)do units[#units+1]="raid"..i end
 else units[#units+1]="player";for i=1,(api.GetNumSubgroupMembers and api.GetNumSubgroupMembers()or 0)do units[#units+1]="party"..i end end
 local selected,excluded={},{}
 for _,unit in ipairs(units)do
  local n,realm=api.UnitName(unit)
  if n then
   local match=ns.Identity.Unit(access,n,realm)
   if match then selected[match]=true else excluded[#excluded+1]=n..(realm and realm~=""and ("-"..realm)or "")end
  end
 end
 table.sort(excluded);return selected,excluded
end
O.reviewWords={
 ["item kind pending"]="Item details are loading. This donation will be valued when they arrive.",
 ["item kind unavailable"]="Item details were unavailable. This donation earned the default value. Credit adds a correction.",
 ["unconfirmed"]="No independent witness confirmed this donation. Confirm uses the rules; credit sets its total; dismiss gives no points.",
 ["ambiguous"]="The bank observations have more than one possible match. Credit adds a correction; dismiss leaves the recorded value.",
 ["gap"]="Some bank history is missing. Credit adds points to a named member; dismiss adds nothing.",
 ["unrequested withdrawal"]="An item was taken without an approved request. Leave charged keeps the debit; refund returns the stated points.",
 ["unconfirmed withdrawal"]="No other member has confirmed this withdrawal. Credit adds the points you choose; dismiss adds nothing.",
 ["start boundary uncertain"]="This donation may predate activation. Credit sets a reviewed value; dismiss adds nothing.",
}
function O.ReviewSentence(r)
 return O.reviewWords[r.kind]or ("This entry needs an officer's review: "..r.kind..". Credit adds the stated points; dismiss adds nothing.")
end
function O.AuditMembers(a,s)
 local p=a.payload;local out={}
 if p.member and p.member~=""then out[p.member]=true end
 for n in (p.members or ""):gmatch("[^,]+")do out[n]=true end
 if s and p.request and s.requests[p.request]then out[s.requests[p.request].member]=true end
 if s and p.entry then
  local review=s.reviews[p.entry];local deposit=s.deposits[p.entry]
  if review and review.member then out[review.member]=true end
  if deposit and deposit.member then out[deposit.member]=true end
 end
 return out
end
function O.AuditSentence(a,s)
 local p=a.payload;local members=O.Keys(O.AuditMembers(a,s));local member=#members>0 and table.concat(members,", ")or "the guild"
 local verb={itemcategory="updated item-kind values for",itemkind="loaded item details for",categorydiscount="updated kind discounts for",rules="updated donation values for",wanted="set an item value for",reward="set a reward cost for",discount="updated a discount for",sale="updated the guild sale for",categories="updated award categories for",remove="removed a rule for",adjust="adjusted",grant="granted an item to",refund="refunded",approve="approved a request for",deny="denied a request for",cancel="cancelled a request for",handover="recorded hand-over to",access="configured access for",start="started points for",review="reviewed an entry for",confirm="confirmed a donation for"}
 return a.author.." "..(verb[a.type]or ("changed "..a.type.." for")).." "..member..(p.amount and (" · "..ns.PointsGuide.Count(p.amount,"point").."")or p.price and (" · "..ns.PointsGuide.Count(p.price,"point").."")or "")..(a.self and " · self"or "")..(not a.accepted and (" · rejected: "..ns.PointsGuide.PlainError(a.reason or "invalid"))or "")
end
local function requestShown(r,mode)
 return mode=="Open"and r.status=="open"or mode=="Pickup"and r.status=="approved"or mode=="History"and r.status~="open"and r.status~="approved"
end

-- Member request envelopes have fixed field counts. The UI groups them by
-- member and the minute recorded on the original filing.
function O.RequestGroups(s,stock,mode,text)
 local groups,list={},{}
 local source=P.Requests(s)
 table.sort(source,function(a,b)
  if a.at~=b.at then return a.at<b.at end
  return (tonumber(a.id:match(":r(%d+)$")) or 0)<(tonumber(b.id:match(":r(%d+)$")) or 0)
 end)
 for _,r in ipairs(source)do
  if requestShown(r,mode)then
   local id=r.member..":"..math.floor(r.at/S.bankMinute)
   local group=groups[id]
   if not group then
    group={kind="order",id=id,member=r.member,at=r.at,lines={},quantity=S.zero,price=S.zero,status=r.status}
    groups[id]=group
    list[#list+1]=group
   end
   r.kind="request";r.self=r.member==ns.Sync.me
   r.available=P.Balance(s,r.member).available
   r.stock=stock and (stock[r.item]or 0)
   group.lines[#group.lines+1]=r
   group.quantity=group.quantity+r.quantity
   group.price=group.price+r.price
   group.match=group.match or contains(r.member.." "..O.Item(r.item).name,text)
  end
 end
 local rows={}
 for i=#list,1,-1 do
  local group=list[i]
  if group.match then rows[#rows+1]=#group.lines==1 and group.lines[1] or group end
 end
 return rows
end

local function summary(d,view)
 local s=d.s
 local rows={}
 local function add(title,text)
  rows[#rows+1]={kind="summary",id="summary:"..#rows,title=title,text=text}
 end
 local function actions(predicate,limit)
  local audit=P.Audit(s)
  local count=S.zero
  for i=#audit,1,-1 do
   local a=audit[i]
   if predicate(a)then
    add(O.AuditSentence(a,s),a.payload.reason)
    count=count+1;if count==limit then break end
   end
  end
  return count
 end
 if view=="Requests"then
  local earliest
  for _,r in ipairs(P.Requests(s,{status="open"}))do
   if not earliest or r.at<earliest.at then earliest=r end
  end
  add("Open requests",tostring(d.badges.openRequests))
  add("Awaiting pickup",tostring(d.pickups))
  add("Oldest waiting",earliest and (earliest.member.." · "..ns.Model.Relative(earliest.at)) or "No open requests.")
 elseif view=="Members"then
  local members=P.Balances(s,"balance",true,d.access)
  add("Top balances","")
  local count=S.zero
  for _,b in ipairs(members)do
   if b.inGuild then add(b.name,ns.PointsGuide.Count(b.balance,"point"));count=count+1;if count==S.officerTopBalances then break end end
  end
  add("Recent changes","")
  if actions(function(a)return a.accepted and (a.type=="adjust"or a.type=="refund")end,S.officerRecentChanges)==0 then add("No recent changes.","")end
 elseif view=="Award"then
  add("Reasons",table.concat(P.Categories(s),", "))
  add("Recent awards","")
  if actions(function(a)return a.accepted and a.type=="adjust"and a.payload.amount>0 end,S.officerRecentAwards)==0 then add("No awards yet.","")end
 elseif view=="Rules"then
  local rules=P.Rules(s)
  add("Per gold",ns.PointsGuide.Count(rules.gold,"point"))
  add("Everything else",ns.PointsGuide.Count(rules.itemDefault,"point").." each")
  for _,key in ipairs(sorted(rules.itemCategories))do
   local r=rules.itemCategories[key]
   add(r.label,(r.earn==1 and ("Earn "..r.points.." each")or "No donation points")..(r.buy==1 and (" · costs "..r.cost.." each")or ""))
  end
 elseif view=="Discounts"then
  local discounts,sale=P.Discounts(s,GetServerTime())
  local now=GetServerTime()
  local active=S.zero
  local function discount(title,r)
   if r.value>0 and (r.ends==0 or r.ends>now)then
    local date=ns.MemberPoints.Time(r.ends)
    add(title,(r.mode=="fixed"and ("Price "..r.value.." points")or (r.value.."% off"))..(date and (" · ends "..date)or ""))
    active=active+1
   end
  end
  if sale then discount("Guild-wide sale",sale)end
  for _,r in ipairs(discounts)do discount(O.Item(r.item).name,r)end
  for _,key in ipairs(sorted(s.rules.categoryDiscounts))do
   local r=s.rules.categoryDiscounts[key];discount(r.label,r)
  end
  if active==0 then add("No active discounts.","")end
 elseif view=="Review"then
  add("Needs a decision",ns.PointsGuide.Count(d.badges.reviewItems,"entry"))
  local counts={}
  for _,r in ipairs(P.Reviews(s))do counts[r.kind]=(counts[r.kind]or 0)+1 end
  for _,kind in ipairs(sorted(counts))do add(kind,ns.PointsGuide.Count(counts[kind],"entry"))end
 else
  add("Who has access","")
  for _,r in ipairs(d.detail)do if r.kind=="access"then add(r.name,r.why and r.why:gsub("rank index","rank"):gsub("name by action","named by an officer") or (r.officer and "Officer access" or ""))end end
  add("Last ten actions","")
  if actions(function()return true end,S.officerAuditActions)==0 then add("No officer changes yet.","")end
 end
 return rows
end

function O.Snapshot()
 local d={access=P.Copy(ns.PointsAccess()),rows={},detail={},stock=O.Stock()};d.admin=P.IsAdmin(d.access,ns.Sync.me)
 for who,meta in pairs(ns.PointsRosterMeta and ns.PointsRosterMeta()or {})do local row=d.access.roster[who];if row then row.online=meta.online;row.class=meta.class end end
 local s,why=ns.PointsClient.State();d.s=s;d.busy=not s;d.error=why
 if not s then return d end
 d.started=s.start>0;d.badges=P.Badges(s);d.pickups=#P.Requests(s,{status="approved"});d.online=ns.Theme.s.zero
 for who,r in pairs(d.access.roster)do if r.online and P.Access(d.access,who).officer then d.online=d.online+1 end end
 for i=#s.audit,1,-1 do if s.audit[i].accepted then d.last=s.audit[i];break end end
 if not d.started then return d end
 local st=O.state;local view=st.view
 if view=="Requests"then
  d.rows=O.RequestGroups(s,d.stock,st.requestMode,st.text)
 elseif view=="Members"or view=="Award"then
  for _,b in ipairs(P.Balances(s,st.sort,not not st.descending,d.access))do if b.inGuild and contains(b.name,st.text)then b.kind="member";b.id=b.name;d.rows[#d.rows+1]=b end end
 elseif view=="Rules"then
  d.rows={{id="rules",kind="rules",title="Donation and request rules",value=P.Rules(s)}, {id="categories",kind="categories",title="Award categories",categories=table.concat(P.Categories(s),",")}}
  for _,list in ipairs({"wanted","rewards"})do for _,id in ipairs(sorted(s.rules[list]))do local r=P.Copy(s.rules[list][id]);r.id=list..":"..id;r.item=id;r.kind=list;d.rows[#d.rows+1]=r end end
  for _,key in ipairs(sorted(s.rules.itemCategories or {}))do local r=P.Copy(s.rules.itemCategories[key]);r.id="itemcategory:"..key;r.kind="itemcategory";d.rows[#d.rows+1]=r end
 elseif view=="Discounts"then
  local discounts,sale=P.Discounts(s,GetServerTime());for _,r in ipairs(discounts)do r.kind="discount";r.id="discount:"..r.item;d.rows[#d.rows+1]=r end
  for _,key in ipairs(sorted(s.rules.itemCategories or {}))do local category=s.rules.itemCategories[key];if category.buy==1 then local r=P.Copy((s.rules.categoryDiscounts or {})[key]or {class=category.class,subclass=category.subclass,label=category.label,mode="percent",value=ns.Theme.s.zero,ends=ns.Theme.s.zero});r.id="categorydiscount:"..key;r.kind="categorydiscount";d.rows[#d.rows+1]=r end end
  if sale then sale.kind="sale";sale.id="sale";d.rows[#d.rows+1]=sale end
  for _,id in ipairs(sorted(s.rules.rewards))do local q=P.PriceNow(s,ns.Sync.me,id,ns.Theme.s.indexBase,GetServerTime());q.kind="quote";q.id="quote:"..id;d.rows[#d.rows+1]=q end
 elseif view=="Review"then
  for _,r in ipairs(P.Reviews(s))do r.reviewKind=r.kind;r.kind="review";d.rows[#d.rows+1]=r end
 else
  local f=st.filters;local q={type=f.type~=""and f.type or nil,authorName=f.authorName~=""and f.authorName or nil,self=f.self or nil,accepted=f.rejected and false or nil}
  -- false cannot be expressed with Lua's and/or idiom.
  if f.rejected then q.accepted=false end
  local rows=P.Audit(s,q)
  for i=#rows,1,-1 do local a=rows[i];local p=a.payload;local matched=not f.member or f.member==""or O.AuditMembers(a,s)[f.member]
   if not matched and p.members then for n in p.members:gmatch("[^,]+")do if n==f.member then matched=true end end end
   if matched and contains(O.AuditSentence(a,s).." "..(p.reason or ""),st.text)then a.kind="audit";d.rows[#d.rows+1]=a end
  end
  local list=P.AccessList(d.access,ns.DB.points and ns.DB.points.rankNames)
  for _,a in ipairs(list.members)do if a.officer then a.kind="access";a.id=a.name;d.detail[#d.detail+1]=a end end
  for _,n in ipairs(list.absent)do d.detail[#d.detail+1]={id=n,kind="access",name=n,why="Absent from roster; no access"}end
  d.detail[#d.detail+1]={id="health",kind="health",title="Guild updates",text="Updates needing attention: "..tostring(ns.Sync.counters and ns.Sync.counters.refused or ns.Theme.s.zero)..". "..(d.online>0 and "An officer is online to help with missing updates."or "Updates arrive when an officer returns.")}
 end
 if st.text~="" and (view=="Rules"or view=="Discounts"or view=="Review")then
  local filtered={}
  for _,r in ipairs(d.rows)do
   local title,meta,note=O.Describe(r,d)
   if table.concat({title or "",meta or "",note or ""}," "):lower():find(st.text:lower(),1,true)then filtered[#filtered+1]=r end
  end
  d.rows=filtered
 end
 for _,r in ipairs(d.rows)do if r.id==st.focus then d.focus=r end end
 if d.focus and d.focus.kind=="order"then
  d.order=d.focus
  for _,line in ipairs(d.order.lines)do if line.id==st.line then d.focus=line;break end end
 end
 if not d.focus then d.summary=summary(d,view)end
 if d.focus and view=="Members"then
  local balance=d.focus
  d.detail[#d.detail+1]=balance
  local statement=ns.MemberPoints.StatementRows(s,balance.name)
  for _,r in ipairs(statement)do d.detail[#d.detail+1]=r end
  if #statement==S.zero then d.detail[#d.detail+1]={kind="summary",id="noStatement",title="No points changes yet."}end
 end
 return d
end
function O.Actions(r)
 if not r then return {}end
 if r.kind=="order"then return r.status=="open"and {"Approve all","Deny order"}or {}end
 if r.kind=="request"then return r.status=="open"and {"Approve","Lower price","Deny"}or r.status=="approved"and {"Handed over","Cancel request"}or {}end
 if r.kind=="member"then return {"Adjust balance","Give item","Refund"}end
 if r.kind=="rules"then return {"Edit rules"}end
 if r.kind=="itemcategory"then return {"Edit kind"}end
 if r.kind=="categories"then return {"Edit categories"}end
 if r.kind=="wanted"or r.kind=="rewards"then return {"Edit item","Remove item"}end
 if r.kind=="discount"or r.kind=="sale"or r.kind=="categorydiscount"then return {"Edit discount","End now"}end
 if r.kind=="review"and r.reviewKind=="item kind pending"then return {}end
 if r.kind=="review"then return r.reviewKind=="unconfirmed"and {"Confirm donation","Credit","Dismiss"}or r.reviewKind=="unrequested withdrawal"and {"Leave charged","Refund withdrawal"}or {"Credit","Dismiss"}end
 return {}
end
-- Called only on current state, after explicit in-page confirmation.
function O.SendNext(d,external)
 local job=external or O.job
 if not job or job.done or d.busy then return end
 local function finish(ok,text)
  if external then
   job.done=true
   job.complete(ok,text)
  else
   O.message=text
   O.job=nil
   if ok then O.form=nil end
  end
 end
 if job.pending then
  local found
  for _,a in ipairs(d.s.audit)do if a.id==job.pending then found=a;break end end
  if not found then return end
  if not found.accepted then finish(false,"Rejected: "..ns.PointsGuide.PlainError(found.reason or "invalid settings"));return end
  job.pending=nil;job.index=job.index+1
 end
 local payload=job.payloads[job.index]
 if not payload then
  local result={approve="Request approved. Points are charged on pickup.",deny="Request denied. Held points are available again.",adjust="Member balances now include these points.",refund="Points returned to the member.",handover="Reward pickup recorded.",grant="Reward reserved for pickup.",review="Donation review saved.",confirm="Donation confirmed."}
  finish(true,"Saved. "..(result[job.type]or "Future donations and requests use these settings."))
  return
 end
 local kind=job.type or payload.type
 local ok,id=ns.PointsClient.Emit(kind,job.type and payload or payload.payload)
 if not ok then
  local message=ns.PointsGuide.PlainError(id or "Could not save. Try again.")
  if not external and O.form then
   O.form.plan=nil
   if job.type=="adjust"and job.index>ns.Theme.s.indexBase then
    local remaining={};for i=job.index,#job.payloads do for n in job.payloads[i].members:gmatch("[^,]+")do remaining[n]=true end end
    O.form.members=remaining;O.form.recipients=nil;O.form.previewRows=nil
    message=ns.PointsGuide.Count(job.index-ns.Theme.s.indexBase,"save").." completed. Retry the remaining members. "..message
   end
  end
  finish(false,message)
  return
 end
 job.pending=id
 if not external then O.message="Saving… Please wait." end
end
function O.Cancel()
 if O.job then return end
 O.form=nil;O.message=nil;O.Refresh()
end
-- A click runs a pending points rebuild, then acts on the rebuilt view.
function O.Current(d)
 local c=ns.PointsClient
 if not(c and c.Busy and c.Flush and c.Busy())then return d end
 c.Flush();return O.Snapshot()
end
function O.Confirm(d)
 d=O.Current(d)
 if not O.form or not O.form.plan or d.busy or O.job then return false end
 O.job={type=O.form.type,payloads=O.form.plan,index=ns.Theme.s.indexBase};O.SendNext(d);O.Refresh();return true
end

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["Officers.lua"]=true end
