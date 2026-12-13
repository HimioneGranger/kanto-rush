local UI = require("kanto_menu_layout")
local g = love.graphics
local Title = {}
local trails = {UI.red, {1, .44, .15}, {1, .68, .13}}
local function slide(t, delay)
  return math.max(0, 1 - math.max(0, t-delay)/16)^3
end

local function speedLines(t)
  for i = 0, 7 do
    local y = 29+i*17+math.floor(2*math.sin(t*.031+i))
    UI.slash(-12, y, 270, i%3 == 0 and 5 or 2, trails[1+i%3], 24)
  end
end

local glints = {{47,48}, {187,86}, {96,108}, {179,42}, {58,97}, {141,15}}
function Title.splash(t, pressed, fade)
  g.push("all")
  UI.background(t)
  speedLines(t)
  UI.ball(120, 76, 53)
  local offset = 65*slide(t, 9)
  UI.art("pokemon", 120, 20-54*slide(t, 0))
  UI.art("kanto", 120-220*slide(t, 3), 59)
  UI.art("rush", 119+220*slide(t, 9), 95)
  UI.sprite(6, 30-offset, 128+math.sin(t*.067), .875, true)
  UI.sprite(9, 210+offset, 128+math.sin(t*.067+2), .875)
  for i, point in ipairs(glints) do
    UI.star(point[1], point[2], 7-math.abs(t%180-i*24)*.82)
  end
  local y = 136 + math.floor(33*slide(t, 19))
  UI.slash(68, y-9, 98, 18, UI.ink)
  for i=0,2 do
    UI.slash(63-i*4, y-3, 2, 6, UI.gold)
    UI.slash(173+i*4, y-3, 2, 6, UI.gold)
  end
  if not pressed or t%16 < 10 then
    UI.text("PRESS START", 120, y, t%80 < 56 and UI.white or UI.gold, "center", true)
  end
  UI.fade(fade / 16, pressed)
  g.pop()
end

local previews = {
  ["NEW GAME"] = {1, 4, 7},
  ["COMBAT LAB"] = {34, 135, 136},
  CONTINUE = {25, 133, 39},
  EXIT = {143},
}

function Title.main(state, items)
  g.push("all")
  local t = state.blink * 60
  local choice = items[state.menuIndex]
  UI.background(t, choice == "COMBAT LAB")
  for i = 1, 5 do
    UI.slash(-8, 29+i*17, 150, i%2==0 and 4 or 2, trails[1+i%3], 16)
  end
  UI.ball(60, 58, 36)
  UI.art("smallKanto", 60, 46)
  UI.art("smallRush", 59, 68)
  UI.star(15, 39, 5-math.abs(t%115-15))
  UI.star(104, 73, 5-math.abs(t%115-49))
  local team = previews[choice]
  local scale = choice == "COMBAT LAB" and .69 or .84
  if #team == 1 then
    UI.sprite(team[1], 60, 111, .8)
  else
    for i, dex in ipairs(team) do
      UI.sprite(dex, 60+35*(i-2), 110+math.sin(t*.075+i)*2, scale, i==1)
    end
  end
  for i, name in ipairs(items) do
    local selected = i == state.menuIndex
    local y = 71 + (i-(#items+1)/2)*30
    local x = 130 - math.floor((y-24)/7) - (selected and 6 or 0)
    UI.slash(x-2, y-13, 136, 27, UI.ink)
    UI.slash(x, y-11, 136, 22, selected and UI.gold or UI.blue)
    UI.slash(x+2, y-10, 136, 20, selected and UI.red or UI.navy)
    if selected then
      UI.slash(x+1, y+8, 136, 2, UI.gold)
      UI.ball(x+14, y, 7)
    end
    UI.text(name, x+26, y, selected and UI.white or {.77,.90,1}, nil, true)
  end
  UI.footer("A", "Choose", "B", "Back")
  UI.fade((state.fadeT or 0)/16, state.fadeColor == "white")
  g.pop()
end

return Title
