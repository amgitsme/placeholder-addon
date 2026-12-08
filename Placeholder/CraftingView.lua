local _,ns=...
local T,S,W,UI,L=ns.Theme,ns.Theme.s,ns.Widgets,ns.UI,ns.Layout
local C,G=ns.CraftingOrders,ns.CraftingRuntime
local M,limits=T.crafting,C.Limits
local inset=S.pad+S.pad
local rowInset=S.rowPad+S.rowPad
local rowGaps=S.rowGap+S.rowGap
local CreateFrame=ns.Errors.CreateFrame
local V={tab="Incoming"}
ns.CraftingView=V
local days={"No rush","Today","This week"}
local rowHeight=S.buttonH+S.rowGap
local function craft() return ns.Craft end
local function me() return ns.Sync.me end
local function refresh() ns.ProfessionView.Refresh() end
local function message(ok,why)
 V.status=not ok and why or nil
 refresh()
end
local function button(p,text,fn,primary)
 local b=W.Button(p,text,function() if not W.Blocked() then fn() end end,primary)
 b:SetWidth(math.max(S.hitMin,b.label:GetStringWidth()+inset))
 return b
end
local function label(p,text,style,dim)
 local l=W.Label(p,text or "",style or "small",dim)
 l:SetWordWrap(true);l:SetNonSpaceWrap(true)
 return l
end
local function field(p,width,kind,len)
 local f=W.Field(p,width,kind)
 f:SetAutoFocus(false);if f.SetMaxLetters then f:SetMaxLetters(len) end;f:SetTextInsets(S.rowGap,S.rowGap,S.zero,S.zero)
 f:SetScript("OnEscapePressed",function() f:ClearFocus() end)
 f:SetScript("OnEnterPressed",function() f:ClearFocus() end)
 return f
end
local function panel(p,depth)
 local f=CreateFrame("Frame",nil,p)
 W.Surface(f,depth or "raised")
 return f
end
local function place(f,p,x,y,w,h) L.Place(f,p,x,y,w or f:GetWidth(),h or f:GetHeight()) end
local function line(f,p,text,x,y,w)
 f:SetText(text or "");f:SetWidth(w)
 local h=f:GetStringHeight()
 place(f,p,x,y,w,h)
 return y+h+S.rowGap
end
local function id(row) return row.key end
local function sorted(map)
 local keys={}
 for k in pairs(map) do keys[#keys+1]=k end
 table.sort(keys)
 return keys
end
local function roster()
 return craft() and craft().Ready()
end
local function ownAllocation(order)
 return order.allocations[me()]
end
local function selectTab(tab,order)
 V.tab,V.id,V.draft,V.find,V.choosing,V.status,V.moderating,V.offerQuantity,V.filter=tab,order,nil,nil,nil,nil,nil,nil,nil
 refresh()
end
function V.Reset()
 V.active,V.draft,V.find,V.choosing,V.id,V.status,V.moderating,V.offerQuantity=nil,nil,nil,nil,nil,nil,nil,nil
 if V.tracker then V.tracker:Hide() end
end
function V.Exit() V.Reset();V.Tracker();refresh() end
function V.Open(tab)
 if W.Blocked() or not roster() then return false end
 V.active=true
 if not UI.frame or not UI.frame:IsShown() then UI.Open() end
 selectTab(tab or "Incoming")
 return UI.SelectPage("professions")
end
function V.OpenOrder(orderId)
 local o=craft() and craft().Orders()[orderId]
 if not o then return false end
 local tab=C.Closed(o,GetServerTime()) and "History" or o.requester==me() and "Mine" or "Incoming"
 if not V.Open(tab) then return false end
 selectTab(tab,orderId)
 return true
end
function V.Request(recipe,crafter)
 if W.Blocked() or not roster() then return false end
 selectTab("Mine")
 V.active,V.draft=true,{recipe=recipe,quantity="1",tip="",note="",crafter=crafter,needed=days[1],bring={}}
 if not UI.frame or not UI.frame:IsShown() then UI.Open() end
 return UI.SelectPage("professions")
end

local itemIndex
local function itemResults(query,one)
 local view=ns.ProfessionView
 local records,ctx=view.Records(),view.Context()
 local needle=query:match("^%s*(.-)%s*$"):lower()
 local item=tonumber(needle:match("item:(%d+)"))
 if not item and needle=="" then return {} end
 -- Tooltip lookups share a reverse index; scan directory records only when
 -- their identity changes, or when client recipe details are still loading.
 local now=GetTime()
 local same=itemIndex and itemIndex.db==ns.DB and itemIndex.records==records
 if not same and itemIndex and itemIndex.db==ns.DB then
  same=true
  for k,row in pairs(records) do if itemIndex.records[k]~=row then same=false;break end end
  if same then for k in pairs(itemIndex.records) do if not records[k] then same=false;break end end end
 end
 if not same or itemIndex.retry and itemIndex.retry<now then
  itemIndex={db=ns.DB,records=records,rows={},items={}}
  local seen={}
  for _,profession in ipairs(ns.Professions.Catalogue(records,ctx)) do
   for _,recipe in ipairs(ns.Professions.RecipesOf(records,ctx,profession.line)) do
    local rid=recipe.recipeId
    if not seen[rid] then
     seen[rid]=true
     local d=view.items.Get(rid)
     if d.itemId then
      local row={key=rid,name=d.item and d.item.name or recipe.name,recipe=recipe.name,item=d.itemId}
      itemIndex.rows[#itemIndex.rows+1]=row
      local list=itemIndex.items[d.itemId] or {}
      list[#list+1]=row;itemIndex.items[d.itemId]=list
      if not d.item or not d.item.name then itemIndex.retry=now+G.DirectoryRetry end
     else itemIndex.retry=now+G.DirectoryRetry end
    end
   end
  end
  table.sort(itemIndex.rows,function(a,b) return a.name==b.name and a.key<b.key or a.name<b.name end)
 end
 if item then return itemIndex.items[item] or {} end
 if one then return {} end
 local hits={}
 for _,r in ipairs(itemIndex.rows) do
  if r.name:lower():find(needle,1,true) or r.recipe:lower():find(needle,1,true) then hits[#hits+1]=r end
 end
 return hits
end

function V.OpenSearch(query)
 if not V.Open("Incoming") then return false end
 local code=query:upper():match("^#([%x]+)$")
 if code then
  local found
  for oid,order in pairs(craft().Orders()) do
   if C.Code(oid)==code and (craft().Incoming(order) or order.requester==me()) then
    if found then message(false,"Several orders match that code.");return true end
    found=order
   end
  end
  if found then selectTab(found.requester==me() and "Mine" or "Incoming",found.id)
  else message(false,"That crafting order is unavailable.");end
  return true
 end
 local hits=itemResults(query)
 if #hits==1 then return V.Request(hits[1].key) end
 V.find=query
 V.focusSearch=true
 refresh()
 return true
end
function V.InstallLinks()
 if V.links then return end
 V.links=true
 local function insert(link)
  if V.find==nil or not V.active or UI.active~="professions" or not UI.frame or not UI.frame:IsShown() or W.Blocked() then return end
  local host=UI.built.professions
  local field=host and host.crafting and host.crafting.search.field
  if field and field:HasFocus() and type(link)=="string" and link:find("item:",1,true) then
   V.find=link
   ns.ProfessionView.Refresh()
  end
 end
 if hooksecurefunc then
  if type(ChatEdit_InsertLink)=="function" then hooksecurefunc("ChatEdit_InsertLink",ns.Errors.Wrap("craft:link",insert)) end
  if ChatFrameUtil and type(ChatFrameUtil.InsertLink)=="function" then
   hooksecurefunc(ChatFrameUtil,"InsertLink",ns.Errors.Wrap("craft:link",insert))
  end
  if type(HandleModifiedItemClick)=="function" then
   hooksecurefunc("HandleModifiedItemClick",ns.Errors.Wrap("craft:modified-link",function(link)
    if IsShiftKeyDown and IsShiftKeyDown() then insert(link) end
   end))
  end
  if type(SetItemRef)=="function" then
   hooksecurefunc("SetItemRef",ns.Errors.Wrap("craft:item-ref",function(link,_,mouse)
    if mouse=="RightButton" and roster() and not W.Blocked() and type(link)=="string" and #itemResults(link,true)>0 then
     V.OpenSearch(link)
    end
   end))
  end
 end
 local function tooltip(t,data)
  if not roster() or W.Blocked() or t.phCraftHint then return end
  local item=data and data.id
  if issecretvalue and issecretvalue(item) then return end
  if not item and t.GetItem then
   local _,link=t:GetItem()
   if issecretvalue and issecretvalue(link) then return end
   item=type(link)=="string" and tonumber(link:match("item:(%d+)"))
  end
  if type(item)~="number" or #itemResults("item:"..item,true)==0 then return end
  t.phCraftHint=true
  local color=T.color.queued
  if t==ItemRefTooltip then
   if not t.phCraftButton then
    t.phCraftButton=button(t,"Request craft",function()
     if t.phCraftItem then V.OpenSearch("item:"..t.phCraftItem) end
    end,true)
    t.phCraftButton:SetPoint("BOTTOMLEFT",t,"BOTTOMLEFT",S.pad,S.pad)
   end
   t.phCraftItem=item
   t:AddLine(" ",color[1],color[2],color[3],true)
   t:AddLine(" ",color[1],color[2],color[3],true)
   t:AddLine(" ",color[1],color[2],color[3],true)
   t.phCraftButton:Show()
  else
   t:AddLine("Shift-click into the order search or right-click the item link in chat.",color[1],color[2],color[3],true)
  end
 end
 if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item then
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item,ns.Errors.Wrap("craft:tooltip",tooltip))
 elseif GameTooltip and GameTooltip.HasScript and GameTooltip:HasScript("OnTooltipSetItem") then
  GameTooltip:HookScript("OnTooltipSetItem",ns.Errors.Wrap("craft:tooltip",tooltip))
 end
 for _,name in ipairs({"GameTooltip","ItemRefTooltip"}) do
  local t=_G[name]
  if t then t:HookScript("OnTooltipCleared",ns.Errors.Wrap("craft:tooltip-clear",function(self)
   self.phCraftHint,self.phCraftItem=nil,nil
   if self.phCraftButton then self.phCraftButton:Hide() end
  end)) end
 end
end

local function chooserList(parent,onPick)
 return W.WholeList(parent,function(host)
  local b=button(host,"Choose",function() end)
  b.label:ClearAllPoints();b.label:SetPoint("LEFT",S.rowPad,S.zero);b.label:SetJustifyH("LEFT")
  b.label:SetWordWrap(true);b.label:SetNonSpaceWrap(true)
  return b
 end,function(b,row)
  b.label:SetText(row.name)
  b.label:SetWidth(b:GetWidth()-rowInset)
  local height=math.max(S.buttonH,b.label:GetStringHeight()+rowGaps)
  b:SetHeight(height)
  b:SetScript("OnClick",function() if not W.Blocked() then onPick(row) end end)
  return height+S.rowGap
 end,id)
end
local function materialRow(parent)
 local f=panel(parent,"overlay")
 f.name=label(f);f.need=label(f);f.have=label(f)
 f.name.gameName=true
 f.name:SetNonSpaceWrap(false);f.name:SetMaxLines(S.profNameLines)
 f.need:SetWordWrap(false);f.need:SetJustifyH("RIGHT")
 f.measure=label(f);f.measure:SetWordWrap(false);f.measure:Hide()
 f.toggle=W.Toggle(f,"I bring",function() return f.bring end,function(v) V.draft.bring[f.item]=v;refresh() end)
 return f
end
local function bindMaterial(f,row)
 local width=f:GetWidth()
 local toggle=S.hitMin+S.grid+S.rowGap+f.toggle.label:GetStringWidth()+S.rowPad
 local space=width-rowInset-toggle-S.rowGap
 f.need:SetText("Need "..row.need)
 local countWidth=f.need:GetStringWidth()
 local nameWidth=space-countWidth-S.rowGap
 f.name:SetText(row.name);f.name:SetWidth(nameWidth)
 ns.ProfessionView.WordText(f.name,f.measure,row.name,S.profNameLines)
 local y=line(f.name,f,f.name:GetText(),S.rowPad,S.rowGap,nameWidth)
 line(f.need,f,f.need:GetText(),S.rowPad+space-countWidth,S.rowGap,countWidth)
 y=line(f.have,f,row.have,S.rowPad,y,space)
 f.item,f.bring=row.key,row.bring
 place(f.toggle,f,width-toggle,S.rowGap,toggle,S.buttonH)
 f.toggle:Refresh()
 local height=math.max(y,S.buttonH+rowGaps)
 f:SetHeight(height)
 return height+S.rowGap
end
local function matCounts(bags,bank)
 if bank==nil then return bags.." in bags · bank unknown" end
 return bags.." in bags + "..bank.." in bank"
end
local function materials(t)
 local you,them,missing,rows={},{},{},{}
 for _,item in ipairs(sorted(t.materials)) do
  local r=t.materials[item]
  local n=C.MaterialNeed(t.quantity,t.yield,r.perCraft)
  local list=r.bring and you or them
  list[#list+1]=n.." "..r.name
  local shortage=n-r.bags-(r.bank or 0)
  if r.bring and shortage>0 then missing[#missing+1]=shortage.." "..r.name end
  rows[#rows+1]={key=item,name=r.name,need=n,bring=r.bring,have="You have "..matCounts(r.bags,r.bank)}
 end
 return rows,table.concat(you," · "),table.concat(them," · "),table.concat(missing," · ")
end
local function draftTerms()
 local d=V.draft
 local tip=d.tip~="" and tonumber(d.tip) or nil
 if d.tip~="" and (not tip or tip<0 or tip>limits.tip or tip%1~=0) then return nil,"Enter a whole gold amount up to 999,999." end
 return G.Draft(d.recipe,tonumber(d.quantity),d.crafter,d.bring,tip and tip>0 and tip or nil,d.needed,d.note,d.external)
end
local function formEdits(p)
 local function read(f,key)
  f:SetScript("OnTextChanged",function()
   if not p.filling and V.draft then V.draft[key]=f:GetText();V.RenderForm(p) end
  end)
 end
 p.quantity=field(p,S.buttonW,"number",limits.quantityDigits);read(p.quantity,"quantity")
 p.tip=field(p,S.buttonW,"number",limits.tipDigits);read(p.tip,"tip")
 p.note=field(p,M.noteWidth,"text",limits.note);read(p.note,"note")
 p.quantityLabel=label(p,"Quantity")
 p.tipLabel=label(p,"Tip in gold")
 p.noteLabel=label(p,"Note")
 p.crafterLabel=label(p,"Crafter")
 p.neededLabel=label(p,"Needed by")
end
local function buildForm(root)
 local p=panel(root)
 p.title=label(p,"Request a craft","title")
 p.item=label(p,"","title");p.icon=p:CreateTexture(nil,"ARTWORK")
 formEdits(p)
 p.crafter=button(p,"Any guild crafter",function() V.choosing=not V.choosing;refresh() end)
 p.when=W.Segmented(p,days,function() return V.draft and V.draft.needed end,function(v) V.draft.needed=v;refresh() end,M.dateChoice)
 p.chat=W.Toggle(p,"Also post in guild chat",function() return V.draft and V.draft.post end,function(v) V.draft.post=v end)
 p.external=W.Toggle(p,"Crafter plays without the addon",function() return V.draft and V.draft.external end,function(v) V.draft.external=v or nil;refresh() end)
 p.send=button(p,"Send order",function()
  local t,why,details=draftTerms()
  if not t then message(false,why);return end
  local d=V.draft
  local ok,order
  if d.id then ok,order=craft().Edit(d.id,d.rev,t)
  else ok,order=craft().Create(t) end
  if not ok then message(ok,order);return end
  local posted=not d.post or d.id or G.Post(craft().Orders()[order],details)
  selectTab("Mine",order)
  if not posted then message(false,"Order saved. Guild chat was unavailable.") end
 end,true)
 p.mats=panel(p,"inset")
 p.summary=label(p.mats);p.plan=label(p.mats);p.error=label(p.mats,"","small",true)
 p.mats.heading=label(p.mats,"Materials","title")
 p.mats.empty=label(p.mats,"","small",true)
 p.mats.list=W.WholeList(p.mats,materialRow,bindMaterial,id)
 p.chooser=panel(p,"overlay")
 p.chooser.heading=label(p.chooser,"Choose a crafter","title")
 p.chooser.query=field(p.chooser,M.crafterSearchWidth,"search",limits.name)
 p.chooser.hint=W.Hint(p.chooser.query,"Find a guildmate")
 p.chooser.query:SetScript("OnTextChanged",function() V.RenderForm(p) end)
 p.chooser.list=chooserList(p.chooser,function(row)
  V.draft.crafter,V.draft.external,V.choosing=row.crafter,row.unlisted,nil
  p.chooser.query:SetText("")
  refresh()
 end)
 return p
end

local function crafterChoices(d,query)
 local rows,seen={},{}
 if query=="" then rows[1]={key="@any",name="Any guild crafter"} end
 for _,r in ipairs(G.Options(d.recipe)) do
  seen[r.name]=true
  if r.name:lower():find(query,1,true) then
   rows[#rows+1]={key=r.name,crafter=r.name,name=r.name.." · "..(r.online and "Online" or "Offline").." · Skill "..r.skill..
    (r.flag and " · Opted in" or not r.open and " · Busy" or "")}
  end
 end
 if query~="" then
  for _,name in ipairs(sorted(ns.Sync.roster)) do
   if name~=me() and not seen[name] and name:lower():find(query,1,true) then
    rows[#rows+1]={key=name,crafter=name,name=name.." · No shared recipe",unlisted=not ns.Sync.Records("card")[name] and true or nil}
   end
  end
 end
 return rows
end
function V.RenderForm(p)
 local d=V.draft
 if not d or not p:IsShown() then return end
 local t,why,details=draftTerms()
 if not details then
  ns.ProfessionView.Context();details=ns.ProfessionView.items.Get(d.recipe)
 end
 local item=details.item or {}
 local width,height=p:GetWidth(),p.availableHeight or p:GetHeight()
 local half=math.floor(width*M.formSplit)
 local fieldWidth=half-inset
 local x,y=S.pad,S.pad
 y=line(p.title,p,d.id and "Edit crafting order" or "Request a craft",x,y,fieldWidth)
 local iconSize=S.profReagentIcon
 p.icon:SetTexture(ns.ProfessionView.ItemIcon(details) or "Interface\\Icons\\INV_Misc_QuestionMark")
 local color=T.Quality(item.quality)
 p.item:SetTextColor(unpack(color))
 p.item:SetText(item.name or ns.ProfessionView.Context().recipeName(d.recipe))
 local itemWidth=fieldWidth-iconSize-S.rowGap
 p.item:SetWidth(itemWidth)
 local titleHeight=p.item:GetStringHeight()
 local itemHeight=math.max(titleHeight,iconSize)
 place(p.icon,p,x,y+(itemHeight-iconSize)*S.half,iconSize,iconSize)
 place(p.item,p,x+iconSize+S.rowGap,y+(itemHeight-titleHeight)*S.half,itemWidth,titleHeight)
 y=y+itemHeight+S.rowGap
 local function control(f,l,text,fwidth,fx)
  fx=fx or x
  local ly=line(l,p,text,fx,y,fwidth)
  place(f,p,fx,ly,fwidth,S.buttonH)
  return ly+rowHeight
 end
 local tipX=x+math.max(M.tipOffset,p.quantity:GetWidth()+inset)
 local fieldsY=math.max(line(p.tipLabel,p,"Tip in gold",tipX,y,fieldWidth-tipX+x),
  line(p.quantityLabel,p,"Quantity",x,y,tipX-x-S.rowGap))
 place(p.quantity,p,x,fieldsY)
 place(p.tip,p,tipX,fieldsY)
 y=fieldsY+rowHeight
 p.crafter.label:SetText(d.crafter or "Any guild crafter")
 y=control(p.crafter,p.crafterLabel,"Crafter",math.min(fieldWidth,p.crafter.label:GetStringWidth()+inset))
 p.external:SetShown(d.crafter~=nil)
 if d.crafter then
  place(p.external,p,x,y,fieldWidth,S.buttonH);p.external:Refresh();y=y+rowHeight
 end
 y=control(p.when,p.neededLabel,"Needed by",p.when:GetWidth())
 y=control(p.note,p.noteLabel,"Note",fieldWidth)
 p.chat:SetShown(not d.id)
 if not d.id then place(p.chat,p,x,y,fieldWidth,S.buttonH);p.chat:Refresh();y=y+rowHeight end
 p.when:Refresh()
 p.send.label:SetText(d.id and "Save order" or "Send order")
 local buttonY=math.min(y,height-S.pad-S.buttonH)
 place(p.send,p,x,buttonY,p.send.label:GetStringWidth()+inset,S.buttonH)
 local rows,you,them,missing={}, "", "", ""
 if t then rows,you,them,missing=materials(t) end
 local rightX=half
 local rightW=width-rightX-S.pad
 p.mats:SetShown(not V.choosing)
 place(p.mats,p,rightX,S.pad,rightW,height-inset)
 local outerH=p.mats:GetHeight()
 local inside=rightW-inset
 local my=line(p.mats.heading,p.mats,"Materials",S.pad,S.pad,inside)
 local summary=t and ("Ask "..(d.crafter or "a guild crafter").." to craft "..t.quantity.." × "..t.name) or ""
 local plan=""
 if t and #rows>0 then
  plan="You bring: "..(you~="" and you or "none").."\nCrafter brings: "..(them~="" and them or "none")
  if missing~="" then plan=plan.."\nYou still need: "..missing end
 end
 my=line(p.summary,p.mats,summary,S.pad,my,inside)
 my=line(p.plan,p.mats,plan,S.pad,my,inside)
 p.mats.empty:SetShown(#rows==0)
 if #rows==0 then
  my=line(p.mats.empty,p.mats,t and "No materials required." or "Materials appear when the recipe and quantity are ready.",S.pad,my,inside)
 end
 local errorText=V.status or why or ""
 p.error:SetShown(errorText~="")
 local bottom=outerH-S.pad
 local errorH=S.zero
 if errorText~="" then
  p.error:SetText(errorText);p.error:SetWidth(inside)
  errorH=p.error:GetStringHeight()+S.rowGap
  bottom=bottom-errorH
 end
 local viewport=math.max(S.hitMin,bottom-my)
 place(p.mats.list,p.mats,S.pad,my,inside,viewport)
 p.mats.list:Refresh(rows,nil,d.recipe)
 local used=math.min(viewport,p.mats.list.contentExtent)
 p.mats.list:SetHeight(math.max(S.indexBase,used))
 if errorH>0 then line(p.error,p.mats,errorText,S.pad,my+used,inside) end
 p.mats:SetHeight(my+used+errorH+S.pad)
 local formHeight=math.max(buttonY+S.buttonH+S.pad,p.mats:GetHeight()+inset)
 local choose=p.chooser
 choose:SetShown(V.choosing==true)
 if V.choosing then
  place(choose,p,rightX,S.pad,rightW,height-inset)
  choose:SetFrameLevel(p.mats:GetFrameLevel()+M.chooserLevel)
  local top=line(choose.heading,choose,"Choose a crafter",S.pad,S.pad,inside)
  place(choose.query,choose,S.pad,top,inside,S.buttonH);top=top+rowHeight
  local q=choose.query:GetText()
  choose.hint:SetShown(q=="")
  place(choose.list,choose,S.pad,top,inside,choose:GetHeight()-top-S.pad)
  choose.list:Refresh(crafterChoices(d,q:lower()),nil,q)
  local available=choose.list:GetHeight()
  local occupied=math.min(available,choose.list.contentExtent)
  choose.list:SetHeight(math.max(S.hitMin,occupied))
  choose:SetHeight(top+math.max(S.hitMin,occupied)+S.pad)
  formHeight=math.max(buttonY+S.buttonH+S.pad,choose:GetHeight()+inset)
 end
 p:SetHeight(math.min(height,formHeight))
end

local function statusText(order)
 local state=C.State(order,GetServerTime())
 if order.external and state=="Open" then return "Open · Coordinating in guild chat" end
 return state
end
local function itemView(order)
 ns.ProfessionView.Context()
 return ns.ProfessionView.items.Get(order.recipe)
end
local function openEdit(order)
 local bring={}
 for id,r in pairs(order.materials) do bring[id]=r.bring end
 V.draft={id=order.id,rev=order.rev,recipe=order.recipe,quantity=tostring(order.quantity),
  needed=order.dueAt and (order.dueAt-order.termsAt>C.Day and "This week" or "Today") or days[1],
  note=order.note,tip=order.tip and tostring(order.tip) or "",crafter=order.crafter,external=order.external,bring=bring}
 refresh()
end
local function formatStat(name)
 local stats=craft().Stats(name)
 local median=stats.median and (stats.median<C.Hour and math.max(1,math.floor(stats.median/C.Minute)).." min" or
  math.floor(stats.median/C.Hour).." h") or "—"
 return stats.week.." this week · "..stats.total.." all time · Median "..median
end

local function planFor(order,quantity,pick,own)
 local lines,missing={},{}
 for _,id in ipairs(sorted(order.materials)) do
  local r=order.materials[id]
  local need=C.MaterialNeed(quantity,order.yield,r.perCraft)
  local buyer=r
  local crafter=pick and pick.have[id]
  local bags,bank=G.Count(id)
  if own then crafter={bags=bags or 0,bank=bank}
  else buyer={bags=bags or 0,bank=bank} end
  local carrier=r.bring and buyer or crafter
  local text=r.name.." · Need "..need.." · "..(r.bring and "Requester brings" or "Crafter brings")
  text=text.."\nRequester"..(own and " when ordered: " or ": ")..matCounts(buyer.bags,buyer.bank)..
   " · Crafter"..(crafter and (own and ": " or " when offered: ")..matCounts(crafter.bags,crafter.bank) or ": not shared")
  lines[#lines+1]=text
  if carrier then
   local short=need-carrier.bags-(carrier.bank or 0)
   if short>0 then missing[#missing+1]=short.." "..r.name end
  end
 end
 return table.concat(lines,"\n"),table.concat(missing," · ")
end

local function detailRow(parent)
 local f=panel(parent,"overlay")
 f.title=label(f,"","body")
 f.body=label(f,"","small",true)
 f.one=button(f,"Action",function() if f.data.action then f.data.action() end end)
 f.two=button(f,"Action",function() if f.data.second then f.data.second() end end)
 return f
end
local function bindDetail(f,row)
 local width=f:GetWidth()-rowInset
 f.data=row
 local y=line(f.title,f,row.name,S.rowPad,S.rowGap,width)
 f.body:SetShown(row.body~=nil)
 if row.body then y=line(f.body,f,row.body,S.rowPad,y,width) end
 local x=S.rowPad
 for _,b in ipairs({f.one,f.two}) do
  local text
  if b==f.one then text=row.label else text=row.label2 end
  b:SetShown(text~=nil)
  if text then
   b.label:SetText(text)
   local w=b.label:GetStringWidth()+inset
   place(b,f,x,y,w,S.buttonH);x=x+w+S.rowGap
  end
 end
 if row.label or row.label2 then y=y+rowHeight end
 f:SetHeight(y)
 return y+S.rowGap
end
local function contact(rows,name)
 local online=ns.Model.online[name]==true
 rows[#rows+1]={key="contact:"..name,name=online and name.." · Both online now" or name.." · Offline",
  label="Whisper",action=function() G.Whisper(name) end,
  label2=online and "Invite" or nil,second=function() G.Invite(name) end}
end
local function detailsFor(order)
 local rows={}
 local buyer=order.requester==me()
 local now=GetServerTime()
 local active=not C.Closed(order,now)
 local mine=ownAllocation(order)
 local left=C.Remaining(order)
 local function add(key,name,body,action,first,second,alt)
  rows[#rows+1]={key=key,name=name,body=body,action=action,label=first,second=second,label2=alt}
 end
 if not buyer and (active or mine) then contact(rows,order.requester) end
 if buyer and active then
  local outstanding=left
  for _,pick in pairs(order.allocations) do
   if not pick.crafted then outstanding=outstanding+pick.quantity end
  end
  local missing={}
  for _,item in ipairs(sorted(order.materials)) do
   local r=order.materials[item]
   if r.bring then
    local bags,bank=G.Count(item)
    local needed=C.MaterialNeed(outstanding,order.yield,r.perCraft)-(bags or 0)-(bank or 0)
    if needed>0 then missing[#missing+1]=needed.." "..r.name end
   end
  end
  if #missing>0 then add("missing","You still need",table.concat(missing," · ")) end
 end
 if order.removed then
  add("removed","Removed by "..order.removed.actor,order.removed.reason)
  return rows
 end
 for _,name in ipairs(sorted(order.allocations)) do
  local pick=order.allocations[name]
  local state=pick.received and "Delivered" or pick.crafted and "Crafted · Ready for pickup" or "Accepted"
  local proof=pick.received and (pick.received.method=="trade" and " · Trade detected" or " · Pickup confirmed") or ""
  local body=pick.quantity.." × "..order.name.." · "..state..proof
  if pick.received then body=body.."\n"..formatStat(name) end
  if pick.thanks then body=body.." · Thanks sent" end
  if buyer and pick.received and not pick.thanks then
   add("allocation:"..name,name,body,function() message(craft().Thanks(order.id,name)) end,"Thanks")
  elseif buyer and pick.crafted and not pick.received and active then
   add("allocation:"..name,name,body,function() message(craft().Received(order.id,name)) end,"Received")
  elseif name==me() and not pick.crafted and active then
   add("allocation:"..name,name,body,function() message(craft().Crafted(order.id)) end,"Mark crafted")
  else add("allocation:"..name,name,body) end
  if buyer and not pick.received and active then contact(rows,name) end
  if buyer or name==me() then
   local mats,short=planFor(order,pick.quantity,pick,name==me())
   if mats~="" then add("mats:"..name,"Materials for "..pick.quantity.." × "..order.name,
    mats..(not pick.crafted and short~="" and "\nStill needed: "..short or "")) end
  end
 end
 if not order.crafter and left>0 then
  for _,name in ipairs(sorted(order.offers)) do
   local offer=order.offers[name]
   if offer.kind=="offer" and not order.allocations[name] then
    local fits=buyer and active and offer.quantity<=left and (offer.quantity==left or offer.quantity%order.yield==0)
    local caption=(name==me() and "You offered " or name.." offered ")..offer.quantity..
     (name==me() and "" or " · "..(ns.Model.online[name] and "Online" or "Offline"))
    local summary
    if buyer then
     local plan,short=planFor(order,offer.quantity,offer,false)
     summary=formatStat(name)..(plan~="" and "\n"..plan or "")..(short~="" and "\nStill needed: "..short or "")
    end
    add("offer:"..name,caption,summary,function() message(craft().Pick(order.id,name,order.rev)) end,fits and "Pick offer" or nil)
   end
  end
 end
 if buyer and order.crafter and not next(order.allocations) and not order.externalReceipt and active then
  contact(rows,order.crafter)
  add("reputation","Craft history",formatStat(order.crafter))
 end
 if buyer and order.external and not order.externalReceipt and active then
  add("external","Pickup from "..order.crafter,"Confirm after you have the item.",function()message(craft().Received(order.id,order.crafter))end,"Received")
 elseif buyer and order.externalReceipt and not order.externalThanks then
  add("external",order.crafter,"Delivered · "..(order.externalReceipt.method=="trade" and "Trade detected" or "Pickup confirmed"),
   function()message(craft().Thanks(order.id,order.crafter))end,"Thanks")
 end
 if active and left>0 and not order.external and not next(order.allocations) then
  local plan,short=planFor(order,order.quantity,nil,not buyer)
  if plan~="" then add("before","Materials",plan..(short~="" and "\nStill needed: "..short or "")) end
 end
 local involved=buyer or mine or order.crafter==me() or craft().CanModerate() or not order.crafter and active
 if involved and order.note~="" then add("note","Note",order.note) end
 if involved and order.dueAt then
  local when=ns.CalendarTime.Offset(now)
  local _,month,day,hour,minute=ns.CalendarTime.Parts(order.dueAt+(when or 0))
  local due=("%02d/%02d, %02d:%02d"):format(month,day,hour,minute)
  add("needed","Needed by",due..(when and " realm time" or " UTC"))
 end
 if buyer and active and not next(order.allocations) and not order.externalReceipt then
  add("manage","Order options",nil,function()openEdit(order)end,"Edit order",function()message(craft().Cancel(order.id,order.rev))end,"Cancel order")
 end
 return rows
end

local function buildBoard(root)
 local p=CreateFrame("Frame",nil,root)
 p.left,p.right=panel(p),panel(p)
 local left,right=p.left,p.right
 p.title=label(left,"","title")
 p.search=field(left,M.orderSearchWidth,"search",limits.name);p.findHint=W.Hint(p.search,"Search orders")
 p.search:SetScript("OnTextChanged",function() if not p.filling then V.filter=p.search:GetText();V.RenderBoard(p) end end)
 p.stats=label(left)
 p.empty=label(left,"","small",true)
 p.list=chooserList(left,function(row) V.id=row.key;V.status,V.moderating,V.offerQuantity=nil,nil,nil;refresh() end)
 p.item=label(right,"","title")
 p.status=label(right)
 p.result=label(right,"","small",true)
 p.details=W.WholeList(right,detailRow,bindDetail,id)
 p.quantity=field(right,S.buttonW,"number",limits.quantityDigits)
 p.quantity:SetScript("OnTextChanged",function() if not p.filling then V.offerQuantity=p.quantity:GetText() end end)
 p.offer=button(right,"Offer",function()
  local order=craft().Orders()[V.id]
  if order then message(craft().Offer(order.id,tonumber(p.quantity:GetText()),order.termsRev)) end
 end,true)
 p.decline=button(right,"Decline",function() message(craft().Decline(V.id)) end)
 p.reason=field(right,M.orderSearchWidth,"text",limits.reason)
 p.reasonHint=W.Hint(p.reason,"Reason for removal")
 p.reason:SetScript("OnTextChanged",function() p.reasonHint:SetShown(p.reason:GetText()=="") end)
 p.remove=button(right,"Remove order",function()
  if not V.moderating then V.moderating=true;p.reason:SetText("");refresh();p.reason:SetFocus();return end
  local ok,why=craft().Remove(V.id,p.reason:GetText())
  if ok then V.moderating=nil end
  message(ok,why)
 end)
 return p
end

function V.RenderBoard(p)
 if not roster() or not p:IsShown() then return end
 local width,height=p:GetWidth(),p:GetHeight()
 local left,right=p.left,p.right
 local leftW=math.floor(width*M.orderListSplit)
 local rightW=width-leftW-S.rowGap
 local inner=leftW-inset
 place(left,p,0,0,leftW,height);place(right,p,leftW+S.rowGap,0,rightW,height)
 local y=line(p.title,left,V.tab,S.pad,S.pad,inner)
 p.findHint:SetShown((V.filter or "")=="")
 place(p.search,left,S.pad,y,inner,S.buttonH);y=y+rowHeight
 local officer=craft().CanModerate()
 local rows={}
 local query=(V.filter or ""):lower()
 local orders=craft().Orders()
 local now=GetServerTime()
 for oid,o in pairs(orders) do
  local mine=o.requester==me()
  local past=C.Closed(o,now)
  local show=V.tab=="Mine" and mine and not past or V.tab=="Incoming" and craft().Incoming(o) or
   V.tab=="History" and (past or officer)
  local matching=query==""
  if show and not matching then
   local search={o.name,o.requester,o.crafter or "",C.Code(oid),statusText(o)}
   for name in pairs(o.allocations) do search[#search+1]=name end
   matching=table.concat(search," "):lower():find(query,1,true)
  end
  if show and matching then
   rows[#rows+1]={key=oid,name=o.quantity.." × "..o.name.." · "..statusText(o),at=o.createdAt}
  end
 end
 table.sort(rows,function(a,b) return a.at==b.at and a.key<b.key or a.at>b.at end)
 local stat
 if V.tab=="History" then
  stat="Your deliveries: "..formatStat(me())
  if officer then
   local total,complete=craft().GuildTotals()
   stat=stat.."\nGuild: "..complete.." delivered · "..total.." orders"
  end
 end
 p.stats:SetShown(stat~=nil)
 if stat then y=line(p.stats,left,stat,S.pad,y,inner) end
 p.empty:SetShown(#rows==0)
 if #rows==0 then line(p.empty,left,"No "..(V.tab=="History" and "matching history." or "matching orders."),S.pad,y,inner) end
 place(p.list,left,S.pad,y,inner,math.max(S.hitMin,height-y-S.pad))
 p.list:Refresh(rows,nil,V.tab)
 local order=V.id and orders[V.id]
 if not order and rows[1] then V.id=rows[1].key;order=orders[V.id] end
 local detailWidth=rightW-inset
 local state=order and statusText(order)
 local title=order and order.quantity.." × "..order.name or "Order details"
 y=line(p.item,right,title,S.pad,S.pad,detailWidth)
 local sub=order and ("#"..C.Code(order.id).." · "..state.." · "..C.Remaining(order).." unallocated"..(order.tip and " · Tip "..order.tip.."g for the order" or ""))
  or "Choose an order to see its activity."
 y=line(p.status,right,sub,S.pad,y,detailWidth)
 local bottom=height-S.pad
 local canOffer=order and not order.external and craft().CanOffer(order) and craft().Incoming(order) and
  G.Knows(me(),order.recipe) and C.Remaining(order)>0 and not order.offers[me()]
 local canDecline=order and order.crafter==me() and not order.external and craft().CanOffer(order) and not order.offers[me()]
 p.offer:SetShown(not not canOffer);p.quantity:SetShown(not not canOffer and not order.crafter)
 p.decline:SetShown(not not canDecline)
 local canRemove=order and officer and not order.removed and V.tab=="History"
 p.remove:SetShown(not not canRemove)
 p.reason:SetShown(not not canRemove and V.moderating==true)
 if canOffer or canDecline then
  bottom=bottom-rowHeight
  local x=S.pad
  if canOffer then
   p.offer.label:SetText(order.crafter and "Accept order" or "Offer")
   p.offer:SetWidth(p.offer.label:GetStringWidth()+inset)
   local value=V.offerQuantity or tostring(C.Remaining(order))
   p.filling=true;W.FieldText(p.quantity,value);p.filling=nil
   if not order.crafter then place(p.quantity,right,x,bottom);x=x+p.quantity:GetWidth()+S.rowGap end
   place(p.offer,right,x,bottom);x=x+p.offer:GetWidth()+S.rowGap
  end
  if canDecline then place(p.decline,right,x,bottom) end
 end
 if canRemove then
  bottom=bottom-rowHeight
  place(p.remove,right,S.pad,bottom)
  if V.moderating then
   local x=S.pad+p.remove:GetWidth()+S.rowGap
   place(p.reason,right,x,bottom,math.min(M.reasonWidth,detailWidth-x))
  end
 end
 p.result:SetShown(V.status~=nil)
 if V.status then
  p.result:SetText(V.status);p.result:SetWidth(detailWidth)
  bottom=bottom-p.result:GetStringHeight()-S.rowGap
  line(p.result,right,V.status,S.pad,bottom,detailWidth)
 end
 place(p.details,right,S.pad,y,detailWidth,math.max(S.hitMin,bottom-y))
 p.details:Refresh(order and detailsFor(order) or {},nil,V.id)
end

function V.Build(host)
 local h=CreateFrame("Frame",nil,host);host.crafting=h
 h.back=button(h,"Professions",V.Exit)
 h.tabs=W.Segmented(h,{"Incoming","Mine","History"},function() return V.tab end,selectTab,M.tabWidth)
 h.new=button(h,"Find an item",function()V.OpenSearch("")end)
 h.open=W.Toggle(h,"Open for orders",function() return roster() and craft().Preference(me()).open end,
  function(v) message(craft().Availability(v)) end)
 h.tracking=W.Toggle(h,"Tracker",function()return not UI.db.craftHideTracker end,function(v)UI.db.craftHideTracker=not v;V.Tracker()end)
 h.mute=W.Toggle(h,"Mute alerts",function()return UI.db.craftMute end,function(v)UI.db.craftMute=v;craft().Observe()end)
 h.form=buildForm(h)
 h.board=buildBoard(h)
 h.search=panel(h)
 local p=h.search
 p.title=label(p,"Find a craftable item","title")
 p.field=field(p,M.itemSearchWidth,"search",limits.chat);p.hint=W.Hint(p.field,"Item name or shift-click an item")
 p.empty=label(p,"","small",true)
 p.list=chooserList(p,function(row) V.Request(row.key) end)
 p.field:SetScript("OnTextChanged",function()
  if not p.filling then V.find=p.field:GetText();V.RenderSearch(p) end
 end)
 p.field:SetScript("OnEnterPressed",function()
  local hits=itemResults(V.find or "")
  if #hits==1 then p.field:ClearFocus();V.Request(hits[1].key) else p.field:ClearFocus() end
 end)
 h:Hide()
end
function V.RenderSearch(p)
 if not p:IsShown() then return end
 local w=p:GetWidth()-inset
 local y=line(p.title,p,"Find a craftable item",S.pad,S.pad,w)
 place(p.field,p,S.pad,y,M.itemSearchWidth,S.buttonH);y=y+rowHeight
 local query=V.find or ""
 p.hint:SetShown(query=="")
 local hits=itemResults(query)
 p.empty:SetShown(#hits==0)
 if #hits==0 then
  line(p.empty,p,query=="" and "Search shared recipes by item name, or shift-click an item into this field." or
   "No matching craftable item in the guild recipe directory.",S.pad,y,w)
 end
 place(p.list,p,S.pad,y,w,p:GetHeight()-y-S.pad)
 p.list:Refresh(hits,nil,query)
end
function V.Layout(host)
 local h=host.crafting
 local w,height=host:GetWidth(),host:GetHeight()
 place(h,host,0,0,w,height)
 local open=roster()
 h:SetShown(open and V.active==true)
 if not h:IsShown() then return end
 local top=S.rowGap
 local x=S.pad
 for _,b in ipairs({h.back,h.tabs,h.new}) do
  place(b,h,x,top);x=x+b:GetWidth()+S.rowGap
 end
 h.tabs:Refresh()
 top=top+rowHeight
 x=S.pad
 for _,b in ipairs({h.open,h.tracking,h.mute}) do
  local bw=S.hitMin+S.grid+S.rowGap+b.label:GetStringWidth()+S.pad
  place(b,h,x,top,bw,S.buttonH);b:Refresh();x=x+bw+S.rowGap
 end
 top=top+rowHeight
 local p=V.draft and h.form or V.find~=nil and h.search or h.board
 for _,f in ipairs({h.form,h.search,h.board}) do f:SetShown(f==p) end
 h.tabs:SetShown(p==h.board);h.new:SetShown(p==h.board)
 h.open:SetShown(p==h.board);h.tracking:SetShown(p==h.board);h.mute:SetShown(p==h.board)
 h.back.label:SetText(p==h.board and "Professions" or "Crafting orders")
 h.back:SetWidth(h.back.label:GetStringWidth()+inset)
 h.back:SetScript("OnClick",function()
  if W.Blocked() then return end
  if p==h.board then V.Exit() else selectTab("Mine",V.draft and V.draft.id) end
 end)
 if p~=h.board then top=S.rowGap+rowHeight end
 place(p,h,0,top,w,height-top)
 if p==h.form then
  p.availableHeight=height-top
  if p.draft~=V.draft then
   p.filling=true
   p.quantity:SetText(V.draft.quantity);p.tip:SetText(V.draft.tip);p.note:SetText(V.draft.note)
   p.filling=nil;p.draft=V.draft
  end
  V.RenderForm(p)
 elseif p==h.search then
  p.filling=true
  if p.field:GetText()~=V.find then p.field:SetText(V.find) end
  p.filling=nil
  V.RenderSearch(p)
  if V.focusSearch then p.field:SetFocus();V.focusSearch=nil end
 else
  p.filling=true;W.FieldText(p.search,V.filter or "");p.filling=nil
  V.RenderBoard(p)
 end
end

local function trackerRows()
 local rows={}
 local now=GetServerTime()
 for _,o in pairs(craft().Orders()) do
  if not C.Closed(o,now) then
   if o.requester==me() then
    local names=sorted(o.allocations)
    if #names==0 then
     rows[#rows+1]={key=o.id,name=o.quantity.." × "..o.name,body=statusText(o),order=o.id,tab="Mine"}
    end
    for _,name in ipairs(names) do
     local row=o.allocations[name]
     if not row.received then
      rows[#rows+1]={key=o.id..":"..name,name=row.quantity.." × "..o.name,body="For you · "..(row.crafted and "Crafted · Ready" or "Accepted"),
       partner=name,order=o.id,tab="Mine"}
     end
    end
   else
    local pick=ownAllocation(o)
    if pick and not pick.received then
     local mats,missing={},{}
     for _,item in ipairs(sorted(o.materials)) do
      local r=o.materials[item]
      local need=C.MaterialNeed(pick.quantity,o.yield,r.perCraft)
      local bags=G.Count(item) or 0
      mats[#mats+1]=r.name.." "..bags.." / "..need..(r.bring and " · requester brings" or "")
      if not r.bring and bags<need then missing[#missing+1]=(need-bags).." "..r.name end
     end
     local body="For "..o.requester..(pick.crafted and " · Ready" or " · Accepted")
     if #mats>0 and not pick.crafted then body=body.."\n"..table.concat(mats,"\n") end
     if #missing>0 and not pick.crafted then body=body.."\nMissing: "..table.concat(missing," · ") end
     rows[#rows+1]={key=o.id,name=pick.quantity.." × "..o.name,body=body,partner=o.requester,order=o.id,tab="Incoming"}
    end
   end
  end
 end
 table.sort(rows,function(a,b) return a.key<b.key end)
 for _,r in ipairs(rows) do
  local partner=r.partner
  if partner and ns.Model.online[partner] then
   r.body=r.body.."\nBoth online now"
   r.label,r.action="Whisper",function() G.Whisper(partner) end
   r.label2,r.second="Invite",function() G.Invite(partner) end
  elseif not r.noAction then
   r.label,r.action="View order",function() V.Open(r.tab);selectTab(r.tab,r.order) end
  end
 end
 return rows
end
function V.Tracker()
 if not roster() or W.Blocked() or UI.db.craftHideTracker or UI.frame and UI.frame:IsShown() then
  if V.tracker then V.tracker:Hide() end
  return
 end
 local rows=trackerRows()
 if #rows==0 then if V.tracker then V.tracker:Hide() end;return end
 local p=V.tracker
 if not p then
  p=panel(UIParent);V.tracker=p
  p:SetPoint("TOPRIGHT",UIParent,"TOPRIGHT",M.trackerOffsetX,M.trackerOffsetY)
  p.heading=label(p,"Crafting orders","title")
  p.hide=button(p,"Hide",function()UI.db.craftHideTracker=true;V.Tracker()end)
  p.list=W.WholeList(p,detailRow,bindDetail,id)
 end
 local width=M.trackerWidth
 p:SetScale(UI.db.scale or S.scaleDefault)
 local y=line(p.heading,p,"Crafting orders",S.pad,S.pad,width-M.trackerHeaderReserve)
 place(p.hide,p,width-p.hide:GetWidth()-S.pad,S.rowGap)
 y=math.max(y,rowHeight+S.rowGap)
 local h=M.trackerMaxHeight
 p:SetSize(width,y+h+S.pad)
 place(p.list,p,S.pad,y,width-inset,h)
 p.list:Refresh(rows,nil,"Tracker")
 local used=math.min(h,p.list.contentExtent)
 p:SetHeight(y+used+S.pad)
 p.list:SetHeight(used)
 p:Show()
end

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["CraftingView.lua"]=true end
