-- My points, shown alongside the shared Bank summary and view controls.
local _,ns=...
local R,O,P,T,W,L,V=ns.MemberPoints,ns.Officers,ns.Points,ns.Theme,ns.Widgets,ns.Layout,ns.BankView
local S=T.s
local CreateFrame=ns.Errors.CreateFrame
local function button(parent,text,run,primary)
 return W.Button(parent,text,function(self)
  if not W.Blocked()and not self.disabled then run()end
 end,primary)
end

local statusWords={open="Open",approved="Awaiting pickup",cancelled="Cancelled",fulfilled="Collected",denied="Denied",expired="Expired"}
local function requestRow(row,r,d)
 local item=O.Item(r.item)
 local confirming=R.confirm and R.confirm.cancel==r.id
 if not row.cancel then
  row.cancel=button(row,"Cancel",function()if row.entry then R.CancelRequest(row.entry.id)end end)
  row.confirmButton=button(row,"Confirm",function()
   if R.confirm and row.entry and R.confirm.cancel==row.entry.id then R.Confirm()end
  end,true)
 end
 local status=statusWords[r.status]or r.status
 local endAt=R.Time(r.expires)
 local text=item.name.."\n"..status
 if r.status=="open"and endAt then text=text.." · expires "..endAt end
 if r.status=="approved"then text=text.." · ask an officer to hand it over." end
 return {item.name,tostring(r.quantity),R.Number(r.price),status,""},text,{true},function()
  local cell=row.cells[5]
  for _,control in ipairs({row.cancel,row.confirmButton})do
   control:SetSize(cell:GetWidth(),S.buttonH-S.grid)
   control:ClearAllPoints();control:SetPoint("LEFT",cell,"LEFT")
   control.disabled=d.busy or R.pending~=nil
   control:SetAlpha(control.disabled and S.faint or S.full)
  end
  row.cancel:SetShown(r.status=="open"and not R.confirm)
  row.confirmButton:SetShown(r.status=="open"and confirming and not row.confirmButton.disabled)
 end
end

local function statement(parent)
 local list=W.WholeList(parent,function(owner)
  local row=R.StatementRow(owner);W.Surface(row,"overlay");return row
 end,R.BindStatement,W.RowIdentity)
 list.endGap=S.rowGap
 return list
end

local function earnRow(row,r,d)
 local title=r.title or O.Item(r.item).name
 local used=r.cap and r.cap>0 and (r.used and (r.used.." / "..r.cap) or "Limit "..r.cap) or "—"
 local each=R.Number(r.points)..(r.kind=="gold" and " per gold" or "")
 local tip=title.." · "..each..(r.kind=="gold" and "\nFractional points round down per donation." or "")
 for _,bag in ipairs(d.bags or {})do if r.item==bag.item then tip=tip.."\n"..bag.count.." in your bags · worth "..ns.PointsGuide.Count(bag.worth,"point") end end
 return {title,each,used},tip,{r.item~=nil},function()
  if not row.focus then row.focus=W.FocusRing(row)end
  row.focus:SetShown(r.item~=nil and r.item==R.highlight)
 end
end

function R.Build(host)
 local h=CreateFrame("Frame",nil,host);host.rewards=h;h:SetAllPoints(host)
 h.requests=W.Table(h,"My requests",{"Item","Qty","Points","Status",""}, S.pointsRequestWidths,requestRow)
 h.statement=statement(h)
 h.statementHeading=W.Label(h,"My statement","title")
 h.statementPanel=L.ListPanel(h,h.statement,h.statementHeading,"My statement")
 h.statement.panel=h.statementPanel.frame
 h.statementEmpty=W.Label(h.statement,"Your first points are ahead.","small",true)
 h.statementEmpty:SetPoint("TOPLEFT",S.rowPad,S.zero)
 h.earn=W.Table(h,"Earn",{"Donation","Points each","Weekly limit used"}, S.pointsEarnWidths,earnRow)
 h.requestMode=button(h.requests.panel,"Open",function()
  local nextMode={Open="Pickup",Pickup="History",History="Open"}
  R.requestMode=nextMode[R.requestMode];R.confirm=nil;R.Refresh()
 end)
 h.requestMode:SetSize(S.pointsActionW,S.buttonH);h.requestMode:SetPoint("TOPRIGHT",-S.rowPad,-S.rowPad)
 h.result=W.ResultLine(h,true)
 W.PopupSurface(h.result.resultSlot,false)
 h.back=button(h,"Back",R.CancelPreview)
 h.banner=W.StatusLine(h,S.contentW);h.bannerText=h.banner.message
 h.note=W.Label(h.earn.panel,"","small",true);h.note:SetWordWrap(true)
 h.intro=CreateFrame("Frame",nil,h);h.empty=W.Empty(h.intro,"","")
 h:SetScript("OnHide",function()R.confirm=nil;GameTooltip:Hide()end)
end

function R.Paint(host)
 if W.Blocked()or not host:IsVisible()then return end
 if not host.rewards then R.Build(host)end
 local h=host.rewards
 h:Show()
 local d=R.Snapshot()
 if d.busy and R.last and R.lastGuild==GetGuildInfo("player")then
  local previous=P.Copy(R.last);previous.busy=true;previous.cause=d.cause;d=previous
 end
 if d.started and not d.busy then R.last=d;R.lastGuild=GetGuildInfo("player")end
 h.snapshot=d
 local visible=d.started==true
 for _,f in ipairs({h.requests.panel,h.statement.panel,h.earn.panel,h.banner})do f:SetShown(visible)end
 h.intro:SetShown(not visible)
 h.result.resultSlot:SetShown(visible and (R.confirm~=nil or R.pending~=nil or R.message~=nil))
 W.SetPopupRaised(h.result.resultSlot,R.confirm~=nil)
 h.back:SetShown(visible and R.confirm~=nil)
 if not visible then
  local text=R.states[d.cause]
  h.empty.headline:SetText(text[1]);h.empty.copy:SetText(text[2])
  return
 end
 local words={Open="Open requests",Pickup="Awaiting pickup",History="Past requests"}
 h.requestMode.label:SetText(words[R.requestMode])
 h.requestMode.disabled=d.busy or R.pending~=nil
 h.requestMode:SetAlpha(h.requestMode.disabled and S.faint or S.full)
 local notice=d.busy and R.states.reconciling[2]or d.notice
 h.bannerText:SetText(notice or "")
 h.banner:SetShown(notice~=nil)
 h.note:SetText("Deposit in the guild bank to earn points after another member sees it. Taking back an eligible donation within "..R.Duration(d.rules.takeback).." reverses its points.")
 W.SetResult(h.result,R.confirm and "Cancel this request? Its held points and weekly slots will be released." or R.pending and "Cancelling your request." or R.message or "")
 local empty={Open="No open requests.",Pickup="Nothing awaiting pickup.",History="No past requests."}
 h.requests:RefreshTable(d.requests,d,R.requestMode,empty[R.requestMode])
 h.statement:Refresh(d.statement,d,"Statement")
 h.statementEmpty:SetShown(#d.statement==0)
 h.earn:RefreshTable(d.earn,d,"Earn")
end

function R.Layout(host)
 local h=host.rewards;if not h or not h.snapshot or not h:IsShown()then return end
 L.Place(h,host,0,0,host:GetWidth(),host:GetHeight())
 local rows={L.Fixed(L.Panel(h,"Bank balance and scan",host.head),S.bankSummaryH),L.Fixed(L.Panel(h,"Bank views",host.modePanel),S.buttonH)}
 host.layoutException=not h.snapshot.started and "Points are not available for this guild." or nil
 if not h.snapshot.started then
  rows[#rows+1]=L.Fixed(L.Panel(h,"Points next step",h.intro),h.empty:FitHeight(h:GetWidth()))
 else
  if h.banner:IsShown()then rows[#rows+1]=L.Fixed(L.Panel(h,"Points status",h.banner),S.buttonH)end
  local requests=h.requests
  local hasRequests=#h.snapshot.requests>0
  requests.header:SetShown(hasRequests);requests:SetShown(hasRequests)
  requests.heading:ClearAllPoints()
  requests.empty:ClearAllPoints()
  if hasRequests then
   requests.heading:SetPoint("TOPLEFT",S.rowPad,-S.rowPad)
   rows[#rows+1]={L.TablePanel(h,requests,"My requests"),h.statementPanel}
  else
   requests.heading:SetPoint("LEFT",S.rowPad,S.zero)
   requests.empty:SetPoint("LEFT",S.rowPad+S.pointsActionW+S.pad,S.zero)
   rows[#rows+1]=L.Fixed(L.Panel(h,"My requests",requests.panel),S.buttonH+S.rowPad+S.rowPad)
   rows[#rows+1]={h.statementPanel}
  end
  h.note:SetWidth(h:GetWidth()-S.pad)
  h.earn.bottomInset=h.note:GetStringHeight()+S.rowGap
  rows[#rows+1]={L.TablePanel(h,h.earn,"Earn"),weight=S.pointsEarnWeight}
  if h.result.resultSlot:IsShown()then rows[#rows+1]=L.Fixed(L.Panel(h,"Request result",h.result.resultSlot),S.pointsResultH)end
 end
 L.Render(h,rows)
 host.layoutPanels=h.layoutPanels
 V.LayoutSummary(host)
 if h.snapshot.started then
  h.banner.message:SetWidth(h.banner:GetWidth()-S.badge-S.pad)
  h.note:SetWidth(h.earn.panel:GetWidth()-S.pad)
  h.note:ClearAllPoints();h.note:SetPoint("BOTTOMLEFT",S.rowPad,S.rowPad)
  if h.back:IsShown()then
   h.back:SetSize(S.bankSmallControl,S.buttonH-S.grid);h.back:ClearAllPoints();h.back:SetPoint("RIGHT",h.result.resultSlot,"RIGHT",-S.rowPad,S.zero)
  end
  local confirming=h.back:IsShown()
  local inset=confirming and S.rowPad or S.zero
  local anchor=confirming and "LEFT" or "TOPLEFT"
  h.result:ClearAllPoints();h.result:SetPoint(anchor,h.result.resultSlot,anchor,inset,S.zero)
  h.result:SetWidth(h:GetWidth()-(confirming and S.bankSmallControl+S.rowGap+inset+inset or S.zero))
  W.SetResult(h.result,h.result.fullText or "")
 end
end

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["RewardsPage.lua"]=true end
