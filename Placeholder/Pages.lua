local _,ns=...
local CreateFrame=ns.Errors.CreateFrame
local T,S,W,UI,M=ns.Theme,ns.Theme.s,ns.Widgets,ns.UI,ns.Model
local function place(f,y) f:SetPoint("TOPLEFT",S.zero,y);return f end
local function pageSearch(title,id,query)
 if title:lower():find(query:lower(),1,true) then return {{label=title,page=id}} end;return {}
end
local function panelFrame(parent)
 local frame=CreateFrame("Frame",nil,parent)
 W.Surface(frame,"raised")
 return frame
end
local function dashboardTile(host,title,action)
 local f=W.Button(host,"",action);f.label:Hide()
 f.title=W.PanelHeading(f,title);f.arrow=W.Chevron(f,true)
 f.copy=W.Label(f,"","small",true);f.copy:SetWordWrap(true)
 f.copy:SetPoint("TOPLEFT",f.title,"BOTTOMLEFT",S.zero,-S.rowGap)
 return f
end
local function sizeTile(f,width)
 f.copy:SetWidth(width-S.pad-S.pad)
 f.copy:SetHeight(f.copy:GetStringHeight())
 return S.rowGap+f.title:GetStringHeight()+S.rowGap+f.copy:GetHeight()+S.rowGap
end
local function homeRow(parent)
 local row=CreateFrame("Frame",nil,parent)
 row.name=W.Label(row,"","small");row.name:SetPoint("LEFT")
 row.meta=W.Label(row,"","small",true);row.meta:SetPoint("RIGHT")
 return row
end
local function professionRow(parent)
 local row=homeRow(parent)
 row.track=CreateFrame("Frame",nil,row)
 row.track:SetHeight(S.profBarH)
 row.track:SetWidth(S.bankSmallControl)
 W.RoundedPaint(row.track,"BACKGROUND",function(t)t:SetVertexColor(unpack(T.color.line))end,S.profBarRadius)
 row.fill=W.RoundedPaint(row.track,"ARTWORK",function(t)t:SetVertexColor(unpack(T.accent[2]))end,S.profBarRadius)
 row.fill:ClearAllPoints();row.fill:SetPoint("LEFT");row.fill:SetHeight(S.profBarH)
 T.OnChange(row,function()row.fill:Repaint()end)
 return row
end
local function bindProfession(row,p)
 row.data=p;row.name:SetText(p.name.."  "..p.rank.."/"..p.max)
 row.meta:SetText(p.recipes and (#p.recipes.." recipes scanned")or "Scan recipes")
 row.name:SetWidth(row.name:GetStringWidth()+S.pixel)
 row.meta:SetWidth(row.meta:GetStringWidth()+S.pixel)
 row.track:ClearAllPoints();row.track:SetPoint("LEFT",row.name,"RIGHT",S.pad,S.zero)
 row.track:SetWidth(math.max(S.pixel,row:GetWidth()-row.name:GetWidth()-row.meta:GetWidth()-S.pad-S.pad))
 local share=math.min(S.full,p.rank/math.max(S.indexBase,p.max))
 row.fill:SetWidth(math.max(S.pixel,row.track:GetWidth()*share));row.fill:SetShown(share>S.zero)
 row:SetHeight(S.sliderH)
 return S.sliderH
end
-- The list measures every activity row (thousands) with one hidden row. A
-- height depends on the text and the width only, so it is measured once.
-- A list that overflows measures at two widths, so heights are kept per width.
local activityHeights={}
local function bindActivity(row,event)
 local heights
 if not row:IsShown()then
  local width=row:GetWidth()
  heights=activityHeights[width]
  if not heights then heights={};activityHeights[width]=heights end
  local known=heights[event.text]
  if known then return known end
 end
 row.entry=event
 row.name:SetText(event.text);row.name:SetWidth(row:GetWidth()-S.buttonW);row.name:SetWordWrap(true)
 row.meta:SetText(event.time or M.Relative(event.at))
 local height=math.max(S.sliderH,row.name:GetStringHeight()+S.rowGap)
 row:SetHeight(height)
 if heights then heights[event.text]=height end
 return height
end
-- One row per bank ledger entry, kept while the window is open and filled in
-- again on every draw; a redraw of the same ledger creates no row.
local activityRows
local function newer(a,b)if a.at==b.at then return tostring(a.id)<tostring(b.id)end;return a.at>b.at end
-- The bank's rows, in order. A notice redraw reuses them until the ledger changes.
local bankRows,bankRowsStamp
local function bankActivity(fresh)
 local ledger=ns.BankLedgerClient
 local entries=ns.BankView.Entries() or {}
 local stamp=tostring(entries)..":"..#entries..":"..tostring(ledger and ledger.Print())..":"..tostring(UI.itemEpoch)
 if not fresh and bankRows and stamp==bankRowsStamp then return bankRows end
 local rows={}
 activityRows=activityRows or setmetatable({},{__mode="k"})
 local context=#entries>S.zero and ns.BankView.Context()
 for _,e in ipairs(entries)do
  local actor=e.who or e.member or e.actor or e.name or "Guild bank"
  local kind=e.kind or e.type or "Bank activity"
  local verb=T.bankKind[kind] and T.bankKind[kind].verb or kind
  local at=e.hi or e.at or S.zero
  local detail=e.copper and ns.BankView.PlainMoney(e.copper)
  if e.item and e.item>S.zero then
   local name=context.itemName and context.itemName(e.item) or "Item #"..e.item
   detail=name..(e.count and (" ×"..e.count)or "")
  end
  local row=activityRows[e]
  if not row then row={};activityRows[e]=row end
  row.id=e.id or e.ref or (actor..":"..kind..":"..at..":"..(e.item or "")..":"..(e.tab or "")..":"..(e.ordinal or ""))
  row.text=actor.." · "..verb..(detail and (" "..detail)or "");row.at=at
  rows[#rows+1]=row
 end
 table.sort(rows,newer)
 bankRows,bankRowsStamp=rows,stamp
 return rows
end
local function activity(fresh)
 local feed={}
 for _,event in ipairs(M.Home().feed)do
  local text=event.name.." · "..event.kind
  feed[#feed+1]={id=text..event.at,text=text,at=event.at}
 end
 table.sort(feed,newer)
 local rows,bank={},bankActivity(fresh)
 local i=S.indexBase
 for _,row in ipairs(bank)do
  while feed[i]and newer(feed[i],row)do rows[#rows+1]=feed[i];i=i+1 end
  rows[#rows+1]=row
 end
 while feed[i]do rows[#rows+1]=feed[i];i=i+1 end
 return rows
end
-- The bank figures and the points figures cost the most, so a notice redraw
-- computes them again only when what they are read from has changed.
local function bankStamp(points,minute)
 local count,revs,ats=S.zero,S.zero,S.zero
 local dataset=ns.Sync.datasets.bank
 for _,r in pairs(dataset and dataset.records or {})do count=count+1;revs=revs+(r.rev or S.zero);ats=ats+(r.at or S.zero)end
 local ledger=ns.BankLedgerClient
 return count..":"..revs..":"..ats..":"..tostring(ledger and ledger.Print())..":"..tostring(UI.itemEpoch)..":"..tostring(points)..":"..minute
end
local function activityStamp()
 local ledger=ns.BankLedgerClient
 return tostring(ledger and ledger.Print())..":"..tostring(UI.itemEpoch)..":"..tostring(M.feed)..":"..#M.feed
end
local function className(class)
 local names=LOCALIZED_CLASS_NAMES_MALE
 return names and names[class] or class:sub(1,1)..class:sub(S.officerSecond):lower()
end
local function rosterLine(guild)
 if guild.online==S.zero then return "Nobody is online." end
 local parts={}
 table.sort(guild.onlineNames,function(a,b)return a.name<b.name end)
 for i=1,math.min(#guild.onlineNames,S.homeOnlineNames)do
  local member=guild.onlineNames[i]
  parts[i]=T.InkText(member.name,T.Class(member.class))
 end
 local more=guild.online-#parts
 return "Online now: "..table.concat(parts,", ")..(more>0 and (" +"..more.." more")or "")
end
UI.RegisterPage{
 id="home",title="Home",icon=T.icon.home,order=T.order.home,
 build=function(h)
  h.empty=W.StatusLine(h,S.contentW)
  h.empty.icon:Hide();h.empty.icon=W.Logo(h.empty,T.media.logo.glyph128,T.type.small,true);h.empty.icon:SetPoint("LEFT",S.rowPad,S.zero)
  h.empty.action=W.Button(h.empty,"Tell the guild",M.TellGuild,true);h.empty.action:SetPoint("RIGHT",-S.rowPad,S.zero)

  h.glance=dashboardTile(h,"Guild at a glance",function()UI.SelectPage("members")end)
  h.glance.copy:SetFont(T.font.display,T.type.points,"")
  h.glance.copy:SetTextColor(unpack(T.color.text))
  h.glance.classes=CreateFrame("Frame",nil,h.glance);h.glance.classes:SetHeight(S.profBarH)
  h.glance.classes:SetPoint("TOPLEFT",h.glance.copy,"BOTTOMLEFT",S.zero,-S.rowGap)
  h.glance.bars={}
  h.glance.legend=W.Label(h.glance,"","small");h.glance.legend:SetWordWrap(true);h.glance.legend:SetPoint("TOPLEFT",h.glance.classes,"BOTTOMLEFT",S.zero,-S.rowGap)
  h.glance.people=W.Label(h.glance,"","small",true);h.glance.people:SetWordWrap(true)
  h.glance.people:SetPoint("TOPLEFT",h.glance.legend,"BOTTOMLEFT",S.zero,-S.rowGap)

  h.professionTile=dashboardTile(h,"My professions",function()ns.ProfessionView.Jump(nil,nil)end)
  h.professionTile.arrow:Hide()
  h.professions=W.Label(h.professionTile,"","small",true)
  h.professions:SetPoint("TOPRIGHT",-S.pad,-S.rowPad)
  h.professionList=W.WholeList(h.professionTile,professionRow,bindProfession,W.RowIdentity)
  h.professionTile.copy:SetText("Open a profession to scan your recipes.")

  h.bankTile=dashboardTile(h,"Guild bank",function()UI.SelectPage("bank")end)
  h.myPoints=dashboardTile(h,"My points",function()ns.MemberPoints.Jump()end)
  h.needs=dashboardTile(h,"What needs me",function()
   if ns.Officers.Entitled()then UI.SelectPage("officers")else ns.ProfessionView.Jump(nil,nil)end
  end)
  h.nextEvent=dashboardTile(h,"Next event",function()if h.nextEvent.row then ns.CalendarPage.Jump(h.nextEvent.row)end end)
  h.invitation=dashboardTile(h,"Personal invitation",function()if h.invitation.row then ns.CalendarPage.Jump(h.invitation.row)end end)
  h.nextEvent:Hide();h.invitation:Hide()
  h.activity=panelFrame(h)
  h.activity.title=W.PanelHeading(h.activity,"Recent activity")
  h.activity.list=W.WholeList(h.activity,homeRow,bindActivity,W.RowIdentity)
  h.activity.copy=W.Label(h.activity,"No activity yet. Open the guild bank to share its latest activity.","small",true)
  h.activity.copy:SetPoint("TOPLEFT",h.activity.title,"BOTTOMLEFT",S.zero,-S.rowGap)
 end,
 refresh=function(h)
  if W.Blocked()then return end
  -- A notice redraw (UI.paced) with the same data in the same minute changes nothing.
  local paced=UI.paced==GetTime()
  local minute=math.floor(GetServerTime()/S.bankMinute)
  if paced and h.seen==UI.revision and h.minute==minute then h.skipLayout=true;return end
  h.seen,h.minute,h.skipLayout=nil,minute,nil
  local revision=UI.revision
  local home=M.Home()
  h.empty.message:SetText((home.first or home.empty)and "You're the first one here · invite your guild."or "Share the addon with your guild.")
  local guild=M.GuildAtGlance();h.glance.data=guild
  h.glance.copy:SetText(guild.online.." online  /  "..ns.PointsGuide.Count(guild.total,"member"))
  h.glance.people:SetText(rosterLine(guild))
  local classes={}
  for class in pairs(guild.classes)do classes[#classes+1]=class end
  table.sort(classes,function(a,b)
   if guild.classes[a]==guild.classes[b]then return a<b end
   return guild.classes[a]>guild.classes[b]
  end)
  local legend={}
  for _,bar in ipairs(h.glance.bars)do bar:Hide()end
  for i,class in ipairs(classes)do
   local bar=h.glance.bars[i]
   if not bar then bar=W.Texture(h.glance.classes);h.glance.bars[i]=bar end
   bar.share=guild.classes[class]/math.max(S.indexBase,guild.total)
   bar:SetVertexColor(unpack(T.Class(class)));bar:Show()
   if i<=S.homeClassLegend then legend[#legend+1]=T.InkText(className(class),T.Class(class)).." "..guild.classes[class] end
  end
  h.glance.legend:SetText(table.concat(legend,"  ·  "))
  local covered,shared=ns.ProfessionView.Summary()
  h.professions:SetText(covered.." professions  ·  "..shared.." sharing")
  local own=ns.ProfessionView.Member(ns.Sync.me);h.professionRows=own and own.professions or {}
  h.professionTile.copy:SetShown(#h.professionRows==S.zero)
  -- Held while the page is shown, so the client does not collect and copy it again.
  local points=ns.MemberPoints.State();h.points=points
  local stamp=bankStamp(points,minute)
  if not paced or h.bankStamp~=stamp then
   local bank=ns.BankView.HomeData()
   h.bankTile.copy:SetText(bank.gold and (ns.BankView.PlainMoney(bank.gold)..
    (bank.top and ("  ·  Top donor "..bank.top.name)or ""))or "No scan yet. Open the guild bank.")
   h.bankStamp=stamp
  end
  local entitled=ns.Officers.Entitled()
  if not paced or not points or h.pointsDrawn~=points or h.pointsMinute~=minute or h.pointsEntitled~=entitled then
  h.pointsDrawn,h.pointsMinute,h.pointsEntitled=points,minute,entitled
  if ns.MemberPoints.Started(points) then
   local balance=ns.Points.Balance(points,ns.Sync.me);local affordable=S.zero
   local now=GetServerTime()
   for item,rule in pairs(ns.Points.Rules(points).rewards)do
    local price=ns.Points.PriceNow(points,ns.Sync.me,item,S.indexBase,now)
    local usage=ns.Points.WeeklyUsage(points,ns.Sync.me,item,now)
    if price and price.affordable and (rule.limit==S.zero or usage.reward<rule.limit)then affordable=affordable+1 end
   end
   h.myPoints.copy:SetText(ns.MemberPoints.Number(balance.available).." available  ·  "..ns.PointsGuide.Count(affordable,"affordable reward"))
  else h.myPoints.copy:SetText("Points are not started yet. Open My points.")end
  local badges=entitled and points and ns.Points.Badges(points)
 if badges and ns.MemberPoints.Started(points)then
   h.needs.copy:SetText((badges.openRequests>S.zero or badges.reviewItems>S.zero)and
    (ns.PointsGuide.Count(badges.openRequests,"open request").."  ·  "..ns.PointsGuide.Count(badges.reviewItems,"review item"))
    or "Nothing pending. Open Officers to review.")
  else
   h.needs.copy:SetText(entitled and "Open Officers to check points setup."or "Open your professions to share recipes.")
  end
  end
  local calendar=ns.CalendarClient
  local nextEvent=calendar and calendar.Next()
  local invitations=calendar and calendar.Unanswered()or {}
  local invitation=invitations[1]
  local function showEvent(tile,event,extra)
   tile.row=event;tile:SetShown(event~=nil)
   if not event then return end
   local D=ns.CalendarTime
   tile.copy:SetText(event.title.." · "..D.Day(event.at+event.offset).." · "..D.Label(event.at,event.offset).." · "..extra)
  end
  local nextStatus=nextEvent and calendar.Status(nextEvent.event)
  if nextEvent and nextEvent.event.status=="live" and calendar.SignupStatus then nextStatus=calendar.SignupStatus(nextEvent)end
  showEvent(h.nextEvent,nextEvent,nextStatus)
  -- If the next event is already the only invitation, its status supplies the Home notice.
  if #invitations==1 and nextEvent and invitation.id==nextEvent.id then invitation=nil end
  showEvent(h.invitation,invitation,invitation and (calendar.Status(invitation.event)..(#invitations>1 and (" · "..#invitations.." unanswered")or "")))
  local feed=activityStamp()
  if not paced or not h.activities or h.activityStamp~=feed then h.activities=activity(not paced);h.activityStamp=feed end
  -- A draw the player or the window asked for measures the rows afresh.
  if not paced then activityHeights={}end
  h.activity.copy:SetShown(#h.activities==0)
  h.seen=revision
 end,
 search=function(q)return pageSearch("Home","home",q)end,
}
UI.pages.home.layout=function(h)
 if h.skipLayout then h.skipLayout=nil;return end
 local L=ns.Layout
 local width=h:GetWidth()
 local half=(width-S.rowGap)*S.half
 local third=(width-S.rowGap-S.rowGap)/S.officerThird
 local function p(name,f,height)
  local panel=L.Panel(h,name,f)
  panel.height=height
  return panel
 end
 local function fixedRow(...)
  local row={...};local height=S.zero
  for _,panel in ipairs(row)do height=math.max(height,panel.height)end
  row.maxH=height
  return row
 end
 h.empty.message:SetWidth(width-S.buttonW-S.pad-S.badge-S.rowPad)
 local glance=sizeTile(h.glance,half)
 local g=h.glance
 local inner=half-S.pad-S.pad;local cursor=S.zero
 g.legend:SetWidth(inner);g.people:SetWidth(inner)
 local classH=g.legend:GetText()~="" and (S.profBarH+S.rowGap+g.legend:GetStringHeight()+S.rowGap)or S.zero
 g.classes:SetShown(classH>0);g.legend:SetShown(classH>0)
 for _,bar in ipairs(g.bars)do if bar:IsShown()then
  local w=inner*bar.share
  bar:ClearAllPoints();bar:SetPoint("TOPLEFT",g.classes,"TOPLEFT",cursor,S.zero);bar:SetSize(w,S.profBarH);cursor=cursor+w
 end end
 g.people:ClearAllPoints();g.people:SetPoint("TOPLEFT",g.copy,"BOTTOMLEFT",S.zero,-S.rowGap-classH)
 glance=glance+classH+S.rowGap+g.people:GetStringHeight()

 local professionTop=S.rowGap+h.professionTile.title:GetStringHeight()+S.rowGap
 local professionCount=#(h.professionRows or {})
 local professionH=professionCount>0 and (professionTop+math.min(S.homeProfessionRows,professionCount)*S.sliderH+S.rowGap)or sizeTile(h.professionTile,half)
 local activityTop=S.rowGap+h.activity.title:GetStringHeight()+S.rowGap
 local activityRow={p("Recent activity",h.activity),minH=activityTop+S.homeActivityMin+S.rowGap}
 if #(h.activities or {})==0 then activityRow.maxH=activityTop+h.activity.copy:GetStringHeight()+S.rowGap end
 local rows={
  L.Fixed(p("Guild invitation",h.empty),S.buttonH+S.rowGap+S.rowGap),
  fixedRow(p("Guild at a glance",g,glance),p("My professions",h.professionTile,professionH)),
  fixedRow(p("Guild bank",h.bankTile,sizeTile(h.bankTile,third)),p("My points",h.myPoints,sizeTile(h.myPoints,third)),p("What needs me",h.needs,sizeTile(h.needs,third))),
 }
 for _,tile in ipairs({h.nextEvent,h.invitation})do
  if tile:IsShown()then rows[#rows+1]=L.Fixed(p(tile.title:GetText(),tile),sizeTile(tile,width))end
 end
 rows[#rows+1]=activityRow
 L.Render(h,rows)
 L.Place(h.professionList,h.professionTile,S.pad,professionTop,inner,math.max(S.pixel,professionH-professionTop-S.rowGap))
 h.professionList:Refresh(h.professionRows or {},nil,ns.Sync.me)
 L.Place(h.activity.list,h.activity,S.pad,activityTop,width-S.pad-S.pad,math.max(S.pixel,h.activity:GetHeight()-activityTop-S.rowGap))
 -- The same rows in the same space keep their measured heights: a notice redraw
 -- only fills the visible ones again (their "5 min ago").
 local list=h.activity.list
 if UI.paced==GetTime()and not list.released and list.rows==h.activities and list.measuredWidth==list:GetWidth()and list.measuredHeight==list:GetHeight()then list:Render()
 else list:Refresh(h.activities or {},nil,"Guild activity")end
end

local memberState={sort="Name",presence="Everyone",mode="Cards"}
ns.MemberState=memberState
local function refreshMembers() if UI.active=="members" then UI.PageCall(UI.pages.members,"refresh",UI.built.members) end end
local function memberChoices(values)
 local options={}
 for _,value in ipairs(values)do options[#options+1]={value=value,label=value}end
 return options
end
local function memberMenu(host,key,options,width,columns)
 return W.MenuChoice(host.toolbar,options,function()return memberState[key] or "All classes"end,
  function(value)
   if key=="class" and value=="All classes" then value=nil end
   memberState[key]=value;refreshMembers()
  end,width,columns)
end
local function memberAvailability(member)
 if member.online and member.zone and member.zone~="" then return member.zone end
 if member.online then return "Online now" end
 if member.seen then return M.Relative(member.seen) end
 return ""
end
local memberColumns={"Name","Level","Class","Rank","Zone / last seen","Professions","Points"}
local memberColumnWeight=S.zero
for _,weight in ipairs(S.memberColumnWeights)do memberColumnWeight=memberColumnWeight+weight end
local function memberCells(row,heading)
 row.cells={}
 for i,title in ipairs(memberColumns)do
  local text=W.Label(row,heading and title or "",heading and "caps" or "small",heading)
  text:SetWordWrap(false);text:SetMaxLines(S.indexBase)
  row.cells[i]=text
 end
end
local function placeMemberCells(row,width,points)
 local total=memberColumnWeight-(points and S.zero or S.memberColumnWeights[#memberColumns])
 local x=S.rowGap
 local inner=width-S.rowGap-S.rowGap
 for i,weight in ipairs(S.memberColumnWeights)do
  local text=row.cells[i]
  local w=inner*weight/total
  local indent=i==S.indexBase and S.memberNameInset or S.rowGap
  text:ClearAllPoints();text:SetPoint("LEFT",row,"LEFT",x+indent,S.zero)
  text:SetWidth(w-indent-S.grid);text:SetShown(i<#memberColumns or points)
  x=x+w
 end
end
local function memberTableRow(parent)
 local row=CreateFrame("Button",nil,parent)
 row:SetHeight(S.memberDense)
 W.Surface(row,"raised",false,S.rowPad)
 memberCells(row)
 row.measure=W.Label(row,"","small");row.measure:Hide()
 row.name=row.cells[1];row.name.gameName=true
 row.dot=W.Texture(row);row.dot:SetSize(S.dot,S.dot);row.dot:SetPoint("LEFT",S.rowPad,S.zero);W.Mask(row,row.dot,true)
 row.mark=W.Symbol(row,"check",S.iconSmall);row.mark:SetPoint("LEFT",S.rowPad+S.dot+S.grid,S.zero)
 T.OnChange(row.mark,function()row.mark:SetVertexColor(unpack(T.accent[2]))end)
 row:SetScript("OnClick",function(self)UI.OpenMember(self.member)end)
 return row
end
local function bindMemberTable(row,member,snapshot)
 row.member=member
 local professions=table.concat(snapshot.professions[member.name] or {},", ")
 local balance=snapshot.points and ns.MemberPoints.Number(ns.Points.Balance(snapshot.points,member.name).available)
 local class=member.className or M.ClassName(member.class)
 local values={member.name,member.level or "",class,member.rank or "",memberAvailability(member),professions,balance or ""}
 placeMemberCells(row,row:GetWidth(),snapshot.points)
 for i,text in ipairs(row.cells)do
  text:SetText(values[i])
  if text:GetStringWidth()>text:GetWidth() then ns.ProfessionView.WordText(text,row.measure,values[i],S.profNameLines)end
 end
 row.name:SetTextColor(unpack(T.Class(member.class)))
 row.dot:SetVertexColor(unpack(member.online and T.color.online or T.color.dim))
 row.mark:SetShown(member.addon~=nil or member.hasAddon==true)
 local facts={member.name,table.concat({class,member.rank or "",memberAvailability(member)}," · ")}
 if member.addon then facts[#facts+1]="With addon · v"..member.addon
 elseif member.hasAddon then facts[#facts+1]="With addon"end
 if professions~="" then facts[#facts+1]=professions end
 W.Tip(row,table.concat(facts,"\n"))
end
local function memberCardRow(parent)
 local row=CreateFrame("Frame",nil,parent);row:SetHeight(S.memberCard);row.cards={}
 return row
end
local function bindMemberCards(row,members,columns)
 local width=(row:GetWidth()-S.rowGap*(columns-S.indexBase))/columns
 for i,member in ipairs(members)do
  local card=row.cards[i]
  if not card then
   card=W.Member(row);row.cards[i]=card
  end
  ns.Layout.Place(card,row,(i-S.indexBase)*(width+S.rowGap),S.zero,width,S.memberCard)
  card:Refresh(member);card:Show()
 end
 for i=#members+S.indexBase,#row.cards do row.cards[i]:Hide()end
end
local function memberCardIdentity(row,index,anchor)
 if anchor then for _,member in ipairs(row)do if member.name==anchor then return anchor end end end
 return row[1].name
end
local function memberProfessions()
 local names,V={},ns.ProfessionView
 if not V then return names end
 local records,ctx=V.Records(),V.Context()
 for _,profession in ipairs(ns.Professions.Catalogue(records,ctx))do
  for _,crafter in ipairs(ns.Professions.Crafters(records,ctx,profession.line))do
   local mine=names[crafter.name] or {};names[crafter.name]=mine;mine[#mine+1]=profession.name
  end
 end
 return names
end
UI.RegisterPage{
 id="members",title="Members",icon=T.icon.members,order=T.order.members,
 build=function(host)
  host.toolbar=CreateFrame("Frame",nil,host)
  host.mode=W.Segmented(host.toolbar,{"Cards","List"},function()return memberState.mode end,function(v)memberState.mode=v;refreshMembers()end,S.memberModeW)
  host.presence=memberMenu(host,"presence",memberChoices({"Everyone","Online","With addon"}),S.memberChoiceW)
  local classes={{value="All classes",label="All classes"}}
  for class in pairs(RAID_CLASS_COLORS)do classes[#classes+1]={value=class,label=M.ClassName(class)}end
  table.sort(classes,function(a,b)return a.label<b.label end)
  host.class=memberMenu(host,"class",classes,S.memberClassW,S.classColumns);host.classMenu=host.class.menu
  host.sort=memberMenu(host,"sort",memberChoices({"Name","Level","Rank","Last seen"}),S.memberChoiceW)
  for _,control in ipairs({host.presence,host.class,host.sort})do
   control:HookScript("OnClick",function()
    for _,other in ipairs({host.presence,host.class,host.sort})do if other~=control then other.menu:Hide()end end
   end)
  end
  W.Tip(host.sort,"Sort guild members")
  host.count=W.Label(host.toolbar,"","small",true);host.count:SetPoint("RIGHT",-S.rowPad,S.zero)
  host.area=CreateFrame("Frame",nil,host)
  host.grid=W.WholeList(host.area,memberCardRow,bindMemberCards,memberCardIdentity,S.memberCardExtent)
  host.tableHead=CreateFrame("Frame",nil,host.area)
  W.Surface(host.tableHead,"overlay",false,S.rowPad);memberCells(host.tableHead,true)
  host.list=W.WholeList(host.area,memberTableRow,bindMemberTable,function(row)return row.name end,S.memberDenseExtent)
  host.list.OnRowsSized=function(list)
   host.tableHead:SetWidth(list.rowWidth)
   placeMemberCells(host.tableHead,list.rowWidth,list.snapshot and list.snapshot.points)
  end
  host.empty=W.Empty(host.area,"No members match","Try everyone or all classes.","Clear filters",function()
   memberState.presence="Everyone";memberState.class=nil;refreshMembers()
  end)
 end,
 refresh=function(host)
  local members,totals=M.GuildMembers(memberState)
  host.members=members;host.totals=totals
  host.count:SetText(string.format("%d %s · %d online · %d with the addon",totals.members,totals.members==1 and "member" or "members",totals.online,totals.addon))
  for _,control in ipairs({host.mode,host.presence,host.class,host.sort})do control:Refresh()end
  local list=memberState.mode=="List"
  host.grid:SetShown(not list and #members>0);host.list:SetShown(list and #members>0)
  host.tableHead:SetShown(list and #members>0);host.empty:SetShown(#members==0)
  host.empty.button:SetShown(totals.members>0)
  host.empty.headline:SetText(totals.members==0 and "Waiting for the guild roster" or "No members match")
  host.empty.copy:SetText(totals.members==0 and "Guild members will appear here." or "Try everyone or all classes.")
  local points=not W.Blocked() and ns.MemberPoints and ns.MemberPoints.State()
  host.memberSnapshot={points=points and ns.MemberPoints.Started(points) and points,professions=list and memberProfessions() or {}}
 end,
 search=function(q)
  local out={}
  for _,m in ipairs(M.GuildMembers())do
   if (m.name.." "..m.class):lower():find(q:lower(),1,true) then
    local member=m;out[#out+1]={label=m.name,select=function()UI.OpenMember(member)end}
   end
  end
  return out
 end,
}
local preferenceKeys={"minimap","toasts","shareProfessions","shareBank","pointsTooltips","reduceMotion"}
UI.RegisterPage{
 id="settings",title="Settings",icon=T.icon.settings,order=T.order.settings,
 build=function(h)
  h.appearance=panelFrame(h);h.preferences=panelFrame(h);h.about=panelFrame(h);h.diagnostics=panelFrame(h)
  W.PanelHeading(h.appearance,"Appearance")
  W.PanelHeading(h.preferences,"Preferences")
  W.PanelHeading(h.about,"About")
  W.PanelHeading(h.diagnostics,"Diagnostics")
  h.swatches={}
  for _,name in ipairs(T.presetOrder)do
   local b=W.Button(h.appearance,name:gsub("^%l",string.upper),function()UI.SetAccent(name)end)
   b:SetWidth(S.chipW);h.swatches[name]=b
   local sample=CreateFrame("Frame",nil,b);sample:SetSize(S.pad,S.pad);sample:SetPoint("LEFT",S.rowPad,S.zero)
   W.Gradient(sample,"ARTWORK",T.presets[name])
   b.presetMark=W.Symbol(b,"check",T.type.small);b.presetMark:SetPoint("RIGHT",-S.rowPad,S.zero)
  end
  h.scaleLabel=W.Label(h.appearance,"Window scale","small")
  h.slider=W.Slider(h.appearance,function()return UI.db.scale end,UI.SetScale)
  local function switch(key,label,get,set)
   h[key]=W.Toggle(h.preferences,label,get,set)
  end
  switch("minimap","Minimap button",function()return not UI.db.minimap.hide end,UI.SetMinimap)
  switch("toasts","Online notifications",function()return UI.db.toasts end,function(v)
   UI.db.toasts=v;if not v then ns.Toast.Cancel()end
  end)
  switch("shareProfessions","Share professions",function()return UI.db.shareProfessions~=false end,function(v)
   UI.db.shareProfessions=v;ns.Prof.SettingChanged()
  end)
  switch("shareBank","Share bank scans",function()return UI.db.shareBankScans~=false end,function(v)
   UI.db.shareBankScans=v;ns.BankClient.SettingChanged()
   if ns.BankLedgerClient then ns.BankLedgerClient.SettingChanged()end
  end)
  switch("pointsTooltips","Points on item tooltips",function()return UI.db.pointsTooltips~=false end,function(v)UI.db.pointsTooltips=v end)
  switch("reduceMotion","Reduce motion this session",function()return W.reduceMotion end,function(v)
   W.reduceMotion=v
   if v then W.StopAnimations()else W.CursorBlink(UI.cursor)end
  end)
  if ns.PointsSettings then ns.PointsSettings.BuildLink(h)end
  h.aboutLogo=W.Wordmark(h.about,T.media.logo.wordmark,S.aboutLogoH)
  T.OnChange(h.aboutLogo,function()h.aboutLogo:SetVertexColor(unpack(T.AboutInk()))end)
  h.aboutCopy=W.Label(h.about,"Version "..ns.VERSION.." · Guild tools for WoW Forever","small",true)
  h.webLinkRule=W.Texture(h.about)
  h.webLinkRule:SetVertexColor(unpack(T.color.line))
  h.webLinkTitle=W.Label(h.about,"Web link","title")
  h.webLinkCopy=W.Label(h.about,"","small",true)
  h.webLinkCopy:SetWordWrap(true)

  h.errorCount=W.Label(h.diagnostics,"","small",true)
  h.errorCopy,h.errorViewport=W.CopyField(h.diagnostics,S.contentW,S.diagnosticsCopyH)
  h.errorCopy.fieldLabel=h.errorCount
  h.errorCopy.flushEdit=function()UI.RequestRefresh()end
  h.errorCopy:SetScript("OnEditFocusGained",function(self)self:HighlightText()end)
  h.errorCopy:SetScript("OnTextChanged",function(self)if not self:HasFocus() and self.SetCursorPosition then self:SetCursorPosition(0)end end)
  h.clearErrors=W.Button(h.diagnostics,"Clear",function()
   h.errorCopy:ClearFocus();ns.Errors.Clear();UI.Refresh()
  end)
  h.clearErrors:SetWidth(S.bankSmallControl)
 end,
 refresh=function(h)
  h.webLinkCopy:SetText(ns.BridgeClient and ns.BridgeClient.ClaimText() or "Wait for your guild roster to link.")
  h.errorCount:SetText(ns.PointsGuide.Count(ns.Errors.Count(),"recorded error").." · Select to copy")
  W.FieldText(h.errorCopy,ns.Errors.Text())
  if ns.PointsSettings then ns.PointsSettings.Refresh(h)end
  for _,key in ipairs(preferenceKeys)do h[key]:Refresh()end
  h.slider:SetValue(UI.db.scale)
  for name,b in pairs(h.swatches)do b.presetMark:SetShown(T.preset==name)end
 end,
 search=function(q)
  local out={}
  for _,label in ipairs({"Accent","Window scale","Minimap button","Online notifications","Share professions","Share bank scans","Points on item tooltips","Reduce motion","About","Web link","Diagnostics"})do
   if label:lower():find(q:lower(),1,true)then out[#out+1]={label=label}end
  end
  return out
 end,
}

UI.pages.members.layout=function(h)
 local L=ns.Layout
 local toolbar=L.Panel(h,"Member controls",h.toolbar)
 local panel=L.Panel(h,"Guild members",h.area)
 local width=h:GetWidth()
 if UI.drawer and UI.drawer:IsShown()then width=width-S.drawerW-S.rowGap end
 panel.width=width
 local body={panel}
 h.layoutException=nil
 if h.empty:IsShown()then
  body.maxH=h.empty:FitHeight(width)
  h.layoutException="The empty roster state fits its copy."
 end
 L.Render(h,{L.Fixed(toolbar,S.buttonH),body})
 local x=S.zero
 for _,control in ipairs({h.mode,h.presence,h.class,h.sort})do
  L.Place(control,h.toolbar,x,S.zero,control:GetWidth(),S.buttonH)
  x=x+control:GetWidth()+S.rowGap
 end
 local members=h.members or {}
 local height=h.area:GetHeight()
 local subject=memberState.presence..":"..tostring(memberState.class)..":"..memberState.sort
 if h.list:IsShown()then
  L.Place(h.tableHead,h.area,S.zero,S.zero,width,S.buttonH)
  L.Place(h.list,h.area,S.zero,S.buttonH+S.rowGap,width,height-S.buttonH-S.rowGap)
  h.list:Refresh(members,h.memberSnapshot,subject)
 elseif h.grid:IsShown()then
  local function columns(w)return math.max(S.indexBase,math.floor((w+S.rowGap)/(S.cardW+S.rowGap)))end
  local count=columns(width)
  if math.ceil(#members/count)*S.memberCardExtent>height+S.half then
   count=columns(width-S.hitMin-S.rowGap)
  end
  local groups={}
  for i,member in ipairs(members)do
   local row=math.ceil(i/count)
   groups[row]=groups[row] or {};groups[row][#groups[row]+1]=member
  end
  h.grid.columns=count
  L.Place(h.grid,h.area,S.zero,S.zero,width,height)
  h.grid:Refresh(groups,count,subject)
 end
end
UI.pages.settings.layout=function(h)
 local L=ns.Layout
 local width=h:GetWidth()
 local top=S.rowGap+T.type.title+S.rowGap
 local appearanceHeight=top+S.buttonH+S.rowGap+S.sliderH+S.rowGap
 local hasLink=h.pointsSetup and h.pointsSetup:IsShown()
 local preferencesHeight=top+S.officerThird*(S.buttonH+S.rowGap)
 local linkTop=top+S.aboutLogoH+S.rowGap+h.aboutCopy:GetStringHeight()+S.rowGap+S.rowGap
 local aboutWeight,diagnosticsWeight=S.officerSecond,S.officerThird
 local aboutWidth=(width-S.rowGap)*aboutWeight/(aboutWeight+diagnosticsWeight)
 h.webLinkCopy:SetWidth(aboutWidth-S.pad-S.pad)
 local aboutHeight=linkTop+T.type.title+S.rowGap+h.webLinkCopy:GetStringHeight()+S.rowGap
 local diagnosticsHeight=top+S.buttonH+S.rowGap+S.diagnosticsCopyH+S.rowGap
 local function p(name,frame,weight,height)
  local panel=L.Panel(h,name,frame,weight)
  panel.height=height
  return panel
 end
 L.Render(h,{
  L.Fixed(p("Appearance",h.appearance),appearanceHeight),
  L.Fixed(p("Preferences",h.preferences),preferencesHeight),
  {p("About",h.about,aboutWeight,aboutHeight),p("Diagnostics",h.diagnostics,diagnosticsWeight,diagnosticsHeight),maxH=math.max(aboutHeight,diagnosticsHeight)},
 })
 for i,name in ipairs(T.presetOrder)do L.Place(h.swatches[name],h.appearance,S.pad+(i-1)*(S.chipW+S.gap),top,S.chipW,S.buttonH)end
 local scaleTop=top+S.buttonH+S.rowGap
 L.Place(h.slider,h.appearance,S.pad+S.chipW,scaleTop,S.sliderW,S.sliderH)
 h.scaleLabel:ClearAllPoints();h.scaleLabel:SetPoint("LEFT",h.slider,"LEFT",-S.chipW,S.zero)
 local column=(width-S.pad-S.pad)*S.half
 for i,key in ipairs(preferenceKeys)do
  L.Place(h[key],h.preferences,S.pad+((i-1)%S.officerSecond)*column,top+math.floor((i-1)*S.half)*(S.buttonH+S.rowGap),S.toggleW,S.buttonH)
 end
 if hasLink then
  h.pointsSetup:ClearAllPoints();h.pointsSetup:SetPoint("TOPRIGHT",h.preferences,"TOPRIGHT",-S.pad,-S.rowGap)
 end
 h.aboutLogo:ClearAllPoints();h.aboutLogo:SetPoint("TOPLEFT",S.pad,-top)
 h.aboutCopy:ClearAllPoints();h.aboutCopy:SetPoint("TOPLEFT",h.aboutLogo,"BOTTOMLEFT",S.zero,-S.rowGap)
 L.Place(h.webLinkRule,h.about,S.pad,linkTop-S.rowGap,h.about:GetWidth()-S.pad-S.pad,S.pixel)
 h.webLinkTitle:ClearAllPoints();h.webLinkTitle:SetPoint("TOPLEFT",h.about,"TOPLEFT",S.pad,-linkTop)
 h.webLinkCopy:ClearAllPoints();h.webLinkCopy:SetPoint("TOPLEFT",h.webLinkTitle,"BOTTOMLEFT",S.zero,-S.rowGap)
 h.errorCount:ClearAllPoints();h.errorCount:SetPoint("LEFT",h.clearErrors,"LEFT",S.bankSmallControl+S.rowGap,S.zero)
 h.clearErrors:ClearAllPoints();h.clearErrors:SetPoint("TOPLEFT",S.pad,-top)
 L.Place(h.errorViewport,h.diagnostics,S.pad,top+S.buttonH+S.rowGap,h.diagnostics:GetWidth()-S.pad-S.pad,S.diagnosticsCopyH)
 h.errorViewport:Layout(false)
end

UI.pages.home.release=function(h)
 h.points,h.pointsDrawn,h.bankStamp,h.seen,h.skipLayout=nil,nil,nil,nil,nil
 h.activities=nil;h.professionRows=nil;activityRows,bankRows=nil,nil;activityHeights={}
 if h.glance then h.glance.data=nil end
 if h.nextEvent then h.nextEvent.row=nil end
 if h.invitation then h.invitation.row=nil end
end
UI.pages.members.release=function(host)host.members=nil;host.totals=nil;host.memberSnapshot=nil end

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["Pages.lua"]=true end
