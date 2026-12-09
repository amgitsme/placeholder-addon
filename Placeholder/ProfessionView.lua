-- Display model and presentation only: no record writes or transport changes.
local _,ns=...
local CreateFrame=ns.Errors.CreateFrame
local T,S,W,UI,P,M=ns.Theme,ns.Theme.s,ns.Widgets,ns.UI,ns.Professions,ns.Model
local R=ns.RecipeItems
local V={state={mode="Recipes",filter=""}};ns.ProfessionView=V
local function matches(text,query) return text:lower():find((query or ""):lower(),1,true)~=nil end
local function onlineFirst(a,b)
 if a.online~=b.online then return a.online end
 return a.name:lower()<b.name:lower()
end
function V.Context()
 if V.db~=ns.DB then V.db=ns.DB;V.names=P.NameResolver(ns.DB);V.items=R.New(function() UI.RequestRefresh() end) end
 return {me=ns.Sync.me,online=M.online,now=GetServerTime(),professionName=V.names.professionName,recipeName=V.names.recipeName}
end
function V.Records() return ns.GuildLoading and {} or ns.Sync.Records("prof") end
local function ownCache(me)
 return not ns.GuildLoading and ns.DB.professions and ns.DB.professions[me]
end
function V.Member(name) return P.Member(V.Records(),V.Context(),name) end
function V.Summary()
 local catalogue=P.Catalogue(V.Records(),V.Context());local members={}
 for _,entry in ipairs(catalogue) do for _,crafter in ipairs(P.Crafters(V.Records(),V.Context(),entry.line)) do members[crafter.name]=true end end
 local count=S.zero;for _ in pairs(members) do count=count+1 end
 return #catalogue,count
end
function V.Snapshot()
 local state=V.state;local records,ctx=V.Records(),V.Context()
 local catalogue=P.Catalogue(records,ctx);local exists=false
 for _,p in ipairs(catalogue) do
  local crafters=P.Crafters(records,ctx,p.line);local cache=ownCache(ctx.me);p.online=S.zero;p.own=cache and cache.lines[p.line]~=nil or false
  for _,c in ipairs(crafters) do if c.online then p.online=p.online+1 end;if c.name==ctx.me then p.own=true end end
  if p.line==state.line then exists=true end
 end
 if not exists then state.line=catalogue[S.indexBase] and catalogue[S.indexBase].line;state.recipe=nil end
 local crafters=P.Crafters(records,ctx,state.line);local recipes=P.RecipesOf(records,ctx,state.line)
 local filtered={};local selected;local hasRecipe=false
 for _,r in ipairs(recipes) do
  r.details=V.items.Get(r.recipeId)
  table.sort(r.knownBy,onlineFirst)
  if r.recipeId==state.recipe then hasRecipe=true end
  local memberMatches=not state.member
  for _,c in ipairs(r.knownBy) do if c.name==state.member then memberMatches=true end end
  if state.mode=="Crafters" or ((matches(r.name,state.filter) or matches(r.details.item and r.details.item.name or "",state.filter)) and memberMatches) then filtered[#filtered+1]=r end
 end
 if state.recipe and not hasRecipe then state.recipe=nil end
 if not state.recipe and filtered[S.indexBase] then state.recipe=filtered[S.indexBase].recipeId end
 for _,r in ipairs(filtered) do if r.recipeId==state.recipe then selected=r end end
 local rows={}
 if state.mode=="Recipes" then rows=filtered else
  for _,c in ipairs(crafters) do if matches(c.name,state.filter) then rows[#rows+1]=c end end
 end
 local empty
 if #catalogue==S.zero then empty="shared"
 elseif state.mode=="Recipes" and #recipes==S.zero then
  local scanned=false;for _,c in ipairs(crafters) do if c.scanned then scanned=true end end
  empty=scanned and "recipes" or "unscanned"
 elseif #rows==S.zero then empty="filter" end
 local ownLines={}
 local own=P.Member(records,ctx,ctx.me)
 for _,p in ipairs(own and own.professions or {}) do
  ownLines[p.line]={name=p.name,recipes=p.recipes,at=ctx.now-(p.scanAge or S.zero)}
 end
 local cache=ownCache(ctx.me)
 for line,p in pairs(cache and cache.lines or {}) do
  ownLines[line]={name=ctx.professionName(line),recipes=p.recipes,at=p.lastScan or p.at}
 end
 local pendingNames={};local ownStates={};local scanState
 if UI.db.shareProfessions~=false then
  for line,p in pairs(ownLines) do
   if p.recipes==nil then pendingNames[#pendingNames+1]=p.name
   else
    local text=p.name..": Scanned · "..#p.recipes.." recipes · "..P.ScanAge(ctx.now-(p.at or ctx.now))
    ownStates[line]=text
    if line==state.line then scanState=text end
   end
  end
 end
 table.sort(pendingNames)
 local prompt=#pendingNames>S.zero and ("Open "..table.concat(pendingNames,", ").." once so the guild can see your recipes.") or ""
 return {catalogue=catalogue,rows=rows,selected=selected,crafters=crafters,empty=empty,pending=#pendingNames>S.zero,prompt=prompt,scanState=scanState,ownStates=ownStates}

end
function V.Refresh()
 if UI.frame and UI.frame:IsShown() and not W.Blocked() and UI.active=="professions" then UI.PageCall(UI.pages.professions,"refresh",UI.built.professions) end
end
function V.Jump(line,recipe,member)
 if W.Blocked() or not UI.frame or not UI.frame:IsShown() then return false end
 if ns.CraftingView then ns.CraftingView.Reset();ns.CraftingView.Tracker() end
 V.state.line=line;V.state.recipe=recipe;V.state.member=member;V.state.mode="Recipes";V.state.filter=""
 if UI.SelectPage("professions") then
  local host=UI.built.professions;host.filter:SetText("")
  if recipe and type(host.list.box.ScrollToElementDataIndex)=="function" then
   for i,row in ipairs(host.list.rows) do if row.recipeId==recipe then pcall(host.list.box.ScrollToElementDataIndex,host.list.box,i);break end end
  end
  return true
 end
 return false
end
function V.OpenCrafter(name)
 for _,member in ipairs(M.GuildMembers()) do if member.name==name then UI.OpenMember(member);return end end
 -- A member can share professions before their card arrives. No invented card facts.
 UI.OpenMember({name=name,class="?",level="?",addon="?",online=name==ns.Sync.me or M.online[name]==true})
end
function V.Search(query)
 if W.Blocked() or not UI.frame or not UI.frame:IsShown() then return {} end
 local out={};local records,ctx=V.Records(),V.Context();local hits={}
 for _,entry in ipairs(P.WhoCanCraft(records,ctx,query)) do hits[entry.recipeId]=true end
 for _,profession in ipairs(P.Catalogue(records,ctx)) do
  for _,recipe in ipairs(P.RecipesOf(records,ctx,profession.line)) do
   local details=V.items.Get(recipe.recipeId)
   if hits[recipe.recipeId] or matches(details.item and details.item.name or "",query) then
    for _,crafter in ipairs(recipe.knownBy) do
     local line,id=profession.line,recipe.recipeId
     out[#out+1]={label=crafter.name.." · "..recipe.name,gameName=true,name=crafter.name,online=crafter.online,recipeId=id,line=line,select=function() V.Jump(line,id) end}
    end
   end
  end
 end
 table.sort(out,function(a,b)
  if a.online~=b.online then return a.online end
  if a.label==b.label then return a.line<b.line end
  return a.label:lower()<b.label:lower()
 end)
 while #out>S.profSearchCap do table.remove(out) end
 return out
end
-- Pack words by their measured advance. The client's line box can be taller than
-- the nominal font size, so height is only used when laying out the packed text.
function V.WordText(font,measure,text,maxLines,continuation)
 local path,size,flags=font:GetFont()
 measure:SetFont(font.placeholderHouseFont or path,size,flags)
 local width=font:GetWidth()
 local function fits(value)
  measure:SetText(value)
  return measure:GetStringWidth()<=width
 end
 text=text or ""
 if fits(text) then
  font:SetText(text)
  if continuation then continuation:SetText("") end
  return
 end
 local lines={}
 local line=""
 for word in (text or ""):gmatch("%S+") do
  local nextLine=line=="" and word or line.." "..word
  if fits(nextLine) then
   line=nextLine
  elseif #lines+1<maxLines and line~="" and fits(word) then
   lines[#lines+1]=line
   line=word
  else
   -- Keep the first word even when the width cannot also hold the ellipsis.
   local first=lines[1] or (line=="" and word or line)
   while line~="" and not fits(line.." …") do
    line=line:match("^(.*) %S+$") or ""
    if line=="" and #lines>0 then line=table.remove(lines) end
   end
   if line~="" then line=line.." …"
   else
    line=first:match("^%S+")
    if not fits(line) then
     -- An overwide first word has no whole-word break inside the available width.
     local prefix=""
     for character in line:gmatch("[\1-\127\194-\244][\128-\191]*") do
      local nextPrefix=prefix..character
      if not fits(nextPrefix.."…") then break end
      prefix=nextPrefix
     end
     if prefix~="" then line=prefix.."…" end
    end
   end
   break
  end
 end
 lines[#lines+1]=line
 font:SetText(lines[1])
 if continuation then continuation:SetText(lines[2] or "") end
end
function V.Tooltip(row)
 if W.Blocked() or not row:IsVisible() then return end
 R.Call(GameTooltip.SetOwner,GameTooltip,row,"ANCHOR_RIGHT")
 local d=row.details;local item=d and d.item;local drawn
 if item then
  if item.link then drawn=pcall(function() assert(type(GameTooltip.SetHyperlink)=="function");GameTooltip:SetHyperlink(item.link) end) end
  if not drawn and item.id then drawn=pcall(function() assert(type(GameTooltip.SetItemByID)=="function");GameTooltip:SetItemByID(item.id) end) end
 end
 if not drawn and d and d.recipeId then drawn=pcall(function() assert(type(GameTooltip.SetSpellByID)=="function");GameTooltip:SetSpellByID(d.recipeId) end) end
 if not drawn then R.Call(GameTooltip.SetText,GameTooltip,row.tip or row.title:GetText())
 else R.Call(GameTooltip.AddLine,GameTooltip,row.tip or row.title:GetText()) end
 R.Call(GameTooltip.Show,GameTooltip)
end
function V.InsertLink(details)
 if W.Blocked() then return false end
 local shifted=R.Call(IsShiftKeyDown)
 local item=details and details.item
 if not shifted or not item or not item.link then return false end
 local util=ChatFrameUtil
 local box=R.Call(util and util.GetActiveWindow or ChatEdit_GetActiveWindow)
 if not box then return false end
 local insert=util and util.InsertLink or ChatEdit_InsertLink
 return R.Call(insert,item.link)==true
end
function V.Plural(count,word) return count.." "..word..(count==S.indexBase and "" or "s") end
function V.ItemText(d)
 if not d or not d.quantity then return "" end
 return "Makes "..d.quantity..(d.quantityMax and d.quantityMax~=d.quantity and ("–"..d.quantityMax) or "")
end
function V.ItemIcon(d) return d and (d.item and d.item.icon or d.spellIcon) end
function V.ItemRow(row,d,name,large)
 local item=d and d.item;local texture=V.ItemIcon(d)
 row.details=d;row.title:SetText(item and item.name or name)
 row.title:SetFont(T.font.text,large and T.type.title or T.type.small,"")
 row.title:SetTextColor(unpack(T.Quality(item and item.quality)))
 row.icon:SetShown(texture~=nil)
 if texture then
  local inset=large and S.profDetailInset or S.profItemInset
  local size=large and S.profDetailIcon or S.profItemIcon
  row.textInset=inset;row.icon:SetSize(size,size)
  row.icon:SetTexture(texture);row.title:ClearAllPoints();row.title:SetPoint("TOPLEFT",inset,-S.rowPad)
  row.title:SetWidth(row:GetWidth()-inset-S.pad)
 end
end
function V.Row(parent,width,height,titleLines)
 local row=CreateFrame("Button",nil,parent);row:SetSize(width,height)
 row.measure=W.Label(row,"","small");row.measure:SetWordWrap(false);row.measure:Hide()
 W.Surface(row,"raised");row.focus=W.FocusRing(row);row.focus:Hide()
 row.title=W.Label(row,"","small");row.title.gameName=true;row.title:SetPoint("TOPLEFT",S.pad,-S.rowPad)
 row.title:SetWidth(width-S.pad-S.pad);row.title:SetWordWrap(true);row.title:SetNonSpaceWrap(false);row.title:SetMaxLines(S.profNameLines);row.title:SetJustifyV("MIDDLE")
 if titleLines and titleLines>S.profNameLines then
  row.titleNext=W.Label(row,"","small");row.titleNext.gameName=true;row.titleNext:SetNonSpaceWrap(false)
  row.titleNext:SetWordWrap(true);row.titleNext:SetMaxLines(S.profNameLines)
 end
 row.titleLines=titleLines or S.profNameLines
 row.count=W.Label(row,"","small");row.count:SetJustifyH("RIGHT");row.count:SetJustifyV("MIDDLE");row.count:SetWordWrap(false);row.count:SetMaxLines(S.profNameLines)
 row.meta=W.Label(row,"","caps",true);row.meta:SetWordWrap(true);row.meta:SetNonSpaceWrap(false);row.meta:SetMaxLines(S.profNameLines)
 row.own=W.Texture(row);row.own:SetSize(S.profMark,S.profMark);row.own:SetPoint("TOPRIGHT",-S.profMarkInset,-S.profMarkInset);W.Mask(row,row.own);row.own:Hide()
 row.status=W.Texture(row);row.status:SetSize(S.dot,S.dot);row.status:SetPoint("TOPRIGHT",-S.pad,-S.rowPad);W.Mask(row,row.status);row.status:Hide()
 T.OnChange(row.own,function() row.own:SetVertexColor(unpack(T.accent[2])) end)
 row.icon=W.Texture(row);row.icon:SetSize(S.profItemIcon,S.profItemIcon);row.icon:SetPoint("TOPLEFT",S.pad,-S.rowPad);row.icon:Hide()
 row.track=CreateFrame("Frame",nil,row);row.track:SetPoint("TOPLEFT",row.meta,"BOTTOMLEFT",S.zero,-S.textBarGap);row.track:SetSize(width-S.pad-S.pad,S.profBarH)
 W.RoundedPaint(row.track,"BACKGROUND",function(t) t:SetVertexColor(unpack(T.color.line)) end,S.profBarRadius)
 row.fill=CreateFrame("Frame",nil,row.track);row.fill:SetPoint("TOPLEFT");row.fill:SetHeight(S.profBarH)
 local paint=W.RoundedPaint(row.fill,"ARTWORK",function(t) t:SetGradient("HORIZONTAL",CreateColor(unpack(T.accent[1])),CreateColor(unpack(T.accent[2]))) end,S.profBarRadius)
 T.OnChange(paint,function() paint:Repaint() end)
 function row:Rank(rank,maximum)
  self.track:SetShown(rank~=nil)
  if rank then self.fill:SetWidth(math.max(S.pixel,(width-S.pad-S.pad)*math.min(S.full,rank/math.max(S.indexBase,maximum))));self.fill:SetShown(rank>S.zero) end
 end
 function row:Select(on) self.selected=on;self.focus:SetShown(on or self.hovered) end
 row:SetScript("OnEnter",function()
  row.hovered=true;row.focus:Show();W.Animate(row,"hover")
  V.Tooltip(row)
 end)
 row:SetScript("OnLeave",function() row.hovered=false;row.focus:SetShown(row.selected);row:SetAlpha(S.full);GameTooltip:Hide() end)
 row:SetScript("OnHide",function() if GameTooltip:GetOwner()==row then GameTooltip:Hide() end end)
 return row
end
-- Row handlers read the row's current record from row.record.
function V.CrafterClick(row)
 local c=row.record;if not c then return end
 V.state.crafter=c.name;V.Refresh();V.OpenCrafter(c.name)
end
function V.LayoutRow(row,entry,bind)
 row.title.gameName=true;row.details=nil;row.own:Hide();row.status:Hide();row.textInset=S.pad;row.icon:Hide()
 row.title:ClearAllPoints();row.title:SetPoint("TOPLEFT",S.pad,-S.rowPad)
 row.title:SetWidth(row:GetWidth()-S.pad-S.pad)
 row.title:SetFont(T.font.text,T.type.small,"");row.count:SetText("");row.meta:SetText("")
 row.title:SetTextColor(unpack(T.color.text));row:Rank(nil);row.record=entry;bind(row,entry)
 local count=row.count:GetText() or ""
 local meta=(row.meta:GetText() or "")~=""
 local contentWidth=row:GetWidth()-row.textInset-S.pad
 local statusWidth=row.status:IsShown() and S.dot+S.rowGap or S.zero
 local countWidth=S.zero
 local countSpace=S.zero
 row.count:SetShown(count~="")
 if count~="" then
  row.measure:SetFont(row.count:GetFont());row.measure:SetText(count)
  countWidth=row.measure:GetStringWidth()
  countSpace=countWidth+S.rowGap
 end
 row.count:SetWidth(countWidth);row.count:SetHeight(row.count:GetStringHeight())
 row.count:ClearAllPoints()
 row.count:SetPoint("RIGHT",row.title,"RIGHT",countSpace,S.zero)
 row.title:SetWidth(contentWidth-statusWidth-countSpace)
 row.meta:SetWidth(contentWidth)
 row.meta:SetShown(meta)
 local lines={row.title}
 local nextLine=row.titleNext
 if nextLine then
  local path,size,flags=row.title:GetFont()
  nextLine:SetWidth(row.title:GetWidth());nextLine:SetFont(row.title.placeholderHouseFont or path,size,flags)
  nextLine:SetTextColor(row.title:GetTextColor())
  lines[#lines+1]=nextLine
 end
 if row.title.gameName then V.WordText(row.title,row.measure,row.title:GetText(),row.titleLines,nextLine) end
 if meta then lines[#lines+1]=row.meta end
 W.Rhythm(row,lines,row.track,row.icon,row.textInset)
 return row:GetHeight()+S.rowGap
end
-- The drawer keeps its native list. Page lists render complete visible rows.
function V.List(parent,width,height,extent,bind,whole)
 local function layout(row,entry)return V.LayoutRow(row,entry,bind)end
 if whole then
  local list=W.WholeList(parent,function(frame)return V.Row(frame,width,extent-S.rowGap)end,layout,W.RowIdentity,extent)
  list:SetSize(width,height)
  return list
 end
 local host=CreateFrame("Frame",nil,parent);host:SetSize(width,height)
 local box,bar,view=W.NativeList(host,extent)
 local measure=V.Row(host,width-S.pad,extent-S.rowGap);measure:Hide()
 view:SetElementExtentCalculator(function(_,entry) return layout(measure,entry) end)
 view:SetElementInitializer("BackdropTemplate",function(frame,entry)
  if not frame.row then frame.row=V.Row(frame,width-S.pad,extent-S.rowGap);frame.row:SetPoint("TOPLEFT") end
  frame.row:SetWidth(width-S.pad);layout(frame.row,entry)
 end)
 ScrollUtil.InitScrollBoxListWithScrollBar(box,bar,view)
 function host:Resize(w,h)
  if self.layoutWidth==w and self.layoutHeight==h then return end
  self.layoutWidth=w;self.layoutHeight=h
  width=w;self:SetSize(w,h)
  if measure then measure:SetWidth(w-S.pad)end
  for _,frame in pairs(self.liveRows or {})do frame:SetWidth(w-S.pad)end
  if not W.FocusedField(self)and self.rows then self:Refresh(self.rows,self.key)end
 end
 host.measureExtent=function(rows)
  local total=S.zero
  for _,r in ipairs(rows or {})do
   total=total+layout(measure,r)
  end
  return total
 end
 host.scrollBar=bar

 function host:Refresh(rows,key)
  self.key=key;self.rows=rows
  W.ScrollProvider(self,rows,key,W.RowIdentity,function(row)return layout(measure,row)end)
 end
 host.box=box;return host
end
local function crafter(row,c)
 local class
 for _,member in ipairs(M.All()) do if member.name==c.name then class=member.class;break end end
 row.title:SetText(c.name);row.title:SetTextColor(unpack(T.Class(class)))
 row.count:SetText(c.rank and (c.rank.." / "..c.max) or "")
 row.status:Show();row.status:SetVertexColor(unpack(c.online and T.color.online or T.color.locked))
 row.meta:SetText(c.scanned==false and "Not scanned" or c.recipeCount and V.Plural(c.recipeCount,"recipe") or "Knows recipe")
 row:Rank(c.rank,c.max);row:Select(V.state.crafter==c.name);row.tip=c.name.."\n"..row.meta:GetText()
 row.record=c;row:SetScript("OnClick",V.CrafterClick)
end
local emptyText={
 shared={"No professions shared yet","Guild professions appear here when members share them."},
 recipes={"No known recipes shared","Crafters have scanned this profession, but have not shared any known recipes."},
 unscanned={"Recipes not scanned yet","This profession has crafters. Their recipe lists have not been scanned yet."},
 filter={"No matches","Try another filter or clear the member selection."},
}
V.emptyText=emptyText
V.Crafter=crafter
function V.Drawer(drawer,member)
 if W.Blocked() or not UI.frame or not UI.frame:IsShown() then if drawer.professions then drawer.professions:Hide() end;return end
 local data=V.Member(member.name);local professions=data and data.professions or {}
 drawer.more:SetShown(#professions==S.zero)
 if not drawer.professions then
  drawer.professions=V.List(drawer,S.profDrawerW,S.hitMin,S.profExtent,function(row,p)
   row.title:SetWidth(S.profDrawerW-S.pad-S.pad-S.pad);row.title:SetText(p.name);row.count:SetText("")
   row.meta:SetText(p.recipes and (p.rank.." / "..p.max.." · "..V.Plural(#p.recipes,"recipe")) or "Not scanned")
   row:Rank(p.rank,p.max);row:Select(false);row.tip=p.name.."\n"..row.meta:GetText()
   row:SetScript("OnClick",function() V.Jump(p.line,nil,drawer.member.name) end)
  end)
 end
 drawer.professions:Refresh(professions,member.name);drawer.professions:SetShown(#professions>S.zero)
end

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["ProfessionView.lua"]=true end
