-- Standalone practice host for Kanto Rush by imp-tea. All saves are external.
local Battle, sim, library = require("battle"), require("sim"), require("demo")
local g, key = love.graphics, love.keyboard.isDown
local game, note, request, timer, usingPad
local blue, gold = {.36,.92,.94}, {1,.65,.29}
local function reset()
  game = Battle.new(sim, library, {repeatPrimary = true})
  note, request = nil, nil
end

function love.load()
  love.window.setTitle("Kanto Rush  /  Standalone practice")
  love.window.setMode(960, 660)
  g.setFont(g.newFont(17))
  reset()
end

function love.keypressed(k, _, repeatKey)
  if repeatKey then return end
  if k == "escape" then love.event.quit()
  elseif k == "r" then reset()
  elseif k == "b" then game:handoff()
  elseif k == "c" and not request then
    request = game:beginCapture()
    timer = .7
  end
end

local function axis(a, b)
  return (key(b) and 1 or 0) - (key(a) and 1 or 0)
end

local function controls()
  for _,pad in ipairs(love.joystick.getJoysticks()) do
    if pad:isGamepad() then
      local x,y = pad:getGamepadAxis("leftx"), pad:getGamepadAxis("lefty")
      local ax,ay = pad:getGamepadAxis("rightx"), pad:getGamepadAxis("righty")
      local p = game.player
      if x*x+y*y < .04 then x,y = 0,0 end
      if ax*ax+ay*ay < .04 then
        local d = sim.dirs[p.facing+1]
        ax,ay = d[1],d[2]
      end
      return {
        mx=x, my=y, aimx=p.x+ax*100, aimy=p.y+ay*100, dodge=pad:isGamepadDown("a"),
        moves={pad:getGamepadAxis("triggerright"),pad:isGamepadDown("rightshoulder"),
               pad:getGamepadAxis("triggerleft"),pad:isGamepadDown("leftshoulder")},
      }
    end
  end
end

function love.gamepadpressed(_, button)
  local k = ({x="c", b="b", start="r"})[button]
  if k then love.keypressed(k) end
end

function love.update(dt)
  local x,y = love.mouse.getPosition()
  local pad = controls()
  usingPad = pad ~= nil
  game:update(dt, pad or {
    mx = axis("a","d"), my = axis("w","s"), dodge = key("space"),
    aimx = x/3, aimy = y/3,
    moves = {key("1") or love.mouse.isDown(1), key("2"), key("3"), key("4")},
  })
  if request then
    timer = timer - dt
    if timer <= 0 then
      -- Example capture policy only. A real host supplies its own result.
      local success = request.hp <= request.maxHP / 3
      game:resolveCapture(request, success)
      request = nil
      if not success then note = "Weaken the rival to one-third HP before capture." end
    end
  end
end

local function piece(a, color)
  local x,y = a.x*3, a.y*3
  g.setColor(color)
  g.circle("fill",x,y,20)
  if a.dodge or a.attack then g.circle("line",x,y,25) end
  local dir = sim.dirs[a.facing+1]
  g.setColor(.07,.12,.18)
  g.circle("fill",x+dir[1]*11,y+dir[2]*11,5)
  local top = y < 47 and y+33 or y-40
  local left = math.max(5, math.min(871,x-42))
  g.rectangle("fill",left,top,84,7,3)
  g.setColor(color)
  g.rectangle("fill",left,top,84*a.hp/a.maxHP,7,3)
end

function love.draw()
  local w = game.world
  g.clear(.05,.09,.14)
  g.setColor(.09,.16,.21)
  for x=0,960,48 do g.line(x,0,x,570) end
  for y=0,570,48 do g.line(0,y,960,y) end
  piece(game.player, blue)
  piece(game.foe, gold)
  for _,shot in ipairs(w.projectiles) do
    g.setColor(shot.owner == 1 and blue or gold)
    g.circle("fill",shot.x*3,shot.y*3,12)
  end
  g.setColor(.9,.95,1)
  for i,id in ipairs(game.player.moves) do
    local cd = game.player.cooldowns[id] or 0
    local suffix = cd > 0 and ("  %.1fs"):format(cd) or ""
    local button = usingPad and ({"RT","RB","LT","LB"})[i] or i
    g.print(button.."   "..library.moves[id].name..suffix, 27+(i-1)*187,586)
  end
  local roll = game.player.dodgeCooldown
  g.print(roll>0 and ("Dodge  %.1fs"):format(roll) or "Dodge ready",778,586)
  local help = usingPad and "Left stick  Move      Right stick  Aim      A  Dodge      X  Capture      B  Hand off      Start  Restart"
    or "WASD  Move       Mouse  Aim       Space  Dodge       C  Capture       B  Hand off       R  Restart"
  g.printf(help,0,624,960,"center")
  local message = game.result and ("Result: "..game.result.reason.."    /    R to restart")
    or request and "Attempting capture..." or note
  if message then
    g.setColor(.05,.09,.14,.92)
    g.rectangle("fill",210,250,540,54,16)
    g.setColor(1,1,1)
    g.printf(message,210,267,540,"center")
  end
end
