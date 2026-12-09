local _,ns=...
local create=ns.Errors.CreateFrame
local T,W,UI,L=ns.Theme,ns.Widgets,ns.UI,ns.Layout
local S,C,D,B=T.s,ns.Calendar,ns.CalendarTime,ns.CalendarSignups
local V={}
ns.CalendarPage=V
local DAYS={"Sun","Mon","Tue","Wed","Thu","Fri","Sat"}
local Metrics=S.calendar
local WINDOW=D.upcomingDays*D.day
local function client()return ns.CalendarClient end
local function refresh()UI.Refresh()end
local function button(parent,label,fn,primary,width)
 local b=W.Button(parent,label,function()if not W.Blocked()then fn()end end,primary)
 b:SetWidth(width or S.buttonW)
 return b
end
local function surface(parent,popup)
 local f=create("Frame",nil,parent)
 if popup then
  W.PopupSurface(f,"raised")
  W.SetPopupRaised(f,true)
 else W.Surface(f,"raised")end
 return f
end
local function label(parent,text,style,muted)
 local f=W.Label(parent,text or "",style or "small",muted)
 f:SetJustifyH("LEFT");f:SetWordWrap(true);f:SetNonSpaceWrap(true)
 return f
end
local function caption(f,parent,x,y,width,text)
 if text~=nil then f:SetText(text)end
 f:ClearAllPoints();f:SetPoint("TOPLEFT",parent,"TOPLEFT",x,-y);f:SetWidth(math.max(S.pixel,width))
 local h=f:GetStringHeight()
 f:SetHeight(h)
 return h
end
local function inline(f,parent,x,y,width)
 L.Place(f,parent,x,y,width,S.buttonH)
 return x+width+S.rowGap
end
local function options(values)
 local out={}
 for i,value in ipairs(values)do out[i]={value=value,label=value}end
 return out
end
local function identity(row)return row.id..":"..(row.key or "")end
local function when(row)return D.Day(row.at+row.offset).." · "..D.Label(row.at,row.offset)end
local function description(row)
 local status=client().Status(row.event)
 return row.kind.." · "..row.event.organiser.." · "..status
end
local function ruleText(row)
 local text=row.repeatRule=="Monthly"and "Monthly · same date, or the month's last day"or row.repeatRule
 if row.ends then text=text.." · through "..D.InputDate(row.ends)end
 if row.moved then text=text.." · this occurrence edited"end
 return text
end
local function editField(parent,heading,width,kind)
 local field=W.Field(parent,width,kind)
 local title=label(parent,heading,"small",true)
 field.fieldLabel=title
 return field
end
local function fieldAt(field,parent,x,y,width)
 local h=caption(field.fieldLabel,parent,x,y,width)
 return inline(field,parent,x,y+h+S.lineGap,field:GetWidth())
end
local function statusResult(host,ok,message)
 host.error=not ok and message or nil
 if ok then host.editorState=nil;host.selection=nil;host.confirm=nil end
 refresh()
end
local function openRow(host,row)
 host.selection={id=row.id,key=row.key};host.editorState=nil;host.confirm=nil;host.error=nil
 host.signupDraft=nil;host.attendanceView=nil;host.rosterResult=nil;host.roleDraft=nil;host.detailResult=nil
 refresh()
end
local function stopEditing(host)
 host.editorState=nil;host.confirm=nil;host.error=nil
 refresh()
end
local function leaveDetail(host)
 host.selection=nil;host.signupDraft=nil;host.attendanceView=nil;host.rosterResult=nil;host.roleDraft=nil;host.detailResult=nil
 stopEditing(host)
end
local function current(host)
 local k=host.selection
 local e=k and client().Event(k.id)
 return e and C.GetOccurrence(e,k.key)or nil
end

local SignView=ns.CalendarSignupView and ns.CalendarSignupView.New({
 button=button,label=label,caption=caption,inline=inline,surface=surface,fieldAt=fieldAt,
 editField=editField,current=current,refresh=refresh,when=when,
})
local function quickSign(host,row)
 local ok,message=client().Sign(row.id,row.key)
 host.error=not ok and message or nil
 if not ok and not host.selection then openRow(host,row);host.error=message end
 refresh()
end

local function buildEventList(parent,onPick,host)
 local cellHeighteight=Metrics.eventRowH
 local list=W.WholeList(parent,function(owner)
  local row=button(owner,"",function()end)
  -- Set once per row: the handler reads the row's current record.
  row:SetScript("OnClick",function(self)if self.entry and not W.Blocked()then onPick(self.entry)end end)
  row:SetHeight(cellHeighteight-S.rowGap);row.label:Hide()
  row.title=label(row,"","body");row.time=label(row,"","small");row.meta=label(row,"","small",true)
  if host and SignView then
   row.quick=button(row,"Sign up",function()
    local event=row.entry
    if not event then return end
    if client().MySignup(event) then onPick(event);SignView.OpenForm(host,event)
    else quickSign(host,event)end
   end,false,Metrics.quickSignW)
   W.Tip(row.quick,function()
    return row.entry and client().MySignup(row.entry) and "Edit your sign-up." or "Sign up with your character details and equipped gear."
   end)
  end
  return row
 end,function(row,r,quick)
  local w=row:GetWidth()-S.rowPad-S.rowPad
  row.entry=r
  if row.quick then
   local show=quick and client().CanSign(r)
   row.quick:SetShown(not not show)
   if show then
    local own=client().MySignup(r)
    row.quick.label:SetText(own and (own.benched and "Benched"or own.waitlisted and "Waitlisted"or own.status)or "Sign up")
    inline(row.quick,row,row:GetWidth()-S.rowPad-Metrics.quickSignW,S.pad,Metrics.quickSignW)
    w=w-Metrics.quickSignW-S.rowGap
   end
  end
  local y=S.lineGap
  y=y+caption(row.title,row,S.rowPad,y,w,r.title)+S.lineGap
  y=y+caption(row.time,row,S.rowPad,y,w,when(r))+S.lineGap
  caption(row.meta,row,S.rowPad,y,w,description(r))
 end,identity,cellHeighteight)
 list.endGap=S.rowGap
 return list,cellHeighteight
end
local function makeListPanel(parent,headline,onPick,host)
 local panel=surface(parent)
 panel.title=W.PanelHeading(panel,headline)
 panel.empty=label(panel,"","small",true)
 panel.list,panel.cellHeighteight=buildEventList(panel,onPick,host)
 return panel
end
local function listPanel(panel,x,y,w,h,rows,subject,empty)
 local top=S.rowGap+panel.title:GetStringHeight()+S.rowGap
 local height=#rows==0 and (top+T.type.small+S.pad)or math.min(h,top+#rows*panel.cellHeighteight+S.rowGap)
 L.Place(panel,panel:GetParent(),x,y,w,height)
 local wide=w-S.pad-S.pad
 panel.empty:SetShown(#rows==0);panel.list:SetShown(#rows>0)
 if #rows==0 then caption(panel.empty,panel,S.pad,top,wide,empty)
 else
  L.Place(panel.list,panel,S.pad,top,wide,height-top-S.rowGap)
  panel.list:Refresh(rows,subject=="Upcoming",subject)
 end
 return height
end

local function chipLabel(chip,slot,x,y,w,text)
 local f=chip[slot]
 -- The full text is available in the tooltip and in the event detail.
 f:SetText(text)
 while f:GetStringWidth()>w and text~=""do
  local shorter=text:gsub("([\1-\127\194-\244][\128-\191]*)$","")
  text=shorter==text and ""or shorter
  f:SetText(text.."…")
 end
 return caption(f,chip,x,y,w)
end
local function makeChip(parent,click)
 local chip=button(parent,"",click)
 chip.label:Hide()
 chip.title=label(chip,"","small")
 chip.server=label(chip,"","small",true);chip.localTime=label(chip,"","small",true)
 chip.server:SetFont(T.font.display,Metrics.chipTimeSize,"");chip.localTime:SetFont(T.font.display,Metrics.chipTimeSize,"")
 chip.title:SetWordWrap(false);chip.title:SetNonSpaceWrap(false)
 chip.server:SetWordWrap(false);chip.server:SetNonSpaceWrap(false)
 chip.localTime:SetWordWrap(false);chip.localTime:SetNonSpaceWrap(false)
 chip:SetClipsChildren(true)
 return chip
end
local function buildMonth(host)
 local m=surface(host)
 m.days={}
 for i,day in ipairs(DAYS)do m.days[i]=label(m,day,"small",true);m.days[i]:SetJustifyH("CENTER")end
 m.cells={}
 for i=1,D.weekdays*Metrics.monthWeeks do
  local cell=surface(m)
  cell.number=label(cell,"","small")
  cell.today=W.FocusRing(cell)
  -- A day's event chips are made the first time that day has an event to show.
  cell.chips={}
  cell.more=button(cell,"",function()host.day=cell.day;host.selection=nil;refresh()end)
  m.cells[i]=cell
 end
 return m
end
local function month(host,y,width,height,year,month,today)
 local m=host.month
 local start=D.Civil(year,month,1)
 local days=D.Days(year,month)
 local _,_,_,_,_,weekday=D.Parts(start)
 local weeks=math.ceil((weekday-1+days)/D.weekdays)
 local grouped={}
 for _,row in ipairs(client().Rows(start,start+days*D.day,"month"))do
  local key=math.floor((row.at+row.offset)/D.day)*D.day
  local rows=grouped[key]or {};rows[#rows+1]=row;grouped[key]=rows
 end
 L.Place(m,host,0,y,width,height)
 local column=(width-S.pad-S.pad-S.grid*(D.weekdays-1))/D.weekdays
 local top=S.rowGap+T.type.small+S.rowGap
 local cellHeight=(height-top-S.pad-(weeks-1)*S.grid)/weeks
 for i,day in ipairs(m.days)do caption(day,m,S.pad+(i-1)*(column+S.grid),S.rowGap,column)end
 for i,cell in ipairs(m.cells)do
  local num=i-weekday+1
  local shown=i<=weeks*D.weekdays
  cell:SetShown(shown)
  if shown then
   local day=start+(num-1)*D.day
   local valid=num>=1 and num<=days
   local x=S.pad+(i-1)%D.weekdays*(column+S.grid)
   local cy=top+math.floor((i-1)/D.weekdays)*(cellHeight+S.grid)
   L.Place(cell,m,x,cy,column,cellHeight)
   cell.today:SetShown(valid and day==today)
   cell.number:SetTextColor(unpack(day==today and T.accent[2]or T.color.text))
   local nowText=valid and (num..(day==today and " · Today"or ""))or ""
   local numberH=caption(cell.number,cell,S.grid,S.grid,column-S.grid-S.grid,nowText)
   cell.day=day
   local rows=grouped[day]or {}
   local first=S.grid+numberH+S.pixel
   local chipH=T.type.small+Metrics.chipTimeSize+Metrics.chipTimeSize+S.pixel+S.pixel
   local moreH=Metrics.moreH
   local fit=math.min(Metrics.chipsPerDay,math.max(0,math.floor((cellHeight-first-S.grid)/(chipH+S.grid))))
   if #rows>fit then fit=math.min(fit,math.max(0,math.floor((cellHeight-first-moreH-S.grid)/(chipH+S.grid))))end
   for j=S.indexBase,Metrics.chipsPerDay do
    local row=j<=fit and rows[j]or nil
    local b=cell.chips[j]
    if row and not b then
     local chip
     chip=makeChip(cell,function()if chip.entry then openRow(host,chip.entry)end end)
     cell.chips[j]=chip;b=chip
    end
    if b then b.entry=row;b:SetShown(row~=nil)end
    if row then
     L.Place(b,cell,S.grid,first+(j-1)*(chipH+S.grid),column-S.grid-S.grid,chipH)
     local w=b:GetWidth()-S.grid-S.grid
     local kind=row.event.status
     local status=(kind=="pending"or kind=="declined"or kind=="cancelled"or kind=="private")and (client().Status(row.event).." · ")or ""
     local textH=chipLabel(b,"title",S.grid,S.pixel,w,status..row.title)
     local serverH=chipLabel(b,"server",S.grid,S.pixel+textH,w,D.ServerLabel(row.at,row.offset))
     chipLabel(b,"localTime",S.grid,S.pixel+textH+serverH,w,D.LocalLabel(row.at,row.at+row.offset,true))
     W.Tip(b,status..row.title.."\n"..when(row))
    end
   end
   local hidden=#rows-fit
   cell.more:SetShown(hidden>0)
   if hidden>0 then
    cell.more.label:SetText("+"..hidden.." more")
    L.Place(cell.more,cell,S.grid,math.min(cellHeight-moreH-S.grid,first+fit*(chipH+S.grid)),column-S.grid-S.grid,moreH)
   end
  end
 end
end

local function formValues(state,form)
 local v={kind=state.kind,repeatRule=state.mode=="one"and "None"or state.repeatRule}
 for k,f in pairs(form.fields)do v[k]=f:GetText()end
 if form.roleFields and state.mode~="private" then
  v.roleSlots={}
  for role,field in pairs(form.roleFields)do v.roleSlots[role]=field:GetText()end
 end
 return v
end
local function timePreview(host,form)
 local state=host.editorState
 if not state then return end
 local day=D.ParseDate(form.fields.day:GetText())
 local clock=D.ParseClock(form.fields.clock:GetText())
 form.preview:SetText(day and clock and state.offset and D.Label(day+clock-state.offset,state.offset)or
  (state.offset and "Use YYYY-MM-DD and 24-hour HH:MM."or "Server calendar time is unavailable."))
end
local function memberList(parent,activate)
 local list=W.WholeList(parent,function(owner)
  local r=activate and button(owner,"",function()end)or surface(owner)
  if not r.label then r.label=label(r,"","small");r.label:SetPoint("LEFT",S.pad,S.zero)end
  if activate then
   r.mark=W.Symbol(r,"check");r.mark:SetPoint("LEFT",S.rowPad,S.zero)
  end
  r:SetHeight(S.buttonH)
  return r
 end,function(r,v)
  r.label:SetText(v.text or v.name)
  if activate then
   r.mark:SetShown(not not v.selected)
   r:SetScript("OnClick",function()if not W.Blocked()then activate(v)end end)
  end
 end,function(row)return row.name end,S.buttonH+S.grid)
 list.endGap=S.grid
 return list
end
local function buildEditor(host)
 local f=surface(host,true)
 f.title=W.PanelHeading(f,"New event")
 f.context=label(f,"","small",true)
 f.fields={}
 for _,spec in ipairs({
  {"title","Title",Metrics.titleW},{"day","Date (server)",Metrics.dateW},{"clock","Start (server)",Metrics.timeW},{"duration","Duration (min)",Metrics.durationLabelW,"number"},
  {"size","Max size",Metrics.sizeLabelW,"number"},{"ends","End date (optional)",Metrics.dateW},
 })do f.fields[spec[1]]=editField(f,spec[2],spec[3],spec[4])end
 if B then
  f.roleFields={}
  for _,role in ipairs(B.roles)do f.roleFields[role]=editField(f,role.." slots",Metrics.slotColumnW,"number")end
 end
 f.fields.notes,f.notesView=W.CopyField(f,Metrics.titleW,Metrics.notesH)
 f.fields.notes.fieldLabel=label(f,"Description or notes","small",true)
 f.kindLabel=label(f,"Event type","small",true)
 f.kindChoice=W.MenuChoice(f,options(C.types),function()return host.editorState and host.editorState.kind end,function(value)
  host.editorState.kind=value
 end,Metrics.kindW)
 f.repeatLabel=label(f,"Repeats","small",true)
 f.repeatRule=W.MenuChoice(f,options(C.repeats),function()return host.editorState and host.editorState.repeatRule end,function(value)
  host.editorState.repeatRule=value;refresh()
 end,Metrics.repeatW)
 W.SetPopupRaised(f.kindChoice.menu,false)
 W.SetPopupRaised(f.repeatRule.menu,false)
 f.preview=label(f,"","small",true)
 for _,key in ipairs({"day","clock"})do f.fields[key]:HookScript("OnTextChanged",function()timePreview(host,f)end)end
 f.invite=surface(f)
 f.invite.title=W.PanelHeading(f.invite,"Invite guild members")
 f.invite.filter=editField(f.invite,"Search roster",Metrics.searchW)
 f.invite.filter:HookScript("OnTextChanged",function()if f.invite:IsVisible()and host.editorState then refresh()end end)
 f.invite.selected=label(f.invite,"","small",true)
 f.invite.empty=label(f.invite,"No members match.","small",true)
 f.invite.list=memberList(f.invite,function(v)
  local selected=host.editorState.invitees
  selected[v.name]=not selected[v.name]or nil
  refresh()
 end)
 f.feedback=label(f,"","small")
 f.submit=button(f,"Save event",function()
  local state=host.editorState
  local values=formValues(state,f)
  local v,err=C.Input(values,state.offset)
  if not v then statusResult(host,false,err);return end
  local ok,message
  if state.row then
   local row=state.row
   ok,message=client().Change(row.id,row.event.rev,state.mode,v,row.key)
  else
   ok,message=client().Create(v,state.mode=="private",state.invitees)
  end
  statusResult(host,ok,message)
 end,true,Metrics.submitW)
 f.back=button(f,"Back",function()
  if host.editorState and host.editorState.template then host.templatePicker=true end
  stopEditing(host)
 end,false,Metrics.previousW)
 if B then
  f.saveTemplate=button(f,"Save template",function()
   local state=host.editorState
   local values=formValues(state,f)
   values.size=tonumber(values.size);values.duration=tonumber(values.duration)
   local slots,err=B.InputSlots(values.roleSlots or {},values.size)
   if err then statusResult(host,false,err);return end
   values.roleSlots=slots
   local ok,msg=client().SaveTemplate(values,state.template)
   if ok then host.editorState=nil;host.templatePicker=true;host.error=nil;refresh()
   else statusResult(host,false,msg)end
  end,false,Metrics.templateSaveW)
 end
 return f
end
local editorTitles={create="New event",propose="Propose event",private="Personal invitation",approve="Edit and approve",
 edit="Edit proposal",one="Edit this occurrence",future="Edit all future events"}
local editorActions={create="Create event",propose="Send proposal",private="Send invitation",approve="Approve event"}
local function startEditor(host,mode,row,template)
 local a=client()
 local offset=row and row.offset or a.Offset()
 local now=a.Now()+(offset or 0)
 local today=math.floor(now/D.day)*D.day
 local shown=host.year and D.Civil(host.year,host.monthIndex,1)
 local selected=host.day or math.max(today,shown or today)
 local stamp=row and row.at+row.offset or selected+D.defaultStart
 if not row and not host.day and stamp<=now then stamp=stamp+D.day end
 local source=row or template or {}
 local state={mode=mode,row=row,offset=offset,kind=source.kind or "Raid",repeatRule=source.repeatRule or "None",invitees={},
  template=template and template.id}
 host.editorState=state;host.confirm=nil;host.error=nil;host.templatePicker=nil
 local f=host.editor
 local draft={title=source.title or "",notes=source.notes or "",duration=source.duration or "",
  size=source.size or "",day=D.InputDate(stamp),clock=D.InputClock(stamp),ends=row and row.ends and D.InputDate(row.ends)or ""}
 for k,v in pairs(draft)do
  f.fields[k]:ClearFocus();f.fields[k]:SetText(tostring(v))
 end
 if f.roleFields then
  for role,field in pairs(f.roleFields)do
   field:ClearFocus();field:SetText(tostring(source.roleSlots and source.roleSlots[role] or ""))
  end
 end
 f.invite.filter:SetText("")
 f.kindChoice:Refresh();f.repeatRule:Refresh()
 timePreview(host,f)
 refresh()
end
local function renderPicker(host,f,x,y,w,h)
 local selected,roster=host.editorState.invitees,client().Roster()
 L.Place(f,host.editor,x,y,w,h)
 local q=f.filter:GetText():lower()
 local rows,n={},S.zero
 for name in pairs(roster)do
  if name~=ns.Sync.me and (name:lower():find(q,1,true)or selected[name])then
   rows[#rows+1]={name=name,selected=selected[name]}
  end
 end
 for _ in pairs(selected)do n=n+1 end
 table.sort(rows,function(a,b)
  if selected[a.name]~=selected[b.name]then return selected[a.name]==true end
  return a.name<b.name
 end)
 local p=S.pad
 local top=S.rowGap+f.title:GetStringHeight()+S.rowGap
 f.filter:SetWidth(math.min(w-p-p,Metrics.searchW))
 local fl=caption(f.filter.fieldLabel,f,p,top,w-p-p)
 inline(f.filter,f,p,top+fl+S.lineGap,f.filter:GetWidth())
 top=top+fl+S.lineGap+S.buttonH+S.rowGap
 top=top+caption(f.selected,f,p,top,w-p-p,n.." selected")+S.rowGap
 f.empty:SetShown(#rows==0);f.list:SetShown(#rows>0)
 if #rows==0 then caption(f.empty,f,p,top,w-p-p)
 else
  L.Place(f.list,f,p,top,w-p-p,h-top-p)
  f.list:Refresh(rows,nil,"Invitees")
 end
end
local function layoutEditor(host,f,x,y,w,h)
 local state=host.editorState
 local p=S.pad
 local personal=state.mode=="private"
 local side=personal and math.min(Metrics.inviteW,w*Metrics.inviteShare)or 0
 local main=w-p-p-(personal and side+S.pad or 0)
 local currentRights=client().Rights()
 f.title:SetText(editorTitles[state.mode])
 f.submit.label:SetText(editorActions[state.mode]or "Save changes")
 local organiser=state.row and state.row.event.organiser or ns.Sync.me
 local heading=state.mode=="propose"and "An officer will review your proposal."or
  state.mode=="private"and "Visible to you and the guild members you invite."or ""
 local top=S.rowGap+f.title:GetStringHeight()+S.rowGap
 top=top+caption(f.context,f,p,top,main,"Organiser · "..organiser..(heading~=""and (" · "..heading)or ""))+S.rowGap
 local fields=f.fields
 fields.title:SetWidth(math.min(Metrics.titleW,main-Metrics.kindW-S.pad))
 local nextX=fieldAt(fields.title,f,p,top,fields.title:GetWidth())
 local kh=caption(f.kindLabel,f,nextX,top,Metrics.kindW)
 inline(f.kindChoice,f,nextX,top+kh+S.lineGap,Metrics.kindW)
 local step=kh+S.lineGap+S.buttonH+S.rowGap
 top=top+step
 nextX=fieldAt(fields.day,f,p,top,Metrics.dateW)
 nextX=fieldAt(fields.clock,f,nextX,top,Metrics.timeW)
 fieldAt(fields.duration,f,nextX,top,Metrics.durationLabelW)
 fieldAt(fields.size,f,nextX+Metrics.durationColumnW,top,Metrics.sizeLabelW)
 top=top+step
 top=top+caption(f.preview,f,p,top,main)+S.rowGap
 local repeating=state.mode~="one"
 local endVisible=repeating and state.repeatRule~="None"
 f.repeatLabel:SetShown(repeating);f.repeatRule:SetShown(repeating)
 fields.ends:SetShown(endVisible);fields.ends.fieldLabel:SetShown(endVisible)
 if repeating then
  local rh=caption(f.repeatLabel,f,p,top,Metrics.repeatW)
  local rx=inline(f.repeatRule,f,p,top+rh+S.lineGap,Metrics.repeatW)
  if endVisible then fieldAt(fields.ends,f,rx,top,Metrics.endLabelW)end
  top=top+step
 end
 if f.roleFields then
  local slots=not personal and (currentRights.Review or currentRights.Create)
   and not (state.mode=="one" and state.row and state.row.roleOverride)
  local slotX=p
  for _,role in ipairs(B.roles)do
   local field=f.roleFields[role]
   field:SetShown(not not slots);field.fieldLabel:SetShown(not not slots)
   if slots then fieldAt(field,f,slotX,top,Metrics.slotColumnW);slotX=slotX+Metrics.slotColumnW end
  end
  if slots then top=top+step end
 end
 local nh=caption(fields.notes.fieldLabel,f,p,top,main)
 L.Place(f.notesView,f,p,top+nh+S.lineGap,main,Metrics.notesH);f.notesView:Layout()
 top=top+nh+S.lineGap+Metrics.notesH+S.rowGap
 if host.error then top=top+caption(f.feedback,f,p,top,main,host.error)+S.rowGap end
 f.feedback:SetShown(host.error~=nil)
 local width=f.submit:GetWidth()
 inline(f.submit,f,p,top,width)
 local after=inline(f.back,f,p+width+S.rowGap,top,Metrics.previousW)
 if f.saveTemplate then
  f.saveTemplate:SetShown(state.template~=nil and currentRights.Review==true)
  if f.saveTemplate:IsShown()then inline(f.saveTemplate,f,after,top,Metrics.templateSaveW)end
 end
 local canSave=state.row and client().CanEdit(state.row.event)or
  (not state.row and ((personal and currentRights.Invite)or (state.mode=="create"and currentRights.Create)or
   (state.mode=="propose"and currentRights.Propose)))
 f.submit:SetShown(not not canSave)
 local needed=top+S.buttonH+S.rowGap
 L.Place(f,host,x,y,w,math.min(h,needed))
 f.invite:SetShown(personal)
 if personal then renderPicker(host,f.invite,p+main+p,S.pad,side,needed-S.pad-S.pad)end
end

local function buildDetail(host,parent)
 local p=surface(parent)
 p.title=W.PanelHeading(p,"Event")
 p.summary=label(p,"","small")
 p.meta=label(p,"","small",true)
 p.recur=label(p,"","small",true)
 p.notes=label(p,"","body")
 p.reason=label(p,"","small")
 p.answerTitle=label(p,"Invited members","body")
 p.answers=memberList(p)
 p.error=label(p,"","small")
 p.actions={}
 local function action(name,fn,primary,width)
  p.actions[name]=button(p,name,fn,primary,width)
 end
 local function change(name,reason)
  local r=current(host)
  if not r then return end
  statusResult(host,client().Change(r.id,r.event.rev,name,nil,r.key,reason))
 end
 action("Approve",function()change("approve")end,true,Metrics.approveW)
 action("Edit then approve",function()startEditor(host,"approve",current(host))end,false,Metrics.reviseW)
 action("Decline",function()host.confirm="decline";host.error=nil;p.confirm.field:SetText("");refresh()end,false,Metrics.declineW)
 action("Edit proposal",function()startEditor(host,"edit",current(host))end,true,Metrics.proposalW)
 action("Edit event",function()
  local r=current(host)
  if not r then return end
  if r.repeatRule=="None"then startEditor(host,"one",r)else host.confirm="edit";host.error=nil;refresh()end
 end,false,Metrics.approveW)
 action("Skip occurrence",function()host.confirm="skip";host.error=nil;refresh()end,false,Metrics.skipW)
 action("Cancel event",function()host.confirm="cancel";host.error=nil;refresh()end,false,Metrics.cancelW)
 action("Back",function()leaveDetail(host)end,false,Metrics.backW)
 if SignView then
  action("Sign up",function()local row=current(host);if row then quickSign(host,row)end end,true,Metrics.quickSignW)
  W.Tip(p.actions["Sign up"],"Sign up with your character details and equipped gear.")
  action("Sign-up options",function()local row=current(host);if row then SignView.OpenForm(host,row)end end,false,Metrics.signupChoiceW)
  action("Role slots",function()local row=current(host);if row then SignView.OpenRoles(host,row)end end,false,Metrics.quickSignW)
  action("Save template",function()
   local row=current(host)
   if not row then return end
   local ok,msg=client().SaveTemplate(row)
   host.error=not ok and msg or nil
   host.detailResult=ok and "Event template saved."or nil
   refresh()
  end,false,Metrics.templateSaveW)
 end
 local cf=surface(p,true)
 p.confirm=cf
 cf.prompt=W.PanelHeading(cf,"")
 cf.field=editField(cf,"Decline reason",Metrics.inviteW)
 cf.apply=button(cf,"",function()change(host.confirm,cf.field:GetText())end,true,Metrics.confirmW)
 cf.one=button(cf,"This one",function()startEditor(host,"one",current(host))end,true,Metrics.scopeW)
 cf.future=button(cf,"All future",function()startEditor(host,"future",current(host))end,false,Metrics.scopeW)
 cf.undo=button(cf,"Back",function()host.confirm=nil;host.error=nil;refresh()end,false,Metrics.backW)
 p.reply=W.Segmented(p,C.answers,function()local row=current(host);local a=row and client().AnswerFor(row.event);return a and a.value end,function(value)
  if W.Blocked()then return end
  local row=current(host)
  if row then
   local ok,msg=client().Answer(row.id,value)
   host.error=not ok and msg or nil;refresh()
  end
 end,Metrics.answerW)
 return p
end
local function details(host,p,row,x,y,w,h,review)
 local a=client()
 local p0=S.pad
 local inner=w-p0-p0
 local top=S.rowGap
 if not row then
  p.title:SetText("Event details");p.title:SetWidth(inner)
  top=top+p.title:GetStringHeight()+S.rowGap
  top=top+caption(p.summary,p,p0,top,inner,"Select a proposal to review.")
  for _,f in ipairs({p.meta,p.recur,p.notes,p.reason,p.error,p.reply,p.confirm,p.answers,p.answerTitle})do f:Hide()end
  for _,b in pairs(p.actions)do b:Hide()end
  L.Place(p,p:GetParent(),x,y,w,top+S.rowGap)
  return
 end
 local e=row.event
 local rights=a.Rights()
 local actionNames={}
 p.title:SetText(row.title)
 p.title:SetWidth(inner);p.title:SetWordWrap(true);p.title:SetNonSpaceWrap(true)
 top=top+p.title:GetStringHeight()+S.rowGap
 local meta=description(row)
 if row.duration then meta=meta.." · "..row.duration.." min"end
 if row.size then meta=meta.." · Up to "..row.size end
 if SignView and e.status=="live" then
  local own=a.MySignup(row)
  if own then meta=meta.." · Your sign-up: "..a.SignupStatus(row)end
 end
 local function add(f,value)
  f:SetShown(value~=nil and value~="")
  if f:IsShown()then top=top+caption(f,p,p0,top,inner,value)+S.rowGap end
 end
 add(p.summary,when(row));add(p.meta,meta)
 add(p.recur,row.repeatRule~="None"and ruleText(row)or nil)
 add(p.notes,row.notes)
 add(p.reason,e.reason~=""and ("Reason · "..e.reason)or nil)
 add(p.error,host.error or host.detailResult)
 local organiser=a.IsOrganiser(e)
 local confirming=host.confirm~=nil
 local showReply=e.status=="private"and not organiser
 p.reply:SetShown(showReply);p.reply:Refresh()
 if showReply then
  L.Place(p.reply,p,p0,top,p.reply:GetWidth(),S.buttonH)
  top=top+S.buttonH+S.rowGap
 end
 if not confirming then
  if e.status=="pending"and review and rights.Review then actionNames={"Approve","Edit then approve","Decline"}
  elseif e.status=="pending"and organiser and a.CanEdit(e)then actionNames={"Edit proposal"}
  elseif e.status=="live"and a.CanEdit(e)then
   actionNames={"Edit event","Cancel event"}
   if row.repeatRule~="None"then table.insert(actionNames,S.officerSecond,"Skip occurrence")end
  end
  if SignView and not review and e.status=="live"then
   if a.CanSign(row)then
    local own=a.MySignup(row)
    p.actions["Sign-up options"].label:SetText(own and "Edit sign-up"or "Sign-up options")
    table.insert(actionNames,1,"Sign-up options")
    if not own then table.insert(actionNames,1,"Sign up")end
   end
   if a.Now()<row.at and a.CanLead(e) and (not a.CanEdit(e) or row.roleOverride) then
    actionNames[#actionNames+1]="Role slots"
   end
   if rights.Review then actionNames[#actionNames+1]="Save template"end
  end
  if not review then actionNames[#actionNames+1]="Back"end
 end
 for _,b in pairs(p.actions)do b:Hide()end
 local bx=p0
 for _,name in ipairs(actionNames)do
  local b=p.actions[name];b:Show()
  if bx+b:GetWidth()>w-p0 then bx=p0;top=top+S.buttonH+S.rowGap end
  bx=inline(b,p,bx,top,b:GetWidth())
 end
 if #actionNames>0 then top=top+S.buttonH+S.rowGap end
 p.confirm:SetShown(confirming)
 if confirming then
  local cf=p.confirm
  local mode=host.confirm
  cf.prompt:SetText(({edit="Which occurrences should change?",skip="Skip this occurrence?",cancel="Cancel the event?",decline="Decline proposal"})[mode])
  cf.field:SetShown(mode=="decline");cf.field.fieldLabel:SetShown(mode=="decline")
  cf.apply:SetShown(mode~="edit");cf.one:SetShown(mode=="edit");cf.future:SetShown(mode=="edit")
  local top2=S.rowGap+cf.prompt:GetStringHeight()+S.rowGap
  if mode=="decline"then
   cf.field:SetWidth(math.min(Metrics.declineFieldW,inner-S.pad-S.pad))
   fieldAt(cf.field,cf,S.pad,top2,cf.field:GetWidth())
   top2=top2+cf.field.fieldLabel:GetStringHeight()+S.lineGap+S.buttonH+S.rowGap
  end
  local cx=S.pad
  if mode=="edit"then
   cx=inline(cf.one,cf,cx,top2,Metrics.scopeW);cx=inline(cf.future,cf,cx,top2,Metrics.scopeW)
  else
   cf.apply.label:SetText(({skip="Skip occurrence",cancel="Cancel event",decline="Decline"})[mode])
   cx=inline(cf.apply,cf,cx,top2,Metrics.confirmW)
  end
  inline(cf.undo,cf,cx,top2,Metrics.backW)
  local box=top2+S.buttonH+S.rowGap
  L.Place(cf,p,p0,top,inner,box);top=top+box+S.rowGap
 end
 local showAnswers=e.status=="private"and organiser
 p.answers:SetShown(showAnswers);p.answerTitle:SetShown(showAnswers)
 if showAnswers then
  local entries={}
  for name in pairs(e.invitees)do
   local answer=a.AnswerFor(e,name)
   local text=answer and ({Accept="Accepted",Tentative="Tentative",Decline="Declined"})[answer.value]or "Awaiting reply"
   entries[#entries+1]={name=name,text=name.." · "..text}
  end
  table.sort(entries,function(a,b)return a.name<b.name end)
  top=top+caption(p.answerTitle,p,p0,top,inner)+S.rowGap
  local listH=math.min(h-top-S.rowGap,#entries*(S.buttonH+S.grid))
  L.Place(p.answers,p,p0,top,inner,listH)
  p.answers:Refresh(entries,nil,e.id);top=top+listH+S.rowGap
 end
 L.Place(p,p:GetParent(),x,y,w,math.min(h,top))
end

function V.Jump(row)
 if UI.SelectPage("calendar")and row then openRow(UI.built.calendar,row)end
end
function V.Build(host)
 host.view="Month"
 host.toolbar=create("Frame",nil,host)
 host.views=W.Segmented(host.toolbar,{"Month","Upcoming"},function()return host.view end,function(view)
  host.view=view;host.day=nil;leaveDetail(host)
 end,Metrics.navW)
 host.new=button(host.toolbar,"New event",function()startEditor(host,client().Rights().Create and "create"or "propose")end,true,Metrics.openW)
 host.personal=button(host.toolbar,"Personal invite",function()startEditor(host,"private")end,false,Metrics.inviteButtonW)
 host.period=create("Frame",nil,host)
 host.prev=button(host.period,"Previous",function()host.year,host.monthIndex=D.AddMonth(host.year,host.monthIndex,-1);host.day=nil;refresh()end,false,Metrics.previousW)
 host.next=button(host.period,"Next",function()host.year,host.monthIndex=D.AddMonth(host.year,host.monthIndex,1);host.day=nil;refresh()end,false,Metrics.dayNavW)
 host.today=button(host.period,"Today",function()host.year=nil;host.day=nil;refresh()end,false,Metrics.dayNavW)
 host.back=button(host.period,"Back to month",function()host.day=nil;refresh()end,false,Metrics.backToMonthW)
 host.heading=label(host.period,"","title")
 host.month=buildMonth(host)
 host.list=makeListPanel(host,"Upcoming events",function(row)openRow(host,row)end,host)
 host.detail=buildDetail(host,host)
 host.editor=buildEditor(host)
 if SignView then
  host.templateButton=button(host.toolbar,"Event templates",function()host.templatePicker=true;refresh()end,false,Metrics.templateW)
  host.templates=SignView.BuildPicker(host,function(template)
   local rights=client().Rights()
   startEditor(host,rights.Create and "create"or "propose",nil,template)
  end)
  host.signupForm=SignView.BuildForm(host)
  host.roleForm=SignView.BuildRoleForm(host)
  host.roster=SignView.BuildRoster(host)
 end
 host:SetScript("OnHide",function()
  host.editorState=nil;host.selection=nil;host.confirm=nil;host.error=nil
  host.signupDraft=nil;host.templatePicker=nil;host.attendanceView=nil;host.rosterResult=nil;host.roleDraft=nil;host.detailResult=nil;host.deadline=nil
 end)
end
function V.Render(host)
 local a=client()
 local w,h=host:GetWidth(),host:GetHeight()
 local active=a and a.Ready()
 local scope=ns.DB and ns.DB.activeGuild
 if scope~=host.guild or host.calendarClient~=a then
  host.guild=scope;host.calendarClient=a;host.selection=nil;host.editorState=nil;host.confirm=nil;host.error=nil;host.year=nil;host.day=nil
  host.signupDraft=nil;host.templatePicker=nil;host.attendanceView=nil;host.rosterResult=nil;host.roleDraft=nil;host.detailResult=nil;host.deadline=nil
 end
 local row=active and current(host)
 local editor=active and host.editorState~=nil
 local picking=SignView and active and host.templatePicker and not editor and a.Rights().Review
 local signing=SignView and row and host.signupDraft and not editor
 local settingSlots=SignView and row and host.roleDraft and not editor
 local showDetail=row and not editor and not signing and not settingSlots
 local start=row and row.event.status=="live" and row.at
 if not start then host.deadline=nil end
 if start and a.Now()<start and (not host.deadline or host.deadline.time~=start) then
  local ticket={time=start,client=a}
  host.deadline=ticket
  ns.Errors.Timer.After(math.min(D.day,math.max(S.indexBase,start-a.Now())),function()
   if host.deadline~=ticket then return end
   host.deadline=nil
   if host:IsVisible() and host.calendarClient==ticket.client then refresh() end
  end)
 end
 local roster=SignView and showDetail and row.event.status=="live" and not host.confirm
 local browsing=active and not editor and not row and not picking
 host.editor:SetShown(not not editor)
 host.detail:SetShown(not not showDetail)
 if SignView then
  host.signupForm:SetShown(not not signing);host.roleForm:SetShown(not not settingSlots);host.templates:SetShown(not not picking);host.roster:SetShown(not not roster)
 end
 host.toolbar:SetShown(not not browsing)
 host.period:SetShown(not not (browsing and host.view=="Month"))
 host.month:SetShown(not not (browsing and host.view=="Month"and not host.day))
 host.list:SetShown(not active or not not (browsing and (host.view=="Upcoming"or host.day)))
 host.layoutPanels={}
 for _,frame in ipairs({host.toolbar,host.period,host.month,host.list,host.detail,host.editor,host.signupForm,host.roleForm,host.roster,host.templates})do
  if frame:IsShown()then host.layoutPanels[#host.layoutPanels+1]=L.Panel(host,"Calendar",frame)end
 end
 if not active then
  host.list:Show();host.list.title:SetText("Guild calendar")
  listPanel(host.list,0,0,w,h,{},"Calendar",ns.GuildLoading and "Waiting for the guild roster."or "Join a guild to see its events.")
  return
 end
 if host.editorState then host.editor:Show();layoutEditor(host,host.editor,0,0,w,h);return end
 if picking then SignView.Picker(host,w,h);return end
 if signing then SignView.Form(host,row,w,h);return end
 if settingSlots then SignView.Roles(host,row,w,h);return end
 if row then
  details(host,host.detail,row,0,0,w,h,false)
  if roster then
   local y=host.detail:GetHeight()+S.rowGap
   SignView.Roster(host,row,y,w,h-y)
  end
  return
 end
 host.selection=nil;host.confirm=nil
 local rights=a.Rights()
 local now=a.Now()
 local offset=a.Offset()
 local server=now+(offset or 0)
 if not host.year then host.year,host.monthIndex=D.Parts(server)end
 host.toolbar:Show();L.Place(host.toolbar,host,0,0,w,S.buttonH)
 L.Place(host.views,host.toolbar,0,0,host.views:GetWidth(),S.buttonH);host.views:Refresh()
 local new=rights.Create or rights.Propose
 host.new:SetShown(not not new);host.personal:SetShown(not not rights.Invite)
 host.new.label:SetText(rights.Create and "New event"or "Propose event")
 local x=w
 if new then x=x-host.new:GetWidth();inline(host.new,host.toolbar,x,0,host.new:GetWidth());x=x-S.rowGap end
 if rights.Invite then
  x=x-host.personal:GetWidth()
  inline(host.personal,host.toolbar,x,0,host.personal:GetWidth());x=x-S.rowGap
 end
 if SignView then
  local templates=rights.Review and new
  host.templateButton:SetShown(not not templates)
  if templates then inline(host.templateButton,host.toolbar,x-Metrics.templateW,0,Metrics.templateW)end
 end
 local body=S.buttonH+S.rowGap
 if host.view=="Upcoming"then
  host.list:Show();host.list.title:SetText("Upcoming · next "..D.upcomingDays.." days")
  listPanel(host.list,0,body,w,h-body,a.Rows(now,now+WINDOW),"Upcoming","No events in the next "..D.upcomingDays.." days.")
 elseif host.day then
  host.period:Show();L.Place(host.period,host,0,body,w,S.buttonH)
  host.prev:Hide();host.next:Hide();host.today:Hide();host.heading:Hide();host.back:Show()
  inline(host.back,host.period,0,0,Metrics.backToMonthW)
  body=body+S.buttonH+S.rowGap
  host.list:Show();host.list.title:SetText(D.Day(host.day))
  listPanel(host.list,0,body,w,h-body,a.Rows(host.day,host.day+D.day,"month"),tostring(host.day),"No events on this day.")
 else
  host.period:Show();L.Place(host.period,host,0,body,w,S.buttonH)
  host.prev:Show();host.next:Show();host.today:Show();host.heading:Show();host.back:Hide()
  host.prev:SetShown(host.year>D.firstYear or host.monthIndex>1)
  host.next:SetShown(host.year<D.lastYear or host.monthIndex<D.months)
  local nextX=inline(host.prev,host.period,0,0,Metrics.previousW)
  nextX=inline(host.today,host.period,nextX,0,Metrics.dayNavW)
  nextX=inline(host.next,host.period,nextX,0,Metrics.dayNavW)
  caption(host.heading,host.period,nextX+S.grid,S.lineGap,w-nextX-S.grid,D.Month(host.year,host.monthIndex))
  body=body+S.buttonH+S.rowGap
  host.month:Show();month(host,body,w,h-body,host.year,host.monthIndex,offset and math.floor(server/D.day)*D.day)
 end
end
UI.RegisterPage{id="calendar",title="Calendar",icon=T.icon.calendar,order=T.order.calendar,
 build=V.Build,refresh=function()end,layout=V.Render,
 search=function(q)if ("calendar"):find(q:lower(),1,true)then return {{label="Calendar",page="calendar"}}end;return {}end}

-- Officers uses the same event detail and editor as the member calendar.
function V.OfficerReview()
 local a=client()
 return a and a.Rights().Review
end
function V.PendingCount()
 return V.OfficerReview()and #client().Pending()or 0
end
function V.CalendarAccess()
 local a=client()
 return a and (a.CanSetRights()or a.Rights().Review)
end
local function rightsPanel(host)
 local panel=surface(host,true)
 panel.title=W.PanelHeading(panel,"Calendar access")
 panel.subtitle=label(panel,"","small",true)
 panel.header={rank=label(panel,"Guild rank","small",true)}
 for _,right in ipairs(C.rights)do panel.header[right]=label(panel,right,"small",true)end
 panel.save=button(panel,"Save rights",function()
  local ok,message=client().SetAccess(host.rankDraft,host.resetRights)
  if ok then host.rankDraft=nil;host.resetRights=nil;host.rankSaved=true end
  host.error=not ok and message or nil
  refresh()
 end,true,Metrics.rulesSaveW)
 panel.defaults=button(panel,"Restore defaults",function()
  host.rankDraft={};host.resetRights=true;host.rankSaved=false
  refresh()
 end,false,Metrics.defaultsW)
 panel.back=button(panel,"Back to rules",function()
  host.showRights=nil;host.rankDraft=nil;host.resetRights=nil;host.error=nil
  refresh()
 end,false,Metrics.rulesBackW)
 panel.result=label(panel,"","small",true)
 panel.list=W.WholeList(panel,function(owner)
  local row=surface(owner)
  row:SetHeight(S.buttonH);row.name=label(row,"","small")
  row.rights={}
  for _,right in ipairs(C.rights)do
   row.rights[right]=W.Toggle(row,"",function()return row.entry and row.entry.rights[right]end,function(value)
    if not W.Blocked()and row.entry and row.entry.index~=0 and client().CanSetRights()then
     row.entry.rights[right]=value
     host.rankDraft[row.entry.index]=ns.Stores.Copy(row.entry.rights)
     host.rankSaved=false
     panel.result:SetText("")
    end
   end)
  end
  return row
 end,function(row,entry)
  row.entry=entry
  local nameWidth=row:GetWidth()*Metrics.rankNameShare
  caption(row.name,row,S.rowPad,S.lineGap,nameWidth-S.pad,entry.name)
  local remaining=row:GetWidth()-nameWidth-S.pad
  for i,right in ipairs(C.rights)do
   local b=row.rights[right]
   L.Place(b,row,nameWidth+(i-1)*remaining/#C.rights,0,math.min(Metrics.rankSwitchW,remaining/#C.rights),S.buttonH)
   b:EnableMouse(entry.index~=0 and client().CanSetRights());b:Refresh()
  end
 end,function(row)return row.index end,S.buttonH+S.grid)
 panel.list.endGap=S.grid
 return panel
end
function V.OfficerBuild(owner)
 local host=create("Frame",nil,owner)
 local function pendingClick(row)if row.entry and not W.Blocked()then openRow(host,row.entry)end end
 host.list=W.Table(host,"Pending events",{"Event","Organiser","Date"},Metrics.queueColumns,function(row,r)
  return {r.title,r.event.organiser,D.ShortDay(r.at+r.offset)},r.title.."\n"..when(r),{true,true},function()
   row:SetScript("OnClick",pendingClick)
  end
 end)
 host.detail=buildDetail(host,host)
 host.editor=buildEditor(host)
 host.ranks=rightsPanel(host)
 owner.calendarSurface=host
 host:Hide()
end
function V.OpenRules(owner)
 local host=owner.calendarSurface
 host.showRights=true;host.rankDraft=nil;host.resetRights=nil;host.rankSaved=nil;host.error=nil
 refresh()
end
function V.CloseOfficer(owner)
 local host=owner.calendarSurface
 host.showRights=nil;host.rankDraft=nil;host.resetRights=nil;host.rankSaved=nil;host.error=nil
 host.selection=nil;host.editorState=nil;host.confirm=nil
end
function V.OfficerLayout(owner,body,mode)
 local host=owner.calendarSurface
 local w,h=owner:GetWidth(),owner:GetHeight()-body
 L.Place(host,owner,0,body,w,h)
 local reviewing=mode=="Events"
 local editing=reviewing and host.editorState~=nil
 host.list.panel:SetShown(reviewing and not editing);host.detail:SetShown(reviewing and not editing)
 host.editor:SetShown(editing)
 host.ranks:SetShown(not reviewing)
 if editing then layoutEditor(host,host.editor,0,0,w,h)
 elseif reviewing then
  local rows=client().Pending()
  local list=host.list
  local lw=(w-S.rowGap)*Metrics.queueShare
  local lh=math.min(h,S.tableTop+S.rowPad+math.max(1,#rows)*(S.buttonH+S.grid))
  L.Place(list.panel,host,0,0,lw,lh)
  list:LayoutTable(lw,lh)
  list:RefreshTable(rows,nil,"Proposals","No proposals to review.")
  local row=current(host)
  if not row or row.event.status~="pending"then row=nil;host.selection=nil;host.confirm=nil end
  details(host,host.detail,row,lw+S.rowGap,0,w-lw-S.rowGap,h,true)
 else
  local panel=host.ranks
  local rows=client().RankList(host.resetRights)
  local draft=host.rankDraft or {}
  host.rankDraft=draft
  for _,row in ipairs(rows)do
   row.rights=ns.Stores.Copy(draft[row.index]or row.rights)
  end
  local p=S.pad
  local inner=w-p-p
  local editable=client().CanSetRights()
  local top=S.rowGap+panel.title:GetStringHeight()+S.rowGap
  top=top+caption(panel.subtitle,panel,p,top,inner,editable and "Choose what each guild rank can do."or "The Guild Master or a points administrator manages calendar access.")+S.rowGap
  local listSize=math.min(#rows*(S.buttonH+S.grid),h-top-S.buttonH-S.buttonH-S.rowGap-S.rowGap-S.rowGap)
  local listTop=top+T.type.small+S.rowGap
  L.Place(panel.list,panel,p,listTop,inner,listSize)
  panel.list:Refresh(rows,nil,"Calendar ranks")
  caption(panel.header.rank,panel,p+S.rowPad,top,inner*Metrics.rankNameShare)
  local listWidth=panel.list.rowWidth
  local nameWidth=listWidth*Metrics.rankNameShare
  local step=(listWidth-nameWidth-p)/#C.rights
  for i,right in ipairs(C.rights)do
   caption(panel.header[right],panel,p+nameWidth+(i-1)*step,top,step)
  end
  top=listTop+listSize+S.rowGap
  local x=p
  panel.save:SetShown(editable);panel.defaults:SetShown(editable)
  if editable then
   x=inline(panel.save,panel,x,top,Metrics.rulesSaveW)
   x=inline(panel.defaults,panel,x,top,Metrics.defaultsW)
  end
  local back=ns.UI.Held(owner,"snapshot").started and ns.Officers.PointsEntitled()
  panel.back:SetShown(not not back)
  if back then inline(panel.back,panel,x,top,Metrics.rulesBackW)end
  if editable or back then top=top+S.buttonH+S.rowGap end
  local result=host.error or (host.rankSaved and "Calendar access saved.")or ""
  panel.result:SetShown(result~="")
  if result~=""then top=top+caption(panel.result,panel,p,top,inner,result)+S.rowGap end
  L.Place(panel,host,0,0,w,top)
 end
end

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["CalendarPage.lua"]=true end
