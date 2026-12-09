-- Display model and presentation only: no record writes or transport changes.
local _,ns=...
local CreateFrame=ns.Errors.CreateFrame
local T,S,W,UI=ns.Theme,ns.Theme.s,ns.Widgets,ns.UI
local V=ns.ProfessionView
local function section(parent,title,depth)
 local panel=CreateFrame("Frame",nil,parent)
 W.Surface(panel,depth or "raised")
 W.PanelHeading(panel,title)
 return panel
end
-- One handler per row kind; each reads the row's current record from row.record.
local function catalogueClick(row)
 local p=row.record;if not p then return end
 V.state.line=p.line;V.state.recipe=nil;V.state.member=nil;V.Refresh()
end
local function recipeClick(row)
 local entry=row.record
 if not entry or W.Blocked() or V.InsertLink(entry.details)then return end
 V.state.recipe=entry.recipeId;V.state.crafter=nil;V.Refresh()
end
local function detailClick(row)
 local entry=row.record;if entry then V.InsertLink(entry.details)end
end
local function catalogueRow(row,p)
 row.title:SetText(p.name)
 row.meta:SetText(V.Plural(p.crafters,"crafter").." · "..p.online.." online")
 row:Select(V.state.line==p.line)
 row.tip=p.name.."\n"..row.meta:GetText()
 row.record=p;row:SetScript("OnClick",catalogueClick)
end
local function recipeRow(row,entry)
 if V.state.mode=="Crafters" then
  V.Crafter(row,entry);row:Rank(nil)
  return
 end
 V.ItemRow(row,entry.details,entry.name)
 local online=S.zero
 for _,crafter in ipairs(entry.knownBy)do if crafter.online then online=online+1 end end
 row.meta:SetText(V.Plural(#entry.knownBy,"crafter").." · "..online.." online")
 row:Select(V.state.recipe==entry.recipeId)
 local item=entry.details.item
 row.tip=table.concat({entry.name,item and item.name or entry.name,
  item and table.concat({item.kind or "",item.slot or ""}," · ") or "",row.meta:GetText()},"\n")
 row.record=entry;row:SetScript("OnClick",recipeClick)
end
local function detailRow(row,entry)
 V.ItemRow(row,entry.details,entry.name,true)
 row.meta:SetText(V.ItemText(entry.details))
 row.tip=entry.name.."\n"..(entry.details.item and entry.details.item.name or entry.name)
 row.record=entry;row:SetScript("OnClick",detailClick)
end
local function reagentRow(row,reagent)
 local item=reagent.item
 local name=item and item.name or ("Item #"..reagent.id)
 V.ItemRow(row,{item=item},name)
 if not row.icon:IsShown()then row.icon:SetAtlas(T.icon.empty);row.icon:Show()end
 row.icon:SetSize(S.profReagentIcon,S.profReagentIcon);row.textInset=S.pad+S.profReagentIcon+S.rowGap
 row.meta:SetText("");row.count:SetText(reagent.quantity and ("×"..reagent.quantity) or "")
 row.tip=name;row:SetScript("OnClick",nil)
end
local function whisper(name)
 if W.Blocked()then return end
 local open=ChatFrameUtil and ChatFrameUtil.SendTell or ChatFrame_SendTell
 if open then open(name,DEFAULT_CHAT_FRAME)end
end
local function knowerClick(row)
 local crafter=row.record;if crafter then whisper(crafter.name)end
end
local function knowerRow(row,crafter)
 V.Crafter(row,crafter);row:Rank(nil);row.count:SetText("")
 row.meta:SetText("Whisper");row.tip=crafter.name.."\n"..(crafter.online and "Online now" or "Offline").." · Whisper"
 row.record=crafter;row:SetScript("OnClick",knowerClick)
end
UI.RegisterPage{
 id="professions",title="Professions",icon=T.icon.professions,order=T.order.professions,
 build=function(host)
  host:HookScript("OnHide",function() GameTooltip:Hide() end)
  host.cataloguePanel=section(host,"Professions")
  host.recipePanel=section(host,"Recipes")
  host.crafterPanel=section(host,"Recipe details")
  local left,middle,right=host.cataloguePanel,host.recipePanel,host.crafterPanel
 if ns.CraftingView then
  host.orders=W.Button(left,"Crafting orders",function() ns.CraftingView.Open() end)
  host.requestCraft=W.Button(right,"Request craft",function()
   local selected=UI.Held(host,"snapshot") and UI.Held(host,"snapshot").selected
   if selected then ns.CraftingView.Request(selected.recipeId,V.state.member~=ns.Sync.me and V.state.member or nil) end
  end,true)
  host.craftFlag=W.Toggle(right,"I craft this for the guild",function()
   local selected=UI.Held(host,"snapshot") and UI.Held(host,"snapshot").selected
   return selected and ns.Craft and ns.Craft.Preference(ns.Sync.me).flags[selected.recipeId]
  end,function(v)
   local selected=UI.Held(host,"snapshot") and UI.Held(host,"snapshot").selected
   if selected and ns.Craft then
    ns.Craft.Availability(ns.Craft.Preference(ns.Sync.me).open,selected.recipeId,v)
    V.Refresh()
   end
  end)
 end
  host.catalogue=V.List(left,S.profLeft,S.profListH,S.profPageExtent,catalogueRow,true)
  host.hint=W.Label(left,"Pick a profession to see recipes and who can craft them.","small",true)
  host.scans=W.Label(left,"Your scans","small")
  host.prompt=W.Label(left,"","caps",true)
  host.scanState=W.Label(left,"","caps",true)
  for _,label in ipairs({host.hint,host.prompt,host.scanState})do
   label:SetWordWrap(true);label:SetNonSpaceWrap(false)
  end
  host.mode=W.Segmented(middle,{"Recipes","Crafters"},function()return V.state.mode end,
   function(mode)V.state.mode=mode;V.state.filter="";host.filter:SetText("");V.Refresh()end,S.chipW)
  local filter=W.Field(middle,S.profMain,"search");host.filter=filter
  filter:SetScript("OnTextChanged",function() V.state.filter=filter:GetText();V.Refresh() end)
  W.Tip(filter,"Filter recipe names or crafter names")
  host.filterHint=W.Hint(filter,"Filter recipes");filter.hint=host.filterHint
  host.member=W.Button(middle,"",function()V.state.member=nil;V.Refresh()end)
  local chip=host.member
  chip.label:ClearAllPoints();chip.label:SetPoint("LEFT",S.rowPad,S.zero);chip.label:SetWordWrap(false);chip.label:SetMaxLines(S.indexBase)
  chip.close=W.Symbol(chip,"close");chip.close:SetPoint("RIGHT",-S.rowPad,S.zero)
  chip.measure=W.Label(chip,"","small");chip.measure:Hide()
  W.Tip(chip,function()return "Showing recipes known by "..(V.state.member or "").." · Clear filter"end)
  host.list=V.List(middle,S.profMain,S.profListH,S.profPageExtent,recipeRow,true)
  host.blank=CreateFrame("Frame",nil,middle);host.empty=W.Empty(host.blank,"","")
  host.recipe=V.Row(right,S.profDetail,S.profPageExtent,S.profTitleLines)
  host.reagentHeading=W.Label(right,"Reagents","small")
  host.noReagents=W.Label(right,"No reagents listed","caps",true)
  host.reagents=V.List(right,S.profDetail,S.profListH,S.profReagentExtent,reagentRow,true)
  host.craftSection=section(right,"Who can craft","overlay")
  host.detail=host.craftSection.panelHeading
  host.knowers=V.List(host.craftSection,S.profDetail,S.profListH,S.profPageExtent,knowerRow,true)
  host.knowers.endGap=S.rowGap
  host.detailEmpty=W.Label(right,"Select a recipe to see its reagents and crafters.","small",true)
  host.detailEmpty:SetWordWrap(true);host.detailEmpty:SetNonSpaceWrap(false)
 end,
 refresh=function(host)
  if W.Blocked() or not host:IsVisible() then return end
  host.redraws=(host.redraws or S.zero)+1
  local orders=ns.CraftingView and ns.Craft and ns.Craft.Ready()
  local showing=orders and ns.CraftingView.active
  for _,p in ipairs({host.cataloguePanel,host.recipePanel,host.crafterPanel}) do p:SetShown(not showing) end
  if showing then
   if not host.crafting then ns.CraftingView.Build(host) end
   return
  end
  if host.crafting then host.crafting:Hide() end
  if host.orders then host.orders:SetShown(not not orders) end
  local data=V.Snapshot();host.snapshot=data
  host.mode:Refresh()
  local recipes=V.state.mode=="Recipes"
  host.filterHint:SetText(recipes and "Filter recipes" or "Filter crafters");host.filterHint:SetShown(V.state.filter=="")
  local filtered=recipes and V.state.member~=nil
  host.member:SetShown(filtered)
  host.member.label:SetText(filtered and ("Showing recipes known by "..V.state.member) or "")
  local selected=data.selected and (not recipes or not data.empty) and data.selected
  host.recipe:SetShown(not not selected)
  if host.requestCraft then
   host.requestCraft:SetShown(not not (orders and selected and selected.details.itemId))
   host.craftFlag:SetShown(not not (orders and selected and ns.CraftingRuntime.Knows(ns.Sync.me,selected.recipeId)))
   if host.craftFlag:IsShown() then host.craftFlag:Refresh() end
  end
  host.craftSection:SetShown(not not selected);host.reagentHeading:SetShown(not not selected)
  host.reagents:SetShown(selected and #selected.details.reagents>S.zero or false)
  host.noReagents:SetShown(selected and #selected.details.reagents==S.zero or false)
  host.detailEmpty:SetShown(not selected)
  host.crafterPanel.panelHeading:SetShown(not selected)
  host.list:SetShown(not data.empty);host.blank:SetShown(data.empty~=nil)
  if data.empty then
   local copy=V.emptyText[data.empty]
   host.empty.headline:SetText(copy[1]);host.empty.copy:SetText(copy[2])
  end
  host.hint:SetShown(not V.state.line)
  host.prompt:SetText(data.prompt or "");host.prompt:SetShown(data.pending and data.prompt and data.prompt~="" or false)
  host.scanState:SetText(data.scanState or "");host.scanState:SetShown(data.scanState~=nil)
  host.scans:SetShown(host.prompt:IsShown() or host.scanState:IsShown())
 end,
 search=V.Search,
}
local function listAt(list,panel,x,y,width,height,rows,subject)
 local L=ns.Layout
 L.Place(list,panel,x,y,width,height)
 list:Refresh(rows,nil,subject)
end
local function heading(panel,text)
 local label=panel.panelHeading
 label:SetText(text)
 label:SetWidth(panel:GetWidth()-S.pad-S.pad)
 label:SetWordWrap(false);label:SetMaxLines(S.indexBase)
 return S.rowGap+label:GetStringHeight()+S.rowGap
end
local function floatLabel(label,panel,top,width)
 label:ClearAllPoints();label:SetPoint("TOPLEFT",S.pad,-top);label:SetWidth(width)
 return label:GetStringHeight()+S.rowGap
end
local function catalogueLayout(h,data)
 local panel=h.cataloguePanel
 local top=heading(panel,"Professions")
 local inner=panel:GetWidth()-S.pad-S.pad
 if h.orders and h.orders:IsShown() then
  local width=math.min(inner,h.orders.label:GetStringWidth()+S.pad+S.pad)
  ns.Layout.Place(h.orders,panel,S.pad,top,width,S.buttonH)
  top=top+S.buttonH+S.rowGap
 end
 local tail=S.zero
 for _,label in ipairs({h.hint,h.scans,h.prompt,h.scanState}) do
  if label:IsShown()then label:SetWidth(inner);tail=tail+label:GetStringHeight()+S.rowGap end
 end
 local height=math.min(#data.catalogue*S.profPageExtent,math.max(S.zero,panel:GetHeight()-top-tail-S.rowGap))
 h.catalogue:SetShown(#data.catalogue>S.zero)
 if h.catalogue:IsShown()then
  listAt(h.catalogue,panel,S.pad,top,inner,height,data.catalogue,"Catalogue")
  top=top+height
 end
 for _,label in ipairs({h.hint,h.scans,h.prompt,h.scanState}) do
  if label:IsShown()then top=top+floatLabel(label,panel,top,inner)end
 end
 panel:SetHeight(top)
end
local function recipesLayout(h,data)
 local L=ns.Layout
 local panel=h.recipePanel
 local inner=panel:GetWidth()-S.pad-S.pad
 local top=heading(panel,V.state.mode)
 L.Place(h.mode,panel,S.pad,top,h.mode:GetWidth(),S.buttonH);top=top+S.buttonH+S.rowGap
 L.Place(h.filter,panel,S.pad,top,inner,S.buttonH);top=top+S.buttonH+S.rowGap
 if h.member:IsShown()then
  local label=h.member.label
  label:SetText("Showing recipes known by "..V.state.member)
  local width=math.min(inner,label:GetStringWidth()+S.iconSmall+S.rowPad+S.rowPad+S.rowGap)
  label:SetWidth(width-S.iconSmall-S.rowPad-S.rowPad-S.rowGap)
  V.WordText(label,h.member.measure,label:GetText(),S.profNameLines)
  L.Place(h.member,panel,S.pad,top,width,S.buttonH);top=top+S.buttonH+S.rowGap
 end
 if data.empty then
  local height=h.empty:FitHeight(inner)
  L.Place(h.blank,panel,S.pad,top,inner,height)
  h.empty:SetSize(inner,height);h.empty.Layout()
  h.list:Refresh({},nil,"Empty")
  panel:SetHeight(top+height+S.rowGap)
 else
  local height=math.min(#data.rows*S.profPageExtent,panel:GetHeight()-top-S.rowGap)
  listAt(h.list,panel,S.pad,top,inner,height,data.rows,
   tostring(V.state.line)..":"..V.state.mode..":"..V.state.filter..":"..tostring(V.state.member))
  panel:SetHeight(top+height+S.rowGap)
 end
end
local function recipeDetailLayout(h,selected)
 local L=ns.Layout
 local panel=h.crafterPanel
 local width=panel:GetWidth()-S.pad-S.pad
 if not selected then
  local top=heading(panel,"Recipe details")
  panel:SetHeight(top+floatLabel(h.detailEmpty,panel,top,width))
  return
 end
 local top=S.rowGap
 L.Place(h.recipe,panel,S.pad,top,width,h.recipe:GetHeight())
 top=top+V.LayoutRow(h.recipe,selected,detailRow)
 for _,b in ipairs({h.requestCraft,h.craftFlag}) do
  if b:IsShown() then
   L.Place(b,panel,S.pad,top,width,S.buttonH);top=top+S.buttonH+S.rowGap
  end
 end
 top=top+floatLabel(h.reagentHeading,panel,top,width)
 local reagents=selected.details.reagents
 local natural=#reagents*S.profReagentExtent
 local craft=h.craftSection
 local craftTop=S.rowGap+T.type.title+S.rowGap
 local available=panel:GetHeight()-top-craftTop-S.rowGap-S.rowGap
 local minCrafters=math.min(#selected.knownBy,S.officerSecond)*S.profPageExtent
 local reagentHeight=math.min(natural,math.max(S.profReagentExtent,available-minCrafters))
 if #reagents>S.zero then
  -- In a long recipe, leave room for at least one crafter before either list scrolls.
  listAt(h.reagents,panel,S.pad,top,width,reagentHeight,reagents,V.state.recipe)
  top=top+reagentHeight
 else top=top+floatLabel(h.noReagents,panel,top,width)end
 local knowerHeight=math.min(#selected.knownBy*S.profPageExtent,math.max(S.profPageExtent,panel:GetHeight()-top-craftTop-S.rowGap-S.rowGap))
 L.Place(craft,panel,S.pad,top,width,craftTop+knowerHeight)
 craftTop=heading(craft,"Who can craft")
 listAt(h.knowers,craft,S.pad,craftTop,width-S.pad-S.pad,knowerHeight-S.rowGap,selected.knownBy,V.state.recipe)
 panel:SetHeight(top+craft:GetHeight()+S.rowGap)
end
UI.pages.professions.layout=function(h)
 if h.crafting and ns.CraftingView.active and ns.Craft and ns.Craft.Ready() then ns.CraftingView.Layout(h);return end
 local L=ns.Layout;local data=h.snapshot;if not data then return end
 local recipes=V.state.mode=="Recipes"
 local main={
  L.Panel(h,"Profession catalogue",h.cataloguePanel,S.profLeftWeight,S.profPageLeftMin),
  L.Panel(h,recipes and "Recipes" or "Crafters",h.recipePanel,S.profMainWeight,S.profPageMainMin),
 }
 main[#main+1]=L.Panel(h,"Recipe details",h.crafterPanel,S.profRightWeight,S.profPageRightMin)
 L.Render(h,{main})
 catalogueLayout(h,data);recipesLayout(h,data)
 recipeDetailLayout(h,(not recipes or not data.empty) and data.selected)
end

UI.pages.professions.release=function(host)host.snapshot=nil end
UI.pages.professions.hold={snapshot=function()return V.Snapshot()end}

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["ProfessionPage.lua"]=true end
