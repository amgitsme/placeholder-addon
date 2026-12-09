local _,ns=...
local CreateFrame=ns.Errors.CreateFrame
local C_Timer=ns.Errors.Timer
local T,S,W=ns.Theme,ns.Theme.s,ns.Widgets
local Toast={queue={},last=-math.huge,armed=false};ns.Toast=Toast
local function actionToast(member)return member.pointsEvent or member.calendarEvent or member.craftEvent end
function Toast.Enqueue(member)
 if not actionToast(member) and not ns.DB.ui.toasts or W.Blocked() then return false end
 if #Toast.queue>=T.motion.toastQueue then return false end
 Toast.queue[#Toast.queue+1]=member;Toast.Pump();return true
end
function Toast.Pump()
 if not ns.DB.ui.toasts then
  for i=#Toast.queue,S.indexBase,-S.indexBase do if not actionToast(Toast.queue[i]) then local m=table.remove(Toast.queue,i);if m.dropped then m.dropped()end end end
 end
 if W.Blocked() then Toast.Cancel();return false end
 if #Toast.queue==0 then return false end
 local remaining=T.motion.toastGap-(GetTime()-Toast.last)
 if remaining>S.zero then
  if not Toast.armed then Toast.armed=true;C_Timer.After(remaining,function() if ns.Errors.measuring then ns.Errors.Label("timer next toast")end;Toast.armed=false;Toast.Pump() end) end
  return false
 end
 local member=table.remove(Toast.queue,1)
 if member.craftEvent and ns.DB.ui.craftMute then
  if member.dropped then member.dropped() end
  return Toast.Pump()
 end
 Toast.last=GetTime()
 if not Toast.frame then
  local f=CreateFrame("Frame",nil,UIParent);Toast.frame=f;f:SetSize(S.toastW,S.toastH);f:SetPoint("BOTTOMRIGHT",S.toastX,S.toastY);f:SetFrameStrata("TOOLTIP");W.PopupSurface(f)
  f.icon=W.ClassIcon(f,member.class);f.icon:SetPoint("LEFT",S.pad,S.zero)
  f.name=W.Label(f,"","body");f.name.gameName=true;f.name:SetPoint("TOPLEFT",f.icon,"TOPRIGHT",S.pad,S.zero)
  f.sub=W.Label(f,"is online · <placeholder>","small",true);f.sub:SetPoint("BOTTOMLEFT",f.icon,"BOTTOMRIGHT",S.pad,S.zero)
 end
 local f=Toast.frame;Toast.current=member;W.SetClassIcon(f.icon,member.class)
 f:EnableMouse(member.open~=nil)
 f:SetScript("OnMouseUp",member.open and function()
  if not W.Blocked() then member.open() end
 end or nil)
 f.name:SetText(member.name);f.sub:SetText(member.note or "is online · <placeholder>");f.name:SetTextColor(unpack(T.Class(member.class)))
 f.name.gameName=not actionToast(member)
 if actionToast(member) then
  local width=S.toastW-S.profDetailInset-S.pad
  f.name:SetWidth(width);f.sub:SetWidth(width);f.name:SetWordWrap(true);f.sub:SetWordWrap(true);f.name:SetNonSpaceWrap(true);f.sub:SetNonSpaceWrap(true)
  W.Rhythm(f,{f.name,f.sub},nil,f.icon,S.profDetailInset)
 else
  f:SetHeight(S.toastH);f.name:SetWordWrap(false);f.sub:SetWordWrap(false)
  f.name:ClearAllPoints();f.name:SetPoint("TOPLEFT",f.icon,"TOPRIGHT",S.pad,S.zero)
  f.sub:ClearAllPoints();f.sub:SetPoint("BOTTOMLEFT",f.icon,"BOTTOMRIGHT",S.pad,S.zero)
  f.icon:ClearAllPoints();f.icon:SetPoint("LEFT",S.pad,S.zero)
 end
 local UI=ns.UI
 if UI and UI.pageHost then UI.OwnFrame(f,UI.pageHost)elseif UI then f.placeholderPage=nil;UI.owned[f]=nil end
 f:Show();if member.delivered then member.delivered()end;W.Animate(f,"page",S.zero,-T.motion.rise)
 C_Timer.After(T.motion.toast,function() if ns.Errors.measuring then ns.Errors.Label("timer hide toast")end;f:Hide();if f.phAnimation then f.phAnimation:Stop() end end)
 Toast.Pump();return true
end
function Toast.Cancel()
 for _,m in ipairs(Toast.queue)do if m.dropped then m.dropped()end end
 Toast.queue={};if Toast.frame then if Toast.frame.phAnimation then Toast.frame.phAnimation:Stop() end;Toast.frame:Hide() end
end

-- Change only this prompt, including a queued one; other members' toasts are untouched.
function Toast.UpdateNote(member,note)
 member.note=note
 if not note then
  for i=#Toast.queue,1,-1 do if Toast.queue[i]==member then table.remove(Toast.queue,i) end end
 end
 if Toast.current==member and Toast.frame then
  if note then Toast.frame.sub:SetText(note)
  else Toast.frame:Hide();if Toast.frame.phAnimation then Toast.frame.phAnimation:Stop() end;Toast.current=nil end
 end
end

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["Toast.lua"]=true end
