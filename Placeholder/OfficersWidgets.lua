-- Officer control room: virtual lists, in-page confirmation, no protected actions.
local _,ns=...
local CreateFrame=ns.Errors.CreateFrame
local O,P,T,W,UI=ns.Officers,ns.Points,ns.Theme,ns.Widgets,ns.UI
local S=T.s
local G=ns.PointsGuide
local function label(parent,text,kind)
 local f=W.Label(parent,text,kind or "small");f:SetWordWrap(true);f:SetNonSpaceWrap(true);return f
end
local edit=W.Field
local numberFields={amount=true,price=true,quantity=true,gold=true,itemDefault=true,points=true,cap=true,cost=true,limit=true,value=true}
function O.Row(parent,width)
 local row=CreateFrame("Button",nil,parent);row:SetWidth(width);W.Surface(row,"raised");row.focus=W.FocusRing(row);row.focus:Hide()
 row.title=label(row,"");row.meta=label(row,"","caps");row.note=label(row,"","caps")
 row.icon=W.Texture(row);row.icon:SetSize(S.profItemIcon,S.profItemIcon);row.icon:Hide()
 row.edit=edit(row,width-S.pad-S.pad);row.edit:Hide()
 row:SetScript("OnEnter",function()
  row.focus:Show();W.Animate(row,"hover")
  if row.entry and row.entry.item then GameTooltip:SetOwner(row,"ANCHOR_RIGHT");if GameTooltip.SetHyperlink then GameTooltip:SetHyperlink("item:"..row.entry.item)else GameTooltip:SetText(O.Item(row.entry.item).name)end;GameTooltip:Show()end
 end)
 row:SetScript("OnLeave",function()row.focus:SetShown(row.entry and (O.state.focus==row.entry.id or O.state.selected[row.entry.name]));row:SetAlpha(S.full);GameTooltip:Hide()end)
 return row
end
function O.Describe(r,d)
 local title,meta,note=r.title or "",r.text or "",""
 local function ending(prefix,at)local value=ns.MemberPoints.Time(at);return value and (prefix..value) or ""end
 if r.kind=="order"then
  title=r.member;meta=G.Count(#r.lines,"line").." · "..G.Count(r.quantity,"item").." · "..G.Count(r.price,"point");note=ns.Model.Relative(r.at)
 elseif r.kind=="request"then
  local person=d.access.roster[r.member];local info=O.Item(r.item)
  title=T.InkText(r.member,T.Class(person and person.class))..(r.self and " · self"or "").." · "..T.InkText(info.name,T.Quality(info.quality))
  meta=r.quantity.." requested · "..ns.PointsGuide.Count(r.price,"point").." · normal "..r.normal.." · discount "..(r.normal-r.price)
  note="Available "..r.available.." · stock "..(r.stock or "unknown").." · "..G.Duration(math.max(S.zero,r.expires-GetServerTime())).." left · "..r.status
 elseif r.kind=="member"then
  title=(O.state.view=="Award"and (O.state.selected[r.name]and "Selected · "or "Pick · ")or "")..r.name..(r.overdrawn and " · OVERDRAWN"or "")
  meta="Balance "..r.balance.." · held "..r.held.." · available "..r.available
  note="Lifetime earned "..r.lifetimeEarned.." · spent "..r.lifetimeSpent
 elseif r.kind=="rules"then local v=r.value;meta=G.Count(v.gold,"point").." per gold · everything else earns "..(v.itemDefault==0 and "nothing"or G.Count(v.itemDefault,"point"));note="Take-back "..G.Duration(v.takeback).." · requests expire after "..G.Duration(v.expiry)
 elseif r.kind=="categories"then meta=r.categories:gsub(",",", ");note="Reasons officers can pick when giving points"
 elseif r.kind=="itemcategory"then title=r.label;meta=(r.earn==S.indexBase and (G.Count(r.points,"point").." each")or "No donation points")..(r.buy==S.indexBase and (" · reward cost "..r.cost)or "");note=G.ruleOrder
 elseif r.kind=="wanted"or r.kind=="rewards"then title=O.Item(r.item).name;meta=r.kind=="wanted"and ("Wanted · "..G.Count(r.points,"point").." each · "..G.Weekly(r.cap))or ("Reward · "..G.Count(r.cost,"point").." each · "..G.Weekly(r.limit));note="Bank stock: "..(d.stock and (d.stock[r.item]or S.zero)or "unknown")
 elseif r.kind=="categorydiscount"then title=r.label;meta=r.mode.." · "..r.value;note="A discount for one item beats its kind. "..(r.ends==S.zero and "No end date"or ending("Ends ",r.ends))
 elseif r.kind=="discount"then title=O.Item(r.item).name;meta=r.mode.." · "..r.value;note=r.ends==S.zero and "No end date"or ending("Ends ",r.ends)
 elseif r.kind=="sale"then title="Guild-wide sale";meta=r.value.." percent off";note=ending("Ends ",r.ends)
 elseif r.kind=="quote"then title=O.Item(r.item).name;meta="Normal "..r.normal.." to now "..ns.PointsGuide.Count(r.price,"point").." · saves "..r.discount;note=r.ends and r.ends>S.zero and ending("Price changes ",r.ends)or "No scheduled price change"
 elseif r.kind=="review"then title=(r.member or "Choose a recipient").." · "..r.reviewKind;meta=O.ReviewSentence({kind=r.reviewKind});note="An officer can choose what happens next."
 elseif r.kind=="audit"then title=O.AuditSentence(r,d.s);meta=r.payload.reason;note=ns.MemberPoints.Time(r.at) or ""
 elseif r.kind=="access"then title=r.name;local person=d.access.roster[r.name];meta=person and person.rankName or "Named officer";note=r.officer and "Officer access"or "No access"
 elseif r.kind=="pricePick"then title=r.title;meta="Use this total price";note="The grant stays pending pickup until handed over."
 elseif r.kind=="picker"then title=O.Item(r.item).name;meta="Bank stock "..r.total;note="Choose this item"
 elseif r.kind=="recipient"then title=r.name..(r.name==ns.Sync.me and " · self"or "");meta="Change "..r.amount.." · balance "..r.before.." to "..r.after;note="Available after award "..r.available
 end
 if O.job and O.state.focus==r.id then note=(note or "").." · Pending"end
 return title,meta,note
end
function O.FieldTitle(r)
 local value=O.form.values[r.key];local format
 if r.key=="takeback"or r.key=="expiry"then value=tonumber(value)or G.ParseDuration(value);format=G.Duration
 elseif r.key=="cap"or r.key=="limit"then format=G.Weekly
 elseif r.key=="ends"then value=tonumber(value)or (G.ParseDuration(value)and GetServerTime()+G.ParseDuration(value));format=G.EndTime end
 return r.compact and r.label or r.label..G.Was(value,r.saved,format)
end
function O.Bind(row,r,d,primary)
 if row.edit:HasFocus()then return row:GetHeight()+S.rowGap end
 row.entry=r;if row.flag then row.flag:Hide()end;row.edit:SetScript("OnTextChanged",nil);row.edit:Hide();row.icon:Hide();row.focus:SetShown(O.state.focus==r.id or not not O.state.selected[r.name]);row.title:SetTextColor(unpack(T.color.text))
 if r.kind=="statement"then
  if not row.statement then
   row.statement=ns.MemberPoints.StatementRow(row);row.statement:SetPoint("TOPLEFT")
  end
  row.title:Hide();row.meta:Hide();row.note:Hide();row.focus:Hide();row:SetScript("OnClick",nil)
  row.statement:SetWidth(row:GetWidth());row.statement:Show()
  local extent=ns.MemberPoints.BindStatement(row.statement,r)
  row:SetHeight(row.statement:GetHeight());row.rhythm=nil
  return extent
 end
 if row.statement then row.statement:Hide()end
 local title,meta,note=O.Describe(r,d)
 row.title:SetText(title);row.meta:SetText(meta);row.note:SetText(note)
 local inset=S.pad
 if r.item then local info=O.Item(r.item);row.icon:SetTexture(info.icon or T.media.white);row.icon:Show();row.title:SetTextColor(unpack(T.Quality(info.quality)));inset=S.profItemInset
 elseif r.member or r.kind=="member"then local person=d.access.roster[r.member or r.name];if person and person.class then row.title:SetTextColor(unpack(T.Class(person.class)))end end
 for _,f in ipairs({row.title,row.meta,row.note})do f:SetWidth(row:GetWidth()-inset-S.pad)end
 row:SetScript("OnClick",function()
  if not primary or W.Blocked()or not O.Entitled()then return end
  if O.state.view=="Award"and r.kind=="member"then O.state.selected[r.name]=not O.state.selected[r.name]else O.state.focus=r.id end
  if not O.job then O.form=nil;O.message=nil end;O.Refresh()
 end)
 if r.kind=="summary"and r.id=="summary"and O.form and (O.form.type=="itemcategory"or O.form.type=="categorydiscount")then
  row:SetScript("OnClick",function()local f=O.form;if O.job then return end;f.categoryChoice=(f.categoryChoice or S.zero)%#P.KindSuggestions+S.indexBase;local c=P.KindSuggestions[f.categoryChoice];f.fixed.class=c.class;f.fixed.subclass=c.subclass;f.fixed.label=c.label;f.confirming=nil;O.Refresh()end)
 end
 if r.kind=="picker"then
  row:SetScript("OnClick",function()if not O.form or O.job then return end;O.form.values.item=tostring(r.item);O.form.plan=nil;O.Refresh()end)
 end
 if r.kind=="pricePick"then
  row:SetScript("OnClick",function()if O.form and not O.job then O.form.values.price=tostring(r.price);O.form.plan=nil;O.Refresh()end end)
 end
 if r.kind=="field"then
  row:SetScript("OnClick",nil)
  if r.key=="category"then row:SetScript("OnClick",function()
   if not O.form or O.job then return end
   local categories=P.Categories(d.s);for i,c in ipairs(categories)do if c==O.form.values.category then row.edit:SetText(categories[i%#categories+S.indexBase]);break end end
  end)end
  if r.key=="earn"or r.key=="buy"or r.key=="self"or r.key=="rejected"then
   row.title:SetText(O.FieldTitle(r));row.meta:SetText("");row.note:SetText("")
   local function turn(on)
    if not O.form or O.job then return end
    O.form.values[r.key]=(r.key=="self"or r.key=="rejected")and (on and "yes"or "")or tostring(on and S.indexBase or S.zero)
    O.form.confirming=nil;O.Refresh()
   end
   row.flagOn=tonumber(O.form.values[r.key])==S.indexBase or O.form.values[r.key]=="yes";row.flagAction=turn
   if not row.flag then
    row.flag=W.Toggle(row,"",function()return row.flagOn end,function(on)row.flagAction(on)end)
    row.flag:SetWidth(S.hitMin+S.grid);row.flag:SetPoint("RIGHT",-S.pad,S.zero)
   end
   row.flag:Refresh();row.flag:Show();row.focus:Hide()
   row.title:SetWidth(row:GetWidth()-S.pad-S.pad-row.flag:GetWidth()-S.rowGap)
   row:SetScript("OnClick",function()turn(not row.flagOn)end)
   return W.Rhythm(row,{row.title},nil,nil,S.pad)+S.rowGap
  end
  W.FieldStyle(row.edit,numberFields[r.key] and "number"or "text",row:GetWidth()-S.pad-S.pad)
  row.edit.fieldLabel=row.title;row.title:SetText(O.FieldTitle(r));row.meta:SetText("");row.note:SetText("");row.title:SetWidth(row:GetWidth()-S.pad-S.pad)
  row.title:ClearAllPoints();row.title:SetPoint("TOPLEFT",S.pad,-S.rowPad)
  row.edit:SetPoint("TOPLEFT",row.title,"BOTTOMLEFT",S.zero,-S.lineGap);row.edit:SetText((r.key=="takeback"or r.key=="expiry")and G.Duration(tonumber(O.form.values[r.key]))or tostring(O.form.values[r.key]or ""));row.edit:Show();if row.edit.noLimit then row.edit.noLimit:Hide()end;if r.key=="cap"or r.key=="limit"or r.key=="ends"then G.NoLimitField(row.edit,r.key=="ends"and tonumber(O.form.values[r.key])~=nil and tonumber(O.form.values[r.key])>S.zero and G.Duration(tonumber(O.form.values[r.key])-GetServerTime())or O.form.values[r.key],r.key=="ends"and (O.form.type=="sale"and "Choose when it ends"or "no end date")or nil)end
  row.edit:SetScript("OnTextChanged",function(self)
   if O.job or not O.form then return end
   if (r.key=="cap"or r.key=="limit"or r.key=="ends")and tonumber(self:GetText())==S.zero and not self:HasFocus()then self:SetText("");return end;O.form.values[r.key]=self:GetText();if r.key=="cap"or r.key=="limit"or r.key=="ends"then if self:GetText()==""then O.form.values[r.key]="0"end;self.noLimit:SetShown(self:GetText()=="")end;O.form.plan=nil;O.form.confirming=nil;row.title:SetText(O.FieldTitle(r));row.rhythm={lines={row.title:GetStringHeight(),S.buttonH}};row:SetHeight(T.RowHeight(row.rhythm.lines));O.UpdateForm(UI.built.officers);if r.key=="item"then UI.RequestRefresh()end
  end)
  row.edit:SetScript("OnEditFocusGained",function(self)if r.key=="item"then O.itemField=self end end)
  row.edit:SetScript("OnEditFocusLost",function(self)if O.itemField==self then O.itemField=nil end end)
  local lines={row.title:GetStringHeight(),S.buttonH};local h=T.RowHeight(lines);row:SetHeight(h);row.rhythm={lines=lines};return h+S.rowGap
 end
 return W.Rhythm(row,{row.title,row.meta,row.note},nil,row.icon,inset)+S.rowGap
end
function O.List(parent,width,height,primary,bind)
 bind=bind or O.Bind
 local list=CreateFrame("Frame",nil,parent);list:SetSize(width,height)
 local box,bar,view=W.NativeList(list,S.officerExtent)
 list.liveRows={}
 local measure=O.Row(list,width-S.pad);measure:Hide()
 view:SetElementExtentCalculator(function(_,r)return bind(measure,r,list.snapshot,primary)end)
 view:SetElementInitializer("BackdropTemplate",function(frame,r)
  if not frame.row then frame.row=O.Row(frame,width-S.pad);frame.row:SetPoint("TOPLEFT")end
  list.liveRows[frame]=frame.row
  frame.row.edit.editViewport=box
  frame.row.edit.flushEdit=function()if list.deferred then UI.RequestRefresh()end end
  frame.row.edit.nextField=function(e)return list:NextField(e)end
  frame.row:SetWidth(width-S.pad);bind(frame.row,r,list.snapshot,primary)
 end)
 ScrollUtil.InitScrollBoxListWithScrollBar(box,bar,view)
 function list:Resize(w,h)
  if self.layoutWidth==w and self.layoutHeight==h then return end
  self.layoutWidth=w;self.layoutHeight=h
  width=w;self:SetSize(w,h)
  if measure then measure:SetWidth(w-S.pad)end
  for _,frame in pairs(self.liveRows or {})do frame:SetWidth(w-S.pad)end
  if not W.FocusedField(self)and self.rows then self:Refresh(self.rows,self.snapshot,self.key)end
 end
 list.measureExtent=function(rows)
  local total=S.zero
  for _,r in ipairs(rows or {})do
   total=total+bind(measure,r,list.snapshot,primary)
  end
  return total
 end
 list.scrollBar=bar

 function list:Refresh(rows,d,key)
  self.rows=rows;self.snapshot=d
  local focused=W.FocusedField(self)
  if focused then
   -- Native SetDataProvider releases pooled frames, even with retain=true.
   -- Keep the editing subtree intact; other visible rows may update in place.
   self.deferred=true
   local byId={};for _,r in ipairs(rows)do byId[r.id]=r end
   for _,row in pairs(self.liveRows)do
    if row:IsVisible()and not W.FocusedField(row)then
     local r=row.entry and byId[row.entry.id]
     if r then bind(row,r,d,primary)end
    end
   end
   return
  end
  self.deferred=nil;self.key=key
  W.ScrollProvider(self,rows,key,W.RowIdentity,function(row)return bind(measure,row,d,primary)end)
 end
 function list:NextField(e)
  local current
  for _,row in pairs(self.liveRows)do if row.edit==e then current=row.entry;break end end
  if not current then return false end
  local index;for i,r in ipairs(self.rows or {})do if r.id==current.id then index=i;break end end
  if not index then return false end
  local order={};for i=index+S.indexBase,#self.rows do order[#order+S.indexBase]=i end
  -- After the guide’s last field, return to its first logical field.
  if UI.guide and UI.guide.list==self then for i=S.indexBase,index-S.indexBase do order[#order+S.indexBase]=i end end
  for _,i in ipairs(order)do local r=self.rows[i]
   if (r.kind=="field"and r.key~="earn"and r.key~="buy")or r.kind=="value"or r.kind=="kind"then
    e:ClearFocus()
    -- Regenerate rows from the latest form/guide before moving the viewport.
    UI.Refresh();box:ScrollToElementDataIndex(i)
    for _,row in pairs(self.liveRows)do if row:IsVisible()and row.entry and row.entry.id==r.id then row.edit:SetFocus();return true end end
   end
  end
  return false
 end
 list.box=box;return list
end
-- Form fields share measured rows. Keep the focused editor's pooled frame
-- stable across roster and points refreshes, just as the guide does.
function O.FormList(parent)
 local function build(owner)
  local band=CreateFrame("Frame",nil,owner)
  band.first=O.Row(band,S.officerRight);band.second=O.Row(band,S.officerRight)
  return band
 end
 local list=W.WholeList(parent,build,function(band,pair,d)
  band.entry=pair
  local half=(band:GetWidth()-S.rowGap)*S.half
  local left=band.first
  left:SetWidth(pair.second and half or band:GetWidth());left:ClearAllPoints();left:SetPoint("TOPLEFT")
  left.title:SetFont(T.font.text,T.type.small,"")
  local height=O.Bind(left,pair.first,d)
  band.second:SetShown(pair.second~=nil)
  if pair.second then
   band.second:SetWidth(half);band.second:ClearAllPoints();band.second:SetPoint("TOPLEFT",half+S.rowGap,S.zero)
   height=math.max(height,O.Bind(band.second,pair.second,d))
  end
  band:SetHeight(height-S.rowGap)
  return height
 end,W.RowIdentity)
 list.endGap=S.rowGap
 local refresh,render=list.Refresh,list.Render
 function list:Render()
  render(self)
  self.fieldRows={}
  for _,band in pairs(self.liveRows)do
   if band:IsVisible()then
    for _,row in ipairs({band.first,band.second})do
     if row:IsShown()then
      self.fieldRows[#self.fieldRows+1]=row
      row.edit.editViewport=self.box
      row.edit.flushEdit=function()if self.deferred then UI.RequestRefresh()end end
     end
    end
   end
  end
 end
 function list:RefreshForm(rows,d,key)
  if W.FocusedField(self)then self.deferred=true;return end
  self.deferred=nil
  local pairs={}
  local waiting
  for _,r in ipairs(rows)do
   local together=r.kind=="field" and r.key~="reason" and r.key~="categories" and r.key~="item"
   r.compact=true
   if together and waiting then waiting.second=r;waiting=nil
   else
    local band={id=r.id,first=r}
    pairs[#pairs+1]=band
    waiting=together and band or nil
   end
  end
  refresh(self,pairs,d,key)
 end
 function list:RevealField(key)
  for i,band in ipairs(self.rows)do
   if band.first.key==key or band.second and band.second.key==key then
    self.box:ScrollToElementDataIndex(i)
    for _,row in ipairs(self.fieldRows or {})do if row.entry and row.entry.key==key then row.edit:SetFocus();return end end
   end
  end
 end
 return list
end
O.Label=label;O.Edit=edit
function O.Refresh()
 local host=UI.built.officers
 if not O.Render or not host or UI.active~="officers"or not host:IsVisible()or W.Blocked()or not O.Entitled()then return end
 UI.PageCall({id="officers",refresh=O.Render,layout=O.Layout},"refresh",host)
end

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["OfficersWidgets.lua"]=true end
