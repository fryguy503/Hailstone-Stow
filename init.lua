-- Bridge server identity and slash commands into the Modern interface.
local hs = require("hailstone")
local mq = require("mq")
local settingsRequested = false
local finderQuery
local previousServer, identity

hs.ui_function("server_identity", function()
  local server = hs.server()
  if not server then
    previousServer, identity = nil, nil
  elseif not previousServer or server.host ~= previousServer.host or server.port ~= previousServer.port
      or server.world ~= previousServer.world or server.world_host ~= previousServer.world_host then
    previousServer = server
    identity = string.format("%s|%s|%s|%s", server.host or "", server.port or "", server.world or "", server.world_host or "")
  end
  return identity
end)

hs.ui_function("take_requests", function()
  if not settingsRequested and finderQuery == nil then return false end
  local requests = {settings = settingsRequested, finder = finderQuery}
  settingsRequested, finderQuery = false, nil
  return requests
end)

-- Keep outstanding requests reachable if an older UI layer is still loaded.
hs.ui_function("take_settings_request", function()
  local requested = settingsRequested
  settingsRequested = false
  return requested
end)

hs.ui_function("take_alt_finder_request", function()
  local query = finderQuery
  finderQuery = nil
  return query
end)

-- Some servers allow drawing but deny commands. The Stow window still runs there.
if pcall(mq.bind, "/stow", function() settingsRequested = true end) then
  hs.menu("Stow Settings", "/stow")
end
if pcall(mq.bind, "/altfinder", function(...) finderQuery = table.concat({...}, " ") end) then
  hs.menu("Stow Alt Finder", "/altfinder")
end
