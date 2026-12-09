-- Vault interactions use the existing pricing, request and officer action services.
local _,ns=...
local T,W,L,P,O,V,R=ns.Theme,ns.Widgets,ns.Layout,ns.Points,ns.Officers,ns.BankView,ns.MemberPoints
local S=T.s
local CreateFrame=ns.Errors.CreateFrame
local C_Timer=ns.Errors.Timer
local C={}
ns.BankVault=C

local function scanName(link)
 if type(link)~="string" then return end
 return link:match("|Hitem:([%d:%-]+)|h%[(.-)%]|h")
end

-- Keep a bounded UI-only copy of the localized name on locally scanned links.
-- The bank snapshot deliberately carries item fields without localized names.
function C.RememberScanLink(guild,tab,slot,link)
 local body,name=scanName(link)
 local ui=ns.DB.ui
 if not body or not ui then return end
 local field=(body..":"):gmatch("([^:]*):")
 local id=tonumber(field())
 if not id then return end
 local enchant=tonumber(field())
 local gems={tonumber(field()),tonumber(field()),tonumber(field()),tonumber(field())}
 local key=ns.Bank.ItemString({itemId=id,enchant=enchant,gems=gems,suffix=tonumber(field())})
 local cache=ui.vaultScanLinks
 if type(cache)~="table" or cache.guild~=guild then
  cache={guild=guild};ui.vaultScanLinks=cache
 end
 if type(cache[tab])~="table"then cache[tab]={}end
 cache[tab][slot]={key=key,name=name}
end

local function usableName(name)
 if type(name)~="string" then return end
 local trimmed=name:match("^%s*(.-)%s*$")
 if trimmed~="" and trimmed~="…" and trimmed~="..." then return trimmed end
end
local function popoverItem(slot,tab)
 local key=ns.Bank.ItemString(slot)
 local get=C_Item and C_Item.GetItemInfo or GetItemInfo
 if get then
  local ok,name,_,_,_,_,_,_,_,_,icon=pcall(get,key)
  if ok and usableName(name) then return name,icon,true end
  ok,name,_,_,_,_,_,_,_,_,icon=pcall(get,slot.itemId)
  if ok and usableName(name) then return name,icon,true end
 end
 local cache=ns.DB.ui.vaultScanLinks
 local slots=type(cache)=="table" and cache.guild==GetGuildInfo("player") and cache[tab]
 local link=type(slots)=="table" and slots[slot.slot]
 local scanned=type(link)=="table" and link.key==key and usableName(link.name)
 local _,recordName=scanName(slot.link)
 return scanned or usableName(recordName) or usableName(slot.name) or ("Item #"..slot.itemId),nil,false
end

function C.ItemDataLoaded(item,success)
 local host=ns.UI.built.bank
 local choice=host and host.vaultChoice
 if success~=false and choice and choice.item==tonumber(item) and host.vaultPopover:IsVisible() and not W.Blocked()then
  C.LayoutPopover(host)
 end
end

local function scope()
 local guild=GetGuildInfo("player")
 if not guild or not ns.Sync then return end
 return guild..":"..(GetRealmName and GetRealmName() or "")..":"..ns.Sync.me
end

function C.Cart()
 local key=scope()
 if not key or not ns.UI.db then return {} end
 local db=ns.UI.db
 db.vaultCheckouts=db.vaultCheckouts or {}
 db.vaultCheckouts[key]=db.vaultCheckouts[key] or {}
 return db.vaultCheckouts[key]
end

local function find(cart,item)
 for i,line in ipairs(cart)do if line.item==item then return line,i end end
end

-- Both checkout entry points and the web export use the Vault quote.
function C.Facts(s,header,now,member,cart)
 local d={state=s,now=now,stock={},quotes={},stockUnknown=#header.tabs==0,cart=cart,member=member}
 for _,entry in ipairs(header.items)do d.stock[entry.itemId]=entry.total end
 if R.Started(s)then d.available=P.Balance(s,member).available end
 return d
end

-- The vault's facts are built from the live points state during a bank refresh;
-- after a release a reader gets them back through the page accessor or returns.
local function held(host)return ns.UI.Held(host,"vaultData")end
local function facts(s,header,now)
 local d=C.Facts(s,header,now,ns.Sync.me,C.Cart())
 d.scope,d.officer=scope(),O.Entitled()
 return d
end

function C.Quote(d,item)
 if not d.state then return end
 local q=d.quotes[item]
 if q then return q end
 q=P.Price(d.state.rules,item,1,d.now)
 q.offered=q.eligible
 q.eligible=q.offered and d.available~=nil
 q.stock=d.stock[item] or 0
 q.weeklyKey=d.member..":"..(q.source:match("^kind:") and q.source or item)..":"..math.floor(d.now/P.WEEK)
 if q.limit>0 then q.left=math.max(0,q.limit-(d.state.requestWeekly[q.weeklyKey] or 0)) end
 d.quotes[item]=q
 return q
end

function C.Totals(d)
 local total={count=S.zero,points=S.zero,rows={},available=d.available}
 local used={}
 for _,line in ipairs(d.cart)do
  local q=C.Quote(d,line.item)
  local r={id=line.item,line=line,quote=q,price=q and line.quantity*q.price or 0}
  if line.filed then r.reason="Waiting for this request to be recorded."
  elseif not q or d.available==nil then r.reason="Points are unavailable."
  elseif not q.eligible then r.reason="Not offered for points."
  elseif d.stockUnknown then r.reason="Open the guild bank to refresh"
  elseif line.quantity>q.stock then r.reason="Only "..q.stock.." in stock."
  end
  if not line.filed then
   total.count=total.count+line.quantity
   total.points=total.points+r.price
   if q then
    used[q.weeklyKey]=(used[q.weeklyKey] or 0)+line.quantity
    if not r.reason and q.left and used[q.weeklyKey]>q.left then r.reason="Weekly limit exceeded · "..q.left.." left." end
   end
   if not r.reason and total.points>d.available then r.reason="Not enough points." end
  end
  total.rows[#total.rows+1]=r
  total.reason=total.reason or r.reason
 end
 total.after=d.available and d.available-total.points
 return total
end

function C.Maximum(d,item,adding)
 local q=C.Quote(d,item)
 if not q or not q.eligible then return 0 end
 local budget=d.available
 local maximum=math.min(P.REQUEST_MAX,q.stock)
 local left=q.left or P.REQUEST_MAX
 for _,line in ipairs(d.cart)do
  if not line.filed and (adding or line.item~=item)then
   local other=C.Quote(d,line.item)
   if not other.eligible then return 0 end
   budget=budget-other.price*line.quantity
   if other.weeklyKey==q.weeklyKey then left=left-line.quantity end
   if adding and line.item==item then maximum=math.min(maximum,q.stock-line.quantity,P.REQUEST_MAX-line.quantity) end
  end
 end
 if budget<0 then return 0 end
 return math.max(0,math.min(maximum,left,q.price>0 and math.floor(budget/q.price) or maximum))
end

local function receipt(d)
 local job=C.order
 for i=#d.cart,1,-1 do
  local line=d.cart[i]
  if line.filed and d.state.requests[line.filed]then
   table.remove(d.cart,i)
   if job and job.scope==d.scope and job.pending==line.filed then
    job.pending=nil
    job.count=job.count+line.quantity
    job.received=job.received or {};job.received[#job.received+1]=line.filed
   end
  end
 end
end

local function orderResult(job,text,received)
 C.order=nil
 C.results=C.results or {}
 C.results[job.scope]=received and {text=text,ids=received,count=job.count}or text
end

local function advanceOrder(d)
 local job=C.order
 if job and job.scope~=d.scope then C.order=nil;job=nil end
 receipt(d)
 if not job or job.sending then return end
 if job.pending then
  if GetTime()>job.deadline then orderResult(job,"Waiting for the last request. Its line stays in checkout until recorded.") end
  return
 end
 local line=d.cart[1]
 if not line then
  orderResult(job,"Requested "..ns.PointsGuide.Count(job.count,"item")..". An officer will hand them to you.",job.received)
  return
 end
 local total=C.Totals(d)
 local nextLine=table.remove(job.lines,1)
 if total.reason or not nextLine or line.item~=nextLine.item or line.quantity~=nextLine.quantity or total.rows[1].price~=nextLine.price then
  orderResult(job,total.reason or "The price changed. Review the remaining items.")
  return
 end
 job.sending=true
 local ok,id=ns.PointsClient.File(line.item,line.quantity)
 job.sending=nil
 if not ok then orderResult(job,ns.PointsGuide.PlainError(id));return end
 line.filed=id
 job.pending=id
 job.deadline=GetTime()+S.vaultAckTimeout
end

function C.Advance(d)
 if not d.state or not d.scope or d.busy then return end
 advanceOrder(d)
 local job=C.priceJob
 if not job then return end
 if job.scope~=d.scope then C.priceJob=nil;return end
 O.SendNext({s=d.state},job)
 if job.done then C.priceJob=nil end
end

local function watch()
 if C.timer then return end
 C.timer=true
 C_Timer.After(S.vaultAckTick,function()
  if ns.Errors.measuring then ns.Errors.Label("timer bank checkout watch")end
  C.timer=nil
  if W.Blocked()then watch();return end
  if C.order or C.priceJob then
   local header=V.Header(V.Records(),V.Context())
   C.Advance(facts(R.State(),header,GetServerTime()))
   V.Refresh()
   if C.order or C.priceJob then watch()end
  end
 end)
end

local function clearResult(d)
 if C.results then C.results[d.scope]=nil end
end

-- A click is a user action: it pays for a pending points rebuild instead of
-- being refused while the view says "reconciling".
local function current(host)
 local points=ns.PointsClient
 if points and points.Flush and points.Busy()then points.Flush();V.Refresh()end
 return held(host)
end

local function add(host,item,quantity)
 local d=current(host);if not d then return end
 if d.busy or C.order or quantity<1 or quantity>C.Maximum(d,item,true)then return end
 local line=find(d.cart,item)
 if line and line.filed then return end
 if line then line.quantity=line.quantity+quantity else d.cart[#d.cart+1]={item=item,quantity=quantity} end
 clearResult(d)
 host.vaultChoice=nil
 host.checkoutConfirm=nil
 host.checkoutOpen=nil
 V.Refresh()
end

function C.Click(host,cell,mouse)
 if W.Blocked()or cell.slot.empty then return end
 local d=current(host);if not d then return end
 local q=C.Quote(d,cell.slot.itemId)
 if mouse=="RightButton" and not d.officer then return end
 if mouse~="RightButton" and IsShiftKeyDown and IsShiftKeyDown()then
  if q and q.eligible then add(host,cell.slot.itemId,1)else V.InsertLink(cell.slot)end
  return
 end
 if not d.officer and not (q and q.eligible)then return end
 host.checkoutConfirm=nil
 host.vaultChoice={tab=V.state.tab,slot=cell.slot.slot,item=cell.slot.itemId,quantity=S.indexBase}
 GameTooltip:Hide()
 if mouse=="RightButton"then C.BeginPrice(host)else V.Refresh()end
end

local function itemRuleText(q)
 if not q or not q.offered then return "Not offered for points" end
 return "Price for this item: "..ns.PointsGuide.Count(q.price,"point")..
  (q.source:match("^item:") and " (set for this item)" or " (from "..q.rule..")")
end

function C.BindSlot(host,cell,entry)
 local d=held(host);if not d then return end
 local q=not entry.empty and C.Quote(d,entry.itemId)
 local own=q and q.source:match("^item:")~=nil
 local eligible=q and q.eligible
 local line=not entry.empty and find(d.cart,entry.itemId)
 cell.price:SetText(eligible and q.price or "")
 local unpriced=not entry.empty and d.officer and not(q and q.offered)
 cell.unpriced:SetShown(unpriced)
 cell.price:SetTextColor(unpack(own and d.officer and T.accent[2] or T.color.paper))
 cell.icon:SetDesaturated(not eligible and d.available~=nil)
 cell.icon:SetVertexColor(unpack(not eligible and d.available~=nil and T.color.dim or T.color.paper))
 cell.badge:SetText(line and line.quantity or "")
 cell.badge:SetShown(line~=nil and line~=false)
 cell.badge:SetTextColor(unpack(T.accent[2]))
 if not entry.empty then
  if d.available~=nil then cell.tip=cell.tip.."\n"..(eligible and ns.PointsGuide.Count(q.price,"point").." each\nShift-click to add one" or "Not offered for points\nShift-click to link in chat") end
  if own then
   local author="Price set for this item"
   if not d.priceAuthors then
    d.priceAuthors={}
    for i=#d.state.audit,1,-1 do
     local a=d.state.audit[i]
     if a.accepted and a.type=="reward" and not d.priceAuthors[a.payload.item]then d.priceAuthors[a.payload.item]=a end
    end
   end
   local action=d.priceAuthors[entry.itemId]
   if action then
    local at=R.Time(action.at)
    author=author.." by "..action.authorName..(at and (", "..at) or "")
   end
   cell.tip=cell.tip.."\n"..author
  end
  if d.officer then cell.tip=cell.tip.."\n"..(unpriced and "Unpriced · "or "").."Right-click to set a price" end
 end
 local current=host.vaultChoice
 if current and current.tab==V.state.tab and current.slot==entry.slot and current.item==entry.itemId then d.anchor=cell end
end

local function caption(parent,text,kind)
 local f=W.Label(parent,text,kind or "small",kind=="caps")
 f:SetWordWrap(false)
 return f
end

local function action(parent,text,fn,primary)
 return W.Button(parent,text,function(self)
  if not self.disabled and not W.Blocked()then fn()end
 end,primary)
end

local function enable(button,value,reason)
 button.disabled=not value
 if button.SetEnabled then button:SetEnabled(not not value)end
 button:SetAlpha(value and S.full or S.faint)
 if reason then W.Tip(button,reason)else button:SetScript("OnEnter",nil);button:SetScript("OnLeave",nil)end
end

local function stepper(parent,changed)
 local f=CreateFrame("Frame",nil,parent)
 f.minus=action(f,"",function()changed(-1)end)
 f.minus.symbol=W.Symbol(f.minus,"minus");f.minus.symbol:SetPoint("CENTER")
 f.value=caption(f,"","small");f.value:SetPoint("CENTER")
 f.plus=action(f,"+",function()changed(1)end)
 f.minus:SetSize(S.hitMin,S.buttonH);f.minus:SetPoint("LEFT")
 f.plus:SetSize(S.hitMin,S.buttonH);f.plus:SetPoint("RIGHT")
 f:SetSize(S.vaultStepperW,S.buttonH)
 return f
end

local function editField(parent,text,numeric)
 local field=W.Field(parent,S.vaultPopoverW,numeric and "number" or "text")
 field.caption=caption(parent,text);field.fieldLabel=field.caption
 field:SetScript("OnEscapePressed",function(self)self:ClearFocus()end)
 field:SetScript("OnEnterPressed",function(self)self:ClearFocus()end)
 return field
end

function C.BeginPrice(host)
 local d=current(host);if not d then return end
 local choice=host.vaultChoice
 if not d.officer or not d.state or not choice or d.busy or C.priceJob then return end
 local q=C.Quote(d,choice.item)
 local wanted,label=P.ItemRule(d.state.rules,choice.item,false)
 choice.priceMode=true
 choice.wanted=wanted and wanted.points or d.state.rules.itemDefault
 choice.wantedSource=label
 choice.wantCap=wanted and wanted.cap or 0
 choice.message=nil
 local p=host.vaultPopover
 p.cost:SetText(q.offered and tostring(q.normal) or "")
 p.limit:SetText(q.limit>0 and tostring(q.limit) or "");p.reason:SetText("Priced from the vault")
 p.wanted:SetText(tostring(choice.wanted))
 V.Refresh()
end

local function savePrice(host,inherit)
 local d=current(host);if not d then return end
 local x=host.vaultChoice
 if not d.officer or not d.state or not x or d.busy or C.priceJob then return end
 local p=host.vaultPopover
 local reason=p.reason:GetText()
 local payloads={}
 local cost,limit,earn=tonumber(p.cost:GetText()),(p.limit:GetText()=="" and 0 or tonumber(p.limit:GetText())),tonumber(p.wanted:GetText())
 if inherit then payloads[1]={type="remove",payload={list="rewards",item=x.item,reason=reason}}
 else payloads[1]={type="reward",payload={item=x.item,cost=cost,limit=limit,reason=reason}} end
 if earn~=x.wanted and not inherit then
  payloads[2]={type="wanted",payload={item=x.item,points=earn,cap=x.wantCap,reason=reason}}
 end
 for _,step in ipairs(payloads)do
  if not P.Encode({author=ns.Sync.me,seq=S.indexBase,at=d.now,type=step.type,payload=step.payload})then
   x.message="Check the numbers and enter a short reason."
   V.Refresh()
   return
  end
 end
 C.priceJob={scope=d.scope,index=S.indexBase,payloads=payloads,complete=function(ok,message)
  local s=R.State()
  local q=s and P.Price(s.rules,x.item,1,GetServerTime())
  if not ok then x.message=message
  elseif q and q.eligible then x.message=O.Item(x.item).name.." now costs "..ns.PointsGuide.Count(q.price,"point").."."
  else x.message=O.Item(x.item).name.." has no points price." end
  if ok then x.priceMode=false end
 end}
 x.message="Saving… Please wait."
 for _,field in ipairs({p.cost,p.limit,p.wanted,p.reason})do field:ClearFocus()end
 C.Advance(d)
 if C.priceJob then watch()end
 V.Refresh()
end

local function request(host)
 local d=current(host);if not d then return end
 local total=C.Totals(d)
 if d.busy or C.order or total.reason or total.count==0 then return end
 local lines={}
 for _,row in ipairs(total.rows)do
  lines[#lines+1]={item=row.line.item,quantity=row.line.quantity,price=row.price}
 end
 local signature=P.Canonical(lines)
 if host.checkoutConfirm==signature then
  C.order={scope=d.scope,lines=lines,count=S.zero}
  host.checkoutConfirm=nil
  clearResult(d)
  C.Advance(d)
  watch()
 else
  host.checkoutConfirm=signature
  host.vaultChoice=nil
 end
 V.Refresh()
end

local function setQuantity(host,r,delta)
 local d=current(host)
 if not r or not d or d.busy or r.line.filed or C.order then return end
 local n=r.line.quantity+delta
 if n<1 or delta>0 and n>C.Maximum(d,r.line.item,false)then return end
 r.line.quantity=n
 host.checkoutConfirm=nil
 V.Refresh()
end

local function checkoutRow(parent,host)
 local row=CreateFrame("Frame",nil,parent)
 W.Surface(row,"overlay")
 row.icon=W.Texture(row);row.icon:SetSize(S.vaultItemIcon,S.vaultItemIcon);row.icon:SetPoint("TOPLEFT",S.rowPad,-S.grid)
 row.name=caption(row,"")
 row.nameMeasure=W.Label(row,"","small");row.nameMeasure:Hide()
 row.price=caption(row,"","caps")
 row.reason=caption(row,"","caps")
 row.step=stepper(row,function(delta)setQuantity(host,row.entry,delta)end)
 row.remove=action(row,"×",function()
  local r=row.entry
  if C.order or not r then return end
  local d=held(host);if not d then return end
  local cart=d.cart
  local _,i=find(cart,r.line.item)
  if i then table.remove(cart,i)end
  host.checkoutConfirm=nil
  V.Refresh()
 end)
 row.remove:SetSize(S.hitMin,S.buttonH);row.remove:SetPoint("TOPRIGHT",-S.grid,-S.grid)
 return row
end

local function bindCheckout(row,r,d)
 row.entry=r
 local item=O.Item(r.line.item)
 row.icon:SetTexture(item.icon or T.media.bankUnknown)
 row.name.gameName=true;row.name:SetText(item.name)
 row.name:SetPoint("TOPLEFT",S.vaultItemIcon+S.pad,-S.rowPad)
 row.name:SetWidth(row:GetWidth()-S.vaultItemIcon-S.pad-S.hitMin-S.rowGap)
 ns.ProfessionView.WordText(row.name,row.nameMeasure,item.name,S.profNameLines)
 row.price:SetPoint("TOPRIGHT",-S.rowPad,-S.buttonH-S.rowGap)
 row.price:SetText(ns.PointsGuide.Count(r.price,"point"))
 row.reason:SetPoint("BOTTOMLEFT",S.rowPad,S.grid)
 row.reason:SetWidth(row:GetWidth()-S.pad)
 row.reason:SetText(r.reason or "")
 row.reason:SetTextColor(unpack(T.color.queued))
 row.step:SetPoint("TOPLEFT",S.rowPad,-S.buttonH-S.grid)
 row.step.value:SetText(r.line.quantity)
 enable(row.step.minus,not C.order and not r.line.filed and r.line.quantity>1)
 enable(row.step.plus,not C.order and not r.line.filed and r.line.quantity<C.Maximum(d,r.line.item,false))
 enable(row.remove,not C.order)
 W.Tip(row,item.name..(r.reason and "\n"..r.reason or ""))
 row:SetHeight(S.vaultCheckoutRow-S.rowGap)
end

function C.Build(host)
 local dock=CreateFrame("Frame",nil,host);host.checkout=dock;W.PopupSurface(dock,"raised")
 dock.title=caption(dock,"Checkout","title");dock.title:SetPoint("TOPLEFT",S.rowPad,-S.rowPad)
 dock.list=W.WholeList(dock,function(parent)return checkoutRow(parent,host)end,bindCheckout,W.RowIdentity,S.vaultCheckoutRow)
 dock.list.endGap=S.rowGap
 dock.total=caption(dock,"");dock.balance=caption(dock,"","caps");dock.status=caption(dock,"","caps")
 dock.empty=caption(dock,"Choose an item in the Vault.","caps")
 dock.status:SetWordWrap(true)
 dock.primary=action(dock,"Request items",function()request(host)end,true)
 dock.back=action(dock,"Back",function()host.checkoutConfirm=nil;V.Refresh()end)
 host.checkoutTab=action(host,"Checkout (0)",function()host.checkoutOpen=not host.checkoutOpen;V.Refresh()end)
 host.checkoutResult=caption(host,"","small");host.checkoutResult:SetWordWrap(true)
 local p=CreateFrame("Frame",nil,host);host.vaultPopover=p;p:SetFrameStrata("DIALOG");p:EnableMouse(true);p.isPopover=true;p.opaqueCover=W.PopupSurface(p)
 p.icon=W.Texture(p);p.icon:SetSize(S.vaultItemIcon,S.vaultItemIcon);p.icon:SetPoint("TOPLEFT",S.rowPad,-S.rowPad)
 p.name=caption(p,"","title");p.name.gameName=true;p.name:SetPoint("TOPLEFT",S.vaultItemIcon+S.pad,-S.rowPad)
 p.name:SetWordWrap(true);p.name:SetNonSpaceWrap(true)
 p.close=action(p,"×",function()host.vaultChoice=nil;V.Refresh()end);p.close:SetSize(S.hitMin,S.buttonH);p.close:SetPoint("TOPRIGHT",-S.rowPad,-S.rowPad)
 p.facts=caption(p,"")
 p.facts:SetWordWrap(true)
 p.officer=caption(p,"","caps");p.officer:SetWordWrap(true)
 p.result=caption(p,"","caps");p.result:SetWordWrap(true);p.result:SetTextColor(unpack(T.color.queued))
 p.qty=stepper(p,function(delta)
  local x=host.vaultChoice
  local d=held(host);if not x or not d then return end
  x.quantity=math.min(C.Maximum(d,x.item,true),math.max(1,x.quantity+delta));V.Refresh()
 end)
 p.quantity=editField(p,"Quantity",true);p.qty.value:Hide()
 p.quantity:SetScript("OnEditFocusLost",function(self)
  local x=host.vaultChoice
  if not x or x.priceMode then return end
  local d=held(host);if not d then return end
  x.quantity=math.min(C.Maximum(d,x.item,true),math.max(1,math.floor(tonumber(self:GetText()) or 1)))
  V.Refresh()
 end)
 p.add=action(p,"Add to checkout",function()
  local x=host.vaultChoice
  local n=math.floor(tonumber(p.quantity:GetText()) or 1)
  local d=held(host);if not x or not d then return end
  add(host,x.item,math.max(1,math.min(C.Maximum(d,x.item,true),n)))
 end)
 p.edit=action(p,"Set price",function()C.BeginPrice(host)end)
 p.cost=editField(p,"Points each",true)
 p.limit=editField(p,"Weekly limit per member",true);p.limit.hint=W.Hint(p.limit,"No limit")
 p.limit:HookScript("OnEditFocusLost",function(self)
  if tonumber(self:GetText())==0 then self:SetText("")end
 end)
 p.wanted=editField(p,"Points for donating one",true)
 p.reason=editField(p,"Reason")
 p.save=action(p,"Save price",function()savePrice(host)end,true)
 p.inherit=action(p,"Use the kind's price",function()savePrice(host,true)end)
 p.back=action(p,"Back",function()host.vaultChoice.priceMode=false;V.Refresh()end)
 p:Hide();dock:Hide();host.checkoutTab:Hide();host.checkoutResult:Hide()
end

function C.Hide(host)
 if not host.checkout then return end
 host.vaultChoice=nil;host.checkoutConfirm=nil
 host.checkout:Hide();host.checkoutTab:Hide();host.checkoutResult:Hide();host.vaultPopover:Hide()
end

local function deadline(host,d)
 if not d.available then return end
 local rules=d.state.rules
 local nextAt=(math.floor(d.now/P.WEEK)+1)*P.WEEK
 local function consider(rule)
  if rule.ends>d.now then nextAt=math.min(nextAt,rule.ends)end
 end
 if rules.sale then consider(rules.sale)end
 for _,rule in pairs(rules.discounts)do consider(rule)end
 for _,rule in pairs(rules.categoryDiscounts)do consider(rule)end
 if host.vaultDeadline==nextAt then return end
 host.vaultDeadline=nextAt
 C_Timer.After(math.max(S.vaultAckTick,nextAt-d.now),function()
  if ns.Errors.measuring then ns.Errors.Label("timer vault discount deadline")end
  if host.vaultDeadline~=nextAt then return end
  host.vaultDeadline=nil
  if host:IsVisible()and V.state.mode=="Vault"then V.Refresh()end
 end)
end

function C.Refresh(host,h,state,now)
 if not host.checkout then C.Build(host)end
 local d=facts(state,h,now)
 C.Advance(d)
 local previous=host.vaultData
 if previous and previous.scope~=d.scope then C.Hide(host);host.checkoutOpen=nil
 elseif not state and previous and previous.state and d.scope then
  d=facts(previous.state,h,now)
  d.busy=true
 end
 host.vaultData=d
 deadline(host,d)
 local total=C.Totals(d)
 local dock=host.checkout
 local open=#d.cart>0 or host.checkoutOpen
 dock:SetShown(not not open);host.checkoutTab:SetShown(#d.cart==0 and d.available~=nil)
 local result=C.results and d.scope and C.results[d.scope]
 if type(result)=="table"then
  local statuses={}
  for _,id in ipairs(result.ids)do
   local request=d.state and d.state.requests[id]
   if request then statuses[request.status]=(statuses[request.status]or 0)+request.quantity end
  end
  if statuses.approved==result.count then
   result="Approved "..ns.PointsGuide.Count(result.count,"item")..". Awaiting pickup."
  elseif statuses.open==result.count or not next(statuses)then result=result.text
  else
   local parts={}
   local names={approved="awaiting pickup",open="pending",fulfilled="picked up",denied="declined"}
   for status,count in pairs(statuses)do parts[#parts+1]=count.." "..(names[status]or status)end
   table.sort(parts)
   result="Request status · "..table.concat(parts," · ")
  end
 end
 host.checkoutResult:SetText(result or "")
 host.checkoutResult:SetShown(result~=nil)
 dock.empty:SetShown(#d.cart==0)
 dock.list:Refresh(total.rows,d,d.scope)
 dock.total:SetText("Total: "..ns.PointsGuide.Count(total.points,"point"))
 dock.balance:SetText("Available "..(total.available or "—").." · after "..(total.after or "—"))
 local warning=C.order and "Filing your requests…" or d.busy and "Waiting for guild updates." or total.reason
 dock.status:SetText(warning or "")
 local lines={}
 for _,row in ipairs(total.rows)do lines[#lines+1]={item=row.line.item,quantity=row.line.quantity,price=row.price}end
 if host.checkoutConfirm and (warning or host.checkoutConfirm~=P.Canonical(lines))then host.checkoutConfirm=nil end
 W.SetPopupRaised(dock,host.checkoutConfirm~=nil)
 local items=ns.PointsGuide.Count(total.count,"item")
 local points=ns.PointsGuide.Count(total.points,"point")
 dock.back:SetShown(host.checkoutConfirm~=nil)
 dock.primary:SetShown(#d.cart>0 and not (host.vaultChoice and host.vaultChoice.priceMode and d.officer))
 dock.primary.label:SetText(host.checkoutConfirm and "Confirm: request "..items.." for "..points or "Request "..items.." · "..points)
 enable(dock.primary,not warning and total.count>0,warning)
 if warning and dock.primary.SetMotionScriptsWhileDisabled then dock.primary:SetMotionScriptsWhileDisabled(true) end
end

local function placeField(field,parent,x,y,wide)
 if wide then field:SetWidth(wide)end
 L.Place(field,parent,x,y+S.lineGap+T.type.small,field:GetWidth(),S.buttonH)
 field.caption:ClearAllPoints();field.caption:SetPoint("TOPLEFT",parent,"TOPLEFT",x,-y)
end

function C.LayoutPopover(host)
 local d,p,x=held(host),host.vaultPopover,host.vaultChoice
 if not d then return end
 local anchor=d.anchor
 if not x or not anchor or not anchor:IsVisible() then p:Hide();return end
 local q=C.Quote(d,x.item)
 local price=x.priceMode and d.officer
 local editing=price and d.state
 local offer=q and q.eligible and not price
 local contextual=d.officer and not price
 local width=math.min(S.vaultPopoverW,host.grid:GetWidth())
 local inner=width-S.pad
 local title,icon,loaded=popoverItem(anchor.slot,x.tab)
 p.icon:SetTexture(icon or anchor.slotIcon or T.media.bankUnknown)
 p.name:SetWidth(width-S.rowPad-S.hitMin-S.rowGap-S.vaultItemIcon-S.pad)
 p.name:SetText(title)
 local belowHeader=S.rowPad+math.max(S.vaultItemIcon,S.buttonH,p.name:GetStringHeight())+S.rowGap
 p.facts:SetShown(not price);p.facts:SetWidth(inner)
 p.facts:SetText(offer and (ns.PointsGuide.Count(q.price,"point").." each · "..q.stock.." in stock\n"..(q.left and q.left.." left this week" or "No weekly limit")) or "Not offered for points")
 p.qty:SetShown(not not offer);p.quantity:SetShown(not not offer);p.add:SetShown(not not offer)
 p.officer:SetShown(not not (contextual or price));p.edit:SetShown(not not contextual)
 p.result:SetWidth(inner);p.result:SetText(x.message or "")
 for _,f in ipairs({p.cost,p.limit,p.wanted,p.reason})do f:SetShown(not not editing);f.caption:SetShown(not not editing)end
 p.back:SetShown(not not price);p.save:SetShown(not not editing)
 local inherited
 if editing and q.source:match("^item:")then
  local rules=P.Copy(d.state.rules)
  rules.rewards[x.item]=nil
  inherited=P.Price(rules,x.item,1,d.now)
 end
 p.inherit:SetShown(inherited and inherited.eligible or false)
 local bottom
 if editing then
  local y=belowHeader
  local half=inner*S.half
  placeField(p.cost,p,S.rowPad,y);placeField(p.limit,p,S.rowPad+half,y)
  p.limit.hint:SetShown(p.limit:GetText()=="")
  placeField(p.wanted,p,S.rowPad,y+S.vaultFieldRow)
  placeField(p.reason,p,S.rowPad+half,y+S.vaultFieldRow,half-S.grid)
  local choiceText=x.wantedSource:match("^Item ") and "set for this item" or x.wantedSource
  p.officer:SetText("Donation value · "..choiceText)
  p.officer:SetWidth(inner)
  local donationY=y+S.vaultFieldRow*S.officerSecond
  local donationH=p.officer:GetStringHeight()
  L.Place(p.officer,p,S.rowPad,donationY,inner,donationH)
  bottom=donationY+donationH+S.rowGap
  L.Place(p.back,p,S.rowPad,bottom,S.bankSmallControl,S.buttonH)
  L.Place(p.save,p,width-S.rowPad-S.pointsActionW,bottom,S.pointsActionW,S.buttonH)
  enable(p.save,not d.busy and not C.priceJob)
  bottom=bottom+S.buttonH
  if p.inherit:IsShown()then
   bottom=bottom+S.grid
   p.inherit.label:SetText("Use the kind's price ("..ns.PointsGuide.Count(inherited.price,"point")..")")
   L.Place(p.inherit,p,S.rowPad,bottom,inner,S.buttonH)
   enable(p.inherit,not d.busy and not C.priceJob)
   bottom=bottom+S.buttonH
  end
 elseif price then
  p.officer:Hide()
  L.Place(p.back,p,S.rowPad,belowHeader,S.bankSmallControl,S.buttonH)
  bottom=belowHeader+S.buttonH
 else
  local factsH=p.facts:GetStringHeight()
  L.Place(p.facts,p,S.rowPad,belowHeader,inner,factsH)
  bottom=belowHeader+factsH
  if offer then
   bottom=bottom+S.rowGap
   local max=C.Maximum(d,x.item,true)
   x.quantity=math.min(max,math.max(1,x.quantity))
   L.Place(p.qty,p,S.rowPad,bottom,S.vaultStepperW,S.buttonH)
   L.Place(p.quantity,p,S.rowPad+S.hitMin+S.grid,bottom,S.vaultStepperW-(S.hitMin+S.grid)*S.officerSecond,S.buttonH)
   W.FieldText(p.quantity,tostring(x.quantity))
   L.Place(p.add,p,S.rowPad+S.vaultStepperW+S.rowGap,bottom,inner-S.vaultStepperW-S.rowGap,S.buttonH)
   enable(p.qty.minus,x.quantity>1);enable(p.qty.plus,x.quantity<max)
   enable(p.add,max>0 and not d.busy and not C.order,max==0 and "Check available points, stock and weekly limit." or nil)
   bottom=bottom+S.buttonH
  end
  if contextual then
   p.officer:SetText(itemRuleText(q));p.officer:SetWidth(inner)
   bottom=bottom+S.rowGap
   local priceH=p.officer:GetStringHeight()
   L.Place(p.officer,p,S.rowPad,bottom,inner,priceH)
   bottom=bottom+priceH+S.rowGap
   L.Place(p.edit,p,width-S.rowPad-S.pointsActionW,bottom,S.pointsActionW,S.buttonH)
   enable(p.edit,d.state~=nil and not d.busy and not C.priceJob)
   bottom=bottom+S.buttonH
  end
 end
 local hasResult=p.result:GetText()~=""
 p.result:SetShown(hasResult)
 if hasResult then
  local resultH=p.result:GetStringHeight()
  L.Place(p.result,p,S.rowPad,bottom+S.rowGap,inner,resultH)
  bottom=bottom+S.rowGap+resultH
 end
 local height=bottom+S.rowPad
 local gridX=(host.grid:GetLeft() or 0)-(host:GetLeft() or 0)
 local gridRight=gridX+host.grid:GetWidth()
 local ax=(anchor:GetLeft() or 0)-(host:GetLeft() or 0)
 local ay=(host:GetTop() or 0)-(anchor:GetTop() or 0)
 local left=ax+anchor:GetWidth()+S.grid
 if left+width>gridRight then left=ax-width-S.grid end
 left=math.max(gridX,math.min(left,gridRight-width))
 local top=math.max(0,math.min(ay,host:GetHeight()-height))
 L.Place(p,host,left,top,width,height)
 p:Show()
 if not loaded and not x.nameRequested then
  x.nameRequested=true
  local load=C_Item and C_Item.RequestLoadItemDataByID
  if type(load)=="function"then pcall(load,x.item)end
 end
end

function C.DockPanel(host)
 local dock=host.checkout
 local panel=L.Panel(host,"Checkout",dock,1,S.vaultCheckoutMin)
 panel.fitHeight=function(w,maximum)
  local width=w-S.rowPad*S.officerSecond
  local y=S.section+S.rowPad
  local labels={dock.total,dock.balance}
  local warning=dock.status:GetText()~=""
  dock.status:SetShown(warning)
  if warning then labels[#labels+1]=dock.status end
  local footer=S.rowPad
  local heights={}
  for i,label in ipairs(labels)do
   label:SetWidth(width)
   heights[i]=label:GetStringHeight()
   footer=footer+heights[i]+S.grid
  end
  local primary=dock.primary:IsShown()
  if primary then footer=footer+S.buttonH+S.rowGap end
  local list=dock.list
  local empty=dock.empty:IsShown()
  list:SetShown(not empty)
  if empty then
   local height=dock.empty:GetStringHeight()
   L.Place(dock.empty,dock,S.rowPad,y,width,height)
   y=y+height
  else
   local extent=list:Measure(width)-list.endGap
   local height=math.min(extent,math.max(S.indexBase,maximum-y-footer))
   L.ListSize(list,width,height)
   L.Place(list,dock,S.rowPad,y,width,height)
   y=y+height
  end
  for i,label in ipairs(labels)do
   y=y+S.grid
   L.Place(label,dock,S.rowPad,y,width,heights[i])
   y=y+heights[i]
  end
  if primary then
   y=y+S.rowGap
   L.Place(dock.primary,dock,S.rowPad,y,width,S.buttonH)
   y=y+S.buttonH
  end
  L.Place(dock.back,dock,w-S.rowPad-S.hitMin*S.officerSecond,S.rowPad,S.hitMin*S.officerSecond,S.buttonH)
  return y+S.rowPad
 end
 return panel
end

function C.LayoutCheckoutTab(host)
 local b=host.checkoutTab
 if b:IsShown()then
  b:SetSize(S.pointsActionW,S.buttonH);b:ClearAllPoints();b:SetPoint("TOPRIGHT",host.modePanel,"TOPRIGHT")
  b.label:SetText(host.checkoutOpen and "Close checkout" or "Checkout (0)")
 end
end

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["BankVault.lua"]=true end
