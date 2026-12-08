local V = dofile("lib/stow_view.lua")
local slots = dofile("lib/items.lua")
local API = hs.UI
local S = V.model
local INVENTORY = "InventoryWindow"
local combinedOptions = {
  coinWindow = INVENTORY,
  coins = { "IW_Money0", "IW_Money1", "IW_Money2", "IW_Money3" },
  coinHint = function()
    local parcels = API.inventory.Parcels() ~= nil and API.windows.TabPage("MerchantWnd", "MW_MerchantSubwindows") == 2
    return parcels and "Click to send money by parcel (Shift: all)" or "Pick up coin (Shift: all)"
  end,
  extraActions = {
    { label = "Auto-Inventory",
      available = function() return API.windows.ChildState(INVENTORY, "Hailstone_AutoInventory") == true end,
      run = function()
        if API.windows.ChildState(INVENTORY, "Hailstone_AutoInventory") == true then
          local held = API.inventory.Item(API.inventory.CursorSlot)
          if not S.placeInTradeskillBag(held) then
            API.windows.ClickChild(INVENTORY, "Hailstone_AutoInventory", "left")
          end
        end
      end },
  },
}

local bagWindows = {}
for _, family in ipairs({ { "Pack", 10 }, { "BankPack", 24 }, { "SharedBankPack", 2 }, { "Bag", 36 } }) do
  for n = 1, family[2] do bagWindows[#bagWindows + 1] = family[1] .. n end
end
local scanWindows

local function findBagWindows()
  local list = API.debug and API.debug.Screens and API.debug.Screens()
  if type(list) ~= "table" then return bagWindows end
  local registered = {}
  for _, screen in ipairs(list) do registered[screen.name] = true end
  -- Each stock client registers all 36 of its bag windows, including closed bags.
  -- Keep both hotkey aliases and fall back to the full scan for an incomplete screen list.
  local found, windows = 0, {}
  for _, name in ipairs(bagWindows) do
    if registered[name] then found = found + 1 end
    if registered[name] or name == "Pack1" or name == "Bag1" then windows[#windows + 1] = name end
  end
  return found >= 36 and windows or bagWindows
end

local bagByWindow = {}
local previouslyOpen, current, openedTogether = {}, {}, {}
local opened, carried, newBags = {}, {}, {}
local seenByScope = {inventory = {}, bank = {}, shared = {}, other = {}}

local function clear(values)
  for key in pairs(values) do values[key] = nil end
end

local function identify(window)
  if not API.windows.Shown(window) then
    bagByWindow[window] = nil
    return nil
  end
  local name, count, combine, scope, slot = API.inventory.BagInfo(window)
  if not name or not count or count < 1 then
    bagByWindow[window] = nil
    return nil
  end
  local bag = bagByWindow[window]
  if not bag or name ~= bag.name or count ~= bag.count or combine ~= bag.combine or scope ~= bag.scope or slot ~= bag.slot then
    bag = {window = window, name = name, count = count, combine = combine, scope = scope, slot = slot, cells = {},
      sortable = scope == "inventory" or scope == "bank"}
    bagByWindow[window] = bag
  end
  return bag
end

local function stillOpen(bag)
  if not API.windows.Shown(bag.window) then return false end
  local name, _, _, scope, slot = API.inventory.BagInfo(bag.window)
  return name == bag.name and scope == bag.scope and slot == bag.slot
end

local function closeBag(bag)
  if stillOpen(bag) then API.windows.ClickChild(bag.window, "StandardDoneButton", "left") end
end

local function closeInventoryBags()
  -- Close in reverse order because the legacy BagN identifiers shift as bags close.
  for n = #carried, 1, -1 do
    local bag = carried[n]
    if bag.slot >= API.inventory.FirstBagSlot and bag.slot <= API.inventory.LastBagSlot then closeBag(bag) end
  end
end

local function popupCell(bag, sub)
  local cell = bag.cells[sub]
  if cell then return cell end
  cell = {id = "##bag-slot." .. sub, label = bag.name .. ", slot " .. (sub + 1),
    opts = {held = true, compare = function() return API.compare.BagSlotItem(bag.window, sub) end}}
  cell.click = function(button, outside)
    if not stillOpen(bag) then return false end
    return API.inventory.BagSlotClick(bag.window, sub, button, outside)
  end
  bag.cells[sub] = cell
  return cell
end

local function popupBody(bag, scale, clipTop, clipBottom)
  if bag.combine then
    if ui.Button("Combine") and stillOpen(bag) then
      API.windows.ClickChild(bag.window, "Container_Combine", "left")
    end
    ui.SameLine()
    if ui.Button("Done") then closeBag(bag) end
    ui.Separator()
  end
  if bag.sortable then
    V.actions(bag.scope, bag.window)
    ui.Separator()
  end
  local size, step = bag.tile * scale, (bag.tile + 5) * scale
  local columns = math.max(1, math.floor((ui.GetContentRegionAvail() + 5 * scale) / step))
  local x, y = ui.GetCursorScreenPos()
  local cx, cy = ui.GetCursorPos()
  local firstRow = math.max(0, math.ceil((clipTop - y - size) / step))
  local lastRow = math.floor((clipBottom - y) / step)
  for sub = firstRow * columns, math.min(bag.count, (lastRow + 1) * columns) - 1 do
    local cell = popupCell(bag, sub)
    -- The host can change a recast overlay or stack count without advancing ItemsRevision.
    local item = API.inventory.BagSlotItem(bag.window, sub)
    slots.Slot(cell.id, x + (sub % columns) * step, y + (sub // columns) * step,
      size, scale, item, nil, cell.label, cell.click, cell.opts)
  end
  ui.SetCursorPos(cx, cy)
  ui.Dummy(size, math.ceil(bag.count / columns) * step)
end

local function drawBag(bag, revision)
  if not stillOpen(bag) then return end
  if not bag.title or bag.revision ~= revision then
    local kind = V.bagKind(API.inventory.BagSlotItem(bag.window, -1))
    bag.title = bag.name .. (kind and (" · " .. kind.label) or "") .. "###stow." .. bag.window
    bag.revision = revision
  end
  local tile = S.get("size")
  if bag.tile ~= tile then
    bag.tile = tile
    bag.width = math.max(bag.sortable and 175 or 140, math.min(5, bag.count) * (tile + 5) + 19)
    local columns = math.max(1, (bag.width - 19) // (tile + 5))
    bag.height = 46 + math.ceil(bag.count / columns) * (tile + 5) + (bag.combine and 34 or 0) + (bag.sortable and 34 or 0)
  end
  if not bag.body then
    bag.body = function(scale, top, bottom) popupBody(bag, scale, top, bottom) end
    bag.close = function() closeBag(bag) end
  end
  V.window(bag.window, bag.title, bag.window, bag.width, bag.height, bag.body, bag.close)
end

ui.window("Bags", function()
  local inGame = API.session.InGame()
  if not inGame or not V.active("replaceBags") then
    clear(previouslyOpen)
    clear(current)
    clear(openedTogether)
    clear(bagByWindow)
    clear(opened)
    clear(carried)
    clear(newBags)
    V.closeCompact("allBags")
    if inGame then return ui.base_window() end
    return
  end
  clear(opened)
  clear(carried)
  clear(newBags)
  clear(current)
  for _, seen in pairs(seenByScope) do clear(seen) end
  -- Shown also claims closed windows, so the client routes bag hotkeys to this view.
  if not scanWindows then scanWindows = findBagWindows() end
  for _, name in ipairs(scanWindows) do
    local bag = identify(name)
    local seen = bag and (seenByScope[bag.scope] or seenByScope.other)
    if seen and not seen[bag.slot] then
      seen[bag.slot] = true
      opened[#opened + 1] = bag
      if bag.scope == "inventory" then
        carried[#carried + 1] = bag
        current[bag.slot] = bag.name
        if previouslyOpen[bag.slot] ~= bag.name then newBags[#newBags + 1] = bag end
      end
    end
  end
  for slot, name in pairs(openedTogether) do
    if current[slot] ~= name then openedTogether[slot] = nil end
  end
  -- Open All creates its windows together. The default chord also identifies the burst when only one bag opens.
  -- Keep the marks by physical slot, including on clients that reuse BagN identifiers.
  if #newBags > 1 or (#newBags == 1 and ui.GetIO().shift and ui.IsKeyPressed(ui.Key.B)) then
    for _, bag in ipairs(newBags) do openedTogether[bag.slot] = bag.name end
  end
  previouslyOpen, current = current, previouslyOpen

  local first
  for _, bag in ipairs(carried) do
    if openedTogether[bag.slot] ~= nil then
      first = bag
      break
    end
  end
  if first then
    V.compact(first.window, "Stow Bags", "allBags", "inventory", combinedOptions,
      closeInventoryBags)
  else
    V.closeCompact("allBags")
  end
  local revision
  for _, bag in ipairs(opened) do
    if bag.scope ~= "inventory" or openedTogether[bag.slot] == nil then
      revision = revision or API.inventory.ItemsRevision()
      drawBag(bag, revision)
    end
  end
  local world = identify("WorldContainer")
  if world then drawBag(world, revision or API.inventory.ItemsRevision()) end
end)
