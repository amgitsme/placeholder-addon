-- Member presentation. Points owns every price, balance, limit and state transition.
local _,ns=...
local P,T,W,UI=ns.Points,ns.Theme,ns.Widgets,ns.UI
local S=T.s
local R={requestMode="Open"};ns.MemberPoints=R
function R.Number(value)return string.format("%.0f",value)end
function R.State()return ns.PointsClient and ns.PointsClient.State()end
-- For readers of the rules, the start and the player's own balance only.
function R.Lite()
 local client=ns.PointsClient;if not client then return nil end
 local s=client.Lite and client.Lite()
 if s then return s end
 return client.State()
end
function R.Started(s)return s and P.Status(s)=="started"end
function R.Time(at)
 if not at or at<=S.zero then return nil end
 if date then local ok,text=pcall(date,"%b %d, %H:%M",at);if ok then return text end end
 return nil
end
R.causes={
 earn="Your bank donation earned points.",award="You were awarded points",adjustment="Your points were adjusted",
 refund="Points were returned to you",hold="Points were held for your request.",["approval price"]="Approval changed the points held for your request.",
 spend="Your reward was collected.",reversal="Taking back a donation reversed its points.",
 ["unrequested withdrawal"]="A reward withdrawal without a request cost points.",
 denied="Your request was denied; its hold was released.",cancelled="Your request was cancelled; its hold was released.",expired="Your request expired; its hold was released.",
}
R.Duration=ns.PointsGuide.Duration
function R.Sentence(r)
 local text=R.causes[r.kind]or "Your points changed."
 if r.reason and r.reason~=""then text=text..": "..r.reason.."."end
 return text
end
local statementTags={
 earn="Donation",award="Award",adjustment="Adjustment",refund="Refund",
 hold="Hold",["approval price"]="Hold",spend="Reward",["unrequested withdrawal"]="Withdrawal",
 reversal="Reversal",denied="Released",cancelled="Released",expired="Released",
}
local releaseAction={denied="deny",cancelled="cancel"}
local function statementSubject(r,s,ledger,releases)
 local kind=r.kind
 if kind=="award"or kind=="adjustment"or kind=="refund"then return nil,nil,nil,r.reason end
 if kind=="earn"or kind=="reversal"then
  local entry=s.aliases[r.entry]or r.entry
  local deposit=s.deposits[entry]
  local event=ledger[entry]or ledger[r.entry]
  if event and event.kind~="deposit"then event=nil end
  local source=deposit or event
  if kind=="earn"and event and event.copper then return nil,nil,event.copper end
  -- A reversal can take back only part of a deposit; the original count is for donations.
  if source and source.item and source.item>S.zero then return source.item,kind=="earn"and source.count or nil end
 elseif kind=="unrequested withdrawal"then
  local event=ledger[r.id]
  if event and event.kind=="withdraw"then return event.item,r.quantity end
 else
  local id=r.request
  local released=releaseAction[kind]or kind=="expired"
  if releaseAction[kind]then
   local action=releases[r.id]
   if action and action.type==releaseAction[kind]then id=action.payload.request end
   local operation=not id and kind=="cancelled"and ns.PointsClient.memberEvents and ns.PointsClient.memberEvents[r.id]
   if operation and operation.type=="cancel"then id=operation.request end
  elseif kind=="expired"then id=r.id:match("^expiry:(.+)$")end
  local request=s.requests[id]
  if request then return request.item,r.quantity or (released and request.quantity-(request.fulfilled or 0)or request.quantity)end
 end
end

function R.StatementRows(s,member)
 local records=P.Statement(s,member)
 local rows,ledger,releases,items={},{},{},{}
 if #records==0 then return rows end
 for _,event in ipairs(ns.BankView.Entries()or {})do
  ledger[event.id]=event
  for alias in pairs(event.aliases or {})do ledger[alias]=event end
 end
 for _,action in ipairs(s.audit)do
  if action.accepted and (action.type=="deny"or action.type=="cancel")then releases[action.id]=action end
 end
 for i=#records,1,-1 do
  local r=records[i]
  local item,count,copper,reason=statementSubject(r,s,ledger,releases)
  local info
  if item then
   if not items[item]then items[item]=ns.Officers.Item(item)end
   info=items[item]
   r.subject=info.name..(count and (" ×"..R.Number(count))or "")
  elseif copper then r.subject=ns.BankView.Money(copper)
  else r.subject=reason end
  r.itemInfo=info
  r.tag=statementTags[r.kind]or "Points change"
  r.sentence=R.Sentence(r);r.statementKind=r.kind;r.kind="statement"
  rows[#rows+1]=r
 end
 return rows
end

function R.StatementRow(parent)
 local row=ns.Errors.CreateFrame("Button",nil,parent)
 row.title=W.Label(row,"","small")
 row.meta=W.Label(row,"","caps",true)
 row.delta=W.Label(row,"","small")
 row.balance=W.Label(row,"","caps",true)
 for _,label in ipairs({row.title,row.meta})do label:SetWordWrap(true);label:SetNonSpaceWrap(true)end
 for _,label in ipairs({row.delta,row.balance})do label:SetJustifyH("RIGHT");label:SetWordWrap(false)end
 row.icon=W.Texture(row);row.icon:SetSize(S.statementIcon,S.statementIcon)
 row.icon:SetPoint("TOPLEFT",S.rowPad,-S.rowPad)
 W.Tip(row,function()return row.tip end)
 row:SetScript("OnHide",function()if GameTooltip:GetOwner()==row then GameTooltip:Hide()end end)
 return row
end

local function statementLine(label,row,point,x,y,width,height)
 label:ClearAllPoints();label:SetPoint(point,row,point,x,-y)
 label:SetWidth(width);label:SetHeight(height)
end
function R.BindStatement(row,r)
 row.entry=r
 local at=R.Time(r.at)
 local subject=r.subject and r.subject~=""
 row.tip=r.sentence.."\nHeld "..r.held.." · available "..r.available..(at and "\n"..at or "")
 row.title:SetText(subject and r.subject or r.tag)
 row.title:SetTextColor(unpack(r.itemInfo and T.Quality(r.itemInfo.quality)or T.color.text))
 row.meta:SetText(subject and (r.tag..(at and (" · "..at)or ""))or at or "")
 row.delta:SetText((r.delta>0 and "+"or "")..R.Number(r.delta))
 row.balance:SetText("Balance "..R.Number(r.balance))
 local numbers=math.max(row.delta:GetStringWidth(),row.balance:GetStringWidth())+S.pixel
 local available=row:GetWidth()-S.rowPad-S.rowPad-numbers-S.rowGap
 local inset=r.itemInfo and (S.statementIcon+S.rowGap)or S.zero
 row.title:SetWidth(math.max(S.pixel,available-inset))
 row.meta:SetWidth(math.max(S.pixel,available))
 local titleH=row.title:GetStringHeight()
 local firstH=math.max(titleH,r.itemInfo and S.statementIcon or S.zero,row.delta:GetStringHeight())
 local secondY=S.rowPad+firstH+S.grid
 local secondH=math.max(row.meta:GetStringHeight(),row.balance:GetStringHeight())
 statementLine(row.title,row,"TOPLEFT",S.rowPad+inset,S.rowPad,row.title:GetWidth(),titleH)
 statementLine(row.meta,row,"TOPLEFT",S.rowPad,secondY,row.meta:GetWidth(),secondH)
 statementLine(row.delta,row,"TOPRIGHT",-S.rowPad,S.rowPad,numbers,row.delta:GetStringHeight())
 statementLine(row.balance,row,"TOPRIGHT",-S.rowPad,secondY,numbers,row.balance:GetStringHeight())
 row.icon:SetShown(r.itemInfo~=nil)
 if r.itemInfo then
  row.icon:SetTexture(r.itemInfo.icon or T.media.white)
 end
 local height=secondY+secondH+S.rowPad
 row:SetHeight(height)
 return height+S.rowGap
end
function R.StockText(known,stock)
 return not known and "Stock unknown"or stock==S.zero and "Out of stock"or "In stock: "..stock
end
function R.Snapshot()
 local s,why=R.State();local d={s=s,busy=not s,earn={},requests={},statement={}}
 if ns.GuildLoading then d.cause="loading";return d end
 if not IsInGuild()then d.cause="guild";return d end
 if not s then d.cause="reconciling";return d end
 if not R.Started(s)then d.cause="start";return d end
 d.balance=P.Balance(s,ns.Sync.me);d.rules=P.Rules(s);d.started=true
 local now=GetServerTime();d.now=now;local _,sale=P.Discounts(s,now);d.sale=sale
 d.sharing=UI.db.shareBankScans~=false;d.online=S.zero
 local access=ns.PointsAccess();for who,r in pairs(ns.PointsRosterMeta and ns.PointsRosterMeta()or {})do
  if r.online and P.Access(access,who).officer then d.online=d.online+S.indexBase end
 end
 if not d.sharing then d.notice="Sharing off · turn on Share bank scans in Settings to share your donations."
 elseif d.online==S.zero then d.notice="No officer online · new officer updates arrive when an officer returns."end
 for id,rule in pairs(d.rules.wanted)do
  local usage=P.WeeklyUsage(s,ns.Sync.me,id,now)
  d.earn[#d.earn+1]={kind="wanted",id="wanted:"..id,item=id,points=rule.points,cap=rule.cap,ruleDescription=rule.ruleDescription,used=usage.wanted,highlight=R.highlight==id}
 end
 table.sort(d.earn,function(a,b)return a.points>b.points or a.points==b.points and a.item<b.item end)
 for _,key in ipairs(ns.Officers.Keys(d.rules.itemCategories))do
  local rule=d.rules.itemCategories[key]
  if rule.earn==1 then d.earn[#d.earn+1]={kind="kind",id="kind:"..key,title=rule.label,points=rule.points,cap=rule.cap or 0}end
 end
 table.insert(d.earn,1,{kind="gold",id="gold",title="Gold donations",points=d.rules.gold})
 if ns.BankOpen and ns.BankOpen.open then d.bags=R.BagItems(s)end
 for _,r in ipairs(P.Requests(s,{member=ns.Sync.me}))do
  local show=R.requestMode=="Open"and r.status=="open"or R.requestMode=="Pickup"and r.status=="approved"or R.requestMode=="History"and r.status~="open"and r.status~="approved"
  if show then r.kind="request";d.requests[#d.requests+1]=r end
 end
 table.sort(d.requests,function(a,b)return a.at>b.at or a.at==b.at and a.id>b.id end)
 d.statement=R.StatementRows(s,ns.Sync.me)
 if R.pending then
  local r=s.requests[R.pending.id]
  if r and r.status~="open"then R.message="Request cancelled.";R.pending=nil end
 end
 return d
end
R.states={
 loading={"Points are loading","Waiting for two guild roster updates."},
 guild={"Join a guild","Rewards and donation points belong to your guild."},
 start={"Points are not started yet","When your guild turns on points, donate to earn them and request items in the Vault."},
 reconciling={"Points are catching up","Saving… Please wait."},
}
function R.Ready()
 if W.Blocked()or R.pending or not IsInGuild()then return end
 local s=R.State();if R.Started(s)then return s end
end
-- A click runs a pending points rebuild before it reads the request.
local function catchUp()
 local c=ns.PointsClient
 if c and c.Busy and c.Flush and c.Busy()then c.Flush()end
end
function R.CancelPreview()if R.pending then return end;R.confirm=nil;R.message=nil;R.Refresh()end
function R.Confirm()
 catchUp()
 local s=R.Ready();local f=R.confirm;if not s or not f or not f.cancel then return false end
 local r=s.requests[f.cancel]
 if not r or r.member~=ns.Sync.me or r.status~="open"then R.confirm=nil;R.Refresh();return false end
 R.confirm=nil;local ok,why=ns.PointsClient.CancelOwn(r.id)
 if ok then R.pending={id=r.id} else R.message=ns.PointsGuide.PlainError(why)end
 R.Refresh();return ok
end
function R.CancelRequest(id)
 catchUp()
 local s=R.Ready();local r=s and s.requests[id]
 if r and r.member==ns.Sync.me and r.status=="open"then R.confirm={cancel=id};R.Refresh()end
end
function R.Refresh()if ns.BankView then ns.BankView.Refresh()end end
function R.Jump(item)
 if W.Blocked()then return false end
 local bank=ns.BankView
 local state=R.State()
 if item and R.Started(state) and P.ItemRule(state.rules,item,true)then
  local records,ctx=bank.Records(),bank.Context()
  for _,tab in ipairs(ns.Bank.Tabs(records,ctx))do
   for _,slot in ipairs(ns.Bank.Slots(records,ctx,tab.index).slots or {})do
    if slot.itemId==item then
     bank.state.mode="Vault";bank.state.tab=tab.index
     if not UI.SelectPage("bank")then return false end
     local host=UI.built.bank
     host.vaultChoice={tab=tab.index,slot=slot.slot,item=item,quantity=S.indexBase}
     local _,row=bank.GridPosition(slot.slot)
     host.grid.box:ScrollToElementDataIndex(row+1)
     R.Refresh()
     return true
    end
   end
  end
 end
 bank.state.mode="Rewards"
 R.highlight=item
 if not UI.SelectPage("bank")then return false end
 local h=UI.built.bank.rewards
 if item and h and h.earn then
  for i,r in ipairs(h.earn.rows)do if r.item==item then h.earn.box:ScrollToElementDataIndex(i);break end end
 end
 return true
end
function R.Search(query)
 local out={};local s=R.State();if not R.Started(s)then return out end
 local seen={};for _,list in ipairs({P.Rules(s).rewards,P.Rules(s).wanted})do
  for _,id in ipairs(ns.Officers.Keys(list))do local info=ns.Officers.Item(id)
   if not seen[id]and (info.name:lower():find(query:lower(),S.indexBase,true)or tostring(id)==query)then
    seen[id]=true;local item=id;out[#out+1]={label=info.name,gameName=true,itemId=id,select=function()R.Jump(item)end}
   end
  end
 end
 return out
end

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["MemberPoints.lua"]=true end
