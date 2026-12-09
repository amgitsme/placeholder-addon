-- Session-only opening evidence. No bank frame is consulted and no evidence is sent.
local _,ns=...
local M={};ns.BankState=M
function M.New(env)
 local C={open=false,signals={},seen={},source='none',generation=0}
 local dataEvents={GUILDBANKBAGSLOTS_CHANGED=true,GUILDBANK_UPDATE_MONEY=true,GUILDBANK_UPDATE_TABS=true,GUILDBANKLOG_UPDATE=true}
 local function changed()
  env.changed()
 end
 local function set(key,value,event)
  C.signals[key]={open=value,at=env.now(),event=event}
  C.seen[event]=env.now()
  if value then C.source=event end
 end
 local function retireData()
  if C.signals.data then C.signals.data.open=false end
 end
 local function reconcile()
  local open=false
  for _,s in pairs(C.signals)do open=open or s.open end
  if open==C.open then return end
  C.open=open;C.generation=C.generation+1
  if open then
   env.start();local token=C.generation;C.lastData=env.now()
   local function watch()
    if not C.open or token~=C.generation or env.complete()then return end
    local quiet=env.now()-C.lastData
    if quiet<5 then env.after(5-quiet,watch);return end
    if C.retried then C.silent=true;changed();return end
    C.retried=true;C.lastData=env.now();env.retry();changed();env.after(5,watch)
   end
   env.after(5,watch)
  else env.stop();C.lastData=nil;C.silent=nil;C.retried=nil end
  changed()
 end
 function C.Query()
  local value=env.interacting()
  if type(value)=='boolean'then
   set('query',value,'interaction-manager query')
   if not value then retireData() end
   reconcile()
  end
 end
 function C.Event(event,kind)
  if event=='GUILDBANKFRAME_OPENED'then set('legacy',true,event)
  elseif event=='GUILDBANKFRAME_CLOSED'then set('legacy',false,event);retireData()
  elseif event=='PLAYER_INTERACTION_MANAGER_FRAME_SHOW'or event=='PLAYER_INTERACTION_MANAGER_FRAME_HIDE'then
   if not env.guildBanker()or kind~=env.guildBanker()then return end
   set('interaction',event=='PLAYER_INTERACTION_MANAGER_FRAME_SHOW',event);retireData()
  elseif dataEvents[event]then set('data',true,event)
  elseif event=='PLAYER_LEAVING_WORLD'then
   for _,s in pairs(C.signals)do s.open=false end
  else return end
  reconcile()
  if dataEvents[event]then C.lastData=env.now();C.silent=nil;env.loaded(event);changed()end
 end
 function C.Text()
  local reason=env.reason and env.reason();if reason then return reason end
  if env.complete()then return env.status()end
  if C.silent then
   if not env.inGuild()then return 'You are not in a guild.'end
   local n,visible=env.tabs()
   if n>0 and visible==0 then return 'No tabs are visible to your rank.'end
   return 'The bank returned no data.'
  end
  return env.status()or 'Reading the guild bank…'
 end
 function C.Register(frame)
  for _,event in ipairs({'GUILDBANKFRAME_OPENED','GUILDBANKFRAME_CLOSED','PLAYER_INTERACTION_MANAGER_FRAME_SHOW','PLAYER_INTERACTION_MANAGER_FRAME_HIDE','GUILDBANKBAGSLOTS_CHANGED','GUILDBANK_UPDATE_MONEY','GUILDBANK_UPDATE_TABS','GUILDBANKLOG_UPDATE','PLAYER_LEAVING_WORLD'})do
   pcall(frame.RegisterEvent,frame,event)
  end
  frame:SetScript('OnEvent',function(_,event,...)if ns.Errors and ns.Errors.measuring then ns.Errors.Label('event bank '..event)end;C.Event(event,...)end)
  if env.hasQuery()then
   local function poll()if ns.Errors and ns.Errors.measuring then ns.Errors.Label('timer Bank open poll (0.5 s)')end;C.Query();env.after(0.5,poll)end
   env.after(0,poll)
  end
 end
 return C
end

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["BankState.lua"]=true end
