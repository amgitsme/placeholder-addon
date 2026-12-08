local _,ns=...
local T,W,L=ns.Theme,ns.Widgets,ns.Layout
local S,K=T.s,T.s.calendar
local B=ns.CalendarSignups
local create=ns.Errors.CreateFrame
local V={}
ns.CalendarSignupView=V

function V.New(helpers)
 local button,label,caption,inline,surface,fieldAt=helpers.button,helpers.label,helpers.caption,helpers.inline,helpers.surface,helpers.fieldAt
 local editField,current,refresh=helpers.editField,helpers.current,helpers.refresh
 local views={}
 local sortChoices={"Role","Class","Sign-up time"}
 local function client()return ns.CalendarClient end
 local function result(host,ok,message)
  host.error=not ok and message or nil
  refresh()
 end
 local function line(frame)
  frame:SetWordWrap(false);frame:SetNonSpaceWrap(false);frame:SetMaxLines(1)
  return frame
 end
 local function showGear(gear)
  if not gear then return "" end
  return gear.average and ("Item level "..gear.average) or "Gear shared"
 end
 local function gearTip(gear)
  if not gear then return "" end
  local lines={"Equipped items"}
  for slot,name in ipairs(B.slots)do
   local item=gear.items[slot]
   if item then lines[#lines+1]=name.." · "..(item[2] or ("Item #"..item[1])) end
  end
  return table.concat(lines,"\n")
 end

 function views.BuildForm(host)
  local f=surface(host,true)
  f.title=W.PanelHeading(f,"Your sign-up")
  f.context=label(f,"","body")
  f.roleLabel=label(f,"Role","small",true)
  f.statusLabel=label(f,"Status","small",true)
  f.role=W.Segmented(f,B.roles,function()return host.signupDraft and host.signupDraft.role end,function(value)
   if host.signupDraft and not W.Blocked()then host.signupDraft.role=value end
  end,K.roleChoiceW)
  f.status=W.Segmented(f,B.statuses,function()return host.signupDraft and host.signupDraft.status end,function(value)
   if host.signupDraft and not W.Blocked()then host.signupDraft.status=value end
  end,K.statusChoiceW)
  f.spec=editField(f,"Spec (optional)",K.specW)
  f.note=editField(f,"Note (optional)",K.signupNoteW)
  f.info=label(f,"Includes your character details, known professions and equipped gear when available.","small",true)
  f.error=label(f,"","small")
  f.save=button(f,"Save sign-up",function()
   local draft,row=host.signupDraft,current(host)
   if not draft or not row then return end
   local ok,message=client().Sign(row.id,row.key,{role=draft.role,status=draft.status,spec=f.spec:GetText(),note=f.note:GetText()})
   if ok then host.signupDraft=nil end
   result(host,ok,message)
  end,true,K.submitW)
  f.withdraw=button(f,"Withdraw sign-up",function()
   local row=current(host)
   if not row then return end
   local ok,message=client().Withdraw(row.id,row.key)
   if ok then host.signupDraft=nil end
   result(host,ok,message)
  end,false,K.waitActionW)
  f.back=button(f,"Back",function()host.signupDraft=nil;host.error=nil;refresh()end,false,K.backW)
  return f
 end
 function views.OpenForm(host,row)
  if not client().CanSign(row) then return end
  local own=client().MySignup(row)
  local o=own or client().SignupDefaults()
  host.signupDraft={role=o.role,status=o.status}
  host.error=nil
  local f=host.signupForm
  f.spec:ClearFocus();f.note:ClearFocus()
  f.spec:SetText(o.spec);f.note:SetText(o.note)
  refresh()
 end
 function views.Form(host,row,w,h)
  local f,p=host.signupForm,S.pad
  local inner=w-p-p
  local top=S.rowGap+f.title:GetStringHeight()+S.rowGap
  top=top+caption(f.context,f,p,top,inner,row.title.." · "..helpers.when(row))+S.rowGap
  for _,choice in ipairs({{f.roleLabel,f.role},{f.statusLabel,f.status}})do
   top=top+caption(choice[1],f,p,top,inner)+S.lineGap
   inline(choice[2],f,p,top,choice[2]:GetWidth())
   choice[2]:Refresh();top=top+S.buttonH+S.rowGap
  end
  f.spec:SetWidth(math.min(K.specW,inner))
  f.note:SetWidth(math.min(K.signupNoteW,inner-f.spec:GetWidth()-S.rowGap))
  local x=fieldAt(f.spec,f,p,top,f.spec:GetWidth())
  fieldAt(f.note,f,x,top,f.note:GetWidth())
  top=top+f.spec.fieldLabel:GetStringHeight()+S.lineGap+S.buttonH+S.rowGap
  top=top+caption(f.info,f,p,top,inner)+S.rowGap
  f.error:SetShown(host.error~=nil)
  if host.error then top=top+caption(f.error,f,p,top,inner,host.error)+S.rowGap end
  local open=client().CanSign(row)
  f.save:SetShown(open)
  f.withdraw:SetShown(open and client().MySignup(row)~=nil)
  x=p
  if f.save:IsShown() then x=inline(f.save,f,x,top,K.submitW) end
  if f.withdraw:IsShown() then x=inline(f.withdraw,f,x,top,K.waitActionW) end
  inline(f.back,f,x,top,K.backW)
  L.Place(f,host,0,0,w,math.min(h,top+S.buttonH+S.rowGap))
 end

 function views.BuildRoleForm(host)
  local f=surface(host,true)
  f.title=W.PanelHeading(f,"Role slots")
  f.context=label(f,"","body")
  f.info=label(f,"Blank roles share the remaining capacity. Use 0 to close a role.","small",true)
  f.error=label(f,"","small")
  f.fields={}
  for _,role in ipairs(B.roles)do f.fields[role]=editField(f,role.." slots",K.slotColumnW,"number") end
  f.save=button(f,"Save role slots",function()
   local row=current(host)
   if not row then return end
   local values={}
   for role,field in pairs(f.fields)do values[role]=field:GetText() end
   local slots,err=B.InputSlots(values,row.size)
   if err then result(host,false,err);return end
   local ok,message=client().SetRoleSlots(row.id,row.key,slots)
   if ok then host.roleDraft=nil end
   result(host,ok,message)
  end,true,K.submitW)
  f.back=button(f,"Back",function()host.roleDraft=nil;host.error=nil;refresh()end,false,K.backW)
  return f
 end
 function views.OpenRoles(host,row)
  host.roleDraft=true;host.error=nil
  local form=host.roleForm
  for role,field in pairs(form.fields)do
   field:ClearFocus();field:SetText(tostring(row.roleSlots and row.roleSlots[role] or ""))
  end
  refresh()
 end
 function views.Roles(host,row,w,h)
  local f,p=host.roleForm,S.pad
  local inner=w-p-p
  local top=S.rowGap+f.title:GetStringHeight()+S.rowGap
  top=top+caption(f.context,f,p,top,inner,row.title.." · "..helpers.when(row))+S.rowGap
  local x=p
  for _,role in ipairs(B.roles)do fieldAt(f.fields[role],f,x,top,K.slotColumnW);x=x+K.slotColumnW end
  top=top+f.fields.Tank.fieldLabel:GetStringHeight()+S.lineGap+S.buttonH+S.rowGap
  top=top+caption(f.info,f,p,top,inner)+S.rowGap
  f.error:SetShown(host.error~=nil)
  if host.error then top=top+caption(f.error,f,p,top,inner,host.error)+S.rowGap end
  x=p
  local canSave=client().CanLead(row.event) and client().Now()<row.at
  f.save:SetShown(canSave)
  if canSave then x=inline(f.save,f,x,top,K.submitW) end
  inline(f.back,f,x,top,K.backW)
  L.Place(f,host,0,0,w,math.min(h,top+S.buttonH+S.rowGap))
 end

 local function editAttendance(host,r,value)
  local row=current(host)
  if row and r then result(host,client().SetAttendance(row.id,row.key,r.name,value)) end
 end
 local function rosterList(parent,host)
  local list=W.WholeList(parent,function(owner)
   local f=create("Frame",nil,owner)
   f.heading=label(f,"","body")
   f.card=surface(f)
   local card=f.card
   card.name=line(label(card,"","body"));card.name.gameName=true
   card.response=line(label(card,"","small",true))
   card.note=line(label(card,"","small",true))
   card.gear=create("Frame",nil,card)
   card.gear.label=line(label(card.gear,"","small"))
   W.Tip(card.gear,function()return gearTip(f.entry and f.entry.gear)end)
   W.Tip(card,function()
    local r=f.entry
    local name=r.name.." · "..(r.online and "Online" or "Offline").." · "..r.rank
    local text={name,r.role.." · "..r.status}
    if r.spec~="" then text[#text+1]="Spec · "..r.spec end
    if #r.professions>0 then text[#text+1]=table.concat(r.professions,", ") end
    if r.note~="" then text[#text+1]=r.note end
    return table.concat(text,"\n")
   end)
   card.dot=W.Texture(card);card.dot:SetSize(S.dot,S.dot);W.Mask(card,card.dot)
   card.bench=button(card,"Bench",function()
    local row,r=current(host),f.entry
    if row and r then result(host,client().SetBench(row.id,row.key,r.name,not r.benched)) end
   end,false,K.benchW)
   card.attendance=W.Segmented(card,B.attendance,function()return f.entry and f.entry.attendance end,function(value)
    if not W.Blocked() then editAttendance(host,f.entry,value) end
   end,K.attendChoiceW)
   return f
  end,function(f,r,mode)
   f.entry=r.row
   f.heading:SetShown(r.group~=nil)
   local card,w=f.card,f:GetWidth()
   local inset=S.rowPad
   local top=S.zero
   if r.group then top=caption(f.heading,f,inset,S.grid,w-inset-inset,r.group)+S.grid+S.grid end
   r=r.row
   local extent=r.note~="" and K.rosterRowH or K.rosterCompactH
   local height=extent-S.rowGap
   L.Place(card,f,0,top,w,height);f:SetHeight(top+height)
   card.dot:ClearAllPoints();card.dot:SetPoint("TOPLEFT",card,"TOPLEFT",inset,-S.grid-S.grid)
   card.dot:SetVertexColor(unpack(r.online and T.color.online or T.color.locked))
   local x=inset+S.dot+S.rowGap
   local editing=mode.attendance
   card.attendance:SetShown(editing);card.bench:SetShown(not editing and mode.leader)
   card.gear:SetShown(not editing and r.gear~=nil)
   local edge=w-inset
   if editing then
    edge=edge-card.attendance:GetWidth()
    inline(card.attendance,card,edge,(height-S.buttonH)*S.half,card.attendance:GetWidth());card.attendance:Refresh()
   elseif mode.leader then
    edge=edge-K.benchW
    card.bench.label:SetText(r.benched and "Unbench" or "Bench")
    inline(card.bench,card,edge,(height-S.buttonH)*S.half,K.benchW)
   end
   if card.gear:IsShown() then
    edge=edge-K.gearW-S.rowGap
    L.Place(card.gear,card,edge,S.grid,K.gearW,T.type.body+S.grid)
    caption(card.gear.label,card.gear,0,0,K.gearW,showGear(r.gear))
   end
   local nameWidth=edge-x-S.rowGap
   caption(card.name,card,x,S.grid,nameWidth,r.name.." · "..r.level.." "..ns.Model.ClassName(r.class))
   card.name:SetTextColor(unpack(T.Class(r.class)))
   local status=r.waitlisted and ("Waitlisted · "..r.status) or r.status
   if not editing and r.attendance then status=status.." · "..r.attendance end
   local text=r.role.." · "..status..(r.spec~="" and (" · "..r.spec) or "")
   caption(card.response,card,x,S.grid+T.type.body+S.lineGap,nameWidth,text)
   local noteWidth=w-inset-x-(editing and card.attendance:GetWidth()+S.rowGap or mode.leader and K.benchW+S.rowGap or 0)
   caption(card.note,card,x,S.grid+T.type.body+T.type.small+S.lineGap+S.grid,noteWidth,r.note)
   card.note:SetShown(r.note~="")
   return top+extent
  end,function(r)return r.row.name end)
  list.endGap=S.rowGap
  return list
 end
 function views.BuildRoster(host)
  local f=surface(host)
  f.title=W.PanelHeading(f,"Roster")
  f.counts=label(f,"","small")
  f.classes=label(f,"","small",true)
  f.empty=label(f,"No sign-ups yet.","small",true)
  f.sortLabel=label(f,"Sort by","small",true)
  f.sort=W.Segmented(f,sortChoices,function()return host.signupSort or "Role" end,function(value)
   if not W.Blocked() then host.signupSort=value;refresh() end
  end,K.sortW)
  f.invite=button(f,"Invite group",function()
   local row=current(host)
   if not row then return end
   local ok,message=client().InviteGroup(row.id,row.key)
   host.rosterResult=ok and (message==0 and "No eligible online sign-ups to invite." or
    (message.." invitation"..(message==1 and "" or "s").." requested.")) or nil
   result(host,ok,message)
  end,false,K.inviteGroupW)
  f.attendance=button(f,"Attendance",function()
   host.attendanceView=not host.attendanceView;host.error=nil;host.rosterResult=nil;refresh()
  end,false,K.attendW)
  f.result=label(f,"","small")
  f.list=rosterList(f,host)
  return f
 end
 function views.Roster(host,row,y,w,h)
  local f,p=host.roster,S.pad
  local inner=w-p-p
  local a=client()
  local leader=a.CanLead(row.event)
  local started=a.Now()>=row.at
  local editing=leader and started and host.attendanceView==true
  local sort=host.signupSort or "Role"
  local data=a.RosterFor(row,sort)
  local size=#data.rows
  f.title:SetText(editing and "Attendance" or "Roster")
  local top=S.rowGap+f.title:GetStringHeight()+S.rowGap
  f.empty:SetShown(size==0);f.counts:SetShown(size>0 or row.roleSlots and next(row.roleSlots)~=nil)
  f.classes:SetShown(size>0);f.sort:SetShown(size>0);f.sortLabel:SetShown(size>0)
  f.invite:SetShown(leader and size>0 and not editing)
  f.attendance:SetShown(leader and started and size>0)
  f.attendance.label:SetText(editing and "Back to roster" or "Attendance")
  if size==0 then
   if f.counts:IsShown() then
    local caps={}
    for _,role in ipairs(B.roles)do
     if row.roleSlots[role]~=nil then caps[#caps+1]=role.." "..row.roleSlots[role] end
    end
    top=top+caption(f.counts,f,p,top,inner,table.concat(caps,"  ·  ")) + S.rowGap
   end
   top=top+caption(f.empty,f,p,top,inner)+S.rowGap
   f.list:Hide();f.result:Hide()
   L.Place(f,host,0,y,w,top)
   return
  end
  local byRole,byClass={},{}
  for _,role in ipairs(B.roles)do
   local cap=row.roleSlots and row.roleSlots[role]
   local count=data.roles[role] or 0
   byRole[#byRole+1]=role.." "..count..(cap and (" ("..(data.used[role] or 0).."/"..cap.." seated)") or "")
  end
  for class,count in pairs(data.classes)do byClass[#byClass+1]=ns.Model.ClassName(class).." "..count end
  table.sort(byClass)
  local seats=data.seated..(row.size and ("/"..row.size) or "").." seated"
  local waiting=data.waiting>0 and (" · "..data.waiting.." waitlisted") or ""
  top=top+caption(f.counts,f,p,top,inner,table.concat(byRole,"  ·  ").."  ·  "..seats..waiting)+S.grid
  top=top+caption(f.classes,f,p,top,inner,table.concat(byClass,"  ·  "))+S.rowGap
  local x=p
  local sortLabelW=K.sortLabelW
  caption(f.sortLabel,f,x,top+S.lineGap,sortLabelW)
  f.sort:Refresh();x=inline(f.sort,f,x+sortLabelW,top,f.sort:GetWidth())
  for _,control in ipairs({f.invite,f.attendance})do
   if control:IsShown() then
    if x+control:GetWidth()>w-p then x=p;top=top+S.buttonH+S.rowGap end
    x=inline(control,f,x,top,control:GetWidth())
   end
  end
  top=top+S.buttonH+S.rowGap
  f.result:SetShown(host.rosterResult~=nil)
  if host.rosterResult then top=top+caption(f.result,f,p,top,inner,host.rosterResult)+S.rowGap end
  local rows,group={}
  for _,r in ipairs(data.rows)do
   local nextGroup=r.benched and "Benched" or sort=="Role" and r.role or nil
   rows[#rows+1]={row=r,group=nextGroup~=group and nextGroup or nil}
   group=nextGroup
  end
  local maxList=h-top-S.rowGap
  f.list:SetShown(maxList>=K.rosterCompactH+T.type.body+S.grid+S.grid)
  if f.list:IsShown() then
   L.Place(f.list,f,p,top,inner,maxList)
   f.list:Refresh(rows,{leader=leader,attendance=editing},row.id..":"..row.key)
   local listH=math.min(maxList,f.list.contentExtent)
   f.list:Resize(inner,listH)
   top=top+listH+S.rowGap
  end
  L.Place(f,host,0,y,w,math.min(h,top))
 end

 function views.BuildPicker(host,onPick)
  local f=surface(host,true)
  f.title=W.PanelHeading(f,"Event templates")
  f.back=button(f,"Back",function()host.templatePicker=nil;refresh()end,false,K.backW)
  f.list=W.WholeList(f,function(owner)
   local row=button(owner,"",function()end);row.label:Hide()
   row.name=line(label(row,"","body"))
   row.meta=line(label(row,"","small",true))
   row:SetScript("OnClick",function()if not W.Blocked() and row.template then onPick(row.template) end end)
   return row
  end,function(row,r)
   row.template=r
   row:SetHeight(K.templateRowH-S.rowGap)
   local width=row:GetWidth()-S.rowPad-S.rowPad
   caption(row.name,row,S.rowPad,S.grid,width,r.title)
   local meta=r.kind.." · "..(r.repeatRule=="None" and "One time" or r.repeatRule)
   if r.size then meta=meta.." · Up to "..r.size end
   if r.roleSlots then
    for _,role in ipairs(B.roles)do
     if r.roleSlots[role]~=nil then meta=meta.." · "..role.." "..r.roleSlots[role] end
    end
   end
   caption(row.meta,row,S.rowPad,S.grid+T.type.body+S.grid,width,meta)
  end,function(row)return row.id end,K.templateRowH)
  f.list.endGap=S.rowGap
  return f
 end
 function views.Picker(host,w,h)
  local f,p=host.templates,S.pad
  local rows=client().Templates()
  local top=S.rowGap+math.max(f.title:GetStringHeight(),S.buttonH)+S.rowGap
  inline(f.back,f,w-p-K.backW,S.rowGap,K.backW)
  local listH=math.min(h-top-S.rowGap,#rows*K.templateRowH-S.rowGap)
  L.Place(f,host,0,0,w,top+listH+S.rowGap)
  L.Place(f.list,f,p,top,w-p-p,listH)
  f.list:Refresh(rows,nil,"Event templates")
 end
 return views
end
do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["CalendarSignupView.lua"]=true end
