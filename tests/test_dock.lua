-- Run from the add-on checkout with Lua 5.4.
local load = dofile
local positions, labels, labelColors, clicks = {}, {}, {}, {}
local x, y, last, hit, hover, right, held, tooltip, jobScope, jobMode
local finderQuery
local stackTargets, stackRemainder, stackPin, merges, preferredStacks, lastMerge
local preferTradeskillBags = false
local timeToExpand = true
local consumedRight = 0
local measurements, sharedCoin = 0, "34"
local fontHeight = 12

local color = setmetatable({}, {__index = function() return {1, 1, 1, 1} end})
color.accent, color.gold = {0.4, 0.8, 1, 1}, {1, 0.8, 0.4, 1}
local model = {
  get = function(key)
    if key == "preferTradeskillBags" then return preferTradeskillBags end
    return key == "compressEmpty" and timeToExpand or false
  end,
  canPlace = function(cell) return cell.fits end,
  click = function(cell) clicks[#clicks + 1] = cell.place; return true end,
  hasStackTarget = function() return stackTargets ~= nil end,
  stackTargets = function(_, pin, prefer)
    stackPin = pin
    return stackTargets, prefer and preferredStacks or nil
  end,
  mergeHeld = function(stacks)
    lastMerge = stacks
    merges = merges + 1
    return stackRemainder
  end,
  run = function(scope, mode) jobScope, jobMode = scope, mode end,
}
local function nop() end
local replacements = {
  ["lib/stow_model.lua"] = model,
  ["lib/stow_options.lua"] = {},
  ["lib/stow_alt_finder.lua"] = {open = function(query) finderQuery = query end},
  ["lib/menuicons.lua"] = {Draw = nop},
  ["lib/trade_common.lua"] = {COIN = {
    {"pp", "Platinum", color.platinum}, {"gp", "Gold", color.gold},
    {"sp", "Silver", color.silver}, {"cp", "Copper", color.copper},
  }},
  ["lib/theme.lua"] = {
    color = color, font = {small = "small"},
    Text = function(_, _, text, tint) labels[last], labelColors[last] = text, tint end,
    TextSize = function(s) measurements = measurements + 1; return #s * fontHeight / 2, fontHeight end,
    Thousands = tostring,
    Fit = function(s) return s end,
    TakeRightClick = function() consumedRight = consumedRight + 1 end,
  },
}
dofile = function(path) return replacements[path] or load(path) end
hs = {UI = {
  character = {Money = function() return 1234 end},
  windows = {Text = function(_, id) return id == "shared" and sharedCoin or "1234" end},
  inventory = {
    ItemJob = nop, Item = function() return held end, CursorSlot = 33, CanPlace = nop,
  },
}}
ui = {
  Mouse = {Left = 0, Right = 1},
  GetCursorScreenPos = function() return 0, 0 end,
  GetCursorPos = function() return 0, 0 end,
  SetCursorScreenPos = function(dx, dy) x, y = dx, dy end,
  SetCursorPos = nop,
  InvisibleButton = function(id, w, h)
    positions[id], last = {x = x, y = y, w = w, h = h}, id
    return id == hit
  end,
  SetTooltip = function(text) tooltip = text end,
  IsItemHovered = function() return last == hover end,
  IsMouseClicked = function(button) return button == 1 and right end,
  IsItemActive = function() return false end,
  DrawRect = nop, DrawRectFilled = nop, DrawCircleFilled = nop, DrawLine = nop,
  Dummy = nop, BeginPopup = function() return false end,
}

local dock = load("ui/modern/lib/stow_dock.lua")
local state = {title = "Stow Bank", expandedFree = {}}
local personal = {scope = "bank", free = 3, capacity = 16, cells = {
  {place = "b:0", fits = false}, {place = "b:1", fits = true}, {place = "b:2", fits = true},
}}
local shared = {scope = "shared", free = 2, capacity = 8, cells = {
  {place = "s:0"}, {place = "s:1", fits = true},
}}
local options = {coins = {"platinum"}, sharedCoin = "shared"}
local measured = dock.measure("BankWnd", "bank", options, state, 1, {personal, shared})

local function draw(width, layout)
  positions, labels, labelColors = {}, {}, {}
  layout = layout or measured
  dock.draw(layout, width)
  local rightEdge = positions["##stowDock.close"]
  assert(rightEdge.x + rightEdge.w == width - layout.padding, "close should be at the right edge")
  assert(rightEdge.y + rightEdge.h + layout.padding == dock.height(layout, width))
  assert(positions["##stowDock.move"].x == layout.padding, "label should be at the left edge")
  local ordered = {}
  for id, pos in pairs(positions) do
    assert(pos.x >= layout.padding and pos.x + pos.w <= width - layout.padding, id .. " is outside dock")
    ordered[#ordered + 1] = pos
  end
  table.sort(ordered, function(a, b) return a.y == b.y and a.x < b.x or a.y < b.y end)
  for i = 2, #ordered do
    local prev, next = ordered[i - 1], ordered[i]
    if prev.y == next.y then assert(prev.x + prev.w <= next.x, "dock items overlap") end
  end
end

draw(measured.width)
assert(positions["##stowDock.altFinder"], "Alt Finder is available without the native index")
assert(labels["##stowCoin.shared"] == "S 34")
assert(labels["##stowDock.empty.bank"] == "P 3")
assert(labels["##stowDock.empty.shared"] == "S 2")
local reads = measurements
assert(dock.measure("BankWnd", "bank", options, state, 1, {personal, shared}) == measured)
draw(measured.width)
assert(measurements == reads, "unchanged coin counts and capacity reuse the measured layout")
fontHeight = 24
local enlarged = dock.measure("BankWnd", "bank", options, state, 1, {personal, shared}, 24)
assert(enlarged.width > measured.width and enlarged.row > measured.row,
  "minimum text size invalidates dock measurements at unchanged UI scale")
fontHeight = 12
measured = dock.measure("BankWnd", "bank", options, state, 1, {personal, shared})
local originalWidth = measured.width
sharedCoin = "3456"
assert(dock.measure("BankWnd", "bank", options, state, 1, {personal, shared}) == measured)
assert(measured.width > originalWidth, "a changed coin count still recalculates the dock width")
draw(measured.width)
assert(labels["##stowCoin.shared"] == "S 3456")
sharedCoin = "34"
dock.measure("BankWnd", "bank", options, state, 1, {personal, shared})
local height = dock.height(measured, measured.width)
draw(measured.width + 180)
assert(positions["##stowDock.close"].y == measured.padding)
assert(dock.height(measured, measured.width + 180) == height, "full labels must keep the same one-row height")
assert(labels["##stowCoin.shared"] == "Shared 34")
assert(labels["##stowDock.empty.bank"] == "Personal 3")
assert(labels["##stowDock.empty.shared"] == "Shared 2")
for width = 54, measured.width - 1 do draw(width) end

hit, hover = "##stowDock.stack", "##stowDock.stack"
draw(measured.width)
assert(tooltip == "Restack matching items in the personal bank")
assert(jobScope == "bank" and jobMode == "stack")

local inventory = dock.measure("InventoryWnd", "inventory", {}, {title = "Stow Bags", expandedFree = {}}, 1, {})
dock.draw(inventory, inventory.width)
assert(tooltip == "Restack matching items")
assert(jobScope == "inventory" and jobMode == "stack")

-- Identical controls in the footer and optional cards operate on the scope supplied by the view.
local personalFooter, sharedFooter, sharedTile = "##stowDock.empty.bank", "##stowDock.empty.shared", "##stowSlot.empty.shared"
hit, hover, held = personalFooter, personalFooter, {name = "Held item"}
draw(measured.width)
assert(clicks[#clicks] == "b:1")
assert(tooltip:match("Personal bank") and tooltip:match("2 compatible slots"))
hit, hover = sharedFooter, sharedFooter
draw(measured.width)
assert(clicks[#clicks] == "s:1", "prefer a known eligible slot to an unchecked slot")
assert(tooltip:match("Shared bank") and tooltip:match("1 compatible") and tooltip:match("1 unchecked"))

hit, hover, right = nil, sharedTile, true
dock.drawTarget(measured, shared, 0, 0, 30, 30, true)
assert(state.expandedFree.shared and not state.expandedFree.bank and consumedRight == 1)
hit, hover, right, held = personalFooter, personalFooter, nil, nil
draw(measured.width)
assert(state.expandedFree.bank and state.expandedFree.shared)
hit, hover = sharedFooter, sharedFooter
draw(measured.width)
assert(not state.expandedFree.shared and state.expandedFree.bank)

timeToExpand = false
draw(measured.width)
assert(not state.expandedFree.shared)
assert(#clicks == 2)

local carried = {scope = "inventory", free = 0, capacity = 8, cells = {}, pin = "i:24"}
hit, hover, held = nil, "##stowDock.empty.inventory", {name = "Held stack"}
stackTargets, merges = {{place = "i:24:1"}}, 0
dock.drawTarget(inventory, carried, 0, 0, 30, 30, false)
assert(stackPin == nil and merges == 0 and tooltip:match("fill matching stacks"))
hit = hover
dock.drawTarget(inventory, carried, 0, 0, 30, 30, false)
assert(merges == 1 and #clicks == 2 and stackPin == "i:24")
assert(tooltip:match("fill matching stacks"))

hit, hover = "##stowSlot.empty.inventory", "##stowSlot.empty.inventory"
carried.free, carried.cells = 1, {{place = "i:24:2", fits = true}}
dock.drawTarget(inventory, carried, 0, 0, 30, 30, true)
assert(merges == 2 and #clicks == 2, "a completed merge leaves the free slot empty")
stackRemainder = held
dock.drawTarget(inventory, carried, 0, 0, 30, 30, true)
assert(merges == 3 and clicks[3] == "i:24:2", "overflow uses the eligible empty slot")

preferTradeskillBags = true
held = {name = "Crafting Silk"}
stackRemainder = held
preferredStacks = {{place = "i:24:0"}}
carried.cells = {
  {place = "i:23:2", fits = true},
  {place = "i:24:1", fits = false, tradeskillBag = true},
  {place = "i:24:2", fits = true, tradeskillBag = true},
}
dock.drawTarget(inventory, carried, 0, 0, 30, 30, true)
assert(lastMerge == preferredStacks and merges == 4 and clicks[4] == "i:24:2",
  "the specialized stack and compatible specialized slot precede the general stack")
assert(tooltip:match("stow in a tradeskill bag"))
stackRemainder = nil
dock.drawTarget(inventory, carried, 0, 0, 30, 30, true)
assert(merges == 5 and #clicks == 4, "a complete specialized merge stops further placements")
preferredStacks, stackRemainder = nil, held
carried.cells[3].fits = false
dock.drawTarget(inventory, carried, 0, 0, 30, 30, true)
assert(lastMerge == stackTargets and merges == 6 and clicks[5] == "i:23:2",
  "ineligible tradeskill slots fall back to the ordinary stack and slot")
preferTradeskillBags = false
carried.cells[3].fits = true
dock.drawTarget(inventory, carried, 0, 0, 30, 30, true)
assert(lastMerge == stackTargets and clicks[6] == "i:23:2", "disabling the option restores ordinary placement order")
held = nil

state.query = "Spider Silk"
hit, hover = "##stowDock.altFinder", "##stowDock.altFinder"
measured = dock.measure("BankWnd", "bank", {}, state, 1, {personal, shared})
draw(measured.width)
assert(finderQuery == "Spider Silk" and tooltip:match("Alt Finder"))

local carriedFinder = dock.measure("InventoryWnd", "inventory", {}, state, 1, {})
dock.draw(carriedFinder, carriedFinder.width)
assert(positions["##stowDock.altFinder"], "Alt Finder is available from carried bags too")

local registered, nativeClicks, changeAvailable = {}, {}, false
local autoInventory, autoInventoryAvailable, placedInTradeskillBag, priorityAttempts
ui.window = function(name, render) registered[name] = render end
hs.UI.session = {InGame = function() return true end}
hs.UI.windows.ChildState = function(window, child)
  if child == "Hailstone_AutoInventory" then return autoInventoryAvailable end
  assert((window == "BankWnd" or window == "BigBankWnd") and child == "ChangeButton")
  return changeAvailable
end
hs.UI.windows.ChildShown = function() return true end
hs.UI.windows.ClickChild = function(window, child, button)
  nativeClicks[#nativeClicks + 1] = {window, child, button}
end
model.placeInTradeskillBag = function(item)
  assert(item == held)
  priorityAttempts = priorityAttempts + 1
  return placedInTradeskillBag
end
replacements["lib/stow_view.lua"] = {
  model = model,
  active = function() return true end,
  compact = function(window, _, _, scope, bankOptions)
    autoInventory = bankOptions.extraActions[2]
    measured = dock.measure(window, scope, bankOptions, state, 1, {personal, shared})
    draw(measured.width)
  end,
}
load("ui/modern/bank.lua")

hit, hover = "##stowDock.change", "##stowDock.change"
registered.Bank()
assert(labels[hit] == "Change" and #nativeClicks == 0, "disabled Change does not call the banker")
changeAvailable = true
for _, name in ipairs({"Bank", "Big Bank"}) do
  registered[name]()
  local click = nativeClicks[#nativeClicks]
  assert(click[1] == (name == "Bank" and "BankWnd" or "BigBankWnd"))
  assert(click[2] == "ChangeButton" and click[3] == "left")
  assert(tooltip:match("carried and personal bank"))
end
assert(#nativeClicks == 2)
assert(autoInventory.label == "Auto-Inventory")
held, autoInventoryAvailable, priorityAttempts = {name = "Spider Silk"}, false, 0
autoInventory.run()
assert(priorityAttempts == 0 and #nativeClicks == 2, "disabled Auto-Inventory leaves the cursor alone")
autoInventoryAvailable, placedInTradeskillBag = true, true
autoInventory.run()
assert(priorityAttempts == 1 and #nativeClicks == 2, "a successful priority placement completes Auto-Inventory")
placedInTradeskillBag = false
autoInventory.run()
assert(priorityAttempts == 2 and #nativeClicks == 3 and nativeClicks[3][2] == "Hailstone_AutoInventory",
  "the bank dock uses native Auto-Inventory when no tradeskill bag takes the item")
held = nil
hit, hover = nil, nil
for width = 54, measured.width - 1 do draw(width) end
positions = {}
dock.draw(carriedFinder, carriedFinder.width)
assert(not positions["##stowDock.change"], "Change is only shown in the bank")

do
  local carriedState = {title = "Stow Bags", expandedFree = {}}
  local settings = {}
  local regular = {place = "i:23:1", fits = true}
  local tradeskill = {place = "i:24:0", fits = true, tradeskillBag = true}
  local target = {scope = "inventory", free = 5, capacity = 20, cells = {regular, tradeskill}}
  local regularId, tradeskillId = "##stowDock.empty.inventory", "##stowDock.empty.tradeskill.inventory"
  local layout = dock.measure("InventoryWnd", "inventory", settings, carriedState, 1, {target})
  draw(layout.width, layout)
  assert(labels[regularId] == "5" and not positions[tradeskillId], "unknown bag types keep the original total")

  target.tradeskillFree, target.tradeskillCapacity = 2, 8
  layout = dock.measure("InventoryWnd", "inventory", settings, carriedState, 1, {target})
  timeToExpand, preferTradeskillBags, stackTargets = true, true, nil
  for _, id in ipairs({regularId, tradeskillId}) do
    hover = id
    draw(layout.width, layout)
    assert(labels[regularId] == "3" and labels[tradeskillId] == "T 2")
    assert(labelColors[regularId] == color.accent and labelColors[tradeskillId] == color.gold)
    assert(tooltip:find("5 / 20 slots free", 1, true))
    assert(tooltip:find("Regular slots  3 / 12 free", 1, true))
    assert(tooltip:find("Tradeskill slots  2 / 8 free", 1, true))
  end

  target.tradeskillFree = 1
  assert(dock.measure("InventoryWnd", "inventory", settings, carriedState, 1, {target}) == layout)
  draw(layout.width, layout)
  assert(labels[regularId] == "4" and labels[tradeskillId] == "T 1", "both counts update when overall free space is stable")

  held = {name = "Crafting Silk"}
  for _, id in ipairs({regularId, tradeskillId}) do
    hit, hover = id, id
    draw(layout.width, layout)
    assert(clicks[#clicks] == tradeskill.place, "either marker prioritizes a compatible tradeskill bag")
    assert(labelColors[regularId] == color.accent and labelColors[tradeskillId] == color.gold)
  end
  preferTradeskillBags = false
  draw(layout.width, layout)
  assert(clicks[#clicks] == regular.place, "a marker still honors the disabled placement preference")

  hit, hover, held, right = nil, tradeskillId, nil, true
  draw(layout.width, layout)
  assert(carriedState.expandedFree.inventory, "right-click on the new marker toggles the existing free slots")
  right = false
  target.free, target.tradeskillFree, target.cells = 3, 0, {regular}
  assert(dock.measure("InventoryWnd", "inventory", settings, carriedState, 1, {target}) == layout)
  draw(layout.width, layout)
  assert(labels[tradeskillId] == "T 0")
  assert(tooltip:find("Tradeskill slots  0 / 8 free", 1, true), "full bags keep their marker and show their capacity")
  local reads = measurements
  dock.measure("InventoryWnd", "inventory", settings, carriedState, 1, {target})
  draw(layout.width, layout)
  assert(measurements == reads, "stable split counts reuse the layout")
  for width = 54, layout.width - 1 do draw(width, layout) end

  hover = "##stowSlot.empty.inventory"
  dock.drawTarget(layout, target, 0, 0, 30, 30, true)
  assert(labels[hover] == "3" and tooltip:find("3 / 20 slots free", 1, true), "Empty Slots cards still show totals")
end

do
  local bankState = {title = "Stow Bank", expandedFree = {}}
  local personalTrade = {scope = "bank", free = 1, capacity = 6, tradeskillFree = 1, tradeskillCapacity = 6,
    cells = {{place = "b:0:1", fits = true, tradeskillBag = true}}}
  local sharedTrade = {scope = "shared", free = 1, capacity = 4, tradeskillFree = 1, tradeskillCapacity = 4,
    cells = {{place = "s:0:1", fits = true, tradeskillBag = true}}}
  local layout = dock.measure("BankWnd", "bank", {}, bankState, 1, {personalTrade, sharedTrade})
  held, preferTradeskillBags = {name = "Crafting Silk"}, true
  hit, hover = "##stowDock.empty.tradeskill.bank", "##stowDock.empty.tradeskill.bank"
  draw(layout.width, layout)
  assert(labels[hit] == "P T 1" and clicks[#clicks] == "b:0:1")
  assert(tooltip:find("Personal bank", 1, true) and tooltip:find("Tradeskill slots  1 / 6 free", 1, true))
  hit, hover = "##stowDock.empty.tradeskill.shared", "##stowDock.empty.tradeskill.shared"
  draw(layout.width, layout)
  assert(labels[hit] == "S T 1" and clicks[#clicks] == "s:0:1")
  assert(tooltip:find("Shared bank", 1, true) and tooltip:find("Tradeskill slots  1 / 4 free", 1, true))
end

print("Stow dock tests passed")
