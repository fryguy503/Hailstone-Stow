-- Run from the add-on checkout with Lua 5.4.
local load = dofile
local styleDepth, colors, styleVars, windows, focusRequests = 0, 0, 0, 0, 0
local width, clicked, close, navigationPreview = 640, nil, false, nil
local checkboxes, pages = {}, {}
local navigation = "##stow-settings-navigation"
local preferredLabel = "Prefer tradeskill bags"
local color = {1, 1, 1, 1}

dofile = function(path)
  if path == "lib/theme.lua" then
    return {color = {heading = color, inset = color, frameBorder = color}}
  elseif path == "lib/style.lua" then
    return {
      Push = function() styleDepth = styleDepth + 1 end,
      Pop = function() styleDepth = styleDepth - 1 end,
    }
  end
  return load(path)
end

local function nop() end
ui = {
  Col = {Text = 1, ChildBg = 2, Border = 3},
  StyleVar = {WindowPadding = 1, ItemSpacing = 2, FramePadding = 3, FrameBorderSize = 4},
  Cond = {FirstUseEver = 1},
  WindowFlags = {NoCollapse = 1},
  InputTextFlags = {EnterReturnsTrue = 1},
  GetIO = function() return {uiScale = 1, width = 800, height = 600} end,
  GetContentRegionAvail = function() return width end,
  SetNextWindowSize = nop,
  SetNextWindowFocus = function() focusRequests = focusRequests + 1 end,
  Begin = function(title)
    assert(title == "Stow Settings###stow.settings" and styleDepth == 1)
    windows = windows + 1
    return true, not close
  end,
  End = nop,
  BeginChild = function(id)
    pages[id] = true
    return true
  end,
  EndChild = nop,
  PushStyleColor = function() colors = colors + 1 end,
  PopStyleColor = function() colors = colors - 1 end,
  PushStyleVar = function() styleVars = styleVars + 1 end,
  PopStyleVar = function(count) styleVars = styleVars - (count or 1) end,
  SeparatorText = nop, TextWrapped = nop, SameLine = nop,
  SetNextItemWidth = nop, BeginDisabled = nop, EndDisabled = nop,
  IsItemHovered = function() return false end,
  Button = function() return false end,
  InputTextWithHint = function(_, _, value) return value, false end,
  Checkbox = function(label, value)
    checkboxes[label] = value
    if clicked == label then return not value, true end
    return value, false
  end,
  BeginCombo = function(id, preview)
    if id ~= navigation then return false end
    navigationPreview = preview
    return true
  end,
  EndCombo = nop,
  Selectable = function(label) return clicked == label end,
}

local O = dofile("ui/modern/lib/stow_options.lua")
assert(dofile("ui/modern/lib/stow_options.lua") == O, "the dock and command share one settings window")

local preference, writes = true, 0
local model = {
  get = function(key) return key == "preferTradeskillBags" and preference end,
  set = function(key, value)
    assert(key == "preferTradeskillBags")
    preference, writes = value, writes + 1
  end,
  presets = function() return {} end,
  status = nop,
}

local function frame(click)
  clicked, navigationPreview = click, nil
  checkboxes, pages = {}, {}
  O.frame(model)
  assert(styleDepth == 0 and colors == 0 and styleVars == 0, "settings must restore the UI style")
end

frame()
assert(windows == 0, "nothing draws before Stow settings opens")
O.open()
frame()
assert(windows == 1 and focusRequests == 1 and pages[navigation] and pages.views)
frame("Item handling")
assert(pages["item-handling"] and checkboxes[preferredLabel] == true)
frame(preferredLabel)
assert(preference == false and writes == 1)
frame()
assert(checkboxes[preferredLabel] == false)

width = 360
frame("Views")
assert(navigationPreview == "Item handling" and not pages[navigation] and pages.views)
frame("Item handling")
assert(navigationPreview == "Views" and checkboxes[preferredLabel] == false)
frame(preferredLabel)
assert(preference == true and writes == 2)

O.open()
close = true
frame()
assert(focusRequests == 2)
local drawn = windows
frame()
assert(windows == drawn, "the close button hides subsequent frames")

print("Stow settings tests passed")
