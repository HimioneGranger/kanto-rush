-- Arena delivery geometry. Angles in recipes are in degrees, positions in native pixels.
local Shapes = {}
local atan2 = math.atan2
local speciesScales = require('data.species_scales')

function Shapes.sizeScale(species)
 local profile = speciesScales[species]
 return profile and profile.size or 1
end

function Shapes.reachScale(species)
 local profile = speciesScales[species]
 return profile and profile.reach or 1
end

function Shapes.hurtRadius(defaults, species)
 return defaults.hurt_radius * Shapes.sizeScale(species)
end

function Shapes.groundRadius(defaults, species)
 return defaults.ground_radius * Shapes.sizeScale(species)
end

function Shapes.rotate(dx, dy, angle)
 local c, s = math.cos(angle), math.sin(angle)
 return dx*c - dy*s, dx*s + dy*c
end

function Shapes.turn(dx, dy, targetX, targetY, limit)
 if targetX == 0 and targetY == 0 then return dx, dy end
 local radians = atan2(dx*targetY - dy*targetX, dx*targetX + dy*targetY)
 return Shapes.rotate(dx, dy, math.max(-limit, math.min(limit, radians)))
end

-- Draw trajectory rolls from their own stream so damage and status rolls
-- do not change the flight of later particles in the same volley.
function Shapes.throwTrajectory(world, attack, tune, random)
 local degrees, reach = 0, nil
 if tune.spread_degrees or tune.projectile_min_range then
  world.trajectoryRng = world.trajectoryRng or {rngState=world.rngState or 1729}
 end
 if tune.fork_degrees then
  degrees = attack.shots % 2 == 1 and tune.fork_degrees or -tune.fork_degrees
 elseif tune.spread_degrees then
  degrees = (2 * random(world.trajectoryRng) - 1) * tune.spread_degrees
 end
 if tune.projectile_min_range then
  local nearest = math.min(tune.range, tune.projectile_min_range)
  reach = nearest + random(world.trajectoryRng) * (tune.range - nearest)
 end
 local dx, dy = Shapes.rotate(attack.dx, attack.dy, math.rad(degrees))
 return dx, dy, reach
end

-- Closest point in a circular sector, including both radial edges and the outer arc.
function Shapes.closestInSector(x, y, dx, dy, reach, halfAngle)
 local angle = atan2(dx*y - dy*x, dx*x + dy*y)
 local alongX, alongY = Shapes.rotate(dx, dy, math.max(-halfAngle, math.min(halfAngle, angle)))
 local travel = math.max(0, math.min(reach, x*alongX + y*alongY))
 return alongX*travel, alongY*travel
end

local function touchesSector(x, y, dx, dy, reach, halfAngle, hurtRadius)
 local sx, sy = Shapes.closestInSector(x, y, dx, dy, reach, halfAngle)
 local offsetX, offsetY = x - sx, y - sy
 return offsetX^2 + offsetY^2 <= hurtRadius^2
end
Shapes.touchesSector=touchesSector

-- Shared by delivery and its field preview. Acquisition happens once at release.
function Shapes.strikePoint(world,a,attack,tune,trackable)
 local x,y=a.x+a.emitterX,a.y+a.emitterY
 local distance=(tune.min_range+tune.range)*.5
 local sx,sy=x+attack.dx*distance,y+attack.dy*distance
 if tune.track_target_on_release then
  for _,target in ipairs(world.actors) do
   if target.id~=a.id and (not world.target or world.target(a)==target)and trackable(target) then
    local tx,ty=target.x+target.hurtX,target.y+target.hurtY
    local d=math.sqrt((tx-x)^2+(ty-y)^2)
    if d+1e-7>=tune.min_range and d-1e-7<=tune.range then return tx,ty end
   end
  end
 end
 return sx,sy
end

function Shapes.contactTiming(world,attack,tune)
 local lunge=attack.counterLunge and .14 or tune.lunge_seconds
 local active=math.max(tune.melee_active_seconds or world.rules.combat.melee_active_seconds,lunge or 0,tune.stream_seconds or 0)
 return active,tune.hit_count or 1,tune.hit_interval or active
end

function Shapes.stepBeam(world, beam, dt, sim)
 local tune = sim.config(world.library.moves[beam.key])
 if not (tune.stream_seconds or tune.cone_degrees) then return end
 local owner = world.actors[beam.owner]
 if owner.attack ~= beam.attack or world.winner then
  beam.duration = beam.age
  return
 end
 local target = sim.target(world,owner)
 local tx, ty = target.x + target.hurtX, target.y + target.hurtY
 local x, y = tx - beam.x, ty - beam.y
 local reach = tune.range
 if tune.stream_seconds then
  local ax,ay=x,y
  if world.beamAim then ax,ay=world.beamAim(owner,beam,target) end
  if ax and (world.beamAim or sim.trackable(target)) then
   ax,ay=sim.aimDirection(owner,ax,ay)
   beam.dx, beam.dy = Shapes.turn(beam.dx, beam.dy, ax, ay, math.rad(tune.stream_turn)*dt)
  end
  beam.facing = sim.facing(beam.dx, beam.dy)
  owner.facing = beam.facing
  reach = reach * math.min(1, (beam.age+dt)/(tune.stream_seconds*.65))
 end
 local stop = sim.wallTime(world, beam.x, beam.y, beam.dx*reach, beam.dy*reach, tune.radius, -owner.emitterY)
 beam.length = reach * (stop or 1)
 beam.hits=beam.hits or {}
 for _,target in ipairs(world.actors)do if target~=owner and target.hp>0 and not beam.hits[target.id]then
  local tx,ty=target.x+target.hurtX,target.y+target.hurtY
  local x,y=tx-beam.x,ty-beam.y
  local length=tune.cone_degrees and reach or beam.length
  if not sim.wallTime(world,beam.x,beam.y,x,y,0,-owner.emitterY)
    and touchesSector(x,y,beam.dx,beam.dy,length,math.rad(tune.cone_degrees or 0),target.hurtRadius+tune.radius)then
   local evadeReady=target.statuses.detect
   beam.hits[target.id]=sim.hit(world,owner,target,world.library.moves[beam.key],tx,ty,beam.attack,nil,beam.dx,beam.dy)
     or(evadeReady and not target.statuses.detect)
   beam.connected=beam.connected or beam.hits[target.id]
  end
 end end
end

-- Native effect 132 shows three fire rings at ticks 0, 17 and 34.
-- Each stage has nine visible ticks, followed by eight blank ticks.
function Shapes.ringBand(burst)
 local tick = burst.age / burst.tickSeconds
 local stage = math.floor(tick / 17) + 1
 if stage > 3 or tick % 17 >= 9 then return end
 local outer = burst.radius*(.4+.2*stage)
 return stage, math.max(0,outer-burst.radius*.17), outer
end
function Shapes.stepRing(world, burst, dt, sim)
 if not burst.rings or world.winner then return end
 local stage,inner,outer=Shapes.ringBand(burst)
 if not stage then return end
 local owner = world.actors[burst.owner]
 burst.hitStages=burst.hitStages or {}
 for _,target in ipairs(world.actors)do if target~=owner and target.hp>0 and burst.hitStages[target.id]~=stage then
  local x,y=target.x+target.hurtX-burst.x,target.y+target.hurtY-burst.y
  local distance=math.sqrt(x*x+y*y)
  if distance+target.hurtRadius>=inner and distance-target.hurtRadius<=outer
    and not sim.wallTime(world,burst.x,burst.y,x,y,0,-owner.emitterY)then
   local hit={id=burst.castId,facing=burst.facing,damageScale=({1,.7,.45})[stage]}
   if sim.hit(world,owner,target,world.library.moves[burst.key],burst.x+x,burst.y+y,hit)then burst.hitStages[target.id]=stage;burst.hitStage=stage end
  end
 end end
end

return Shapes
