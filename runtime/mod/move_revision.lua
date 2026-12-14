return function(K,Stamina,Channel)
 local S,B=K.sim,K.behaviors
 local R={}
 local function cloud(w,emitter)
  local a=emitter.owner
  w.mistClouds[#w.mistClouds+1]={x=a.x,y=a.y,owner=a,age=0,born=w.time,duration=6.5,radius=34,effect=emitter.effect,facing=a.facing,statsSuppressed=emitter.statsSuppressed}
 end
 -- Angular history is sampled at combat ticks, never render frames. The
 -- afterimage is cosmetic: damage stays on the current laser ray.
 function R.sweep(w,link,t)
  local a,c=link.owner,link.cast
  local angle=math.atan2(c.dy,c.dx)
  local h=c.auroraAngles or {angle,angle,angle}
  h[3],h[2],h[1]=h[2],h[1],angle;c.auroraAngles=h
  link.dx,link.dy=c.dx,c.dy;link.angle,link.trailingAngle=angle,h[3]
  local delta=(angle-h[3]+math.pi)%(2*math.pi)-math.pi
  local steps=math.max(1,math.ceil(math.abs(delta)/.025))
  local x,y=a.x+a.emitterX,a.y+a.emitterY
  local points={}
  for i=0,steps do
   local progress=i/steps;local theta=h[3]+delta*progress
   local dx,dy=math.cos(theta),math.sin(theta)
   local wall=S.wallTime(w,x,y,dx*t.range,dy*t.range,t.radius,-a.emitterY)
   local length=t.range*(wall or 1)
   points[#points+1]={x=dx*length,y=dy*length,alpha=.45*progress^1.5}
  end
  link.sector=points;link.delta=delta
  local wall=S.wallTime(w,x,y,c.dx*t.range,c.dy*t.range,t.radius,-a.emitterY)
  link.length=t.range*(wall or 1)
 end
 local function status(a,key,duration,mult) a.statuses[key]={remaining=duration,multiplier=mult or 1,elapsed=0,ticks=0} end
 local function distance(a,b) local x,y=b.x+b.hurtX-a.x-a.emitterX,b.y+b.hurtY-a.y-a.emitterY;return math.sqrt(x*x+y*y),x,y end
 local function chargeField(t)return t.revision=='solar' and 'solarCharge' or 'hydroCharge'end
 local triStatuses={
  {status='burn',status_duration=5,status_chance=.2},
  {status='freeze',status_duration=1,status_chance=.2,freeze_override=true},
  {status='numb',status_duration=4,status_chance=.2,status_multiplier=.7},
 }
 function R.attach(s)
  local w=s.world;w.mistClouds={};w.mistEmitters={};w.links={}
  w.beforeAttack=function(a,key)
   local r=w.library.moves[key];local t=B.config(r)
   if t.revision~='hydro' and t.revision~='solar' then a.chargingHydro=nil;return false end
   if a.hydroFiring then return false end
   if a.chargingHydro and a.chargingHydro.key==key then return true end
   a.chargingHydro=nil
   local power=a[chargeField(t)] or 0
   local charge={key=key,age=0}
   if w.onStoredChargeStart then w.onStoredChargeStart(a,charge,r) end
   if power>=1-1e-7 then R.fire(s,a,key,power) else a.chargingHydro=charge end
   return true
  end
  w.releaseRevision=function(a,c,r)
   local t=B.config(r)
   if t.revision=='moon' then
    local roll=math.min(4,math.floor(B.random(w)*4)+1)
    if roll==1 then B.heal(a,a.maxHP*.25)
    elseif roll==2 then status(a,'haste',5,1.25)
    elseif roll==3 then status(a,'moon_guard',5)
    else status(a,'moon_stamina',5) end
    c.moonOutcome=roll;S.effect(w,t.impact,a.x+a.hurtX,a.y+a.hurtY,c.facing,nil,t.impact_speed)
    S.event(w,'self',a,({'Moonlight: heal','Moonlight: speed','Moonlight: defenses','Moonlight: stamina'})[roll]);return true
   elseif t.revision=='mist' then
    local emitter={owner=a,effect=t.impact,start=w.time,nextIndex=1}
    w.mistEmitters[a.id]=emitter;cloud(w,emitter)
    -- Once activated, the trail is independent of the cast: walking,
    -- attacking and being hit do not incur further payments or restart it.
    c.bodyEnd=0
    return true
   end
  end
  -- A single contact breaks the whole wave. Give adjacent rays a brief
  -- follow-through, then land them together even with effects disabled.
  local ended=w.onProjectileEnded
  w.onProjectileEnded=function(owner,p,r,reason,victim,connected,obstacle)
   if connected and p.water and not p.attack.hydroImpactAt then
    p.attack.hydroImpactAt=w.time
   end
   if ended then ended(owner,p,r,reason,victim,connected,obstacle) end
  end
  local step=w.stepProjectile
  w.stepProjectile=function(p,r,dt)
   local impact=p.water and p.attack.hydroImpactAt
   if impact and w.time-impact>=.08 then
    S.endProjectile(w,p,r,'expiry')
    return true,true
   end
   if step then return step(p,r,dt) end
  end
  w.beforeHit=function(a,b,r,c,shot)
   if B.config(r).revision=='hydro' and c.hydroHits and c.hydroHits[b] then return false end
  end
  w.afterHit=function(a,b,r,c,damage,shot)
   local t=B.config(r)
   if t.shared_volley_damage or t.revision=='volley' or t.revision=='bubbles' or t.revision=='tri_attack' then b.rapidCast=c end
   if t.revision=='tri_attack' and damage>0 and triStatuses[shot] then
    B.status(b,triStatuses[shot],w,a,c.thawedOnContact)
   end
   if t.revision=='hydro' then
    c.hydroHits=c.hydroHits or {};c.hydroHits[b]=true
    if damage>0 and not S.startupArmored(w,b) then b.hurt=math.max(b.hurt,.15+.65*(c.hydroPower or 0)) end

   elseif t.revision=='aurora' and damage>0 then
    local n=math.min(5,(b.auroraStacks or 0)+1);b.auroraStacks=n
    B.status(b,{status='slow',status_duration=3,status_multiplier=1-.1*n},w,a)
   end
  end
  w.afterStatus=function(a,b,r,c,applied)
   local t=B.config(r)
   if t.revision=='poison' and applied then S.effect(w,t.area_effect,b.x+b.hurtX,b.y+b.hurtY,c.facing,b,t.impact_speed) end
  end
  w.hitPush=function(a,b,r,c,shot)
   local t=B.config(r)
   -- After the shared field push adjustment this is 5–31.25 pixels.
   if t.revision=='hydro' then return 2+17.5*(c.hydroPower or 0) end
   if t.revision=='comet' then return (shot==3 and 8) or ((c.pulse or 0)==1 and 20 or 0) end
  end
  w.customMelee=function(a,c,r)
   if B.config(r).revision~='comet' or (c.pulse or 0)<2 then return false end
   if not c.shockwave then
    c.shockwave=true
    w.projectiles[#w.projectiles+1]={x=a.x+a.emitterX,y=a.y+a.emitterY,dx=c.dx,dy=c.dy,owner=a.id,caster=a,key=c.key,facing=c.facing,age=0,distance=0,attack=c,shot=3,range=60,speed=200,radius=7,shockwave=true,groundOffset=-a.emitterY,groundLift=a.hurtY~=nil and(-a.hurtY-3)or nil}
   end
   return true
  end
  w.channelRevision=function(a,c,r)
   local t=B.config(r);if t.revision~='drain' and t.revision~='aurora' then return false end
   local b=S.target(w,a);local d,x,y=distance(a,b);local valid=S.trackable(b)
   local wall=S.wallTime(w,a.x+a.emitterX,a.y+a.emitterY,c.dx*t.range,c.dy*t.range,t.radius,-a.emitterY)
   local candidates=t.revision=='drain' and {b}or w.actors
   for _,target in ipairs(candidates)do if target~=a and S.trackable(target)then
    local d,x,y=distance(a,target)
    local along=x*c.dx+y*c.dy;local side=math.abs(x*c.dy-y*c.dx)
    local hit=t.revision=='drain'and d<=t.range or t.revision=='aurora'and along>=0 and along<=t.range and side<=t.radius+target.hurtRadius
    hit=hit and not S.wallTime(w,a.x+a.emitterX,a.y+a.emitterY,x,y,0,-a.emitterY)
    if t.revision=='drain'then valid=hit end
    if hit then S.hit(w,a,target,r,target.x+target.hurtX,target.y+target.hurtY,c,c.shots)end
   end end
   w.links[a.id]={owner=a,target=t.revision=='drain' and valid and b or nil,kind=t.revision,dx=c.dx,dy=c.dy,length=t.range*(wall or 1),remaining=t.pulse_interval+.02,cast=c}
   return true
  end
  w.stepRevisions=function(dt)
   for _,a in ipairs(w.actors)do
    if not a.statuses.slow then a.auroraStacks=0 end
    a.statuses.mist_power=nil;a.statuses.mist_slow=nil
    local charge=a.chargingHydro
    if charge then
     local field=chargeField(B.config(w.library.moves[charge.key]))
     if a.hp<=0 or a.hurt>0 or B.blocked(a,'attack') then B.interrupt(a)
     elseif a.dodge then a.chargingHydro=nil
     else
      charge.age=charge.age+dt
      local held=a.id~=1 and not a.unionHeld or Channel.held(s,a,charge.key)
      if a.id~=1 and (a.tacticalControlled or charge.tactical) then
       held=a.aiChargeHeld==true
       if not a.tacticalControlled and charge.age<.18 then held=true end
      end
      if charge.age<0 then
       if not held then charge.qReleaseAfterDelay=true end
      elseif charge.qReleaseAfterDelay then
       a.chargingHydro=nil;R.fire(s,a,charge.key,a[field] or 0)
      elseif not held then
       a.chargingHydro=nil
       if charge.age<.18 then R.fire(s,a,charge.key,a[field] or 0) end
      elseif charge.age>=(charge.chargeStart or .18) then
       local rate=(charge.startupRate or 1)/2
       local costPerSecond=20*(w.upkeepScale and w.upkeepScale(a,charge,w.library.moves[charge.key]) or charge.costScale or 1)
       local used=math.min(dt,(1-(a[field] or 0))/rate,(a.stamina or 0)/costPerSecond)
       Stamina.spend(a,used*costPerSecond)
       charge.staminaPaid=(charge.staminaPaid or 0)+used*costPerSecond
       a[field]=math.min(1,(a[field] or 0)+used*rate)
       if a[field]>=1-1e-7 then a[field]=1;a.chargingHydro=nil
       elseif used<dt-1e-7 then a.chargingHydro=nil end
      end
     end
    end
   end
   for id,emitter in pairs(w.mistEmitters)do
    local a=emitter.owner
    if a.hp<=0 or w.actors[id]~=a or a.withdrawn or w.winner then w.mistEmitters[id]=nil
    else
     while emitter.nextIndex<=8 and w.time-emitter.start+1e-8>=emitter.nextIndex*.25 do
      cloud(w,emitter);emitter.nextIndex=emitter.nextIndex+1
     end
     if emitter.nextIndex>8 then w.mistEmitters[id]=nil end
    end
   end
   for i=#w.mistClouds,1,-1 do
    local f=w.mistClouds[i];f.age=w.time-f.born
    if f.age+1e-8>=f.duration then table.remove(w.mistClouds,i)
    else
     for _,a in ipairs(w.actors)do
      if (a.x-f.x)^2+(a.y-f.y)^2<=f.radius*f.radius then
       if a==f.owner then
        if not f.statsSuppressed then status(a,'mist_power',.05)end
       else status(a,'mist_slow',.05*(a.negativeDurationScale or 1),.75) end
      end
     end
    end
   end
   for id,link in pairs(w.links)do
    link.remaining=link.remaining-dt
    if link.remaining<=0 or link.owner.attack~=link.cast or link.cast.channelStopped then w.links[id]=nil
    elseif link.kind=='aurora' then R.sweep(w,link,B.config(w.library.moves[link.cast.key])) end
   end
  end
 end
 function R.fire(s,a,key,power)
  a.chargingHydro=nil;a.hydroFiring=true
  local x,y
  if a.id~=1 and a.tacticalControlled then
   local direction=S.dirs[a.facing+1]
   x,y=a.x+a.emitterX+direction[1]*100,a.y+a.emitterY+direction[2]*100
   if a.aiAim then x,y=a.aiAim.x,a.aiAim.y end
  else
   local b=S.target(s.world,a);x,y=b.x+b.hurtX,b.y+b.hurtY
   if a.id~=1 and a.aiAim then x,y=a.aiAim.x,a.aiAim.y
   elseif a.id==1 and (a.manualAim or not a.lockTarget) then x,y=a.x+a.emitterX+s.ax*100,a.y+a.emitterY+s.ay*100 end
  end
  local ok=S.attack(s.world,a,key,x,y);a.hydroFiring=nil
  if ok and a.attack then
   local t=B.config(s.world.library.moves[key]);local c=a.attack
   if t.revision=='solar' then c.solarPower=power;c.bodyEnd=math.max(.45,(c.bodyEnd or 0)-c.release)
   else c.hydroPower=power end
   c.release=c.qStartupDelay or 0;c.bodyStart=c.qStartupDelay or 0;a[chargeField(t)]=0
  end
 end
 function R.hydro(s,a,c,r)
  if c.hydroFired or c.age<c.release then return end
  c.hydroFired=true;c.released=true;c.channelStopped=true;c.channelStoppedAt=c.age
  c.bodyEnd=c.age+.45;local t=B.config(r);local p=c.hydroPower or 0
  local n=3+math.floor(p*12)
  if s.world.onAttackReleased then s.world.onAttackReleased(a,c,r)end
  local dx,dy=c.dx,c.dy
  if s.world.projectileDirection then dx,dy=s.world.projectileDirection(a,c,r,1,dx,dy)end
  for i=1,n do
   local angle=math.atan2(dy,dx)+(i-(n+1)/2)/math.max(1,n-1)*math.rad(4+26*p)
   local px,py=math.cos(angle),math.sin(angle)
   local blocked=S.wallTime(s.world,a.x+a.emitterX,a.y+a.emitterY,px*a.emitterForward,py*a.emitterForward,0,-a.emitterY)
   if not blocked then s.world.projectiles[#s.world.projectiles+1]={x=a.x+a.emitterX+px*a.emitterForward,y=a.y+a.emitterY+py*a.emitterForward,
    dx=math.cos(angle),dy=math.sin(angle),owner=a.id,caster=a,key=c.key,facing=c.facing,age=0,distance=0,attack=c,shot=i,water=true,groundOffset=-a.emitterY,groundLift=a.hurtY~=nil and(-a.hurtY-3)or nil,
    emission=s.world.emission and s.world.emission(s.world,a,c,r)}end
  end
 end
 return R
end
