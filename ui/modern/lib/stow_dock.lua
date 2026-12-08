local S = dofile("lib/stow_model.lua")
local O = dofile("lib/stow_options.lua")
local T = dofile("lib/theme.lua")
local TC = dofile("lib/trade_common.lua")
local icons = dofile("lib/menuicons.lua")
local API = hs.UI
local C = T.color
local D = {}
local noOptions = {}

local views = {
  {id = "grouped", name = "Category cards"}, {id = "combined", name = "Combined"},
  {id = "bags", name = "By physical bag"},
}

local targetNames = {
  inventory = {label = "Inventory", tradeLong = "Tradeskill ", tradeShort = "T "},
  bank = {label = "Personal bank", long = "Personal ", short = "P ",
    tradeLong = "Personal tradeskill ", tradeShort = "P T "},
  shared = {label = "Shared bank", long = "Shared ", short = "S ",
    tradeLong = "Shared tradeskill ", tradeShort = "S T "},
}
for scope, name in pairs(targetNames) do
  name.dockId, name.tileId = "##stowDock.empty." .. scope, "##stowSlot.empty." .. scope
  name.tradeId = "##stowDock.empty.tradeskill." .. scope
end

local function value(setting)
  if type(setting) == "function" then return setting() end
  return setting
end

local function newDock(screen, scope, opts, state, scale, targetCount, textFloor)
  local lineH = select(2, T.TextSize("Ag", T.font.small))
  local h = math.max(18 * scale, lineH + 4 * scale)
  local padding, gap = 3 * scale, 2 * scale
  local dock = {screen = screen, scope = scope, opts = opts, state = state, scale = scale,
    row = h, lineH = lineH, padding = padding, gap = gap, tokens = {}, targetCount = targetCount,
    jobState = {}, textFloor = textFloor}
  local tokens = dock.tokens
  local function addControl(id, width, right, label)
    tokens[#tokens + 1] = {id = id, button = "##stowDock." .. id, width = width, right = right, text = label}
  end
  local title = state.title or "Stow"
  addControl("move", T.TextSize(title, T.font.small) + 15 * scale, false, title)
  tokens[1].inset = 13 * scale
  local coinWindow = opts.coinWindow or screen
  dock.usePurse = scope == "inventory" and coinWindow == "InventoryWindow"
  local function addCoin(id, denomination, shared)
    tokens[#tokens + 1] = {id = id, button = "##stowCoin." .. id, window = coinWindow,
      denomination = denomination, shared = shared, inset = 11 * scale}
  end
  for i, id in ipairs(opts.coins or noOptions) do addCoin(id, i) end
  if opts.sharedCoin then addCoin(opts.sharedCoin, 1, true) end
  dock.lastCoin = #tokens
  if opts.changeButton then
    addControl("change", T.TextSize("Change", T.font.small) + 10 * scale, false, "Change")
    tokens[#tokens].inset = 10 * scale
  end
  addControl("search", h, true)
  addControl("altFinder", h, true)
  if scope == "inventory" then addControl("organize", h, true) end
  addControl("stack", h, true)
  addControl("bags", h, true)
  addControl("options", h, true)
  dock.firstTarget = #tokens + 1
  for _ = 1, targetCount do
    tokens[#tokens + 1] = {right = true, inset = 14 * scale}
  end
  addControl("close", h, true)
  return dock
end

local function setAmount(token, amount, short, long, padding)
  local text = short and short .. amount or amount
  local width = T.TextSize(text, T.font.small)
  token.amount, token.text, token.width = amount, text, width + padding
  token.expandedText = long and long .. amount
  token.expansion = long and T.TextSize(token.expandedText, T.font.small) - width
end

local function measureTarget(token, target, count, tradeskill)
  token.target = target
  if token.count == count and token.scope == target.scope and token.tradeskill == tradeskill then return false end
  local name = targetNames[target.scope]
  token.count, token.scope, token.tradeskill = count, target.scope, tradeskill
  local short, long = name.short, name.long
  if tradeskill then short, long = name.tradeShort, name.tradeLong end
  setAmount(token, T.Thousands(count), short, long, token.inset)
  return true
end

function D.measure(screen, scope, opts, state, scale, targets, textFloor)
  opts = opts or noOptions
  local targetCount = #targets
  for _, target in ipairs(targets) do
    if (target.tradeskillCapacity or 0) > 0 then targetCount = targetCount + 1 end
  end
  local dock = state.dock
  if not dock or dock.screen ~= screen or dock.scope ~= scope or dock.opts ~= opts or dock.scale ~= scale
    or dock.textFloor ~= textFloor or dock.tokens[1].text ~= (state.title or "Stow") or dock.targetCount ~= targetCount then
    dock = newDock(screen, scope, opts, state, scale, targetCount, textFloor)
    state.dock = dock
  end
  local dirty = not dock.width
  local loadedPurse, platinum, gold, silver, copper
  for index = 2, dock.lastCoin do
    local token = dock.tokens[index]
    local count
    if not dock.usePurse then count = tonumber((API.windows.Text(token.window, token.id))) end
    if count == nil and scope == "inventory" then
      if not loadedPurse then
        platinum, gold, silver, copper = API.character.Money()
        loadedPurse = true
      end
      local denomination = token.denomination
      if denomination == 1 then count = platinum
      elseif denomination == 2 then count = gold
      elseif denomination == 3 then count = silver
      elseif denomination == 4 then count = copper end
    end
    count = count or 0
    if count ~= token.count then
      token.count = count
      setAmount(token, T.Thousands(count), token.shared and "S ", token.shared and "Shared ", 13 * scale)
      dirty = true
    end
  end
  local index = dock.firstTarget
  for _, target in ipairs(targets) do
    local split = (target.tradeskillCapacity or 0) > 0
    local tradeskillFree = split and target.tradeskillFree or 0
    dirty = measureTarget(dock.tokens[index], target, target.free - tradeskillFree, false) or dirty
    index = index + 1
    if split then
      dirty = measureTarget(dock.tokens[index], target, tradeskillFree, true) or dirty
      index = index + 1
    end
  end
  if dirty then
    local width = dock.padding * 2 - dock.gap
    for _, token in ipairs(dock.tokens) do width = width + token.width + dock.gap end
    dock.width, dock.layoutWidth = width, nil
  end
  local done, total, kind = API.inventory.ItemJob()
  if done and total then
    local job = dock.jobState
    job.done, job.total, job.kind = done, total, kind
    dock.job = job
  else
    dock.job = nil
  end
  return dock
end

-- Pack compact labels first, then expand labels within each row's unused space.
-- The title and coins start at the left. Each row of tools ends at the right.
local function layoutRow(dock, first, last, limit, used, right, pad, y)
  local spare = limit - used
  for i = first, last do
    local token = dock.tokens[i]
    local extra = token.expansion
    if extra and extra <= spare and token.width <= limit then
      token.extra = extra
      spare = spare - extra
      if token.right then right = right + extra end
    else
      token.extra = nil
    end
  end
  local x, toolX = pad, pad + limit - right
  for i = first, last do
    local token = dock.tokens[i]
    local w = math.min(limit, token.width) + (token.extra or 0)
    token.x, token.y, token.w = token.right and toolX or x, y, w
    if token.inset then
      local text = token.extra and token.expandedText or token.text
      token.label = T.Fit(text, math.max(1, w - token.inset), T.font.small)
    end
    if token.right then toolX = toolX + w + dock.gap else x = x + w + dock.gap end
  end
end

function D.height(dock, width)
  if width == dock.layoutWidth then return dock.layoutHeight end
  local gap = dock.gap
  local pad = math.min(dock.padding, math.max(0, (width - 1) / 2))
  local limit = math.max(1, width - pad * 2)
  local y, first, used, right = dock.padding, 1, 0, 0
  for i, token in ipairs(dock.tokens) do
    local w = math.min(limit, token.width)
    if used > 0 and used + gap + w > limit then
      layoutRow(dock, first, i - 1, limit, used, right, pad, y)
      first, used, right = i, 0, 0
      y = y + dock.row + gap
    end
    used = used > 0 and used + gap + w or w
    if token.right then right = right > 0 and right + gap + w or w end
  end
  layoutRow(dock, first, #dock.tokens, limit, used, right, pad, y)
  dock.layoutWidth, dock.layoutHeight = width, y + dock.row + dock.padding
  return dock.layoutHeight
end

local function label(dock, x, y, text, color)
  T.Text(x, y + (dock.row - dock.lineH) / 2, text, color, T.font.small)
end

local function drawCoin(dock, token, x, y, w)
  local s, h = dock.scale, dock.row
  local click = ui.InvisibleButton(token.button, w, h)
  local hover = ui.IsItemHovered()
  local coin = TC.COIN[token.denomination]
  local accent = coin[3]
  if hover then ui.DrawRectFilled(x, y, x + w, y + h, accent[1], accent[2], accent[3], 0.18, 3 * s) end
  ui.DrawCircleFilled(x + 5 * s, y + h / 2, 3 * s, accent[1], accent[2], accent[3], 1)
  label(dock, x + 10 * s, y, token.label, token.count > 0 and C.text or C.muted)
  if hover then
    local hint = value(dock.opts.coinHint) or "Click to pick up or deposit coin (Shift: all)"
    local name = token.shared and "Shared platinum" or coin[2]
    ui.SetTooltip(name .. "  " .. token.amount .. "\n" .. hint)
  end
  if click and API.windows.ChildState(token.window, token.id) ~= false then
    API.windows.ClickChild(token.window, token.id, "left")
  end
end

local function stroke(x1, y1, x2, y2, color, s)
  ui.DrawLine(x1, y1, x2, y2, color[1], color[2], color[3], 1, math.max(1, 1.1 * s))
end

local function glyph(id, x, y, c, s)
  local d = 4 * s
  if id == "close" then
    stroke(x - d, y - d, x + d, y + d, c, s)
    stroke(x - d, y + d, x + d, y - d, c, s)
  elseif id == "stop" then
    ui.DrawRectFilled(x - d, y - d, x + d, y + d, c[1], c[2], c[3], 1, s)
  elseif id == "stack" then
    for offset = -2, 2, 4 do
      ui.DrawRect(x - d, y - 3 * s + offset * s, x + d, y + 3 * s + offset * s,
        c[1], c[2], c[3], 1, s, math.max(1, s))
    end
  elseif id == "organize" then
    for n = 0, 2 do
      stroke(x - 5 * s, y + (3 * n - 3) * s, x - n * s, y + (3 * n - 3) * s, c, s)
    end
    local right = x + 3 * s
    stroke(right, y - d, right, y + d, c, s)
    stroke(right - 2 * s, y + 2 * s, right, y + d, c, s)
    stroke(right, y + d, right + 2 * s, y + 2 * s, c, s)
  elseif id == "altFinder" then
    icons.Draw("Advanced Inventory", x, y, 11 * s, c)
  else
    icons.Draw(id == "search" and "Find" or id == "bags" and "Inventory" or "Options", x, y, 11 * s, c)
  end
end

local function availableSlots(cells, preview, preferTradeskill)
  local first, fallback, preferred, compatible, unknown
  compatible, unknown = 0, 0
  for _, cell in ipairs(cells) do
    local fit = S.canPlace(cell, true)
    if fit == true then
      compatible = compatible + 1
      if preferTradeskill and cell.tradeskillBag then preferred = preferred or cell
      else first = first or cell end
      if not preview and (not preferTradeskill or preferred and first) then break end
    elseif fit == nil then
      fallback, unknown = fallback or cell, unknown + 1
    end
  end
  return first or fallback, preferred, compatible, unknown
end

function D.drawTarget(dock, target, x, y, w, h, asTile, token)
  local state, s = dock.state, dock.scale
  local scope, cells = target.scope, target.cells
  local name = targetNames[scope]
  local tradeskill = token and token.tradeskill
  local divided = token and (target.tradeskillCapacity or 0) > 0
  ui.SetCursorScreenPos(x, y)
  local hit = ui.InvisibleButton(asTile and name.tileId or tradeskill and name.tradeId or name.dockId, w, h)
  local hover = ui.IsItemHovered()
  local held = (hover or hit) and API.inventory.Item(API.inventory.CursorSlot)
  local expands = S.get("compressEmpty") and #cells > 0
  local preferTradeskill = held and S.get("preferTradeskillBags")
  local destination, preferred, compatible, unknown
  if held then destination, preferred, compatible, unknown = availableSlots(cells, hover, preferTradeskill) end
  local stacks, preferredStacks
  if held and scope == "inventory" then
    if hit then stacks, preferredStacks = S.stackTargets(held, target.pin, preferTradeskill)
    elseif hover then stacks = S.hasStackTarget(held, target.pin) end
  end
  local scopeColor = tradeskill and C.gold or (scope == "shared" and C.platinum or C.accent)
  local color = held and ((stacks or preferredStacks or destination or preferred) and C.good or C.danger) or scopeColor
  if asTile or hover or (expands and state.expandedFree[scope]) then
    local alpha = (hover or state.expandedFree[scope]) and 0.16 or 0.09
    ui.DrawRectFilled(x, y, x + w, y + h, color[1], color[2], color[3], alpha, 3 * s)
  end
  local amount = token and token.amount
  if not amount then
    if target.formattedFree ~= target.free then
      target.formattedFree, target.freeText = target.free, T.Thousands(target.free)
      target.labelWidth = nil
    end
    amount = target.freeText
  end
  if asTile then
    ui.DrawRect(x, y, x + w, y + h, color[1], color[2], color[3], 0.55, 3 * s, 1)
    local width = math.max(1, w - 4 * s)
    if target.labelScale ~= s or target.labelWidth ~= width then
      target.labelScale, target.labelWidth, target.freeLabel = s, width, T.Fit(amount, width, T.font.small)
    end
    T.Text(x + w / 2, y + (h - dock.lineH) / 2, target.freeLabel, color, T.font.small, "center")
  else
    local mid = y + h / 2
    local marker = divided and scopeColor or color
    if tradeskill then
      ui.DrawRectFilled(x + 3 * s, mid - 3 * s, x + 9 * s, mid + 3 * s, marker[1], marker[2], marker[3], 1, s)
    else
      ui.DrawRect(x + 3 * s, mid - 3 * s, x + 9 * s, mid + 3 * s, marker[1], marker[2], marker[3], 0.9, s, 1)
    end
    local text = token and token.label
    if not text then
      local avail = math.max(1, w - 14 * s)
      local extended = name.long and name.long .. amount
      text = extended and T.TextSize(extended, T.font.small) <= avail and extended or (name.short or "") .. amount
      text = T.Fit(text, avail, T.font.small)
    end
    label(dock, x + 12 * s, y, text, marker)
  end
  if hover then
    local totalFree = divided and T.Thousands(target.free) or amount
    local message = string.format("%s\n%s / %s slots free", name.label, totalFree, T.Thousands(target.capacity))
    if divided then
      local tradeFree, tradeCapacity = target.tradeskillFree, target.tradeskillCapacity
      message = message .. string.format("\nRegular slots  %s / %s free\nTradeskill slots  %s / %s free",
        T.Thousands(target.free - tradeFree), T.Thousands(target.capacity - tradeCapacity),
        T.Thousands(tradeFree), T.Thousands(tradeCapacity))
    end
    if held then
      if API.inventory.CanPlace then
        if unknown > 0 then
          message = message .. string.format("\n%d compatible · %d unchecked", compatible, unknown)
        else
          message = message .. "\n" .. compatible .. " compatible slots"
        end
      end
      if preferred or preferredStacks then
        message = message .. "\nClick to stow in a tradeskill bag"
      elseif stacks then
        message = message .. "\nClick to fill matching stacks"
      elseif destination then
        message = message .. "\nClick to place the held item"
      end
    end
    if expands then message = message .. "\nRight-click to show or hide individual slots" end
    ui.SetTooltip(message)
    if expands and ui.IsMouseClicked(ui.Mouse.Right) then
      T.TakeRightClick()
      state.expandedFree[scope] = not state.expandedFree[scope]
      return
    end
  end
  if hit then
    if held then
      if preferredStacks then held = S.mergeHeld(preferredStacks, held) end
      if held and preferred and S.canPlace(preferred) == true and S.click(preferred, "left") then return end
      if held and stacks then held = S.mergeHeld(stacks, held) end
      if held and destination and S.canPlace(destination) ~= false then S.click(destination, "left") end
    elseif expands then
      state.expandedFree[scope] = not state.expandedFree[scope]
    end
  end
end

local function drawControl(dock, token, x, y, w)
  local id, state, h, s = token.id, dock.state, dock.row, dock.scale
  local click = ui.InvisibleButton(token.button, w, h)
  local hover = ui.IsItemHovered()
  local active = (id == "search" and state.searchOpen) or (id == "bags" and state.showBags) or (id == "stack" and dock.job)
  local busy = id == "organize" and dock.job
  local disabled = id == "change" and API.windows.ChildState(dock.screen, dock.opts.changeButton) ~= true
  local color = busy and C.faint or ((active or hover) and C.accent or C.muted)
  if active or (hover and not disabled) then
    ui.DrawRectFilled(x, y, x + w, y + h, color[1], color[2], color[3], 0.15, 3 * s)
  end
  local tip
  if id == "move" then
    ui.DrawRectFilled(x + 3 * s, y + h / 2 - 2 * s, x + 7 * s, y + h / 2 + 2 * s,
      C.accent[1], C.accent[2], C.accent[3], 1, s)
    label(dock, x + 11 * s, y, token.label, C.text)
    if hover then
      local caption = value(dock.opts.caption)
      tip = S.get("windowLocked") and "Window position locked" or "Drag to move"
      if caption and caption ~= "" then tip = caption .. "\n" .. tip end
    end
    state.dragging = not S.get("windowLocked") and ui.IsItemActive() and ui.IsMouseDragging(ui.Mouse.Left, 0)
  elseif id == "change" then
    label(dock, x + 5 * s, y, token.label, disabled and C.faint or C.text)
    tip = "Convert carried and personal bank coin to the highest denominations"
    if click and not disabled then API.windows.ClickChild(dock.screen, dock.opts.changeButton, "left") end
  else
    glyph(id == "stack" and dock.job and "stop" or id, x + w / 2, y + h / 2, color, s)
    if id == "search" then
      tip = "Find items"
      if click then
        state.searchOpen = not state.searchOpen
        state.focusSearch = state.searchOpen
        if not state.searchOpen then state.query = "" end
      end
    elseif id == "altFinder" then
      tip = "Alt Finder · Search bags and personal banks"
      if click then dofile("lib/stow_alt_finder.lua").open(state.query ~= "" and state.query or nil) end
    elseif id == "organize" then
      tip = busy and "Finish the current item job to sort inventory and clear New Items"
        or "Sort inventory and clear New Items"
      if click then S.organize() end
    elseif id == "stack" then
      if dock.job then
        if hover then tip = string.format("Stop %s (%d / %d)", dock.job.kind or "item job", dock.job.done, dock.job.total) end
      else
        tip = dock.scope == "bank" and "Restack matching items in the personal bank" or "Restack matching items"
      end
      if click then
        if dock.job then API.inventory.StopItemJob() else S.run(dock.scope, "stack") end
      end
    elseif id == "bags" then
      tip = state.showBags and "Hide physical bags" or "Show physical bags"
      if click then state.showBags = not state.showBags end
    elseif id == "options" then
      tip = "View and item options"
      if click then ui.OpenPopup("##stowDock.optionsMenu") end
    elseif id == "close" then
      if hover then tip = "Close " .. (state.title or "Stow") end
      if click then state.closeRequested = true end
    end
  end
  if hover and tip then ui.SetTooltip(tip) end
end

local function interactionMenu(dock)
  if ui.BeginPopup("##stowDock.optionsMenu") then
    local modeKey = dock.scope .. "Mode"
    if ui.BeginMenu("Layout") then
      for _, mode in ipairs(views) do
        if ui.MenuItem(mode.name, S.get(modeKey) == mode.id) then
          if dock.scope == "bank" and mode.id == "grouped" then S.set("bankFiltering", true) end
          S.set(modeKey, mode.id)
        end
      end
      ui.EndMenu()
    end
    if ui.MenuItem("Sort items", false, not dock.job) then S.run(dock.scope, "sort") end
    if ui.MenuItem("Tidy into filtered bags", false, not dock.job) then S.run(dock.scope, "tidy") end
    if dock.scope == "inventory" and API.windows.Shown("MerchantWnd") and ui.MenuItem("Sell marked items", false, not dock.job) then
      S.sell()
    end
    ui.Separator()
    for _, action in ipairs(dock.opts.extraActions or noOptions) do
      if (not action.available or action.available()) and ui.MenuItem(action.label) then action.run() end
    end
    if ui.MenuItem("Stow Settings") then O.open() end
    ui.EndPopup()
  end
end

function D.draw(dock, width)
  local x, y = ui.GetCursorScreenPos()
  local cx, cy = ui.GetCursorPos()
  local s, h = dock.scale, D.height(dock, width)
  ui.DrawRectFilled(x, y, x + width, y + h, C.panel[1], C.panel[2], C.panel[3], 0.97, 4 * s)
  ui.DrawRect(x, y, x + width, y + h, C.accent[1], C.accent[2], C.accent[3], 0.28, 4 * s, 1)
  dock.state.dragging = false
  for _, token in ipairs(dock.tokens) do
    local tx, ty, w = x + token.x, y + token.y, token.w
    if token.target then
      D.drawTarget(dock, token.target, tx, ty, w, dock.row, false, token)
    else
      ui.SetCursorScreenPos(tx, ty)
      if token.denomination then drawCoin(dock, token, tx, ty, w)
      else drawControl(dock, token, tx, ty, w) end
    end
  end
  ui.SetCursorPos(cx, cy)
  ui.Dummy(width, h)
  interactionMenu(dock)
end

function D.search(state, scale, width)
  if state.focusSearch then
    ui.SetKeyboardFocusHere()
    state.focusSearch = false
  end
  ui.SetNextItemWidth(math.max(1, width - 24 * scale))
  state.query = ui.InputTextWithHint("##stowSearch", "Find items", state.query or "", 256)
  if ui.IsItemHovered() then
    ui.SetTooltip('Find by name, type:armor, bag:backpack or is:new.\nUse quotes for phrases and - to exclude a term.')
  end
  ui.SameLine(0, 3 * scale)
  if ui.Button("×##stowClear", 20 * scale) then state.query = "" end
  if ui.IsItemHovered() then ui.SetTooltip("Clear search") end
end

return D
