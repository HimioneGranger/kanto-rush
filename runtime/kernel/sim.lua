-- Arena rules are proposed adaptations. This module has no rendering dependency.
local M={}
local B=require("behaviors")
local Shapes=require('combat_shapes')
M.config=B.config
M.trackable=B.trackable
local q=math.sqrt(.5)
M.dirs={{0,1},{q,q},{1,0},{q,-q},{0,-1},{-q,-q},{-1,0},{-q,q}}
local function clamp(v,a,b)return math.max(a,math.min(b,v))end
local function length(x,y)return math.sqrt(x*x+y*y)end
function M.normalize(x,y)local n=length(x,y);if n<1e-8 then return 0,0 end;return x/n,y/n end
-- Always start from the requested aim. Repeated steering updates must not
-- accumulate the previous tick's confusion offset.
function M.aimDirection(a,x,y)
 local dx,dy=M.normalize(x,y)
 local status=a.statuses.confuse
 if not status then return dx,dy end
 return Shapes.rotate(dx,dy,math.rad(30)*math.sin(2*math.pi*(status.elapsed or 0)/2))
end
-- Footwork uses its own battle RNG so taking more steps cannot reroll
-- damage, secondary effects, or projectile spread.
local function confusionRandom(world)
 world.confusionRng=world.confusionRng or {rngState=world.rngState or 1729}
 return B.random(world.confusionRng)
end
local function confusedWalk(world,status,x,y,dt)
 local age=(status.stepAge or 0)+dt
 while not status.stepDuration or age>=status.stepDuration do
  age=age-(status.stepDuration or 0)
  status.stepSide=status.stepSide and -status.stepSide or (confusionRandom(world)<.5 and -1 or 1)
  status.stepDuration=.75+.60*confusionRandom(world)
  status.stepPeak=.65+.65*confusionRandom(world)
 end
 status.stepAge=age
 local pulse=math.sin(math.pi*age/status.stepDuration)
 local side=status.stepSide*status.stepPeak*pulse*pulse
 return M.normalize(x-y*side,y+x*side)
end
function M.facing(x,y,previous)
 local nx,ny=M.normalize(x,y);if nx==0 and ny==0 then return previous or 0 end
 local best,score=0,-2
 for i,d in ipairs(M.dirs)do local s=nx*d[1]+ny*d[2];if s>score then best,score=i-1,s end end
 if previous then local d=M.dirs[previous+1];if nx*d[1]+ny*d[2]>=score-.035 then return previous end end
 return best
end
function M.circleSweep(x,y,dx,dy,cx,cy,r)
 local ox,oy=x-cx,y-cy;local c=ox*ox+oy*oy-r*r
 if c<=0 then return 0 end
 local a=dx*dx+dy*dy;if a<1e-12 then return nil end
 local b=2*(ox*dx+oy*dy);local disc=b*b-4*a*c
 if disc<0 then return nil end
 local t=(-b-math.sqrt(disc))/(2*a);if t>=0 and t<=1 then return t end
end
function M.rectSweep(x,y,dx,dy,rect,r)
 -- Two slab tests without temporary tables: expanding ground outlines call
 -- this thousands of times per draw. Preserve boundary/tangent semantics.
 local lo,hi=0,1
 if math.abs(dx)<1e-10 then
  if x<=rect.x-r or x>=rect.x+rect.w+r then return nil end
 else
  local a,b=(rect.x-r-x)/dx,(rect.x+rect.w+r-x)/dx
  if a>b then a,b=b,a end;lo=math.max(lo,a);hi=math.min(hi,b)
  if lo>hi then return nil end
 end
 if math.abs(dy)<1e-10 then
  if y<=rect.y-r or y>=rect.y+rect.h+r then return nil end
 else
  local a,b=(rect.y-r-y)/dy,(rect.y+rect.h+r-y)/dy
  if a>b then a,b=b,a end;lo=math.max(lo,a);hi=math.min(hi,b)
  if lo>hi then return nil end
 end
 if hi<=1e-9 and lo==0 then return nil end
 return lo
end
local function constrain(world,a)
 a.x=clamp(a.x,a.r,world.w-a.r);a.y=clamp(a.y,a.r,world.h-a.r)
 for pass=1,2 do
  for _,body in ipairs(world.solidBodies or {}) do
   local dx,dy=a.x-body.x,a.y-body.y
   local dist=length(dx,dy)
   if not body.trainerCrossing and dist<a.r+body.r then
    if dist<1e-8 then dx,dy,dist=1,0,1 end
    a.x=body.x+dx/dist*(a.r+body.r)
    a.y=body.y+dy/dist*(a.r+body.r)
   end
  end
  for _,o in ipairs(world.walls)do
   local px,py=clamp(a.x,o.x,o.x+o.w),clamp(a.y,o.y,o.y+o.h)
   local dx,dy=a.x-px,a.y-py;local d=length(dx,dy)
   if d<a.r then
    if o.onBodyContact then o:onBodyContact(world,a) end
    if d>1e-8 then a.x=px+dx/d*a.r;a.y=py+dy/d*a.r
    else
     local sides={{math.abs(a.x-o.x),o.x-a.r,a.y},{math.abs(a.x-o.x-o.w),o.x+o.w+a.r,a.y},{math.abs(a.y-o.y),a.x,o.y-a.r},{math.abs(a.y-o.y-o.h),a.x,o.y+o.h+a.r}}
     table.sort(sides,function(a,b)return a[1]<b[1]end);a.x,a.y=sides[1][2],sides[1][3]
    end
   end
  end
 end
end
function M.move(world,a,dx,dy)
 local steps=math.max(1,math.ceil(math.max(math.abs(dx),math.abs(dy))/math.max(1,a.r*.5)))
 for _=1,steps do a.x=a.x+dx/steps;a.y=a.y+dy/steps;constrain(world,a)end
end
local function separateFootprints(world,a,b)
 local dx,dy=b.x-a.x,b.y-a.y
 local distance=length(dx,dy)
 local overlap=a.r+b.r-distance
 if overlap<=0 then return end
 local nx,ny=1,0
 if distance>1e-8 then nx,ny=dx/distance,dy/distance end

 -- Share the push in open space. If a wall blocks either fighter's share,
 -- the other fighter takes up the remaining separation.
 local function remainingOverlap()
  return a.r+b.r-((b.x-a.x)*nx+(b.y-a.y)*ny)
 end
 M.move(world,a,-nx*overlap/2,-ny*overlap/2)
 local remaining=remainingOverlap()
 if remaining>1e-8 then M.move(world,b,nx*remaining,ny*remaining) end
 remaining=remainingOverlap()
 if remaining>1e-8 then M.move(world,a,-nx*remaining,-ny*remaining) end
end
function M.rockTime(world,x,y,dx,dy,r)
 local t,obstacle
 for _,body in ipairs(world.solidBodies or {}) do
  if body.breakable then
   local hit=M.circleSweep(x,y,dx,dy,body.x,body.y,r+body.r)
   local approaching=(x-body.x)*dx+(y-body.y)*dy<0
   if hit and (hit>0 or approaching or dx==0 and dy==0) and (not t or hit<t) then
    t,obstacle=hit,body
   end
  end
 end
 return t,obstacle
end
function M.wallTime(world,x,y,dx,dy,r,groundOffsetY)
 -- Attacks travel at sprite-body height; every solid is stored at foot height.
 -- Project the query once for map walls, arena bounds AND breakable cover.
 -- Movement already uses foot coordinates and leaves this offset unset.
 y=y+(groundOffsetY or 0)
 local t,wall
 for _,o in ipairs(world.walls)do local hit=M.rectSweep(x,y,dx,dy,o,r);if hit and(not t or hit<t)then t,wall=hit,o end end
 local bounds=world.sweepBounds
 if not bounds or bounds.w~=world.w or bounds.h~=world.h then
  bounds={w=world.w,h=world.h,{x=-100,y=-100,w=100,h=world.h+200},{x=world.w,y=-100,w=100,h=world.h+200},{x=0,y=-100,w=world.w,h=100},{x=0,y=world.h,w=world.w,h=100}}
  world.sweepBounds=bounds
 end
 for _,o in ipairs(bounds)do
  local hit=M.rectSweep(x,y,dx,dy,o,r);if hit and(not t or hit<t)then t,wall=hit,nil end
 end
 local rock,obstacle=M.rockTime(world,x,y,dx,dy,r)
 if rock and (not t or rock<t) then return rock,obstacle end
 return t,nil,wall
end
-- A bounded group of visual rays shares one broad-phase wall filter. Exact
-- sweeps, map edges and live breakable cover still use wallTime unchanged.
-- Callers must keep endpoints inside this square and use zero-radius rays.
function M.coverQuery(world,x,y,reach,groundOffsetY)
 local gy=y+(groundOffsetY or 0);local walls={}
 for _,o in ipairs(world.walls)do
  if o.x<=x+reach and o.x+o.w>=x-reach and o.y<=gy+reach and o.y+o.h>=gy-reach then walls[#walls+1]=o end
 end
 local probe={walls=walls,w=world.w,h=world.h,solidBodies=world.solidBodies}
 return function(dx,dy)return M.wallTime(probe,x,y,dx,dy,0,groundOffsetY)end
end
function M.setSpecies(world, actor, species)
 actor.species = species
 actor.hurtRadius = Shapes.hurtRadius(world.rules.actor_defaults, species)
 actor.r = Shapes.groundRadius(world.rules.actor_defaults, species)
end
function M.new(library)
 local rules=library.arena_rules;local defaults=rules.actor_defaults
 local world={library=library,rules=rules,w=rules.world.width,h=rules.world.height,time=0,actors={},projectiles={},effects={},trails={},beams={},bursts={},events={},walls={},winner=nil,nextAttack=1}
 for _,wall in ipairs(rules.world.walls)do table.insert(world.walls,{x=wall.x,y=wall.y,w=wall.w,h=wall.h})end
 for id,actor in ipairs(rules.actors)do
  local fighter={id=id,x=actor.position[1],y=actor.position[2],
   hurtX=defaults.hurt_offset[1],hurtY=defaults.hurt_offset[2],
   emitterX=defaults.emitter_offset[1],emitterY=defaults.emitter_offset[2],emitterForward=defaults.emitter_forward,
   speed=defaults.speed,hp=defaults.max_hp,maxHP=defaults.max_hp,hitEffect=actor.hit_effect,
   facing=actor.facing,moves=actor.moves,age=0,hurt=0,invulnerable=0,cooldowns={},moving=false,attack=nil,
   lockTarget=nil,dodge=nil,dodgeCooldown=0,dodgeRecovery=0,sleep=0,weaken=0,damageMultiplier=1,statuses={}}
  M.setSpecies(world, fighter, actor.species)
  table.insert(world.actors, fighter)
 end
 return world
end
-- Stable actors, separate allegiance and selected target. Friendly fire belongs
-- to collision/contact, never to intentional lock-on or AI target selection.
function M.hostile(a,b)
 return a and b and a.id~=b.id and (a.team or a.id)~=(b.team or b.id)
end
function M.target(world,a)
 local chosen=world.actors[a.lockTarget or a.selectedTarget or 0]
 if M.hostile(a,chosen) and B.trackable(chosen)then return chosen end
 for _,b in ipairs(world.actors)do if M.hostile(a,b)and B.trackable(b)then return b end end
 -- Keep a stable endpoint during knockout presentation; callers check trackability.
 for _,b in ipairs(world.actors)do if M.hostile(a,b)then return b end end
end
local function temporarilyHidden(world,target)
 return B.phaseAmount(target)>=1 or (target.teleportLockUntil or 0)>world.time+1e-8
end
local function present(world,a)
 return a and a.hp>0 and not a.withdrawn and world.actors[a.id]==a
end
function M.lockedTarget(world,a)
 local pending=a.suspendedLock
 if pending then
  local b=pending.target
  if world.winner or not present(world,a) or not present(world,b) or not M.hostile(a,b)
   or b.battler~=pending.battler or (a.lockTarget and a.lockTarget~=b.id) then
   a.suspendedLock=nil
  elseif temporarilyHidden(world,b) then
   a.lockTarget=nil;return nil
  else
   a.suspendedLock=nil
   if B.trackable(b) then a.lockTarget=b.id end
  end
 end
 local target=a.lockTarget and world.actors[a.lockTarget]
 if not world.winner and present(world,a) and present(world,target) and M.hostile(a,target) then
  if temporarilyHidden(world,target) then a.suspendedLock={target=target,battler=target.battler}
  elseif B.trackable(target) then return target end
 end
 a.lockTarget=nil
end
-- AI aim follows the departure point, then turns along the shorter arc to
-- the arrival point. Use combat time so pauses stop both parts of the turn.
function M.teleportAim(world,a)
 local turn=a.teleportTurn
 if not turn then return end
 local target=turn.target
 if not present(world,target) or target.battler~=turn.battler or not present(world,a) then a.teleportTurn=nil;return end
 local elapsed=world.time-turn.start
 local x,y=a.x+a.emitterX,a.y+a.emitterY
 local old=math.atan2(turn.y-y,turn.x-x)
 local new=math.atan2(target.y+target.hurtY-y,target.x+target.hurtX-x)
 local angle=old+((new-old+math.pi)%(2*math.pi)-math.pi)*clamp((elapsed-.25)/.25,0,1)
 if elapsed>=.5-1e-8 then a.teleportTurn=nil end
 return x+100*math.cos(angle),y+100*math.sin(angle)
end
function M.faceTarget(world,a)
 local target=M.lockedTarget(world,a)
 local x,y=M.teleportAim(world,a)
 if x then a.facing=M.facing(x-a.x-a.emitterX,y-a.y-a.emitterY);return target end
 if target and not a.manualAim and not a.attack and not a.dodge and not B.blocked(a,"move") then
  local aim=target.substitute or target
  a.facing=M.facing(aim.x+aim.hurtX-a.x-a.emitterX,aim.y+aim.hurtY-a.y-a.emitterY,a.facing)
 end
 return target
end
function M.toggleLock(world,a)
 -- An explicit toggle owns the choice from now on; never undo it when the
 -- phase finishes. Normal toggle/acquisition behavior remains unchanged.
 a.phaseLock=nil
 if a.lockTarget or a.suspendedLock then a.lockTarget=nil;a.suspendedLock=nil;return false end
 if a.hp<=0 or world.winner then return false end
 local target=M.target(world,a)
 if target and not target.withdrawn and B.trackable(target) and not temporarilyHidden(world,target) then
  a.lockTarget=target.id;a.selectedTarget=target.id;M.faceTarget(world,a);return true
 end
 return false
end
local function restorePhaseLock(world,a)
 local resume=a.phaseLock
 if not resume or a.attack==resume.cast then return end
 a.phaseLock=nil
 local target=resume.target
 if not a.lockTarget and a.hp>0 and not a.withdrawn and not world.winner
   and world.actors[target.id]==target and not target.withdrawn and B.trackable(target) then
  a.lockTarget=target.id
 end
end
function M.dodgeInvulnerable(world,a)
 local d=a.dodge;local tune=world.rules.dodge
 return d~=nil and d.age>=tune.invulnerable_start and d.age<tune.invulnerable_end
end
function M.dodge(world,a,x,y)
 if a.hp<=0 or world.winner or a.attack or a.dodge or a.hurt>0 or B.blocked(a,"dodge") or a.dodgeCooldown>0 or a.dodgeRecovery>0 then return false end
 if world.canDodge and not world.canDodge(a)then return false end
 if world.payAction and not world.payAction(a,"dodge") then return false end
 x,y=M.normalize(x or 0,y or 0)
 if x==0 and y==0 then
  local target=M.lockedTarget(world,a)
  if target then x,y=M.normalize(a.x-target.x,a.y-target.y)end
  if x==0 and y==0 then local d=M.dirs[a.facing+1];x,y=-d[1],-d[2]end
 end
 if a.statuses.confuse then
  x,y=Shapes.rotate(x,y,math.rad(40*confusionRandom(world)-20))
 end
 a.dodge={age=0,dx=x,dy=y,trail=0,bonus=world.dodgeBonus and world.dodgeBonus(a) or 0};a.dodgeCooldown=world.rules.dodge.cooldown;a.age=0
 a.facing=M.facing(x,y);M.event(world,'dodge',a,'Dodge');return true
end
local function passingThrough(world,a,b)
 if (a.toss and a.toss.owner==b and a.toss.cast.vitalThrowDistance)
   or (b.toss and b.toss.owner==a and b.toss.cast.vitalThrowDistance) then return true end
 return world.rules.dodge.through_opponents and (a.dodge or b.dodge) and M.hostile(a,b)
end
function M.sweepBody(world,a,dx,dy,voluntary)
 if voluntary==false and world.forcedTravelScale then
  local scale=world.forcedTravelScale(a);dx,dy=dx*scale,dy*scale
 end
 local stop,_,wall=M.wallTime(world,a.x,a.y,dx,dy,a.r)
 local obstacle=stop and "wall"
 for _,body in ipairs(world.solidBodies or {}) do
  local hit=M.circleSweep(a.x,a.y,dx,dy,body.x,body.y,a.r+body.r)
  if not body.trainerCrossing and hit and (hit>0 or (a.x-body.x)*dx+(a.y-body.y)*dy<0) and (not stop or hit<stop) then
   stop,obstacle=hit,"body"
  end
 end
 for _,other in ipairs(world.actors)do if other.id~=a.id and other.hp>0 and not other.withdrawn and not passingThrough(world,a,other) then
  local hit=M.circleSweep(a.x,a.y,dx,dy,other.x,other.y,a.r+other.r)
  if hit and not(hit==0 and (a.x-other.x)*dx+(a.y-other.y)*dy>=0)and(not stop or hit<stop)then
   stop,obstacle=hit,"body"
  end
 end end
 if obstacle=='wall' and wall and wall.onBodyContact and (dx~=0 or dy~=0) then wall:onBodyContact(world,a) end
 local fraction=stop and math.max(0,stop-.0001)or 1
 local x,y=a.x,a.y
 M.move(world,a,dx*fraction,dy*fraction)
 if voluntary and (x~=a.x or y~=a.y) then a.voluntaryMotion=true end
 return obstacle
end
-- Steer from the incoming direction on every tick. Holding the stick cannot
-- accumulate turn or change the distance of a shove.
function M.knockbackDirection(dx,dy,mx,my)
 local magnitude=math.max(1,length(mx,my))
 local side=(dx*my-dy*mx)/magnitude
 if side==0 then return dx,dy end
 return Shapes.rotate(dx,dy,math.rad(45)*clamp(side,-1,1))
end
local function advanceKnockback(world,a,dt,input)
 local slide=a.knockback
 local remaining=math.max(0,slide.remaining-dt)
 -- Integrate a decelerating slide. Even a partial final tick lands at the authored distance.
 local travel=slide.distance*(slide.remaining^2-remaining^2)/slide.duration^2
 if slide.launchDX then
  slide.dx,slide.dy=M.knockbackDirection(slide.launchDX,slide.launchDY,input.mx or 0,input.my or 0)
 end
 local obstacle=M.sweepBody(world,a,slide.dx*travel,slide.dy*travel,slide.voluntary==true)
 slide.remaining=remaining
 if obstacle=="wall" then a.hurt=a.hurt+slide.wallStun end
 if obstacle or remaining==0 then
  a.knockback=nil
  if slide.endStun then
   if B.status(a,{status='stun',status_duration=slide.endStun},world,slide.source) and slide.spinFacing then
    local stun=a.statuses.stun
    stun.spinFacing=slide.spinFacing
    stun.spinDuration=slide.duration-remaining+slide.endStun
   end
  end
 end
end
local function advanceDodge(world,a,dt)
 local d=a.dodge;local tune=world.rules.dodge
 local used=math.min(dt,math.max(0,tune.duration-d.age));local travel=(tune.distance+(d.bonus or 0))/tune.duration*used
 if world.movementScale then travel=travel*world.movementScale(a)end
 local oldX,oldY=a.x,a.y;M.sweepBody(world,a,d.dx*travel,d.dy*travel,true)
 if world.onDodgeTravel then world.onDodgeTravel(a,d,oldX,oldY) end
 d.trail=d.trail+used;d.age=d.age+used;a.moving=length(a.x-oldX,a.y-oldY)>.001
 if d.trail>=tune.trail_interval and a.moving then
  d.trail=d.trail%tune.trail_interval
  table.insert(world.trails,{species=a.species,unownForm=a.unownForm,shiny=a.shiny,x=oldX,y=oldY,facing=a.facing,poseAge=d.age*tune.animation_speed,age=0,mistyScale=a.mistyScale or 1})
 end
 if d.age>=tune.duration-1e-8 then a.rollEndedAt=world.time;a.dodge=nil;a.age=0;a.dodgeRecovery=math.max(0,tune.recovery-(dt-used));M.faceTarget(world,a)end
end
function M.event(world,kind,a,text,x,y)
 local event={time=world.time,kind=kind,actor=a and a.id,text=text,x=x or(a and a.x),y=y or(a and a.y)}
 table.insert(world.events,event)
 if world.onPlayEvent then world.onPlayEvent(event) end
 while #world.events>20 do table.remove(world.events,1)end
end
function M.effect(world,id,x,y,facing,attached,playbackSpeed)
 if not id then return end
 local clip=world.library.effects[tostring(id)];assert(clip,'missing effect '..id)
 playbackSpeed=playbackSpeed or 1
 local effect={id=id,x=x,y=y,facing=facing,age=0,playbackSpeed=playbackSpeed,duration=clip.directions[facing+1].duration_ticks*world.library.timebase.seconds_per_tick/playbackSpeed,attached=attached,
  offsetX=attached and x-attached.x,offsetY=attached and y-attached.y}
 table.insert(world.effects,effect)
 return effect
end
-- A cast keeps its ID through windup, release, travel and lingering effects.
-- Unattributed environmental effects have no cast ID.
function M.castCanHit(target,castId)
 return not target.firstIncomingCast or not castId or castId>=target.firstIncomingCast
end
-- Read-only launch plane. Older/manual projectiles retain their prior fallback.
function M.guidedTarget(world,p)
 local b=p.attack and p.attack.guidedTarget
 if b and M.castCanHit(b,p.attack.id) and b.battler==p.attack.guidedBattler and world.actors[b.id]==b and not b.withdrawn and B.trackable(b) then return b end
end
function M.projectileGroundOffset(world,p)
 if p.groundOffset~=nil then return p.groundOffset end
 local caster=p.caster or world.actors[p.owner]
 return caster and -caster.emitterY or 0
end
function M.projectileGroundLift(world,p)
 if p.groundLift~=nil then return p.groundLift end
 local caster=p.caster or world.actors[p.owner]
 return caster and caster.hurtY~=nil and(-caster.hurtY-3)or 0
end
-- One ended notification per concrete projectile, including covered emission.
function M.endProjectile(world,p,recipe,reason,victim,connected,obstacle)
 if p.ended then return false end;p.ended=reason
 if world.onProjectileEnded then world.onProjectileEnded(p.caster or world.actors[p.owner],p,recipe,reason,victim,connected,obstacle)end
 return true
end
function M.attack(world,a,key,aimx,aimy,input)
 local recipe=world.library.moves[key]
 if not recipe or B.config(recipe).species~=a.species or a.hp<=0 or a.attack or a.dodge or a.dodgeRecovery>0 or a.hurt>0 or B.blocked(a,"attack",key) or(a.cooldowns[key]or 0)>0 or world.winner then return false end
 if world.canAttack and not world.canAttack(a,key) then return false end
 if world.beforeAttack and world.beforeAttack(a,key,aimx,aimy) then return true end
 local staminaBefore=a.stamina
 if world.payAction and not world.payAction(a,key) then return false end
 local priorLock=a.lockTarget and world.actors[a.lockTarget]
 local target=M.faceTarget(world,a);local d=M.dirs[a.facing+1];local dx,dy=d[1],d[2]
 if target and not a.manualAim then local aim=target.substitute or target;aimx,aimy=aim.x+aim.hurtX,aim.y+aim.hurtY end
 if aimx and aimy then
  dx,dy=M.normalize(aimx-a.x-a.emitterX,aimy-a.y-a.emitterY)
  if dx==0 and dy==0 then dx,dy=d[1],d[2]end
  a.facing=M.facing(dx,dy,a.facing)
 end
 local tune=B.config(recipe)
 if a.statuses.confuse and tune.kind~="area" and tune.kind~="self" then
  dx,dy=M.aimDirection(a,dx,dy);a.facing=M.facing(dx,dy)
 end
 local cue=recipe.release_events[a.facing+1]
 local charge=tune.charge_seconds or 0
 local release=math.max(0,cue.ticks*world.library.timebase.seconds_per_tick/(tune.body_speed or 1)+(tune.release_delay or 0))+charge
 if tune.channel and tune.channel_windup then release=math.min(release,charge+tune.channel_windup) end
 local bodyStart=tune.emerge_attack and math.max(0,charge-math.min(.2,charge/3)) or charge
 if tune.emerge_attack then release=math.max(charge,release-(charge-bodyStart)) end
 local bodyEnd=0
 if tune.finish_body then
  for _,clip in ipairs(world.library.bodies[tostring(a.species)].clips)do
   if clip.id==recipe.body_clip then bodyEnd=charge+clip.directions[a.facing+1].duration_ticks*world.library.timebase.seconds_per_tick/(tune.body_speed or 1)+((tune.hit_count or 1)-1)*(tune.hit_interval or 0);break end
  end
 end
 if tune.post_release_speed and not tune.channel then
  for _,clip in ipairs(world.library.bodies[tostring(a.species)].clips) do
   if clip.id==recipe.body_clip then
    local speed=tune.body_speed or 1
    local duration=clip.directions[a.facing+1].duration_ticks*world.library.timebase.seconds_per_tick
    local releasePose=math.max(0,release-bodyStart)*speed
    bodyEnd=release+((tune.hit_count or 1)-1)*(tune.hit_interval or 0)
      +math.max(0,duration-releasePose)/(speed*tune.post_release_speed)
    break
   end
  end
 end
 a.attack={id=world.nextAttack,key=key,staminaPaid=staminaBefore and math.max(0,staminaBefore-a.stamina) or 0,age=0,facing=a.facing,dx=dx,dy=dy,release=release,bodyEnd=bodyEnd,released=false,hit={},hadHit=false}
 if tune.revision=="teleport" then
  a.attack.blinkDX,a.attack.blinkDY=M.normalize(input and input.mx or 0,input and input.my or 0)
 end
 if tune.lunge_return_seconds then a.attack.originX,a.attack.originY=a.x,a.y end
 if tune.tracking_commit and not a.manualAim then
  local foe=target or (a.id~=1 and world.actors[1])
  if foe and B.trackable(foe) then
   a.attack.assistTarget=foe.id
   local tx,ty=foe.x+foe.hurtX-a.x-a.emitterX,foe.y+foe.hurtY-a.y-a.emitterY
   a.attack.approachEligible=Shapes.touchesSector(tx,ty,dx,dy,tune.range,
     math.rad(tune.contact_half_angle or 20),foe.hurtRadius+tune.radius)
     and not M.wallTime(world,a.x+a.emitterX,a.y+a.emitterY,tx,ty,0,-a.emitterY)
  end
 end
 if tune.kind=="ground" then
  local reach=tune.range
  if aimx and aimy then reach=math.min(reach,length(aimx-a.x-a.emitterX,aimy-a.y-a.emitterY)) end
  a.attack.groundX,a.attack.groundY=a.x+dx*reach,a.y+dy*reach
 end
 a.attack.bodyStart=bodyStart
 a.attack.phaseKind=tune.phase_kind
 a.attack.phaseSpeed=tune.phase_speed
 a.attack.phaseDuration=charge
 if tune.phase_kind then
  a.phaseLock=priorLock and priorLock~=a and priorLock.hp>0 and not priorLock.withdrawn
    and {cast=a.attack,target=priorLock} or nil
 end
 world.nextAttack=world.nextAttack+1;a.cooldowns[key]=B.config(recipe).cooldown;a.age=0
 local precast=M.effect(world,tune.precast,a.x+a.emitterX,a.y+a.emitterY,a.facing,nil,tune.precast_speed)
 if precast then precast.precastKey=key end
 local chargeEffect=M.effect(world,tune.charge_effect,tune.ground_fx and a.x or a.x+a.emitterX,
  tune.ground_fx and a.y or a.y+a.emitterY,a.facing,nil,tune.release_speed)
 if chargeEffect then chargeEffect.chargeKey=key end
 M.event(world,'cast',a,recipe.name)
 if world.onAttackStarted then world.onAttackStarted(a,a.attack,recipe)end
 return true
end
function M.beginOutcome(world)
 world.outcomeDepth=(world.outcomeDepth or 0)+1
end
function M.endOutcome(world)
 assert((world.outcomeDepth or 0)>0,'Unbalanced outcome transaction')
 world.outcomeDepth=world.outcomeDepth-1
 if world.outcomeDepth==0 then world.outcomePending=nil;M.finishRound(world)end
end
function M.finishRound(world)
 if world.practice then return end
 if (world.outcomeDepth or 0)>0 then world.outcomePending=true;return end
 if world.winner then return end
 local alive={}
 for _,a in ipairs(world.actors)do
  if a.hp>0 then alive[#alive+1]=a
  elseif not a.koAge then
   a.koAge=0
   if not a.withdrawn and world.onFighterFainted then world.onFighterFainted(a) end
  end
 end
 local teams={};local count=0
 for _,a in ipairs(alive)do local team=a.team or a.id;if not teams[team]then teams[team]=true;count=count+1 end end
 if count<2 then
  world.winner=#alive>0 and (alive[1].team or alive[1].id) or 0
  for _,a in ipairs(world.actors)do a.lockTarget=nil;a.phaseLock=nil;a.attack=nil;a.dodge=nil;a.knockback=nil;a.toss=nil end
  M.event(world,'ko',alive[1],#alive==0 and 'Draw' or 'Round won')
  if world.onOutcomeResolved then world.onOutcomeResolved({winner=world.winner,playerFainted=world.actors[1].hp<=0,foeFainted=world.actors[2].hp<=0})end
 end
end
function M.periodicDamage(world,owner,target,amount,label)
 if world.winner or target.hp<=0 or (world.revivalProtected and world.revivalProtected(target)) then return 0 end
 if world.residualDamage then amount=world.residualDamage(target,amount) end
 if world.scaleDamage then amount=world.scaleDamage(amount) end
 local damage=math.min(target.hp,amount)
 if target.statuses.endure then damage=math.min(damage,math.max(0,target.hp-1))end
 if world.absorbDamage and world.absorbDamage(target,damage) then return 0 end
 target.hp=target.hp-damage
 if damage>0 and target.onHealthChange then target.onHealthChange(target,-damage) end
 if damage>0 and world.onPeriodicDamage then world.onPeriodicDamage(owner,target,damage,label) end
 M.event(world,'tick',owner,label..' -'..damage,target.x,target.y-20);M.finishRound(world)
 return damage
end
function M.startupArmored(world,a)
 local c=a.attack
 if a.hp<=0 or B.blocked(a,'attack') then return false end
 local compacted=world.stationaryArmor and world.stationaryArmor(a)
 if a.chargingHydro and compacted then return true end
 if not c or c.startupArmorEnded or c.channelStopped then return false end
 local t=B.config(world.library.moves[c.key])
 -- Vines remain in startup while extending, until the first contact/retraction.
 return (t.startup_armor==true or compacted==true) and c.age<c.release+(t.kind=='vines' and (t.vine_extend or 0)or 0)
end
function M.hit(world,owner,target,recipe,x,y,attack,shot,hitDX,hitDY,contact)
 if not M.castCanHit(target,attack.id) then return false end
 if world.winner or target.withdrawn or target.hp<=0 or (target.invulnerable>0 and target.rapidCast~=attack) or B.phaseAmount(target)>=1 then return false end
 if world.revivalProtected and world.revivalProtected(target) then return false end
 if M.dodgeInvulnerable(world,target)then
  if world.onDodgeEvade then world.onDodgeEvade(target,owner,recipe,attack)end
  return false
 end
 local tune=B.config(recipe)
 if world.beforeHit and world.beforeHit(owner,target,recipe,attack,shot) == false then return false end
 local hitIndex=tune.kind=='projectile'and(shot or 1)or((attack.pulse or 0)+1)
 if target.statuses.protect or(tune.requires_sleep and target.sleep<=0)then return false end
 local distance=length(target.x+target.hurtX-owner.x-owner.emitterX,target.y+target.hurtY-owner.y-owner.emitterY)
 local overlap=tune.kind=='strike' and not tune.strict_range and target.hurtRadius or 0
 if tune.min_range and distance+overlap+1e-7<tune.min_range then return false end
 if tune.strict_range and distance-1e-7>tune.range then return false end
 if world.onContact then world.onContact(owner,target,recipe)end
 local guided=contact and contact.shotObject and attack.guidedTarget==target and target.battler==attack.guidedBattler
 if not guided and not B.accurate(world,owner,target,tune,attack.mudMiss,attack)then
  M.event(world,'miss',owner,'Miss',target.x,target.y)
  if world.onAccuracyMiss then world.onAccuracyMiss(owner,target,recipe,attack) end
  return false
 end
 if target.statuses.detect then
  target.statuses.detect=nil
  B.interrupt(target);target.hurt=0;target.dodgeCooldown=0;target.dodgeRecovery=0
  M.dodge(world,target,-(target.y-owner.y),target.x-owner.x)
  target.invulnerable=math.max(target.invulnerable,world.rules.dodge.invulnerable_start+1/120)
  M.event(world,'evade',target,'Detected • evade')
  return false
 end
 if attack.nearMisses then attack.nearMisses[target]=false end
 local amount
 contact=contact or {}
 -- Actual incoming line for precision bonuses; traveling/homing shots must
 -- not be judged against the caster's new position or current facing.
 contact.lineX=tune.kind=='projectile' and x or owner.x+owner.emitterX
 contact.lineY=tune.kind=='projectile' and y or owner.y+owner.emitterY
 contact.lineDX,contact.lineDY=hitDX or attack.dx,hitDY or attack.dy
 local heldScale=world.heldHitScale and world.heldHitScale(owner,recipe,attack) or 1
 if world.contactDamage then
  amount=world.contactDamage(owner,target,recipe,attack,shot or 1,tune.hit_count or 1,contact)
  if amount==nil then
   M.event(world,'blocked',owner,'No effect',target.x,target.y)
   if world.onNoEffect then world.onNoEffect(owner,target,recipe,attack) end
   return true
  end
 else
  amount=B.damage(owner,target,tune,world)+(attack.stockpileBonus or 0)
 end
 if contact.shotObject and world.mirrorProjectile and world.mirrorProjectile(contact.shotObject,owner,target) then return false,true end
 local scale=(attack.damageScale or 1)*(attack.tHelpingHandMultiplier or 1)
 if tune.radial_falloff then scale=scale/(1+math.min(1,distance/math.max(1,tune.range)))end
 amount=math.floor(amount*scale)
 if world.scaleDamage and not attack.reflectedHP then amount=world.scaleDamage(amount,recipe,attack,target) end
 if amount>0 and heldScale~=1 then
  -- Carry fractions per target so pellets receive the same bonus as one hit.
  attack.heldRounding=attack.heldRounding or {}
  local exact=amount*heldScale+(attack.heldRounding[target] or 0)
  amount=math.floor(exact);attack.heldRounding[target]=exact-amount
 end
 if amount>0 and not attack.counterReply and world.boostDirectDamage then amount=world.boostDirectDamage(owner,target,attack,amount) end
 if world.deferHit and world.deferHit(owner,target,recipe,attack,amount)then return true end
 local meleeHit=tune.kind=='melee' and not contact.shotObject
 if meleeHit then attack.approachEligible=false end
 if amount>0 and world.reduceDirectHit then amount=world.reduceDirectHit(owner,target,recipe,attack,amount,contact) end
 local damage=math.min(target.hp,amount)
 if tune.nonlethal or target.statuses.endure then damage=math.min(damage,math.max(0,target.hp-1))end
 local absorbed=world.absorbDamage and world.absorbDamage(target,damage)
 if damage>0 and not absorbed and world.guardDirectDamage then
  damage=math.min(damage,world.guardDirectDamage(target,amount,owner,recipe,attack))
 end
 if damage>0 and not absorbed and world.heldSurvival then damage=world.heldSurvival(target,attack,damage) end
 local brokenStun
 if absorbed then
  damage=0
  target.invulnerable=world.rules.combat.invulnerability_seconds
  brokenStun=target.statuses.stun
 end
 -- The hit that creates Freeze keeps it. A later damaging contact breaks it
 -- and cannot immediately reapply Freeze, even through a secondary status.
 local thawed=damage>0 and target.statuses.freeze and world.rules.combat.freeze_break_on_hit
 attack.thawedOnContact=thawed
 if thawed then target.statuses.freeze=nil end
 local confusedBefore=target.statuses.confuse
 local armored=M.startupArmored(world,target)and not tune.breaks_startup_armor
 if damage>0 then
  local interrupted=not armored and tune.interrupt_stun and target.attack and target.attack.age<target.attack.release
  target.hp=target.hp-damage;target.invulnerable=world.rules.combat.invulnerability_seconds;B.wakeOnHit(target);target.dodge=nil
  if not armored then target.hurt=world.rules.combat.hurt_seconds;target.age=0;B.interrupt(target) end
  if target.onHealthChange then target.onHealthChange(target,-damage,attack) end
  if not armored and tune.hit_stun then target.hurt=math.max(target.hurt,tune.hit_stun)end
  if not armored and tune.chain_stun and (attack.pulse or 0)<(tune.hit_count or 1)-1 then target.hurt=math.max(target.hurt,tune.hit_interval+.025)end
  if world.onDamageHit then world.onDamageHit(target,attack,damage,recipe,armored)end
  if interrupted then target.hurt=target.hurt+tune.interrupt_stun end
  if not armored and contact.stun then target.hurt=math.max(target.hurt,contact.stun) end
  M.effect(world,owner.hitEffect,target.x+target.hurtX,target.y+target.hurtY,attack.facing,nil,tune.impact_speed)
 end
 if world.afterHit then world.afterHit(owner,target,recipe,attack,damage,shot) end
 local customPush=world.hitPush and world.hitPush(owner,target,recipe,attack,shot)
 local push=customPush or tune.knockback
 if tune.finisher_push and hitIndex==(tune.hit_count or 1)then push=tune.finisher_push end
 if push and not tune.pull then push=B.pushDistance(push,tune.fixed_knockback) end
 if damage>0 and not armored and not target.toss and world.physicalPush then
  push=world.physicalPush(owner,recipe,attack,push,customPush==nil and not tune.finisher_push)
 end
 local canDisplace=not tune.knockback_seconds or target.hp>0 and (damage>0 or tune.no_damage or tune.end_stun)
 if push and push>0 and canDisplace and not absorbed and not armored and not target.toss then
  local dx=hitDX or attack.dx or M.dirs[attack.facing+1][1]
  local dy=hitDY or attack.dy or M.dirs[attack.facing+1][2]
   if tune.pull then
    dx,dy=M.normalize(owner.x-target.x,owner.y-target.y)
   elseif tune.radial_push then
    local rx,ry=M.normalize(target.x-owner.x,target.y-owner.y)
    if rx~=0 or ry~=0 then dx,dy=rx,ry end
   end
  -- A continuing lunge would close this much of the gap opened by the shove.
  -- Credit each foe once, even if another pulse connects during the same lunge.
  if meleeHit and not tune.pull and (attack.remainingLunge or 0)>0
   and not (attack.lungePushTargets and attack.lungePushTargets[target]) then
   local forward=math.max(0,attack.dx*dx+attack.dy*dy)
   push=push+attack.remainingLunge*forward
   attack.lungePushTargets=attack.lungePushTargets or {}
   attack.lungePushTargets[target]=true
  end
  if tune.knockback_seconds then
   if tune.spin_target then B.interrupt(target);target.dodge=nil end
   target.knockback={dx=dx,dy=dy,distance=push,duration=tune.knockback_seconds,
     spinFacing=tune.spin_target and target.facing,remaining=tune.knockback_seconds,wallStun=tune.wall_stun or 0,endStun=tune.end_stun,source=owner}
   if not tune.pull then target.knockback.launchDX,target.knockback.launchDY=dx,dy end
  else
   local input=world.stepInputs and world.stepInputs[target.id]
   if not tune.pull and input then dx,dy=M.knockbackDirection(dx,dy,input.mx or 0,input.my or 0) end
   M.sweepBody(world,target,dx*push,dy*push,false)
  end
 end
 local applied=false
 if (not tune.status_on_last_hit or hitIndex==(tune.hit_count or 1))
  and(not world.allowContactStatus or world.allowContactStatus(owner,target,recipe,attack,damage,shot)~=false)then
  applied=B.status(target,tune,world,owner,thawed,recipe)
 end
 if damage>0 then B.confusionHit(target,attack,confusedBefore) end
 if world.afterStatus then world.afterStatus(owner,target,recipe,attack,applied) end
 if brokenStun and (not target.statuses.stun or target.statuses.stun.remaining<brokenStun.remaining) then
  target.statuses.stun=brokenStun
 end
 if tune.impact and tune.kind~='strike' then
  local effect=M.effect(world,tune.impact,x,y,attack.facing,(tune.pull or tune.revision=="poison" or tune.impact_follow) and target or nil,tune.impact_speed)
  if effect then
   if tune.impact_on_miss then attack.playedImpact=true end
   effect.impactKey=attack.key
   effect.drawScale=tune.impact_scale
   if tune.revision=='fury_cutter' then effect.furyGlow=(attack.mistyNativePower or 10)/160 end
  end
 end
 if applied then M.effect(world,tune.status_effect,x,y,attack.facing,tune.impact_follow and target or nil,tune.impact_speed)end
 local healed=B.heal(owner,damage*(tune.drain_fraction or 0))
 M.event(world,damage>0 and 'hit' or 'status',owner,recipe.name..(damage>0 and '  -'..damage or ': '..(tune.status or 'contact'))..(healed>0 and ' / +'..healed or ''),target.x,target.y-20)
 if tune.recoil_fraction and damage>0 then
  local recoil=math.min(owner.hp,math.max(1,math.floor(damage*tune.recoil_fraction)))
  if world.absorbDamage and world.absorbDamage(owner,recoil) then recoil=0 end
  owner.hp=owner.hp-recoil
  if recoil>0 and owner.onHealthChange then owner.onHealthChange(owner,-recoil) end
 end
 if world.checkHeldItems then world.checkHeldItems(target);world.checkHeldItems(owner) end
 M.finishRound(world)
 if damage>0 and target.statuses.countering and M.hostile(target,owner)and not world.winner then
  target.statuses.countering=nil
  local key=string.format('%03d:MOVE_REGULAR_ATTACK',target.species)
  local previousCooldown=target.cooldowns[key]
  target.hurt=0;target.cooldowns[key]=0
  if M.attack(world,target,key,owner.x+owner.hurtX,owner.y+owner.hurtY)then
   target.attack.release=0;target.attack.counterLunge=true
   M.event(world,'counter',target,'Counterstrike')
  end
  target.cooldowns[key]=previousCooldown
 end
 return true
end
local function melee(world,a,attack,recipe)
 local d={attack.dx,attack.dy};local p=B.config(recipe)
 local reach=attack.contactReach or p.range
 if attack.spentContact then return end
 local contacted=false
 local x,y=a.x+a.emitterX,a.y+a.emitterY;local dx,dy=d[1]*reach,d[2]*reach
 local wall,obstacle=M.wallTime(world,x,y,dx,dy,p.radius,-a.emitterY)
 local targets=world.actors
 if p.revision=='extreme_speed' and #targets>2 then
  -- Resolve a crowded dash in path order, even when the rear foe spawned first.
  targets={}
  for _,b in ipairs(world.actors)do if a~=b then targets[#targets+1]=b end end
  local function near(b)
   return (b.x+b.hurtX-x)*attack.dx+(b.y+b.hurtY-y)*attack.dy-b.hurtRadius
  end
  table.sort(targets,function(b,c)
   local first,second=near(b),near(c)
   if first==second then return b.id<c.id end
   return first<second
  end)
 end
 for _,target in ipairs(targets)do
  if target.id~=a.id and M.castCanHit(target,attack.id) and not attack.hit[target.id] and target.hp>0 then
   local t=M.circleSweep(x,y,dx,dy,target.x+target.hurtX,target.y+target.hurtY,target.hurtRadius+p.radius)
   local contact=t and (not wall or t<wall)
   if p.contact_half_angle then
    local tx,ty=target.x+target.hurtX-x,target.y+target.hurtY-y
    contact=Shapes.touchesSector(tx,ty,d[1],d[2],reach,math.rad(p.contact_half_angle),target.hurtRadius+p.radius)
      and not M.wallTime(world,x,y,tx,ty,0,-a.emitterY)
   end
   local sub=target.substitute
   if sub and not attack.hit[target.id] then
    local subX,subY=sub.x+sub.hurtX-x,sub.y+sub.hurtY-y
    if Shapes.touchesSector(subX,subY,d[1],d[2],reach,math.rad(p.contact_half_angle or 0),sub.hurtRadius+p.radius)
      and not M.wallTime(world,x,y,subX,subY,0,-a.emitterY)
      and (not contact or subX*d[1]+subY*d[2]<=(target.x+target.hurtX-x)*d[1]+(target.y+target.hurtY-y)*d[2]) then
     if attack.nearMisses then attack.nearMisses[target]=false end
     world.damageSubstitute(a,sub,recipe,attack,1)
     if p.kind=='melee' then attack.approachEligible=false end
     attack.hit[target.id]=true;contacted=true;contact=false;attack.hadHit=true
    end
   end
   if contact and M.dodgeInvulnerable(world,target)then
    if world.onDodgeEvade then world.onDodgeEvade(target,a,recipe,attack)end
   elseif contact and target.invulnerable<=0 then
    attack.hit[target.id]=true -- One accuracy roll per contact window, not one per simulation tick.
    if M.hit(world,a,target,recipe,target.x+target.hurtX,target.y+target.hurtY,attack)then attack.hadHit=true end
    contacted=true -- Finish this pulse against every overlapping body.
   end
  end
  if contacted and p.revision=='extreme_speed' then break end
 end
 if contacted then attack.spentContact=true;return end
 if obstacle and world.hitObstacle then
  world.hitObstacle(obstacle,recipe,attack)
  attack.spentContact,attack.hadHit=true,true
 end
end
local function pullIntoGust(world,p,tune,dt,groundOffset)
 for _,foe in ipairs(world.actors) do
  if M.castCanHit(foe,p.attack and p.attack.id) and M.hostile(p.caster or world.actors[p.owner],foe) and not foe.withdrawn and foe.hp>0 and B.phaseAmount(foe)<1
      and not M.dodgeInvulnerable(world,foe) and not foe.statuses.protect then
   local dx,dy=p.x-foe.x-foe.hurtX,p.y-foe.y-foe.hurtY
   local distance=length(dx,dy)
   local edge=math.max(0,distance-foe.hurtRadius)
   if distance>0 and edge<tune.suction_radius and not M.wallTime(world,p.x,p.y,-dx,-dy,0,groundOffset) then
    local travel=math.min(distance,tune.suction_speed*dt*(1-edge/tune.suction_radius))
    M.sweepBody(world,foe,dx*travel/distance,dy*travel/distance,false)
   end
  end
 end
end
-- Voluntary input through the start of a cast. Hit resolution, releases
-- and passive effects remain in step, outside any local pose prediction.
function M.stepControl(world,a,input,dt)
 if input.dodge then M.dodge(world,a,input.mx,input.my)end
 if not a.attack and not a.dodge and not B.blocked(a,"attack",input.attack) then
  if M.lockedTarget(world,a) and not a.manualAim then M.faceTarget(world,a)
  elseif input.aimx then a.facing=M.facing(input.aimx-(a.x+a.emitterX),input.aimy-(a.y+a.emitterY),a.facing)
  elseif (input.mx or 0)~=0 or(input.my or 0)~=0 then a.facing=M.facing(input.mx or 0,input.my or 0,a.facing)end
  if input.attack then M.attack(world,a,input.attack,input.aimx,input.aimy,input)end
 end
 if a.dodge then advanceDodge(world,a,dt)
 elseif (not a.attack or B.config(world.library.moves[a.attack.key]).move_while_cast or B.phaseAmount(a)>=1) and a.hurt==0 and not B.blocked(a,"move") and a.dodgeRecovery==0 and not a.chargingHydro then
  local mx,my=input.mx or 0,input.my or 0
  if input.goal then local dx,dy=input.goal[1]-a.x,input.goal[2]-a.y;if length(dx,dy)>1 then mx,my=M.normalize(dx,dy)end end
  mx,my=M.normalize(mx,my)
  if mx~=0 or my~=0 then
   if a.statuses.confuse then mx,my=confusedWalk(world,a.statuses.confuse,mx,my,dt) end
   local x,y=a.x,a.y
   local slow=B.multiplier(a,"slow")*B.multiplier(a,"numb")*B.multiplier(a,"mist_slow")*B.multiplier(a,"curse_boost")
   local travel=a.speed*B.multiplier(a,"haste")*B.effectiveSlow(a,slow)*dt
   if a.attack and a.attack.phaseSpeed and B.phaseAmount(a)>=1 then travel=travel*a.attack.phaseSpeed end
   if world.movementScale then travel=travel*world.movementScale(a)end
   if world.walkSpeedScale then travel=travel*world.walkSpeedScale(a,mx,my)end
   local walkX,walkY=mx*travel,my*travel
   if world.walkVector then walkX,walkY=world.walkVector(a,walkX,walkY)end
   if a.attack then M.sweepBody(world,a,walkX,walkY)else M.move(world,a,walkX,walkY)end
   a.moveVX,a.moveVY=(a.x-x)/dt,(a.y-y)/dt
   a.moving=length(a.x-x,a.y-y)>.001
   a.voluntaryMotion=a.moving
   if a.moving and world.onWalkTravel then world.onWalkTravel(a,x,y) end
  end
 end
end
-- Compute steering once. Interceptions and ordinary impacts share the same sweep.
local function flight(world,p,tune,dt)
 local committed = tune.revision == 'shock_wave' and p.age >= .35
 if committed then p.speed = 180 end
 local guided=M.guidedTarget(world,p)
 if (guided or tune.turn_degrees and not committed) and not p.grounded and not p.returnLeg then
  local target=guided or p.returnTarget or M.target(world,p.caster or world.actors[p.owner])
  local point=not guided and p.tFollowPoint
  if point or target and M.castCanHit(target,p.attack and p.attack.id) and B.trackable(target) then
   local aim=point or target.substitute or target
   local tx,ty=aim.x+(point and 0 or aim.hurtX),aim.y+(point and 0 or aim.hurtY)
   local rate=math.max(tune.turn_degrees or 0,guided and 100 or 0)
   p.dx,p.dy=Shapes.turn(p.dx,p.dy,tx-p.x,ty-p.y,math.rad(rate)*dt)
   p.facing=M.facing(p.dx,p.dy)
  end
 end
 local reach=p.range or tune.range
 local travel=p.grounded and 0 or math.min((p.speed or tune.speed)*dt,reach-p.distance)
 local dx,dy=p.dx*travel,p.dy*travel
 if p.curvature then
  -- Constant sideways acceleration at fixed speed. Sweep the midpoint
  -- heading for this step and carry the final heading into the next one.
  local turn=p.curvature*travel
  dx,dy=Shapes.rotate(dx,dy,turn*.5)
  p.dx,p.dy=Shapes.rotate(p.dx,p.dy,turn)
  p.facing=M.facing(p.dx,p.dy)
 end
 return dx,dy,travel,reach
end

local function shotContact(world,p,recipe,tune,dx,dy,groundOffset,preview)
 -- Terrain stops the center ray. Pokémon contact uses the full shot radius.
 local hitTime,obstacle,victim
 if not tune.through_walls then hitTime,obstacle=M.wallTime(world,p.x,p.y,dx,dy,0,groundOffset)end
 for _,target in ipairs(world.actors)do
  if target.id~=p.owner and M.castCanHit(target,p.attack and p.attack.id) and target.hp>0 and not target.withdrawn and B.phaseAmount(target)<1 and not (p.legHits and p.legHits[target]) then
   local t=M.circleSweep(p.x,p.y,dx,dy,target.x+target.hurtX,target.y+target.hurtY,(p.radius or tune.radius)+target.hurtRadius)
   if t and(not hitTime or t<hitTime)then
    if M.dodgeInvulnerable(world,target)then
     if not preview and world.onDodgeEvade then world.onDodgeEvade(target,p.caster or world.actors[p.owner],recipe,p.attack)end
    else hitTime=t;victim=target end
   end
  end
 end
 local decoy
 for _,actor in ipairs(world.actors) do
  local sub=actor.substitute
  if sub and actor.id~=p.owner and M.castCanHit(actor,p.attack and p.attack.id) and actor.hp>0 and not actor.withdrawn and not (p.legHits and p.legHits[sub]) then
   local t=M.circleSweep(p.x,p.y,dx,dy,sub.x+sub.hurtX,sub.y+sub.hurtY,(p.radius or tune.radius)+sub.hurtRadius)
   if t and (not hitTime or t<hitTime or victim and t==hitTime) then hitTime,decoy,victim=t,sub,nil end
  end
 end
 return hitTime,obstacle,victim,decoy
end

-- Only build paths when shots from different owners are in flight.
local function interceptions(world,dt)
 if not world.clashShots or #world.projectiles<2 then return end
 local first=world.projectiles[1].owner
 local paths
 for _,p in ipairs(world.projectiles)do
  if p.owner~=first then paths={};break end
 end
 if not paths then return end
 for _,p in ipairs(world.projectiles)do
  if not p.grounded and not p.ended and not p.pWave then
   local recipe=world.library.moves[p.key]
   local tune=B.config(recipe)
   local dx,dy,travel,reach=flight(world,p,tune,dt)
   paths[p]={dx=dx,dy=dy,travel=travel,reach=reach,recipe=recipe,tune=tune,offset=M.projectileGroundOffset(world,p)}
  end
 end
 world.clashShots(paths,shotContact)
 return paths
end

function M.step(world,dt,inputs)
 world.stepInputs=inputs -- Instantaneous shoves use the defender's input from this tick.
 -- Resolve group hits as one simulation tick, so an area attack cannot end
 -- the battle before its remaining contacts solely because of actor order.
 local groupTick=#world.actors>2
 if groupTick then M.beginOutcome(world)end
 world.time=world.time+dt
 if world.shake then world.shake.remaining=world.shake.remaining-dt;if world.shake.remaining<=0 then world.shake=nil end end
 if world.weather then world.weather.remaining=world.weather.remaining-dt;if world.weather.remaining<=0 then world.weather=nil end end
 for _,a in ipairs(world.actors)do
  a.moveVX,a.moveVY=0,0 -- Voluntary, collision-resolved walking; excludes pushes and attack lunges.
  if a.forecast then a.forecast=a.forecast-dt;if a.forecast<=0 then a.forecast=nil end end
  a.age=a.age+dt;a.hurt=math.max(0,a.hurt-dt/(a.controlLossScale or 1));a.invulnerable=math.max(0,a.invulnerable-dt)
  a.dodgeCooldown=math.max(0,a.dodgeCooldown-dt);a.dodgeRecovery=math.max(0,a.dodgeRecovery-dt)
  local wasSleeping=a.sleep>0
  a.sleep=math.max(0,a.sleep-dt);a.weaken=math.max(0,a.weaken-dt)
  B.tick(a,dt,world,M)
  if wasSleeping and a.sleep==0 then a.age=0;B.wake(a)end
  if a.koAge then a.koAge=a.koAge+dt end
  for key,t in pairs(a.cooldowns)do a.cooldowns[key]=math.max(0,t-dt)end
  local input=inputs[a.id]or{};a.moving=false;a.voluntaryMotion=false
  if world.beforeActorStep then world.beforeActorStep(a,input,dt) end
  M.lockedTarget(world,a)
  if a.knockback then
   advanceKnockback(world,a,dt,input)
  elseif a.hp>0 and not world.winner then
   M.stepControl(world,a,input,dt)
  end
 end
 for _,actor in ipairs(world.actors) do
  actor.lastWalkVX,actor.lastWalkVY=actor.moveVX,actor.moveVY
  actor.hasteTrail=math.max(0,(actor.hasteTrail or 0)-dt)
  if actor.statuses.haste and actor.moving and not actor.dodge and actor.hasteTrail==0 then
   actor.hasteTrail=.075
   world.trails[#world.trails+1]={species=actor.species,unownForm=actor.unownForm,shiny=actor.shiny,x=actor.x,y=actor.y,facing=actor.facing,poseAge=actor.age,age=0,mistyScale=actor.mistyScale or 1}
  end
 end
 -- Ground footprints stay distinct even while the visuals extend beyond them.
 for i,a in ipairs(world.actors)do for j=i+1,#world.actors do local b=world.actors[j]
  if a.hp>0 and b.hp>0 and not a.withdrawn and not b.withdrawn and not passingThrough(world,a,b) then separateFootprints(world,a,b)end
 end end
 local strikes,windups
 for _,a in ipairs(world.actors)do
  local attack=a.attack
  if attack and a.hp>0 then
   local oldAge=attack.age
   local startupDt=attack.startupRate and math.min(dt,math.max(0,attack.release-oldAge)/attack.startupRate) or 0
   attack.age=oldAge+dt+startupDt*((attack.startupRate or 1)-1);local recipe=world.library.moves[attack.key]
   local tune=B.config(recipe)
   if tune.tracking_commit then
    -- Vines are still winding out after their body release cue; their actual
    -- contact is the final snap. Commit shortly before that contact instead.
    local contactAt=attack.release+(tune.vine_extend or 0)
    local available=math.max(0,math.min(dt,contactAt-tune.tracking_commit-oldAge))
    local input=inputs[a.id] or {}
    local foe=attack.assistTarget and world.actors[attack.assistTarget]
    local tracking=foe and B.trackable(foe) and not a.manualAim and (a.id~=1 or a.lockTarget==foe.id)
    if available>0 then
     local tx,ty
     local manual=a.manualAim or (a.id==1 and not a.lockTarget)
     if manual then
      if input.aimx then tx,ty=input.aimx-a.x-a.emitterX,input.aimy-a.y-a.emitterY end
     elseif tracking then local aim=foe.substitute or foe;tx,ty=aim.x+aim.hurtX-a.x-a.emitterX,aim.y+aim.hurtY-a.y-a.emitterY end
     if tx and (tx~=0 or ty~=0) then
      tx,ty=M.aimDirection(a,tx,ty)
      if manual then attack.dx,attack.dy=tx,ty
      else attack.dx,attack.dy=Shapes.turn(attack.dx,attack.dy,tx,ty,math.rad(tune.tracking_turn)*available) end
      attack.facing=M.facing(attack.dx,attack.dy,attack.facing);a.facing=attack.facing
     end
    end
    if attack.approachEligible and tracking and not B.blocked(a,"move") and (tune.approach_step or 0)>0 then
     local used=math.max(0,math.min(attack.age-attack.release,tune.approach_seconds)-math.max(0,oldAge-attack.release))
     if used>0 then
      local travel=tune.approach_step*used/tune.approach_seconds
      -- A convergence move must not step past its ideal contact distance:
      -- otherwise assistance pushes the sweet spot behind a wall-backed foe.
      if tune.kind=='vines' then
       local tx,ty=foe.x+foe.hurtX-a.x-a.emitterX,foe.y+foe.hurtY-a.y-a.emitterY
       travel=math.min(travel,math.max(0,tx*attack.dx+ty*attack.dy-tune.range))
      end
      if tune.min_range then
       -- Assistance cannot pull a valid minimum-range attack into its own
       -- dead zone. This conservative cap also works for off-axis targets.
       local tx,ty=foe.x+foe.hurtX-a.x-a.emitterX,foe.y+foe.hurtY-a.y-a.emitterY
       travel=math.min(travel,math.max(0,length(tx,ty)-tune.min_range))
      end
      M.sweepBody(world,a,attack.dx*travel,attack.dy*travel,true)
     end
    end
   end
   if B.config(recipe).channel and world.stepChannel then world.stepChannel(a,attack,recipe) end
   if not attack.released and attack.age>=attack.release then attack.released=true;attack.shots=1;B.release(world,a,attack,recipe,M)end
   local tune=B.config(recipe)
   local lungeSeconds=attack.counterLunge and .14 or tune.lunge_seconds
   local lungeDistance=attack.lungeDistance or (attack.counterLunge and 30 or tune.lunge_distance)
   local active,count,interval=Shapes.contactTiming(world,attack,tune)
   local elapsed=attack.age-attack.release
   if tune.kind=='projectile'and not tune.channel and a.attack==attack and attack.released and not world.winner then
    while attack.shots<count and elapsed>=attack.shots*interval do
     B.projectile(world,a,attack,recipe,M,attack.shots+1)
     attack.shots=attack.shots+1
    end
   end
   local contactMove=a.attack==attack and not world.winner and (tune.kind=='melee' or tune.kind=='beam') and not (tune.channel or tune.cone_degrees or tune.stream_seconds)
   local clashable=world.clashStrikes and tune.kind=='melee' and count==1 and not tune.no_damage
   if contactMove and elapsed>=0 then
    if lungeDistance and elapsed-dt<lungeSeconds then
     local used=math.max(0,math.min(elapsed,lungeSeconds)-math.max(0,elapsed-dt))
     local travel=lungeDistance/lungeSeconds*used
     attack.remainingLunge=lungeDistance*math.max(0,1-elapsed/lungeSeconds)
     local fromX,fromY=a.x,a.y
     M.sweepBody(world,a,attack.dx*travel,attack.dy*travel,true)
     if attack.onLungeTravel and (fromX~=a.x or fromY~=a.y) then
      attack.onLungeTravel(fromX,fromY)
     end
    end
    local pulse=math.floor(elapsed/interval)
    if pulse<count and elapsed-pulse*interval<active then
     if attack.pulse~=pulse then attack.pulse=pulse;attack.hit={};attack.spentContact=nil end
     if world.observeMelee then world.observeMelee(a,attack) end
     if not (world.customMelee and world.customMelee(a,attack,recipe)) and not attack.spentContact then
      -- Resolve active strikes together, after both fighters have lunged.
      if clashable then
       strikes=strikes or {}
       strikes[#strikes+1]={actor=a,cast=attack,recipe=recipe,tune=tune}
      else melee(world,a,attack,recipe) end
     end
    end
   elseif contactMove and clashable and world.clashGrace and not attack.released and not attack.spentContact
       and -elapsed<=world.clashGrace*(attack.startupRate or 1)+1e-9 then
    -- Compare in combat time, including accelerated startup. Keep windups
    -- separate so they cannot lunge, trigger release hooks or deal damage.
    windups=windups or {}
    windups[#windups+1]={actor=a,cast=attack,recipe=recipe,tune=tune}
   end
   local endsAt=math.max(attack.bodyEnd or 0,attack.release+(count-1)*interval+math.max(active,tune.lunge_seconds or 0)+tune.recovery)
   if tune.lunge_return_seconds and a.attack==attack and not world.winner then
    local turnAt=math.max(active,lungeSeconds)
    local used=math.max(0,math.min(elapsed-turnAt,tune.lunge_return_seconds)-math.max(0,elapsed-dt-turnAt))
    if used>0 then
     local dx,dy=attack.originX-a.x,attack.originY-a.y
     local distance=length(dx,dy)
     if distance>0 then
      local fraction=math.min(1,lungeDistance*used/(tune.lunge_return_seconds*distance))
      M.sweepBody(world,a,dx*fraction,dy*fraction,true)
     end
    end
    endsAt=math.max(endsAt,attack.release+turnAt+tune.lunge_return_seconds)
   end
   if world.attackEndTime then endsAt=world.attackEndTime(a,attack,recipe,endsAt)end
   if attack.age>=endsAt then
    if tune.kind=='melee' and a.attack==attack and not world.winner and world.finishMelee then world.finishMelee(a,attack) end
    if tune.kind=='melee' and not attack.hadHit then M.event(world,'miss',a,'Miss')end
    a.attack=nil;a.age=0
   end
  end
 end
 if strikes then
  if #strikes>1 or windups then world.clashStrikes(strikes,windups) end
  for _,strike in ipairs(strikes)do
   local a=strike.actor
   if a.hp>0 and a.attack==strike.cast and not world.winner then melee(world,a,strike.cast,strike.recipe) end
  end
 end
 if world.stepRevisions then world.stepRevisions(dt) end
 if world.stepVines then world.stepVines(dt) end
 if world.stepElectric then world.stepElectric(dt) end
 local paths=interceptions(world,dt)
 for i=#world.projectiles,1,-1 do
  local p=world.projectiles[i];local recipe=world.library.moves[p.key];local tune=B.config(recipe)
  local handled,finished
  if world.stepProjectile then handled,finished=world.stepProjectile(p,recipe,dt)end
  if handled then
   if finished then table.remove(world.projectiles,i)end
  else
  local path=paths and paths[p]
  local dx,dy,travel,reach
  if path then dx,dy,travel,reach=path.dx,path.dy,path.travel,path.reach
  else dx,dy,travel,reach=flight(world,p,tune,dt) end
  local groundOffset=M.projectileGroundOffset(world,p)
  if tune.suction_radius then pullIntoGust(world,p,tune,dt,groundOffset) end
  local hitTime,obstacle,victim,decoy=shotContact(world,p,recipe,tune,dx,dy,groundOffset)
  if p.onTravel and travel>0 then
   local fraction=hitTime or 1
   p:onTravel(dx*fraction,dy*fraction,travel*fraction,reach,groundOffset)
  end
  p.age=p.age+dt;p.distance=p.distance+travel
  if hitTime then
   p.x=p.x+dx*hitTime;p.y=p.y+dy*hitTime
   local connected,reflected=false,false
   if decoy then
    world.damageSubstitute(p.caster or world.actors[p.owner],decoy,recipe,p.attack,p.shot)
    connected=true
   elseif victim then
    connected,reflected=M.hit(world,p.caster or world.actors[p.owner],victim,recipe,p.x,p.y,p.attack,p.shot,p.dx,p.dy,
     {distance=p.distance-travel+travel*hitTime,range=reach,projectile=true,shotObject=p})
    if not connected and not reflected and tune.expire_impact then M.effect(world,tune.impact,p.x,p.y,p.facing,nil,tune.impact_speed) end
   else
    if obstacle and world.hitObstacle then world.hitObstacle(obstacle,recipe,p.attack,p.shot) end
    local fx=M.effect(world,tune.impact,p.x,p.y,p.facing,nil,tune.impact_speed)
    if fx then fx.impactKey=p.key end
    M.event(world,'blocked',world.actors[p.owner],'Blocked')
   end
   if not reflected and p.legHits and (victim or decoy) then
    p.legHits[victim or decoy]=true
    p.distance=p.distance-travel*(1-hitTime)
    p.hitOnFlight=p.hitOnFlight or connected
   elseif not reflected then
    M.endProjectile(world,p,recipe,(victim or decoy) and 'contact'or 'terrain',victim,connected,obstacle)
    table.remove(world.projectiles,i)
   end
  elseif tune.ground_seconds and p.distance>=reach and (p.grounded or 0)<tune.ground_seconds then
   p.x=p.x+dx;p.y=p.y+dy;p.grounded=(p.grounded or 0)+dt
  elseif p.legHits and not p.returnLeg and p.distance>=reach then
   p.x,p.y=p.x+dx,p.y+dy
   p.dx,p.dy=-p.dx,-p.dy
   p.facing=M.facing(p.dx,p.dy)
   p.distance,p.legHits,p.returnLeg=0,{},true
  elseif p.distance>=reach then
   p.x,p.y=p.x+dx,p.y+dy
   if tune.expire_impact then M.effect(world,tune.impact,p.x,p.y,p.facing,nil,tune.impact_speed) end
   M.endProjectile(world,p,recipe,'expiry')
   if not p.hitOnFlight then M.event(world,'miss',world.actors[p.owner],'Miss') end
   table.remove(world.projectiles,i)
  else p.x=p.x+dx;p.y=p.y+dy end
  end -- Opt-in custom projectile step; generic path unchanged otherwise.
 end
 for i=#world.effects,1,-1 do
  local e=world.effects[i];e.age=e.age+dt
  if e.attached then e.x,e.y=e.attached.x+e.offsetX,e.attached.y+e.offsetY end
  if e.age>=e.duration then table.remove(world.effects,i)end
 end
 for i=#world.trails,1,-1 do local trail=world.trails[i];trail.age=trail.age+dt;if trail.age>=world.rules.dodge.trail_lifetime then table.remove(world.trails,i)end end
 for _,beam in ipairs(world.beams)do Shapes.stepBeam(world,beam,dt,M)end
 for _,burst in ipairs(world.bursts)do Shapes.stepRing(world,burst,dt,M)end
 for _,list in ipairs({world.beams,world.bursts})do for i=#list,1,-1 do local e=list[i];e.age=e.age+dt;if e.age>=e.duration then table.remove(list,i)end end end
 for _,actor in ipairs(world.actors)do restorePhaseLock(world,actor);M.faceTarget(world,actor)end
 if world.afterStep then world.afterStep(dt) end
 if groupTick then M.endOutcome(world)end
 world.stepInputs=nil
end
function M.ai(world,id)
 local a=world.actors[id];local target=M.target(world,a)
 if a.hp<=0 or world.winner then return {}end
 local dx,dy=target.x-a.x,target.y-a.y;local distance=length(dx,dy)
 local input={aimx=target.x,aimy=target.y+target.hurtY}
 local reach=20
 local closestValid=math.huge
 for _,key in ipairs(a.moves)do local recipe=world.library.moves[key];local tune=B.config(recipe);reach=math.max(reach,tune.range)
  if tune.kind~='self' then closestValid=math.min(closestValid,tune.min_range or 0)end
  local useful=B.useful(a,target,tune)
  if (not input.attack or tune.kind=="self") and useful and (tune.kind=="self" or distance<=tune.range+target.hurtRadius) and distance>=(tune.min_range or 0) and(a.cooldowns[key]or 0)<=0 then input.attack=key end
 end
 local preferred=clamp(reach*.65,20,78)
 if closestValid<math.huge and distance<closestValid then input.mx,input.my=M.normalize(-dx,-dy)
 elseif distance>preferred then input.mx,input.my=M.normalize(dx,dy)
 elseif distance<math.max(18,preferred*.5)then input.mx,input.my=M.normalize(-dx,-dy)
 else local sign=math.sin(world.time*.8)>0 and 1 or -1;input.mx,input.my=M.normalize(-dy*sign,dx*sign)end
 -- Local obstacle avoidance for this small arena, not a general pathfinder.
 if input.mx and M.wallTime(world,a.x,a.y,input.mx*20,input.my*20,a.r)then input.mx,input.my=-input.my,input.mx end
 return input
end
return M
