return function(kernel,Stamina)
 local Sim,B=kernel.sim,kernel.behaviors
 local buttons={'leftshoulder','rightshoulder','triggerleft','triggerright'}
 local C={}
 function C.held(s,a,key)
  for slot,move in pairs(a.moves) do
   if move==key and (a.unionHeld or s.held)[buttons[slot]] then return true end
  end
  return false
 end
 function C.aim(s,a,cast)
   local target=Sim.target(s.world,a)
   local dx,dy
   if a.id~=1 and a.manualAim then
    if a.aiAim then dx,dy=a.aiAim.x-a.x-a.emitterX,a.aiAim.y-a.y-a.emitterY end
   elseif a.id==1 and (a.manualAim or not a.lockTarget) then dx,dy=s.ax,s.ay
   elseif Sim.trackable(target) then
    local aim=target.substitute or target
    dx,dy=aim.x+aim.hurtX-a.x-a.emitterX,aim.y+aim.hurtY-a.y-a.emitterY
   end
   if not dx then return end
   dx,dy=Sim.aimDirection(a,dx,dy)
   cast.dx,cast.dy=dx,dy;cast.facing=Sim.facing(dx,dy);a.facing=cast.facing
 end
 function C.step(s,a,cast,recipe)
  local tune=Sim.config(recipe)
  cast.shots=cast.shots or 0
  cast.released=true -- The channel emits its own individually paid projectiles.
  if cast.channelStopped then return end
  local scale=s.world.upkeepScale and s.world.upkeepScale(a,cast,recipe) or cast.costScale or 1
  local held=a.id~=1 and cast.age<cast.release+1.2 and a.stamina>=tune.pulse_cost*scale+(a.aiReserve or 0)
  if a.id~=1 and a.tacticalControlled then held=a.aiChannelHeld==true end
  if a.id==1 or a.unionHeld then held=C.held(s,a,cast.key) end
  local function stop()
   cast.channelStopped=true
   cast.channelStoppedAt=cast.age
   local remaining=0
   for _,clip in ipairs(s.world.library.bodies[tostring(a.species)].clips) do
    if clip.id==recipe.body_clip then
     local secondsPerTick=s.world.library.timebase.seconds_per_tick
     local poseAge=kernel.poses.channelBodyAge(cast,recipe,secondsPerTick,a.facing)
     remaining=math.max(0,clip.directions[a.facing+1].duration_ticks*secondsPerTick-poseAge)/(tune.body_speed or 1)
     break
    end
   end
   cast.bodyEnd=cast.age+math.max(tune.recovery,remaining/(tune.post_release_speed or 1))
   a.cooldowns[cast.key]=tune.cooldown+(cast.grudgeDelay or 0)
  end
  -- An accepted tap commits to one paid shot. Holding extends the stream;
  -- releasing before the firing cue must not silently cancel the whole move.
  if not held and cast.shots>0 then stop();return end
  if tune.revision=="aurora" or a.statuses.confuse then C.aim(s,a,cast) end
  cast.bodyEnd=math.huge
  cast.nextPulse=cast.nextPulse or cast.release
  while cast.age>=cast.nextPulse do
   local pulseCost=math.max(1,tune.pulse_cost-(cast.encorePulseDiscount or 0))*scale
   if not Stamina.spend(a,pulseCost) then stop();return end
   cast.encorePulseDiscount=nil
   if cast.shots==0 and s.world.onAttackReleased then s.world.onAttackReleased(a,cast,recipe)end
   C.aim(s,a,cast)
   cast.shots=(cast.shots or 0)+1
   if s.world.channelRevision and s.world.channelRevision(a,cast,recipe) then
   else B.projectile(s.world,a,cast,recipe,Sim,cast.shots) end
   if s.world.onChannelPulse then s.world.onChannelPulse(a,cast,recipe) end
   cast.nextPulse=cast.nextPulse+tune.pulse_interval
   if not held then stop();return end
  end
 end
 return C
end
