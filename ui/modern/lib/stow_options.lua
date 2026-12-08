local existing = rawget(_G, "HailstoneStowOptions")
if existing then return existing end

local T = dofile("lib/theme.lua")
local Style = dofile("lib/style.lua")
local C = T.color
local O = {}
local TITLE = "Stow Settings###stow.settings"
local shown, focus = false, false

local views = {
  { "grouped", "Category cards" },
  { "combined", "Combined" },
  { "bags", "By physical bag" },
}

local sorts = {
  { "name", "Name" },
  { "type", "Item type" },
  { "value", "Vendor value" },
  { "id", "Item ID" },
  { "slot", "Physical slot" },
}

local bankThemes = {
  { "default", "Current UI" },
  { "slate", "Slate" },
  { "blue", "Blue" },
}

local growthDirections = {
  { "auto", "Auto" },
  { "up", "Up" },
  { "down", "Down" },
}

local newName, renameName, presetName = "", "", ""
local selectedCategory, renameCategory, renameLabel, selectedPreset

local function heading(text)
  local color = C.heading
  ui.PushStyleColor(ui.Col.Text, color[1], color[2], color[3], color[4])
  ui.SeparatorText(text)
  ui.PopStyleColor()
end

local function tip(text)
  if text and ui.IsItemHovered() then ui.SetTooltip(text) end
end

local function fieldWidth(scale)
  ui.SetNextItemWidth(math.min(180 * scale, ui.GetContentRegionAvail() * 0.44))
end

local function toggle(S, key, label, help)
  local value, changed = ui.Checkbox(label, S.get(key) == true)
  if changed then S.set(key, value) end
  tip(help)
end

local function slider(S, scale, key, label, minimum, maximum, format)
  fieldWidth(scale)
  local value, changed = ui.SliderInt(label, S.get(key), minimum, maximum, format)
  if changed then S.set(key, value) end
end

local function selectSetting(S, scale, key, label, choices)
  local active = S.get(key)
  local preview = choices[1][2]
  for _, choice in ipairs(choices) do
    if choice[1] == active then preview = choice[2] end
  end
  fieldWidth(scale)
  if ui.BeginCombo(label, preview) then
    for _, choice in ipairs(choices) do
      if ui.Selectable(choice[2], choice[1] == active) then S.set(key, choice[1]) end
    end
    ui.EndCombo()
  end
end

local function drawPresets(S, scale)
  local presets, current = S.presets(), nil
  for _, preset in ipairs(presets) do
    if preset.id == selectedPreset then current = preset end
  end
  fieldWidth(scale)
  if ui.BeginCombo("##stowPreset", current and current.label or "Choose a preset") then
    for _, preset in ipairs(presets) do
      ui.PushID(preset.id)
      if ui.Selectable(preset.label, preset == current) then
        current, selectedPreset = preset, preset.id
      end
      tip(preset.description)
      ui.PopID()
    end
    ui.EndCombo()
  end
  ui.SameLine()
  ui.BeginDisabled(not current)
  if ui.Button("Apply preset") then S.applyPreset(current.id) end
  ui.EndDisabled()
  if current and current.custom then
    if ui.GetContentRegionAvail() >= 365 * scale then ui.SameLine() end
    if ui.Button("Delete preset") and S.removePreset(current.id) then selectedPreset = nil end
  end

  fieldWidth(scale)
  local submitted
  presetName, submitted = ui.InputTextWithHint("##newpreset", "Preset name", presetName, 64,
                                              ui.InputTextFlags.EnterReturnsTrue)
  ui.SameLine()
  if (ui.Button("Save current layout") or submitted) and S.savePreset(presetName) then presetName = "" end
end

local function drawViews(S, scale)
  heading("Layout presets")
  drawPresets(S, scale)
  heading("Window replacements")
  toggle(S, "enabled", "Enable Stow")
  toggle(S, "replaceBank", "Use Stow for Bank")
  toggle(S, "replaceBags", "Use Stow for bag windows")
  heading("Bags and bank")
  selectSetting(S, scale, "inventoryMode", "Open All Bags layout", views)
  selectSetting(S, scale, "bankMode", "Bank layout", views)
  selectSetting(S, scale, "visualSort", "Inventory sort", sorts)
  selectSetting(S, scale, "bankSort", "Bank sort", sorts)
  toggle(S, "bankFiltering", "Group bank items by category")
end

local function drawAppearance(S, scale)
  heading("Card layout")
  slider(S, scale, "columns", "Columns", 4, 16)
  slider(S, scale, "size", "Item size", 24, 60, "%d px")
  selectSetting(S, scale, "bankTheme", "Bank color", bankThemes)
  selectSetting(S, scale, "dockGrowth", "Cards grow", growthDirections)
  tip("Auto chooses the side with more room when you place the dock.")
  toggle(S, "hideEmptyGroups", "Hide empty categories")
  toggle(S, "compressEmpty", "Combine empty slots")
  toggle(S, "emptySlotsCard", "Show Empty Slots cards",
         "With Combine empty slots on, show one drop tile first in Bags and each bank section.")
  heading("Window and items")
  toggle(S, "showBagBar", "Show bags when opening Stow")
  toggle(S, "windowLocked", "Lock window position")
  toggle(S, "qualityColors", "Color item borders", "Color item borders by EverQuest item flags.")
  toggle(S, "searchDim", "Dim items outside search results", "Turn this off to hide items that do not match.")
end

local function drawCategories(S, scale)
  heading("Category assignments")
  toggle(S, "customFirst", "Prioritize custom assignments",
         "Keep manually assigned items in their custom category when they are new.")

  heading("Manage categories")
  fieldWidth(scale)
  local submitted
  newName, submitted = ui.InputTextWithHint("##newcategory", "New category name", newName, 64,
                                           ui.InputTextFlags.EnterReturnsTrue)
  ui.SameLine()
  if ui.Button("Add category") or submitted then
    if S.addCategory(newName) then newName = "" end
  end

  local categories = S.categories()
  local index = 1
  for i, category in ipairs(categories) do
    if category.id == selectedCategory then index = i end
  end
  local current = categories[index]
  if not current then return end

  fieldWidth(scale)
  if ui.BeginCombo("Category", current.label) then
    for i, category in ipairs(categories) do
      ui.PushID(category.id)
      if ui.Selectable(category.label, i == index) then
        selectedCategory, index, current = category.id, i, category
      end
      ui.PopID()
    end
    ui.EndCombo()
  end

  local fixed = current.id == "other"
  ui.BeginDisabled(fixed)
  local enabled, changed = ui.Checkbox("Show category", current.enabled == true)
  if changed then S.setCategoryEnabled(current.id, enabled) end
  ui.EndDisabled()
  ui.BeginDisabled(fixed or index == 1)
  if ui.Button("Move up") then S.moveCategory(current.id, -1) end
  ui.EndDisabled()
  ui.SameLine()
  local nextCategory = categories[index + 1]
  ui.BeginDisabled(fixed or not nextCategory or nextCategory.id == "other")
  if ui.Button("Move down") then S.moveCategory(current.id, 1) end
  ui.EndDisabled()

  if current.custom then
    if renameCategory ~= current.id or renameLabel ~= current.label then
      renameCategory, renameLabel, renameName = current.id, current.label, current.label
    end
    fieldWidth(scale)
    renameName, submitted = ui.InputTextWithHint("##renamecategory", "Category name", renameName, 64,
                                                  ui.InputTextFlags.EnterReturnsTrue)
    ui.SameLine()
    if ui.Button("Rename") or submitted then S.renameCategory(current.id, renameName) end
    if ui.Button("Delete category") then
      if S.removeCategory(current.id) then selectedCategory, renameCategory = nil, nil end
    end
    tip("Delete this category and its item assignments.")
  else
    renameCategory = nil
  end
end

local function drawItemHandling(S)
  heading("Bag priority")
  toggle(S, "preferTradeskillBags", "Prefer tradeskill bags")
  ui.TextWrapped("Stow favors compatible tradeskill storage bags for materials during placement, Sort, and Tidy.")
  heading("New Items")
  toggle(S, "newItems", "Track new items")
  if ui.Button("Reset New Items") then S.resetNew() end
  tip("Use your current item counts as the baseline for New Items.")
  heading("Automation")
  toggle(S, "autoSell", "Sell marked junk at merchants",
         "Automatically sell carried items you marked as junk. Keep marks are honored.")
  toggle(S, "tidyAfterLoot", "Tidy bags after looting",
         "Move eligible carried items into the physical bags assigned to their categories.")
end

local pages = {
  {label = "Views", id = "views", draw = drawViews},
  {label = "Appearance", id = "appearance", draw = drawAppearance},
  {label = "Categories", id = "categories", draw = drawCategories},
  {label = "Item handling", id = "item-handling", draw = drawItemHandling},
}
local selected = pages[1]

local function navigation(scale)
  local width = ui.GetContentRegionAvail()
  if width < 530 * scale then
    ui.SetNextItemWidth(-1)
    if ui.BeginCombo("##stow-settings-navigation", selected.label) then
      for _, page in ipairs(pages) do
        if ui.Selectable(page.label, selected == page) then selected = page end
      end
      ui.EndCombo()
    end
    return
  end

  local inset = C.inset
  ui.PushStyleColor(ui.Col.ChildBg, inset[1], inset[2], inset[3], inset[4])
  if ui.BeginChild("##stow-settings-navigation", 145 * scale, 0, true) then
    for _, page in ipairs(pages) do
      if ui.Selectable(page.label, selected == page, 0, 0, 27 * scale) then selected = page end
    end
  end
  ui.EndChild()
  ui.PopStyleColor()
  ui.SameLine()
end

local function draw(S, scale)
  navigation(scale)
  if ui.BeginChild(selected.id, 0, 0, false) then
    selected.draw(S, scale)
    local status = S.status()
    if status and status ~= "" then
      ui.Separator()
      ui.TextWrapped(status)
    end
  end
  ui.EndChild()
end

function O.open()
  shown, focus = true, true
end

function O.close()
  shown, focus = false, false
end

function O.frame(S)
  if not shown then return end
  local io = ui.GetIO()
  local scale = io.uiScale or 1
  local maxWidth, maxHeight = math.max(1, io.width - 8 * scale), math.max(1, io.height - 8 * scale)
  ui.SetNextWindowSize(math.min(685 * scale, maxWidth), math.min(505 * scale, maxHeight), ui.Cond.FirstUseEver)
  if ui.SetNextWindowSizeConstraints then
    ui.SetNextWindowSizeConstraints(math.min(375 * scale, maxWidth), math.min(285 * scale, maxHeight), maxWidth, maxHeight)
  end
  if focus and ui.SetNextWindowFocus then ui.SetNextWindowFocus() end
  focus = false

  Style.Push()
  ui.PushStyleVar(ui.StyleVar.WindowPadding, 12 * scale, 12 * scale)
  ui.PushStyleVar(ui.StyleVar.ItemSpacing, 10 * scale, 5 * scale)
  ui.PushStyleVar(ui.StyleVar.FramePadding, 7 * scale, 4 * scale)
  local visible, open = ui.Begin(TITLE, true, ui.WindowFlags.NoCollapse)
  if visible then
    local border = C.frameBorder or C.border
    ui.PushStyleColor(ui.Col.Border, border[1], border[2], border[3], border[4])
    ui.PushStyleVar(ui.StyleVar.FrameBorderSize, 1)
    draw(S, scale)
    ui.PopStyleVar()
    ui.PopStyleColor()
  end
  ui.End()
  ui.PopStyleVar(3)
  Style.Pop()
  shown = open
end

HailstoneStowOptions = O
return O
