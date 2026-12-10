-- WoW wiring: one real client. Events, AceComm transport, roster, card dataset, slash command.
local addonName, ns = ...
local CreateFrame=ns.Errors.CreateFrame
local C_Timer=ns.Errors.Timer

local ADDON_VERSION = "0.11.14"
ns.VERSION = ADDON_VERSION
local AceComm = LibStub("AceComm-3.0")

local initialize, saveBridge
-- The last published website export, kept as one string between the moments the
-- client writes the saved file. The addon never reads the export itself.
local parkedExport
-- While anything else still holds the parked table, hand that same table back.
local parkedTable=setmetatable({},{__mode="v"})
local selectedGuild,candidateGuild
local generation=0
local committed=false
local addonLoaded, playerLoggedIn, playerInWorld = false, false, false
local runtimeFrames = {}
-- For /ph mem: how many loading screens this login has seen, and the data of
-- the guild sessions before the current one (held weakly: alive only if leaked).
local loadingScreens = 0
local earlierSessions = setmetatable({}, { __mode = "k" })
local sessionRoots = {}
function ns.LoadingScreens() return loadingScreens end
function ns.EarlierSessions() return earlierSessions end
local runtimeRelease = {}
initialize=function(guild)
  ns.ready=false
  ns.BridgeClient,ns.Craft=nil,nil
  if ns.CraftingView then ns.CraftingView.Reset() end
  saveBridge=nil
  ns.Errors.log=nil
  generation=generation+1
  local epoch=generation
  committed=false
  -- A frame cannot be destroyed. Its scripts are the only thing that keeps the
  -- previous guild session (and its whole copy of the saved data) reachable.
  for _,frame in ipairs(runtimeFrames) do frame:UnregisterAllEvents() end
  for _,release in ipairs(runtimeRelease) do release() end
  runtimeFrames = {};runtimeRelease = {}
  for _,root in ipairs(sessionRoots) do earlierSessions[root] = true end
  sessionRoots = {}
  local function live()return guild~=nil and epoch==generation and committed and selectedGuild==guild and IsInGuild()and GetGuildInfo("player")==guild end
  local function after(seconds,fn,label)C_Timer.After(seconds,function()if ns.Errors.measuring then ns.Errors.Label(label or "timer Core")end;if live()then fn()end end)end
  local function runtimeFrame(...)
   local f=CreateFrame(...)
   if guild then runtimeFrames[#runtimeFrames+1]=f
   else f.RegisterEvent=function()end end
   local set=f.SetScript
   local scripts={}
   f.SetScript=function(self,event,fn)scripts[event]=true;return set(self,event,function(...)if live()then return fn(...)end end)end
   runtimeRelease[#runtimeRelease+1]=function()for event in pairs(scripts)do set(f,event,nil)end;f.SetScript=set end
   return f
  end
  local function guard(service,methods)
   for _,method in ipairs(methods)do local fn=service[method]
    if fn then service[method]=function(...)if not live()then return false,"Loading guild…"end;return fn(...)end end
   end
  end
  ns.Startup.Check()
  -- SavedVariables are now supplied by the client; bind the module services here.
  local db = ns.Stores.Begin(PlaceholderDB,guild)
  ns.DB = db
  sessionRoots[#sessionRoots+1] = db
  for _,key in ipairs({"ui","datasets","provenance","professions","professionNames","bank","ledger","points","pointsBackups","errors","debug"})do
    if type(db[key])~="table"then db[key]={}end
  end
  db.ui.lastSeen=db.ui.lastSeen or {}
  db.bank.tabs=db.bank.tabs or {}
  db.ledger.serial=db.ledger.serial or 0
  db.points.rankNames=db.points.rankNames or {}
  if guild then
   ns.Stores.Restore(db,GetServerTime())
   if #db.pointsBackups==0 then ns.Stores.Backup(db,GetServerTime(),ADDON_VERSION)end
  end
  ns.Errors.Bind(db)
  for _,file in ipairs(ns.Startup.missing)do
   local found=false;for _,r in ipairs(db.errors)do if r.where=="load:"..file then found=true end end
   if not found then ns.Errors.Record("load:"..file,"file did not load: "..file)end
  end
  if ns.pendingWho then db.debug.who=ns.pendingWho end
  ns.UI.Init(db)
  ns.Startup.RecoverPages()

local function lockdown()
  return C_ChatInfo ~= nil and C_ChatInfo.InChatMessagingLockdown ~= nil and C_ChatInfo.InChatMessagingLockdown() == true
end

local identity=ns.Identity.Snapshot()
local me=ns.Identity.Player(identity)
local function identityEnv(env)
 env.me=nil
 return setmetatable(env,{__index=function(_,key)if key=="me"then return me end end})
end
local function migrateIdentity()
 for key,store in pairs(db.datasets)do
  if key=="card"or key=="prof"or key=="bank"or key=="pointreq"then ns.Identity.Rekey(store,identity,true)end
 end
 ns.Identity.Rekey(db.professions,identity)
 ns.Identity.Rekey(db.ui.lastSeen,identity)
end
migrateIdentity()
if guild then ns.Bank.Recover(db, PlaceholderDB, guild, me, identity, GetServerTime()) end
-- Who is in the guild, in which rank, with which note and GUID: compared with
-- the rows already held, without building anything. While that is unchanged the
-- roster snapshot stands, and only what moves on its own (level, zone, presence,
-- the row's place in the client's list) is refreshed in its rows.
-- The comparison does not depend on the order of the rows: the client moves a
-- row when its member goes on or offline, and that changes nothing kept here.
local heldNames,heldRows,heldCount,heldWho,heldFor
local rosterPass=0
local function rosterWho()
 return tostring(type(GetRealmName)=="function"and GetRealmName()or "")..":"..tostring(type(UnitGUID)=="function"and UnitGUID("player")or "")..":"..tostring(type(UnitName)=="function"and UnitName("player")or "")
end
local function rosterUnchanged()
 local count=IsInGuild()and GetNumGuildMembers()or 0
 if not heldRows or count~=heldCount then return false end
 rosterPass=rosterPass+1
 local pass=rosterPass
 for index=1,count do
  local v1,v2,v3,v4,v5,v6,v7,v8,v9,v10,v11,v12,v13,v14,v15,v16,v17,v18,v19,v20=GetGuildRosterInfo(index)
  local row=heldRows[v1 or false]
  if not row or row.pass==pass then return false end
  local v=row.values
  if v[2]~=v2 or v[3]~=v3 or v[7]~=v7 or v[17]~=v17 then return false end
  row.pass=pass;row.index=index
  v[4],v[5],v[6],v[8],v[9],v[10]=v4,v5,v6,v8,v9,v10
  v[11],v[12],v[13],v[14],v[15],v[16],v[18],v[19],v[20]=v11,v12,v13,v14,v15,v16,v18,v19,v20
 end
 return rosterWho()==heldWho
end
-- One roster read per roster event and instant: the many callers inside one
-- handler (a sync message checks access per record) share it.
local rosterEpoch,readEpoch,readAt,readCount=0,-1,nil,nil
local rosterChanges=0
local function holdRows()
 heldNames,heldRows,heldCount,heldFor={}, {},0,identity
 for _,row in ipairs(identity.rows)do
  heldNames[#heldNames+1]=row.key
  -- Two rows under one name cannot be told apart: such a roster is read in full every time.
  if heldRows[row.fullName]then heldCount=-1 elseif heldCount>=0 then heldCount=heldCount+1 end
  heldRows[row.fullName]=row
 end
 if heldCount~=(IsInGuild()and GetNumGuildMembers()or 0)then heldCount=-1 end
end
local function rosterNames()
 local count=IsInGuild()and GetNumGuildMembers()or 0
 if heldNames and readEpoch==rosterEpoch and readAt==GetTime()and readCount==count then return heldNames,identity.complete end
 -- The website export replaces the snapshot with a fresh one of its own: the
 -- rows compared and refreshed here must be the rows of the snapshot in use.
 -- The first read of a session always takes its own snapshot.
 if heldFor and heldFor~=identity then holdRows()end
 if not heldFor or not rosterUnchanged()then
  identity=ns.Identity.Snapshot()
  local nextMe=ns.Identity.Player(identity)
  if identity.own then me=nextMe end
  rosterChanges=rosterChanges+1
  -- Realm, player GUID and player name as of this snapshot: a change in any of them takes a new one.
  heldWho=rosterWho()
  holdRows()
 end
 if live()then migrateIdentity()end
 readEpoch,readAt,readCount=rosterEpoch,GetTime(),count
 if ns.Sync then ns.Sync.me=me;ns.Sync.identity=identity end
 return heldNames,identity.complete
end
ns.RosterChanged=function()rosterEpoch=rosterEpoch+1 end

-- Presence is read from the member's own roster row at the moment of sending;
-- the row's place is remembered, and searched for again when the client moves it.
local rosterPlace={}
local function memberOnline(key)
  local place=rosterPlace[key]
  if place then
    local name,_,_,_,_,_,_,_,online=GetGuildRosterInfo(place.index)
    if name==place.name then return online==true end
  end
  local realm=GetRealmName and GetRealmName()
  for index=1,IsInGuild()and GetNumGuildMembers()or 0 do
    local name,_,_,_,_,_,_,_,online=GetGuildRosterInfo(index)
    if name and ns.Identity.Character(name,realm)==key then
      rosterPlace[key]={index=index,name=name}
      return online==true
    end
  end
  return false
end

local sync
sync = ns.SyncModule.New(identityEnv({
  me = me,
  identity = identity,
  addonVersion = ADDON_VERSION,
  db = db,
  canUse = live,
  onLink = function(sender, body) if ns.BridgeClient then ns.BridgeClient.Relay(sender, body) end end,
  beforePointsChange = function()ns.Stores.Backup(db,GetServerTime(),ADDON_VERSION)end,
  now = function() return GetServerTime() end,
  after=function(seconds,fn)after(seconds,fn,"timer Sync")end,
  random = function(lo, hi) return math.random(lo, hi) end,
  isLocked = lockdown,
  online = memberOnline,
  clock = function() return GetTime() end,
  transmit = function(dist, target, text, onChunk, entry)
    local to=ns.Sync and ns.Sync.Target(target)or target
    local canSend=live
    -- Asked again for every chunk: a long message can outlast its recipient.
    if dist=="WHISPER"then canSend=function()
      if not live()then return false end
      if entry.offline or not sync.CanWhisper(target)then entry.offline=true;return false end
      sync.NoteWhisper(to)
      return true
    end end
    AceComm:SendCommMessage(ns.SyncModule.PREFIX, text, dist, to, "NORMAL", ns.Errors.Wrap("comm:chunk",function(e, sent, total, didSend)
      onChunk(e, sent, total, didSend)
      if sent >= total then ns.UI.Notice() end
    end), entry, canSend)
  end,
}))
ns.Sync = sync
-- A roster a few seconds stale can still let one whisper out; hide the game's
-- answer to it, and only that.
if not ns.NotFoundFilter then
  ns.NotFoundFilter=function(_,_,message)return ns.Sync~=nil and ns.Sync.HidesNotFound(message)end
  local addFilter=ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter or ChatFrame_AddMessageEventFilter
  if type(addFilter)=="function"then addFilter("CHAT_MSG_SYSTEM",ns.NotFoundFilter)end
end

-- Professions: the client is only read here (see Professions.lua for the rules).
local function tradeCall(name, ...)
  local api = C_TradeSkillUI
  local fn = api and api[name]
  if type(fn) ~= "function" then return nil end
  local ok, a = pcall(fn, ...)
  if ok then return a end
  return nil
end
local fullyInWorld = playerInWorld
local function guildName()return guild end
local professionToast
local prof = ns.Professions.New(identityEnv({
  me = me,
  db = db,
  changed = function() ns.UI.RequestRefresh() end,
  now = function() return GetServerTime() end,
  refresh = function() sync.OwnRefresh("prof") end,
  shareOn = function() return ns.UI.db.shareProfessions ~= false end,
  inCombat = function() return InCombatLockdown() end,
  isLocked = lockdown,
  myClass = function() local _, class = UnitClass("player") return class end,
  after=function(seconds,fn)after(seconds,fn,"timer Professions")end,
  inWorld = function() return fullyInWorld end,
  print = function(text) print("<placeholder> " .. text) end,
  toast = function(member) professionToast = member; return ns.Toast.Enqueue(member) end,
  promptChanged = function(note)
    if professionToast then ns.Toast.UpdateNote(professionToast, note) end
    ns.UI.RequestRefresh()
  end,
  professions = function()
    if type(GetProfessions) ~= "function" or type(GetProfessionInfo) ~= "function" then return nil end
    local list, slots = {}, { GetProfessions() }
    for i = 1, 6 do
      local index = slots[i]
      if index then
        local name, _, rank, maxRank, _, _, line = GetProfessionInfo(index)
        if type(line) ~= "number" or type(name) ~= "string" or name == ""
          or type(rank) ~= "number" or type(maxRank) ~= "number" then return list, false end
        list[#list + 1] = { line = line, rank = rank, max = maxRank, name = name }
      end
    end
    return list
  end,
  baseInfo = function()
    local child = tradeCall("GetChildProfessionInfo")
    if type(child) == "table" and (tonumber(child.professionID) or 0) ~= 0 then return child end
    return tradeCall("GetBaseProfessionInfo")
  end,
  recipeIDs = function() return tradeCall("GetAllRecipeIDs") end,
  recipeInfo = function(id) return tradeCall("GetRecipeInfo", id) end,
  isPlayerSpell = function(id)
    if type(IsPlayerSpell) ~= "function" then return nil end
    local ok, known = pcall(IsPlayerSpell, id)
    if ok and type(known) == "boolean" then return known end
    return nil
  end,
  dataChanging = function() return tradeCall("IsDataSourceChanging") == true end,
  linked = function() return tradeCall("IsTradeSkillLinked") == true end,
  guild = function() return tradeCall("IsTradeSkillGuild") == true end,
  npc = function() return tradeCall("IsNPCCrafting") == true end,
}))
guard(prof,{"ScanSkillLines","OnTradeSkillList","OnNewRecipe","SettingChanged"})
ns.Prof = prof

-- Guild bank: the client is only read here (see Bank.lua for the rules). Reads happen inside an
-- open vault session; the one request the addon makes is the tab query. Nothing is moved.
local function bankCall(name, ...)
  local fn = _G[name]
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c = pcall(fn, ...)
  if ok then return a, b, c end
  return nil
end

local function bankItemInfo(id)
  local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  if type(get) ~= "function" then return nil end
  local ok, name, _, quality, _, _, class, subclass, _, slot, _, vendorValue = pcall(get, id)
  if not ok or type(name) ~= "string" or name == "" then
    -- Not loaded yet: ask for it, and redraw when it arrives. Names never travel.
    pcall(function()
      Item:CreateFromItemID(id):ContinueOnItemLoad(ns.Errors.Wrap("item:loaded",function() ns.UI.itemEpoch=(ns.UI.itemEpoch or 0)+1;ns.UI.RequestRefresh() end))
    end)
    return nil
  end
  local usable
  if C_Item and type(C_Item.IsUsableItem) == "function" then
    local okU, u = pcall(C_Item.IsUsableItem, id)
    if okU and type(u) == "boolean" then usable = u end
  end
  return { name = name, quality = quality, class = class, subclass = subclass, slot = slot, usable = usable, vendorValue = vendorValue }
end
ns.BankItemInfo = bankItemInfo
ns.BankContext = function()
  return {
    me = me, now = GetServerTime(), itemInfo = bankItemInfo,
    vendorValue = function(id) local info = bankItemInfo(id); return info and info.vendorValue end,
    itemName = function(id) local info = bankItemInfo(id) return info and info.name or nil end,
  }
end

sync.RegisterDataset("bank", {
  acceptRecord = ns.Bank.AcceptRecord,
  onChange = function() if ns.BankClient then ns.BankClient.Changed() end; ns.UI.RequestRefresh() end,
  getOwn = function() return ns.BankClient.Own() end,
})

local bank = ns.Bank.New(identityEnv({
  me = me,
  db = db,
  changed = function() ns.UI.RequestRefresh() end,
  now = function() return GetServerTime() end,
  refresh = function() return sync.OwnRefresh("bank") end,
  records = function() return sync.Records("bank") end,
  shareOn = function() return ns.UI.db.shareBankScans ~= false end,
  isOpen = function() return ns.BankOpen and ns.BankOpen.open end,
  inCombat = function() return InCombatLockdown() end,
  isLocked = lockdown,
  after=function(seconds,fn)after(seconds,fn,"timer Bank scan")end,
  inGuild = live,
  guild = guildName,
  numTabs = function() return (bankCall("GetNumGuildBankTabs")) end,
  currentTab = function() return (bankCall("GetCurrentGuildBankTab")) end,
  tabInfo = function(tab) return bankCall("GetGuildBankTabInfo", tab) end,
  slotLink = function(tab, slot)
    local link = bankCall("GetGuildBankItemLink", tab, slot)
    if ns.BankVault then ns.BankVault.RememberScanLink(guild,tab,slot,link)end
    return link
  end,
  slotCount = function(tab, slot) local _, count = bankCall("GetGuildBankItemInfo", tab, slot) return count end,
  money = function() return (bankCall("GetGuildBankMoney")) end,
  query = function(tab) bankCall("QueryGuildBankTab", tab) end,
}))
guard(bank,{"Open","Loaded","Changed","GuildChanged","SettingChanged"})
ns.BankClient = bank

-- Server-owned roster plus tag and authenticated admin actions. Rank is never supplied by addon messages.
local points
local function readGuildInformation()
 if type(GetGuildInfoText)~="function"then return nil end
 local ok,text=pcall(GetGuildInfoText);if ok and type(text)=="string"and text~=""then return text end
end
-- The access built from one roster snapshot, Guild Information text and rank
-- names is kept until one of them changes. Nobody may write into it.
local heldAccess,heldAccessIdentity,heldAccessInfo,heldAccessRanks,heldAccessMe
-- The website export replaces the roster snapshot with a fresh one on every
-- attempt. A snapshot with the same realm, own row and roster rows (key, rank,
-- rank name, note, full name, GUID) yields the same access, so the held one stands.
local function sameRoster(a,b)
 if a.realm~=b.realm or a.ownMethod~=b.ownMethod or (a.own and a.own.key)~=(b.own and b.own.key)or #a.rows~=#b.rows then return false end
 for i,row in ipairs(a.rows)do
  local other=b.rows[i]
  if not other or row.key~=other.key or row.rank~=other.rank or row.rankName~=other.rankName or row.note~=other.note or row.fullName~=other.fullName or row.guid~=other.guid then return false end
 end
 return true
end
local function pointsAccess(snapshot)
 if not snapshot then rosterNames();snapshot=identity end
 if heldAccess and snapshot~=heldAccessIdentity and snapshot==identity and sameRoster(snapshot,heldAccessIdentity)then heldAccessIdentity=snapshot end
 local info,ranks=readGuildInformation(),""
 if type(GuildControlGetRankName)=="function"then for index=0,ns.Points.MAX_RANK do
  local ok,value=pcall(GuildControlGetRankName,index+1);ranks=ranks.."\n"..(ok and type(value)=="string"and value or "")
 end end
 if heldAccess and snapshot==heldAccessIdentity and info==heldAccessInfo and ranks==heldAccessRanks and me==heldAccessMe then
  return points and points.HeldAccess(heldAccess)or heldAccess
 end
 local roster={}
 for _,row in ipairs(snapshot.rows)do if type(row.rank)=="number"then roster[row.key]={rank=row.rank,rankName=row.rankName,note=row.note,fullName=row.fullName,guid=row.guid}end end
 local access=ns.Points.AccessSource(roster,readGuildInformation())
 access.identityRows={}
 for _,row in ipairs(snapshot.rows)do access.identityRows[#access.identityRows+1]={key=row.key,fullName=row.fullName}end
 -- In name order, whatever order the client lists the roster in: the same
 -- members always give the same access (and the same saved points cache).
 local ordered=true
 for i=2,#access.identityRows do if tostring(access.identityRows[i-1].fullName)>tostring(access.identityRows[i].fullName)then ordered=false;break end end
 if not ordered then table.sort(access.identityRows,function(a,b)
  local x,y=tostring(a.fullName),tostring(b.fullName)
  if x==y then return tostring(a.key)<tostring(b.key)end;return x<y
 end)end
 access.realm=snapshot.realm
 access.playerKey=me
 access.ownMethod=snapshot.ownMethod
 access.ownKey=snapshot.own and snapshot.own.key
 access.rankNames={}
 if type(GuildControlGetRankName)=="function"then for index=0,ns.Points.MAX_RANK do
  local ok,value=pcall(GuildControlGetRankName,index+1);if ok and type(value)=="string"and value~=""then access.rankNames[index]=value end
 end end
 for _,row in pairs(roster)do access.rankNames[row.rank]=row.rankName end
 if snapshot==identity then heldAccess,heldAccessIdentity,heldAccessInfo,heldAccessRanks,heldAccessMe=access,snapshot,info,ranks,me end
 if points and heldAccess==access then return points.HeldAccess(access)end
 return points and points.EffectiveAccess(access)or access
end
-- Display presence never changes the authority/cache fingerprint.
function ns.PointsRosterMeta()
 local out={}
 if IsInGuild()then for i=1,GetNumGuildMembers()do
  local full,_,_,_,_,_,_,_,online,_,class=GetGuildRosterInfo(i)
  if full then out[ns.Identity.Character(full,GetRealmName and GetRealmName())]={online=online,class=class}end
 end end
 return out
end
local function scanInventoryHas(id,target,evidence)
 if evidence and evidence.trusted then return true end
 return not (ns.Identity.Same(points and points.Access()or pointsAccess(),id:match("^(.-):"),target) or ns.Points.Access(points and points.Access()or pointsAccess(),target).officer)
end
local function bankNeedsEvidence(sender)
 local ds=sync.datasets.banklog
 if not ds or not ds.provenance then return false end
 for id in pairs(ds.records)do if not scanInventoryHas(id,sender,ds.provenance[id])then return true end end
 return false
end
-- Bank history: read-only client API forwarding preserves every return position.
local function logCall(name, ...)
  local fn = _G[name]
  if type(fn) == "function" then
    local function forward(ok, ...) if ok then return ... end end
    return forward(pcall(fn, ...))
  end
end
local function windowShown()local f=ns.UI and ns.UI.frame;return f~=nil and f:IsShown()==true end
local identityPrint=0
-- A sum: the same members give the same print whatever order the client lists them in.
for _,row in ipairs(identity.rows)do identityPrint=(identityPrint+ns.Points.Checksum(tostring(row.key)..">"..tostring(row.fullName)))%16777213 end
local ledger
local function ledgerEvidence()return db.provenance.banklog or {}end
ledger = ns.BankLedger.New(identityEnv({
  resolve=function(raw)return identity.Resolve(raw)end,
  records=function()return db.datasets.banklog or {}end,evidence=ledgerEvidence,identityPrint=identityPrint,
  sleeps=true,keepAwake=windowShown,
  beforeChange=function()if points then points.Hold()end end,
  me = me, db = db, now = GetServerTime,
  after=function(s,fn)after(s,fn,"timer Bank ledger")end,
  shareOn = function() return ns.UI.db.shareBankScans ~= false end,
  isOpen = function() return ns.BankOpen and ns.BankOpen.open end,
  inGuild = live, guild = guildName,
  inCombat = InCombatLockdown, isLocked = lockdown,
  numTabs = function() return logCall("GetNumGuildBankTabs") end,
  tabInfo = function(tab) return logCall("GetGuildBankTabInfo", tab) end,
  currentTab = function() return logCall("GetCurrentGuildBankTab") end,
  maxTabs = MAX_GUILDBANK_TABS or ns.BankLedger.MAX_TABS,
  query = function(tab) return logCall("QueryGuildBankLog", tab) end,
  itemCount = function(tab) return logCall("GetNumGuildBankTransactions", tab) end,
  moneyCount = function() return logCall("GetNumGuildBankMoneyTransactions") end,
  itemRow = function(tab, i) return logCall("GetGuildBankTransaction", tab, i) end,
  moneyRow = function(i) return logCall("GetGuildBankMoneyTransaction", i) end,
  put = function(id, blob) return sync.AddOnlyPut("banklog", id, blob, true) end,
  changed = function()
    ns.UI.RequestRefresh()
    if points then local entries=ns.BankLedgerClient.View();if entries then points.SetLedger(entries,sync.datasets.banklog.provenance,ns.BankLedgerClient.Print())end end
  end,
  print = function(text) print("<placeholder> " .. text) end,
}))
guard(ledger,{"Open","Loaded","Receive","GuildChanged","SettingChanged","Debug"})
ns.BankLedgerClient = ledger
sync.RegisterAddOnly("banklog", {
  withSender = true,
  accept = function(id,blob,now,source)
    if not ledger.Accept(id,blob,now)then return false end
    local held=sync.datasets.banklog.provenance[id]
    return true,ns.Points.ScanEvidence(pointsAccess(),id,source,held)
  end,
  onAdd = ledger.Receive,
  onProvenance = function()
    ledger.EvidenceChanged()
    if points then local entries=ledger.View();if entries then points.SetLedger(entries,sync.datasets.banklog.provenance,ledger.Print())end end
  end,
  inventoryHas = scanInventoryHas, needEvidence = bankNeedsEvidence,
  canRelay = function(_,_,evidence)
    -- An officer's transport vouches: never launder an untrusted historical relay.
    return not ns.Points.Access(pointsAccess(),me).officer or evidence and evidence.trusted
  end,
  scope = function() return db.ledger.guild or "" end,
})

local function refreshPointsAccess()
 local pending=db.points and db.points.pendingSetup
 if pending then local tag=ns.Points.ParseTag(readGuildInformation());if tag and tag.tag==pending.tag then db.points.rankNames=pending.rankNames;db.points.pendingSetup=nil end end
 if not points then
  points=ns.Points.New(identityEnv({me=me,db=db,canUse=live,now=GetServerTime,access=pointsAccess,
   parks=true,keepAwake=windowShown,
   -- For checking a saved cache: the access of the roster as last read, with no roster read of its own.
   heldAccess=function()return pointsAccess(identity)end,ledgerPrint=function()return ledger.Print()end,
   -- The bank rows, held once by the bank ledger. Nil only while it is replaying.
   ledgerRows=function()
    local entries=ledger.View()
    if entries then return entries,ledger.Print(),ledger.Immutable(),ledgerEvidence()end
    if ledger.Busy()then return nil end
    return {},"unavailable",true,{}
   end,
   classify=function(item)
    local get=C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
    if type(get)~="function"then return nil end
    local ok,_,_,_,_,_,class,subclass=pcall(get,item)
    if ok and type(class)=="number"and type(subclass)=="number"then return class,subclass end
   end,
   requestItem=function(item)local request=C_Item and C_Item.RequestLoadItemDataByID;if type(request)=="function"then return pcall(request,item)end;return false end,
   requestOwner=db.datasets.pointreq and db.datasets.pointreq[me]and (db.datasets.pointreq[me].identityOwner or me),
   after=function(s,fn)after(s,fn,"timer Points")end,guild=function()return guild or ""end,
   changed=function()
    ns.UI.RequestRefresh();ns.Startup.Optional("MemberPoints","Observe")
    if points and not points.Busy()and points.HasCategories()and ns.BankContext and sync.datasets.bank then
     for _,r in ipairs(ns.Bank.Items(sync.Records("bank"),ns.BankContext()))do points.ResolveItem(r.itemId)end
    end
    -- Bank rows the points have not seen (a rebuilt points state, or rows read from the saved file).
    if points and not points.Busy()and not ledger.Busy()and points.LedgerApplied()~=ledger.Print()then
     local entries=ledger.View();if entries then points.SetLedger(entries,ledgerEvidence(),ledger.Print())end
    end
   end,
   records=function()return db.datasets.points or {}end,
   provenance=function(id)local ds=sync.datasets.points;return ds and ds.provenance[id]end,
   put=function(id,blob,broadcast)return sync.AddOnlyPut("points",id,blob,broadcast)end,
   refreshRequests=function()sync.OwnRefresh("pointreq")end,
  }))
  ns.PointsClient=points
 else points.SetAccess(pointsAccess());if ledger and ledger.Rest then ledger.Rest()end end
end
refreshPointsAccess()
sync.RegisterAddOnly("points",{withSender=true,scope=function()return guild or ""end,
 accept=function(...)return points.Accept(...)end,onAdd=function(...)return points.Receive(...)end,
 onProvenance=function(id,blob,evidence)points.Receive(id,blob,evidence)end,
 inventoryHas=function(id,target,evidence)return not(evidence and evidence.voucher and ns.Identity.Same(points and points.Access()or pointsAccess(),id:match("^(.-):"),target))end,
 needEvidence=function(sender)
  for id,p in pairs(sync.datasets.points.provenance)do if p.voucher and ns.Identity.Same(pointsAccess(),id:match("^(.-):"),sender) then return true end end;return false
 end,
})
sync.RegisterDataset("pointreq",{ownOwner=function()return points.RequestOwner()end,getOwn=function()return points.OwnRequests()end,
 acceptRecord=function(record,sender)return sender==record.owner or ns.Points.Access(pointsAccess(),sender).officer end,
 onChange=function(records)points.RequestRecords(records);ns.UI.RequestRefresh()end,
})
points.RequestRecords(sync.Records("pointreq"))
local function setupAccess()
 local access=pointsAccess()
 if access.source=="public notes"and points and not points.Busy()then access=ns.Points.Copy(access);access.tag.start=points.Start()end
 return access
end
ns.PointsSetup=ns.Points.Setup(identityEnv({me=me,access=setupAccess,now=GetServerTime,read=readGuildInformation,
 canEdit=function()if type(CanEditGuildInfo)~="function"then return false end;local ok,value=pcall(CanEditGuildInfo);return ok and value==true end,
 write=function(text)if type(SetGuildInfoText)~="function"then return false end;return pcall(SetGuildInfoText,text)end,
 remember=function(names)db.points.rankNames=names end,
 pending=function(draft)db.points.pendingSetup={tag=draft.tag,rankNames=draft.rankNames}end,
 ready=function()return live()and not points.Busy()end,
 accepted=function(id)
  local state=points.State();if not state then return nil,"Reconciling · admin action pending."end
  for _,a in ipairs(state.audit)do if a.id==id then return a.accepted,a.reason end end
  return nil,"Admin action pending; waiting for accepted state."
 end,
 configure=function(tag)return points.Emit("access",{tag=tag,reason="Admin configured officer access"})end,
 start=function(at)return points.Emit("start",{start=at,reason="Admin activated points"})end,
}))
ns.PointsAccess=setupAccess
local calendar,calStore
if ns.Calendar and ns.CalendarTime then
 calStore=sync.RegisterScoped("cal",{
  capability="calendar-1",
  inventory=function(...)return calendar.Inventory(...)end,
  onNeed=function(...)return calendar.OnNeed(...)end,
  receive=function(...)return calendar.Receive(...)end,
 })
 local calendarAccess,calendarIdentity
 calendar=ns.Calendar.New({
  store=calStore,guild=guild,me=function()return me end,live=live,now=GetServerTime,offset=ns.CalendarTime.Offset,
  access=function()
   -- Calendar access uses the same server roster and rank facts as points.
   -- Read only, including when points are inactive or their rules are changing.
   if calendarIdentity==identity then return calendarAccess end
   local roster,ranks={},{}
   for _,row in ipairs(identity.rows)do
    if type(row.rank)=="number"then roster[row.key]=row;ranks[row.rank]=row.rankName end
   end
   if type(GuildControlGetRankName)=="function"then
    for i=0,ns.Points.MAX_RANK do
     if not ranks[i]then local ok,name=pcall(GuildControlGetRankName,i+1);if ok and type(name)=="string"and name~=""then ranks[i]=name end end
    end
   end
   calendarIdentity=identity
   calendarAccess={roster=roster,rankNames=ranks,realm=identity.realm,resolve=identity.Resolve}
   return calendarAccess
  end,
  send=function(key,payload,target)sync.ScopedSend("cal",key,payload,target)end,
  changed=function()ns.UI.RequestRefresh()end,
  after=C_Timer.After,
  profile=function()
   local _,class=UnitClass("player")
   local professions,seen={},{}
   if db.ui.shareProfessions==false then return {class=class,level=UnitLevel("player"),professions=professions} end
   local ctx=ns.ProfessionView.Context()
   local cache=db.professions[me]
   for line in pairs(cache and cache.lines or {})do
    local name=ctx.professionName(line)
    if name and not seen[name] then professions[#professions+1]=name;seen[name]=true end
   end
   local own=ns.ProfessionView.Member(me)
   for _,entry in ipairs(own and own.professions or {})do
    if entry.name and not seen[entry.name] then professions[#professions+1]=entry.name;seen[entry.name]=true end
   end
   table.sort(professions)
   return {class=class,level=UnitLevel("player"),professions=professions}
  end,
  notice=function(row,note,finished)
   return ns.Toast.Enqueue({name=row.title,note=note,calendarEvent=true,
    delivered=function()finished(true)end,dropped=function()finished(false)end})
  end,
  toast=function(row,finished)
   return ns.Toast.Enqueue({name=row.title,note="Invitation from "..row.event.organiser,calendarEvent=true,
    delivered=function()finished(true)end,dropped=function()finished(false)end})
  end,
 })
end
ns.CalendarClient=calendar
if guild and ns.CraftingOrders and ns.CraftingRuntime then
 local runtime=ns.CraftingRuntime
 local craft
 local store=sync.RegisterScoped("craft",{
  capability="craft-orders-1",
  inventory=function(...)return craft.Inventory(...)end,
  onNeed=function(...)return craft.OnNeed(...)end,
  receive=function(...)return craft.Receive(...)end,
 })
 craft=ns.CraftingOrders.New({
  store=store,guild=guild,me=function()return me end,live=live,now=GetServerTime,after=after,
  member=function(name)return identity.complete and sync.roster[name]==true end,
  officer=function(name)return ns.Points.Access(pointsAccess(identity),name).officer end,
  knows=runtime.Knows,count=runtime.Count,recipe=runtime.ValidTerms,
  send=function(key,packet,target)sync.ScopedSend("craft",key,packet,target)end,
  online=function(name)return ns.Model.online[name]==true end,
  muted=function()return db.ui.craftMute==true end,
  blocked=ns.Widgets.Blocked,
  changed=function()
   if ns.CraftingView then ns.CraftingView.Tracker() end
   ns.UI.RequestRefresh()
  end,
  notice=function(order,message,finished)
   return ns.Toast.Enqueue({name="Crafting orders",note=message,craftEvent=true,
    open=function() if live() and ns.CraftingView then ns.CraftingView.OpenOrder(order.id) end end,
    delivered=function()
     if not live() or db.ui.craftMute then finished(false);return end
     print("<placeholder> "..message);finished(true)
    end,dropped=function()finished(false)end})
  end,
 })
 ns.Craft=craft
 local trade=runtimeFrame("Frame")
 for _,event in ipairs({"TRADE_SHOW","TRADE_TARGET_ITEM_CHANGED","TRADE_PLAYER_ITEM_CHANGED","TRADE_MONEY_CHANGED",
  "TRADE_ACCEPT_UPDATE","TRADE_CLOSED","TRADE_REQUEST_CANCEL","UI_INFO_MESSAGE","UI_ERROR_MESSAGE","PLAYER_LEAVING_WORLD"}) do
  pcall(trade.RegisterEvent,trade,event)
 end
 local observe=runtime.TradeEvent(sync,function()return identity end)
 trade:SetScript("OnEvent",function(_,...)if ns.Errors.measuring then ns.Errors.Label("event trade "..tostring((...)))end;observe(...)end)
end

ns.Startup.Optional("Officers","SyncPage")

sync.RegisterDataset("prof", {
  onChange = function()
   if ns.Craft then ns.Craft.Reconcile() end
   ns.UI.RequestRefresh()
  end,
  getOwn = function() return prof.Own() end,
})

sync.RegisterDataset("card", {
  onChange = function(records) ns.Model.Changed(records) end,
  getOwn = function()
    local _, class = UnitClass("player")
    return {
      class = class or "?",
      level = UnitLevel("player"),
      addon = ADDON_VERSION,
      seen = GetServerTime(),
    }
  end,
})

ns.Model.Seed()

local bridge,parkBridge
if guild and calendar and ns.Bridge and ns.BridgeExport then
 local saved,journal=ns.Stores.Bridge(db)
 bridge=ns.Bridge.New(journal,{
  guild=guild,calendar=calendar,calStore=calStore,points=points,craft=ns.Craft,
  craftEnabled=function()
   return type(PlaceholderInbox)=="table" and type(PlaceholderInbox.capabilities)=="table" and
    PlaceholderInbox.capabilities.crafting==1
  end,
  bankReady=function()return sync.datasets.points.ready and sync.datasets.banklog.ready and not ledger.Busy()end,
  live=live,now=GetServerTime,
  send=function(code,at)sync.SendLink(code,at)end,
  -- The companion rewrites PlaceholderInbox.lua. The shipped stub is {actions={}}; only a
  -- file with capabilities or queued actions proves this PC runs it.
  companion=function()
   local inbox=PlaceholderInbox
   return type(inbox)=="table" and (type(inbox.capabilities)=="table" or type(inbox.actions)=="table" and #inbox.actions>0)
  end,
  rosterRow=function(key)local _,_,row=ns.Identity.Snapshot().Resolve(key,false)return row end,
  noticed=function(name)
   -- Printed once per relayed claim, by the companion PC (or an officer when the file cannot tell).
   local known=type(PlaceholderInbox)=="table" and (type(PlaceholderInbox.capabilities)=="table" or type(PlaceholderInbox.actions)=="table" and #PlaceholderInbox.actions>0)
   if not known and not (ns.Officers and ns.Officers.PointsEntitled and ns.Officers.PointsEntitled())then return end
   local tries=0
   local function say()
    if InCombatLockdown()then tries=tries+1;if tries<12 then after(10,say)end return end
    print("<placeholder> "..name.." is waiting to link: /reload sends it.")
   end
   say()
  end,
  identity=function()
   local fresh=ns.Identity.Snapshot()
   if not fresh.own or fresh.own.key~=me then fresh.own=nil
   elseif fresh.ownMethod=="name rule"and type(fresh.playerGUID)=="string"and fresh.playerGUID~=""then
    -- The custom client may omit the roster GUID. Only the active unit's
    -- authenticated GUID can fill that row, after unique name resolution.
    fresh.own.guid,fresh.ownMethod=fresh.playerGUID,"GUID"
   end
   identity=fresh
   return fresh
  end,
  access=function(snapshot)return pointsAccess(snapshot or identity)end,
  blocked=function()return not playerLoggedIn or not fullyInWorld or InCombatLockdown()or lockdown()end,
  publish=function(export,delivery)
   saved.export,saved.delivery=export,delivery
   saved.exportedAt=GetServerTime()
   if parkBridge then after(5,parkBridge)end
  end,
 })
 -- Anything that reads the export while it is parked gets it back as a table.
 setmetatable(saved,{__index=function(self,key)
  if key~="export"or not parkedExport then return nil end
  local export=parkedTable.export or ns.Stores.Unpack(parkedExport)
  rawset(self,"export",export)
  if export and parkBridge then after(5,parkBridge)end
  return export
 end})
 parkBridge=function()
  if not live()or rawget(saved,"export")==nil then return end
  if InCombatLockdown()then after(5,parkBridge);return end
  local packed=ns.Stores.Pack(saved.export)
  if packed then parkedExport=packed;parkedTable.export=saved.export;saved.export=nil end
 end
 after(5,parkBridge)
 ns.BridgeClient=bridge
 ns.ParkedExportBytes=function()return parkedExport and #parkedExport or 0 end
 saveBridge=function()if committed and epoch==generation then bridge.Export()end end
 -- Item names that arrive after a request rebuild the saved export.
 ns.BridgeExport.Rebuild=function()
  if saveBridge and epoch==generation and live()and not InCombatLockdown()then ns.Errors.Call("bridge:export",saveBridge)end
 end
 after(10,function()ns.Errors.Call("bridge:prime",bridge.Prime)end)
 -- Once per login or reload, and only when this player has a claim of their own.
 local function resend(again)
  local ok,sent=ns.Errors.Call("bridge:resend",bridge.Resend)
  if ok and sent==false and again then after(20,function()resend(false)end)end
 end
 after(12,function()resend(true)end)
end
local function runInbox()
 if not bridge or not live()or type(PlaceholderInbox)~="table"or type(PlaceholderInbox.actions)~="table"then return end
 if bridge.Tick(PlaceholderInbox.actions)then after(2,runInbox)end
end

local loginHandled = false
local function onLogin()
  if loginHandled then return end
  loginHandled = true
  sync.OwnRefresh("card", true)
  prof.ScanSkillLines("PLAYER_LOGIN")
  sync.ScheduleHello()
  if type(PlaceholderInbox)=="table"and type(PlaceholderInbox.actions)=="table"and #PlaceholderInbox.actions>0 then after(0,runInbox)end
end
local function onRoster(updatePresence)
  local names,complete=rosterNames()
  if complete then sync.SetRoster(names);sync.DropOffline()end
  if fullyInWorld then bank.GuildChanged();ledger.GuildChanged()end
  refreshPointsAccess()
  ns.Startup.Optional("Officers","SyncPage")
  if updatePresence then ns.Model.Roster(complete and identity.rows or nil)end
  sync.ScheduleHello()
  if calendar then calendar.Observe()end
  if ns.Craft then ns.Craft.Reconcile() end
  if ns.CraftingView then ns.CraftingView.Tracker() end
end

AceComm:RegisterComm(ns.SyncModule.PREFIX, ns.Errors.Wrap("comm:receive",function(_, message, distribution, sender)
  if not live()then return end
  if ns.Errors.measuring then ns.Errors.Label("addon message (not read)")end
  ns.ObserveSender(sender)
  sync.Receive(sender, message, distribution)
  ns.UI.Notice()
end))

local frame = runtimeFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("PLAYER_LEVEL_UP")
frame:RegisterEvent("GUILD_ROSTER_UPDATE")
frame:RegisterEvent("PLAYER_GUILD_UPDATE")
frame:RegisterEvent("PLAYER_REGEN_DISABLED")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
-- Not CHAT_MSG_ADDON: it fires for every message of every addon. This addon's
-- own messages arrive through the AceComm callback above.
frame:RegisterEvent("GUILD_MOTD")
if ns.Craft then
 for _,event in ipairs({"BAG_UPDATE_DELAYED","BANKFRAME_OPENED","BANKFRAME_CLOSED","PLAYERBANKSLOTS_CHANGED"}) do
  pcall(frame.RegisterEvent,frame,event)
 end
end
pcall(frame.RegisterEvent,frame,"GUILD_INFORMATION_UPDATE")

-- Roster updates arrive in bursts and during fights. One read at once when the
-- last was over a second ago and there is no fight; the rest wait and share one.
local rosterRanAt,rosterQueued
local rosterRuns,rosterLongest=0,0
local function rosterNow()
  rosterQueued=false;rosterRanAt=GetTime()
  local started=ns.Points.Clock()
  onRoster(true)
  rosterRuns=rosterRuns+1
  if started and ns.Points.Clock()-started>rosterLongest then rosterLongest=ns.Points.Clock()-started end
end
ns.RosterTally=function()
  return ("Guild roster this session: reads %d, changes %d; longest read %s"):format(rosterRuns,rosterChanges,
   ns.Points.Clock()and ("%.1f ms"):format(rosterLongest)or "not timed (no clock)")
end
local function rosterLater()
  if InCombatLockdown() then after(1,rosterLater) else rosterNow() end
end
local function rosterEvent()
  if rosterQueued then return end
  local since=rosterRanAt and GetTime()-rosterRanAt
  if not InCombatLockdown() and (not since or since>=1 or since<0) then return rosterNow() end
  rosterQueued=true
  after(since and since<1 and since>=0 and 1-since or 1,rosterLater)
end
frame:SetScript("OnEvent", function(_, event, unit)
  if ns.Errors.measuring then ns.Errors.Label("event "..event)end
  rosterEpoch=rosterEpoch+1
  if event == "PLAYER_LOGIN" then
    onLogin()
  elseif event == "PLAYER_LEVEL_UP" then
    sync.OwnRefresh("card", false)
  elseif event == "GUILD_ROSTER_UPDATE" then
    rosterEvent()
  elseif event == "PLAYER_GUILD_UPDATE" and unit == "player" then
    if not IsInGuild() then sync.SetRoster({})end
    if fullyInWorld then bank.GuildChanged();ledger.GuildChanged()end
    refreshPointsAccess()
    ns.Startup.Optional("Officers","SyncPage")
    if IsInGuild() then C_GuildInfo.GuildRoster() end
  elseif event == "GUILD_INFORMATION_UPDATE" then
    refreshPointsAccess();ns.Startup.Optional("Officers","SyncPage");ns.UI.RequestRefresh()
  elseif event == "PLAYER_REGEN_DISABLED" then
    ns.Widgets.StopAnimations()
    ns.Toast.Cancel()
    if ns.CraftingView then ns.CraftingView.Tracker() end
    ns.UI.RequestRefresh()
  elseif event == "PLAYER_REGEN_ENABLED" or event == "GUILD_MOTD" then
    if ns.Widgets.Blocked() then ns.Widgets.StopAnimations();ns.Toast.Cancel() end
    if event == "PLAYER_REGEN_ENABLED" then prof.MaybePrompt(); bank.SettingChanged(); ledger.SettingChanged();if calendar then calendar.Observe()end end
    if event=="PLAYER_REGEN_ENABLED" and ns.Craft then ns.Craft.Reconcile();if ns.CraftingView then ns.CraftingView.Tracker() end end
    ns.Startup.Optional("Officers","SyncPage")
    ns.UI.Refresh()
  elseif ns.Craft and ns.CraftingView then
    ns.CraftingView.Tracker()
    ns.UI.RequestRefresh()
  end
end)

local function bankTabs()
 local n=math.min(bankCall("GetNumGuildBankTabs")or 0,ns.Bank.MAX_TABS);local visible=0
 for tab=1,n do local _,_,view=bankCall("GetGuildBankTabInfo",tab);if view then visible=visible+1 end end
 return n,visible
end
ns.BankOpen=ns.BankState.New({
 now=GetServerTime,after=function(s,fn)after(s,fn,"timer Bank open check")end,
 guildBanker=function()return Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.GuildBanker end,
 hasQuery=function()return C_PlayerInteractionManager and type(C_PlayerInteractionManager.IsInteractingWithNpcOfType)=="function"end,
 interacting=function()
  local kind=Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.GuildBanker
  if kind and C_PlayerInteractionManager and type(C_PlayerInteractionManager.IsInteractingWithNpcOfType)=="function"then
   local ok,value=pcall(C_PlayerInteractionManager.IsInteractingWithNpcOfType,kind);if ok then return value end
  end
 end,
 start=function()bank.Open();ledger.Open()end,stop=function()bank.Close();ledger.Close()end,
 retry=function()bank.Open();ledger.Close();ledger.Open()end,
 loaded=function(event)bank.Loaded(event);ledger.Loaded(event)end,
 reason=function()
  if not IsInGuild()then return "You are not in a guild."end
  if ns.UI.db.shareBankScans==false then return "Bank scan sharing is off."end
  if InCombatLockdown()or lockdown()then return "The bank scan is waiting for combat to end."end
 end,
 status=function()return bank.Status().text end,complete=function()return bank.Status().done end,tabs=bankTabs,inGuild=IsInGuild,
 changed=function()ns.UI.RequestRefresh();ns.Startup.Optional("MemberPoints","UpdateMarkers");ns.Startup.Optional("BankView","Refresh") end,
})
ns.BankOpen.Register(runtimeFrame("Frame"))
function ns.BankReport()
 local state=ns.BankOpen;local status=bank.Status()
 local lines={"Bank open: "..tostring(state.open).." · signal: "..state.source}
 for _,key in ipairs({"legacy","interaction","query","data"})do local signal=state.signals[key]
  lines[#lines+1]="Signal "..key..": "..(signal and (tostring(signal.at).." · "..signal.event.." · "..tostring(signal.open))or "never this session")
 end
 for _,event in ipairs({"GUILDBANKFRAME_OPENED","GUILDBANKFRAME_CLOSED","PLAYER_INTERACTION_MANAGER_FRAME_SHOW","PLAYER_INTERACTION_MANAGER_FRAME_HIDE","interaction-manager query","GUILDBANKBAGSLOTS_CHANGED","GUILDBANK_UPDATE_MONEY","GUILDBANK_UPDATE_TABS","GUILDBANKLOG_UPDATE"})do
  lines[#lines+1]="Last "..event..": "..tostring(state.seen[event]or "never this session")
 end
 local n=bankTabs();lines[#lines+1]="Tab count: "..n
 for tab=1,n do local name,_,view=bankCall("GetGuildBankTabInfo",tab)
  lines[#lines+1]="Tab "..tab..": "..tostring(name or "unknown").." · viewable: "..tostring(view).." · slots read: "..tostring(status.slots[tab]or 0)
 end
 lines[#lines+1]="Money read: "..tostring(status.money)..(status.money and (" · "..tostring(status.copper))or "")
 lines[#lines+1]="Last scan: "..tostring(status.started or "never").." · result: "..(state.open and state.Text()or status.result or "never opened")
 lines[#lines+1]="Last successful scan: "..tostring(status.at or "never")
 local log=db.errors;local last=log and log[#log]
 lines[#lines+1]="Last error: "..(last and (last.where..": "..last.message)or "none")
 db.debug=db.debug or {};db.debug.bank={at=GetServerTime(),lines=lines}
 for _,line in ipairs(lines)do print("<placeholder> "..line)end
 return lines
end

local profFrame = runtimeFrame("Frame")
profFrame:RegisterEvent("TRADE_SKILL_LIST_UPDATE")
profFrame:RegisterEvent("TRADE_SKILL_SHOW")
profFrame:RegisterEvent("TRADE_SKILL_DATA_SOURCE_CHANGED")
profFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
profFrame:RegisterEvent("PLAYER_LEAVING_WORLD")
profFrame:RegisterEvent("NEW_RECIPE_LEARNED")
profFrame:RegisterEvent("SKILL_LINES_CHANGED")
profFrame:SetScript("OnEvent", function(_, event, recipeID)
  if ns.Errors.measuring then ns.Errors.Label("event professions "..event)end
  if event == "PLAYER_LEAVING_WORLD" then
    fullyInWorld = false
    prof.ScanSkillLines(event)
  elseif event == "PLAYER_ENTERING_WORLD" then
    fullyInWorld = true
    rosterEpoch=rosterEpoch+1
    bank.GuildChanged();ledger.GuildChanged();refreshPointsAccess()
    ns.Startup.Optional("Officers","SyncPage")
    prof.ScanSkillLines(event)
  elseif event == "NEW_RECIPE_LEARNED" then prof.OnNewRecipe(recipeID)
  elseif event == "SKILL_LINES_CHANGED" then prof.ScanSkillLines(event)
  else prof.OnTradeSkillList(event) end
end)

local pointsItems=runtimeFrame("Frame")
pointsItems:RegisterEvent("GET_ITEM_INFO_RECEIVED");pointsItems:RegisterEvent("ITEM_DATA_LOAD_RESULT")
pointsItems:SetScript("OnEvent",function(_,event,item,success)
 if ns.Errors.measuring then ns.Errors.Label("event item data "..tostring(event))end
 if item then points.ItemLoaded(item)end
 if ns.BankVault then ns.BankVault.ItemDataLoaded(item,success)end
 if ns.BridgeExport then ns.BridgeExport.ItemLoaded(item,success)end
end)

SLASH_PLACEHOLDER1 = "/placeholder"
SLASH_PLACEHOLDER2 = "/ph"
SlashCmdList["PLACEHOLDER"] = ns.Errors.Wrap("slash:placeholder",function(input)
  ns.Startup.PrintCause()
  local command = (input or ""):match("^%s*(%S*)")
  if command == "link" then
    local code = (input or ""):match("^%s*link%s*(.-)%s*$")
    print("<placeholder> "..(bridge and bridge.Link(code) or "Wait for your guild roster to link."))
    ns.UI.RequestRefresh()
  elseif command == "order" and ns.CraftingView then
    ns.CraftingView.OpenSearch((input or ""):match("^%s*order%s*(.-)%s*$") or "")
  elseif command == "sync" then
    sync.Hello()
    ns.UI.RequestRefresh()
  elseif command == "prof" then
    prof.Debug()
  elseif command == "points" then
    for _,line in ipairs(ns.Stores.Report(live()and db or nil))do print("<placeholder> "..line)end
  elseif command == "bank" then
    ns.BankReport()
  elseif command == "banklog" then
    ledger.Debug()
  elseif command == "who" then
    ns.WhoReport()
  elseif command == "access" then
    ns.AccessReport()
  elseif command == "errors" then
    ns.Errors.Print()
  elseif command == "mem" then
    local megabytes
    if type(UpdateAddOnMemoryUsage)=="function" and type(GetAddOnMemoryUsage)=="function" then
     UpdateAddOnMemoryUsage()
     local ok,kilobytes=pcall(GetAddOnMemoryUsage,addonName)
     if ok and type(kilobytes)=="number" then megabytes=kilobytes/1024 end
    end
    local extra=ns.PointsClient and ns.PointsClient.MemoryOwners and ns.PointsClient.MemoryOwners()
    -- A full collection first, so a session nothing holds is gone before it is counted.
    if type(collectgarbage)=="function"then collectgarbage("collect")end
    local earlier=ns.Stores.Earlier(earlierSessions,PlaceholderDB,ns)
    local detail={stores={},tallies={},export=ns.ParkedExportBytes and ns.ParkedExportBytes()or 0}
    if megabytes then
     UpdateAddOnMemoryUsage()
     local ok,kilobytes=pcall(GetAddOnMemoryUsage,addonName)
     if ok and type(kilobytes)=="number" then detail.after=kilobytes/1024 end
    end
    local function tally(name,store,rebuilt,word)
     local t=store and store.tally;if not t then return end
     local clock=ns.Points.Clock()~=nil
     detail.tallies[#detail.tallies+1]=("%s this session: wakes %d, parks %d, %s %d; longest single run %s"):format(name,t.wakes,t.parks,word,rebuilt,
      clock and (t.what and ("%.1f ms (%s)"):format(t.longest,t.what)or "0.0 ms")or "not timed (no clock)")
    end
    local pc,lc=ns.PointsClient,ns.BankLedgerClient
    if pc and pc.Status then detail.stores[#detail.stores+1]="Points: "..pc.Status()end
    if lc and lc.Status then detail.stores[#detail.stores+1]="Bank ledger: "..lc.Status()end
    tally("Points",pc,pc and pc.tally and pc.tally.rebuilds or 0,"rebuilds")
    tally("Bank ledger",lc,lc and lc.replayCount or 0,"replays")
    do
     local t=pc and pc.tally
     if t and t.causes then
      local list={};for cause,n in pairs(t.causes)do list[#list+1]={cause,n}end
      table.sort(list,function(x,y)if x[2]~=y[2]then return x[2]>y[2]end;return x[1]<y[1]end)
      local parts={};for i=1,math.min(4,#list)do parts[i]=("%s %d"):format(list[i][1],list[i][2])end
      detail.tallies[#detail.tallies+1]=("Points rebuild requests this session: %d (%s); %d passes ran"):format(t.requests or 0,#parts>0 and table.concat(parts,", ")or "none",t.rebuilds or 0)
     end
    end
    if ns.RosterTally then detail.tallies[#detail.tallies+1]=ns.RosterTally()end
    for _,line in ipairs(ns.Stores.MemoryLines(megabytes,ns.Stores.Memory(db,ns,extra),loadingScreens,earlier,detail))do print("<placeholder> "..line)end
  elseif command == "lag" then
    ns.Errors.Lag(function(report) if type(PlaceholderDB)=="table"then PlaceholderDB.lagReport=report end end)
  elseif command == "officers" then
    if ns.Officers and ns.Officers.Entitled()then ns.UI.Open();ns.UI.SelectPage("officers")end
  elseif command == "find" then
    ns.UI.Open((input or ""):match("^%s*find%s*(.-)%s*$") or "")
  else
    ns.Window.Toggle()
  end
end)
  if ns.CraftingView then ns.CraftingView.InstallLinks() end
  ns.ready=true
  if guild then
   PlaceholderDB=ns.Stores.Commit(type(PlaceholderDB)=="table"and PlaceholderDB or {},db);ns.DB=PlaceholderDB;ns.pendingWho=nil
  end
  committed=true
  if guild then
   return function()
    -- The confirming event can arrive after both login and entering the world.
    LibStub("LibDBIcon-1.0"):Refresh("Placeholder",ns.UI.db.minimap)
    ns.Errors.Call("guild:roster",onRoster,playerLoggedIn)
    if playerLoggedIn then ns.Errors.Call("guild:login",onLogin)
    elseif playerInWorld then ns.Errors.Call("guild:profession",prof.ScanSkillLines,"PLAYER_ENTERING_WORLD")end
   end
  end
end

local loader=CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent",function(_,event,name)
 if name==addonName and not addonLoaded then
  addonLoaded=true
  local ok=ns.Errors.Call("initialize",initialize)
  if not ok then committed=false;ns.Errors.pending=ns.Errors.log or ns.Errors.pending;ns.Errors.log=nil;ns.ready=false;ns.GuildLoading=true end
 end
end)
local observer=CreateFrame("Frame")
for _,event in ipairs({"PLAYER_LOGIN","GUILD_ROSTER_UPDATE","PLAYER_GUILD_UPDATE","PLAYER_LOGOUT","PLAYER_LEAVING_WORLD","PLAYER_ENTERING_WORLD"})do observer:RegisterEvent(event)end
observer:SetScript("OnEvent",function(_,event,unit)
 if ns.Errors.measuring then ns.Errors.Label("event guild watch "..event)end
 if not addonLoaded then return end
 if event=="PLAYER_LOGOUT"or event=="PLAYER_LEAVING_WORLD"then
  -- Some clients leave world before saving. Capture before the guild is suspended.
  if saveBridge then ns.Errors.Call("bridge:export",saveBridge)end
  -- The file is about to be written. If no fresh export was built, put the
  -- last published one back exactly as it was.
  local root=PlaceholderDB
  if parkedExport and type(root)=="table"and type(root.bridge)=="table"and rawget(root.bridge,"export")==nil then
   rawset(root.bridge,"export",parkedTable.export or ns.Stores.Unpack(parkedExport))
  end
  if event=="PLAYER_LOGOUT"then ns.Stores.WriteOnce(root);return end
  loadingScreens=loadingScreens+1
 end
 if event=="PLAYER_GUILD_UPDATE"and unit~="player"then return end
 if event=="PLAYER_LOGIN"then
  playerLoggedIn=true
  if ns.ready then ns.UI.EntryPoints()end
 elseif event=="PLAYER_ENTERING_WORLD"then playerInWorld=true
 elseif event=="PLAYER_LEAVING_WORLD"then playerInWorld=false end
 local name=IsInGuild()and GetGuildInfo("player")or nil
 if type(name)~="string"or not name:find("%S")then name=nil end
 if event=="PLAYER_LEAVING_WORLD"or not name or selectedGuild and name~=selectedGuild then
  selectedGuild=nil;candidateGuild=nil;committed=false
  ns.GuildLoading=true
  if ns.BankOpen then ns.BankOpen.Event("PLAYER_LEAVING_WORLD")end
 end
 if event=="GUILD_ROSTER_UPDATE"and name then
  if candidateGuild==name then
   if selectedGuild~=name then
    selectedGuild=name;ns.GuildLoading=false
    local ok,activate=ns.Errors.Call("initialize",initialize,name)
    if ok then ns.Errors.Call("guild:activate",activate)
    else committed=false;ns.ready=false;ns.GuildLoading=true;ns.Errors.pending=ns.Errors.log or ns.Errors.pending;ns.Errors.log=nil end
   end
  else
   candidateGuild=name
   C_Timer.After(10,function()
    if ns.Errors.measuring then ns.Errors.Label("timer guild roster request")end
    if not selectedGuild and candidateGuild==name and IsInGuild()and GetGuildInfo("player")==name then C_GuildInfo.GuildRoster()end
   end)
  end
 end
 if IsInGuild() and (event=="PLAYER_LOGIN"or not selectedGuild and
    (event=="PLAYER_ENTERING_WORLD"or event=="PLAYER_GUILD_UPDATE"))then
  C_GuildInfo.GuildRoster()
 end
 ns.UI.RequestRefresh()
end)
ns.GuildLoading=true
SLASH_PLACEHOLDER1="/placeholder"
SLASH_PLACEHOLDER2="/ph"
SlashCmdList.PLACEHOLDER=ns.Errors.Wrap("slash:loading",function(input)
 local command=(input or ""):match("^%s*(%S*)")
 if not ns.Startup.PrintCause()and not ns.initializerRan then print("<placeholder> addon is still loading")end
 if command=="link"then print("<placeholder> Wait for your guild roster to link.")
 elseif command=="points"and ns.Stores then
  for _,line in ipairs(ns.Stores.Report())do print("<placeholder> "..line)end
 elseif command=="who"then ns.WhoReport()
 elseif command=="access"then ns.AccessReport()
 elseif command=="errors"then ns.Errors.Print()end
end)

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["Core.lua"]=true end
