-- Guided points settings. Choices stay local until the visible save button is pressed.
local _,ns=...
local CreateFrame=ns.Errors.CreateFrame
local C_Timer=ns.Errors.Timer
local UI,W,T,P,G=ns.UI,ns.Widgets,ns.Theme,ns.Points,ns.PointsGuide
local S=T.s
local Q={};ns.PointsSettings=Q
local function saved()ns.DB.points=ns.DB.points or {};return ns.DB.points end
function Q.Ready(box)
 local ok=ns.PointsClient and ns.PointsClient.State()~=nil
 if not ok and box then W.SetResult(box.message,"Saving… Please wait.")end
 return ok
end
function Q.Keep(box)
 if box.job and box.job.failed and not box.job.pending then box.job.edited=true;saved().setupJob=P.Copy(box.job)end
 saved().setupGuide=P.Copy(box.choices)
end
local function info(rows,title,text)rows[#rows+S.indexBase]={kind="info",title=title,text=text or ""}end
local function field(rows,key,title,value,target,record)
 rows[#rows+S.indexBase]={kind="value",key=key,title=title,value=value,target=target,record=record}
end
function Q.Kinds(box)
 local out,seen={},{}
 for _,r in ipairs(P.KindSuggestions)do out[#out+S.indexBase]=r;seen[P.CategoryKey(r.class,r.subclass)]=true end
 for key,r in pairs(box.choices.rules.itemCategories or {})do if not seen[key]then out[#out+S.indexBase]=r;seen[key]=true end end
 if box.moreKinds then for _,r in ipairs(P.KindOptions())do local key=P.CategoryKey(r.class,r.subclass);if not seen[key]then out[#out+S.indexBase]=r;seen[key]=true end end end
 return out
end
function Q.Rows(box)
 local d=box.choices;local rows={};local access=ns.PointsAccess();local state=ns.PointsClient.State();local old=state and state.rules or P.DefaultRules()
 if d.step==S.indexBase then
  info(rows,"Officers approve rewards, manage points and keep donation values up to date.","Guild Master and Amg Forever always have access.")
  local ranks={};for i,name in pairs(access.rankNames or {})do ranks[i]={count=S.zero,name=name}end;for _,r in pairs(access.roster)do local rank=ranks[r.rank]or {count=S.zero,name=r.rankName};rank.count=rank.count+S.indexBase;ranks[r.rank]=rank end
  for _,index in ipairs(ns.Officers.Keys(ranks))do local rank=ranks[index];rows[#rows+S.indexBase]={kind="rank",title=(rank.name or (access.rankNames and access.rankNames[index])or "Guild members").." · "..G.Count(rank.count,"member")..(index==S.zero and " · always on"or ""),index=index}end
  for _,n in ipairs(ns.Officers.Keys(d.names))do rows[#rows+S.indexBase]={kind="named",title=n.." · remove",name=n}end
  field(rows,"rosterFilter","Find a guild member",d.rosterFilter or "",d)
  for _,n in ipairs(ns.Officers.Keys(access.roster))do if not d.names[n]and n~=P.ADMIN_NAME and n:lower():find((d.rosterFilter or ""):lower(),S.indexBase,true)then rows[#rows+S.indexBase]={kind="person",title=n.." · add officer",name=n}end end
 elseif d.step==S.officerSecond then
  info(rows,"Choose what donations earn",G.ruleOrder.." Changes affect future donations only.")
  field(rows,"gold","Points per gold"..G.Was(d.rules.gold,old.gold),d.rules.gold,d.rules)
  field(rows,"itemDefault","Everything else"..G.Was(d.rules.itemDefault,old.itemDefault),d.rules.itemDefault,d.rules)
  for _,suggestion in ipairs(Q.Kinds(box))do local key=P.CategoryKey(suggestion.class,suggestion.subclass);local r=d.rules.itemCategories[key]
   rows[#rows+S.indexBase]={kind="kind",key=key,title=suggestion.label..G.Was(r and r.points or suggestion.points,((old.itemCategories or {})[key]or {}).points),value=r and r.points or suggestion.points,suggestion=suggestion,buy=false}
   if box.caps and r then field(rows,"cap",suggestion.label.." weekly cap",r.cap,r,key)end
  end
  rows[#rows+S.indexBase]={kind="moreKinds",title="Add another kind of item"}
  info(rows,"Specific items override their kind","Pick from bank stock or paste an item link.")
  rows[#rows+S.indexBase]={kind="add",title="Add item exception",list="wanted"}
  for _,id in ipairs(ns.Officers.Keys(d.rules.wanted))do local r=d.rules.wanted[id];field(rows,"points",ns.Officers.Item(id).name..G.Was(r.points,(old.wanted[id]or {}).points),r.points,r,id);if box.caps then field(rows,"cap","Weekly cap",r.cap,r,id)end;rows[#rows+S.indexBase]={kind="remove",title="Remove "..ns.Officers.Item(id).name,list="wanted",item=id}end
  rows[#rows+S.indexBase]={kind="caps",title="Weekly caps · optional"}
 elseif d.step==S.officerThird then
  info(rows,"Choose what members can claim",not G.HasRewards(d.rules)and "No rewards yet. Members will have nothing to claim."or "Set the cost of each reward. Specific items override their kind.")
  rows[#rows+S.indexBase]={kind="add",title="Add reward from bank stock or item link",list="rewards"}
  for _,id in ipairs(ns.Officers.Keys(d.rules.rewards))do local r=d.rules.rewards[id];field(rows,"cost",ns.Officers.Item(id).name..G.Was(r.cost,(old.rewards[id]or {}).cost),r.cost,r,id);if box.caps then field(rows,"limit","Weekly limit",r.limit,r,id)end;rows[#rows+S.indexBase]={kind="remove",title="Remove "..ns.Officers.Item(id).name,list="rewards",item=id}end
  for _,suggestion in ipairs(Q.Kinds(box))do local key=P.CategoryKey(suggestion.class,suggestion.subclass);local r=d.rules.itemCategories[key]
   rows[#rows+S.indexBase]={kind="kind",key=key,title=suggestion.label..G.Was(r and r.cost or S.guideRewardCost,((old.itemCategories or {})[key]or {}).cost),value=r and r.cost or S.guideRewardCost,suggestion=suggestion,buy=true}
   if box.caps and r then field(rows,"limit",suggestion.label.." weekly limit",r.limit,r,key)end
  end
  rows[#rows+S.indexBase]={kind="moreKinds",title="Add another kind of item"}
  rows[#rows+S.indexBase]={kind="caps",title="Weekly limits · optional"}
 else
  for i,sentence in ipairs(G.Summary(d))do info(rows,i==S.indexBase and "Your points settings"or "",sentence)end
  if state and state.start>S.zero then for _,sentence in ipairs(G.Changes(d,state))do info(rows,"Changing",sentence)end end
  rows[#rows+S.indexBase]={kind="advanced",title="Advanced · optional guild information"}
  if box.advanced then rows[#rows+S.indexBase]={kind="backup",title="Update Guild Information backup",text="Optional. Uses your saved settings."}end
 end
 if box.addList then
  field(rows,"itemLink","Paste an item link or find bank stock",d.itemLink or "",d)
  rows[#rows+S.indexBase]={kind="link",title="Add linked item",list=box.addList}
  local _,stock=ns.Officers.Stock();for _,r in ipairs(stock)do if (d.itemLink or "")==""or ns.Officers.Item(r.itemId).name:lower():find((d.itemLink or ""):lower(),S.indexBase,true)then rows[#rows+S.indexBase]={kind="stock",title=ns.Officers.Item(r.itemId).name.." · stock "..r.total,item=r.itemId,list=box.addList}end end
 end
 if box.job then info(rows,"Saving your settings",G.Progress(box.job))end
 for i,r in ipairs(rows)do
  local key=r.kind=="value" and (r.key..":"..tostring(r.record or "")) or r.key or r.index or r.name or r.item or (r.title..(r.text or ""))
  r.id=r.kind..":"..tostring(key or i)
  if r.kind=="kind"then r.saved=((old.itemCategories or {})[r.key]or {})[r.buy and "cost"or "points"]
  elseif r.kind=="value"then
   if r.target==d.rules then r.saved=old[r.key]else
    for _,list in ipairs({"wanted","rewards","itemCategories"})do for key,v in pairs(d.rules[list]or {})do if r.target==v then r.saved=((old[list]or {})[key]or {})[r.key]end end end
   end
  end
 end
 return rows
end
function Q.AddItem(box,list,id)
 if not id or id<=S.zero then W.SetResult(box.message,"Paste a valid item link, or choose an item from the bank.");return end
 box.choices.rules[list][id]=list=="wanted"and {points=S.indexBase,cap=S.zero}or {cost=S.guideRewardCost,limit=S.zero}
 box.addList=nil;box.choices.itemLink="";Q.Keep(box);Q.Draw(box)
end
function Q.SetKind(box,r,value,toggle)
 local kinds=box.choices.rules.itemCategories;local v=kinds[r.key]
 if not v then local s=r.suggestion;v={class=s.class,subclass=s.subclass,label=s.label,earn=S.zero,points=s.points,cap=S.zero,buy=S.zero,cost=S.guideRewardCost,limit=S.zero};kinds[r.key]=v end
 local flag=r.buy and "buy"or "earn";local key=r.buy and "cost"or "points"
 if value~=nil then v[key]=value end
 if toggle then v[flag]=v[flag]==S.indexBase and S.zero or S.indexBase end
 Q.Keep(box)
end
function Q.Bind(row,r,d)
 if row.edit:HasFocus()then return row:GetHeight()+S.rowGap end
 local box=d.box;row.entry=r;row.title:SetText(r.title or "");row.title:Show();row.meta:Show();row.note:Show();row.meta:SetText(r.text or "");row.note:SetText("");row.icon:Hide();row.edit:Hide();row.focus:Hide()
 if row.pick then row.pick:Hide()end
 if row.selection then row.selection:Hide()end;row.title:SetTextColor(unpack(T.color.text))
 local width=row:GetWidth()-S.pad-S.pad
 for _,f in ipairs({row.title,row.meta,row.note})do f:SetWidth(width)end
 row:SetScript("OnClick",nil)
 local function change(fn)return function()if box.job and not box.job.done and(not box.job.failed or box.job.pending)then return end;fn();Q.Keep(box);Q.Draw(box)end end
 local function switch(get,set)
  if not row.pick then
   row.pick=W.Toggle(row,"",function()return row.accepted end,function()if row.setAccepted then row.setAccepted()end end)
   row.pick:SetSize(S.hitMin+S.grid,S.guideEditH)
   row.pick:SetPoint("RIGHT",-S.pad,S.zero)
  end
  row.accepted=get;row.setAccepted=set
  row.pick:Show();row.pick:Refresh()
 end
 if r.kind=="rank"then
  local action=r.index~=S.zero and change(function()box.choices.ranks[r.index]=not box.choices.ranks[r.index]end)or nil
  switch(r.index==S.zero or box.choices.ranks[r.index],action)
  row:SetScript("OnClick",action)
 elseif r.kind=="person"or r.kind=="named"then
  local action=change(function()box.choices.names[r.name]=r.kind=="person"and true or nil end)
  switch(r.kind=="named",action);row:SetScript("OnClick",action)
 elseif r.kind=="remove"then row:SetScript("OnClick",change(function()box.choices.rules[r.list][r.item]=nil end))
 elseif r.kind=="add"then row:SetScript("OnClick",change(function()box.addList=r.list end))
 elseif r.kind=="stock"or r.kind=="link"then row:SetScript("OnClick",change(function()Q.AddItem(box,r.list,r.item or tonumber((box.choices.itemLink or ""):match("item:(%d+)")))end))
 elseif r.kind=="moreKinds"then row:SetScript("OnClick",change(function()box.moreKinds=not box.moreKinds end))
 elseif r.kind=="caps"then row:SetScript("OnClick",change(function()box.caps=not box.caps end))
 elseif r.kind=="backup"then row:SetScript("OnClick",function()local ok,message=ns.PointsSetup.Backup();W.SetResult(box.message,G.PlainError(message));Q.Draw(box)end)
 elseif r.kind=="advanced"then row:SetScript("OnClick",change(function()box.advanced=not box.advanced end))end
 local hasField=r.kind=="kind"or r.kind=="value"
 if hasField then
  local textField=r.key=="itemLink"or r.key=="rosterFilter"
  row.edit:SetScript("OnTextChanged",nil)
  W.FieldStyle(row.edit,textField and (r.key=="rosterFilter" and "search" or "text")or "number",math.min(width*S.half,S.searchW))
  row.edit:SetText(tostring(r.value or ""));row.edit:Show()
  if row.edit.noLimit then row.edit.noLimit:Hide()end
  if r.key=="cap"or r.key=="limit"then G.NoLimitField(row.edit,r.value)end
  row.edit:SetScript("OnEditFocusGained",r.key=="itemLink"and function(self)ns.Officers.itemField=self end or nil)
  row.edit:SetScript("OnEditFocusLost",function(self)if ns.Officers.itemField==self then ns.Officers.itemField=nil end end)
  row.edit:SetScript("OnTextChanged",function(self)
   if box.job and not box.job.done and(not box.job.failed or box.job.pending)then return end
   local raw=self:GetText();local v=tonumber(raw)
   if r.key=="cap"or r.key=="limit"then
    if v==S.zero and not self:HasFocus()then self:SetText("");return end
    if raw==""then v=S.zero end;self.noLimit:SetShown(raw=="")
   end
   if r.kind=="kind"then if v and v>=S.zero and v==math.floor(v)then Q.SetKind(box,r,v)end
   elseif textField then r.target[r.key]=raw;UI.RequestRefresh()
   elseif v and v>=S.zero and v==math.floor(v)then r.target[r.key]=v end
   if v and (r.kind=="kind"or r.target[r.key]~=nil)then
    r.value=v;r.title=r.title:gsub(" · was .*$","")..G.Was(v,r.saved,(r.key=="cap"or r.key=="limit")and G.Weekly or nil)
    row.title:SetText(r.title)
   end
   Q.Keep(box)
  end)
  row.edit.fieldLabel=row.title
  row.edit:SetHeight(S.guideEditH)
  row.edit:ClearAllPoints()
  row.edit:SetPoint("RIGHT",-(S.pad+S.hitMin+S.grid+S.rowGap),S.zero)
  if r.kind=="kind"then
   local v=box.choices.rules.itemCategories[r.key]
   switch(v and v[r.buy and "buy"or "earn"]==S.indexBase,change(function()Q.SetKind(box,row.entry,tonumber(row.edit:GetText()),true)end))
  end
 end
 if hasField or row.pick and row.pick:IsShown()then
  local controlWidth=S.hitMin+S.grid+S.rowGap+(hasField and row.edit:GetWidth()+S.rowGap or S.zero)
  row.title:SetWidth(width-controlWidth);row.title:ClearAllPoints();row.title:SetPoint("LEFT",S.pad,S.zero)
  row.meta:Hide();row.note:Hide()
  local height=math.max(S.guideEditH,row.title:GetStringHeight())+S.guideCellPad
  row.title:SetHeight(row.title:GetStringHeight());row:SetHeight(height)
  row.rhythm=nil
  return height+S.guideRowGap
 end
 return W.Rhythm(row,{row.title,row.meta,row.note},nil,nil,S.pad)+S.guideRowGap
end

function Q.Close(box)
 if UI.guide==box then UI.CloseGuide()else box:Hide();UI.RestoreWindow()end
end
function Q.Finish(box,turnOn)
 local wasOpen=box:IsShown()
 Q.Close(box)
 if wasOpen and UI.frame and UI.frame:IsShown()and UI.active=="officers"then
  if turnOn then
   local officers=ns.Officers
   officers.form=nil;officers.state.view="Requests";officers.state.focus=nil
  end
  UI.SelectPage("officers")
 end
end
function Q.Draw(box)
 local ending=box.closeAfterEdit
 if ending and not W.FocusedField(box)then box.closeAfterEdit=nil;Q.Finish(box,ending.turnOn);return end
 local d=box.choices;box.heading:SetText(G.questions[d.step]);box.tabs:Refresh()
 local s=ns.PointsClient.State();local started=s and s.start>S.zero
 box.primary.label:SetText(box.job and box.job.failed and "Retry saving"or box.job and not box.job.done and "Saving…"or box.confirmUntil and "Confirm: turn points on"or started and "Save changes"or d.step==S.indexBase and "Turn points on now"or "Turn points on")
 box.primary.disabled=box.job and not box.job.done and not box.job.failed or not s
 box.primary:SetAlpha(box.primary.disabled and S.faint or S.full);box.primary:SetShown(not box.primary.disabled)
 box.save:SetShown(not started);box.custom.label:SetText(d.step==S.indexBase and "Customise first"or "Next question")
 Q.Layout(box)
 box.list:Refresh(Q.Rows(box),{box=box},d.step)
end
function Q.Poll(box)
 local job=box.job;if not job then return end
 G.Advance(job,ns.PointsClient);saved().setupJob=P.Copy(job)
 if job.failed then W.SetResult(box.message,job.plan[job.index].title.." failed: "..G.PlainError(job.failed).." Press Retry saving.")
 elseif job.done then
  saved().setupGuide=nil;saved().setupJob=nil
  local state=ns.PointsClient.State()
  local pointsOff=state and state.start==S.zero
  local result=job.turnOn and "Points are on. Donations from now earn points."or (pointsOff and "Settings saved. Points are still off."or "Your points settings are saved.")
  W.SetResult(box.message,result);if ns.Officers then ns.Officers.message=result;ns.Officers.Refresh()end
  if job.turnOn or pointsOff then
   if W.FocusedField(box)then box.closeAfterEdit=job else Q.Finish(box,job.turnOn)end
  end
 else W.SetResult(box.message,"Saving… "..(job.plan[job.index]and job.plan[job.index].title or "Finishing"))end
 Q.Draw(box)
 if not job.done and not job.failed then C_Timer.After(T.motion.guidePoll,function()if ns.Errors.measuring then ns.Errors.Label("timer points setup save")end;Q.Poll(box)end)end
end
function Q.Save(box,turnOn)
 local c=ns.PointsClient
 if c and c.Busy and c.Flush and c.Busy()then c.Flush();Q.Draw(box)end
 if box.primary.disabled or not Q.Ready(box)then return end
 local retry=false
 if box.job and box.job.failed then
  if not box.job.edited or box.job.pending then box.job.failed=nil;Q.Poll(box);return end
  turnOn=box.job.turnOn;box.job=nil;retry=true
 end
 local s=ns.PointsClient.State()
 if turnOn and s.start==S.zero and not box.confirmUntil and not retry then
  box.confirmUntil=GetTime()+T.motion.guideConfirm;Q.Draw(box)
  C_Timer.After(T.motion.guideConfirm,function()if ns.Errors.measuring then ns.Errors.Label("timer points setup confirm")end;if box.confirmUntil and GetTime()>=box.confirmUntil then box.confirmUntil=nil;Q.Draw(box)end end);return
 end
 box.confirmUntil=nil
 local plan,why=G.Plan(box.choices,ns.PointsAccess(),s,turnOn,GetServerTime())
 if not plan then W.SetResult(box.message,G.PlainError(why));return end
 box.job=G.Queue(plan,turnOn and s.start==S.zero);Q.Poll(box)
end
function Q.Open(host)
 if not P.IsAdmin(ns.PointsAccess(),ns.Sync.me)or not Q.Ready()then return end
 local box=host.pointsBox
 if not box then
  box=UI.CreateGuide(host);host.pointsBox=box
  box.heading=W.PanelHeading(box,"")
  local tabs={"Officers","Earn","Rewards","Review"}
  box.tabs=W.Segmented(box,tabs,function()return box.choices and tabs[box.choices.step] end,function(label)
   if box.job and not box.job.done and (not box.job.failed or box.job.pending)then return end
   for i,title in ipairs(tabs)do if title==label then box.choices.step=i;break end end
   box.addList=nil;Q.Keep(box);Q.Draw(box)
  end,S.chipW)
  box.rail={}
  for i,title in ipairs(tabs)do box.rail[i]=box.tabs.buttons[title] end
  box.list=W.WholeList(box,function(parent)
   local row=ns.Officers.Row(parent,S.contentW-S.pad-S.pad)
   row.edit.flushEdit=function()UI.RequestRefresh()end
   row.edit.nextField=function(e)return Q.NextField(box,e)end
   return row
  end,Q.Bind,W.RowIdentity)
  box.message=W.ResultLine(box,true)
  box.primary=W.Button(box,"Turn points on now",function()Q.Save(box,true)end,true);box.primary:SetWidth(S.guidePrimaryW);box.primary:SetPoint("BOTTOMRIGHT",-S.pad,S.pad)
  box.custom=W.Button(box,"Customise first",function()box.choices.step=box.choices.step%S.guideSteps+S.indexBase;box.addList=nil;Q.Keep(box);Q.Draw(box)end);box.custom:SetPoint("BOTTOMLEFT",S.pad,S.pad)
  box.save=W.Button(box,"Save without turning on",function()Q.Save(box,false)end);box.save:SetWidth(S.guideSaveW);box.save:SetPoint("BOTTOMLEFT",S.pad+S.buttonW+S.gap,S.pad)
  box.close=W.Button(box,"Close",function()Q.Keep(box);Q.Close(box)end);box.close:SetWidth(S.bankSmallControl);box.close:SetPoint("TOPRIGHT",-S.pad,-S.pad)
 end
 local state=ns.PointsClient.State();local kept=saved().setupGuide
 box.choices=kept and P.Copy(kept)or G.New(ns.PointsAccess(),state);box.choices.rules.itemCategories=box.choices.rules.itemCategories or {}
 if not kept and state.start==S.zero and not ns.PointsAccess().configurationReplace and next(box.choices.rules.itemCategories)==nil then
  for _,r in ipairs(P.KindSuggestions)do local v=P.Copy(r);v.earn=S.indexBase;v.cap=S.zero;v.buy=S.zero;v.cost=S.guideRewardCost;v.limit=S.zero;box.choices.rules.itemCategories[P.CategoryKey(v.class,v.subclass)]=v end
 end
 box.job=saved().setupJob and P.Copy(saved().setupJob)or nil
 if box:GetParent()==UI.content then UI.guide=box end
 W.SetResult(box.message,kept and "Your unfinished settings were kept on this computer."or "Ready to go: officer ranks, 1 point per gold and suggested donation values. No rewards yet. Every question is optional.")
 Q.Keep(box);box:Show()
 if not ns.Errors.Call("guide:open",Q.Draw,box)then Q.Close(box);return end
 if box.job and not box.job.failed and not box.job.done then Q.Poll(box)end
end
function Q.Build(host)
 host.pointsSetup=W.Button(host,"Points settings",function()Q.Open(host)end);host.pointsSetup:SetPoint("TOPLEFT",S.bankToggleX,S.settingsToggleY-S.buttonH-S.rowGap);Q.Refresh(host)
end
function Q.BuildLink(host)
 host.pointsSetup=W.Button(host.preferences or host,"Officer control room",function()if ns.Officers and ns.Officers.Entitled()then UI.SelectPage("officers");ns.Officers.state.view="Audit and access";ns.Officers.Refresh()end end)
 host.pointsSetup:SetPoint("TOPLEFT",S.bankToggleX,S.settingsToggleY-S.buttonH-S.rowGap);host.pointsLink=true;Q.Refresh(host)
end
function Q.Refresh(host)
 local admin=ns.PointsAccess and P.IsAdmin(ns.PointsAccess(),ns.Sync.me)
 host.pointsSetup:SetShown(host.pointsLink and ns.Officers and ns.Officers.Entitled()or not host.pointsLink and admin)
 local box=host.pointsBox
 if box and box:IsShown()then
  if admin then Q.Draw(box)else Q.Close(box)end
 end
end

function Q.NextField(box,edit)
 local list=box.list
 local id=edit:GetParent().entry.id
 local index
 for i,r in ipairs(list.rows)do if r.id==id then index=i;break end end
 if not index then return false end
 for step=S.indexBase,#list.rows-S.indexBase do
  local i=(index+step-1)%#list.rows+1
  local r=list.rows[i]
  if r.kind=="value"or r.kind=="kind"then
   edit:ClearFocus()
   Q.Draw(box)
   for _,row in pairs(list.liveRows)do
    if row:IsVisible()and row.entry and row.entry.id==r.id then row.edit:SetFocus();return true end
   end
   list:ScrollTo(i)
   for _,row in pairs(list.liveRows)do
    if row:IsVisible()and row.entry and row.entry.id==r.id then row.edit:SetFocus();return true end
   end
   return false
  end
 end
 return false
end
function Q.Layout(box)
 local L=ns.Layout
 UI.LayoutGuide(box)
 local width=box:GetWidth()-S.pad-S.pad
 local head=S.rowGap+S.buttonH+S.rowGap
 local top=head+S.buttonH+S.rowGap
 local resultHeight=S.pointsResultH
 local buttonsTop=box:GetHeight()-S.rowGap-S.buttonH
 local resultTop=buttonsTop-S.rowGap-resultHeight
 L.Place(box.tabs,box,S.pad,head,box.tabs:GetWidth(),S.buttonH)
 local listHeight=math.max(S.hitMin,resultTop-S.rowGap-top)
 local w,h=box.list:GetWidth(),box.list:GetHeight()
 L.Place(box.list,box,S.pad,top,width,listHeight)
 if (w~=width or h~=listHeight)and not W.FocusedField(box.list)then
  box.list:Refresh(box.list.rows,box.list.snapshot,box.list.subject)
 end
 L.Place(box.message.resultSlot,box,S.pad,resultTop,width,resultHeight)
 if box.message:GetWidth()~=width then
  box.message:SetWidth(width);W.SetResult(box.message,box.message.fullText)
 end
 L.Place(box.close,box,box:GetWidth()-S.pad-S.bankSmallControl,S.rowGap,S.bankSmallControl,S.buttonH)
 L.Place(box.custom,box,S.pad,buttonsTop,S.buttonW,S.buttonH)
 L.Place(box.save,box,S.pad+S.buttonW+S.gap,buttonsTop,S.guideSaveW,S.buttonH)
 L.Place(box.primary,box,box:GetWidth()-S.pad-S.guidePrimaryW,buttonsTop,S.guidePrimaryW,S.buttonH)
 UI.RestoreWindow()
end

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["PointsSettings.lua"]=true end
