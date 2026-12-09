-- One protected boundary for addon-owned callbacks. No SavedVariables access at file scope.
local _,ns=...
local E={pending={},announced=false};ns.Errors=E
local unpack=unpack
local function pack(...)return {n=select('#',...),...}end
local function safeText(value)
 local ok,s=pcall(tostring,value);return ok and s or '<unprintable error>'
end
function E.Record(where,message,stack)
 -- The reporter must remain safe even if the chat API or saved log is damaged.
 pcall(function()
  local log=E.log or E.pending
  local text=safeText(message);where=safeText(where)
  E.first=E.first or {where=where,message=text}
  local now=type(GetServerTime)=='function'and GetServerTime()or 0
  local found
  for _,r in ipairs(log)do if type(r)=='table'and r.where==where and r.message==text then found=r;break end end
  if found then found.count=(tonumber(found.count)or 1)+1;found.last=now
  else
   local first={};for line in safeText(stack or ''):gmatch('[^\n]+')do first[#first+1]=line;if #first==6 then break end end
   log[#log+1]={at=now,last=now,where=where,message=text,stack=table.concat(first,'\n'),version=ns.VERSION or 'loading',count=1}
   while #log>30 do table.remove(log,1)end
  end
 end)
 if not E.announced then
  E.announced=true
  pcall(print,'placeholder hit an error; type /placeholder errors')
 end
end
function E.Bind(db)
 db.errors=type(db.errors)=='table'and db.errors or {}
 E.log=db.errors
 for _,r in ipairs(E.pending)do E.Record(r.where,r.message,r.stack)end
 E.pending={}
 while #E.log>30 do table.remove(E.log,1)end
end
-- No table per call: results pass straight through, and up to three arguments
-- are carried by the closure instead of a packed list.
local function call(where,fn,...)
 local function failed(err)
  local stack=''
  pcall(function()
   if type(debugstack)=='function'then stack=debugstack(2,6,0)
   elseif debug and debug.traceback then stack=debug.traceback('',2)end
  end)
  E.Record(where,err,stack)
  return safeText(err)
 end
 local n=select('#',...)
 if n==0 then return xpcall(fn,failed)end
 if n==1 then local a=...;return xpcall(function()return fn(a)end,failed)end
 if n==2 then local a,b=...;return xpcall(function()return fn(a,b)end,failed)end
 if n==3 then local a,b,c=...;return xpcall(function()return fn(a,b,c)end,failed)end
 local args=pack(...)
 return xpcall(function()return fn(unpack(args,1,args.n))end,failed)
end
-- /ph lag: for 30 seconds every entry into addon code is timed and its garbage
-- counted. While nothing is measured, E.Call costs one boolean test more.
E.measuring=false
E.LAG_SECONDS,E.LAG_SLOW_MS=30,5
local run
local INTAKE='addon message intake (AceComm)'
local function close(r,...)
 if r==run then
  local f=r.stack[r.depth]
  local ms=debugprofilestop()-f.at
  -- A collection inside the run makes the difference negative: counted as none.
  local kb=math.max(0,collectgarbage('count')-f.kb)
  local into=r.depth==1 and r.outer or r.inside
  r.depth=r.depth-1
  local t=into[f.label]
  if not t then t={runs=0,ms=0,longest=0,kb=0,slow=0};into[f.label]=t end
  t.runs=t.runs+1;t.ms=t.ms+ms;t.kb=t.kb+kb
  if ms>t.longest then t.longest=ms end
  if ms>E.LAG_SLOW_MS then t.slow=t.slow+1 end
 end
 return ...
end
function E.Call(where,fn,...)
 if not E.measuring then return call(where,fn,...)end
 local r=run
 r.depth=r.depth+1
 local f=r.stack[r.depth]
 if not f then f={};r.stack[r.depth]=f end
 f.label=where;f.where=where;f.kb=collectgarbage('count');f.at=debugprofilestop()
 return close(r,call(where,fn,...))
end
-- Renames the run now being measured. Call only behind `if E.measuring`.
function E.Label(label)
 local f=run and run.stack[run.depth]
 if not f then return end
 f.label=label
 -- The receive callback runs inside the library's intake: the message type names that run too.
 if run.stack[1].where==INTAKE then run.stack[1].label=label end
end
-- The shared libraries own two frames that do not pass through E.Call. Their
-- scripts are wrapped for the length of one measurement and then put back.
local function hookLibraries()
 local hooks={}
 local function hook(frame,script,label)
  if not frame or type(frame.GetScript)~='function'then return end
  local original=frame:GetScript(script)
  if not original then return end
  local function timed(...)return select(2,E.Call(label,original,...))end
  frame:SetScript(script,timed)
  hooks[#hooks+1]={frame=frame,script=script,original=original,timed=timed}
 end
 local throttle=ChatThrottleLib and ChatThrottleLib.Frame
 hook(throttle,'OnUpdate','OnUpdate message send queue (ChatThrottleLib)')
 hook(throttle,'OnEvent','event message send queue (ChatThrottleLib)')
 local comm=LibStub and LibStub('AceComm-3.0',true)
 hook(comm and comm.frame,'OnEvent',INTAKE)
 return hooks
end
local function sorted(set,field)
 local list={}
 for label,t in pairs(set)do list[#list+1]={label=label,t=t}end
 table.sort(list,function(a,b)if a.t[field]~=b.t[field]then return a.t[field]>b.t[field]end;return a.label<b.label end)
 return list
end
local function framerate()return type(GetFramerate)=='function'and GetFramerate()or nil end
local function finishLag(r,save)
 if r~=run then return end
 E.measuring=false;run=nil
 for _,h in ipairs(r.hooks)do
  if h.frame:GetScript(h.script)==h.timed then h.frame:SetScript(h.script,h.original)end
 end
 local report=r.report
 local elapsed=math.max(1,debugprofilestop()-r.started)
 local ms,kb,slow,longest=0,0,0,0
 for _,t in pairs(r.outer)do ms=ms+t.ms;kb=kb+t.kb;slow=slow+t.slow;longest=math.max(longest,t.longest)end
 report.seconds=elapsed/1000;report.totalMs=ms;report.kb=kb;report.slow=slow;report.longest=longest
 report.fpsEnd=framerate();report.outer=r.outer;report.inside=r.inside
 save(report)
 print(('<placeholder> Addon code: %.1f ms in %.0f s (%.2f %% of the time), %.0f KB of garbage, %d runs over %d ms, longest %.1f ms'):format(
  ms,elapsed/1000,ms/elapsed*100,kb,slow,E.LAG_SLOW_MS,longest))
 local shown={}
 local function line(entry)
  local t=entry.t;shown[entry.label]=true
  print(('%s: %d runs, %.1f ms, longest %.1f ms, %.0f KB'):format(entry.label,t.runs,t.ms,t.longest,t.kb))
 end
 local byMs=sorted(r.outer,'ms')
 for i=1,math.min(8,#byMs)do line(byMs[i])end
 local byKb=sorted(r.outer,'kb')
 for i=1,math.min(3,#byKb)do if not shown[byKb[i].label]then line(byKb[i])end end
end
-- save(report) stores the finished table.
function E.Lag(save)
 if E.measuring then print('<placeholder> Already measuring.');return end
 if type(debugprofilestop)~='function'then print('<placeholder> This client has no timer to measure with.');return end
 local ui=ns.UI
 local r={depth=0,stack={},outer={},inside={},report={
  version=ns.VERSION,page=ui and ui.active or nil,
  windowShown=ui and ui.frame and ui.frame:IsShown()and true or false,
  inCombat=type(InCombatLockdown)=='function'and InCombatLockdown()and true or false,
  fpsStart=framerate(),startedAt=type(GetServerTime)=='function'and GetServerTime()or nil}}
 r.hooks=hookLibraries()
 run=r;r.started=debugprofilestop();E.measuring=true
 print('<placeholder> Measuring for 30 seconds. Keep the window open and play.')
 -- The client's own timer: the report is not part of what it measures.
 C_Timer.After(E.LAG_SECONDS,function()finishLag(r,save)end)
end
function E.FailPage(host)
 if host and ns.UI and not host.pageFailed then E.Call('page:error-state',ns.UI.PageError,host)end
end
local function wrapped(host,previous,ok,...)
 if ns.UI then ns.UI.pageHost=previous end
 if ok then return ... end
 E.FailPage(host)
end
function E.Wrap(where,fn,host)
 if type(fn)~='function'then return fn end
 return function(...)
  local previous=ns.UI and ns.UI.pageHost
  if ns.UI and host then ns.UI.pageHost=host end
  return wrapped(host,previous,E.Call(where,fn,...))
 end
end
function E.Text(limit)
 local out={};local log=E.log or E.pending
 for i=math.max(1,#log-(limit or 10)+1),#log do local r=log[i]
  if type(r)=='table'then out[#out+1]=safeText(r.at)..' | '..safeText(r.version)..' | '..safeText(r.where)..' | x'..safeText(r.count)..' | '..safeText(r.message)..'\n'..safeText(r.stack)end
 end
 return #out>0 and table.concat(out,'\n')or 'No recorded errors.'
end
function E.Print()
 for line in E.Text(10):gmatch('[^\n]+')do pcall(print,line)end
end
function E.Clear()
 local log=E.log or E.pending
 for i=#log,1,-1 do log[i]=nil end
 E.first=nil;E.announced=false
end
function E.Count()
 local n=0;for _,r in ipairs(E.log or E.pending)do n=n+(tonumber(r.count)or 1)end;return n
end
-- Scoped factories: only addon-owned frames/timers are decorated. Global APIs and libraries stay untouched.
local createFrame=CreateFrame
local decorated={'SetScript','HookScript'}
function E.Decorate(object,where)
 if not object or object.placeholderProtected then return object end
 object.placeholderProtected=true
 object.placeholderPage=ns.UI and ns.UI.pageHost
 for _,method in ipairs(decorated)do
  local original=object[method]
  if original then object[method]=function(self,event,fn)return original(self,event,E.Wrap(where..':'..event,fn,object.placeholderPage))end end
 end
 if object.CreateAnimationGroup then
  local original=object.CreateAnimationGroup
  object.CreateAnimationGroup=function(self,...)return E.Decorate(original(self,...),where..':animation')end
 end
 return object
end
function E.CreateFrame(kind,name,...)
 local frame=E.Decorate(createFrame(kind,name,...),name or kind or 'frame')
 if ns.UI and ns.UI.OwnFrame and ns.UI.pageHost then ns.UI.OwnFrame(frame,ns.UI.pageHost)end
 if kind=="EditBox"and ns.Widgets and ns.Widgets.EditField then ns.Widgets.EditField(frame)end
 return frame
end
E.Timer={}
for _,method in ipairs({'After','NewTimer','NewTicker'})do
 if C_Timer and C_Timer[method]then local original=C_Timer[method]
  E.Timer[method]=function(seconds,fn,...)return original(seconds,E.Wrap('timer:'..method,fn,ns.UI and ns.UI.pageHost),...)end
 end
end
function E.Callbacks(where,opts)
 for key,fn in pairs(opts)do if type(fn)=='function'then opts[key]=E.Wrap(where..':'..key,fn)end end
 return opts
end

local createView=CreateScrollBoxListLinearView
function E.CreateView(...)
 local view=createView(...)
 local host=ns.UI and ns.UI.pageHost
 for _,method in ipairs({'SetElementInitializer','SetElementExtentCalculator'})do
  local original=view[method]
  if original then view[method]=function(self,...)
   local args=pack(...)
   for i=1,args.n do if type(args[i])=='function'then
    local callback=args[i]
    args[i]=E.Wrap('scroll:'..method,function(first,...)
     if first and type(first)~='number'then E.Decorate(first,'scroll:row')end
     return callback(first,...)
    end,host)
   end end
   return original(self,unpack(args,1,args.n))
  end end
 end
 return view
end

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["Errors.lua"]=true end
