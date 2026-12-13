local UI = require("kanto_menu_layout")
local Menu = {}
local modes = {"off", "three", "all"}
local labels = {"No", "Yes (3-stage)", "Yes (all)"}

function Menu.new()
  return {cursor = 1, skipIntro = false, mode = 1, shuffleWild = false, randomTrainers = false,
    changed = {}}
end

function Menu.update(menu, input, elapsed)
  local function pressed(key) return input:wasPressed(key) end
  local row = menu.cursor
  if pressed("b") then UI.sound("back"); return "back" end
  if pressed("up") then menu.cursor = math.max(1, row - 1)
  elseif pressed("down") then menu.cursor = math.min(5, row + 1)
  elseif pressed("left") or pressed("right") or pressed("a") then
    if row == 1 then menu.skipIntro = not menu.skipIntro
    elseif row == 2 then
      menu.mode = (menu.mode - 1 + (pressed("left") and -1 or 1)) % #modes + 1
    elseif row == 3 then menu.shuffleWild = not menu.shuffleWild
    elseif row == 4 then menu.randomTrainers = not menu.randomTrainers
    elseif pressed("a") then UI.sound("confirm"); return modes[menu.mode]
    else return end
    menu.changed[row] = elapsed * 60
    UI.sound("change", row == 2 and menu.mode or row)
  end
  if menu.cursor ~= row then UI.sound("move", menu.cursor) end
end

-- These are illustrations, never a preview or a roll of the player's actual teams.
local groups = {
  {{1,4,7}, {155,158,152}, {133,147,172}},
  {{16,19,13}, {163,231,172}},
  {{65,130,59}, {212,229,248}},
}
local prompts = {"Skip Intro?", "Randomize Starters?", "Shuffle wild encounters?", "Randomize trainer teams?", "Start Game"}
local function yes(value) return value and "Yes" or "No" end

function Menu.draw(menu, elapsed)
  love.graphics.push("all")
  local t = elapsed * 60
  UI.background(t)
  UI.art("randomizer", 120, 15)
  local selections = {menu.mode, menu.shuffleWild and 2 or 1, menu.randomTrainers and 2 or 1}
  for i, options in ipairs(groups) do
    local age = t - (menu.changed[i+1] or -100)
    for j, dex in ipairs(options[selections[i]]) do
      local y = 43 + math.sin(t*.077+i+j)
      if age < 18 then
        dex = 1 + (i*33 + j*91 + math.floor(age/4)*13)%251
        y = y - 5*math.sin(math.pi*age/18)
      end
      UI.portrait(dex, 120+(i-2)*79+(j-2)*23, y)
    end
    if i < 3 then UI.star(1+79*i, 43, 3, UI.gold) end
    if menu.cursor == i+1 then UI.slash(91+(i-2)*79, 56, 58, 2, UI.gold) end
  end
  UI.panel(8, 60, 224, 81)
  local values = {yes(menu.skipIntro), labels[menu.mode], yes(menu.shuffleWild), yes(menu.randomTrainers)}
  for i, prompt in ipairs(prompts) do
    local active = menu.cursor == i
    local y = 70 + (i-1)*15
    if active then UI.highlight(11, y-7, 218, 15) end
    if i == 5 then
      UI.text(prompt, 120, y, active and UI.gold or UI.cyan, "center", true)
    else
      UI.text(prompt, 19, y, active and UI.gold or UI.white)
      UI.text("< " .. values[i] .. " >", 222, y, active and UI.gold or UI.cyan, "right")
    end
  end
  UI.footer("A", "Choose", "Left/Right", "Change", "B", "Back")
  love.graphics.pop()
end

return Menu
