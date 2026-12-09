-- Pure protocol: envelope encode/decode, record merge rule, digests, NEED answers.
-- No WoW API is used here; the libraries are reached through LibStub only.
local addonName, ns = ...

local Protocol = {}
ns.Protocol = Protocol

local Serializer = LibStub("AceSerializer-3.0")

Protocol.MAJOR = 3
Protocol.TYPES = { HELLO = true, NEED = true, DATA = true, LINK = true }

-- Encoded message = one codec character, then the body. "P" (plain) is the AceSerializer
-- string as is. Encode always writes "P". Any other codec character decodes to nil with the
-- reason "unknown codec", so a later codec can be added without breaking older clients.
Protocol.CODEC_PLAIN = "P"

-- Envelope: { v = protocol major, t = type, s = sender, r = recipient (optional),
--             d = dataset (optional), p = payload table }
function Protocol.Encode(envelope)
  local okSer, serialized = pcall(Serializer.Serialize, Serializer, envelope)
  if not okSer or type(serialized) ~= "string" then return nil, "unserializable" end
  return Protocol.CODEC_PLAIN .. serialized
end

-- Returns the envelope, or nil and a reason. A newer major version returns nil, "newer"
-- so the caller can count it; an unknown codec returns nil, "unknown codec". Neither is
-- an error.
function Protocol.Decode(text)
  if type(text) ~= "string" or text == "" then return nil, "empty" end
  if text:sub(1, 1) ~= Protocol.CODEC_PLAIN then return nil, "unknown codec" end
  local ok, result, reason = pcall(function()
    local okDe, envelope = Serializer:Deserialize(text:sub(2))
    if not okDe or type(envelope) ~= "table" then return nil, "deserialize" end
    if type(envelope.v) ~= "number" then return nil, "shape" end
    if envelope.v > Protocol.MAJOR then return nil, "newer" end
    if envelope.v < 1 or not Protocol.TYPES[envelope.t] then return nil, "type" end
    if type(envelope.s) ~= "string" or type(envelope.p) ~= "table" then return nil, "shape" end
    return envelope
  end)
  if not ok then return nil, "corrupt" end
  if not result then return nil, reason end
  return result
end

-- records: owner -> { data, rev, at }. incoming: { rev = n }.
-- Higher rev wins; an equal rev keeps the local copy.
function Protocol.Supersedes(localRecord, incoming)
  if localRecord == nil then return true end
  return incoming.rev > localRecord.rev
end

-- A record may be stored when its sender owns it, or when the sender is relaying
-- an owner who is in the guild roster (the sender is checked separately).
function Protocol.MayStore(sender, owner, roster)
  if owner == sender then return true end
  return roster[owner] == true
end

-- Short hash over sorted "owner:rev" pairs. Uses only + and %, so it runs on any Lua.
function Protocol.Digest(records)
  local keys = {}
  for owner, record in pairs(records) do
    keys[#keys + 1] = owner .. ":" .. tostring(record.rev)
  end
  table.sort(keys)
  local text = table.concat(keys, ";")
  local h = 5381
  for i = 1, #text do
    h = (h * 33 + text:byte(i)) % 4294967296
  end
  return string.format("%08x", h)
end

-- Records the asker lacks or has older. have: owner -> rev the asker holds.
function Protocol.Newer(records, have)
  local out = {}
  for owner, record in pairs(records) do
    local held = have[owner]
    if held == nil or held < record.rev then
      out[#out + 1] = { owner = record.identityOwner or owner, rev = record.rev, at = record.at, data = record.data }
    end
  end
  table.sort(out, function(a, b) return a.owner < b.owner end)
  return out
end

-- NEED payload carries a list of "owner:rev" strings. Owners never contain a colon.
function Protocol.ParseHave(list)
  local have = {}
  if type(list) ~= "table" then return have end
  for _, item in ipairs(list) do
    if type(item) == "string" then
      local owner, rev = item:match("^(.*):(%d+)$")
      if owner and ns.Identity.ValidName(owner) then have[owner] = tonumber(rev) end
    end
  end
  return have
end

function Protocol.HaveList(records)
  local list = {}
  for owner, record in pairs(records) do
    list[#list + 1] = owner .. ":" .. tostring(record.rev)
  end
  table.sort(list)
  return list
end

-- Flat-table equality for record data (strings, numbers, booleans).
function Protocol.SameData(a, b)
  if a == nil or b == nil then return a == b end
  for k, v in pairs(a) do if b[k] ~= v then return false end end
  for k in pairs(b) do if a[k] == nil then return false end end
  return true
end

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["Protocol.lua"]=true end
