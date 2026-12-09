-- Read-only bank presentation. All records and ledger rules belong to the data layers.
local _,ns=...
local CreateFrame=ns.Errors.CreateFrame
local T,S,W,UI,B,L,P=ns.Theme,ns.Theme.s,ns.Widgets,ns.UI,ns.Bank,ns.BankLedger,ns.ProfessionView
local V=ns.BankView
local helpers=V.pageHelpers
local tip,label,gameText,donorRow,field,cycle=helpers.tip,helpers.label,helpers.gameText,helpers.donorRow,helpers.field,helpers.cycle
local buildGrid,gridRows=helpers.buildGrid,helpers.gridRows
UI.RegisterPage{
 id="bank",title="Bank",icon=T.icon.bank,order=T.order.bank,search=V.Search,
 build=function(host)
  host:HookScript("OnHide",function() GameTooltip:Hide() end)
  host.measure=label(host,"",S.zero,S.zero,S.contentW);host.measure:Hide()
  host.head=CreateFrame("Frame",nil,host);host.head:SetSize(S.contentW,S.bankSummaryH);W.Surface(host.head,"overlay")
  host.statTiles={}
  for i,title in ipairs({"Gold","Items","Slots used","Last scanned","Your points"})do
   local tile=CreateFrame("Frame",nil,host.head)
   tile.caption=W.Label(tile,title,"caps",true);tile.caption:SetPoint("TOPLEFT",S.rowPad,-S.rowGap)
   tile.value=W.Label(tile,"","small");tile.value:SetPoint("BOTTOMLEFT",S.rowPad,S.rowGap);tile.value:SetWordWrap(false)
   if i>1 then
    local line=W.Texture(tile,"BORDER");line:SetVertexColor(unpack(T.color.line));line:SetWidth(S.pixel)
    line:SetPoint("TOPLEFT",S.zero,-S.grid);line:SetPoint("BOTTOMLEFT",S.zero,S.grid)
   end
   host.statTiles[i]=tile
  end
  host.gold,host.stats,host.changed=host.statTiles[1].value,host.statTiles[2].value,host.statTiles[4].value
  host.mode=W.Segmented(host,{"Vault","Rewards","Stock","History","Donors"},function() return V.state.mode end,function(v) if W.Blocked() then return end;V.state.mode=v;V.state.text="";host.filter:SetText("");V.Refresh() end,S.chipW)
  host.mode.buttons.History.label:SetText("Bank history")
  host.mode.buttons.Rewards.label:SetText("My points")
  host.notice=label(host,"",S.bankNoticeX,S.bankModeY,S.bankNoticeW,"caps",true)
  host.filter=field(host,S.bankFilterW,S.zero,S.bankControlsY,"Filter bank items",function(v) V.state.text=v;V.Refresh() end)
  host.quality=cycle(host,"Quality",S.bankQualityX,S.bankControlsY,S.bankControlW,function()
   local out={{label="Any quality"}};for i=S.zero,S.bankQualityMax do out[#out+1]={label="Quality "..i,value=i} end;return out
  end,function(v) V.state.quality=v end)
  host.type=cycle(host,"Type",S.bankTypeX,S.bankControlsY,S.bankControlW,function()
   local out={{label="All types"}};local seen={};for _,i in ipairs(B.Items(V.Records(),V.Context())) do if i.class and not seen[i.class] then out[#out+1]={label=i.class,value=i.class};seen[i.class]=true end end
   table.sort(out,function(a,b) return a.label<b.label end);return out
  end,function(v) V.state.class=v end)
  host.slotFilter=cycle(host,"Slot",S.zero,S.bankExtraY,S.bankFilterW,function()
   local out={{label="All slots"}};local seen={};for _,item in ipairs(B.Items(V.Records(),V.Context())) do if item.slot and item.slot~="" and not seen[item.slot] then out[#out+1]={label=_G[item.slot] or item.slot,value=item.slot};seen[item.slot]=true end end;return out
  end,function(v) V.state.slot=v end)
  host.usable=W.FilterChip(host,"Usable by me",function() return V.state.usable end,function(v) if W.Blocked() then return end;V.state.usable=v;V.Refresh() end);host.usable:SetPoint("TOPLEFT",S.bankUsableX,S.bankControlsY);host.usable:SetWidth(S.bankControlW)
  host.sort=W.Segmented(host,{"Name","Count","Quality"},function() return V.state.sort end,function(v) if W.Blocked() then return end;V.state.sort=v;V.Refresh() end,S.bankSmallControl);host.sort:SetPoint("TOPLEFT",S.bankSortX,S.bankControlsY)
  host.member=field(host,S.bankFilterW,S.bankMemberX,S.bankControlsY,"Member (exact name)",function(v) V.state.member=v~="" and v or nil;V.Refresh() end)
  host.tabFilter=cycle(host,"Tab",S.bankTabX,S.bankControlsY,S.bankControlW,function()
   local out={{label="All tabs"}};for i=S.indexBase,B.MAX_TABS do out[#out+1]={label="Tab "..i,value=i} end;return out
  end,function(v) V.state.historyTab=v end)
  host.historyMode=W.Segmented(host,{"All","Items","Gold"},function() return V.state.category end,function(v) if W.Blocked() then return end;V.state.category=v;V.Refresh() end,S.bankSmallControl);host.historyMode:SetPoint("TOPLEFT",S.bankHistoryModeX,S.bankControlsY)
  host.valuation=label(host,"",S.bankRightX,S.bankControlsY,S.bankRight,"caps",true)
  host.valueToggle=W.Button(host,"Raw value",function()if W.Blocked()then return end;V.state.rawValue=not V.state.rawValue;V.Refresh()end);host.valueToggle:SetSize(S.bankControlW,S.buttonH);host.valueToggle:SetPoint("TOPLEFT",S.bankTypeX,S.bankControlsY)
  host.period=W.Segmented(host,{"7 days","30 days","All time"},function() return V.state.period end,function(v) if W.Blocked() then return end;V.state.period=v;V.Refresh() end,S.chipW);host.period:SetPoint("TOPLEFT",S.zero,S.bankControlsY)

  host.stock=V.BankTable(host,"Stock")
  host.detail=V.BankTable(host,"Detail")
  host.history=V.BankTable(host,"History")
  host.donors=V.BankTable(host,"Donors")
  host.podium=CreateFrame("Frame",nil,host);host.podium:SetSize(S.contentW,S.bankPodiumH);host.podium.cards={};W.Surface(host.podium,"raised");host.podium.title=W.PanelHeading(host.podium,"Top donors")
  for i=S.indexBase,S.bankPodiumCount do
   local first=i==S.indexBase;local card=V.Row(host.podium,S.bankPodiumW,first and S.bankPodiumH or S.bankPodiumLowH);card:SetPoint("TOPLEFT",T.bankPodiumOrder[i]*(S.bankPodiumW+S.gap),first and S.zero or -S.bankPodiumLift);host.podium.cards[i]=card
  end
  host.pinned=V.Row(host,S.bankLeft-S.pad,S.bankPinnedH);
  host.tabs={};host.tabHost=CreateFrame("Frame",nil,host);host.tabHost:SetSize(S.contentW,S.bankTabH)
  buildGrid(host)
  host.blank=CreateFrame("Frame",nil,host);host.blank:SetSize(S.contentW,S.bankBodyH);
  host.empty=W.Empty(host.blank,"","",nil,nil)
  host.empty.headline:SetWidth(S.contentW-S.inset-S.inset);host.empty.headline:SetJustifyH("CENTER")
  host.empty.copy:SetWidth(S.contentW-S.inset-S.inset);host.empty.copy:SetWordWrap(true);host.empty.copy:SetNonSpaceWrap(false);host.empty.copy:SetJustifyH("CENTER")
 end,
 refresh=function(host)
  if W.Blocked() or not host:IsVisible() then return end
  host.redraws=(host.redraws or S.zero)+S.indexBase
  local rewards=V.state.mode=="Rewards"and ns.MemberPoints
  if host.rewards then host.rewards:SetShown(not not rewards)end
  local d=V.Snapshot();host.snapshot=d
  local h,state=d.header,V.state
  local member=ns.MemberPoints
  local points=member and member.State()
  local started=member and member.Started(points)
  local unknown="not scanned yet"
  host.gold:SetText(h.gold and V.Money(h.gold.copper) or unknown)
  host.stats:SetText(h.viewable and (#h.items..(h.partial and "+" or "")) or unknown)
  host.statTiles[3].value:SetText(h.viewable and (h.used..(h.partial and "+" or "").." / "..h.capacity) or unknown)
  local age=h.at and ns.Model.Relative(h.at,d.ctx.now)
  host.changed:SetText(age and (age..(h.scanner and " · "..h.scanner or "")) or unknown)
  host.changed.gameName=h.scanner~=nil
  local key=(GetGuildInfo("player")or "")..":"..ns.Sync.me
  if host.balanceKey~=key or points and not started then host.bankBalance=nil end
  if started then host.bankBalance=ns.MemberPoints.Number(ns.Points.Balance(points,ns.Sync.me).available)end
  host.balanceKey=key
  host.statTiles[5]:SetShown(host.bankBalance~=nil)
  if host.bankBalance then host.statTiles[5].value:SetText(host.bankBalance)end
  local known={h.gold~=nil,h.viewable,h.viewable,h.at~=nil,host.bankBalance~=nil}
  for i,t in ipairs(host.statTiles)do t.value:SetTextColor(unpack(known[i]and T.color.text or T.color.dim))end
  local status=ns.BankOpen and ns.BankOpen.open and ns.BankOpen.Text and ns.BankOpen.Text() or h.stale and "Stale contents" or ""
  tip(host.statTiles[4],"Last scanned: "..(age or unknown)..(h.scanner and "\nScanned by: "..h.scanner or "")..(status~="" and "\n"..status or "").."\nTime reflects the last change in the shared contents.")
  host.notice:SetText(not IsInGuild() and "" or not d.sharing and "Sharing off" or h.stale and "Contents stale" or "")
  if ns.BankVault then
   if state.mode=="Vault"then ns.BankVault.Refresh(host,h,points,d.ctx.now)else ns.BankVault.Hide(host)end
  end
  if rewards then
   for _,f in ipairs({host.filter,host.quality,host.type,host.slotFilter,host.usable,host.sort,host.member,host.tabFilter,host.historyMode,host.valuation,host.valueToggle,host.period,host.stock.panel,host.detail.panel,host.history.panel,host.donors.panel,host.podium,host.pinned,host.tabHost,host.grid,host.blank})do f:Hide()end
   if host.filterPanel then host.filterPanel:Hide()end
   host.mode:Refresh();rewards.Paint(host);return
  end
  host.cycleValues={Quality=state.quality,Type=state.class,Slot=state.slot,Tab=state.historyTab}
  host.mode:Refresh();host.usable:Refresh();host.sort:Refresh();host.historyMode:Refresh();host.period:Refresh()
  tip(host.quality,"Click to cycle item quality")
  host.quality.label:SetText(state.quality~=nil and ("Quality "..state.quality) or "Any quality")
  host.slotFilter.label:SetText(state.slot and (_G[state.slot] or state.slot) or "All slots");host.slotFilter.label.gameName=state.slot~=nil;if state.slot then gameText(host.slotFilter.label,host.measure,_G[state.slot] or state.slot) end;tip(host.slotFilter,state.slot and (_G[state.slot] or state.slot) or "All slots")
  host.type.label:SetText(state.class or "All types");host.type.label.gameName=state.class~=nil;tip(host.type,(state.class or "All types").."\nClick to cycle item types")
  if state.class then gameText(host.type.label,host.measure,state.class) end
  host.tabFilter.label:SetText(state.historyTab and ("Tab "..state.historyTab) or "All tabs")
  local stock,history,donors,vault=state.mode=="Stock",state.mode=="History",state.mode=="Donors",state.mode=="Vault"
  host.filter.hint:SetText(history and "Filter history" or "Filter bank items");host.filter:SetShown(stock or history)
  for _,f in ipairs({host.quality,host.type,host.slotFilter,host.usable,host.sort}) do f:SetShown(stock) end
  for _,f in ipairs({host.member,host.tabFilter,host.historyMode}) do f:SetShown(history) end
  host.valueToggle:SetShown(donors and V.pointsValuation==true);host.valueToggle.label:SetText(V.state.rawValue and "Use points"or "Raw value")
  host.valuation:SetShown(donors);host.valuation:SetText(V.valueLabel.." · observed deposits")
  host.period:SetShown(donors);host.tabHost:SetShown(vault and #h.tabs>S.zero)
  host.stock.panel:SetShown(stock and not d.empty);host.history.panel:SetShown(history and not d.empty)
  host.donors.panel:SetShown(donors and not d.empty);host.detail.panel:SetShown((stock or donors) and not d.empty)
  host.detail.heading:SetText(donors and "Donations" or "Locations and recent activity")
  host.podium:SetShown(donors and not d.empty);host.pinned:SetShown(donors and d.me~=nil and (not d.empty or d.empty=="donors"));host.grid:SetShown(vault and not d.empty)
  host.blank:SetHeight(donors and S.bankDonorBlankH or S.bankBodyH);host.blank:SetShown(d.empty~=nil)
  if d.empty then
   local text=V.emptyText[d.empty];local copy=text[2]
   if ns.BankOpen and ns.BankOpen.open and ns.BankOpen.Text then
    if d.empty=="reading" or d.empty=="scan" then copy=ns.BankOpen.Text()
    elseif d.empty=="unscanned" then copy=V.emptyText.unscanned[2]
    elseif d.empty=="history" then copy="No bank history has arrived from the bank yet."
    elseif d.empty=="historySharing" then copy="Turn on Share bank scans in Settings to read bank history."end
   end
   host.empty.headline:SetText(d.empty=="reading" and ns.BankOpen.silent and "Guild bank scan paused" or text[1]);host.empty.copy:SetText(copy)
  end
  if vault then
   for _,b in ipairs(host.tabs) do b:Hide() end
   -- Unknown indices stay navigable. No claim that an unscanned tab is purchased.
   local maximum=B.MAX_TABS
   for i=S.indexBase,maximum do
    local tab;for _,t in ipairs(h.tabs) do if t.index==i then tab=t end end
    local b=host.tabs[i]
    if not b then
     b=W.Button(host.tabHost,"",function()
      if W.Blocked()then return end
      state.tab=i;host.vaultChoice=nil;V.Refresh()
     end)
     b.icon=W.Texture(b);b.icon:SetSize(S.iconSmall,S.iconSmall);b.icon:SetPoint("LEFT",S.grid+S.pixel,S.zero)
     b.label:ClearAllPoints();b.label:SetPoint("LEFT",b.icon,"RIGHT",S.grid,S.zero);b.label:SetWordWrap(false)
     b.fill=W.Label(b,"","caps",true);b.fill:SetPoint("RIGHT",-S.grid-S.pixel,S.zero)
     b.focus=W.FocusRing(b);host.tabs[i]=b
    end
    local fallback="Tab "..i
    local name=tab and tab.name and tab.name:find("%S") and tab.name or fallback
    b:Show();b.icon:SetTexture(tab and tab.icon or T.media.bankUnknown)
    b.icon:SetDesaturated(not tab or not tab.visible);b.icon:SetVertexColor(unpack(tab and tab.visible and T.color.paper or T.color.dim))
    b.label:SetText(name);b.fill:SetText(tab and (tab.visible and tostring(tab.used) or "No access") or "")
    b.name=name;b.fallback=fallback;b.known=tab~=nil
    b.selected=state.tab==i;b.focus:SetShown(b.selected)
    b.label:SetTextColor(unpack(tab and tab.visible and T.color.text or T.color.dim))
    tip(b,name.."\n"..(not tab and "Open this tab in the bank to scan it" or not tab.visible and "No access" or tab.used.." / "..tab.slotCount.." slots used\nScanned by "..tab.scanner))
   end
   if not d.empty then host.grid:Refresh(gridRows(d.tab.slots),d.tab.index or state.tab) end
  elseif stock then
   host.stock:Refresh(d.rows,nil,state.text..tostring(state.quality)..tostring(state.class)..tostring(state.slot)..tostring(state.usable));host.detail:Refresh(d.detail,nil,state.item)
  elseif history then host.history:Refresh(d.rows,nil,state.category..state.text..tostring(state.member)..tostring(state.historyTab))
  else
   V.maximum=d.rows[S.indexBase] and d.rows[S.indexBase].value or S.indexBase
   local leaders={}
   for i,card in ipairs(host.podium.cards) do
    local donor=d.rows[i];card:SetShown(donor~=nil)
    if donor then
     leaders[donor.name]=true;donorRow(card,donor);card.score:Hide();V.LayoutRow(card);card.title:SetWidth(S.bankPodiumW-S.profItemInset-S.pad);gameText(card.title,card.measure,donor.name)
     card.podiumWinner=donor.rank==S.indexBase;card.focus:SetShown(card.podiumWinner or donor.name==state.donor)
    end
   end
   local others={};for _,r in ipairs(d.rows) do if r~=d.me and not leaders[r.name] then others[#others+1]=r end end
   host.donors:RefreshTable(others,nil,state.period,"No other donors in this period.");if d.me then donorRow(host.pinned,d.me);V.LayoutRow(host.pinned) end
   host.detail:Refresh(d.detail,nil,state.donor)
  end
 end,
}
UI.pages.bank.layout=function(host)ns.Layout.BankModes(host);if V.state.mode=='Rewards'and ns.MemberPoints and ns.MemberPoints.Layout then ns.MemberPoints.Layout(host)else V.Layout(host)end end

UI.pages.bank.release=function(host)
 host.snapshot=nil;host.vaultData=nil;host.vaultDeadline=nil
 -- The donor valuation closes over the points state; Donors sets it again on every draw.
 V.valueFunction=V.Value
 if host.rewards then host.rewards.snapshot=nil end
end
UI.pages.bank.hold={snapshot=function(frame,root)
 if frame==root then return V.Snapshot()end
 return ns.MemberPoints and ns.MemberPoints.Snapshot and ns.MemberPoints.Snapshot()
end}

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["BankPage.lua"]=true end
