-- Story title screen. A row is identified by its slot even when trainers share a name.
local SaveData = require("src.core.SaveData")
local MapIds = require("src.core.game3.map_ids")
local UI = require("kanto_menu_layout")
local Font = require("src.ui.game3.frlg_font")
local Roster = require("kanto_roster")
local Profiles = {}

function Profiles.refresh(state)
  local rows = {}
  for _, slot in ipairs(SaveData.listSlots("firered")) do
    slot.playable = slot.engine == "game3" and MapIds.isGame3Map(slot.map, "firered")
    if slot.occupied then rows[#rows + 1] = slot end
  end
  state.profiles = rows
  state.hasContinue = #rows > 0
end

function Profiles.open(state)
  local rows = state.profiles
  local index = 1
  local active = SaveData.activeSlot("firered")
  for i, row in ipairs(rows) do
    if row.id == active then index = i end
  end
  state.phase = "profiles"
  state.picker = { rows = rows, index = index, screen = "list", choice = 1 }
end

local function close(state)
  state.picker = nil
  state.phase = "menu"
end

function Profiles.update(state, input)
  local p = state.picker
  local rows = p.rows
  local row = rows[p.index]
  local function pressed(key) return input:wasPressed(key) end
  if p.error then
    if pressed("a") or pressed("b") then UI.sound("back"); p.error = nil end
    return
  end
  if pressed("b") then
    UI.sound("back")
    if p.screen == "list" then close(state)
    elseif p.screen == "migrate" then p.screen = "actions"
    elseif p.screen == "confirm" then p.screen, p.choice = "actions", 1
    else p.screen = "list" end
    return
  end
  if pressed("up") or pressed("down") then
    local field, limit = "choice", 2
    if p.screen == "migrate" then field, limit = "offset", #p.report.lines
    elseif p.screen == "list" then field, limit = "index", #rows end
    local step = pressed("up") and -1 or 1
    local nextRow = math.max(1, math.min(limit, p[field]+step))
    if p[field] ~= nextRow then UI.sound("move", nextRow) end
    p[field] = nextRow
    return
  end
  if not pressed("a") then return end
  UI.sound("confirm")
  if p.screen == "list" then
    p.screen, p.choice = "actions", 1
  elseif p.screen == "actions" and p.choice == 1 and not row.playable then
    p.screen = "list"
  elseif p.screen == "actions" and p.choice == 2 then
    p.screen, p.choice = "confirm", 1
  elseif p.screen == "confirm" then
    if p.choice == 1 then
      p.screen, p.choice = "actions", 1
    elseif SaveData.deleteSlot("firered", row.id) then
      Profiles.refresh(state)
      if not state.hasContinue then
        state.menuIndex = 1
        close(state)
      else
        p.rows = state.profiles
        p.index = math.min(p.index, #p.rows)
        p.screen = "list"
      end
    else
      p.error = "Could not delete this save."
    end
  elseif p.screen == "migrate" then
    local id=Roster.copy(row.id)
    if id then return "continue" end
    p.error="Could not create updated copy."
  elseif row.playable then
    local save=Roster.read(row.id)
    if not save then p.error="Could not read this save."; return end
    p.report=Roster.inspect(save)
    if p.report then p.screen,p.offset="migrate",1; return end
    if SaveData.setActiveSlot("firered",row.id) then return "continue" end
    p.error="Could not select this save."
  else
    p.error = "Could not select this save."
  end
end

local function label(row)
  local name = row.playable and Font.truncate(row.name or "Trainer", 7) or "Unavailable"
  return "Save " .. row.id:sub(5) .. "   " .. name
end

local function progress(row)
  if not row.playable then return "Could not read this trainer." end
  return ("Badges  %d       Time  %s"):format(row.meta.badges, row.meta.timeText)
end

local function list(p)
  UI.text(("%d / %d"):format(p.index, #p.rows), 231, 15, UI.gold, "right")
  local first = math.max(1, p.index - 2)
  for i = first, math.min(first+2, #p.rows) do
    local row, y = p.rows[i], 32 + 37*(i-first)
    UI.panel(10, y, 220, 32)
    if i == p.index then UI.highlight(13, y+2, 214, 28) end
    UI.ball(27, y+16, 8)
    UI.text(row.playable and Font.truncate(row.name or "Trainer", 7) or "Unavailable",
      43, y+9, i == p.index and UI.gold or UI.white, nil, true)
    UI.text("Save " .. row.id:sub(5), 218, y+9, UI.cyan, "right")
    if row.playable then
      UI.text("Badges  " .. row.meta.badges, 43, y+22)
      UI.text("Time  " .. row.meta.timeText, 218, y+22, UI.white, "right")
    else
      UI.text(progress(row), 43, y+22)
    end
  end
  UI.footer("A", "Choose trainer", "B", "Back")
end

local function actions(p)
  local confirm, row = p.screen == "confirm", p.rows[p.index]
  UI.panel(11, 32, 218, 106)
  UI.text(confirm and "Delete this profile?" or "Save profile", 120, 44, UI.gold, "center", true)
  UI.text(label(row), 120, 61, UI.white, "center")
  UI.text(progress(row), 120, 74, UI.cyan, "center")
  if confirm then UI.text("This erases your progress.", 120, 89, UI.gold, "center") end
  local first = confirm and "Cancel" or row.playable and "Load" or "Back"
  for i, name in ipairs({first, "Delete"}) do
    local y = 106 + (i-1)*18
    if p.choice == i then
      if i == 2 then UI.slash(56, y-8, 124, 16, UI.red)
      else UI.highlight(56, y-8, 128, 16) end
    end
    UI.text(name, 120, y, UI.white, "center", true)
  end
  UI.footer("A", "Confirm", "B", "Back")
end

function Profiles.draw(state)
  love.graphics.push("all")
  local p = state.picker
  UI.background(state.blink*60, p and p.screen == "confirm")
  UI.art(state.pendingNewGame and "new" or "continue", 120, 15)
  if state.pendingNewGame or p.error then
    UI.panel(10, 51, 220, 54)
    UI.text(state.pendingNewGame and "Could not create a save profile." or p.error, 120, 69, UI.gold, "center")
    UI.text(state.pendingNewGame and "Confirm to retry or go back." or "Confirm to return.", 120, 87, UI.white, "center")
    if state.pendingNewGame then UI.footer("A", "Retry", "B", "Back")
    else UI.footer("A", "Return") end
  elseif p.screen == "migrate" then
    UI.panel(10, 32, 220, 106)
    UI.text("Update a copy of this save?", 120, 45, UI.gold, "center", true)
    UI.text("Original trainer stays saved.", 120, 62, UI.cyan, "center")
    for i=p.offset,math.min(p.offset+3,#p.report.lines) do
      UI.text(p.report.lines[i], 25, 80+(i-p.offset)*14)
    end
    UI.footer("Up/Down", "Review", "A", "Copy", "B", "Back")
  elseif p.screen == "list" then list(p)
  else actions(p) end
  love.graphics.pop()
end

return Profiles
