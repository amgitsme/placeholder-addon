-- The only owner of panel rectangles. Pages supply rows, weights and minimums.
-- No saved state, messages or domain rules belong in this module.
local _,ns=...
local T,W=ns.Theme,ns.Widgets
local S=T.s
local L={};ns.Layout=L
local function distribute(total,items,gap,minimum)
 local available=math.max(S.zero,total-gap*(#items-1));local sizes,open={},{};local weight=S.zero
 for i,p in ipairs(items)do open[i]=true;weight=weight+(p.weight or 1)end
 local changed=true
 while changed and weight>0 do
  changed=false
  for i,p in ipairs(items)do if open[i]then
   local floor=p[minimum]or 0
   if available*(p.weight or 1)/weight<floor then sizes[i]=floor;available=available-floor;weight=weight-(p.weight or 1);open[i]=nil;changed=true end
  end end
 end
 for i,p in ipairs(items)do if open[i]then sizes[i]=math.max(0,available)*(p.weight or 1)/math.max(1,weight)end end
 return sizes
end
function L.Solve(width,height,rows,gap)
 gap=gap or S.rowGap
 local expanded={}
 for _,row in ipairs(rows)do
  local minimum=gap*(#row-1);for _,p in ipairs(row)do minimum=minimum+(p.minW or 0)end
  if minimum>width and #row>1 then
   for _,p in ipairs(row)do expanded[#expanded+1]={p,weight=row.weight,minH=row.minH,maxH=row.maxH}end
  else expanded[#expanded+1]=row end
 end
 -- Reserve content-sized rows first. Only uncapped rows take the surplus.
 local remainder=height-gap*math.max(S.zero,#expanded-S.indexBase)
 local flexible={}
 for _,row in ipairs(expanded)do
  if row.maxH then remainder=remainder-row.maxH
  else flexible[#flexible+1]=row end
 end
 local hs=distribute(remainder,flexible,S.zero,'minH')
 local y,flex=S.zero,S.indexBase;local result={}
 for ri,row in ipairs(expanded)do
  local h=row.maxH
  if not h then h=hs[flex];flex=flex+1 end
  local ws=distribute(width,row,gap,'minW');local x=S.zero
  for i,p in ipairs(row)do
   result[#result+1]={panel=p,x=x,y=y,w=p.width or ws[i],h=p.height or h,row=ri};x=x+ws[i]+gap
  end
  y=y+h+gap
 end
 return result
end
function L.Place(frame,parent,x,y,width,height)
 frame:ClearAllPoints();frame:SetPoint('TOPLEFT',parent,'TOPLEFT',x,-y);frame:SetSize(math.max(S.indexBase,width),math.max(S.indexBase,height))
end
function L.Panel(host,name,frame,weight,minW)
 return {name=name,frame=frame,weight=weight or 1,minW=minW or S.hitMin}
end
function L.Render(host,rows,width,height)
 local rects=L.Solve(width or host:GetWidth(),height or host:GetHeight(),rows)
 host.layoutPanels={};host.layoutRects=rects
 for _,r in ipairs(rects)do
  local p=r.panel
  if p.fitHeight then r.h=p.fitHeight(r.w,r.h)end
  if p.frame.fixedResult then L.ResultSlot(p.frame)else L.Place(p.frame,host,r.x,r.y,r.w,r.h)end;p.frame.layoutRow=r.row
  host.layoutPanels[#host.layoutPanels+1]=p
  if p.resize then p.resize(p.frame,r.w,r.h)end
  if p.frame.Layout and p.frame.headline then p.frame.Layout()end
  if p.frame.GetChildren then
   for _,child in ipairs({p.frame:GetChildren()})do if child.Layout and child.headline then child:SetSize(r.w,r.h);child.Layout()end end
  end
 end
 return rects
end
function L.ListSize(list,width,height)
 if list.Resize then list:Resize(width,height)else list:SetSize(width,height)end
 if list.measureExtent and list.scrollBar and not list.scrollRows then
  list.contentExtent=list.measureExtent(list.rows);list.scrollViewport=height
  list.scrollBar:SetShown(list.contentExtent>height+S.pixel)
 end
end
function L.ListPanel(parent,list,title,name)
 local f=ns.Errors.CreateFrame('Frame',nil,parent);W.Surface(f,'raised')
 title:SetParent(f);title:ClearAllPoints();title:SetPoint('TOPLEFT',S.pad,-S.rowPad)
 list:SetParent(f);W.ReflowSurfaces(list)
 local p=L.Panel(parent,name,f)
 p.resize=function(_,width,height)
  title:SetWidth(width-S.pad-S.pad)
  local top=S.rowPad+math.max(title:GetStringHeight(),S.buttonH)+S.rowGap
  local innerW=width-S.rowGap-S.rowGap
  local innerH=math.max(S.hitMin,height-top-S.rowGap)
  L.Place(list,f,S.rowGap,top,innerW,innerH)
  L.ListSize(list,innerW,innerH)
 end
 return p
end
function L.TablePanel(parent,list,name,weight,minW)
 local panel=L.Panel(parent,name,list.panel,weight,minW)
 panel.resize=function(_,width,height)list:LayoutTable(width,height)end
 return panel
end
function L.Fixed(panel,height)return {panel,weight=S.zero,minH=height,maxH=height}end
function L.BankModes(host)
 if not host.modePanel then
  host.modePanel=ns.Errors.CreateFrame('Frame',nil,host)
  host.modeNaturalW=host.mode:GetWidth();host.mode:SetParent(host.modePanel);host.notice:SetParent(host.modePanel)
 end
 L.Place(host.mode,host.modePanel,S.zero,S.zero,host.modeNaturalW,S.buttonH)
 host.notice:ClearAllPoints();host.notice:SetPoint('TOPLEFT',S.bankNoticeX,S.zero)
end
function L.ListHint(list,text,visible)
 if not list.nextStep then list.nextStep=W.Label(list,text,'small',true);list.nextStep:SetWordWrap(true);list.nextStep:SetNonSpaceWrap(false)end
 local hint=list.nextStep;hint:SetWidth(list:GetWidth()-S.pad-S.pad)
 local top=(list.contentExtent or S.zero)+S.rowGap
 hint:ClearAllPoints();hint:SetPoint('TOPLEFT',S.pad,-top)
 hint:SetShown(visible~=false and top+hint:GetStringHeight()+S.rowPad<=list:GetHeight()and not(list.scrollBar and list.scrollBar:IsShown()))
end
function L.DrawerContent(drawer)
 local U=ns.UI
 local offset=U.active=="members" and S.buttonH+S.rowGap or S.zero
 local width=S.drawerW
 local inner=width-S.inset-S.inset
 local top=S.inset+drawer.icon:GetHeight()+S.lineGap+drawer.name:GetStringHeight()+S.lineGap+drawer.facts:GetStringHeight()+S.rowGap
 if drawer.bankTabs then
  L.Place(drawer.bankTabs,drawer,S.inset,top,drawer.bankTabs:GetWidth(),S.buttonH)
  top=top+S.buttonH+S.rowGap
 end
 local available=U.content:GetHeight()-offset-top-S.inset-S.buttonH-S.rowGap
 local bodyH,gap=S.zero,S.rowGap
 if drawer.bank and drawer.bank:IsShown()then
  local bank=drawer.bank
  local header=S.rowPad+bank.gold:GetStringHeight()+S.lineGap+bank.items:GetStringHeight()
  local list=bank.list
  local historyY=header+S.rowGap
  if #list.rows>0 then
   local height=math.min(list.contentExtent or S.zero,math.max(S.hitMin,available-historyY))
   L.ListSize(list,inner,height)
   L.Place(list,bank,S.zero,historyY,inner,height)
   bodyH=historyY+height
   if not list.scrollBar:IsShown()then gap=S.zero end
  else
   L.Place(bank.missing,bank,S.zero,historyY,inner,bank.missing:GetStringHeight())
   bodyH=historyY+bank.missing:GetStringHeight()
  end
  L.Place(bank,drawer,S.inset,top,inner,bodyH)
 elseif drawer.professions and drawer.professions:IsShown()then
  local list=drawer.professions
  bodyH=math.min(list.contentExtent or S.zero,math.max(S.hitMin,available))
  L.ListSize(list,inner,bodyH)
  L.Place(list,drawer,S.inset,top,inner,bodyH)
  if not list.scrollBar:IsShown()then gap=S.zero end
 elseif drawer.more:IsShown()then
  bodyH=drawer.more:GetStringHeight()
  L.Place(drawer.more,drawer,S.inset,top,inner,bodyH)
 end
 local closeY=top+bodyH+gap
 L.Place(drawer.close,drawer,(width-S.buttonW)*S.half,closeY,S.buttonW,S.buttonH)
 L.Place(drawer,U.content,U.content:GetWidth()-width,offset,width,closeY+S.buttonH+S.inset)
end
function L.ContentOverlay(frame,width)
 local U=ns.UI;local extra=(U.heroHeight or S.hero)-S.hero
 local contentW=U.frame:GetWidth()-S.contentX-S.inset
 local contentH=U.frame:GetHeight()-S.contentTop-S.header-extra-S.inset
 width=width or contentW
 L.Place(frame,U.frame,S.contentX+contentW-width,S.contentTop+S.header+extra,width,contentH)
end
-- Every points screen retains the same window-relative result band.
-- Its text can change without moving any control or changing its panel share.
function L.ResultSlot(slot)
 slot.fixedResult=true;slot:ClearAllPoints();slot:SetSize(S.pointsResultW,S.pointsResultH)
 slot:SetPoint('TOPLEFT',ns.UI.frame,'BOTTOM',-S.pointsResultW*S.half,S.pointsResultBottom+S.pointsResultH)
end
function L.SearchOverlay(frame,count)
 local U=ns.UI;local extra=(U.heroHeight or S.hero)-S.hero
 local available=U.frame:GetHeight()-S.contentTop-S.header-extra-S.inset
 local height=count>S.zero and count*(S.searchRowH+S.rowGap)+S.rowGap or (frame.empty and frame.empty:FitHeight(S.drawerW)or S.memberEmptyH)
 L.Place(frame,U.frame,U.frame:GetWidth()-S.inset-S.drawerW,S.contentTop+S.header+extra,S.drawerW,math.min(available,height))
 if frame.empty then frame.empty:SetSize(S.drawerW,math.min(available,height));frame.empty.Layout()end
end

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["Layout.lua"]=true end
