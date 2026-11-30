local Stow = dofile("lib/stow_model.lua")
local Options = dofile("lib/stow_options.lua")
local Finder = dofile("lib/stow_alt_finder.lua")
local API = hs.UI
local updateIndex = API.inventory.UpdateAltFinder
local wallTime = os and os.time
local lastIndexSecond
local takeRequests, takeSettingsRequest, takeFinderRequest
local settingsOpen, lastPoll = false, -math.huge

local function pollRequests()
  if not takeRequests and not takeSettingsRequest and not takeFinderRequest then
    local owner = API.plugins.Get("stow")
    if not owner then return end
    takeRequests, takeSettingsRequest, takeFinderRequest = owner.take_requests, owner.take_settings_request,
      owner.take_alt_finder_request
  end
  local requests = takeRequests and takeRequests()
  if requests == false then return end
  local settings, query
  if requests then
    settings, query = requests.settings, requests.finder
  else
    -- The script may still be running an older version after a window reload.
    settings = takeSettingsRequest and takeSettingsRequest()
    query = takeFinderRequest and takeFinderRequest()
  end
  if settings then settingsOpen = true end
  if query then Finder.open(query ~= "" and query or nil) end
end

ui.window("Stow Maintenance", function()
  if not API.session.InGame() then
    lastIndexSecond = nil
    if lastPoll ~= -math.huge then
      settingsOpen, lastPoll = false, -math.huge
      Stow.endSession()
    end
    Finder.frame(false)
    return
  end
  if updateIndex then
    -- The native index takes at most one snapshot per wall-clock second.
    local second = wallTime and wallTime()
    if not second or second ~= lastIndexSecond then
      updateIndex()
      lastIndexSecond = second
    end
  end
  Stow.pulse()
  local now = ui.GetTime()
  if now < lastPoll or now - lastPoll >= 0.2 then
    lastPoll = now
    pollRequests()
  end
  Finder.frame(true)
  if not settingsOpen then return end
  ui.SetNextWindowSize(525, 460, ui.Cond.FirstUseEver)
  local visible, open = ui.Begin("Stow Settings###stow.settings", true)
  if visible then Options.draw(Stow) end
  ui.End()
  settingsOpen = open
end)
