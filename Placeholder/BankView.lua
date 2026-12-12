-- Read-only bank presentation. All records and ledger rules belong to the data layers.
local _,ns=...
local CreateFrame=ns.Errors.CreateFrame
local T,S,W,UI,B,L,P=ns.Theme,ns.Theme.s,ns.Widgets,ns.UI,ns.Bank,ns.BankLedger,ns.ProfessionView
local V={state={mode="Vault",text="",sort="Name",category="All",period="7 days"}};ns.BankView=V
local function tip(frame,text)
 frame.bankTipText=text
 if frame.bankTipWired then return end
 frame.bankTipWired=true;W.Tip(frame,function() return frame.bankTipText end)
 frame:HookScript("OnEnter",function() if frame.label then W.Animate(frame,"hover") end;if frame.focus then frame.focus:Show() end end)
 frame:HookScript("OnLeave",function() frame:SetAlpha(S.full);if frame.focus then frame.focus:SetShown(frame.selected) end end)
end
function V.Context() return ns.BankContext() end
function V.Records()
 if ns.GuildLoading then return {} end
 local records=ns.Sync.Records("bank")
 return ns.BankClient.Merged(records)
end
function V.Entries() return ns.BankLedgerClient.View() end
function V.Money(n)
 if n==nil then return "Unknown" end
 local sign=n<S.zero and "-" or "";n=math.abs(n)
 return sign..T.coin.gold..math.floor(n/S.bankGold).."g|r "..T.coin.silver..math.floor(n/S.bankCopper)%S.bankCopper.."s|r "..T.coin.copper..math.floor(n)%S.bankCopper.."c|r"
end
function V.PlainMoney(n) return V.Money(n):gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","") end
function V.Time(e,now)
 local bounds="Possible time: "..e.lo.." to "..e.hi
 if type(date)=="function" then
  local a,lower=pcall(date,"!%Y-%m-%d %H:%M:%S",e.lo)
  local b,upper=pcall(date,"!%Y-%m-%d %H:%M:%S",e.hi)
  if a and b and type(lower)=="string" and type(upper)=="string" then bounds="Possible time (UTC):\n"..lower.."\n"..upper end
 end
 if e.hi>now then return "Time uncertain",bounds,now-e.hi,now-e.lo end
 local youngest=math.max(S.zero,now-e.hi);local oldest=math.max(youngest,now-e.lo)
 local unit,label=S.bankMinute,"minutes"
 if oldest>=S.bankDay then unit,label=S.bankDay,"days" elseif oldest>=S.bankHour then unit,label=S.bankHour,"hours" end
 local low,high=math.floor(youngest/unit),math.ceil(oldest/unit)
 return "About "..low.."–"..high.." "..label.." ago", bounds,low*unit,high*unit
end
function V.Changed(at,now)
 if not at then return "No contents scan" end
 return V.Time({lo=at,hi=at},now)
end
function V.Value(e,ctx)
 return e.copper or ((ctx.vendorValue and ctx.vendorValue(e.item) or S.zero)*(e.count or S.zero))
end
-- The only valuation seam. Rewards can replace it without touching the view or ledger.
V.valueFunction=V.Value
V.valueLabel="Vendor value"
function V.SetValueFunction(fn,label,quiet)
 V.valueFunction=fn or V.Value;V.valueLabel=label or "Vendor value";if not quiet then UI.RequestRefresh()end
end
function V.Donors(entries,ctx,period,expandName,points,rawValue)
 local projection=rawValue~=nil
 if not projection then rawValue=V.state.rawValue end
 points=points or ns.MemberPoints and ns.MemberPoints.State()
 local started=ns.MemberPoints and ns.MemberPoints.Started(points)
 local value,label=V.valueFunction,V.valueLabel
 if started then
  value,label=rawValue and V.Value or ns.Points.ValueFunction(points),rawValue and "Vendor value"or "Donation points"
 elseif V.pointsValuation then value,label=V.Value,"Vendor value" end
 if not projection then
  V.SetValueFunction(value,label,true);V.pointsValuation=started or nil
 end
 local q={};if period=="7 days" then q.from=ctx.now-S.bankWeek;q.to=ctx.now elseif period=="30 days" then q.from=ctx.now-S.bankMonth;q.to=ctx.now end
 local rows=L.Leaderboard(entries,q,function(e) return value(e,ctx) end,ctx)
 local totals=L.Totals(entries,q);local me
 for i,r in ipairs(rows) do
  r.rank=i;r.gold=S.zero;r.items=S.zero;r.gifts={};if started then r.awards=ns.Points.Awards(points,r.name,q.from,q.to);r.points=not rawValue end
  local t=totals[r.name]
  if t then
   r.gold=t.goldDeposited
   for id,count in pairs(t.deposited) do r.items=r.items+(ctx.vendorValue and ctx.vendorValue(id) or S.zero)*count end
  end
  if r.name==expandName then r.gifts=L.Entries(entries,{member=r.name,kind="deposit",from=q.from,to=q.to},ctx) end
  if r.name==ctx.me then me=r end
 end
 if not me and ctx.me then me={name=ctx.me,value=S.zero,gold=S.zero,items=S.zero,rank="—",gifts={}};if started then me.awards=ns.Points.Awards(points,ctx.me,q.from,q.to);me.points=not rawValue end end
 return rows,me,label
end
function V.History(entries,ctx,gold)
 local state=V.state;local q={member=state.member,text=state.text~="" and state.text or nil}
 local rows=L.Entries(entries,q,ctx)
 if state.historyTab then local filtered={};for _,e in ipairs(rows) do if e.tab==state.historyTab or e.kind=="move" and e.dest==state.historyTab then filtered[#filtered+1]=e end end;rows=filtered end
 if state.category=="Gold" then
  local allowed={};for _,e in ipairs(rows) do allowed[e.id]=true end
  local _,latest=L.Dates(entries)
  -- Contents only anchor money if their observation follows every known action.
  local balance=gold and latest and gold.scannedAt>=latest and gold.copper or nil
  rows={};for _,e in ipairs(L.Money(entries,nil,balance)) do if allowed[e.id] then rows[#rows+1]=e end end
 elseif state.category=="Items" then
  local items={};for _,e in ipairs(rows) do if e.gap or not e.copper then items[#items+1]=e end end;rows=items
 end
 -- Gaps with nothing listed between them read as one, covering both periods.
 local shown={};for _,e in ipairs(rows) do
  local last=shown[#shown]
  if e.gap and last and last.gap then last.since=last.since and e.since and math.min(last.since,e.since)or nil
  else shown[#shown+1]=e end
 end
 return shown
end
-- What a gap row says. Rows are listed by their latest possible time.
function V.GapText(e,now)
 local keeps=" The game keeps only its last "..L.LOG_CAPACITY.." lines per log."
 if not e.since or e.since>=e.hi then return "Older entries were not seen." end
 local from,to=ns.Model.Relative(e.since,now),ns.Model.Relative(e.hi,now)
 if from==to then return "No scan for part of the time around "..to.."."..keeps end
 return "No scan between "..from.." and "..to.."."..keeps
end
V.emptyText={
 sharing={"Sharing is off","Turn on Share bank scans in Settings, or wait for a guildmate to share a scan."},
 guild={"Join a guild","The guild bank appears when you are in a guild."},
 reading={"Reading the guild bank…","Reading the guild bank…"},
 scan={"The vault is waiting","Open the guild bank once to share its contents."},
 refresh={"The vault is waiting","Open the guild bank to refresh"},
 stock={"No stock in scanned tabs","The viewable scanned tabs are empty."},
 access={"No viewable contents","A member who can view the bank needs to open its tabs to share their contents."},
 historySharing={"No history captured yet","Turn on Share bank scans in Settings, then open the guild bank to capture its history."},
 history={"No history captured yet","Contents are shared. Open the guild bank to capture its history."},
 pending={"History is catching up","Shared observations are being reconciled. Try again shortly."},
 filter={"No matches","Clear a filter to see more of the bank."},
 hidden={"No access to this tab","A member with access can open this tab in the bank to share it."},
 unscanned={"This tab is waiting","Open this tab in the bank to scan it."},
 donors={"The podium is waiting","Donations appear here when members capture bank history."},
}
function V.Header(records,ctx)
 local tabs=B.Tabs(records,ctx);local items=B.Items(records,ctx);local gold=B.Gold(records,ctx)
 local h={tabs=tabs,items=items,gold=gold,used=S.zero,capacity=S.zero,stale=false,partial=false,viewable=false}
 for _,t in ipairs(tabs) do
  h.partial=h.partial or not t.visible
  h.viewable=h.viewable or t.visible
  h.used=h.used+(t.used or S.zero);h.capacity=h.capacity+t.slotCount;h.stale=h.stale or t.stale
  if t.visible and (not h.at or t.scannedAt>h.at) then h.at,h.scanner=t.scannedAt,t.scanner end
 end
 if gold then
  h.stale=h.stale or gold.stale
  if not h.at or gold.scannedAt>h.at then h.at,h.scanner=gold.scannedAt,gold.scanner end
 end
 return h
end
function V.Snapshot()
 local records,ctx=V.Records(),V.Context();local entries,generation=V.Entries();local h=V.Header(records,ctx)
 local d={header=h,ctx=ctx,entries=entries or {},generation=generation,rows={},detail={},sharing=UI.db.shareBankScans~=false}
 local state=V.state
 if not IsInGuild() then d.empty="guild";return d end
 if not d.sharing and #h.tabs==S.zero and not h.gold and #d.entries==S.zero then d.empty="sharing";return d end
 if state.mode=="Vault" and #h.tabs==S.zero then
  d.empty=ns.BankOpen and ns.BankOpen.open and "reading" or "refresh"
  return d
 end
 if ns.BankOpen and ns.BankOpen.open and not h.viewable and ns.BankClient.Status and not ns.BankClient.Status().done then d.empty="reading";return d end
 if #h.tabs==S.zero and not h.gold and entries and #entries==S.zero then d.empty="scan";return d end
 if #h.tabs==S.zero and not h.gold and state.mode~="History" and state.mode~="Donors" then d.empty="scan";return d end
 if state.mode=="Vault" then
  state.tab=state.tab or (h.tabs[S.indexBase] and h.tabs[S.indexBase].index) or S.indexBase
  d.tab=B.Slots(records,ctx,state.tab)
  if not d.tab.known then d.empty="unscanned" elseif not d.tab.visible then d.empty="hidden" end
 elseif state.mode=="Stock" then
  d.rows=B.Search(records,ctx,{text=state.text,quality=state.quality,class=state.class,subclass=state.subclass,slot=state.slot,usable=state.usable and true or nil})
  table.sort(d.rows,function(a,b)
   if state.sort=="Count" and a.total~=b.total then return a.total>b.total end
   if state.sort=="Quality" and (a.quality or -S.indexBase)~=(b.quality or -S.indexBase) then return (a.quality or -S.indexBase)>(b.quality or -S.indexBase) end
   return a.name:lower()<b.name:lower() or a.name:lower()==b.name:lower() and a.itemId<b.itemId
  end)
  for _,r in ipairs(d.rows) do if r.itemId==state.item then d.selected=r end end
  if not d.selected then d.selected=d.rows[S.indexBase];state.item=d.selected and d.selected.itemId end
  if d.selected then
   for _,where in ipairs(d.selected.where) do
    local name="Tab "..where.tab;for _,tab in ipairs(h.tabs) do if tab.index==where.tab then name=tab.name end end
    d.detail[#d.detail+1]={kind="location",name=name,count=where.count,tab=where.tab}
   end
   for _,e in ipairs(L.Entries(d.entries,{item=d.selected.itemId,limit=S.bankRecent},ctx)) do d.detail[#d.detail+1]=e end
  end
  if #d.rows==S.zero then
   local filtered=state.text~="" or state.quality~=nil or state.class~=nil or state.subclass~=nil or state.slot~=nil or state.usable
   if filtered or #h.items>S.zero then d.empty="filter"
   else local viewable=false;for _,tab in ipairs(h.tabs) do viewable=viewable or tab.visible end;d.empty=viewable and "stock" or "access" end
  end
 elseif state.mode=="History" then
  if not entries then d.empty="pending" else d.rows=V.History(entries,ctx,h.gold);if #entries==S.zero then d.empty=d.sharing and "history" or "historySharing" elseif #d.rows==S.zero then
   local filtered=state.text~="" or state.quality~=nil or state.class~=nil or state.subclass~=nil or state.slot~=nil or state.usable
   if filtered or #h.items>S.zero then d.empty="filter"
   else local viewable=false;for _,tab in ipairs(h.tabs) do viewable=viewable or tab.visible end;d.empty=viewable and "stock" or "access" end
  end end
 else
  d.rows,d.me=V.Donors(d.entries,ctx,state.period,state.donor)
  for _,r in ipairs(d.rows) do if r.name==state.donor then d.detail=r.gifts;d.donor=r end end
  if #d.rows==S.zero then d.empty=entries and "donors" or "pending" end
 end
 return d
end
function V.Refresh()
 if UI.frame and UI.frame:IsShown() and UI.active=="bank" and not W.Blocked() then UI.PageCall(UI.pages.bank,"refresh",UI.built.bank) end
end
function V.Jump(item)
 if W.Blocked() or not UI.frame or not UI.frame:IsShown() then return false end
 V.state.mode="Stock";V.state.item=item;V.state.text="";V.state.quality=nil;V.state.class=nil;V.state.subclass=nil;V.state.slot=nil;V.state.usable=false
 if not UI.SelectPage("bank") then return false end
 UI.built.bank.filter:SetText("")
 local list=UI.built.bank.stock
 for i,r in ipairs(list.rows) do if r.itemId==item then list.box:ScrollToElementDataIndex(i);break end end
 return true
end
function V.Search(query)
 if W.Blocked() or not UI.frame or not UI.frame:IsShown() then return {} end
 local out=ns.MemberPoints and ns.MemberPoints.Search(query)or {}
 for _,r in ipairs(B.Search(V.Records(),V.Context(),{text=query})) do
  local id=r.itemId;out[#out+1]={label=r.name,gameName=r.resolved,itemId=id,select=function() V.Jump(id) end}
  if #out>=S.bankSearchCap then break end
 end
 return out
end
local function itemInfo(id)
 local ctx=V.Context();local info=ctx.itemInfo(id) or {}
 local get=C_Item and C_Item.GetItemInfo or GetItemInfo
 if get then local ok,_,_,_,_,_,_,_,_,_,icon=pcall(get,id);if ok then info.icon=icon end end
 return info
end
function V.Link(slot)
 local exact=B.ItemString(slot)
 local get=C_Item and C_Item.GetItemInfo or GetItemInfo
 if not exact or not get then return nil end
 local ok,name,link=pcall(get,exact)
 if not ok or not name or not link then return nil end
 -- Cached ID links may lose suffix/enchant fields. Keep the client's label/colour,
 -- but replace its hyperlink payload with the exact recorded fields.
 return link:gsub("|Hitem:[^|]+|h","|H"..exact.."|h",S.indexBase)
end
function V.InsertLink(slot)
 if W.Blocked() or not IsShiftKeyDown or not IsShiftKeyDown() then return false end
 local util=ChatFrameUtil;local active=util and util.GetActiveWindow or ChatEdit_GetActiveWindow
 local box=active and active();if not box then return false end
 local link=V.Link(slot);if not link then return false end
 local insert=util and util.InsertLink or ChatEdit_InsertLink
 if not insert then return false end
 return insert(link)==true
end
function V.Tooltip(row)
 if W.Blocked() or not row:IsVisible() then return end
 GameTooltip:SetOwner(row,"ANCHOR_RIGHT");GameTooltip:ClearLines()
 if row.slot and not row.slot.empty then GameTooltip:SetHyperlink(B.ItemString(row.slot))
 else GameTooltip:SetText(row.tip or "") end
 if row.tip and row.slot then GameTooltip:AddLine(row.tip) end
 if row.bounds then GameTooltip:AddLine(row.bounds) end
 if row.ambiguous then GameTooltip:AddLine("Ambiguous: repeated observations cannot distinguish every transaction. This may undercount activity.") end
 GameTooltip:Show()
end
local function label(parent,text,x,y,width,kind,dim,game)
 local f=W.Label(parent,text,kind or "small",dim);f:SetPoint("TOPLEFT",x,y);f:SetWidth(width);f:SetWordWrap(true);f:SetNonSpaceWrap(false);f.gameName=game;return f
end
local function gameText(f,measure,text)
 f:SetText(text or "");P.WordText(f,measure,f:GetText(),S.profNameLines)
end
function V.Row(parent,width,height)
 local row=CreateFrame("Button",nil,parent);row:SetSize(width,height);W.Surface(row,"raised")
 row.focus=W.FocusRing(row);row.focus:Hide()
 row.measure=label(row,"",S.zero,S.zero,width);row.measure:Hide()
 row.icon=W.Texture(row);row.icon:SetSize(S.profItemIcon,S.profItemIcon);row.icon:SetPoint("TOPLEFT",S.pad,-S.pad)
 row.title=label(row,"",S.profItemInset,-S.gap,width-S.profItemInset-S.pad,"small",false,true)
 row.meta=label(row,"",S.profItemInset,-S.rowPad,width-S.profItemInset-S.pad,"caps",true)
 row.time=label(row,"",S.profItemInset,-S.rowPad,width-S.profItemInset-S.pad,"caps",true)
 row.kindMark=label(row,"",S.pad,-S.rowPad,S.profItemIcon,"caps",true)
 row.score=label(row,"",width-S.bankDonorScoreW-S.pad,-S.gap,S.bankDonorScoreW,"caps",true);row.score:SetJustifyH("RIGHT");row.score:Hide()
 row.rank=label(row,"",S.pad,-S.gap,S.bankRankW,"caps",true);row.rank:Hide()
 row.track=CreateFrame("Frame",nil,row);row.track:SetSize(width-S.pad-S.pad,S.profBarH);row.track:SetPoint("TOPLEFT",row.time,"BOTTOMLEFT",S.pad-S.profItemInset,-S.textBarGap)
 W.RoundedPaint(row.track,"BACKGROUND",function(t) t:SetVertexColor(unpack(T.color.line)) end,S.profBarRadius)
 row.fill=CreateFrame("Frame",nil,row.track);row.fill:SetPoint("TOPLEFT");row.fill:SetHeight(S.profBarH);W.Gradient(row.fill,"ARTWORK")
 row:SetScript("OnEnter",function() row.focus:Show();W.Animate(row,"hover");V.Tooltip(row) end)
 row:SetScript("OnLeave",function() row.focus:SetShown(row.selected or row.podiumWinner);row:SetAlpha(S.full);GameTooltip:Hide() end)
 row:SetScript("OnHide",function() if GameTooltip:GetOwner()==row then GameTooltip:Hide() end end)
 return row
end
function V.List(parent,width,height,extent,bind)
 local host=CreateFrame("Frame",nil,parent);host:SetSize(width,height)
 local box,bar,view=W.NativeList(host,extent)
 local function layout(row,e)
  row.entry=e;row.slot=nil;row.bounds=nil;row.ambiguous=nil;row.tip=nil;row.selected=false
  row.icon:Hide();row.kindMark:SetText("");row.rank:Hide();row.score:Hide();row.meta:SetTextColor(unpack(T.color.dim));row.title:SetTextColor(unpack(T.color.text));row.title.gameName=true
  row.title:ClearAllPoints();row.title:SetPoint("TOPLEFT",S.profItemInset,-S.gap)
  row.meta:ClearAllPoints();row.meta:SetPoint("TOPLEFT",S.profItemInset,-S.rowPad);row.meta:SetWidth(row:GetWidth()-S.profItemInset-S.pad);row.meta:SetFont(T.font.text,T.type.caps,"");row.meta:SetWordWrap(true)
  row.time:ClearAllPoints();row.time:SetPoint("TOPLEFT",S.profItemInset,-S.rowPad)
  row.meta:SetText("");row.time:SetText("");row.track:Hide();row.focus:Hide();row:SetScript("OnClick",nil)
  if row.item then row.item:Hide() end;row.title:SetWidth(row:GetWidth()-S.profItemInset-S.pad)
  bind(row,e)

  return V.LayoutRow(row)+S.rowGap
 end
 local measure=V.Row(host,width-S.pad,extent-S.rowGap);measure:Hide()
 view:SetElementExtentCalculator(function(_,entry) return layout(measure,entry) end)
 view:SetElementInitializer("BackdropTemplate",function(frame,e)
  if not frame.row then frame.row=V.Row(frame,width-S.pad,extent-S.rowGap);frame.row:SetPoint("TOPLEFT") end
  frame.row:SetWidth(width-S.pad);layout(frame.row,e)
 end)
 ScrollUtil.InitScrollBoxListWithScrollBar(box,bar,view)
 function host:Resize(w,h)
  if self.layoutWidth==w and self.layoutHeight==h then return end
  self.layoutWidth=w;self.layoutHeight=h
  width=w;self:SetSize(w,h)
  if measure then measure:SetWidth(w-S.pad)end
  for _,frame in pairs(self.liveRows or {})do frame:SetWidth(w-S.pad)end
  if not W.FocusedField(self)and self.rows then self:Refresh(self.rows,self.key)end
 end
 host.measureExtent=function(rows)
  local total=S.zero
  for _,r in ipairs(rows or {})do
   total=total+layout(measure,r)
  end
  return total
 end
 host.scrollBar=bar

 function host:Refresh(rows,key)
  self.rows,self.key=rows,key
  W.ScrollProvider(self,rows,key,W.RowIdentity,function(row)return layout(measure,row)end)
 end
 host.box=box;return host
end
-- A single stacked flow handles wide history, narrow details, stock and donors.
function V.LayoutRow(row)
 row.kindMark:Hide()
 local lines={row.title,row.meta}
 row.meta:SetWordWrap(true)
 row.meta:SetWidth(row:GetWidth()-S.profItemInset-S.pad)
 if row.item and row.item:IsShown() then lines[#lines+1]=row.item;row.item:SetWidth(row:GetWidth()-S.profItemInset-S.pad) end
 lines[#lines+1]=row.time
 local height=W.Rhythm(row,lines,row.track,row.icon,S.profItemInset)
 row.score:ClearAllPoints();row.score:SetPoint("TOPRIGHT",-S.pad,-S.rowPad)
 row.rank:ClearAllPoints();row.rank:SetPoint("LEFT",S.pad,S.zero)
 return height
end
local function classOf(name)
 for _,m in ipairs(ns.Model.All()) do if m.name==name then return m.class end end
end
local function exactSlot(item)
 if not item then return nil end
 for _,where in ipairs(item.where or {}) do
  local tab=B.Slots(V.Records(),V.Context(),where.tab)
  for _,slot in ipairs(tab.slots or {}) do if slot.itemId==item.itemId then return slot end end
 end
 return {itemId=item.itemId,enchant=S.zero,suffix=S.zero}
end
-- Row handlers read the row's current record from row.record; a row with no record does nothing.
local function locationClick(row)
 local e=row.record;if not e or W.Blocked() then return end
 V.state.tab=e.tab;V.state.mode="Vault";V.Refresh()
end
local function donorClick(row)
 local e=row.record;if not e or W.Blocked() then return end
 V.state.donor=V.state.donor==e.name and nil or e.name;V.Refresh()
end
function V.Feed(row,e)
 if e.kind=="location" then
  gameText(row.title,row.measure,e.name);row.meta:SetText(e.count.." in this tab");row.tip=e.name.." · "..e.count
  row.record=e;row:SetScript("OnClick",locationClick);return
 end
 if e.gap then
  local said=V.GapText(e,V.Context().now)
  row.title.gameName=false;row.title:SetText("History gap");row.meta:SetText(said);row.tip=said;return
 end
 local kind=T.bankKind[e.kind] or T.bankKind.move
 row.icon:Show();row.icon:SetTexture(kind.icon);row.icon:SetVertexColor(unpack(T.color.paper));row.kindMark:SetText(kind.mark);row.kindMark:SetTextColor(unpack(T.color[kind.color]))
 local who=e.who or "Unknown member";row.title.gameName=e.who~=nil;if e.who then gameText(row.title,row.measure,who) else row.title:SetText(who) end;row.title:SetTextColor(unpack(T.Class(classOf(e.who))))
 local action=kind.verb;local itemName,resolvedItem
 if e.copper then action=action.." · "..V.Money(e.copper)
 elseif e.item and e.item>S.zero then
  local info=itemInfo(e.item);resolvedItem=info.name~=nil;itemName=info.name or ("Item #"..e.item)
  row.slot={itemId=e.item,enchant=S.zero,suffix=S.zero}
  row.icon:SetTexture(info.icon or T.media.bankUnknown);row.icon:SetVertexColor(unpack(T.color.paper))
  action=action.." ×"..(e.count or S.zero)
 end
 if e.kind=="move" then action=action.." · Tab "..e.tab.." to "..e.dest end
 row.meta:SetText(action);row.meta:SetTextColor(unpack(T.color[kind.color]))
 local time,bounds=V.Time(e,V.Context().now);row.time:SetText(time..(e.ambiguous and " · ?" or ""));row.bounds=bounds;row.ambiguous=e.ambiguous
 if itemName then
  if not row.item then row.item=label(row,"",row:GetWidth()*S.half,-S.gap,row:GetWidth()*S.half-S.pad,"small",false,true) end
  row.item.gameName=resolvedItem;if resolvedItem then gameText(row.item,row.measure,itemName) else row.item:SetText(itemName) end;row.item:SetTextColor(unpack(T.Quality(itemInfo(e.item).quality)));row.item:Show()
 end
 if row:GetWidth()>S.bankLeft then
  row.title:SetWidth(S.bankActorW);if e.who then gameText(row.title,row.measure,who) end
  local nameWidth=math.min(S.bankActorW,row.title:GetStringWidth());row.title:SetWidth(math.max(S.pixel,nameWidth))
  row.meta:SetFont(T.font.text,T.type.small,"");row.measure:SetFont(T.font.text,T.type.small,"");row.measure:SetText(action:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""))
  local actionWidth=math.min(row:GetWidth()-S.profItemInset-nameWidth-S.gap-S.pad,row.measure:GetStringWidth()+S.pixel)
  row.meta:ClearAllPoints();row.meta:SetPoint("TOPLEFT",row.title,"TOPRIGHT",S.gap,S.zero);row.meta:SetWidth(actionWidth);row.meta:SetWordWrap(false)
  if itemName then
   row.item:ClearAllPoints();row.item:SetPoint("TOPLEFT",row.meta,"TOPRIGHT",S.gap,S.zero);row.item:SetWidth(row:GetWidth()-S.profItemInset-nameWidth-S.gap-actionWidth-S.gap-S.pad);row.item.gameName=resolvedItem;if resolvedItem then gameText(row.item,row.measure,itemName) else row.item:SetText(itemName) end
  end
 else
  row.meta:ClearAllPoints();row.meta:SetPoint("TOPLEFT",S.profItemInset,-S.rowPad)
  row.time:ClearAllPoints();row.time:SetPoint("TOPLEFT",S.profItemInset,-S.rowPad)
  if itemName then row.item:ClearAllPoints();row.item:SetPoint("TOPLEFT",S.profItemInset,-S.rowPad);row.item:SetWidth(row:GetWidth()-S.profItemInset-S.pad);if resolvedItem then gameText(row.item,row.measure,itemName) else row.item:SetText(itemName) end end
 end
 if e.balance~=nil then row.time:SetText(time..(e.ambiguous and " · ?" or "").." · Balance "..V.Money(e.balance)) end
 row.tip=who.." "..kind.verb..(itemName and (" "..(e.count or S.zero).." × "..itemName) or (" "..V.PlainMoney(e.copper)))
 row:SetScript("OnClick",function() if row.slot then V.InsertLink(row.slot) end end)
end
local function donorRow(row,e)
 row.icon:Hide();row.kindMark:Hide()
 row.rank:Show();row.rank:SetText(e.rank);row.rank:SetTextColor(unpack(e.rank==S.indexBase and T.accent[2] or T.color.dim))
 row.score:Show();local score="Value "..string.format("%.0f",e.value);row.score:SetFont(T.font.text,#score>S.bankScoreChars and T.type.bankFine or T.type.caps,"");row.score:SetText(score);row.title:SetWidth(row:GetWidth()-S.profItemInset-S.pad-S.bankDonorScoreW)
 gameText(row.title,row.measure,e.name);row.title:SetTextColor(unpack(T.Class(classOf(e.name))))
 row.meta:SetText(e.points and("Donations "..e.value.." points")or("Gold "..V.Money(e.gold)))
 row.time:SetText(e.awards~=nil and("Awards "..e.awards.." points")or("Items "..V.Money(e.items)));row.track:Show()
 row.fill:SetWidth(math.max(S.pixel,(row:GetWidth()-S.pad-S.pad)*e.value/math.max(S.indexBase,V.maximum or S.indexBase)));row.fill:SetShown(e.value>S.zero)
 row.tip=e.name.."\nValue "..e.value.."\nGold "..V.PlainMoney(e.gold).."\nItems "..V.PlainMoney(e.items)
 row.selected=V.state.donor==e.name;row.focus:SetShown(row.selected)
 row.record=e;row:SetScript("OnClick",donorClick)
end
local function field(host,width,x,y,hint,changed)
 local f=W.Field(host,width,"search");f:SetPoint("TOPLEFT",x,y);f.hint=W.Hint(f,hint)
 f:SetScript("OnTextChanged",function() changed(f:GetText()) end);f:SetScript("OnEscapePressed",function() f:ClearFocus() end);return f
end
local function cycle(host,text,x,y,width,choices,set)
 local b=W.Button(host,text,function()
  if W.Blocked() then return end
  local options=choices();local current=host.cycleValues and host.cycleValues[text];local index=S.zero
  for i,o in ipairs(options) do if o.value==current then index=i end end
  local nextValue=options[index%#options+S.indexBase];host.cycleValues=host.cycleValues or {};host.cycleValues[text]=nextValue.value;set(nextValue.value);V.Refresh()
 end);b:SetSize(width,S.buttonH);b.label:SetWidth(width-S.pad-S.pad);b.label:SetWordWrap(false);b.label:SetMaxLines(S.profNameLines);b:SetPoint("TOPLEFT",x,y);return b
end
local function tableText(row,entry)
 local who=entry.who or "Unknown member"
 if entry.gap then local said=V.GapText(entry,V.Context().now);row.tip=said;return "History gap",said,"",""end
 local kind=T.bankKind[entry.kind]or T.bankKind.move
 local item=entry.item and (V.Context().itemName(entry.item) or ("Item "..entry.item)) or "Gold"
 local size=entry.copper and V.Money(entry.copper) or tostring(entry.count or 0).." × "..item
 local time,bounds=V.Time(entry,V.Context().now)
 local detail=who.." · "..kind.verb.." · "..size..(bounds and "\n"..bounds or "")
 if entry.ambiguous then detail=detail.."\nAmbiguous: repeated observations cannot distinguish every transaction."end
 if entry.balance~=nil then detail=detail.."\nBalance "..V.Money(entry.balance)end
 row.tip=detail
 return who,kind.verb,size,time
end
function V.BankTable(host,view)
 local columns={
  Stock={"Item","In stock","Tabs"},
  History={"Member","Activity","Item or gold","When"},
  Detail={"Tab or member","Activity","Amount"},
  Donors={"Rank","Member","Donated","Awards"},
 }
 local weights=S.bankTableWeights
 local titles={History="Bank history",Detail="Locations and recent activity"}
 return W.Table(host,titles[view]or view,columns[view],weights[view],function(row,e)
  local values,names,activate,selected
  row.tip=nil
  if view=="Stock"then
   values={e.name,tostring(e.total),tostring(#e.where)};names={true}
   activate=function()if not V.InsertLink(exactSlot(e))then V.state.item=e.itemId;V.Refresh()end end
   selected=V.state.item==e.itemId
  elseif view=="Donors"then
   values={tostring(e.rank),e.name,e.points and (e.value.." points")or V.Money(e.gold).. " + items",e.awards and tostring(e.awards)or "—"};names={[2]=true}
   row.tip=e.name.."\nGold "..V.PlainMoney(e.gold).."\nItems "..V.PlainMoney(e.items)
   activate=function()V.state.donor=V.state.donor~=e.name and e.name or nil;V.Refresh()end
   selected=V.state.donor==e.name
  elseif e.kind=="location"then
   values={e.name,"In stock",tostring(e.count)};names={true}
   activate=function()V.state.tab=e.tab;V.state.mode="Vault";V.Refresh()end
  else
   local who,verb,size,time=tableText(row,e)
   if view=="History"then
    local when=e.gap and "" or (e.hi and e.hi<=V.Context().now and ns.Model.Relative(e.hi,V.Context().now)or time)
    values={who,verb,size,when};names={true,false,e.item~=nil}
   else values={who,verb,size};names={true,false,e.item~=nil}end
   if e.item then activate=function()V.InsertLink({itemId=e.item,enchant=e.enchant or 0,suffix=e.suffix or 0,gems=e.gems})end end
  end
  return values,row.tip,names,function()
   row.title,row.meta,row.time=row.cells[1],row.cells[2],row.cells[4] or row.cells[3]
   if e.gap then
    -- The sentence takes the columns a gap leaves empty.
    row.meta:SetWidth(row:GetWidth()-S.rowPad*S.officerSecond-(row:GetWidth()-S.rowPad*S.officerSecond)*S.bankTableWeights[view][S.indexBase]-S.grid)
   end
   if view=="History" then
    row.title:SetTextColor(unpack(T.Class(classOf(e.who))))
    local kind=T.bankKind[e.kind]
    row.meta:SetTextColor(unpack(kind and T.color[kind.color] or T.color.text))
    local info=e.item and itemInfo(e.item)
    row.cells[3]:SetTextColor(unpack(info and T.Quality(info.quality) or T.color.text))
   end
   if not row.focus then row.focus=W.FocusRing(row)end
   row.focus:SetShown(not not selected)
   row:SetScript("OnClick",activate and function()if not W.Blocked()then activate()end end or nil)
  end
 end)
end

function V.GridPosition(slot)
 local group=math.floor((slot-S.indexBase)/S.bankGroupSlots)
 local within=(slot-S.indexBase)%S.bankGroupSlots
 return group*S.bankGroupCols+math.floor(within/S.bankGridRows),within%S.bankGridRows
end
local function buildGrid(host)
 local grid=CreateFrame("Frame",nil,host)
 host.grid=grid;grid:SetSize(S.bankGridW,S.bankGridH);W.Surface(grid,"raised")
 local function makeLine(parent)
  local row=CreateFrame("Frame",nil,parent)
  row.cells={}
  for col=S.indexBase,S.bankGridCols do
   local cell=CreateFrame("Button",nil,row)
   W.Surface(cell,"base")
   cell.border=W.RoundedPaint(cell,"BORDER",function(t)t:SetVertexColor(unpack(T.color.line))end,S.radius,"ring")
   cell.focus=W.FocusRing(cell);cell.focus:Hide()
   cell.icon=W.Texture(cell);cell.icon:SetPoint("CENTER")
   cell.count=W.Label(cell,"","caps");cell.count:SetPoint("BOTTOMRIGHT",-S.grid,S.pixel);cell.count:SetJustifyH("RIGHT")
   cell.price=W.Label(cell,"","caps");cell.price:SetPoint("BOTTOMLEFT",S.grid,S.pixel)
   cell.price:SetFont(T.font.text,T.type.bankFine,"OUTLINE")
   cell.badge=W.Label(cell,"","caps");cell.badge:SetPoint("TOPRIGHT",-S.grid,-S.pixel)
   cell.unpriced=W.Texture(cell)
   cell.unpriced:SetSize(S.grid+S.pixel,S.grid+S.pixel)
   cell.unpriced:SetPoint("TOPLEFT",S.grid+S.pixel,-S.grid-S.pixel)
   cell.unpriced:SetVertexColor(unpack(T.color.queued));W.Mask(cell,cell.unpriced,true)
   cell.unpriced:Hide()
   cell:SetScript("OnEnter",function()cell.focus:Show();W.Animate(cell,"hover");V.Tooltip(cell)end)
   cell:SetScript("OnLeave",function()cell.focus:Hide();cell:SetAlpha(S.full);GameTooltip:Hide()end)
   cell:SetScript("OnHide",function()if GameTooltip:GetOwner()==cell then GameTooltip:Hide()end end)
   cell:RegisterForClicks("LeftButtonUp","RightButtonUp")
   cell:SetScript("OnClick",function(_,mouse)
    if ns.BankVault and UI.Held(host,"vaultData") then ns.BankVault.Click(host,cell,mouse)
    elseif cell.slot and not cell.slot.empty and cell:IsVisible() then V.InsertLink(cell.slot)end
   end)
   row.cells[col]=cell
  end
  return row
 end
 local function bind(row,line)
  local width=(row:GetWidth()-S.grid*(S.bankGridCols-1))/S.bankGridCols
  local height=grid.cellHeight or S.bankSlot
  local icon=math.min(S.bankSlotIcon,height-S.grid-S.pixel,width-S.grid-S.pixel)
  row:SetHeight(height)
  for col,entry in ipairs(line)do
   local cell=row.cells[col]
   ns.Layout.Place(cell,row,(col-1)*(width+S.grid),0,width,height)
   cell.icon:SetSize(math.max(S.indexBase,icon),math.max(S.indexBase,icon))
   cell.count:SetFont(T.font.text,(entry.count or S.zero)>=S.bankStackThreshold and T.type.bankFine or T.type.caps,"OUTLINE")
   cell.slot=entry
   cell.tip=entry.name or (entry.empty and "Empty slot"or "Item #"..entry.itemId)
   cell.count:SetText(entry.count and entry.count>1 and entry.count or "")
   cell.icon:SetShown(not entry.empty)
   local info=not entry.empty and itemInfo(entry.itemId)or {}
   cell.slotIcon=info.icon or T.media.bankUnknown
   cell.icon:SetTexture(cell.slotIcon)
   cell.border:SetVertexColor(unpack(entry.empty and T.color.line or T.Quality(info.quality)))
   if ns.BankVault and host.vaultData then ns.BankVault.BindSlot(host,cell,entry)end
  end
 end
 local list=W.WholeList(grid,makeLine,bind,function(_,index)return index end,S.bankSlotPitch)
 grid.list=list;grid.box=list.box;grid.scrollBar=list.scrollBar;list.endGap=S.grid
 local render=list.Render
 function list:Render()
  if host.vaultData then host.vaultData.anchor=nil end
  render(self)
  if host.vaultChoice and ns.BankVault then ns.BankVault.LayoutPopover(host)end
 end
 function grid:Refresh(rows,key)
  self.rows,self.key=rows,key
  if self.cellHeight then list:Refresh(rows,nil,key)end
 end
 function grid:Resize(width,height)
  local innerH=height-S.rowPad*S.officerSecond
  local pitch=math.max(S.vaultSlotMin+S.grid,math.floor((innerH+S.grid)/S.bankGridRows))
  self.cellHeight=pitch-S.grid
  list.fixedExtent=pitch
  ns.Layout.Place(list,self,S.rowPad,S.rowPad,width-S.rowPad*S.officerSecond,innerH)
  if self.rows then self:Refresh(self.rows,self.key)end
  self.scrollViewport,self.contentExtent=innerH,list.contentExtent or 0
 end
end
local function gridRows(slots)
 local rows={};for i=S.indexBase,S.bankGridRows do rows[i]={} end
 for _,slot in ipairs(slots or {}) do local col,row=V.GridPosition(slot.slot);rows[row+S.indexBase][col+S.indexBase]=slot end
 return rows
end
V.pageHelpers={tip=tip,itemInfo=itemInfo,label=label,gameText=gameText,classOf=classOf,exactSlot=exactSlot,donorRow=donorRow,field=field,cycle=cycle,buildGrid=buildGrid,gridRows=gridRows}
function V.HomeData()
 local ctx=V.Context();local h=V.Header(V.Records(),ctx);local entries=V.Entries();local donors=V.Donors(entries or {},ctx,"7 days")
 return {gold=h.gold and h.gold.copper,at=h.at,scanner=h.scanner,stale=h.stale,top=donors[S.indexBase]}
end
function V.BuildHome(host)
 host.bank=W.Button(host,"",function() if not W.Blocked() then UI.SelectPage("bank") end end);host.bank:SetSize(S.contentW,S.bankHomeH);host.bank:SetPoint("TOPLEFT",S.zero,S.bankHomeY)
 host.bank.measure=label(host.bank,"",S.zero,S.zero,S.contentW);host.bank.measure:Hide()
 host.bank.gold=label(host.bank,"",S.pad,-S.gap,S.bankHomeGoldW,"small")
 host.bank.gold:SetSpacing(S.lineGap)
 host.bank.changed=label(host.bank,"",S.bankHeaderStatsX,-S.gap,S.bankHeaderStatsW,"caps",true)
 host.bank.changed:SetSpacing(S.lineGap)
 host.bank.donorLabel=label(host.bank,"TOP DONOR · 7 DAYS",S.bankHomeDonorX,-S.gap,S.bankHomeDonorW,"caps",true)
 host.bank.rewards=W.Button(host.bank,"Rewards",function()if not W.Blocked()then ns.MemberPoints.Jump()end end);host.bank.rewards:SetSize(S.pointsHomeLinkW,S.buttonH);host.bank.rewards:SetPoint("TOPRIGHT",-S.pad,-S.rowPad);W.Chevron(host.bank.rewards);host.bank.rewards:Hide()
 host.bank.donor=label(host.bank,"",S.bankHomeDonorX,-S.rowPad-T.type.caps-S.lineGap,S.bankHomeDonorW,"small",false,true)
end
function V.RefreshHome(host)
 if W.Blocked() or not host:IsVisible() then return end
 local d=V.HomeData();host.bank.data=d;host.bank.gold:SetText("GUILD BANK\n"..(d.gold and V.PlainMoney(d.gold) or "Open the bank once"))
 host.bank.changed:SetText("Contents last changed\n"..V.Changed(d.at,V.Context().now))
 host.bank.donor.gameName=d.top~=nil;if d.top then gameText(host.bank.donor,host.bank.measure,d.top.name) else host.bank.donor:SetText("No donor this week") end
 local points=ns.MemberPoints and ns.MemberPoints.State();local started=ns.MemberPoints and ns.MemberPoints.Started(points)
 host.bank.rewards:SetShown(not not started);host.bank.donorLabel:SetShown(not started);host.bank.donor:SetShown(not started)
 if started then local b=ns.Points.Balance(points,ns.Sync.me);host.bank.changed:SetText("Your points "..b.available.."\nAvailable for rewards")end
 tip(host.bank,"Guild bank\n"..(d.top and ("Top donor this week: "..d.top.name) or "No donor this week").."\n"..(d.stale and "Contents are stale" or "Browse shared contents"))
end
function V.Drawer(drawer,member)
 if W.Blocked() or not drawer:IsVisible() then return end
 if not drawer.bankTabs then
  drawer.bankMode="Crafting"
  drawer.bankTabs=W.Segmented(drawer,{"Crafting","Bank"},function() return drawer.bankMode end,function(v)
   if W.Blocked() then return end;drawer.bankMode=v
   if v=="Crafting" then P.Drawer(drawer,drawer.member) end;V.Drawer(drawer,drawer.member)
  end,S.bankControlW)
 end
 if drawer.professions then
  drawer.professions:SetShown(drawer.bankMode=="Crafting" and #(drawer.professions.rows or {})>S.zero)
 end
 drawer.more:SetShown(drawer.bankMode=="Crafting" and (not drawer.professions or #(drawer.professions.rows or {})==S.zero));drawer.bankTabs:Refresh()
 if drawer.bankMode~="Bank" then if drawer.bank then drawer.bank:Hide() end;ns.Layout.DrawerContent(drawer);return end
 if not drawer.bank then
  drawer.bank=CreateFrame("Frame",nil,drawer)
  drawer.bank.gold=label(drawer.bank,"",S.zero,-S.rowPad,S.profDrawerW,"small")
  drawer.bank.items=label(drawer.bank,"",S.zero,-S.rowPad,S.profDrawerW,"caps",true)
  drawer.bank.missing=W.Label(drawer.bank,"No bank activity shared for this member.","small",true)
  drawer.bank.list=V.List(drawer.bank,S.profDrawerW,S.hitMin,S.bankDrawerExtent,function(row,e)
   local verb=(T.bankKind[e.kind] or T.bankKind.move).verb
   row.title.gameName=false;row.title:SetText(verb..(e.item and " ×"..(e.count or S.zero) or ""))
   if e.item and e.item>S.zero then
    local info=itemInfo(e.item);row.icon:Show();row.icon:SetTexture(info.icon or T.media.bankUnknown);row.meta.gameName=info.name~=nil
    if info.name then gameText(row.meta,row.measure,info.name) else row.meta:SetText("Item #"..e.item) end
    row.meta:SetTextColor(unpack(T.Quality(info.quality)))
   else row.meta.gameName=false;row.meta:SetText(e.copper and V.Money(e.copper) or "History gap") end
   row.tip=(e.who or "Unknown member").." "..verb.." "..(e.item and (V.Context().itemName(e.item) or ("Item #"..e.item)) or V.PlainMoney(e.copper))
   row.bounds=select(S.indexBase+S.indexBase,V.Time(e,V.Context().now));row.ambiguous=e.ambiguous
  end)
 end
 drawer.bank.gold:SetSpacing(S.lineGap)
 drawer.bank.items:ClearAllPoints();drawer.bank.items:SetPoint("TOPLEFT",drawer.bank.gold,"BOTTOMLEFT",S.zero,-S.lineGap)
 drawer.bank:Show()
 local entries=V.Entries() or {};local totals=L.Totals(entries)[member.name] or {goldDeposited=S.zero,deposited={}}
 local count,value=S.zero,S.zero;local ctx=V.Context();for id,n in pairs(totals.deposited) do count=count+n;value=value+(ctx.vendorValue and ctx.vendorValue(id) or S.zero)*n end
 drawer.bank.gold:SetText("Donated\n"..V.Money(totals.goldDeposited));drawer.bank.items:SetText(count.." items · "..V.Money(value))
 local points=ns.MemberPoints and ns.MemberPoints.State()
 if ns.MemberPoints and ns.MemberPoints.Started(points)then
  local b=ns.Points.Balance(points,member.name)
  drawer.bank.gold:SetText("Donated\n"..V.Money(totals.goldDeposited).."\nPoints balance "..b.balance)
  drawer.bank.items:SetText(count.." items\nLifetime earned "..b.lifetimeEarned.." points")
 end
 drawer.bank.gold:SetHeight(drawer.bank.gold:GetStringHeight());drawer.bank.items:SetHeight(drawer.bank.items:GetStringHeight())
 local rows=L.Entries(entries,{member=member.name,limit=S.bankRecent},ctx)
 drawer.bank.totals=totals;drawer.bank.list:Refresh(rows,member.name)
 drawer.bank.list:SetShown(#rows>S.zero);drawer.bank.missing:SetShown(#rows==S.zero)
 ns.Layout.DrawerContent(drawer)
end

function V.LayoutSummary(host)
 local active=host.statTiles[5]:IsShown() and S.bankPointsTile or S.bankStatCount
 local width=host.head:GetWidth()/active
 for i=S.indexBase,active do
  local t=host.statTiles[i]
  ns.Layout.Place(t,host.head,(i-1)*width,0,width,S.bankSummaryH)
  t.value:SetWidth(width-S.rowPad*S.officerSecond)
  if i==S.bankStatCount and host.changed.gameName then
   local h=UI.Held(host,"snapshot").header
   t.value:SetText(ns.Model.Relative(h.at,UI.Held(host,"snapshot").ctx.now).." · "..h.scanner)
   P.WordText(t.value,host.measure,t.value:GetText(),S.profNameLines)
  end
 end
end

function V.Layout(host)
 local L=ns.Layout;local d=UI.Held(host,"snapshot");if not d then return end
 local function p(name,f,weight,min)return L.Panel(host,name,f,weight,min)end
 local mode=V.state.mode
 host.layoutException=d.empty and 'No shared bank contents for this view; show its existing next step in a compact card.'or nil
 local rows={L.Fixed(p('Bank balance and scan',host.head),S.bankSummaryH),L.Fixed(p('Bank views',host.modePanel),S.buttonH)}
 if mode~='Vault'then
  if not host.filterPanel then
   host.filterPanel=CreateFrame('Frame',nil,host)
   for _,key in ipairs({'filter','quality','type','slotFilter','usable','sort','member','tabFilter','historyMode','valueToggle','period','valuation'})do
    host[key]:SetParent(host.filterPanel)
   end
  end
  host.filterPanel:Show();rows[#rows+S.indexBase]=L.Fixed(p('Bank filters',host.filterPanel),S.buttonH)
 elseif host.filterPanel then host.filterPanel:Hide()end
 if d.empty then
  if mode=='Vault' and host.tabHost:IsShown()then rows[#rows+S.indexBase]=L.Fixed(p('Vault tabs',host.tabHost),S.bankSummaryH)end
  if mode=='Vault' and host.checkout and host.checkout:IsShown()then
   local empty=p('Bank next step',host.blank,S.officerSecond,S.vaultSlotMin*S.bankGridCols)
   empty.fitHeight=function(width)return host.empty:FitHeight(width)end
   rows[#rows+1]={empty,ns.BankVault.DockPanel(host)}
  else rows[#rows+1]={p('Bank next step',host.blank),maxH=host.empty:FitHeight(host:GetWidth())}end
  if host.pinned:IsShown()then rows[#rows+S.indexBase]=L.Fixed(p('Your donations',host.pinned),S.bankPinnedH)end
 elseif mode=='Vault'then
  rows[#rows+S.indexBase]=L.Fixed(p('Vault tabs',host.tabHost),S.bankSummaryH)
  local grid={p('Vault contents',host.grid,S.officerSecond,S.vaultSlotMin*S.bankGridCols)}
  if host.checkout and host.checkout:IsShown()then grid[2]=ns.BankVault.DockPanel(host)end
  rows[#rows+1]=grid
 elseif mode=='Stock'then
  rows[#rows+S.indexBase]={L.TablePanel(host,host.stock,'Stock',S.bankTableWeight,S.bankTableMin),L.TablePanel(host,host.detail,'Locations and recent activity',S.full,S.bankDetailMin)}
 elseif mode=='History'then rows[#rows+S.indexBase]={L.TablePanel(host,host.history,'Bank history')}
 else
  rows[#rows+S.indexBase]=L.Fixed(p('Top donors',host.podium),S.bankPodiumH+S.section+S.rowPad*S.officerSecond)
  local summary={L.TablePanel(host,host.donors,'Donors',S.bankTableWeight,S.bankTableMin)}
  if #(host.detail.rows or {})>0 then summary[2]=L.TablePanel(host,host.detail,'Donations',S.full,S.bankDetailMin)
  else host.detail.panel:Hide()end
  rows[#rows+1]=summary
  if host.pinned:IsShown()then rows[#rows+S.indexBase]=L.Fixed(p('Your donations',host.pinned),S.bankPinnedH)end
 end
 if mode=='Vault'and host.checkout then
  if host.checkoutResult:IsShown()then rows[#rows+1]=L.Fixed(p('Checkout result',host.checkoutResult),S.buttonH)end
 end
 L.Render(host,rows)
 V.LayoutSummary(host)
 if mode=='Vault'and not d.empty then host.grid:Resize(host.grid:GetWidth(),host.grid:GetHeight())end
 if host.filterPanel and host.filterPanel:IsShown()then
  local function segments(f,x,w,choices)
   L.Place(f,host.filterPanel,x,0,w,S.buttonH)
   local slot=(w-S.segmentGap*(#choices-1))/#choices
   for i,key in ipairs(choices)do L.Place(f.buttons[key],f,(i-1)*(slot+S.segmentGap),0,slot,S.buttonH)end
  end
  local function row(controls,weights)
   local total=S.zero
   for _,weight in ipairs(weights)do total=total+weight end
   local width=host:GetWidth()-S.rowGap*(#controls-1)
   local x=S.zero
   for i,f in ipairs(controls)do
    local w=width*weights[i]/total
    if f==host.sort then segments(f,x,w,{"Name","Count","Quality"})
    elseif f==host.historyMode then segments(f,x,w,{"All","Items","Gold"})
    elseif f==host.period then segments(f,x,w,{"7 days","30 days","All time"})
    else
     L.Place(f,host.filterPanel,x,0,w,S.buttonH)
     if f.label then f.label:SetWidth(w-S.grid*S.officerSecond)end
    end
    x=x+w+S.rowGap
   end
  end
  if mode=='Stock'then row({host.filter,host.quality,host.type,host.slotFilter,host.usable,host.sort},S.bankStockFilterWeights)
  elseif mode=='History'then row({host.filter,host.member,host.tabFilter,host.historyMode},S.bankHistoryFilterWeights)
  elseif host.valueToggle:IsShown()then row({host.period,host.valueToggle,host.valuation},S.bankDonorFilterWeights)
  else row({host.period,host.valuation},S.bankDonorSimpleWeights)end
 end
 if mode=='Donors' and host.podium:IsShown()then
  local contentW=host.podium:GetWidth()-S.rowPad*S.officerSecond
  local cardW=(contentW-S.rowGap*(#host.podium.cards-1))/#host.podium.cards
  for i,card in ipairs(host.podium.cards)do
   if card:IsShown()then
    local top=S.rowPad+S.section+(i==1 and 0 or S.bankPodiumLift)
    L.Place(card,host.podium,S.rowPad+T.bankPodiumOrder[i]*(cardW+S.rowGap),top,cardW,card:GetHeight())
    V.LayoutRow(card)
   end
  end
 end
 if mode=='Vault' and host.tabHost:IsShown()then
  local available=host.tabHost:GetWidth()-S.grid*(#host.tabs-1)
  local iconW=S.iconSmall+S.grid
  local inset=S.grid+S.pixel
  local minimum,totalDemand=S.zero,S.zero
  local sizes={}
  for i,b in ipairs(host.tabs)do
   local measure=host.measure
   measure:SetFont(b.label:GetFont())
   measure:SetText(b.fallback)
   local fallbackW=measure:GetStringWidth()
   measure:SetText(b.name)
   local nameW=measure:GetStringWidth()
   local suffix=b.fill:GetText()~="" and b.fill:GetStringWidth()+S.grid or S.zero
   local chrome=inset*S.officerSecond+suffix
   local fixed=chrome+math.min(fallbackW,nameW)
   local demand=chrome+nameW-fixed
   sizes[i]={fixed=fixed,demand=demand,chrome=chrome,nameW=nameW}
   minimum=minimum+fixed;totalDemand=totalDemand+demand
  end
  local showIcons=minimum+iconW*#host.tabs<=available
  if not showIcons then iconW=S.zero end
  local extra=math.max(S.zero,available-minimum-iconW*#host.tabs)
  local share=math.max(S.zero,extra-totalDemand)/math.max(S.indexBase,#host.tabs)
  local ratio=totalDemand>S.zero and math.min(S.full,extra/totalDemand) or S.zero
  local x=S.zero
  for i,b in ipairs(host.tabs)do
   local size=sizes[i]
   local width=size.fixed+size.demand*ratio+share+iconW
   L.Place(b,host.tabHost,x,S.zero,width,S.bankSummaryH)
   local nameW=width-size.chrome-iconW
   b.icon:SetShown(showIcons)
   b.label:ClearAllPoints();b.label:SetPoint("LEFT",inset+iconW,S.zero)
   b.label:SetWidth(nameW);b.label:SetText(b.name)
   if size.nameW>nameW+S.half then
    host.measure:SetFont(b.label:GetFont())
    P.WordText(b.label,host.measure,b.name,S.profNameLines)
    if b.label:GetText():match("^%s*…$") or b.label:GetText()=="" then b.label:SetText(b.fallback)end
   end
   x=x+width+S.grid
  end
 end
 if mode=='Vault' and ns.BankVault and host.checkout then
   ns.BankVault.LayoutCheckoutTab(host)
   if d.empty then host.vaultPopover:Hide()else ns.BankVault.LayoutPopover(host)end
 end
end

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["BankView.lua"]=true end
