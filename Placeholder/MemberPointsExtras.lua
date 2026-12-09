-- Local presentation only: default-bag overlays, tooltip hints and receipt toasts.
local _,ns=...
local CreateFrame=ns.Errors.CreateFrame
local C_Timer=ns.Errors.Timer
local R,P,T,W,UI=ns.MemberPoints,ns.Points,ns.Theme,ns.Widgets,ns.UI
local S=T.s
R.markers={};R.queued={}
function R.BagItems(s,api)
 api=api or C_Container
 local rows={};if not api or not api.GetContainerNumSlots or not api.GetContainerItemInfo then return rows end
 local wanted=P.Rules(s).wanted;local totals={}
 for bag=S.zero,S.pointsBagMax do
  for slot=S.indexBase,(api.GetContainerNumSlots(bag)or S.zero)do
   local info=api.GetContainerItemInfo(bag,slot)
   if info and P.ItemRule(s.rules,info.itemID,false)then totals[info.itemID]=(totals[info.itemID]or S.zero)+(info.stackCount or S.indexBase)end
  end
 end
 for _,id in ipairs(ns.Officers.Keys(totals))do rows[#rows+S.indexBase]={kind="bag",id="bag:"..id,item=id,count=totals[id],worth=P.WhatWouldEarn(s,id,totals[id]),ruleDescription=P.RuleDescription(s.rules,id,false)}end
 return rows
end
function R.Containers()
 local frames={};if ContainerFrameCombinedBags then frames[#frames+S.indexBase]=ContainerFrameCombinedBags end
 for i=S.indexBase,(NUM_CONTAINER_FRAMES or S.pointsFramesMax)do local f=_G["ContainerFrame"..i];if f then frames[#frames+S.indexBase]=f end end
 return frames
end
function R.UpdateMarkers()
 if W.Blocked()then return end
 for _,m in pairs(R.markers)do m:Hide()end
 if not (ns.BankOpen and ns.BankOpen.open) then return end
 local s=R.Lite();if not R.Started(s)then return end
 local wanted=P.Rules(s).wanted
 for _,container in ipairs(R.Containers())do
  if not container.phWantedHook then
   container.phWantedHook=true;container:HookScript("OnShow",ns.Errors.Wrap("bank:show",R.UpdateMarkers));container:HookScript("OnHide",ns.Errors.Wrap("bank:hide",R.UpdateMarkers))
  end
  if container:IsVisible()and type(container.size)=="number"then
   for i=S.indexBase,container.size do
    local b=container.Items and container.Items[i]
    if b and b:IsVisible()and b.GetBagID and b.GetID and C_Container and C_Container.GetContainerItemInfo then
     local info=C_Container.GetContainerItemInfo(b:GetBagID(),b:GetID())
     if info and P.ItemRule(s.rules,info.itemID,false)then
      local m=R.markers[b]
      if not m then
       -- Owned by us, anchored over the game frame. No secure button is changed.
       m=CreateFrame("Frame",nil,UIParent);m:SetSize(S.dot,S.dot);m:SetFrameStrata("TOOLTIP");m:EnableMouse(false)
       W.RoundedPaint(m,"ARTWORK",function(t)t:SetVertexColor(unpack(T.accent[2]))end,S.profBarRadius);R.markers[b]=m
      end
      m:ClearAllPoints();m:SetPoint("TOPLEFT",b,"TOPLEFT",S.grid,-S.grid);m:Show()
     end
    end
   end
  end
 end
end
function R.TooltipLines(item,s)
 if UI.db and UI.db.pointsTooltips==false or not IsInGuild()or not R.Started(s)then return {}end
 local rules=P.Rules(s);local out={}
 if P.ItemRule(s.rules,item,false)then out[#out+S.indexBase]=P.RuleDescription(s.rules,item,false)end
 if rules.rewards[item]then local q=P.PriceNow(s,ns.Sync.me,item,S.indexBase,GetServerTime());out[#out+S.indexBase]="Guild reward: "..ns.PointsGuide.Count(q.price,"point").." · "..q.ruleDescription end
 return out
end
function R.AppendTooltip(tooltip,data)
 if W.Blocked()or not tooltip or tooltip.phPointsAdded then return end
 local id=data and data.id
 if issecretvalue and issecretvalue(id)then return end
 if not id and tooltip.GetItem then local _,link=tooltip:GetItem();if issecretvalue and issecretvalue(link)then return end;id=type(link)=="string"and tonumber(link:match("item:(%d+)"))end
 if issecretvalue and issecretvalue(id)then return end
 if not id then return end
 local lines=R.TooltipLines(id,R.Lite());if #lines==S.zero then return end
 tooltip.phPointsAdded=true
 for _,line in ipairs(lines)do tooltip:AddLine(line,T.color.queued[1],T.color.queued[2],T.color.queued[3],true)end
end
function R.InstallTooltip()
 if R.tooltipInstalled or not GameTooltip then return end
 if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item then
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item,ns.Errors.Wrap("tooltip:item",R.AppendTooltip))
 elseif GameTooltip.HasScript and GameTooltip:HasScript("OnTooltipSetItem")then GameTooltip:HookScript("OnTooltipSetItem",ns.Errors.Wrap("tooltip:item",R.AppendTooltip))
 else return end
 GameTooltip:HookScript("OnTooltipCleared",ns.Errors.Wrap("tooltip:clear",function(t)t.phPointsAdded=nil end));R.tooltipInstalled=true
end
function R.NoticeEvents(s,now)
 local events={};local nextAt
 for _,r in ipairs(P.Requests(s,{member=ns.Sync.me}))do
  local text
  if r.status=="approved"then text="Approved · "..(r.quantity-r.fulfilled).." × "..ns.Officers.Item(r.item).name.." awaiting pickup. Ask an officer."
  elseif r.status=="denied"then text="Denied · "..r.quantity.." × "..ns.Officers.Item(r.item).name..". Your hold was released."
  elseif r.status=="fulfilled"then text="Collected · "..r.quantity.." × "..ns.Officers.Item(r.item).name..". Enjoy your raid!"end
  if text then events[#events+S.indexBase]={key="request:"..r.id..":"..r.status,title="Your raid reward",text=text}end
  if r.status=="open"or r.status=="approved"then
   local due=r.expires-S.bankDay
   if now>=due and now<r.expires then events[#events+S.indexBase]={key="expiry:"..r.id,title="Reward expires within a day",text=ns.Officers.Item(r.item).name.." · contact an officer before "..(R.Time(r.expires) or "it expires").."."}
   elseif due>now then nextAt=math.min(nextAt or due,due)end
  end
 end
 for _,r in ipairs(P.Statement(s,ns.Sync.me))do
  if(r.kind=="award"or r.kind=="adjustment")and r.delta>S.zero then
   events[#events+S.indexBase]={key="points:"..r.id..":"..r.kind,title="You earned "..ns.PointsGuide.Count(r.delta,"point").."",text=r.reason or r.category or "Officer award"}
  end
 end
 table.sort(events,function(a,b)return a.key<b.key end);return events,nextAt
end
function R.Observe()
 if W.Blocked()or not UI.db or not IsInGuild()then return end
 local scope=(GetGuildInfo("player")or "")..":"..ns.Sync.me
 -- This runs on every bag, roster and addon-chat event. When the saved points
 -- state is the one already looked at, and no notice is due, there is nothing to read.
 local client=ns.PointsClient
 local mark=client and client.Mark and client.Mark()
 UI.db.pointsObserved=UI.db.pointsObserved or {}
 local held=UI.db.pointsObserved[scope]
 if mark and type(held)=="table"and held.mark==mark and(not held.nextAt or GetServerTime()<held.nextAt)then
  if held.nextAt and R.noticeDue~=held.nextAt then
   R.noticeDue=held.nextAt
   R.noticeGeneration=(R.noticeGeneration or S.zero)+S.indexBase;local generation=R.noticeGeneration
   C_Timer.After(math.max(T.motion.pointsTick,held.nextAt-GetServerTime()),function()if ns.Errors.measuring then ns.Errors.Label("timer points notice")end;if generation==R.noticeGeneration then R.Observe()end end)
  end
  R.UpdateMarkers();return
 end
 local s=R.State();if not R.Started(s)then return end
 UI.db.pointsSeen=UI.db.pointsSeen or {};UI.db.pointsSeen[scope]=UI.db.pointsSeen[scope]or {};local seen=UI.db.pointsSeen[scope]
 local events,nextAt=R.NoticeEvents(s,GetServerTime())
 local retry=false
 for _,event in ipairs(events)do
  local key=scope..":"..event.key
  if not seen[event.key]and not R.queued[key]then
   local member={name=event.title,note=event.text,pointsEvent=true}
   member.delivered=function()seen[event.key]=true;R.queued[key]=nil end
   member.dropped=function()R.queued[key]=nil end
   R.queued[key]=true
   if not ns.Toast.Enqueue(member)then R.queued[key]=nil;retry=true end
  end
 end
 if nextAt or retry then
  R.noticeGeneration=(R.noticeGeneration or S.zero)+S.indexBase;local generation=R.noticeGeneration
  local wait=retry and T.motion.pointsNotice or math.max(T.motion.pointsTick,nextAt-GetServerTime())
  R.noticeDue=not retry and nextAt or nil
  C_Timer.After(wait,function()if ns.Errors.measuring then ns.Errors.Label("timer points notice")end;if generation==R.noticeGeneration then R.Observe()end end)
 end
 mark=client and client.Mark and client.Mark()
 UI.db.pointsObserved[scope]=mark and not retry and {mark=mark,nextAt=nextAt}or nil
 R.UpdateMarkers()
end
R.events=CreateFrame("Frame")
-- Not CHAT_MSG_ADDON (every message of every addon): a points change that
-- arrives by sync reaches R.Observe through the points service itself.
for _,event in ipairs({"BAG_UPDATE_DELAYED","PLAYER_REGEN_DISABLED","PLAYER_REGEN_ENABLED","PLAYER_ENTERING_WORLD","GUILD_ROSTER_UPDATE","GET_ITEM_INFO_RECEIVED"})do R.events:RegisterEvent(event)end
-- Bag and item events arrive in bursts while looting. The work runs at once
-- when the last run was over a second ago, and once more a second later for
-- everything that arrived in between. Never in a fight.
local function work()
 R.workAt=GetTime()
 R.InstallTooltip();R.UpdateMarkers();R.Observe();UI.RequestRefresh()
end
local function later()
 if ns.Errors.measuring then ns.Errors.Label("timer points markers")end
 R.workQueued=false
 if not ns.ready or W.Blocked()then return end -- leaving the fight runs it
 work()
end
R.events:SetScript("OnEvent",function(_,event)
 if ns.Errors.measuring then ns.Errors.Label("event points markers "..event)end
 if not ns.ready then return end
 if event=="PLAYER_REGEN_DISABLED"then for _,m in pairs(R.markers)do m:Hide()end;return end
 if W.Blocked()then return end
 local since=R.workAt and GetTime()-R.workAt
 if event=="PLAYER_REGEN_ENABLED"or event=="PLAYER_ENTERING_WORLD"or not since or since>=S.full or since<S.zero then return work()end
 if R.workQueued then return end
 R.workQueued=true
 C_Timer.After(S.full-since,later)
end)

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["MemberPointsExtras.lua"]=true end
