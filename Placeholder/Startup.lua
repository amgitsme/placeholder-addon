-- Independent loading sentry. This chunk needs only the client's basic frame,
-- slash and SavedVariables APIs, so it can name a later chunk's compile failure.
local addonName,ns=...
local S={missing={},announced={}};ns.Startup=S
ns.LoadedFiles=ns.LoadedFiles or {}
-- BEGIN GENERATED TOC FILES
S.files={
 "Startup.lua",
 "Libs\\LibStub\\LibStub.lua",
 "Libs\\CallbackHandler-1.0\\CallbackHandler-1.0.lua",
 "Libs\\ChatThrottleLib\\ChatThrottleLib.lua",
 "Libs\\AceComm-3.0\\AceComm-3.0.lua",
 "Libs\\AceSerializer-3.0\\AceSerializer-3.0.lua",
 "Libs\\LibDataBroker-1.1\\LibDataBroker-1.1.lua",
 "Libs\\LibDBIcon-1.0\\LibDBIcon-1.0.lua",
 "Errors.lua",
 "Identity.lua",
 "Access.lua",
 "Protocol.lua",
 "Sync.lua",
 "Window.lua",
 "Theme.lua",
 "FontCoverage.lua",
 "Text.lua",
 "Widgets.lua",
 "Layout.lua",
 "Model.lua",
 "Toast.lua",
 "Shell.lua",
 "Pages.lua",
 "Professions.lua",
 "BankState.lua",
 "Bank.lua",
 "BankLedger.lua",
 "Points.lua",
 "PointsGuide.lua",
 "PointsSettings.lua",
 "RecipeItems.lua",
 "ProfessionView.lua",
 "ProfessionPage.lua",
 "BankView.lua",
 "BankPage.lua",
 "Officers.lua",
 "OfficersWidgets.lua",
 "OfficersPage.lua",
 "MemberPoints.lua",
 "BankVault.lua",
 "RewardsPage.lua",
 "MemberPointsExtras.lua",
 "Stores.lua",
 "CraftingOrders.lua",
 "CraftingRuntime.lua",
 "CraftingView.lua",
 "CalendarTime.lua",
 "Calendar.lua",
 "CalendarSignups.lua",
 "CalendarSignupView.lua",
 "CalendarPage.lua",
 "PlaceholderInbox.lua",
 "BridgeExport.lua",
 "Bridge.lua",
 "Core.lua",
}
-- END GENERATED TOC FILES
local pageFiles={
 ['Pages.lua']={'home','members','settings'},
 ['ProfessionPage.lua']={'professions'},['BankPage.lua']={'bank'},
 ['OfficersPage.lua']={'officers'},['CalendarPage.lua']={'calendar'},
}
local titles={home='Home',members='Members',settings='Settings',professions='Professions',bank='Bank',officers='Officers',calendar='Calendar'}
function S.FirstError()
 local E=ns.Errors
 local first=E and E.first
 if not first then local log=PlaceholderDB and PlaceholderDB.errors;first=log and log[1]end
 return first and (tostring(first.where)..': '..tostring(first.message))or 'No recorded error.'
end
function S.Cause()
 if #S.missing>0 then return 'file did not load: '..table.concat(S.missing,', ')..'; first error: '..S.FirstError()end
 if ns.initializerRan and not ns.ready then return 'start-up failed; first error: '..S.FirstError()end
end
function S.PrintCause()
 local cause=S.Cause();if cause then print('<placeholder> '..cause);return true end
 return false
end
function S.PrintErrors()
 if ns.Errors and ns.Errors.Print then ns.Errors.Print();return end
 local log=S.pending or PlaceholderDB and PlaceholderDB.errors or {}
 for _,r in ipairs(log)do print(tostring(r.where)..': '..tostring(r.message))end
end
function S.Check()
 ns.initializerRan=true
 if S.checked then return end
 S.checked=true
 -- The companion replacement can contain only the inbox assignment.
 if type(PlaceholderInbox)=="table"and type(PlaceholderInbox.actions)=="table"then
  ns.LoadedFiles["PlaceholderInbox.lua"]=true
 end
 for _,file in ipairs(S.files)do if not ns.LoadedFiles[file]then
  S.missing[#S.missing+1]=file
  local message='file did not load: '..file
  if ns.Errors and ns.Errors.Record then ns.Errors.Record('load:'..file,message)
  else
   S.pending=S.pending or {};local log=S.pending
   log[#log+1]={where='load:'..file,message=message,stack='',at=0,last=0,count=1,version=ns.VERSION or 'loading'}
   while #log>30 do table.remove(log,1)end
  end
  if not S.announced[file]then S.announced[file]=true;print('<placeholder> '..message)end
 end end
 -- If Core itself failed, its Bind boundary cannot persist the pending log.
 -- A failed Core leaves the client supplied saved value untouched.
end
function S.PageError(host,file)
 host.loadError='file did not load: '..file..'; first error: '..S.FirstError()
 ns.UI.PageError(host)
end
function S.Optional(module,method,...)
 if module=='Officers'and method=='SyncPage'and not ns.LoadedFiles['OfficersPage.lua']then return end
 local owner=ns[module];local fn=owner and owner[method]
 if type(fn)~='function'then return end
 return ns.Errors.Call('module:'..module..'.'..method,fn,...)
end
-- A missing presentation chunk must leave its parent page navigable.
function S.RecoverPanels()
 local UI,W,T=ns.UI,ns.Widgets,ns.Theme;local size=T.s
 if not ns.LoadedFiles['RewardsPage.lua']and ns.MemberPoints then
  local R=ns.MemberPoints
  R.Paint=function(host)
   if not host.rewards then
    host.rewards=ns.Errors.CreateFrame('Frame',nil,host)
    host.pointsHead=ns.Errors.CreateFrame('Frame',nil,host);host.pointsHead:Hide()
   end
   if host.filterPanel then host.filterPanel:Hide()end
   if host.vaultHelp then host.vaultHelp:Hide()end
   host.rewards:Show();host.pointsHead:Hide();host.notice:Hide()
   S.PageError(host.rewards,'RewardsPage.lua')
  end
  R.Layout=function(host)
   local top=size.buttonH+size.rowGap
   ns.Layout.Place(host.modePanel,host,size.zero,size.zero,host:GetWidth(),size.buttonH)
   ns.Layout.Place(host.rewards,host,size.zero,top,host:GetWidth(),math.max(size.hitMin,host:GetHeight()-top))
  end
 end
 if not ns.LoadedFiles['PointsSettings.lua']then
  local Q={};ns.PointsSettings=Q
  function Q.Open(host)
   local box=host.pointsBox
   if not box then
    box=UI.CreateGuide(host);host.pointsBox=box;Q.Layout(box)
    S.PageError(box,'PointsSettings.lua')
    box.close=W.Button(box,'Close',function()Q.Close(box)end);box.close:SetPoint('TOPRIGHT',-size.pad,-size.pad)
   end
   UI.guide=box;box:Show();UI.RestoreWindow()
  end
  function Q.Close()UI.CloseGuide()end
  function Q.Build(host)
   host.pointsSetup=W.Button(host,'Points settings',function()Q.Open(host)end)
   host.pointsSetup:SetPoint('TOPLEFT',size.bankToggleX,size.settingsToggleY-size.buttonH-size.rowGap)
  end
  Q.BuildLink=Q.Build
  function Q.Refresh()end
  Q.Layout=UI.LayoutGuide
 end
end
function S.RecoverPages()
 local UI=ns.UI;if not UI then return end
 S.RecoverPanels()
 for file,ids in pairs(pageFiles)do if not ns.LoadedFiles[file]then
  for _,id in ipairs(ids)do
   local old=UI.pages[id]
   if old then
    old.build=function(host)S.PageError(host,file)end
    old.refresh=old.build;old.layout=nil;old.entitled=nil
   else
    UI.RegisterPage{id=id,title=titles[id],icon=ns.Theme.icon[id],order=ns.Theme.order[id],
     build=function(host)S.PageError(host,file)end,refresh=function(host)S.PageError(host,file)end}
   end
  end
 end end
end
local loader=CreateFrame('Frame')
loader:RegisterEvent('ADDON_LOADED')
loader:SetScript('OnEvent',function(_,_,name)if name==addonName then S.Check()end end)
SLASH_PLACEHOLDER1='/placeholder';SLASH_PLACEHOLDER2='/ph'
SlashCmdList.PLACEHOLDER=function(input)
 if not S.PrintCause()and not ns.initializerRan then print('<placeholder> addon is still loading')end
 if (input or ''):match('^%s*(%S*)')=='errors'then S.PrintErrors()end
end

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["Startup.lua"]=true end
