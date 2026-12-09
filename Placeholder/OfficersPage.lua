-- Officer control room: virtual lists, in-page confirmation, no protected actions.
local _,ns=...
local CreateScrollBoxListLinearView=ns.Errors.CreateView
local CreateFrame=ns.Errors.CreateFrame
local O,P,T,W,UI=ns.Officers,ns.Points,ns.Theme,ns.Widgets,ns.UI
local S=T.s
local G=ns.PointsGuide
local label,edit=O.Label,O.Edit
function O.InsertItemLink(link)
 if O.itemField and O.itemField:HasFocus()and type(link)=="string"and link:find("item:",1,true)then O.itemField:SetText(link);return true end
 return false
end
local function field(key,labelText,value)return {kind="field",id=key,key=key,label=labelText,value=value}end
local function fields(form,items)
 form.fields=items;form.values={};for _,f in ipairs(items)do form.values[f.key]=f.value or ""end
end
function O.Begin(action,r,d)
 d=O.Current(d)
 if d.busy or O.job or not O.Entitled()or not ns.PointsClient.State()then return end
 O.message=nil;local f={action=action,target=r,fields={},values={}};O.form=f
 local p={};local fs={};local function add(k,l,v)fs[#fs+1]=field(k,l,v)end
 local s=d.s;local old=r or {}
 if action=="Approve all"or action=="Deny order"then
  f.type=action=="Approve all"and "approve"or "deny"
  f.group=r.lines
 elseif action=="Award points"or action=="Adjust balance"then
  f.type="adjust";f.members=action=="Award points"and P.Copy(O.state.selected)or {[r.name]=true}
  add("amount","Points per member",S.zero);add("category","Award category",P.Categories(s)[S.indexBase])
 elseif action=="Approve"or action=="Lower price"then f.type="approve";p.request=r.id;add("price","New total (filed "..r.price..")",r.price)
 elseif action=="Deny"then f.type="deny";p.request=r.id
 elseif action=="Cancel request"then f.type="cancel";p.request=r.id
 elseif action=="Handed over"then f.type="handover";p.request=r.id;add("quantity","Quantity handed over",r.quantity-r.fulfilled)
 elseif action=="Give item"then f.type="grant";p.member=r.name;add("item","Item link or item ID","");add("quantity","Quantity",S.indexBase);add("price","Total price",S.zero)
 elseif action=="Refund"then f.type="refund";p.member=r.name;add("amount","Points to refund",S.zero)
 elseif action=="Edit rules"then
  f.type="rules";for _,v in ipairs({{"gold","Points per gold"},{"itemDefault","Everything else"},{"takeback","Take-back window"},{"expiry","Requests expire after"}})do add(v[1],v[2],s.rules[v[1]])end
 elseif action=="Edit categories"then f.type="categories";add("categories","Reasons · separate with commas",old.categories)
 elseif action=="Add wanted"or action=="Add reward"or action=="Edit item"then
  local wanted=action=="Add wanted"or old.kind=="wanted";f.type=wanted and "wanted"or "reward"
  add("item","Item name, link or ID",old.item or "")
  if wanted then add("points","Points each",old.points or S.zero);add("cap","Weekly cap",old.cap or S.zero)
  else add("cost","Cost each",old.cost or S.zero);add("limit","Weekly limit",old.limit or S.zero)end
 elseif action=="Add kind"or action=="Edit kind"then
  f.type="itemcategory";local v=old.class and old or P.KindSuggestions[S.indexBase]
  p.class=v.class;p.subclass=v.subclass;p.label=v.label
  add("earn","Earn donation points",v.earn or S.indexBase);add("points","Points each",v.points or S.indexBase);add("cap","Weekly donation cap",v.cap or S.zero)
  add("buy","Offer as a reward",v.buy or S.zero);add("cost","Cost each",v.cost or S.guideRewardCost);add("limit","Weekly reward limit",v.limit or S.zero)
 elseif action=="Remove item"then f.type="remove";p.list=old.kind;p.item=old.item
 elseif action=="Add discount"or action=="Add kind discount"or action=="Add sale"or action=="Edit discount"then
  local sale=action=="Add sale"or old.kind=="sale";local category=action=="Add kind discount"or old.kind=="categorydiscount";f.type=category and "categorydiscount"or sale and "sale"or "discount"
  if category then local v=old.class and old or P.KindSuggestions[S.indexBase];p.class=v.class;p.subclass=v.subclass;p.label=v.label;add("mode","Discount type",v.mode or "percent")end
  if not sale and not category then add("item","Item link or ID",old.item or "");add("mode","Discount type",old.mode or "percent")end
  add("value","Discount",old.value or S.zero);add("ends",sale and "Ends after"or "Ends after (optional)",old.ends or S.zero)
 elseif action=="End now"then
  if old.kind=="categorydiscount"then f.type="categorydiscount";p.class=old.class;p.subclass=old.subclass;p.label=old.label;p.mode="percent";p.value=S.zero;p.ends=GetServerTime()
  elseif old.kind=="sale"then f.type="sale";p.value=S.zero;p.ends=GetServerTime()else f.type="remove";p.list="discounts";p.item=old.item end
 elseif action=="Confirm donation"then f.type="confirm";p.entry=r.entry
 elseif action=="Credit"or action=="Dismiss"or action=="Leave charged"or action=="Refund withdrawal"then
  f.type="review";p.entry=r.id
  if action=="Dismiss"or action=="Leave charged"then p.amount=S.zero;p.member=""
  else add("member","Recipient",r.member or "");add("amount",action=="Refund withdrawal"and "Points to return"or "Stated points credit",S.zero)end
 elseif action=="Audit filters"then
  f.type="filters";add("type","Change type",O.state.filters.type or "");add("authorName","Officer name",O.state.filters.authorName or "");add("member","Member name",O.state.filters.member or "");add("self","Self only",O.state.filters.self and "yes"or "");add("rejected","Rejected only",O.state.filters.rejected and "yes"or "")
 end
 if f.type=="itemcategory"or f.type=="categorydiscount"then
  f.categoryChoice=old.class and nil or S.indexBase
 end
 if not f.type then O.form=nil;return end
 f.fixed=p
 if f.type~="filters"then add("reason","Reason (members see this)","")end
 fields(f,fs);for _,row in ipairs(fs)do if row.key~="reason"then row.saved=old[row.key]or (f.type=="rules"and s.rules[row.key]or nil)end end;if action=="Approve"or action=="Approve all"then f.values.reason="Approved";f.confirming=true end;O.Refresh()
end
local numeric={earn=true,buy=true,amount=true,price=true,quantity=true,item=true,gold=true,itemDefault=true,takeback=true,expiry=true,points=true,cap=true,cost=true,limit=true,value=true,ends=true}
function O.Payload(f)
 local p=P.Copy(f.fixed)
 for k,v in pairs(f.values)do if k=="item"then p[k]=tonumber(tostring(v):match("item:(%d+)")or v)elseif k=="ends"then local duration=G.ParseDuration(v);p[k]=tonumber(v)or (duration and GetServerTime()+duration)elseif k=="takeback"or k=="expiry"then p[k]=tonumber(v)or G.ParseDuration(v)elseif numeric[k]then p[k]=tonumber(v)else p[k]=v end end
 return p
end
function O.Preview(d,quiet)
 local f=O.form;if not f or d.busy or O.job then return false end
 if f.type=="filters"then
  O.state.filters={type=f.values.type,authorName=f.values.authorName,member=f.values.member,self=f.values.self=="yes",rejected=f.values.rejected=="yes"};O.form=nil;O.message="Audit filters updated.";O.Refresh();return true
 end
 local p=O.Payload(f);local plan,recipients
 if not p.reason or #p.reason>P.REASON_MAX or not p.reason:find("%S")then
  if not O.previewing then
   O.message=#(p.reason or "")>P.REASON_MAX and G.LengthHint(p.reason,P.REASON_MAX)or "Add a short reason first."
   UI.built.officers.formList:RevealField("reason")
  end
  O.UpdateForm(UI.built.officers);return false
 end
 for key,maximum in pairs(G.EditorLimits)do
  if key~="reason"and p[key]and #p[key]>maximum then O.message=G.LengthHint(p[key],maximum);O.UpdateForm(UI.built.officers);return false end
 end

 if f.group then
  plan={}
  for _,r in ipairs(f.group)do
   local current=d.s.requests[r.id]
   if current and current.status=="open"then
    local step={request=r.id,reason=p.reason}
    if f.type=="approve"then step.price=current.price end
    plan[#plan+1]=step
   end
  end
  if #plan==0 then O.message="There are no open requests in this order.";O.UpdateForm(UI.built.officers);return false end
 elseif f.type=="adjust"then
  plan,recipients=P.AwardPlan(d.access,ns.Sync.me,f.members,p.amount,p.category,p.reason,GetServerTime(),GetGuildInfo("player"))
  if not plan then O.message=G.PlainError(recipients);O.UpdateForm(UI.built.officers);return false end
  local allowed=false;for _,category in ipairs(P.Categories(d.s))do if category==p.category then allowed=true end end
  if not allowed then O.message="Choose a shared category.";O.UpdateForm(UI.built.officers);return false end
 else
  if f.type=="grant"then local q,why=P.PriceNow(d.s,p.member,p.item,p.quantity,GetServerTime());if not q then O.message=G.PlainError(why);O.UpdateForm(UI.built.officers);return false end;f.quote=q end
  if f.type=="approve"and (not p.price or p.price>f.target.price)then O.message="The approved total cannot exceed the filed price.";O.UpdateForm(UI.built.officers);return false end
  local a={author=ns.Sync.me,seq=S.indexBase,at=GetServerTime(),type=f.type,payload=P.Copy(p)}
  if f.type=="approve"then local r=f.target;a.payload.member=r.member;a.payload.item=r.item;a.payload.quantity=r.quantity;a.payload.filed=r.at;a.payload.expires=r.expires;a.payload.normal=r.normal end
  if not P.Encode(a)then O.message="Check the values and required reason. Nothing was saved.";O.UpdateForm(UI.built.officers);return false end
  plan={p}
 end
 if f.type=="grant"and p.price>f.quote.normal then O.message="The total cannot exceed normal item cost.";O.UpdateForm(UI.built.officers);return false end
 if f.type=="handover"and p.quantity>f.target.quantity-f.target.fulfilled then O.message="Quantity exceeds the remaining pickup.";O.UpdateForm(UI.built.officers);return false end
 f.plan=plan;f.recipients=recipients;O.message=nil
 f.previewRows={}
 if f.type=="rules"or f.type=="wanted"or f.type=="reward"or f.type=="categories"or f.type=="discount"or f.type=="sale"then
  for _,fieldRow in ipairs(f.fields)do if fieldRow.key~="reason"then f.previewRows[#f.previewRows+1]={kind="summary",id="change:"..fieldRow.key,title=fieldRow.label,text="New: "..((fieldRow.key=="cap"or fieldRow.key=="limit")and G.Weekly(p[fieldRow.key])or (fieldRow.key=="takeback"or fieldRow.key=="expiry")and G.Duration(p[fieldRow.key])or fieldRow.key=="ends"and G.EndTime(p[fieldRow.key])or tostring(p[fieldRow.key]))..". Applies from now on, never to past entries."}end end
  if f.type=="discount"or f.type=="sale"then
   local rules=P.Copy(d.s.rules);if f.type=="discount"then rules.discounts[p.item]={mode=p.mode,value=p.value,ends=p.ends}else rules.sale={value=p.value,ends=p.ends}end
   for _,item in ipairs(O.Keys(rules.rewards))do local q=P.Price(rules,item,S.indexBase,GetServerTime());q.kind="quote";q.id="preview:"..item;f.previewRows[#f.previewRows+1]=q end
  end
 end
 if recipients then
  for _,n in ipairs(recipients)do local b=P.Balance(d.s,n);f.previewRows[#f.previewRows+1]={kind="recipient",id=n,name=n,amount=p.amount,before=b.balance,after=b.balance+p.amount,available=b.available+p.amount}end
 end
 if not quiet then O.Refresh()end;return true
end
function O.UpdateForm(host)
 if not host or not O.form then return end
 if O.form.type~="filters"and not O.previewing and O.form.liveValues~=P.Canonical(O.form.values)then O.form.liveValues=P.Canonical(O.form.values);O.message=nil;O.previewing=true;O.Preview(UI.Held(host,"snapshot"),true);O.previewing=nil end
 local f=O.form;if not f then return end;local reason=f.values.reason or "";local limit=#reason<=P.REASON_MAX;local s=UI.Held(host,"snapshot") and UI.Held(host,"snapshot").s
 local text=f.type=="filters"and "Apply filters."or ""
 if f.plan then
  if f.recipients then text=(f.members[ns.Sync.me]and "SELF included · "or "").."Preview · "..G.Count(#f.recipients,"member").." × "..f.values.amount.." = "..G.Count(#f.recipients*(tonumber(f.values.amount)or S.zero),"point").."; "..G.Count(#f.plan,"save")..". Recipients below."
  else
   local p=f.plan[S.indexBase];local n=p.member or (f.target and f.target.member);local self=n==ns.Sync.me
   text=(self and "SELF · "or "")..f.action..(n and (" · "..n)or "")
   if n and s then
    local b=P.Balance(s,n);local delta=S.zero;local held=b.held;local r=f.target
    if f.type=="refund"then delta=p.amount
    elseif f.type=="review"then delta=p.amount;if r and r.reviewKind=="unconfirmed"then delta=p.amount-(s.values[r.entry]or S.zero)end
    elseif f.type=="confirm"then local deposit=s.deposits[p.entry];delta=deposit and not deposit.confirmed and deposit.remainingPoints or S.zero
    elseif f.type=="handover"then delta=-(math.floor(r.price*(r.fulfilled+p.quantity)/r.quantity)-math.floor(r.price*r.fulfilled/r.quantity));held=held+delta
    elseif f.type=="approve"then held=held+p.price-r.price
    elseif f.type=="grant"then held=held+p.price
    elseif f.type=="deny"or f.type=="cancel"then held=held-r.held end
    text=text.." · points "..(p.amount or p.price or -delta).." · balance "..b.balance.." to "..(b.balance+delta).." · held "..held
    if f.type=="approve"or f.type=="grant"then text=text.."; charged on pickup."end
   end
   if f.type=="rules"or f.type=="wanted"or f.type=="reward"or f.type=="categories"or f.type=="discount"or f.type=="sale"or f.type=="remove"then text=text..". Applies from now on; past entries keep their values."end
  end
 elseif f.type~="filters"then text=text..(text~=""and ". "or "").."Enter the values, then save."end
 local hints={}
 for _,key in ipairs({"reason","category","categories","mode","member"})do
  if f.type~="filters"and f.values[key]~=nil then local hint=G.LengthHint(f.values[key],G.EditorLimits[key]);if hint~=""then hints[#hints+S.indexBase]=hint end end
 end
 if #hints>S.zero then text=text..(text~=""and "\n"or "")..table.concat(hints,"\n")end
 if not limit then text=G.LengthHint(reason,P.REASON_MAX)end
 if O.message then text=O.message;for _,hint in ipairs(hints)do if not text:find(hint,S.indexBase,true)then text=text.."\n"..hint end end end
 W.SetResult(host.preview,text)
 host.prepare.disabled=not limit or UI.Held(host,"snapshot").busy or O.job~=nil;host.confirm.disabled=not limit or not f.plan or UI.Held(host,"snapshot").busy or O.job~=nil
 host.prepare:SetAlpha(host.prepare.disabled and S.faint or S.full);host.prepare:SetShown(not host.prepare.disabled);host.confirm:SetAlpha(host.confirm.disabled and S.faint or S.full)
 host.confirm:Hide();host.prepare.label:SetText(O.job and "Saving…"or f.confirming and ("Confirm: "..f.action)or f.type=="filters"and "Apply filters"or f.action=="Approve"and "Approve"or "Save changes")
end
local function button(parent,text,fn,width)
 local b=W.Button(parent,text,function(self)if self.disabled or W.Blocked()then return end;fn()end);b:SetWidth(width or S.officerActionW);return b
end
local auditLabels={adjust="Balance",approve="Approval",cancel="Cancellation",categorydiscount="Kind discount",categories="Award reasons",confirm="Donation",deny="Denial",discount="Item discount",grant="Item given",handover="Pickup",access="Access",itemcategory="Kind rules",itemkind="Item details",refund="Refund",remove="Rule removed",review="Review",reward="Item price",rules="Guild rules",sale="Guild sale",start="Points started",wanted="Donation value"}
local tableHeaders={
 Requests={"Member","Request","Qty","Points"},
 Members={"Member","Balance","Held","Available"},
 Award={"Member","Balance","Held","Available"},
 Rules={"Rule","Type","Earn","Cost"},
 Discounts={"Discount","Type","Value","Ends"},
 Review={"Member","Needs review","State",""},
 ["Audit and access"]={"Officer","Change","State","Date"},
}
local function listRow(row,r,d)
 local view=O.state.view
 local values,names
 local title,meta,note=O.Describe(r,d)
 local function number(n)return n~=nil and string.format("%.0f",n) or "—"end
 if view=="Requests"then
  values={r.member,r.kind=="order"and G.Count(#r.lines,"line") or O.Item(r.item).name,number(r.quantity),number(r.price)}
  names={true,true}
 elseif view=="Members"or view=="Award"then
  values={r.name,number(r.balance),number(r.held),number(r.available)}
  names={true}
 elseif view=="Rules"then
  local earn=r.kind=="rules"and r.value.gold or r.kind=="itemcategory"and r.earn==1 and r.points or r.kind=="wanted"and r.points or nil
  local cost=r.kind=="itemcategory"and r.buy==1 and r.cost or r.kind=="rewards"and r.cost or nil
  local types={rules="Guild",categories="Awards",itemcategory="Kind",wanted="Donation",rewards="Item price"}
  values={title,types[r.kind]or "",number(earn),number(cost)}
  names={true}
 elseif view=="Discounts"then
  values={title,r.kind=="quote"and "Current price" or r.mode=="fixed"and "Fixed price" or "Percent",number(r.value or r.price),r.ends and ns.MemberPoints.Time(r.ends)or ""}
  names={true}
 elseif view=="Review"then
  values={r.member or "—",r.reviewKind,"Open",""};names={true,true}
 else
  values={r.authorName,auditLabels[r.type] or "Change",r.accepted and "Saved" or "Rejected",ns.MemberPoints.Time(r.at)or ""};names={true}
 end
 return values,table.concat({title or "",meta or "",note or ""},"\n"),names,function()
  if not row.focus then row.focus=W.FocusRing(row)end
  row.title=row.cells[1]
  row.focus:SetShown(O.state.focus==r.id or not not O.state.selected[r.name])
  row:SetScript("OnClick",function()
   if W.Blocked()or O.job or not O.Entitled()then return end
   if view=="Award"then
    if O.state.selected[r.name]then O.state.selected[r.name]=nil else O.state.selected[r.name]=true end
   else
    if O.state.focus==r.id then O.state.focus=nil else O.state.focus=r.id end
    O.state.line=nil
   end
   O.form=nil;O.message=nil;O.Refresh()
  end)
 end
end

local allViews={}
for i,name in ipairs(O.views)do allViews[i]=name end
allViews[#allViews+1]="Events"

function O.Build(host)
 host.redraws=S.zero
 host.status=W.StatusLine(host,S.contentW);host.statusText=host.status.message
 host.status.icon:Hide()
 host.statusText:ClearAllPoints();host.statusText:SetPoint("LEFT",S.rowPad,S.zero)
 host.views=W.Segmented(host,allViews,function()return O.state.view end,function(choice)
  if O.job then return end
  if ns.CalendarPage then ns.CalendarPage.CloseOfficer(host)end
  O.state.view=choice;O.state.focus=nil;O.state.line=nil;O.state.text="";O.form=nil;O.message=nil
  host.filter:SetText("");O.Refresh()
 end,S.officerNavW)
 host.navigation=host.views.buttons
 if ns.CalendarPage then ns.CalendarPage.OfficerBuild(host)end
 host.filterLabel=W.Label(host,"Filter","small")
 host.filter=edit(host,S.officerLeft-S.pad);host.filter.fieldLabel=host.filterLabel
 host.filter.hint=W.Hint(host.filter,"Find a member or item…")
 host.filter:SetPoint("TOPLEFT",S.zero,S.officerControlsY)
 host.filter:SetScript("OnTextChanged",function(self)O.state.text=self:GetText();O.Refresh()end)
 host.left=W.Table(host,"Requests",{"Member","Request","Qty","Points"},S.officersTableWeights,listRow)
 host.right=CreateFrame("Frame",nil,host);host.right:SetSize(S.officerRight,S.officerBodyH);W.PopupSurface(host.right,"raised")
 host.detailTitle=W.PanelHeading(host.right,"Overview")
 host.detail=W.WholeList(host.right,function(owner)return O.Row(owner,S.officerRight)end,function(row,r,d)
  local h=O.Bind(row,r,d)
  if d.order and r.kind=="request"then
   row:SetScript("OnClick",function()
    if O.job then return end
    O.state.line=r.id;O.Refresh()
   end)
  end
  return h
 end,W.RowIdentity)
 host.detail.endGap=S.rowGap
 host.formList=O.FormList(host.right)
 host.formExtras=W.WholeList(host.right,function(owner)return O.Row(owner,S.officerRight)end,O.Bind,W.RowIdentity)
 host.formExtras.endGap=S.rowGap
 host.preview=W.ResultLine(host.right,true)
 host.orderBack=button(host.right,"Back to order",function()O.state.line=nil;O.Refresh()end)
 host.orderBack:SetPoint("TOPRIGHT",-S.rowPad,-S.rowPad)
 host.prepare=W.Button(host.right,"Save changes",function()
  if host.prepare.disabled then return end
  if not O.form then
   local r=UI.Held(host,"snapshot").focus
   if O.state.view=="Award"then O.Begin("Award points",nil,UI.Held(host,"snapshot"))
   elseif r and O.Actions(r)[S.indexBase]then O.Begin(O.Actions(r)[S.indexBase],r,UI.Held(host,"snapshot"))
   elseif O.state.view=="Audit and access"and O.Admin()then ns.PointsSettings.Open(host.setupHost)
   elseif O.state.view=="Rules"and O.Admin()then ns.PointsSettings.Open(host.setupHost);host.setupHost.pointsBox.choices.step=S.officerSecond;ns.PointsSettings.Draw(host.setupHost.pointsBox)
   elseif O.state.view=="Discounts"then O.Begin("Add discount",nil,UI.Held(host,"snapshot"))
   elseif r then local choices=O.Actions(r);if choices[S.indexBase]then O.Begin(choices[S.indexBase],r,UI.Held(host,"snapshot"))end end
   return
  end
  local d=O.Current(UI.Held(host,"snapshot"))
  if not O.Preview(d,true)or not O.form then return end
  if O.form.confirming then O.Confirm(d)else O.form.confirming=true;O.UpdateForm(host)end
 end,true);host.prepare:SetWidth(S.pointsPrimaryW);host.prepare:SetPoint("BOTTOMRIGHT",-S.pad,S.pad)
 host.confirm=button(host.right,"Confirm",function()if O.form and O.form.plan then O.Confirm(UI.Held(host,"snapshot"))end end);host.confirm:Hide()
 host.cancel=button(host.right,"Back",O.Cancel,S.bankSmallControl);host.cancel:SetPoint("BOTTOMLEFT",S.pad,S.pad)
 host.actions={};host.controls={}
 host.intro=CreateFrame("Frame",nil,host);
 host.intro.title=W.PanelHeading(host.intro,"Donation points")
 host.intro.steps={}
 local previous=host.intro.title
 for i,step in ipairs({{"Donate","Support the guild bank."},{"Earn points","Build your reward balance."},{"Claim raid consumables","Officers approve and confirm pickup."}})do
  local f=CreateFrame("Frame",nil,host.intro);f:SetWidth(S.homeStepW);f:SetPoint("TOP",host.intro,"TOP",(i-S.officerSecond)*S.homeStepW,-S.introTop)
  f.number=W.Label(f,tostring(i),"title");f.number:SetPoint("TOP");T.OnChange(f,function()f.number:SetTextColor(unpack(T.accent[2]))end)
  f.title=label(f,step[1],"body");f.title:SetWidth(S.homeStepW-S.pad);f.title:SetJustifyH("CENTER");f.title:SetPoint("TOP",f.number,"BOTTOM",S.zero,-S.rowGap)
  f.copy=label(f,step[2],"small");f.copy:SetWidth(S.homeStepW-S.pad);f.copy:SetJustifyH("CENTER");f.copy:SetPoint("TOP",f.title,"BOTTOM",S.zero,-S.lineGap)
  f:SetHeight(T.RowHeight({f.number:GetStringHeight(),f.title:GetStringHeight(),f.copy:GetStringHeight()}))
  if i<S.officerThird then f.arrow=W.Symbol(host.intro,"chevron",S.badge);f.arrow:SetPoint("CENTER",f,"RIGHT",S.zero,S.zero)end
  host.intro.steps[i]=f
 end
 host.intro.copy=label(host.intro,"Amg Forever or the Guild Master can turn it on.\nPoints count from that moment; earlier donations earn nothing.","small")
 host.intro.copy:SetWidth(S.contentW-S.inset-S.inset);host.intro.copy:SetJustifyH("CENTER");host.intro.copy:SetPoint("TOP",host.intro.steps[S.officerSecond],"BOTTOM",S.zero,-S.section)
 host.setup=W.Button(host.intro,"Set up points",function()if not W.Blocked()and O.Admin()and not UI.Held(host,"snapshot").busy then host.setupHost.pointsSetup:GetScript("OnClick")(host.setupHost.pointsSetup)end end,true)
 host.setup:SetPoint("BOTTOMRIGHT",-S.pad,S.pad)
 host.waiting=label(host.intro,"Waiting for setup","small");host.waiting:SetPoint("BOTTOMRIGHT",-S.pad,S.pad);host.waiting.disabled=true;host.waiting:SetAlpha(S.faint)
 host.intro.ask=label(host.intro,"Ask Amg Forever or the Guild Master to set up points.","small");host.intro.ask:SetWidth(S.contentW-S.inset-S.inset);host.intro.ask:SetJustifyH("CENTER");host.intro.ask:SetPoint("TOP",host.intro.copy,"BOTTOM",S.zero,-S.rowGap)
 host.setupHost=CreateFrame("Frame",nil,host);host.setupHost:SetAllPoints();ns.PointsSettings.Build(host.setupHost);host.setupHost.pointsSetup:Hide()
 host.access=button(host.right,"Points settings",function()if O.Admin()and not UI.Held(host,"snapshot").busy then host.setupHost.pointsSetup:GetScript("OnClick")(host.setupHost.pointsSetup)end end);host.access:SetPoint("BOTTOMLEFT",S.pad,S.pad+S.buttonH+S.rowGap)
 host:SetScript("OnHide",function()O.itemField=nil end)
end
local function control(host,index,text,fn)
 local b=host.controls[index]
 if not b then b=button(host,"",function()if b.run then b.run()end end,S.officerActionW);host.controls[index]=b end
 b.run=fn;b.label:SetText(text);b:SetWidth(S.officerActionW);b:ClearAllPoints();b:SetPoint("TOPLEFT",S.officerLeft+S.pad+(index-S.indexBase)*(S.officerActionW+S.rowGap),S.officerControlsY);b:Show();return b
end
local function officerViews(started)
 local views={}
 local points=O.PointsEntitled()
 local cal=ns.CalendarPage
 local review=cal and cal.OfficerReview()
 local access=cal and cal.CalendarAccess()
 for _,name in ipairs(allViews)do
  if name=="Events"and review or name=="Rules"and access or name~="Events"and points and (started or name=="Requests")then
   views[#views+1]=name
  end
 end
 return views
end
local function placeViews(host,views)
 local chosen={}
 local total=S.zero
 for _,name in ipairs(views)do
  local b=host.navigation[name]
  chosen[name]=b.label:GetStringWidth()+S.pad
  total=total+chosen[name]
 end
 for name,b in pairs(host.navigation)do b:SetShown(chosen[name]~=nil)end
 local extra=(host.views:GetWidth()-total-S.segmentGap*(#views-1))/math.max(1,#views)
 local x=S.zero
 for _,name in ipairs(views)do
  local width=chosen[name]+extra
  ns.Layout.Place(host.navigation[name],host.views,x,0,width,S.buttonH)
  x=x+width+S.segmentGap
 end
end
function O.Render(host)
 if not host:IsVisible()or W.Blocked()or not O.Entitled()then return end
 host.redraws=host.redraws+1
 local d=O.Snapshot();host.snapshot=d
 local view=O.state.view
 local cal=ns.CalendarPage
 local calendar=host.calendarSurface
 local views=officerViews(d.started);host.currentViews=views
 local allowed=false
 for _,name in ipairs(views)do if name==view then allowed=true;break end end
 if not allowed and (view=="Events"or not O.PointsEntitled())then
  view=views[1]or "Requests";O.state.view=view
  if cal then cal.CloseOfficer(host)end
  d=O.Snapshot();host.snapshot=d
 end
 local calendarMode=cal and (view=="Events"and "Events"or view=="Rules"and cal.CalendarAccess()and
  (calendar.showRights or not O.PointsEntitled()or not d.started)and "Rules")
 host.calendarMode=calendarMode
 if calendar then calendar:SetShown(not not calendarMode)end
 if calendarMode then
  host.statusText:SetText(calendarMode=="Events"and G.Count(cal.PendingCount(),"pending event")or "Guild calendar rules")
  host.views:Show();host.views:Refresh()
  for _,f in ipairs({host.intro,host.filter,host.filterLabel,host.left.panel,host.right})do f:Hide()end
  for _,b in ipairs(host.controls)do b:Hide()end
  return
 end
 if not d.busy and not W.FocusedField(host.formList)then O.SendNext(d)end
 W.SetPopupRaised(host.right,O.form~=nil)
 for _,b in ipairs(host.actions)do b:Hide()end;for _,b in ipairs(host.controls)do b:Hide()end
 host.views:SetShown(d.started or #views>1);host.views:Refresh()
 host.intro:SetShown(not d.busy and not d.started);host.intro.ask:SetShown(not d.admin);host.waiting:SetShown(not d.busy and not d.started and not d.admin);host.setup:SetShown(not d.busy and not d.started and d.admin);ns.PointsSettings.Refresh(host.setupHost);host.setupHost.pointsSetup:Hide()

 host.filterLabel:SetShown(not not d.started);host.filter:SetShown(not not d.started);host.left.panel:SetShown(not not d.started);host.right:SetShown(not not d.started)
 local restored=ns.DB and ns.DB.points and ns.DB.points.restoredAt
 local restoredText=restored and ("Points records were restored from a backup made "..tostring(restored)..".")

 if d.busy then
  host.statusText:SetText(ns.GuildLoading and "Loading guild…"or "Saving… Waiting for guild updates.");host.prepare:Hide();host.confirm:Hide()
  host.left.panel:Show();host.right:Show();host.left:EnableMouse(false);host.prepare.disabled=true;host.confirm.disabled=true;host.prepare:SetAlpha(S.faint);host.confirm:SetAlpha(S.faint);W.SetResult(host.preview,"Saving… Please wait. "..(O.message or ""))
  return
 end
 host.left:EnableMouse(true)
 if not d.started then host.statusText:SetText(O.message or restoredText or "Points are not started yet · ready when your guild is");return end
 host.statusText:SetText(restoredText or "Points active · "..G.Count(d.badges.openRequests,"request").." · "..d.pickups.." awaiting pickup · "..G.Count(d.badges.reviewItems,"review").." · "..G.Count(d.online,"officer").." online")
 O.badge=d.badges.openRequests+d.badges.reviewItems
 for i,p in ipairs(UI.ordered)do if p.id=="officers"and UI.railEntries and UI.railEntries[i]and UI.railEntries[i].badge then UI.RailBadge(UI.railEntries[i],O.Badge())end end
 if view=="Requests"then
  local states={Open="Open requests",Pickup="Awaiting pickup",History="Request history"}
  control(host,1,states[O.state.requestMode],function()
   local nextMode={Open="Pickup",Pickup="History",History="Open"}
   O.state.requestMode=nextMode[O.state.requestMode];O.state.focus=nil;O.state.line=nil;O.form=nil;O.Refresh()
  end)
 elseif view=="Members"then
  control(host,1,"Sort: "..O.state.sort,function()local options={"name","balance","held","available","earned","spent"};for i,v in ipairs(options)do if v==O.state.sort then O.state.sort=options[i%#options+S.indexBase];break end end;O.Refresh()end)
  control(host,S.officerSecond,O.state.descending and "Order: high"or "Order: low",function()O.state.descending=not O.state.descending;O.Refresh()end)
 elseif view=="Award"then
  control(host,1,"Pick group",function()if O.job then return end;local selected,excluded=O.Group(d.access);O.state.selected=selected;O.excluded=excluded;O.message=#excluded>S.zero and (G.Count(#excluded,"group member")..(#excluded==1 and " is"or " are").." outside the guild; listed here.")or "Guild group members selected.";O.form=nil;O.Refresh()end)
  control(host,S.officerSecond,"Award points",function()O.Begin("Award points",nil,d)end)
  control(host,S.officerThird,"Clear picks",function()if not O.job then O.state.selected={};O.form=nil;O.Refresh()end end)
 elseif view=="Rules"then control(host,1,"Add wanted",function()O.Begin("Add wanted",nil,d)end);control(host,S.officerSecond,"Add reward",function()O.Begin("Add reward",nil,d)end);control(host,S.officerThird,"Add kind",function()O.Begin("Add kind",nil,d)end);if cal and cal.CalendarAccess()then control(host,S.officerThird+S.indexBase,"Calendar access",function()cal.OpenRules(host)end)end
 elseif view=="Discounts"then control(host,1,"Add discount",function()O.Begin("Add discount",nil,d)end);control(host,S.officerSecond,"Add sale",function()O.Begin("Add sale",nil,d)end);control(host,S.officerThird,"Add kind",function()O.Begin("Add kind discount",nil,d)end)
 elseif view=="Audit and access"then control(host,1,"Audit filters",function()O.Begin("Audit filters",nil,d)end);control(host,S.officerSecond,"Clear filters",function()O.state.filters={};host.filter:SetText("");O.form=nil;O.Refresh()end)
 end
 for i,name in ipairs(tableHeaders[view])do host.left.columns[i]=name end
 host.left.heading:SetText(view)
 host.left:RefreshTable(d.rows,d,view..O.state.requestMode,"No entries in this view.")
 local editing=O.form~=nil
 local emptySelection=not d.focus and not(view=="Award"and next(O.state.selected))
 host.detailTitle:SetText(editing and O.form.action or d.order and "Request order" or emptySelection and "At a glance" or view=="Members"and "Member statement"or "Details")
 host.orderBack:SetShown(not editing and d.order~=nil and d.focus~=d.order)
 host.detail:SetShown(not editing);host.formList:SetShown(editing);host.formExtras:Hide()
 host.prepare:Show();host.confirm:Hide();host.cancel:SetShown(editing)
 host.access:Hide();W.SetResult(host.preview,O.message or "")
 if not editing then
  local first=view~="Award" and O.Actions(d.focus)[S.indexBase]
  local useful=first or view=="Award"and next(O.state.selected)and "Award points"or view=="Discounts"and "Add discount"or (view=="Rules"or view=="Audit and access")and d.admin and "Points settings"
  host.prepare.label:SetText(useful or "Choose an entry");host.prepare:SetShown(not O.job and not not useful)
  host.prepare.disabled=O.job~=nil;host.prepare:SetAlpha(host.prepare.disabled and S.faint or S.full)
 end
 if editing then
  local rows={};local f=O.form
  if f.type=="itemcategory"or f.type=="categorydiscount"then
   rows[#rows+1]={kind="summary",id="summary",title="Kind: "..f.fixed.label.." (change)"}
  end
  for _,fieldRow in ipairs(f.fields)do rows[#rows+1]=fieldRow end
  local fieldCount=#rows
  if f.type=="grant"then
   local p=O.Payload(f);if p.item and p.quantity then
    local q=P.PriceNow(d.s,p.member,p.item,p.quantity,GetServerTime())
    if q then for _,choice in ipairs({{label="Normal",price=q.normal},{label="Discounted",price=q.price},{label="Free",price=S.zero}})do rows[#rows+1]={kind="pricePick",id=choice.label,title=choice.label.." · "..ns.PointsGuide.Count(choice.price,"point").."",price=choice.price}end end
   end
  end
  for _,r in ipairs(f.previewRows or {})do rows[#rows+1]=r end
  if f.values.item~=nil then
   local _,stock=O.Stock();local query=tostring(f.values.item);local numericItem=tonumber(query:match("item:(%d+)")or query)
   for _,item in ipairs(stock)do if query==""or numericItem==item.itemId or (item.name or O.Item(item.itemId).name):lower():find(query:lower(),S.indexBase,true)then rows[#rows+1]={kind="picker",id="stock:"..item.itemId,item=item.itemId,total=item.total}end end
  end
  host.formList.formRows=rows
  local fields,extras={},{}
  for i,row in ipairs(rows)do
   if i<=fieldCount then fields[#fields+1]=row else extras[#extras+1]=row end
  end
  host.formList:RefreshForm(fields,d,f.action)
  host.formExtras:Refresh(extras,d,f.action)
  O.UpdateForm(host)
 else
  local rows=d.detail
  if emptySelection then rows=d.summary or {}end
  if view=="Award"and not emptySelection then
   rows={{kind="summary",id="selection",title=G.Count(#O.Keys((function()local selected={};for n,v in pairs(O.state.selected)do if v then selected[n]=true end end;return selected end)()),"member").." selected",text="Pick names or everyone in your current group. You can include yourself."}}
   for _,n in ipairs(O.excluded or {})do rows[#rows+1]={kind="summary",id=n,title=n,text="Outside this guild; excluded from awards."}end
  elseif d.order and d.focus==d.order then rows=d.order.lines
  elseif d.focus and view~="Members"then rows={d.focus}end
  host.detail:Refresh(rows,d,view..tostring(O.state.focus))
  local actions=view=="Award" and {} or O.Actions(d.focus)
  -- The first action is the sole accent primary. Only real alternatives get buttons.
  for i=S.officerSecond,#actions do
   local name=actions[i];local b=host.actions[i-S.indexBase]
   if not b then b=button(host.right,"",function()if b.run then b.run()end end);host.actions[i-S.indexBase]=b end
   b.run=function()O.Begin(name,d.focus,d)end;b.label:SetText(name=="Refund withdrawal"and "Refund item"or name)
   b:ClearAllPoints();b:SetPoint("BOTTOMLEFT",S.pad+(i-S.officerSecond)*(S.officerActionW+S.rowGap),S.pad+S.buttonH+S.rowGap)
   b.disabled=O.job~=nil;b:SetAlpha(b.disabled and S.faint or S.full);b:Show()
  end
 end
end
O.page={id="officers",title="Officers",icon=T.icon.officers,order=T.order.officers,entitled=O.Entitled,badge=O.Badge,build=O.Build,refresh=O.Render,
 search=function(q)
  if not O.Entitled()then return {}end
  local out={}
  for _,name in ipairs(officerViews(true))do
   if ("Officers "..name):lower():find(q:lower(),1,true)then
    out[#out+1]={label="Officers · "..name,select=function()
     local host=UI.built.officers
     if host and ns.CalendarPage then ns.CalendarPage.CloseOfficer(host)end
     O.state.view=name;O.Refresh()
    end}
   end
  end
  return out
 end}
function O.SyncPage()
 if W.Blocked()then return end
 local entitled=O.Entitled()
 if entitled and not UI.pages.officers then
  O.page.release=O.page.release or function(host)host.snapshot=nil;host.currentViews=nil end
  O.page.hold=O.page.hold or {snapshot=function()return O.Snapshot()end}
  UI.RegisterPage(O.page)
 elseif not entitled and UI.pages.officers then
  UI.pages.officers=nil;for i,p in ipairs(UI.ordered)do if p.id=="officers"then table.remove(UI.ordered,i);break end end
  if UI.built.officers then UI.built.officers:Hide()end
  O.form=nil;O.job=nil
  if UI.query~=""then UI.Search(UI.query)end
  if UI.active=="officers"then UI.active=nil;if UI.frame and UI.frame:IsShown()and not W.Blocked()then UI.SelectPage("home")end end
  if UI.frame then UI.BuildRail()end
 end
 if entitled and UI.frame and UI.frame:IsShown()then
  for i,p in ipairs(UI.ordered)do local b=UI.railEntries and UI.railEntries[i];if p.id=="officers"and b and b.badge then UI.RailBadge(b,O.Badge())end end
 end
end
if type(hooksecurefunc)=="function"then
 if type(ChatEdit_InsertLink)=="function"then hooksecurefunc("ChatEdit_InsertLink",ns.Errors.Wrap("officers:insert-link",O.InsertItemLink))end
 if ChatFrameUtil and type(ChatFrameUtil.InsertLink)=="function"then hooksecurefunc(ChatFrameUtil,"InsertLink",ns.Errors.Wrap("officers:insert-link",O.InsertItemLink))end
end

function O.Layout(host)
 local L=ns.Layout;local d=UI.Held(host,"snapshot");if not d then return end
 local function p(name,frame,weight,min)return L.Panel(host,name,frame,weight,min)end
 if not host.controlsPanel then
  host.controlsPanel=CreateFrame("Frame",nil,host)
  host.filter:SetParent(host.controlsPanel);host.filterLabel:SetParent(host.controlsPanel)
 end
 for _,b in ipairs(host.controls)do b:SetParent(host.controlsPanel)end
 host.layoutException=nil
 local status=L.Fixed(p('Officer status',host.status),S.officerStatusH)
 local nav=L.Fixed(p("Officer views",host.views),S.buttonH)
 if host.calendarMode then
  L.Render(host,{status,nav})
  placeViews(host,host.currentViews)
  ns.CalendarPage.OfficerLayout(host,S.officerStatusH+S.buttonH+S.rowGap+S.rowGap,host.calendarMode)
  host.layoutPanels[#host.layoutPanels+1]=p("Calendar",host.calendarSurface)
  host.statusText:SetWidth(host.status:GetWidth()-S.rowPad*S.officerSecond)
  return
 end
 if not d.started and not d.busy then
  local intro=host.intro
  local width=host:GetWidth()
  local inner=width-S.pad-S.pad
  local stepWidth=inner/S.officerThird
  local top=S.rowGap+intro.title:GetStringHeight()+S.rowGap
  local bottom=top
  for i,step in ipairs(intro.steps)do
   step:ClearAllPoints();step:SetPoint("TOPLEFT",S.pad+(i-S.indexBase)*stepWidth,-top)
   step:SetWidth(stepWidth)
   bottom=math.max(bottom,top+step:GetHeight())
  end
  for _,label in ipairs({intro.copy,intro.ask})do
   label:SetWidth(inner);label:SetJustifyH("LEFT");label:SetWordWrap(true)
  end
  intro.copy:ClearAllPoints();intro.copy:SetPoint("TOPLEFT",S.pad,-bottom-S.rowGap)
  intro.ask:ClearAllPoints();intro.ask:SetPoint("TOPLEFT",intro.copy,"BOTTOMLEFT",S.zero,-S.rowGap)
  local textH=intro.copy:GetStringHeight()+(intro.ask:IsShown()and S.rowGap+intro.ask:GetStringHeight()or S.zero)
  local height=bottom+S.rowGap+textH+S.rowGap+S.buttonH+S.pad
  local rows={status}
  if host.views:IsShown()then rows[#rows+1]=nav end
  rows[#rows+1]=L.Fixed(p('Donation points',intro),height)
  L.Render(host,rows)
  if host.views:IsShown()then placeViews(host,host.currentViews)end
  host.statusText:SetWidth(host.status:GetWidth()-S.rowPad*S.officerSecond)
  return
 end
 local records=p("Records",host.left.panel,S.full,S.officersRecordsMin)
 records.fitHeight=function(width,maximum)
  local list=host.left
  local inner=width-S.rowPad*S.officerSecond
  local extent=math.max(S.indexBase,list:Measure(inner)-list.endGap)
  if list.empty:IsShown()then
   list.empty:SetWidth(inner-S.rowPad*S.officerSecond)
   extent=S.rowPad+list.empty:GetStringHeight()
  end
  return math.min(maximum,S.tableTop+extent+S.rowPad)
 end

 local details=p("Details",host.right,S.officersDetailsWeight,S.officersDetailsMin)
 local editing=host.formList:IsShown()
 local list=editing and host.formList or host.detail
 local top=S.section+S.rowPad
 local active={}
 for _,b in ipairs(host.actions)do if b:IsShown()then active[#active+1]=b end end
 local hasButtons=host.prepare:IsShown() or host.cancel:IsShown() or #active>0
 local resultH=(O.form or host.preview:GetText()~="") and S.pointsResultH+S.rowGap or S.zero
 local buttonsH=hasButtons and S.buttonH+S.rowGap or S.zero
 local listH,extrasH
 details.fitHeight=function(width,maximum)
  local inner=width-S.rowPad*S.officerSecond
  local available=math.max(S.indexBase,maximum-top-S.rowPad-resultH-buttonsH)
  listH=math.min(available,math.max(S.zero,list:Measure(inner)-(list.endGap or S.zero)))
  extrasH=S.zero
  if editing and #host.formExtras.rows>0 then
   local spare=available-listH-S.rowGap
   if spare>=S.hitMin then
    extrasH=math.min(spare,host.formExtras:Measure(inner)-host.formExtras.endGap)
   end
  end
  local extent=listH+(extrasH>0 and S.rowGap+extrasH or S.zero)
  return top+extent+resultH+buttonsH+S.rowPad
 end

 L.Render(host,{status,L.Fixed(p("Officer views",host.views),S.buttonH),
  L.Fixed(p("Filters and actions",host.controlsPanel),S.buttonH),{records,details}})
 host.statusText:SetWidth(host.status:GetWidth()-S.rowPad*S.officerSecond)
 placeViews(host,host.currentViews)
 host.filterLabel:ClearAllPoints();host.filterLabel:SetPoint("LEFT")
 local filterX=host.filterLabel:GetStringWidth()+S.rowGap
 local controlCount=S.zero
 for _,b in ipairs(host.controls)do if b:IsShown()then controlCount=controlCount+1 end end
 local fieldWidth=host:GetWidth()-filterX-controlCount*(S.officerActionW+S.rowGap)
 L.Place(host.filter,host.controlsPanel,filterX,0,math.min(S.officerLeft,fieldWidth),S.buttonH)
 for i,b in ipairs(host.controls)do
  if b:IsShown()then L.Place(b,host.controlsPanel,filterX+host.filter:GetWidth()+S.rowGap+(i-1)*(S.officerActionW+S.rowGap),0,S.officerActionW,S.buttonH)end
 end
 host.left:LayoutTable(host.left.panel:GetWidth(),host.left.panel:GetHeight())
 local right=host.right
 local innerW=right:GetWidth()-S.rowPad*S.officerSecond
 if list:IsShown()then
  L.ListSize(list,innerW,math.max(S.indexBase,listH))
  L.Place(list,right,S.rowPad,top,innerW,math.max(S.indexBase,listH))
 end
 local footer=top+listH
 host.formExtras:SetShown(extrasH>0)
 if extrasH>0 then
  L.ListSize(host.formExtras,innerW,extrasH)
  L.Place(host.formExtras,right,S.rowPad,footer+S.rowGap,innerW,extrasH)
  footer=footer+S.rowGap+extrasH
 end
 local result=host.preview.resultSlot
 L.Place(result,right,S.rowPad,footer+S.rowGap,innerW,S.pointsResultH)
 result:SetShown(resultH>0)
 host.preview:SetWidth(innerW)
 W.SetResult(host.preview,host.preview.fullText or "")
 local back=host.cancel:IsShown()and S.bankSmallControl+S.rowGap or 0
 local secondary=math.min(S.officerActionW,(innerW-S.rowGap*#active)*S.officerActionShare)
 host.prepare:SetWidth(math.min(S.pointsPrimaryW,innerW-back-(secondary+S.rowGap)*#active))
 host.prepare:ClearAllPoints();host.prepare:SetPoint("BOTTOMRIGHT",-S.rowPad,S.rowPad)
 host.cancel:ClearAllPoints();host.cancel:SetPoint("BOTTOMLEFT",S.rowPad,S.rowPad)
 for i,b in ipairs(active)do
  b:SetWidth(secondary);b:ClearAllPoints();b:SetPoint("BOTTOMLEFT",S.rowPad+(i-S.indexBase)*(secondary+S.rowGap),S.rowPad)
 end
end
O.page.layout=O.Layout

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["OfficersPage.lua"]=true end
