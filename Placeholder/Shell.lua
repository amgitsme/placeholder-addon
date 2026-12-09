local _,ns=...
local CreateFrame=ns.Errors.CreateFrame
local C_Timer=ns.Errors.Timer
local T,S,W=ns.Theme,ns.Theme.s,ns.Widgets
local UI={pages={},ordered={},built={},query="",groups={},results={},selection=1};ns.UI=UI
function UI.Init(db)
 ns.DB=db
 db.ui=db.ui or {};UI.db=db.ui
 local d=UI.db;d.accent=d.accent or "violet";d.scale=d.scale or S.scaleDefault;d.minimap=d.minimap or {hide=false};d.minimap.lock=true
 if d.toasts==nil then d.toasts=true end
 d.lastSeen=d.lastSeen or {};T.SetAccent(d.accent)
end
-- Hide every partial child and region before displaying a failed page.
function UI.PageError(host)
 host.pageFailed=true
 if UI.guide and UI.guide.placeholderPage==host then UI.CloseGuide()end
 for _,child in ipairs({host:GetChildren()})do child:Hide()end
 if host.GetRegions then for _,region in ipairs({host:GetRegions()})do region:Hide()end end
 if not host.errorState then
  host.errorState=W.Label(host,host.loadError or "this page hit an error","body")
  host.errorState:SetWidth(host:GetWidth()-S.pad-S.pad);host.errorState:SetWordWrap(true)
  host.errorState:SetPoint("TOPLEFT",S.pad,host.opaqueCover and -S.rowGap or S.zero)
 end
 host.errorState:Show()
 if host.opaqueCover then host.opaqueCover:Show()end
 UI.RestoreWindow()
end
function UI.PageCall(page,kind,host)
 if host.pageFailed then ns.Errors.Call("page:error-state",UI.PageError,host);return false end
 if kind=="refresh" then host.released=nil;host.drawn=true;UI.SizeContent(host)
 elseif kind~="build"and host.released then UI.Held(host)end
 local previous=UI.pageHost;UI.pageHost=host
 local ok=ns.Errors.Call("page:"..page.id..":"..kind,page[kind],host)
 if kind=="refresh"then host.drawnRevision=ok and UI.revision or nil;host.drawnAt=GetTime()end
 if ok and kind=="refresh"and page.layout and not W.Blocked()then ok=ns.Errors.Call("page:"..page.id..":layout",page.layout,host)end
 UI.pageHost=previous
 if not ok or host.pageFailed then ns.Errors.Call("page:error-state",UI.PageError,host);return false end
 return true
end
function UI.SizeContent(host)
 if not UI.frame then return end
 local extra=(UI.heroHeight or S.hero)-S.hero
 local w=UI.frame:GetWidth()-S.contentX-S.inset
 local h=UI.frame:GetHeight()-S.contentTop-S.header-extra-S.inset
 UI.content:SetSize(w,h);if host then host:SetSize(w,h)end
end
function UI.Relayout()
 if UI.reflowing or not UI.frame or W.Blocked()then return end
 UI.reflowing=true
 local page=UI.pages[UI.active];local host=UI.built[UI.active]
 UI.SizeContent(host)
 if host and page and page.layout then UI.PageCall(page,"layout",host)end
 if UI.guide and UI.guide:IsShown()and not ns.Errors.Call("guide:reflow",ns.PointsSettings.Layout,UI.guide)then UI.CloseGuide()end
 if UI.drawer and UI.drawer:IsShown()then ns.Layout.DrawerContent(UI.drawer)end
 if UI.searchOverlay and UI.searchOverlay:IsShown()then ns.Layout.SearchOverlay(UI.searchOverlay,UI.searchOverlay.rowCount or S.zero)end
 UI.reflowing=nil
 UI.RestoreWindow()
end
function UI.RegisterPage(page)
 assert(type(page.id)=="string" and not UI.pages[page.id],"unique page id required")
 assert(type(page.build)=="function" and type(page.refresh)=="function","page build/refresh required")
 UI.pages[page.id]=page;UI.ordered[#UI.ordered+1]=page
 table.sort(UI.ordered,function(a,b) if a.order==b.order then return a.id<b.id end;return a.order<b.order end)
 if UI.frame then UI.BuildRail() end
 return page
end
-- Keep the shell and selected surface drawable even if a layer ended out of order.
function UI.RestoreWindow()
 if not UI.frame or not UI.frame:IsVisible()then return end
 UI.frame:SetAlpha(S.full)
 for _,frame in ipairs({UI.hero,UI.rail,UI.title,UI.close,UI.searchBox})do
  frame:SetAlpha(S.full);frame:Show()
 end
 local drawer=UI.drawer:IsShown()
 local search=UI.searchOverlay:IsShown()
 -- The compact search and member panels have their own content presentation.
 UI.content:Show();UI.content:SetAlpha((search or drawer and UI.active~="members")and S.zero or S.full)
 UI.RetirePages(UI.active)
 local host=UI.built[UI.active]
 if host then host:SetAlpha(S.full);host:Show();if host.released and not UI.selecting then UI.Held(host)end end
 if UI.guide and not UI.guide:IsShown()then UI.guide=nil end
 -- The guide and the page it covers share the same drawing viewport.
 UI.content:SetClipsChildren(UI.guide~=nil)
 if UI.guide then UI.guide:SetAlpha(S.full)end
 if drawer then UI.drawer:SetAlpha(S.full)end
 if search then UI.searchOverlay:SetAlpha(S.full)end
end
function UI.CreateGuide(host)
 local box=CreateFrame("Frame",nil,UI.content or host)
 UI.OwnFrame(box,host)
 if not box.placeholderPage then box:SetParent(host)end
 box:Hide();box:SetFrameStrata("DIALOG");box:EnableMouse(true)
 -- The flat fill covers the rounded surface’s corners as well.
 box.opaqueCover=W.PopupSurface(box,nil,true)
 box:HookScript("OnHide",UI.RestoreWindow)
 return box
end
function UI.LayoutGuide(box)
 local content=UI.content or box:GetParent()
 ns.Layout.Place(box,box:GetParent(),S.zero,S.zero,content:GetWidth(),content:GetHeight())
end
function UI.CloseGuide()
 local box=UI.guide
 UI.guide=nil
 if box then
  local field=W.FocusedField(box);if field then field:ClearFocus()end
  box.closeAfterEdit=nil;box:Hide()
 end
 UI.RestoreWindow()
end
function UI.Search(query)
 UI.query=query or "";UI.groups={};UI.results={};UI.selection=1
 if UI.query~="" then
  for _,p in ipairs(UI.ordered) do
   if p.search and (not p.entitled or p.entitled()) then
    local rows=p.search(UI.query) or {};local group={title=p.title,page=p.id,rows=rows}
    UI.groups[#UI.groups+1]=group
    for _,r in ipairs(rows) do r.page=r.page or p.id;UI.results[#UI.results+1]=r end
   end
  end
 end
 if UI.searchOverlay then UI.RenderSearch() end
 return UI.groups
end
function UI.SearchKey(key)
 if key=="ESCAPE" then
  if UI.query~="" then UI.Search("");if UI.searchBox then UI.searchBox:SetText("") end;return "cleared" end
  if UI.guide and UI.guide:IsShown()then ns.PointsSettings.Close(UI.guide);return "guide closed"end
  UI.Close();return "closed"
 elseif key=="UP" then UI.selection=math.max(1,UI.selection-1)
 elseif key=="DOWN" then UI.selection=math.min(#UI.results,UI.selection+1)
 elseif key=="ENTER" then
  local r=UI.results[UI.selection]
  if r and UI.SelectPage(r.page) and r.select then r.select()end
 end
 if UI.searchOverlay then UI.RenderSearch() end
end
function UI.RenderSearch()
 local overlay=UI.searchOverlay;local rows=overlay.rows
 for _,r in ipairs(rows) do r:Hide() end
 if UI.query=="" then overlay:Hide();return end
 if UI.drawer then UI.drawer:Hide()end;overlay:Show();local offset=S.gap;local n=0;local resultIndex=0
 local start=math.max(1,UI.selection-S.searchRows+1)
 for _,g in ipairs(UI.groups) do
  for _,r in ipairs(g.rows) do
   resultIndex=resultIndex+1
   if resultIndex>=start and n<S.searchRows then
    n=n+1;local index=resultIndex
    if not rows[n] then rows[n]=W.Button(overlay,"",function() end);rows[n]:SetWidth(S.drawerW-S.pad);rows[n]:SetHeight(S.searchRowH) end
    local b=rows[n];b:ClearAllPoints();b:SetPoint("TOPLEFT",S.gap,-offset);b:Show()
    if not b.group then b.group=W.Label(b,"","caps",true);b.group:SetPoint("TOPLEFT",S.pad,-S.rowPad);b.group:SetWidth(S.drawerW-S.pad-S.pad-S.pad) end
    b.group:SetText(g.title)
    b.label:ClearAllPoints();b.label:SetPoint("TOPLEFT",b.group,"BOTTOMLEFT",S.zero,-S.lineGap)
    b.label.gameName=r.gameName or g.page=="members";b.label:SetText(r.label)
    if ns.ProfessionView then
     if not b.measure then b.measure=W.Label(b,"","small");b.measure:SetWordWrap(false);b.measure:Hide() end
     b.label:SetWidth(S.drawerW-S.pad-S.pad-S.pad);b.label:SetWordWrap(true);b.label:SetNonSpaceWrap(false)
     if r.gameName or g.page=="members" then ns.ProfessionView.WordText(b.label,b.measure,b.label:GetText(),S.profNameLines) end
     b:SetScript("OnEnter",function() W.Animate(b,"hover");GameTooltip:SetOwner(b,"ANCHOR_RIGHT");GameTooltip:SetText(r.label);GameTooltip:Show() end)
     b:SetScript("OnLeave",function() b:SetAlpha(S.full);GameTooltip:Hide() end)
    end
    b.label:SetTextColor(unpack(index==UI.selection and T.accent[2] or T.color.text))
    b:SetScript("OnClick",function() UI.selection=index;UI.SearchKey("ENTER") end);offset=offset+S.searchRowH+S.rowGap
   end
  end
 end
 overlay.rowCount=n
 ns.Layout.SearchOverlay(overlay,n)
 if n==0 then
  overlay.empty:Show()
 else overlay.empty:Hide() end
end
-- A closed window keeps its frames and gives back its data. Every page host
-- drops the model and row tables it drew from (page.release), every list in
-- the window becomes an empty list, and the host is marked released.
-- Rule: a released field is read only through UI.Held(frame,field). It rebuilds
-- first: a refresh of the page, or, when the page cannot draw (hidden, combat),
-- the page's data-only builder page.hold[field]. A field with neither is nil
-- and its reader returns.
function UI.Release()
 if not UI.frame or UI.frame:IsShown()then return end
 UI.releasePending=nil
 for id,host in pairs(UI.built)do
  local page=UI.pages[id]
  -- A page that lost its entitlement keeps its host but is no longer registered.
  if page and page.release then ns.Errors.Call("page:"..id..":release",page.release,host)end
  host.released=true
 end
 if UI.drawer then UI.drawer.member=nil end
 UI.groups={};UI.results={};UI.statValues=nil
 W.ReleaseLists(UI.frame)
end
local function releaseSoon()
 if UI.releasePending or not UI.frame or UI.frame:IsShown()then return end
 UI.releasePending=true
 C_Timer.After(S.zero,function()if ns.Errors.measuring then ns.Errors.Label("timer window release")end;UI.Release()end)
end
function UI.Held(frame,field)
 local root=frame
 while root and not root.pageId do root=root:GetParent()end
 local page=root and UI.pages[root.pageId]
 if root and root.released and page then
  root.released=nil
  UI.PageCall(page,"refresh",root)
  releaseSoon()
 end
 if field==nil then return frame end
 local value=frame[field]
 if value==nil and root then
  local hold=root.drawn and page and page.hold and page.hold[field]
  if hold then value=hold(frame,root);frame[field]=value;releaseSoon()end
 end
 return value
end
-- Detached windows (guide, result hosts, and page-created toast hosts) retain
-- their page ownership even when their visual parent is the shell or UIParent.
UI.owned={}
function UI.OwnFrame(frame,host)
 local root=host
 while root and root:GetParent()~=UI.content do root=root:GetParent()end
 if not root then return end
 frame.placeholderPage=root
 local p=frame:GetParent()
 while p do if p==root then return end;p=p:GetParent()end
 UI.owned[frame]=root
end
function UI.RetirePages(selected)
 for id,host in pairs(UI.built)do if id~=selected then host:Hide()end end
 for frame,host in pairs(UI.owned)do if host~=UI.built[selected]then frame:Hide()end end
end
function UI.SelectPage(id)
 local page=UI.pages[id];if not page or page.entitled and not page.entitled()then return false end
 if (id=="professions" or id=="bank" or id=="officers" or id=="calendar") and (W.Blocked() or not UI.frame or not UI.frame:IsShown()) then return false end
 local previous=UI.active
 -- A page that opens and needs points data pays for the pending rebuild now.
 if ns.PointsClient and ns.PointsClient.Flush then ns.PointsClient.Flush()end
 if UI.guide then UI.CloseGuide()end
 if UI.query~=""then UI.searchBox:SetText("");UI.searchBox:ClearFocus();UI.Search("")end
 if not UI.built[id] then
  -- Rail and in-page links both create independent page hosts.
  local caller=UI.pageHost
  UI.pageHost=nil
  local host=CreateFrame("Frame",nil,UI.content)
  UI.pageHost=caller
  host:SetAllPoints();host:Hide();host.pageId=id
  UI.PageCall(page,"build",host);UI.built[id]=host
 end
 local host=UI.built[id]
 UI.active=id
 UI.selecting=true
 UI.title:SetText(page.title);UI.drawer:Hide();UI.RestoreWindow()
 UI.selecting=nil
 UI.PageCall(page,"refresh",host);UI.PositionPill(previous);UI.RestoreWindow()
 return true
end
function UI.RailLayout()
 local available=math.max(S.nav,UI.rail:GetHeight());local maximum=math.max(S.zero,#UI.ordered*S.navExtent-S.rowGap-available)
 UI.railOffset=math.max(S.zero,math.min(UI.railOffset or S.zero,maximum))
 for i,b in ipairs(UI.railEntries) do b:ClearAllPoints();b:SetPoint("TOPLEFT",S.zero,-(i-S.indexBase)*S.navExtent+UI.railOffset) end
end
function UI.PaintRail()
 for i,b in ipairs(UI.railEntries or {}) do
  local active=UI.ordered[i]and UI.ordered[i].id==UI.active
  local color=active and T.OnAccent() or (b.hovered and T.color.text or T.color.dim)
  if b.badge then b.badge:SetTextColor(unpack(color))end
  b.label:SetTextColor(unpack(color));b.icon:SetDesaturated(true);b.icon:SetVertexColor(unpack(color))
 end
end
function UI.PositionPill(previous)
 UI.PaintRail()
 for i,p in ipairs(UI.ordered) do
  if p.id==UI.active then
   local old=UI.pillIndex or i;UI.pillIndex=i
   if UI.pill.phAnimation and UI.pill.phAnimation:IsPlaying()then UI.pill.phAnimation:Stop()end
   UI.pill:ClearAllPoints();UI.pill:SetPoint("TOPLEFT",S.navPillX,-(i-S.indexBase)*S.navExtent+(UI.railOffset or S.zero))
   W.Animate(UI.pill,"page",S.zero,(i-old)*S.navExtent,nil,false,true)
  end
 end
end
function UI.RailBadge(button,count)
 if not button.badge then
  button.badge=W.Label(button,"","caps");button.badge:SetPoint("TOPRIGHT",-(S.rail-S.navPillX-S.navPillW)-S.rowPad,-S.rowPad)
 end
 button.badge:SetText(count);button.badge:SetShown((tonumber(count)or S.zero)>S.zero)
end
function UI.BuildRail()
 UI.railEntries=UI.railEntries or {}
 for _,b in ipairs(UI.railEntries) do b:Hide() end
 for i,p in ipairs(UI.ordered) do
  local b=UI.railEntries[i]
  if not b then
   b=CreateFrame("Button",nil,UI.rail);b:SetFrameLevel(UI.pill:GetFrameLevel()+S.indexBase);b:SetSize(S.rail,S.nav);b.icon=W.Icon(b,p.icon);b.icon:SetPoint("TOP",S.zero,S.navIconY)
   b.label=W.Label(b,"","caps",true);b.label:SetPoint("TOP",S.zero,S.navLabelY);b.label:SetWidth(S.navPillW-S.grid-S.grid);b.label:SetWordWrap(false);UI.railEntries[i]=b
  end
  b:SetPoint("TOPLEFT",S.zero,-(i-S.indexBase)*S.navExtent);b:Show();b.icon:SetTexture(T.navTexture[p.icon]);b.label:SetText(p.title)
  if p.badge then
   UI.RailBadge(b,p.badge())
  elseif b.badge then b.badge:Hide()end
  b:SetScript("OnClick",function() UI.SelectPage(p.id) end);W.Tip(b,p.title)
  b:SetScript("OnEnter",function() GameTooltip:SetOwner(b,"ANCHOR_RIGHT");GameTooltip:SetText(p.title);GameTooltip:Show();b.hovered=true;UI.PaintRail() end)
  b:SetScript("OnLeave",function() GameTooltip:Hide();b.hovered=false;UI.PaintRail() end)
 end
 UI.RailLayout();UI.PaintRail()
 if UI.active then UI.PositionPill() end
end
function UI.OpenMember(member)
 if not member then return end
 local f=UI.drawer;f.facts:SetWidth(S.drawerW-S.inset-S.inset);f.facts:SetWordWrap(true);f.facts:SetNonSpaceWrap(false);f.name:SetText(member.name);f.name:SetTextColor(unpack(T.Class(member.class)))
 f.name:SetWidth(S.drawerW-S.inset-S.inset);f.name:SetWordWrap(true)
 if not f.nameMeasure then f.nameMeasure=W.Label(f,"","title");f.nameMeasure:Hide()end
 if ns.ProfessionView then ns.ProfessionView.WordText(f.name,f.nameMeasure,member.name,S.profNameLines)end
 W.Tip(f,member.name)
 W.SetClassIcon(f.icon,member.class)
 local class=member.className
 if not class or class==member.class then class=ns.Model.ClassName(member.class)end
 local facts={"Level "..(member.level or "?").." · "..class,
  member.online and "Online now" or ns.Model.Relative(member.seen)}
 if member.addon then facts[#facts+1]="v"..member.addon..(member.older and " · Update available" or "") end
 f.facts:SetSpacing(S.lineGap);f.facts:SetText(table.concat(facts,"\n"))
 f.member=member;f:Show()
 if ns.ProfessionView and f.bankMode~="Bank" then ns.ProfessionView.Drawer(f,member) end
 if ns.BankView then ns.BankView.Drawer(f,member) end
 ns.Layout.DrawerContent(f)
 W.Animate(f,"drawer",S.drawerW,S.zero)
end
-- Change notices (data, transport) redraw an open window at most once per
-- T.motion.noticeRefresh, with one trailing redraw so the last change shows.
-- Typing in one of the window's fields keeps the short event-loop delay. Hidden
-- or blocked notices need no timer; Open / PLAYER_REGEN_ENABLED redraw from
-- current records, and hiding the window drops the pending redraw.
UI.revision=S.zero
local function typing()
 local focus=type(GetCurrentKeyBoardFocus)=="function"and GetCurrentKeyBoardFocus()
 while type(focus)=="table"do
  if focus==UI.frame then return true end
  focus=type(focus.GetParent)=="function"and focus:GetParent()
 end
 return false
end
-- header: only the shell header is out of date; the page is not drawn again.
local function schedule(header)
 if not UI.frame or not UI.frame:IsShown() or W.Blocked() then return end
 local wait=T.motion.profRefresh
 -- UI.playerRefresh: the player caused this request (leaving a field); no notice pace.
 if not typing()and not UI.playerRefresh and UI.refreshedAt then wait=math.max(wait,UI.refreshedAt+T.motion.noticeRefresh-GetTime())end
 local held=UI.refreshPending
 if held and held.at<=GetTime()+wait then if not header then held.header=nil end return end
 if held and not held.header then header=nil end
 local pending={at=GetTime()+wait,header=header};UI.refreshPending=pending
 C_Timer.After(wait,function()
  if ns.Errors.measuring then ns.Errors.Label("timer window redraw")end
  if UI.refreshPending~=pending then return end
  UI.refreshPending=nil
  -- UI.paced marks this frame's draw as a notice redraw: a page may keep what it computed.
  if not W.Blocked() then UI.paced=GetTime();UI.Refresh(pending.header);UI.paced=nil end
 end)
end
function UI.RequestRefresh()
 -- Every data change notice arrives here: it is the data revision.
 UI.revision=UI.revision+1
 schedule()
end
-- Transport traffic (a message received or sent). What it changes in a record
-- arrives through RequestRefresh from that record's owner; what is left is the
-- refused-update count (Officers), the header's sync state, and relative times
-- on an open page, which are brought up to date once a minute.
function UI.Notice()
 local sync=ns.Sync
 local refused=sync.counters.refused
 if refused~=UI.noticedRefused then UI.noticedRefused=refused;return UI.RequestRefresh()end
 if not UI.frame or not UI.frame:IsShown() or W.Blocked() then return end
 local host=UI.active and UI.built[UI.active]
 if host and host.drawnAt and GetTime()-host.drawnAt>=S.bankMinute then host.drawnAt=GetTime();return UI.RequestRefresh()end
 local status=sync.Status()
 local age=status.lastSync and ns.Model.SyncRelative(math.max(S.zero,GetServerTime()-status.lastSync))
 if age~=UI.shownAge or (status.queued>S.zero)~=UI.shownQueued or status.locked~=UI.shownLocked then schedule(true)end
end
-- unchanged: the caller only repeats a draw. The page is drawn again only when
-- the data revision moved since the page last drew it.
function UI.Refresh(unchanged)
 if not UI.frame or not UI.frame:IsShown() then return end
 UI.refreshPending=nil;UI.refreshedAt=GetTime()
 ns.Startup.Optional("Officers","SyncPage")
 local host=UI.active and UI.built[UI.active]
 local same=unchanged==true and host and not host.released and not host.pageFailed and host.drawnRevision==UI.revision
 if UI.active and not same and ((UI.active~="professions" and UI.active~="bank" and UI.active~="officers" and UI.active~="calendar") or not W.Blocked()) then UI.PageCall(UI.pages[UI.active],"refresh",UI.built[UI.active]) end
 if UI.drawer and UI.drawer:IsShown() and UI.drawer.member and ns.ProfessionView and UI.drawer.bankMode~="Bank" and not W.Blocked() then ns.ProfessionView.Drawer(UI.drawer,UI.drawer.member) end
 if UI.drawer and UI.drawer:IsShown() and UI.drawer.member and ns.BankView and not W.Blocked() then ns.BankView.Drawer(UI.drawer,UI.drawer.member) end
 local all=ns.Model.All();local online=ns.Model.All({online=true});local status=ns.Sync.Status()
 UI.shownAge=status.lastSync and ns.Model.SyncRelative(math.max(S.zero,GetServerTime()-status.lastSync))
 UI.shownQueued,UI.shownLocked=status.queued>S.zero,status.locked
 local points=not W.Blocked()and ns.MemberPoints and ns.MemberPoints.State()
 local hasPoints=ns.MemberPoints and ns.MemberPoints.Started(points)
 if hasPoints then
  if not UI.pointsChip or UI.pointsChip:GetParent()~=UI.hero then UI.pointsChip=W.Chip(UI.hero,"","Your points",true);UI.pointsChip.caption="Your points"end
  UI.pointsChip:Show();UI.chips[S.statCount+S.indexBase]=UI.pointsChip
 elseif UI.pointsChip then UI.pointsChip:Hide();UI.chips[S.statCount+S.indexBase]=nil end
 UI.heroStatCount=#UI.chips
 for i,c in ipairs(UI.chips)do c:ClearAllPoints();c:SetPoint("TOPRIGHT",-S.heroChipRight-(UI.heroStatCount-i)*(S.chipW+S.gap),S.heroStatsY)end
 UI.statValues={#online,#all,status.lastSync and math.max(S.zero,GetServerTime()-status.lastSync) or S.zero}
 if hasPoints then
  local value=ns.Points.Balance(points,ns.Sync.me).available;UI.statValues[S.statCount+S.indexBase]=value
  UI.pointsChip.value:SetFont(T.font.display,T.NumberFont(value,S.chipW-S.pad-S.pad,T.type.title),"")
 end
 for i,c in ipairs(UI.chips) do
  if i==S.statCount then
   c.value:SetFont(T.font.display,status.lastSync and T.type.title or T.type.body,"")
   c.value:SetText(status.lastSync and "Synced" or "Waiting")
   c.label:SetText(status.lastSync and ns.Model.SyncRelative(UI.statValues[i]) or "First sync")
  else c.label:SetText(c.caption);c.value:SetText(i>S.statCount and ns.MemberPoints.Number(UI.statValues[i])or UI.statValues[i]) end
  c:Layout()
 end
 UI.statusDot:SetVertexColor(unpack((W.Blocked() or status.locked) and T.color.locked or status.queued>S.zero and T.color.queued or T.color.online))
 W.CursorBlink(UI.cursor);UI.LayoutMOTD(C_GuildInfo.GetMOTD() or "");UI.RestoreWindow()

end
-- Measure with the display face at the available width before laying out the shell.
function UI.LayoutMOTD(text,force)
 if not UI.motd then return end
 text=text or ""
 local f=UI.frame
 local left=S.emblemX+UI.emblem:GetWidth()+S.inset
 local count=#UI.chips
 local right=f:GetWidth()-S.heroChipRight-count*(S.chipW+S.gap)+S.gap-S.inset
 local top=S.rowPad
 if right-left<S.chipW then
  left,right=S.inset,f:GetWidth()-S.inset
  top=S.hero
 end
 local width=math.max(S.hitMin,right-left)
 local scale=f:GetEffectiveScale()
 local frameHeight=f:GetHeight()
 if not force and UI.motdText==text and UI.motdColumnWidth==width and UI.motdScale==scale and UI.motdWindowHeight==frameHeight then return end
 UI.motdText=text;UI.motdColumnWidth=width;UI.motdScale=scale;UI.motdWindowHeight=frameHeight
 UI.motd:SetWidth(width);UI.motd:SetText(text)
 local measured=text~="" and UI.motd:GetStringHeight() or S.zero
 local limit=frameHeight-S.header-S.inset-S.rowGap-S.shortPageH
 if text~="" and top+measured+S.rowPad>limit and top<S.hero then
  left,top=S.inset,S.hero
  width=f:GetWidth()-S.inset-S.inset
  UI.motd:SetWidth(width);measured=UI.motd:GetStringHeight()
 end
 -- Keep every word when deliberate line breaks would take the page off screen.
 local display=text
 if top+measured+S.rowPad>limit and text:find("[\r\n]")then
  display=text:gsub("[\r\n]+"," ")
  UI.motd:SetText(display);measured=UI.motd:GetStringHeight()
 end
 UI.motdWidth=width
 local height=math.max(S.hero,top+measured+S.rowPad)
 local extra=height-S.hero
 UI.motdRect={left,top,left+width,top+measured}
 UI.motdViewport:ClearAllPoints();UI.motdViewport:SetPoint("TOPLEFT",UI.hero,"TOPLEFT",left,-top)
 UI.motdHeight=measured;UI.heroHeight=height;UI.motdDisplay=display
 UI.motdBody:SetSize(width,measured);UI.motdViewport:SetSize(width,measured);UI.motdViewport:SetShown(text~="")
 UI.hero:SetHeight(height)
 UI.rail:ClearAllPoints();UI.rail:SetPoint("TOPLEFT",S.zero,-height);UI.rail:SetPoint("BOTTOMLEFT",S.zero,S.railFoot)
 UI.titleRow:ClearAllPoints();UI.titleRow:SetPoint("TOPLEFT",S.contentX,-S.contentTop-extra);UI.titleRow:SetPoint("TOPRIGHT",-S.inset,-S.contentTop-extra)
 UI.content:ClearAllPoints();UI.content:SetPoint("TOPLEFT",S.contentX,-S.contentTop-S.header-extra);UI.content:SetPoint("BOTTOMRIGHT",-S.inset,S.inset)
 f:SetClampedToScreen(false);f:SetClampedToScreen(true)
 UI.RailLayout();UI.PaintHero();UI.Relayout()
end
function UI.MOTDLinks(text,color)
 return text:gsub("%S+",function(word)
  local address,suffix=word:match("^(.-)([.,!;:)%]>]+)$")
  address=address or word;suffix=suffix or ""
  local domain=address:match("^([^/]+)")or address
  if address:match("^https?://")or address:match("^www%.")or domain:match("^[%w][%w%.%-]*%.[%a][%a]+$")then return T.InkText(address,color)..suffix end
  return word
 end)
end
function UI.PaintHero()
 if not UI.frame or not UI.motd or not UI.heroHeight then return end
 local width,height=UI.frame:GetWidth(),UI.heroHeight
 local _,_,_,markX,markY=UI.emblem:GetPoint()
 local ink=T.HeroInk({markX,-markY,markX+UI.emblem:GetWidth(),-markY+UI.emblem:GetHeight()},width,height,T.color.text)
 UI.emblem:SetVertexColor(unpack(ink));UI.cursor:SetVertexColor(unpack(ink))
 for _,chip in ipairs(UI.chips)do
  local _,_,_,x,y=chip:GetPoint()
  local right=width+x
  local rect={right-chip:GetWidth(),-y,right,-y+chip:GetHeight()}
  local chipInk=T.HeroInk(rect,width,height,T.color.text)
  chip.value:SetTextColor(unpack(chipInk));chip.label:SetTextColor(unpack(chipInk))
 end
 if UI.motdRect then
  UI.motd:SetTextColor(unpack(T.HeroInk(UI.motdRect,width,height,T.color.text)))
  UI.motdLinkColor=T.LinkInk(UI.motdRect,width,height)
  UI.motd:SetText(UI.MOTDLinks(UI.motdDisplay or "",UI.motdLinkColor))
 end
end
function UI.SavePosition()
 local point,_,relative,x,y=UI.frame:GetPoint();UI.db.position={point=point,relative=relative,x=x,y=y}
end
function UI.SetScale(value)
 UI.db.scale=math.max(S.scaleMin,math.min(S.scaleMax,value))
 if UI.frame then UI.frame:SetScale(UI.db.scale);UI.LayoutMOTD(C_GuildInfo.GetMOTD() or "",true);UI.SnapLines(UI.frame) end
end
local function snapEach(...)
 for i=1,select("#",...)do UI.SnapLines((select(i,...)))end
end
function UI.SnapLines(frame)
 if frame.lines then for _,l in ipairs(frame.lines) do if l:GetWidth()>l:GetHeight() then l:SetHeight(T.Pixel(frame)) else l:SetWidth(T.Pixel(frame)) end end end
 snapEach(frame:GetChildren())
end
function UI.SetAccent(name) if T.SetAccent(name) then UI.db.accent=name;UI.Refresh() end end
function UI.SetMinimap(show)
 UI.db.minimap.hide=not show
 local lib=LibStub("LibDBIcon-1.0");if show then lib:Show("Placeholder") else lib:Hide("Placeholder") end
end
function UI.Close()
 if UI.frame then UI.frame:Hide() end
end
function UI.Build()
 local f=CreateFrame("Frame","PlaceholderFrame",UIParent);UI.frame=f;UI.motdText=nil;f:Hide();f:SetSize(S.windowW,S.windowH);f:SetScale(UI.db.scale);f:SetFrameStrata("HIGH")
 f:SetClampedToScreen(true);f:SetMovable(true);f:EnableMouse(true);f:RegisterForDrag("LeftButton")
 local p=UI.db.position;if p then f:SetPoint(p.point,UIParent,p.relative,p.x,p.y) else f:SetPoint("CENTER") end
 f:SetScript("OnDragStart",function() if f.phAnimation then f.phAnimation:Stop() end;f:StartMoving() end);f:SetScript("OnDragStop",function() f:StopMovingOrSizing();UI.SavePosition() end)
 f:SetScript("OnHide",function() UI.refreshPending=nil;UI.refreshedAt=nil;W.StopAnimations();UI.CloseGuide();UI.RetirePages(nil);UI.query="";if UI.searchBox then UI.searchBox:SetText("");UI.searchBox:ClearFocus() end;UI.Release() end)
 f:EnableKeyboard(true);f:SetPropagateKeyboardInput(true)
 f:SetScript("OnKeyDown",function(_,key) if key=="ESCAPE" and not (UI.searchBox and UI.searchBox:HasFocus()) then f:SetPropagateKeyboardInput(false);UI.SearchKey(key) else f:SetPropagateKeyboardInput(true) end end)
 -- Deliberately use our Escape handler: UISpecialFrames would close before search can clear.
 W.Surface(f,"base",true)
 local hero=CreateFrame("Frame",nil,f);UI.hero=hero;hero:SetPoint("TOPLEFT");hero:SetPoint("TOPRIGHT");hero:SetHeight(S.hero);UI.heroBand=W.RoundedPaint(hero,"BACKGROUND",function(t)local a=T.HeroStops();t:SetGradient("HORIZONTAL",CreateColor(unpack(a[1])),CreateColor(unpack(a[2])))end)
 T.OnChange(UI.heroBand,function()UI.heroBand:Repaint()end)
 W.RoundedPaint(hero,"ARTWORK",function(t) t:SetGradient("VERTICAL",CreateColor(unpack(T.color.base)),CreateColor(T.color.base[1],T.color.base[2],T.color.base[3],S.zero)) end)
 UI.emblem=W.Wordmark(hero,T.media.logo.hero,S.emblem)
 UI.emblem:SetPoint("TOPLEFT",S.emblemX,S.emblemY)
 UI.cursor=W.Wordmark(hero,T.media.logo.cursor,S.emblem);UI.cursor:SetPoint("TOPLEFT",S.emblemX,S.emblemY)
 T.Forget(UI.emblem);T.Forget(UI.cursor)
 UI.emblem:SetDrawLayer("ARTWORK",T.contrast.markLayer);UI.cursor:SetDrawLayer("ARTWORK",T.contrast.markLayer)
 T.OnChange(hero,UI.PaintHero)
 local viewport=CreateFrame("Frame",nil,hero);UI.motdViewport=viewport;viewport:SetPoint("TOPLEFT");viewport:SetClipsChildren(true)
 -- Clipping applies to child frames, not the viewport's own regions.
 UI.motdBody=CreateFrame("Frame",nil,viewport);UI.motdBody:SetPoint("TOPLEFT")
 UI.motd=W.Label(UI.motdBody,"","body",true);UI.motd:SetPoint("TOPLEFT");UI.motd:SetWordWrap(true);UI.motd:SetNonSpaceWrap(true);UI.motd:SetSpacing(S.motdSpacing)
 
 UI.chips={}
 for i,label in ipairs({"Online now","With addon","Last sync"}) do
  local c=W.Chip(hero,"",label,true);c.caption=label;c:SetPoint("TOPRIGHT",-S.heroChipRight-(S.statCount-i)*(S.chipW+S.gap),S.heroStatsY);UI.chips[i]=c
  if i==S.statCount then W.Tip(c,"Time since guild addon data last synchronized. Waiting means no sync has completed yet.") end
 end
 local close=W.Button(f,"",UI.Close);UI.close=close;close.symbol=W.Symbol(close,"close");close.symbol:SetPoint("CENTER");close:SetWidth(S.buttonH);close:SetPoint("TOPRIGHT",-S.heroInset,-S.heroInset)
 UI.rail=CreateFrame("Frame",nil,f);UI.rail:SetPoint("TOPLEFT",S.zero,-S.hero);UI.rail:SetPoint("BOTTOMLEFT",S.zero,S.railFoot);UI.rail:SetWidth(S.rail);UI.rail:SetClipsChildren(true);UI.rail:EnableMouseWheel(true)
 UI.rail:SetScript("OnMouseWheel",function(_,delta) UI.railOffset=(UI.railOffset or S.zero)-delta*S.navExtent;UI.RailLayout();UI.PositionPill() end)
 UI.rail:HookScript("OnSizeChanged",function() if UI.railEntries then UI.RailLayout() end end)
 UI.pill=CreateFrame("Frame",nil,UI.rail);UI.pill:SetSize(S.navPillW,S.navPillH);W.Gradient(UI.pill,"BACKGROUND");T.OnChange(UI.rail,UI.PaintRail)
 local status=CreateFrame("Frame",nil,f);status:SetSize(S.badge,S.badge);status:SetPoint("BOTTOMLEFT",S.inset,S.inset)
 UI.statusDot=W.Texture(status);UI.statusDot:SetSize(S.dot,S.dot);UI.statusDot:SetPoint("CENTER");W.Mask(status,UI.statusDot,true)
 W.Tip(status,function() return ns.Window.StatusLine(ns.Sync.Status(),GetServerTime()) end)
 UI.titleRow=CreateFrame("Frame",nil,f)
 UI.titleRow:SetPoint("TOPLEFT",S.contentX,-S.contentTop)
 UI.titleRow:SetPoint("TOPRIGHT",-S.inset,-S.contentTop);UI.titleRow:SetHeight(S.buttonH)
 UI.title=W.Label(UI.titleRow,"","title");UI.title:SetPoint("TOPLEFT")
 UI.content=CreateFrame("Frame",nil,f);UI.content:SetPoint("TOPLEFT",S.contentX,-S.contentTop-S.header);UI.content:SetPoint("BOTTOMRIGHT",-S.inset,S.inset)
 local search=W.Field(UI.titleRow,S.searchW,"search");UI.searchBox=search;search:SetHeight(S.searchH);search:SetPoint("TOPRIGHT")
 local focus=W.FocusRing(search);focus:Hide();search:SetScript("OnEditFocusGained",function() focus:Show() end);search:SetScript("OnEditFocusLost",function() focus:Hide() end)
 search:SetScript("OnTextChanged",function(self) UI.Search(self:GetText()) end)
 search:SetScript("OnEscapePressed",function() search:ClearFocus() end);search:SetScript("OnEnterPressed",function() if UI.results[UI.selection]then UI.SearchKey("ENTER")else W.NextField(search)end end)
 search:SetScript("OnKeyDown",function(_,key) if key=="UP" or key=="DOWN" then UI.SearchKey(key) end end)
 search.hint=W.Hint(search,"Search guild…")
 local overlay=CreateFrame("Frame",nil,f);UI.searchOverlay=overlay;ns.Layout.SearchOverlay(overlay,S.zero);overlay:SetFrameStrata("DIALOG");W.PopupSurface(overlay);overlay.rows={}
 overlay.empty=W.Empty(overlay,"Nothing matched","Try a member name or a setting.");overlay.empty.copy:SetWidth(S.drawerW-S.rowPad-S.badge-S.gap-S.rowPad);overlay.empty.copy:SetWordWrap(true);overlay:Hide();T.OnChange(overlay,function() if UI.searchOverlay==overlay then UI.RenderSearch() end end)
 UI.drawer=W.Drawer(f)
 local function reflowRoster()
  if UI.active=="members" and not W.Blocked()then UI.PageCall(UI.pages.members,"layout",UI.built.members)end
 end
 UI.drawer:HookScript("OnShow",reflowRoster);UI.drawer:HookScript("OnHide",reflowRoster)
 for _,overlayFrame in ipairs({UI.drawer,UI.searchOverlay})do
  overlayFrame:HookScript("OnShow",UI.RestoreWindow);overlayFrame:HookScript("OnHide",UI.RestoreWindow)
 end
 f:HookScript("OnSizeChanged",function() UI.LayoutMOTD(C_GuildInfo.GetMOTD() or "");UI.Relayout() end)
 f:HookScript("OnShow",UI.RestoreWindow)
 if ns.CraftingView then
  f:HookScript("OnShow",ns.CraftingView.Tracker)
  f:HookScript("OnHide",ns.CraftingView.Tracker)
 end
 UI.BuildRail();UI.SnapLines(f)
end
function UI.Open(query)
 if W.Blocked() then return false end
 if not UI.frame then UI.Build() end
 ns.Startup.Optional("Officers","SyncPage")
 UI.frame:Show();UI.Refresh(UI.SelectPage(UI.active or UI.ordered[1].id))
 W.Animate(UI.frame,"page",S.zero,-T.motion.rise,nil,false,true)
 -- Animation-group OnUpdate is attached only for the finite opening count-up.
 local g=UI.frame.phCounter
 if not g then g=UI.frame:CreateAnimationGroup();UI.frame.phCounter=g;local a=g:CreateAnimation("Alpha");a:SetFromAlpha(S.full);a:SetToAlpha(S.full);a:SetDuration(T.motion.drawer) end
 W.animations[g]=UI.frame;g.phStarted=GetTime()
 g:SetScript("OnUpdate",function(self)
  if ns.Errors.measuring then ns.Errors.Label("OnUpdate window opening count-up")end
  local progress=math.min(S.full,(GetTime()-self.phStarted)/T.motion.drawer)
  for i,c in ipairs(UI.chips) do if i~=S.statCount then c.value:SetText(math.floor(UI.statValues[i]*progress)) end end
 end)
 g:SetScript("OnFinished",function() W.animations[g]=nil;g:SetScript("OnUpdate",nil);UI.Refresh(true) end);g:SetScript("OnStop",function() W.animations[g]=nil;g:SetScript("OnUpdate",nil) end)
 if not W.Blocked()and not W.reduceMotion then g:Play()else g:SetScript("OnUpdate",nil);W.animations[g]=nil end
 if query then UI.searchBox:SetText(query);UI.searchBox:SetFocus() end
 UI.RestoreWindow()
 return true
end
function UI.Toggle() if UI.frame and UI.frame:IsShown() then UI.Close();return true end;return UI.Open() end
function UI.EntryPoints()
 local icon=LibStub("LibDBIcon-1.0")
 if icon:IsRegistered("Placeholder")then icon:Refresh("Placeholder",UI.db.minimap);return end
 local broker=LibStub("LibDataBroker-1.1"):NewDataObject("Placeholder",{type="launcher",text="<placeholder>",icon=T.media.logo.framed,OnClick=ns.Errors.Wrap("launcher:click",UI.Toggle),
 OnTooltipShow=ns.Errors.Wrap("launcher:tooltip",function(t) t:AddLine("<placeholder>");t:AddLine("Your guild, a little closer.") end)})
 icon:Register("Placeholder",broker,UI.db.minimap)
end
Placeholder_OnAddonCompartmentClick=ns.Errors.Wrap("compartment",function() if not ns.ready then return end;return UI.Toggle() end)

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["Shell.lua"]=true end
