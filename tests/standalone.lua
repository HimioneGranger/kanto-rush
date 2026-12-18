-- Run from the repository root after python standalone/export.py.
package.path = "build/standalone/?.lua;" .. package.path
local Battle, sim, demo = require("battle"), require("sim"), require("demo")
local function idle() return {} end
local function advance(game, count, input)
  for i=1,count do game:update(1/120, input) end
end

-- Every move goes through the real kernel. A held edge fires only once.
for slot, damage in ipairs({14,24,18,36}) do
  local game = Battle.new(sim, demo, {opponent=idle})
  game.foe.x = 97
  local input = {moves={[slot]=true}, aimx=97, aimy=95}
  advance(game, 180, input)
  assert(game.foe.hp == 100-damage, slot)
  assert(game.world.nextAttack == 2)
end

local game = Battle.new(sim, demo, {opponent=idle})
game:update(1/240, {moves={true}})
assert(game.world.time == 0)
game:update(1/240, {})
assert(game.player.attack.key == "pulse")
assert(game.player.cooldowns.pulse > 0)
advance(game, 45)
game:update(.03, {moves={true}})
assert(game.world.nextAttack == 2, "cooldown")
local initial = game.player.x
advance(game, 120, {mx=1, dodge=true})
assert(game.player.x > initial and game.player.dodgeCooldown == 0, "dodge repeated")
assert(not game.player.dodge)
local x = game.player.x
game:update(2,{mx=1})
assert(game.player.x-x <= game.player.speed*.1+.00001, "unbounded catch-up")

local function simulate(rate)
  local g = Battle.new(sim,demo)
  for i=1,rate*3 do g:update(1/rate,{my=.5}) end
  return g
end
local slow, fast = simulate(30), simulate(144)
assert(slow.world.time == fast.world.time and slow.world.nextAttack == fast.world.nextAttack)
for id,a in ipairs(slow.world.actors) do
  local b = fast.world.actors[id]
  assert(a.hp == b.hp and a.x == b.x and a.y == b.y)
end

local finishes, payments = 0, 0
local function done() finishes=finishes+1 end
game = Battle.new(sim,demo,{opponent=idle,onFinish=done,repeatPrimary=true,
  payAction=function(a,key)
    assert(a.id==1 and key=="pulse")
    payments=payments+1
    return true
  end})
local held = {moves={.8}}
game:update(1/240,held)
local first = assert(game:beginCapture())
assert(not game:beginCapture() and not game:handoff())
advance(game, 60, held)
assert(game.world.time == 0 and payments == 0)
assert(game:resolveCapture(first,false))
advance(game, 1, {})
-- Some hosts completely stop calling update while the ball is in flight.
assert(game:resolveCapture(assert(game:beginCapture()),false))
advance(game, 1, {moves={true,true},dodge=true})
assert(not game.player.dodge)
advance(game, 12, held)
assert(payments == 0, "held attack leaked from capture")
advance(game, 1, {})
advance(game, 145, held) -- allow the first projectile to reach the opponent
assert(payments == 2 and game.foe.hp < first.hp)
local second = assert(game:beginCapture())
assert(not game:resolveCapture(first,true))
assert(game:resolveCapture(second,true))
assert(not game:resolveCapture(second,true) and not game:handoff())
assert(game.result.reason=="caught" and finishes==1)

game = Battle.new(sim,demo,{opponent=idle,onFinish=done})
advance(game, 144, {moves={true}})
assert(game:handoff() and game.result.foeHP==86 and finishes==2)
assert(not game:beginCapture() and not game:handoff())
local resumed = Battle.new(sim,demo,{hp=17,maxHP=40,foeHP=game.result.foeHP})
assert(resumed.player.hp==17 and resumed.player.maxHP==40 and resumed.foe.hp==86)
assert(not pcall(Battle.new,sim,demo,{hp=0}))
local denied = Battle.new(sim,demo,{opponent=idle,canAttack=function() return false end})
advance(denied, 1, held)
assert(denied.world.nextAttack==1 and not denied.player.cooldowns.pulse)

local gate = Battle.new(sim,demo,{opponent=idle,repeatPrimary=true})
assert(gate:resolveCapture(assert(gate:beginCapture()), false))
advance(gate, 12, held)
assert(gate.world.nextAttack == 1)

for _,win in ipairs({true,false}) do
  local g = Battle.new(sim,demo,{onFinish=done,opponent=win and idle or sim.ai})
  for i=1,4000 do
    g:update(1/120,{moves={win and i%100==1}, aimx=245, aimy=95})
  end
  assert(g.result.reason==(win and "win" or "loss"))
  local stopped = g.world.time
  g:update(1,{})
  assert(g.world.time==stopped)
end
assert(finishes==4)
print("Standalone encounter checks passed")
