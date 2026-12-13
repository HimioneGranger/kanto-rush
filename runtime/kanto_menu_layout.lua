-- Shared menu graphics at the native 240 x 160 resolution.
local Font = require("src.ui.game3.frlg_font")
local Audio = require("src.core.game3.audio")
local SE = require("src.core.game3.se_ids")
local Pokemon = require("src.core.game3.pokemon")
local g = love.graphics
local M = {}

local ink = {.03, .05, .15}
local navy = {.07, .13, .30}
local blue = {.11, .22, .48}
local cyan = {.39, .94, 1}
local gold = {1, .83, .23}
local white = {1, 1, 1}
local red = {.95, .17, .23}
M.ink, M.navy, M.blue, M.cyan, M.gold, M.white, M.red = ink, navy, blue, cyan, gold, white, red
local function round(x) return math.floor(x + .5) end

function M.sound(kind, index)
  -- The trailer uses the same short FireRed chime transposed for each step.
  local pitch, volume = 1, .74
  if kind == "move" then
    pitch, volume = 1.02 + ((index or 1) - 1) % 4 * .075, .38
  elseif kind == "change" then
    pitch = 1 + ((index or 1) - 1) % 4 * .095
  elseif kind == "back" then
    pitch, volume = .84, .52
  end
  Audio.playSe(SE.SE_SELECT, {volume = volume, pitch = pitch})
end

function M.cry(dex)
  -- Keep a species confirmation close to the volume of the menu chime.
  Audio.playCry(Pokemon.speciesFromNational(dex), {volume = 44, noDuck = true})
end

local function rect(x, y, w, h, color)
  g.setColor(color)
  g.rectangle("fill", x, y, w, h)
end
M.rect = rect

function M.slash(x, y, w, h, color, rise, tilt)
  rise, tilt = rise or 0, tilt or math.floor(h / 3)
  g.setColor(color)
  g.polygon("fill", x + tilt,y, x+w+tilt,y-rise, x+w,y+h-rise, x,y+h)
end

-- Align by visible center. Shrink only exceptionally long save or move text.
function M.text(label, x, y, color, align, normal, limit)
  local opts = {small = not normal, colors = {fg = color or white, shadow = ink}, maxWidth = 512}
  local width = Font.measure(label, opts)
  local scale = limit and math.min(1, limit / math.max(1, width)) or 1
  if align == "right" then x = x - width * scale
  elseif align == "center" then x = x - width * scale / 2 end
  g.push()
  g.translate(round(x), round(y) - (normal and 8 or 7))
  g.scale(scale, 1)
  Font.draw(label, 0, 0, opts)
  g.pop()
end

local sheet, thumbs
local tiles, portraits = {}, {}
local function atlas(path)
  local image = g.newImage("mods/kanto_field/" .. path)
  image:setFilter("nearest", "nearest")
  return image
end

local function loadArt()
  if sheet then return end
  sheet = atlas("assets/menu.png")
  local function tile(name, x, y, w, h)
    tiles[name] = g.newQuad(x, y, w, h, sheet:getDimensions())
  end
  tile("blue", 0, 0, 240, 160)
  tile("red", 240, 0, 240, 160)
  for i, name in ipairs({"pokemon", "kanto", "rush", "randomizer", "continue"}) do
    tile(name, (i-1)%2*240, 160 + math.floor((i-1)/2)*64, 240, 64)
  end
  for i, name in ipairs({"smallKanto", "smallRush", "combat", "labEnd", "vs", "new"}) do
    tile(name, (i-1)%4*120, 352 + math.floor((i-1)/4)*32, 120, 32)
  end
end

function M.art(name, x, y, scale)
  loadArt()
  local quad = tiles[name]
  local _, _, w, h = quad:getViewport()
  g.setColor(white)
  g.draw(sheet, quad, round(x), round(y), 0, scale or 1, scale or 1, w/2, h/2)
end

function M.portrait(dex, x, y, flip)
  thumbs = thumbs or atlas("lab/species.png")
  local quad = portraits[dex]
  if not quad then
    quad = g.newQuad((dex-1)%18*24, math.floor((dex-1)/18)*24, 24, 24, thumbs:getDimensions())
    portraits[dex] = quad
  end
  g.setColor(ink)
  g.draw(thumbs, quad, round(x)+1, round(y)+2, 0, flip and -1 or 1, 1, 12, 12)
  g.setColor(white)
  g.draw(thumbs, quad, round(x), round(y), 0, flip and -1 or 1, 1, 12, 12)
end

function M.sprite(dex, x, y, scale, flip)
  local pic = Pokemon.frontPic(Pokemon.speciesFromNational(dex))
  if not pic then return M.portrait(dex, x, y, flip) end
  local sx = flip and -scale or scale
  g.setColor(ink)
  g.draw(pic.image, round(x)+1, round(y)+3, 0, sx, scale, 32, 32)
  g.setColor(white)
  g.draw(pic.image, round(x), round(y), 0, sx, scale, 32, 32)
end

function M.star(x, y, r, color)
  r = round(r)
  if r < 1 then return end
  x, y = round(x), round(y)
  rect(x-r, y, 2*r+1, 1, color or white)
  rect(x, y-r, 1, 2*r+1, color or white)
  if r >= 4 then rect(x-1, y-1, 3, 3, color or white) end
end

local cold = {{.14,.27,.62}, {.18,.39,.76}, {.12,.32,.74}}
local hot = {{.72,.12,.21}, {.96,.21,.17}, {1,.43,.21}}
local flecks = {gold, cyan, white, red}
function M.background(t, battle)
  M.art(battle and "red" or "blue", 120, 80)
  local colors = battle and hot or cold
  -- Closed-form paths leave the story and randomizer RNG untouched.
  for i = 1, 44 do
    local x = (i*79 + t*(.45 + i%7*.23))%344-80
    local y = (i*37)%184 - x*.1
    M.slash(round(x), round(y), 16+i%9*5, i%4 == 0 and 2 or 1, colors[1+i%3], 2+i%9*.5, 3)
  end
  for i = 1, 26 do
    local x = (i*53 + t*(.37+i%5*.17))%270-15
    local y = (i*39 - x*.23)%170-5
    if i%4 == 0 then M.star(x, y, 3*math.sin(i+t*.08), white)
    else M.slash(round(x), round(y), 1+i%5, 1, flecks[1+i%4], 1, 1) end
  end
end

function M.ball(x, y, r)
  g.setColor(ink)
  g.circle("fill", x, y, r)
  local k = r - math.max(1, round(r*.1))
  local n = math.max(1, round(r*.08))
  g.setColor(1, .27, .23)
  g.arc("fill", "pie", x, y, k, math.pi, math.pi*2)
  g.setColor(.73, .91, 1)
  g.arc("fill", "pie", x, y, k, 0, math.pi)
  rect(x-k, y-n, 2*k, 2*n, ink)
  g.circle("fill", x, y, r*.40)
  g.setColor(white)
  g.circle("fill", x, y, r*.22)
end

function M.panel(x, y, w, h)
  rect(x-2, y-2, w+4, h+5, ink)
  rect(x, y, w, h, cyan)
  rect(x+1, y+1, w-2, h-2, ink)
  rect(x+2, y+2, w-4, h-4, navy)
end

function M.highlight(x, y, w, h)
  M.slash(x, y, w-3, h, {.09,.38,.65}, 0, 3)
  M.slash(x, y, 3, h, gold, 0, 3)
end

function M.footer(...)
  local labels, widths = {...}, {}
  local used = 0
  for i, label in ipairs(labels) do
    local w = Font.measure(label, {small=true})
    widths[i] = i%2 == 1 and math.max(13, w+7) or w
    used = used + widths[i]
  end
  local count = #labels / 2
  local gap = math.floor((240 - used - count*4)/(count+1))
  local x = gap
  rect(0, 144, 240, 16, ink)
  rect(0, 144, 240, 1, cyan)
  for i = 1, #labels, 2 do
    M.slash(x, 147, widths[i]-2, 11, blue, 0, 2)
    M.text(labels[i], x+widths[i]/2, 152, gold, "center")
    x = x+widths[i]+4
    M.text(labels[i+1], x, 152)
    x = x+widths[i+1]+gap
  end
end

function M.fade(amount, light)
  if not amount or amount <= 0 then return end
  local v = light and 1 or 0
  g.setColor(v, v, v, amount)
  g.rectangle("fill", 0, 0, 240, 160)
  g.setColor(white)
end

return M
