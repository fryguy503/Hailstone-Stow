local S = dofile("lib/stow_model.lua")
local T = dofile("lib/theme.lua")
local style = dofile("lib/style.lua")
local escape = dofile("lib/escape.lua")
local slots = dofile("lib/items.lua")
local Cards = dofile("lib/stow_cards.lua")
local Dock = dofile("lib/stow_dock.lua")
local API = hs.UI
local C = T.color
local V = { model = S }
local clearNewWidth = 20
local clearNewOptions = {tooltip = "Clear New Items for all carried items"}

local bankTints = { slate = { 0.58, 0.65, 0.78, 1 }, blue = { 0.42, 0.74, 0.99, 1 } }
local bagKinds = {
  [2] = { badge = "Q", label = "Quiver" },
  [8] = { badge = "TH", label = "Throwing only" },
  [58] = { badge = "TS", label = "Tradeskill only" },
}
local layouts, compactStates = {}, {}
local job
local compactFlags = ui.WindowFlags.NoSavedSettings | ui.WindowFlags.NoTitleBar | ui.WindowFlags.NoBackground
  | ui.WindowFlags.NoResize | ui.WindowFlags.NoMove | ui.WindowFlags.NoCollapse
  | ui.WindowFlags.NoScrollbar | ui.WindowFlags.NoScrollWithMouse

function V.bagKind(item)
  return item and bagKinds[item.bagType]
end

function V.active(preference)
  return S.get("enabled") and S.get(preference) and (not S.actions or S.actions())
end

local function savedLayout(key)
  local layout = layouts[key]
  if not layout then
    local setting = "stow.layout." .. key
    local x, y, w, h = (ui.GetSetting(setting) or ""):match("^(-?%d+),(-?%d+),(%d+),(%d+)$")
    layout = {setting = setting, x = tonumber(x), y = tonumber(y), w = tonumber(w), h = tonumber(h)}
    layouts[key] = layout
  end
  return layout
end

local function saveLayout(layout, x, y, w, h, scale)
  x, y, w, h = math.floor(x), math.floor(y), math.floor(w / scale), math.floor(h / scale)
  if layout.x == x and layout.y == y and layout.w == w and layout.h == h then return end
  layout.x, layout.y, layout.w, layout.h = x, y, w, h
  ui.SetSetting(layout.setting, string.format("%d,%d,%d,%d", x, y, w, h))
end

function V.window(screen, title, key, defaultW, defaultH, body, onClose)
  local shown, stockX, stockY = API.windows.Replace(screen, true)
  if not shown then return end
  local io = ui.GetIO()
  local scale = io.uiScale or 1
  local layout = savedLayout(key)
  local w = math.min(io.width, (layout.w or defaultW) * scale)
  local h = math.min(io.height, (layout.h or defaultH) * scale)
  local x = math.max(0, math.min(layout.x or stockX or 100, io.width - w))
  local y = math.max(0, math.min(layout.y or stockY or 100, io.height - h))
  ui.SetNextWindowPos(x, y, ui.Cond.Appearing)
  ui.SetNextWindowSize(w, h, ui.Cond.Appearing)
  local flags = ui.WindowFlags.NoSavedSettings | ui.WindowFlags.NoCollapse
  if S.get("windowLocked") then flags = flags | ui.WindowFlags.NoMove | ui.WindowFlags.NoResize end
  style.Push()
  ui.PushStyleVar(ui.StyleVar.WindowPadding, 12 * scale, 9 * scale)
  local visible, open = ui.Begin(title, true, flags)
  ui.PopStyleVar()
  local wx, wy = ui.GetWindowPos()
  local ww, wh = ui.GetWindowSize()
  saveLayout(layout, wx, wy, ww, wh, scale)
  API.windows.Placed(screen, wx, wy, ww, wh, true)
  if escape.Frame(screen) then open = false end
  T.ResetRightClick()
  if visible then body(scale, wy, wy + wh) end
  ui.End()
  style.Pop()
  if not open then
    if onClose then onClose() else API.windows.Show(screen, false) end
  end
end

function V.actions(scope, bagWindow)
  local done, total, mode = API.inventory.ItemJob()
  if done and total then
    if ui.Button("Stop") then API.inventory.StopItemJob() end
    ui.SameLine()
    if not job or job.done ~= done or job.total ~= total or job.mode ~= mode then
      job = {done = done, total = total, mode = mode, text = string.format("%s %d / %d", mode or "Moving items", done, total)}
    end
    ui.TextDisabled(job.text)
    return
  end
  if ui.Button("Sort") then S.run(scope, "sort", bagWindow) end
  ui.SameLine()
  if ui.Button("Stack") then S.run(scope, "stack", bagWindow) end
  ui.SameLine()
  if ui.Button("Tidy") then S.run(scope, "tidy", bagWindow) end
end

local function itemMenu(cell, bagScope, pinned)
  local item = cell.item
  if item then
    ui.Text(item.name)
    ui.Separator()
    if ui.MenuItem("Keep", cell.kept == true) then S.setKept(cell, not cell.kept) end
    local junk = S.isJunk(item.id)
    if ui.MenuItem("Mark for sale", junk, item.sellable == true or junk) then S.setJunk(item.id, not junk) end
    if bagScope then
      local selected = pinned[bagScope] == cell.place
      if ui.MenuItem("Filter to this bag", selected) then pinned[bagScope] = not selected and cell.place or nil end
    end
    if ui.BeginMenu("Category") then
      local current = S.assignment(item.id)
      if ui.MenuItem("Automatic", current == nil) then S.assign(item.id, nil) end
      for _, category in ipairs(S.categories()) do
        if ui.MenuItem(category.label, current == category.id) then S.assign(item.id, category.id) end
      end
      ui.EndMenu()
    end
    if cell.sub == -1 and (item.bagSlots or 0) > 0 and cell.where ~= "shared"
        and S.bagFilters and ui.BeginMenu("Tidy into this bag") then
      local current = S.bagFilter(cell)
      if ui.MenuItem("No preference", not current or current == "") then S.setBagFilter(cell, nil) end
      for _, filter in ipairs(S.bagFilters()) do
        if ui.MenuItem(filter.label, current == filter.id) then S.setBagFilter(cell, filter.id) end
      end
      ui.EndMenu()
    end
  end
  if S.isLocked then
    local locked = S.isLocked(cell)
    if ui.MenuItem("Lock position for sorting", locked) then S.setLocked(cell, not locked) end
  end
end

local function cellLabel(cell)
  local place = cell.where == "shared" and "Shared bank" or (cell.where == "bank" and "Bank" or "Inventory")
  local slot = (cell.slot or 0) + (cell.where == "carried" and (1 - API.inventory.FirstBagSlot) or 1)
  if cell.sub and cell.sub >= 0 then
    return (cell.bag or (place .. " bag " .. slot)) .. ", slot " .. (cell.sub + 1)
  end
  local kind = V.bagKind(cell.item)
  return place .. " slot " .. slot .. (kind and (" · " .. kind.label) or "")
end

local function highlight(x, y, z, scale, color)
  ui.DrawRect(x, y, x + z, y + z, color[1], color[2], color[3], 0.84, 5 * scale, 1.5 * scale)
end

local function renderedCell(records, cell)
  local record = records[cell.place]
  if not record then
    record = {id = "##" .. cell.place, popup = "##itemActions" .. cell.place}
    if cell.where == "carried" then
      local slot, sub = cell.slot, cell.sub >= 0 and cell.sub or nil
      record.opts = {held = true, compare = function() return API.compare.Item(slot, sub) end}
    end
    record.click = function(button, outside)
      local active = record.cell
      if active.stale or (outside and button ~= "leftheld") then return false end
      if button == "rightup" then
        local io = ui.GetIO()
        if io.ctrl and io.alt then return false end
      end
      if button == "left" and active.empty and S.canPlace(active) == false then return false end
      return S.click(active, button)
    end
    records[cell.place] = record
  end
  if record.cell ~= cell then
    local bagKind = cell.sub < 0 and V.bagKind(cell.item)
    if not record.label or record.bag ~= cell.bag or record.bagKind ~= bagKind then
      record.label, record.bag, record.bagKind = cellLabel(cell), cell.bag, bagKind
    end
    record.cell = cell
  end
  return record
end

local function drawCell(cell, x, y, size, scale, view, selectedBag, bagScope, pinned)
  local record, item = renderedCell(view.cells, cell), cell.item
  local opts = not cell.stale and record.opts or nil
  slots.Slot(record.id, x, y, size, scale, item, nil, record.label, record.click, opts)
  local hovered = ui.IsItemHovered()
  local source = selectedBag and cell.sub >= 0 and cell.slot == selectedBag.slot and cell.where == selectedBag.where
  local searching = not bagScope and view.searching
  local color
  if cell.stale or (searching and cell.match == false and view.searchDim) then
    local shade = C.inset
    ui.DrawRectFilled(x, y, x + size, y + size, shade[1], shade[2], shade[3], 0.63, 5 * scale)
  elseif source or (bagScope and pinned[bagScope] == cell.place) or (searching and cell.match and item) then
    color = C.accent
  elseif hovered and cell.empty then
    local fits = S.canPlace(cell)
    color = (fits == true and C.good) or (fits == false and C.danger) or nil
  elseif cell.new then
    color = C.gold
  elseif item and view.qualityColors then
    color = (item.attuned and C.gold) or (item.lore and C.accent) or (item.magic and C.magic) or nil
  end
  if color then highlight(x, y, size, scale, color) end
  if item and S.isJunk(item.id) then
    ui.DrawCircleFilled(x + 6 * scale, y + 6 * scale, 2.5 * scale, C.danger[1], C.danger[2], C.danger[3], 1)
  elseif cell.kept then
    ui.DrawCircleFilled(x + 6 * scale, y + 6 * scale, 2.5 * scale, C.good[1], C.good[2], C.good[3], 1)
  end
  if S.isLocked and S.isLocked(cell) then
    ui.DrawRectFilled(x + size - 8 * scale, y + 4 * scale, x + size - 3 * scale, y + 9 * scale,
      C.faint[1], C.faint[2], C.faint[3], 0.9, 1 * scale)
  end
  local kind = bagScope and V.bagKind(item)
  if kind then
    local badgeW, badgeH = kind.width, kind.height
    local left, bottom = x + 2 * scale, y + size - 2 * scale
    ui.DrawRectFilled(left, bottom - badgeH - 2 * scale, left + badgeW + 4 * scale, bottom,
      C.inset[1], C.inset[2], C.inset[3], 0.96, 3 * scale)
    T.Text(left + 2 * scale, bottom - badgeH - scale, kind.badge, C.accent, T.font.tiny)
  end
  if not cell.stale then
    if hovered and (ui.IsMouseClicked(ui.Mouse.Middle) or (view.menuChord and ui.IsMouseClicked(ui.Mouse.Right))) then
      ui.OpenPopup(record.popup)
    end
    if ui.BeginPopup(record.popup) then
      itemMenu(cell, bagScope, pinned)
      ui.EndPopup()
    end
  end
  return hovered
end

local function newCard(id, label, count, cells, columns, scale)
  local setting = "stow.collapsed." .. id
  local labelWidth, labelHeight = T.TextSize(label, T.font.small)
  local countWidth, countHeight = 0, 0
  if count then countWidth, countHeight = T.TextSize(count, T.font.tiny) end
  local captionWidth = labelWidth + 29 * scale + (count and countWidth + 6 * scale or 0)
  return {label = label, count = count, cells = cells, tiles = #cells, heading = "##heading." .. id,
    columns = columns, captionWidth = captionWidth, closed = ui.GetSetting(setting) == "1", setting = setting,
    labelHeight = labelHeight, countWidth = countWidth, countHeight = countHeight}
end

local function collect(data, scope, state, scale, columns, freeCells, bag)
  local cards = {}
  local compress = S.get("compressEmpty")
  local query = state.query
  local showEmptyGroups = not bag and not S.get("hideEmptyGroups")
  for _, group in ipairs(data.groups) do
    local cells, total, matched = {}, 0, 0
    local isNewGroup = scope == "inventory" and group.id == "new"
    local hasTrackedItems = false
    for _, cell in ipairs(group.cells) do
      if not bag or (cell.sub >= 0 and cell.slot == bag.slot and cell.where == bag.where) then
        if cell.empty and not cell.stale then freeCells[#freeCells + 1] = cell end
        if not (compress and cell.empty and not cell.stale) then cells[#cells + 1] = cell end
        if cell.item then
          total = total + 1
          if cell.match then matched = matched + 1 end
          if isNewGroup and cell.new then hasTrackedItems = true end
        end
      end
    end
    local showEmptyHeader = group.id ~= "empty" and showEmptyGroups
    if #cells > 0 or showEmptyHeader then
      local label = group.label
      local kind = group.bag and V.bagKind(group.bag.item)
      if kind then label = label .. " · " .. kind.label end
      local count = query ~= "" and (matched .. " / " .. total) or nil
      local limit = data.mode == "combined" and columns or math.min(columns, 7)
      local card = newCard(scope .. "." .. group.id, label, count, cells, limit, scale)
      if hasTrackedItems then
        card.clearNew = true
        card.captionWidth = card.captionWidth + clearNewWidth * scale
      end
      cards[#cards + 1] = card
    end
  end
  return cards
end

local function pinnedBag(data, state, scope)
  local pin = state.pinned[scope]
  if not pin then return end
  if state.showBags then
    for _, bag in ipairs(data.bags) do
      if bag.place == pin then return bag end
    end
  end
  state.pinned[scope] = nil
end

local function sectionFor(data, scope, state, scale, columns)
  local bag = pinnedBag(data, state, scope)
  local freeCells = {}
  local cards = collect(data, scope, state, scale, columns, freeCells, bag)
  local capacity = data.capacity or 0
  local free = data.free or 0
  local tradeskillFree, tradeskillCapacity = data.tradeskillFree, data.tradeskillCapacity
  if bag then
    free, capacity = #freeCells, bag.item.bagSlots or 0
    tradeskillFree, tradeskillCapacity = bag.tradeskillFree or 0, bag.tradeskillCapacity or 0
  end
  return {scope = scope, data = data, cards = cards, pin = bag,
    target = {scope = scope, free = free, capacity = capacity, cells = freeCells, pin = state.pinned[scope],
      tradeskillFree = tradeskillFree, tradeskillCapacity = tradeskillCapacity}}
end

local function addFreeCard(section, state, showCompact, columns, scale)
  if not S.get("compressEmpty") then return end
  local target = section.target
  local expanded = state.expandedFree[section.scope] and #target.cells > 0
  if not (showCompact or expanded) then return end
  local card = newCard(section.scope .. ".empty", "Empty Slots", nil, expanded and target.cells or {}, columns, scale)
  card.freeTarget, card.expanded, card.closed = target, expanded, false
  if not expanded then card.tiles, card.target = 1, target end
  table.insert(section.cards, showCompact and 1 or (#section.cards + 1), card)
end

local function cardHeader(card, box, x, y, h, scale, accent, state)
  local closed = card.closed
  if card.freeTarget then closed = not card.expanded end
  local rightEdge = x + box.w
  local showClear = card.clearNew and box.w > clearNewWidth * scale
  local headingEnd = showClear and rightEdge - clearNewWidth * scale or rightEdge
  if T.Hit(card.heading, x, y, headingEnd, y + h, false) then
    if card.freeTarget then
      if #card.freeTarget.cells > 0 then
        state.expandedFree[card.freeTarget.scope] = closed
        closed = not closed
      end
    else
      closed = not closed
      ui.SetSetting(card.setting, closed and "1" or "0")
      state.layout = nil
    end
  end
  local hovered = ui.IsItemHovered()
  local c = hovered and accent or C.muted
  local middle = y + h / 2
  local cx, k = x + 9 * scale, 2.5 * scale
  if closed then
    ui.DrawLine(cx - k, middle - k, cx, middle, c[1], c[2], c[3], 1, 1.2 * scale)
    ui.DrawLine(cx, middle, cx - k, middle + k, c[1], c[2], c[3], 1, 1.2 * scale)
  else
    ui.DrawLine(cx - k, middle - k / 2, cx, middle + k / 2, c[1], c[2], c[3], 1, 1.2 * scale)
    ui.DrawLine(cx, middle + k / 2, cx + k, middle - k / 2, c[1], c[2], c[3], 1, 1.2 * scale)
  end
  local right = headingEnd - 7 * scale
  if card.count then
    T.Text(right, middle - card.countHeight / 2, card.count, C.faint, T.font.tiny, "right")
  end
  local left = x + 17 * scale
  T.Text(left, middle - card.labelHeight / 2, box.label, C.text, T.font.small)
  if hovered and box.label ~= card.label then ui.SetTooltip(card.label) end
  if showClear and T.Button("##stowCard.clearNew", headingEnd + 2 * scale, y + scale,
      rightEdge - 2 * scale, y + h - scale, scale, "×", clearNewOptions) then
    S.resetNew()
  end
  return not closed or card.target ~= nil
end

local function drawCards(section, packed, x, y, view, state, dock, selectedBag, clipTop, clipBottom)
  local metrics, scale = view.metrics, view.scale
  local accent = section.scope == "inventory" and C.accent or (view.bankTint or C.accent)
  local step = metrics.tile + metrics.tileGap
  for n, card in ipairs(section.cards) do
    local box = packed.boxes[n]
    local xx, yy = x + box.x, y + box.y
    if yy + box.h >= clipTop and yy <= clipBottom then
      ui.DrawRectFilled(xx, yy, xx + box.w, yy + box.h, C.window[1], C.window[2], C.window[3], 0.96, 4 * scale)
      ui.DrawRect(xx, yy, xx + box.w, yy + box.h, accent[1], accent[2], accent[3], 0.33, 4 * scale, 1)
      if cardHeader(card, box, xx, yy, metrics.header, scale, accent, state) and not card.closed then
        if card.target then
          Dock.drawTarget(dock, card.target, xx + metrics.pad, yy + metrics.header, metrics.tile, metrics.tile, true)
        else
          local gridY = yy + metrics.header
          local firstRow = math.max(0, math.ceil((clipTop - gridY - metrics.tile) / step))
          local lastRow = math.floor((clipBottom - gridY) / step)
          for i = firstRow * box.columns + 1, math.min(#card.cells, (lastRow + 1) * box.columns) do
            local dx = xx + metrics.pad + ((i - 1) % box.columns) * step
            local dy = gridY + ((i - 1) // box.columns) * step
            drawCell(card.cells[i], dx, dy, metrics.tile, scale, view, selectedBag)
          end
        end
      end
    end
  end
end

local function traySize(section, state, width, scale)
  local data, scope = section.data, section.scope
  if #data.bags == 0 or not state.showBags then return nil end
  local tile, slotGap, pad = 27 * scale, 3 * scale, 4 * scale
  local columns = math.min(#data.bags, math.max(1, math.floor((width - 2 * pad + slotGap) / (tile + slotGap))))
  local rows = math.ceil(#data.bags / columns)
  local trayWidth = columns * (tile + slotGap) - slotGap + 2 * pad
  local pin = section.pin
  local height = rows * (tile + slotGap) - slotGap + 2 * pad + (pin and 22 * scale or 0)
  return {data = data, scope = scope, columns = columns, tile = tile, slotGap = slotGap, pad = pad,
    width = trayWidth, height = height, clearButton = "##clearBag." .. scope,
    pinText = pin and T.Fit(pin.item.name, math.max(1, trayWidth - 30 * scale), T.font.tiny)}
end

local function drawTray(tray, state, x, y, view, clipTop, clipBottom)
  local scale = view.scale
  local step = tray.tile + tray.slotGap
  local pick
  ui.DrawRectFilled(x, y, x + tray.width, y + tray.height, C.window[1], C.window[2], C.window[3], 0.96, 4 * scale)
  ui.DrawRect(x, y, x + tray.width, y + tray.height, C.frameBorder[1], C.frameBorder[2], C.frameBorder[3],
    0.6, 4 * scale, 1)
  local gridY = y + tray.pad
  local firstRow = math.max(0, math.ceil((clipTop - gridY - tray.tile) / step))
  local lastRow = math.floor((clipBottom - gridY) / step)
  for n = firstRow * tray.columns + 1, math.min(#tray.data.bags, (lastRow + 1) * tray.columns) do
    local bag = tray.data.bags[n]
    local bx = x + tray.pad + ((n - 1) % tray.columns) * step
    local by = gridY + ((n - 1) // tray.columns) * step
    if drawCell(bag, bx, by, tray.tile, scale, view, nil, tray.scope, state.pinned) then pick = bag end
  end
  local by = y + tray.height - 22 * scale
  if tray.pinText and by + 22 * scale >= clipTop and by <= clipBottom then
    if T.Button(tray.clearButton, x + 4 * scale, by, x + 22 * scale, by + 17 * scale, scale, "×") then
      state.pinned[tray.scope] = nil
    end
    if ui.IsItemHovered() then ui.SetTooltip("Clear bag filter") end
    T.Text(x + 26 * scale, by + 2 * scale, tray.pinText, C.faint, T.font.tiny)
  end
  return pick
end

local function makeBody(view, state, cap, note)
  local metrics, scale = view.metrics, view.scale
  local plan = {width = 0, height = 0, blocks = {}}
  local function add(height, width, block)
    if height <= 0 then return end
    block.y = plan.height > 0 and plan.height + metrics.gap or 0
    block.height = height
    plan.width = math.max(plan.width, width)
    plan.height = block.y + height
    plan.blocks[#plan.blocks + 1] = block
  end
  local function line(text, color, font, tooltip)
    local tw, th = T.TextSize(text, font)
    add(th + 2 * scale, math.min(cap, tw + 4 * scale),
      {text = T.Fit(text, math.max(1, cap - 4 * scale), font), color = color, font = font,
        tooltip = tooltip and text, textWidth = math.min(cap, tw), textHeight = th})
  end
  for _, section in ipairs(view.sections) do
    local tray = traySize(section, state, cap, scale)
    local packed = Cards.pack(section.cards, cap, metrics)
    for i, box in ipairs(packed.boxes) do
      local card = section.cards[i]
      local avail = box.w - 24 * scale
      if card.clearNew and box.w > clearNewWidth * scale then avail = avail - clearNewWidth * scale end
      if card.count then avail = avail - card.countWidth - 6 * scale end
      box.label = T.Fit(card.label, math.max(1, avail), T.font.small)
    end
    if section.scope == "bank" then line("Personal Bank", C.text, T.font.small) end
    if section.scope == "shared" then line("Shared Bank", C.text, T.font.small) end
    if tray then add(tray.height, tray.width, {tray = tray}) end
    add(packed.height, packed.width, {section = section, packed = packed})
  end
  if plan.height == 0 then
    line(view.searching and "No matching items" or "No items", C.muted, T.font.small)
  end
  if note then line(note, C.muted, T.font.tiny, true) end
  return plan
end

local function drawBody(plan, width, view, state, dock)
  local x, y = ui.GetCursorScreenPos()
  local _, top = ui.GetWindowPos()
  local _, windowHeight = ui.GetWindowSize()
  local bottom = top + windowHeight
  local hoveredBag, hoveredScope
  for _, block in ipairs(plan.blocks) do
    local by = y + block.y
    if by + block.height >= top and by <= bottom then
      if block.tray then
        hoveredBag = drawTray(block.tray, state, x, by, view, top, bottom)
        hoveredScope = block.tray.scope
      elseif block.section then
        local selected = hoveredScope == block.section.scope and hoveredBag or nil
        drawCards(block.section, block.packed, x, by, view, state, dock, selected, top, bottom)
      else
        local scale = view.scale
        T.Text(x + 2 * scale, by + (block.tooltip and 0 or scale), block.text, block.color, block.font)
        if block.tooltip and ui.IsMouseHoveringRect(x, by, x + block.textWidth, by + block.textHeight) then
          ui.SetTooltip(block.tooltip)
        end
      end
    end
  end
  ui.SetCursorScreenPos(x, y)
  ui.Dummy(width, plan.height)
end

local function saveAnchor(state, key)
  ui.SetSetting(key, string.format("%d,%d,%d", state.anchorX, state.anchorY, state.dockUnits))
end

local function initializeAnchor(state, key, dock, view, cap, viewportW, viewportH, stockX, stockY)
  if state.anchorX ~= nil then return end
  local stored = ui.GetSetting(key) or ""
  local x, y, width = stored:match("^(-?%d+),(-?%d+),?(%d*)$")
  state.anchorX, state.anchorY, state.dockUnits = tonumber(x), tonumber(y), tonumber(width)
  if state.anchorX and state.dockUnits and state.dockUnits > 0 then return end

  -- Establish the toolbar from the folded body once. Opening empty slots later may widen their grid,
  -- but cannot move the toolbar or change the width used to lay out its controls.
  local scale = view.scale
  local folded = makeBody(view, state, cap, S.status())
  local initialW = math.min(viewportW, math.ceil(math.max(folded.width, math.min(dock.width, cap))))
  state.dockUnits = math.max(1, math.ceil(initialW / scale))
  if not state.anchorX then
    local suffix = key:sub(#"stow.compact.anchor." + 1)
    local previous = ui.GetSetting("stow.compact.pos." .. suffix) or ui.GetSetting("stow.layout." .. suffix)
    local oldX, oldY = (previous or ""):match("^(-?%d+),(-?%d+)")
    local inset = previous and math.min(8 * scale, viewportW / 8, viewportH / 8) or 0
    local oldDockH = math.ceil(Dock.height(dock, initialW))
    local oldH = math.min(viewportH - 2 * inset, math.ceil(folded.height + oldDockH + view.metrics.gap))
    state.anchorX, state.anchorY = Cards.migrate(tonumber(oldX) or stockX or 100,
      tonumber(oldY) or stockY or 100, initialW, oldH, oldDockH, viewportW, viewportH, inset)
    state.anchorX, state.anchorY = math.floor(state.anchorX), math.floor(state.anchorY)
  end
  saveAnchor(state, key)
end

local badgeScale, badgeTextFloor
local function viewLayout(state, scope, scale, viewportW, textFloor)
  local data = S.view(scope, nil, state.query)
  local shared = scope == "bank" and S.view("shared", nil, state.query)
  local view = state.layout
  if view and view.data == data and view.shared == shared and view.scale == scale and view.viewportW == viewportW
      and view.textFloor == textFloor
      and view.query == state.query and view.showBags == state.showBags and view.pin == state.pinned[scope]
      and view.sharedPin == state.pinned.shared and view.expanded == state.expandedFree[scope]
      and view.sharedExpanded == state.expandedFree.shared then return view end

  local columns = S.get("columns")
  local metrics = {pad = 4 * scale, gap = 5 * scale,
    tile = math.max(1, math.min(S.get("size") * scale, viewportW - 8 * scale)),
    tileGap = 3 * scale, header = math.max(17 * scale, select(2, T.TextSize("Ag", T.font.small)) + 4 * scale)}
  if badgeScale ~= scale or badgeTextFloor ~= textFloor then
    badgeScale, badgeTextFloor = scale, textFloor
    for _, kind in pairs(bagKinds) do kind.width, kind.height = T.TextSize(kind.badge, T.font.tiny) end
  end
  local main = sectionFor(data, scope, state, scale, columns)
  local sections, targets = {main}, {main.target}
  if shared then
    sections[2] = sectionFor(shared, "shared", state, scale, columns)
    targets[2] = sections[2].target
  end
  view = {data = data, shared = shared, scale = scale, viewportW = viewportW, textFloor = textFloor, query = state.query,
    showBags = state.showBags, pin = state.pinned[scope], sharedPin = state.pinned.shared,
    expanded = state.expandedFree[scope], sharedExpanded = state.expandedFree.shared,
    searching = state.query ~= "", searchDim = S.get("searchDim"), qualityColors = S.get("qualityColors"),
    bankTint = bankTints[S.get("bankTheme")], columns = columns, metrics = metrics, sections = sections, targets = targets,
    cells = state.cells}
  state.layout = view
  return view
end

local function viewGeometry(view, state, dock, cap, viewportH)
  local scale, viewportW = view.scale, view.viewportW
  local dockW = math.min(viewportW, math.max(1, math.floor(state.dockUnits * scale + 0.5)))
  local dockH = math.ceil(Dock.height(dock, dockW))
  local growth = S.get("dockGrowth")
  local note = S.status()
  local geometry = view.geometry
  cap = math.max(cap, dockW)
  if geometry and geometry.cap == cap and geometry.dockW == dockW and geometry.dockH == dockH
      and geometry.viewportH == viewportH and geometry.growth == growth and geometry.note == note
      and geometry.anchorX == state.anchorX and geometry.anchorY == state.anchorY
      and geometry.searchOpen == state.searchOpen then return geometry end

  local anchor = Cards.anchor(state.anchorX, state.anchorY, dockW, dockH, viewportW, viewportH, growth)
  local gap = math.ceil(view.metrics.gap)
  local room = math.max(0, math.floor(anchor.room - gap))
  local searchH = state.searchOpen and math.ceil(24 * scale) or 0
  if searchH > room then searchH = 0 end
  local bodyRoom = room - searchH
  local body = makeBody(view, state, cap, note)
  local scroll = bodyRoom > 0 and body.height > bodyRoom
  local scrollBar = scroll and math.ceil(10 * scale) or 0
  if scroll then
    body = makeBody(view, state, math.max(1, cap - scrollBar), note)
  end
  local bodyH = math.min(bodyRoom, math.ceil(body.height))
  local bodyW = bodyH > 0 and math.min(viewportW, math.ceil(body.width + scrollBar)) or 0
  local contentH = bodyH + searchH
  local bounds = Cards.bounds(anchor, bodyW, contentH, contentH > 0 and gap or 0, viewportW)
  geometry = {cap = cap, dockW = dockW, dockH = dockH, viewportH = viewportH, growth = growth, note = note,
    anchorX = state.anchorX, anchorY = state.anchorY, searchOpen = state.searchOpen, anchor = anchor,
    searchH = searchH, body = body, bodyH = bodyH, bodyW = bodyW, scrollBar = scrollBar, bounds = bounds}
  view.geometry = geometry
  return geometry
end

function V.closeCompact(key, screen)
  local state = compactStates[key]
  if state and (not screen or state.screen == screen) then
    state.open, state.layout, state.cells, state.dock = false, nil, nil, nil
  end
end

function V.compact(screen, title, key, scope, opts, onClose)
  local shown, stockX, stockY = API.windows.Replace(screen)
  if not shown then return V.closeCompact(key, screen) end
  local state = compactStates[key]
  if not state then
    state = {pinned = {}, expandedFree = {}, query = "", title = title,
      positionKey = "stow.compact.anchor." .. key, windowName = title .. "###stow." .. key}
    compactStates[key] = state
  end
  if not state.open or state.screen ~= screen then
    state.open, state.screen = true, screen
    state.showBags = S.get("showBagBar")
    state.query, state.searchOpen, state.layout = "", false, nil
    state.cells = {}
    for scope in pairs(state.pinned) do state.pinned[scope] = nil end
  end
  state.closeRequested, state.dragging = false, false

  local io = ui.GetIO()
  local scale = io.uiScale or 1
  local viewportW, viewportH = math.max(1, math.floor(io.width)), math.max(1, math.floor(io.height))
  local textFloor = API.settings and API.settings.Option and API.settings.Option("min_text_size")
  local view = viewLayout(state, scope, scale, viewportW, textFloor)
  view.menuChord = io.ctrl and io.alt
  local dock = Dock.measure(screen, scope, opts, state, scale, view.targets, textFloor)
  local metrics = view.metrics
  local cap = math.min(viewportW, math.max(dock.width, view.columns * (metrics.tile + metrics.tileGap)))
  initializeAnchor(state, state.positionKey, dock, view, cap, viewportW, viewportH, stockX, stockY)
  if not view.withFreeCards then
    local showCompact = S.get("emptySlotsCard")
    for _, section in ipairs(view.sections) do addFreeCard(section, state, showCompact, view.columns, scale) end
    view.withFreeCards = true
  end
  local geometry = viewGeometry(view, state, dock, cap, viewportH)
  local anchor, bounds = geometry.anchor, geometry.bounds
  local searchH, bodyH, bodyW, scrollBar = geometry.searchH, geometry.bodyH, geometry.bodyW, geometry.scrollBar
  local dockW, body = geometry.dockW, geometry.body

  ui.SetNextWindowPos(bounds.x, bounds.y, ui.Cond.Always)
  ui.SetNextWindowSize(bounds.width, bounds.height, ui.Cond.Always)
  style.Push()
  ui.PushStyleVar(ui.StyleVar.WindowPadding, 0, 0)
  local visible = ui.Begin(state.windowName, nil, compactFlags)
  ui.PopStyleVar()
  API.windows.Placed(screen, bounds.x, bounds.y, bounds.width, bounds.height)
  local close = escape.Frame(screen)
  T.ResetRightClick()
  if visible then
    if searchH > 0 then
      local y = anchor.up and bounds.contentY + bodyH or bounds.contentY
      ui.SetCursorScreenPos(anchor.x, y)
      Dock.search(state, scale, dockW)
    end
    if bodyH > 0 then
      local y = anchor.up and bounds.contentY or bounds.contentY + searchH
      ui.SetCursorScreenPos(bounds.contentX, y)
      if scrollBar > 0 then
        ui.PushStyleVar(ui.StyleVar.ScrollbarSize, scrollBar)
        if ui.BeginChild("##stowGrid", bodyW, bodyH, false) then
          drawBody(body, math.max(1, bodyW - scrollBar), view, state, dock)
        end
        ui.EndChild()
        ui.PopStyleVar()
      else
        drawBody(body, math.max(1, bodyW), view, state, dock)
      end
    end
    ui.SetCursorScreenPos(anchor.x, anchor.y)
    Dock.draw(dock, dockW)
  end
  ui.End()
  style.Pop()
  local dx, dy = io.mouseDX or 0, io.mouseDY or 0
  if state.dragging and not S.get("windowLocked") and (dx ~= 0 or dy ~= 0) then
    local moved = Cards.anchor(anchor.x + dx, anchor.y + dy, dockW, geometry.dockH, viewportW, viewportH, geometry.growth)
    state.anchorX, state.anchorY = math.floor(moved.x), math.floor(moved.y)
    saveAnchor(state, state.positionKey)
  end
  if close or state.closeRequested then
    if onClose then onClose() else API.windows.Show(screen, false) end
    V.closeCompact(key, screen)
  end
end

return V
