-- Kanto Rush by imp-tea. Standalone encounter adapter, December 17, 2026.
-- The host owns persistence, presentation and capture decisions. The same
-- sim module used by the field owns movement, combat, cooldowns and AI.
local Battle = {}
Battle.__index = Battle
local step = 1 / 120

function Battle.new(sim, library, options)
  options = options or {}
  local world = sim.new(library)
  assert(#world.actors == 2, "expected a single encounter")
  local function health(actor, hp, maxHP)
    actor.maxHP = maxHP or actor.maxHP
    actor.hp = hp or actor.maxHP
    assert(actor.hp > 0 and actor.hp <= actor.maxHP, "invalid starting HP")
  end
  health(world.actors[1], options.hp, options.maxHP)
  health(world.actors[2], options.foeHP, options.foeMaxHP)
  local self = setmetatable({
    sim = sim, world = world, options = options, elapsed = 0,
    phase = "active", down = {}, player = world.actors[1], foe = world.actors[2],
  }, Battle)
  world.onPlayEvent = options.onEvent
  world.canAttack, world.payAction = options.canAttack, options.payAction
  return self
end

local function finish(self, reason)
  self.phase = "finished"
  self.result = {reason = reason, hp = self.player.hp, foeHP = self.foe.hp,
                 winner = self.world.winner}
  if self.options.onFinish then self.options.onFinish(self.result) end
end

-- Only the exact pending request can settle a throw. A late callback from
-- an earlier ball must never settle a later attempt or another encounter.
function Battle:beginCapture()
  if self.phase ~= "active" or self.stepping or self.foe.hp <= 0 then return nil end
  self.phase, self.waitRelease = "capturing", true
  self.pending, self.roll, self.elapsed = nil, nil, 0
  self.request = {hp = self.foe.hp, maxHP = self.foe.maxHP, species = self.foe.species}
  return self.request
end

function Battle:resolveCapture(request, caught)
  if self.phase ~= "capturing" or request ~= self.request then return false end
  assert(type(caught) == "boolean", "expected capture result")
  self.request = nil
  if caught then finish(self, "caught") else self.phase = "active" end
  return true
end

function Battle:handoff()
  if self.phase ~= "active" or self.stepping then return false end
  finish(self, "handoff")
  return true
end

-- Sample buttons once per host frame. Keep short taps through sub-tick
-- frames and consume them once, even when a frame advances several ticks.
-- Numeric input accepts analog pressure with separate press/release edges.
local function pressed(self, id, value)
  local was = self.down[id]
  local down = value == true or type(value) == "number" and value > (was and .32 or .58)
  self.down[id] = down
  return down and not was
end

function Battle:update(dt, input)
  assert(not self.stepping, "cannot update during a simulation callback")
  if self.phase == "finished" then return self.result end
  if self.phase == "capturing" then return end
  input = input or {}
  local buttons = input.moves or {}
  local held = false
  for i = 1, 4 do
    if pressed(self, i, buttons[i]) and not self.waitRelease then
      self.pending = self.pending or self.player.moves[i]
    end
    held = held or self.down[i]
  end
  if pressed(self, "dodge", input.dodge) and not self.waitRelease then self.roll = true end
  if not held and not self.down.dodge then self.waitRelease = false end

  self.elapsed = self.elapsed + math.min(.1, math.max(0, dt))
  while self.elapsed + 1e-9 >= step and self.phase == "active" do
    self.elapsed = self.elapsed - step
    local control = {mx = input.mx or 0, my = input.my or 0, dodge = self.roll}
    if input.aimx and input.aimy then control.aimx, control.aimy = input.aimx, input.aimy end
    if not self.roll then
      control.attack = self.pending
      if not control.attack and self.options.repeatPrimary and self.down[1] and not self.waitRelease then
        control.attack = self.player.moves[1]
      end
    end
    self.pending, self.roll = nil, nil
    local opponent = self.options.opponent or self.sim.ai
    self.stepping = true
    self.sim.step(self.world, step, {control, opponent(self.world, 2)})
    self.stepping = false
    local winner = self.world.winner
    if winner then
      finish(self, winner == 0 and "draw" or winner == (self.player.team or 1) and "win" or "loss")
    end
  end
  return self.result
end

return Battle
