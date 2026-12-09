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
function E.Call(where,fn,...)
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
