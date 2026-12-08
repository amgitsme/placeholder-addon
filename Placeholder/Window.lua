-- Compatibility adapters for the sync-core public row/status helpers. No window lives here.
local addonName, ns = ...

local Window = {}
ns.Window = Window

-- records: owner -> { data = { class, level, addon, seen }, rev, at }
function Window.Rows(records)
  local rows = {}
  for owner, record in pairs(records) do
    local d = record.data or {}
    rows[#rows + 1] = {
      name = owner,
      class = d.class or "?",
      level = d.level or 0,
      addon = d.addon or "?",
      seen = d.seen or record.at or 0,
    }
  end
  table.sort(rows, function(a, b) return a.name < b.name end)
  return rows
end

local function ago(seconds)
  if not seconds or seconds <= 0 then return "never" end
  return tostring(seconds) .. " s"
end

function Window.StatusLine(status, now)
  return string.format(
    "queued %d | last sync %s | lockdown %s | sent %d | failed %d | ignored (newer %d, not in guild %d, codec %d) | refused %d",
    status.queued,
    status.lastSync and ago(now - status.lastSync) or "never",
    status.locked and "yes" or "no",
    status.sent, status.failed, status.ignoredNewer, status.ignoredRoster, status.ignoredCodec, status.refused)
end

function Window.Toggle() return ns.UI.Toggle() end
function Window.Render() return ns.UI.Refresh() end

do local _,loadedNS=...; loadedNS.LoadedFiles=loadedNS.LoadedFiles or {}; loadedNS.LoadedFiles["Window.lua"]=true end
