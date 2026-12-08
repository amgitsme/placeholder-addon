local _,ns=...
local C,R=ns.CraftingOrders,ns.RecipeItems
local G={}
ns.CraftingRuntime=G
G.DirectoryRetry=5

local function safe(value)
 if not issecretvalue or not issecretvalue(value) then return value end
end
function G.Count(id)
 local fn=C_Item and C_Item.GetItemCount
 local bags=safe(R.Call(fn,id,false)) or safe(R.Call(GetItemCount,id,false))
 local total=safe(R.Call(fn,id,true)) or safe(R.Call(GetItemCount,id,true))
 return bags,type(total)=="number" and type(bags)=="number" and math.max(0,total-bags) or nil
end

local function definition(recipe)
 local view=ns.ProfessionView
 view.Context()
 local details=view.items.Get(recipe)
 if not details.itemId or not details.schematic then return nil end
 local reagents={}
 for _,r in ipairs(details.reagents) do
  if not r.quantity then return nil end
  local old=reagents[r.id]
  reagents[r.id]={name=r.item and r.item.name or "Item #"..r.id,perCraft=(old and old.perCraft or 0)+r.quantity}
 end
 return details,reagents
end
function G.ValidTerms(t)
 local details,reagents=definition(t.recipe)
 if not details or details.itemId~=t.item or (details.quantity or 1)~=t.yield then return false end
 for id,r in pairs(reagents) do
  if not t.materials[id] or t.materials[id].perCraft~=r.perCraft then return false end
 end
 for id in pairs(t.materials) do if not reagents[id] then return false end end
 return true
end
local function dueAt(needed)
 local now=GetServerTime()
 if needed=="Today" then
  local offset=ns.CalendarTime.Offset(now) or 0
  return now-(now+offset)%86400+86400
 end
 if needed=="This week" then return now+7*86400 end
end
function G.Draft(recipe,quantity,crafter,bring,tip,needed,note,external)
 local details,materials=definition(recipe)
 if not details then return nil,"Recipe details are loading. Open the profession or try again." end
 if type(quantity)~="number" or quantity<1 or quantity>10000 or quantity%1~=0 then return nil,"Enter a quantity from 1 to 10,000." end
 local yield=details.quantity or 1
 for id,row in pairs(materials) do
  local bags,bank=G.Count(id)
  row.bags,row.bank=bags or 0,bank
  local need=C.MaterialNeed(quantity,yield,row.perCraft)
  if bring and bring[id]~=nil then row.bring=bring[id]==true
  else row.bring=row.bags+(bank or 0)>=need end
 end
 return {recipe=recipe,item=details.itemId,name=details.item and details.item.name or ns.ProfessionView.Context().recipeName(recipe),
  quantity=quantity,yield=yield,crafter=crafter,materials=materials,tip=tip,dueAt=dueAt(needed),note=note or "",external=external},nil,details
end

function G.Knows(name,recipe)
 if name==ns.Sync.me then
  local own=ns.DB.professions[name]
  for _,line in pairs(own and own.lines or {}) do
   for _,id in ipairs(line.recipes or {}) do if id==recipe then return true end end
  end
  return safe(R.Call(IsPlayerSpell,recipe))==true
 end
 local source,ctx=ns.ProfessionView.Records(),ns.ProfessionView.Context()
 local result=ns.Professions.WhoCanCraft(source,ctx,recipe)[1]
 for _,member in ipairs(result and result.crafters or {}) do if member.name==name then return true end end
 return false
end

function G.Options(recipe)
 local view,P=ns.ProfessionView,ns.Professions
 local source,ctx=view.Records(),view.Context()
 local result=P.WhoCanCraft(source,ctx,recipe)[1]
 local rows={}
 for _,crafter in ipairs(result and result.crafters or {}) do
  if crafter.name~=ctx.me and ns.Sync.roster[crafter.name] then
   local pref=ns.Craft.Preference(crafter.name)
   crafter.open=pref.open
   crafter.flag=pref.open and pref.flags[recipe]
   crafter.skill=0
   local member=P.Member(source,ctx,crafter.name)
   for _,line in ipairs(member and member.professions or {}) do
    for _,known in ipairs(line.recipes or {}) do
     if known.recipeId==recipe then crafter.skill=math.max(crafter.skill,line.rank) end
    end
   end
   rows[#rows+1]=crafter
  end
 end
 table.sort(rows,function(a,b)
  if a.online~=b.online then return a.online end
  if a.skill~=b.skill then return a.skill>b.skill end
  return a.name:lower()<b.name:lower()
 end)
 return rows
end

function G.Whisper(name)
 if ns.Widgets.Blocked() then return end
 local fn=ChatFrameUtil and ChatFrameUtil.SendTell or ChatFrame_SendTell
 if fn then fn(ns.Sync.Target(name),DEFAULT_CHAT_FRAME) end
end
function G.Invite(name)
 if ns.Widgets.Blocked() or not ns.Model.online[name] then return end
 R.Call(C_PartyInfo and C_PartyInfo.InviteUnit or InviteUnit,ns.Sync.Target(name))
end
function G.Post(order,details)
 local send=C_ChatInfo and C_ChatInfo.SendChatMessage or SendChatMessage
 if ns.Widgets.Blocked() or type(send)~="function" then return false end
 local ok,result=pcall(send,C.ChatLine(order,details.item and details.item.link),"GUILD")
 return ok and result~=false
end

-- Observe the incoming trade slots on the requester's client. TRADE_CLOSED can
-- accompany cancellation. Only the native success message commits a snapshot.
function G.Trade(deliver,resolve,now,capture)
 local trade
 return function(event,arg,message)
  if event=="TRADE_SHOW" then
   local partner=resolve()
   trade=partner and {partner=partner,items=capture(),open=true} or nil
  elseif not trade then return
  elseif event=="TRADE_ACCEPT_UPDATE" then
   local both=(arg==true or arg==1) and (message==true or message==1)
   trade.armed=both
   if both then trade.items=capture() end
  elseif event=="TRADE_TARGET_ITEM_CHANGED" or event=="TRADE_PLAYER_ITEM_CHANGED" or event=="TRADE_MONEY_CHANGED" then
   if trade.open then trade.armed=nil;trade.items=capture() end
  elseif event=="TRADE_CLOSED" then
   trade.open=false;trade.closed=now()
  elseif event=="TRADE_REQUEST_CANCEL" or event=="PLAYER_LEAVING_WORLD" then
   trade=nil
  elseif event=="UI_INFO_MESSAGE" or event=="UI_ERROR_MESSAGE" then
   if arg=="ERR_TRADE_CANCELLED" then trade=nil
   elseif arg=="ERR_TRADE_COMPLETE" then
    local done=trade
    trade=nil
    if done.armed and (done.open or now()-done.closed<=2) then deliver(done.partner,done.items) end
   end
  end
 end
end
local function targetItems()
 local found={}
 local slots=MAX_TRADE_ITEMS or 6
 if slots==TRADE_ENCHANT_SLOT then slots=slots-1 end
 for slot=1,slots do
  local link=safe(R.Call(GetTradeTargetItemLink,slot))
  local _,_,raw=R.Call(GetTradeTargetItemInfo,slot)
  local count=safe(raw)
  local id=type(link)=="string" and tonumber(link:match("item:(%d+)"))
  if id and type(count)=="number" and count>0 then found[id]=(found[id] or 0)+count end
 end
 return found
end
function G.TradeEvent(client,identity)
 local function partner()
  local name,realm=R.Call(UnitFullName,"npc")
  name,realm=safe(name),safe(realm)
  if not name then return end
  local snapshot=identity()
  local guid=safe(R.Call(UnitGUID,"npc"))
  if type(guid)=="string" then
   for _,row in ipairs(snapshot.rows) do
    if row.guid==guid and row.key~=client.me then return row.key end
   end
  end
  if realm and realm~="" and realm:lower():gsub("[%s%p]","")~=snapshot.realm:lower():gsub("[%s%p]","") then return end
  local key,_,row=snapshot.Resolve(name,false)
  if key and key~=client.me and client.roster[key] and (not row.guid or not guid or row.guid==guid) then return key end
 end
 local observe=G.Trade(function(name,items) if ns.Craft then ns.Craft.Trade(name,items) end end,partner,GetTime,targetItems)
 return function(event,arg,message)
  if event=="UI_INFO_MESSAGE" or event=="UI_ERROR_MESSAGE" then
   local kind=safe(R.Call(GetGameMessageInfo,arg))
   message=safe(message)
   if kind~="ERR_TRADE_COMPLETE" and kind~="ERR_TRADE_CANCELLED" and message then
    if message==ERR_TRADE_COMPLETE then kind="ERR_TRADE_COMPLETE"
    elseif message==ERR_TRADE_CANCELLED then kind="ERR_TRADE_CANCELLED" end
   end
   observe(event,kind)
  else observe(event,safe(arg),safe(message)) end
 end
end

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["CraftingRuntime.lua"]=true end
