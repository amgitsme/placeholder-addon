-- Saved state transactions and guild partitions. No client reads at file scope.
local _,ns=...
local S={};ns.Stores=S
local fields={'datasets','provenance','points','bank','ledger','professions','professionNames'}
function S.Copy(value, copies)
 if type(value)~='table'then return value end
 copies=copies or {}
 if copies[value]then return copies[value]end
 local out={};copies[value]=out
 for key,v in pairs(value)do out[key]=S.Copy(v,copies)end
 return out
end
function S.Count(records)local n=0;for _ in pairs(type(records)=='table'and records or {})do n=n+1 end;return n end
local function key(value)return type(value)=='string'and value:find('%S')and value or nil end
local function tableOrEmpty(value)return type(value)=='table'and value or {}end
local function guildOf(value)return type(value)=='table'and key(value.guild)or nil end
local function withoutBankLog(datasets)
 local fields={}
 for name,value in pairs(datasets)do if name~='banklog'then fields[name]=value end end
 return fields
end
-- A table kept as one string in its own "__packed" field. Its fields are read
-- through; the unpacked form is held only while a reader holds it. Used for
-- data that only a restore or a migration reads: old stores and points backups.
function S.Parked(t)
 local weak=setmetatable({},{__mode='v'})
 return setmetatable(t,{__index=function(self,key)
  local data=weak.data
  if not data then data=ns.Points.Unpack(rawget(self,'__packed'))or {};weak.data=data end
  return data[key]
 end})
end
local function isParked(t)return type(t)=='table'and type(rawget(t,'__packed'))=='string'end
-- Pack the named fields of a table into it. Returns the table either way.
function S.Park(t,names)
 if type(t)~='table'or not(ns.Points and ns.Points.Pack)then return t end
 if isParked(t)then if getmetatable(t)==nil then S.Parked(t)end;return t end
 if getmetatable(t)~=nil then return t end
 local data={}
 if names then for _,name in ipairs(names)do data[name]=t[name]end else for k,v in pairs(t)do data[k]=v end end
 if next(data)==nil then return t end
 local text=ns.Points.Pack(data)
 if not text then return t end
 for k in pairs(data)do t[k]=nil end
 t.__packed=text
 return S.Parked(t)
end
local backupFields={'records','provenance'}
function S.Begin(loaded,guild)
 local db=S.Copy(tableOrEmpty(loaded))
 db.guildStores=tableOrEmpty(db.guildStores)
 local active=key(db.activeGuild)
 if not db.guildStorageVersion or active and type(db.guildStores[active])~='table'then
  -- Keep the legacy fields. The append-only bank ledger moves once, to its guild partition.
  if not db.legacyStores then
   db.legacyStores={}
   for _,field in ipairs(fields)do
    local value=db[field]
    if (field=='datasets'or field=='provenance')and type(value)=='table'then value=withoutBankLog(value)end
    db.legacyStores[field]=S.Copy(value)
   end
  end
  local fallback=guildOf(db.points)or guildOf(db.bank)or guildOf(db.ledger)or active or '@unassigned'
  local function store(k)
   local partition=tableOrEmpty(db.guildStores[k])
   db.guildStores[k]=partition
   partition.datasets=tableOrEmpty(partition.datasets)
   partition.provenance=tableOrEmpty(partition.provenance)
   return partition
  end
  for _,field in ipairs({'points','bank','ledger','professions','professionNames'})do
   local value=db[field]
   local partition=store(guildOf(value)or fallback)
   if partition[field]==nil then partition[field]=value end
  end
  local function datasetGuild(name)
   local field=name=='banklog'and 'ledger'or name=='bank'and 'bank'or (name=='points'or name=='pointreq')and 'points'
   return field and guildOf(db[field])or fallback
  end
  for name,records in pairs(tableOrEmpty(db.datasets))do
   local datasets=store(datasetGuild(name)).datasets
   if datasets[name]==nil then datasets[name]=records end
  end
  for name,evidence in pairs(tableOrEmpty(db.provenance))do
   local provenance=store(datasetGuild(name)).provenance
   if provenance[name]==nil then provenance[name]=evidence end
  end
  local points=store(datasetGuild('points'))
  if points.pointsBackups==nil then points.pointsBackups=db.pointsBackups end
  db.guildStorageVersion=1
 end
 local selected=guild and db.guildStores[guild]or nil
 if not selected then selected={};if guild then db.guildStores[guild]=selected end end
 for _,field in ipairs(fields)do
  if type(selected[field])~='table'then selected[field]={}end
  db[field]=selected[field]
 end
 for _,field in ipairs({'points','bank','ledger'})do db[field].guild=guild end
 db.points.rankNames=db.points.rankNames or {};db.bank.tabs=db.bank.tabs or {}
 if selected.pointsBackups~=nil and type(selected.pointsBackups)~='table'then
  selected.pointsDamagedBackups=selected.pointsBackups
 end
 db.pointsBackups=tableOrEmpty(selected.pointsBackups);selected.pointsBackups=db.pointsBackups
 db.activeGuild=guild
 -- Read only by a restore or a migration: held packed.
 if type(db.legacyStores)=='table'then S.Park(db.legacyStores)end
 for _,backup in ipairs(db.pointsBackups)do
  if type(backup)=='table'and(isParked(backup)or type(backup.records)=='table')then S.Park(backup,backupFields)end
 end
 return db
end
-- Bind bridge state to the selected guild and keep the companion view at the root.
function S.Bridge(db)
 local store=db.guildStores[db.activeGuild]
 db.bridge=tableOrEmpty(db.bridge)
 store.bridge=tableOrEmpty(store.bridge)
 return db.bridge,store.bridge
end
function S.Commit(root,db)
 -- SavedVariables enumerates real fields. Keep the root's read access to the
 -- selected ledger without serializing the large record set twice.
 local function ledgerAlias(datasets)
  return setmetatable(withoutBankLog(datasets),{__index=datasets})
 end
 local datasets,provenance=ledgerAlias(db.datasets),ledgerAlias(db.provenance)
 setmetatable(root,nil)
 for k in pairs(root)do root[k]=nil end
 for k,v in pairs(db)do root[k]=v end
 root.datasets,root.provenance=datasets,provenance
 return root
end
-- The client writes every real field. The root's guild fields are the selected
-- guild store's own tables, so at logout they are taken off the root and each
-- is written once, inside its guild store. A load reads the guild store.
function S.WriteOnce(root)
 if type(root)~='table'or type(root.guildStores)~='table'then return end
 local store=root.guildStores[root.activeGuild]
 if type(store)~='table'or not root.guildStorageVersion then return end
 local moved={}
 for _,field in ipairs({'points','bank','ledger','professions','professionNames','pointsBackups'})do
  if type(rawget(root,field))=='table'and rawequal(rawget(root,field),store[field])then root[field]=nil;moved[field]=true end
 end
 -- Reads through the root still reach the one copy; the file gets real fields only.
 if next(moved)then setmetatable(root,{__index=function(_,field)if moved[field]then return store[field]end end})end
end
function S.Valid(records,now,provenance)
 if type(records)~='table'or type(provenance)~='table'then return false end
 for id,blob in pairs(records)do
  if type(id)~='string'or type(blob)~='string'or type(provenance[id])~='table'or provenance[id].entitled~=true then return false end
  local ok,value=pcall(ns.Points.Decode,id,blob,now)
  if not ok or not value then return false end
 end
 return true
end
function S.Backup(db,now,version)
 local records=db.datasets.points
 if S.Count(records)==0 or not S.Valid(records,now,db.provenance.points)then return end
 local backups=db.pointsBackups
 local backup={records=records,provenance=db.provenance.points or {},count=S.Count(records),at=now,version=version}
 S.Park(backup,backupFields)
 if not isParked(backup)then backup.records,backup.provenance=S.Copy(records),S.Copy(db.provenance.points or {})end
 backups[#backups+1]=backup
 while #backups>3 do table.remove(backups,1)end
end
function S.Restore(db,now)
 local records=db.datasets.points
 local provenance=db.provenance.points
 if S.Count(records)>0 and S.Valid(records,now,provenance)then return end
 local store=db.guildStores[db.activeGuild]
 local function preserveDamage()
  if store.pointsDamaged then
   store.pointsDamageHistory=store.pointsDamageHistory or {}
   table.insert(store.pointsDamageHistory,store.pointsDamaged)
  end
  store.pointsDamaged={records=records,provenance=provenance}
 end
 for i=#db.pointsBackups,1,-1 do local b=db.pointsBackups[i]
  if type(b)=='table'and type(b.at)=='number'and S.Count(b.records)>0 and S.Valid(b.records,now,b.provenance)then
   preserveDamage()
   db.datasets.points=S.Copy(b.records);db.provenance.points=S.Copy(b.provenance)
   db.points.cache=nil
   db.points.restoredAt=b.at
   db.points.restorations=db.points.restorations or {}
   db.points.restorations[#db.points.restorations+1]={at=now,backupAt=b.at,count=S.Count(b.records)}
   return true
  end
 end
 if records~=nil and type(records)~='table'or provenance~=nil and type(provenance)~='table'then
  preserveDamage()
  db.datasets.points=tableOrEmpty(records);db.provenance.points=tableOrEmpty(provenance)
 end
end
function S.Report(db)
 local lines={'Guild key: '..tostring(db and db.activeGuild or 'loading'),'Points records: '..S.Count(db and db.datasets.points)}
 for i=1,3 do local b=tableOrEmpty(db and db.pointsBackups[i])
  lines[#lines+1]='Backup '..i..': '..tostring(b and b.count or 0)..' records · time: '..tostring(b and b.at or 'none')
 end
 return lines
end

-- One saved table as one compact string, and back. Used for data the addon
-- writes for another reader and never reads itself (the website export): a
-- string costs a fraction of the same data held as live tables.
-- Returns nil for anything that would not round-trip; the caller then keeps the table.
function S.Pack(value)
 local out,n,ok={},0,true
 local function put(text)n=n+1;out[n]=text end
 local function pack(v,depth)
  local t=type(v)
  if t=='string'then put(('%q'):format(v))
  elseif t=='number'then
   if v~=v or v==math.huge or v==-math.huge then ok=false else put(('%.17g'):format(v))end
  elseif t=='boolean'then put(v and 'true'or 'false')
  elseif t=='nil'then put('nil')
  elseif t=='table'and depth<60 and getmetatable(v)==nil then
   put('{')
   local count=#v
   for i=1,count do pack(v[i],depth+1);put(',')end
   for k,x in pairs(v)do
    local kt=type(k)
    if not(kt=='number'and k>=1 and k<=count and k==math.floor(k))then
     if kt~='string'and kt~='number'and kt~='boolean'then ok=false end
     put('[');pack(k,depth+1);put(']=');pack(x,depth+1);put(',')
    end
   end
   put('}')
  else ok=false end
 end
 pack(value,0)
 if not ok then return nil end
 local text=table.concat(out)
 if not loadstring('return '..text)then return nil end
 return text
end
function S.Unpack(text)
 local chunk=type(text)=='string'and loadstring('return '..text)
 if not chunk then return nil end
 local ok,value=pcall(chunk)
 if ok and type(value)=='table'then return value end
end
-- Memory accounting for /ph mem: tables and entries reachable from the saved
-- data and each module, a shared table counted once for its first owner.
-- Frames are skipped: their memory belongs to the client, not to Lua.
local function isWidget(t)
 if type(rawget(t,0))=='userdata'then return true end
 local ok,method=pcall(function()return t.SetPoint end)
 return ok and type(method)=='function'
end
function S.Memory(db,namespace,extra)
 local seen,owners={}, {}
 -- Text is counted too, each distinct string once: packed data is one long string.
 local texts,bytes={},0
 local function text(v)if not texts[v]then texts[v]=true;bytes=bytes+#v end end
 local function walk(root,owner)
  local stack,n={root},1
  while n>0 do
   local v=stack[n];stack[n]=nil;n=n-1
   if type(v)=='table'and not seen[v]then
    seen[v]=true
    if not isWidget(v)then
     owner.tables=owner.tables+1
     for k,x in pairs(v)do
      owner.entries=owner.entries+1
      if type(k)=='table'then n=n+1;stack[n]=k elseif type(k)=='string'then text(k)end
      if type(x)=='table'then n=n+1;stack[n]=x elseif type(x)=='string'then text(x)end
     end
    end
   end
  end
 end
 local function add(name,value)
  if type(value)~='table'then return end
  local owner={name=name,tables=0,entries=0};walk(value,owner)
  if owner.entries>0 then owners[#owners+1]=owner end
 end
 local function sorted(t)local keys={};for k in pairs(t)do keys[#keys+1]=tostring(k)end;table.sort(keys);return keys end
 for _,name in ipairs(sorted(extra or {}))do add(name,extra[name])end
 if type(db)=='table'then
  local store=db.guildStores and db.guildStores[db.activeGuild]
  local plain={points='Points: saved balances, statements and history',bridge='Website export and its job list',
   datasets='Shared guild records',legacyStores='Data kept from before guild stores',pointsBackups='Points backups',
   professions='Profession scans',bank='Bank contents',ledger='Bank ledger settings',provenance='Record evidence',ui='Window settings'}
  if type(store)=='table'then for _,key in ipairs(sorted(store))do add(plain[key]or ('Saved: '..key),store[key])end end
  for _,key in ipairs(sorted(db))do add(plain[key]or ('Saved: '..key),db[key])end
 end
 local modules={BankLedgerClient='Bank ledger rows',Sync='Guild sync service',PointsClient='Points service',UI='Window',Theme='Window styling',Widgets='Window controls'}
 for _,key in ipairs(sorted(namespace or {}))do add(modules[key]or ('Module: '..key),namespace[key])end
 table.sort(owners,function(a,b)if a.entries==b.entries then return a.name<b.name end;return a.entries>b.entries end)
 owners.bytes=bytes
 return owners
end
-- Tables an earlier guild session of this login still holds: 0 unless something leaks.
function S.Earlier(roots,db,namespace)
 local seen,count={},0
 local function walk(root,counting)
  local stack,n={root},1
  while n>0 do
   local v=stack[n];stack[n]=nil;n=n-1
   if type(v)=='table'and not seen[v]then
    seen[v]=true
    if not isWidget(v)then
     if counting then count=count+1 end
     for k,x in pairs(v)do
      if type(k)=='table'then n=n+1;stack[n]=k end
      if type(x)=='table'then n=n+1;stack[n]=x end
     end
    end
   end
  end
 end
 walk(db);walk(namespace)
 for root in pairs(roots or {})do walk(root,true)end
 return count
end
-- detail: after (MB after this command's own collection), export (bytes of the
-- parked website export), stores (one line each: parked, or awake and why),
-- tallies (wakes, parks, rebuilds and the longest run this session).
function S.MemoryLines(megabytes,owners,screens,earlier,detail)
 local lines={megabytes and ('Memory: %.1f MB'):format(megabytes)or 'Memory: the client did not report a figure'}
 if detail then
  if megabytes and detail.after then
   lines[1]=('Memory: %.1f MB before this reading cleared its garbage, %.1f MB after (%.1f MB was garbage)'):format(megabytes,detail.after,math.max(0,megabytes-detail.after))
  end
  lines[#lines+1]=('Text held: %.2f MB in saved data and modules, plus %.2f MB for the parked website export'):format((owners.bytes or 0)/1048576,(detail.export or 0)/1048576)
  for _,line in ipairs(detail.stores or {})do lines[#lines+1]=line end
  for _,line in ipairs(detail.tallies or {})do lines[#lines+1]=line end
 end
 if screens then lines[#lines+1]=('Loading screens this session: %d. Tables still held by earlier sessions: %d (must be 0)'):format(screens,earlier or 0)end
 for i=1,math.min(5,#owners)do local o=owners[i]
  lines[#lines+1]=('%d. %s: %d entries in %d tables'):format(i,o.name,o.entries,o.tables)
 end
 return lines
end

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["Stores.lua"]=true end
