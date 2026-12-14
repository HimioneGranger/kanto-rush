-- S ground fields. Install as ground_zones.lua; factory(K,Channel,Terrain).
return function(K,Channel,Terrain)
 local S,B,Shapes=K.sim,K.behaviors,K.combat_shapes
 local G={}
 local sandDepositInterval=.5
 local types=require('src.core.game3.battle.types').ID
 local sandImmune={[types.ROCK]=true,[types.GROUND]=true,[types.STEEL]=true}
 local function exposedToSand(actor)
  local battler=actor.battler
  return battler and not (sandImmune[battler.type1] or sandImmune[battler.type2])
 end
 local owned={s_quake=true,s_magnitude=true,s_petals=true,s_gas=true,s_psychic=true,s_secret=true,s_smog=true,s_water=true}
 owned.sandstorm=true
 function G.owns(t)return owned[t.revision]or false end
 local function active(w,a)return a and a.hp>0 and not a.withdrawn and w.actors[a.id]==a end
 local function revision(r)return B.config(r).revision end
 local function range(a,b)local x,y=b.x-a.x,b.y-a.y;return math.sqrt(x*x+y*y),x,y end
 local function visible(w,f,b)
  local dx,dy=b.x-f.x,b.y-f.y
  return dx*dx+dy*dy<=f.radius*f.radius and not S.wallTime(w,f.x,f.y,dx,dy,0)
 end
 function G.magnitude(fraction)
  local f=math.max(0,math.min(1,fraction or 0))
  return math.floor(45+50*f+.5),38+26*f,4+12*f
 end
 function G.waterAt(w,b)
  for _,f in ipairs(w.sGroundFields or {})do if f.kind=='water'and f.age<f.duration and visible(w,f,b)then return f end end
 end
 function G.extinguish(w)
  for i=#w.projectiles,1,-1 do local p=w.projectiles[i];local r=w.library.moves[p.key]
   if p.grounded and r and(r.borrowedFrom or r.id):match(':MOVE_EMBER$')then
    local foot={x=p.x,y=p.y+S.projectileGroundOffset(w,p)}
    if G.waterAt(w,foot)then table.remove(w.projectiles,i)end
   end
  end
 end
 function G.statusAttempt(w,f,b,tune)
  -- A field's attempted flag is set by the caller before admission, never retried
  -- every frame after a dodge/shield/decoy rejected that first exposure.
  if not S.castCanHit(b,f.cast.id) or not active(w,b)or not B.trackable(b)or b.invulnerable>0 or S.dodgeInvulnerable(w,b)or B.phaseAmount(b)>=1 or b.statuses.protect then return false end
  if b.statuses.decoy and w.decoyUtilityContact and w.decoyUtilityContact(f.owner,b,f.recipe,f.cast)and w.deferHit and w.deferHit(f.owner,b,f.recipe,f.cast,0)then return false end
  local applied=B.status(b,tune,w,f.owner)
  if applied and b.statuses[tune.status]then b.statuses[tune.status].sourceActor=f.owner end
  if w.afterStatus then w.afterStatus(f.owner,b,f.recipe,f.cast,applied)end
  return applied
 end
 local function field(w,a,c,r,kind,radius,duration)
  -- Released gas/smog/water are independent of the caster's later cast,
  -- withdrawal or faint. Combat-time expiry/battle close owns their lifetime.
  local f={owner=a,cast=c,recipe=r,kind=kind,x=a.x,y=a.y,radius=radius,age=0,duration=duration,attempted={},facing=c.facing}
  for i=#w.sGroundFields,1,-1 do
   local old=w.sGroundFields[i]
   if old.kind==kind and (old.owner==a or kind=='sandstorm') then table.remove(w.sGroundFields,i) end
  end
  w.sGroundFields[#w.sGroundFields+1]=f;return f
 end
 function G.radial(w,a,c,r,power,radius,push)
  c.mistyNativePower=power;c.sRadialRadius=radius;c.sRadialPush=push
  local prior=c.damageScale or 1
  for _,b in ipairs(w.actors)do if b.id~=a.id and active(w,b)then
   local d,dx,dy=range(a,b)
   if d<=radius+b.hurtRadius and not S.wallTime(w,a.x,a.y,dx,dy,0)then
    c.damageScale=prior/(1+math.min(1,d/radius))
    local nx,ny=S.normalize(dx,dy)
    c.hadHit=S.hit(w,a,b,r,b.x+b.hurtX,b.y+b.hurtY,c,nil,nx,ny)or c.hadHit
   end
  end end
  c.damageScale=prior
  if w.hitAreaObstacles then w.hitAreaObstacles(a.x,a.y,radius,r,c)end
  local t=B.config(r);local effect=t.area_effect
  if effect then local e=S.effect(w,effect,a.x,a.y,c.facing);if e then e.offsetScale=0 end end
  w.sGroundFX[#w.sGroundFX+1]={kind='quake',x=a.x,y=a.y,radius=radius,age=0,duration=.35}
 end
 function G.leave(w,a)
  if a then a.sMagnitude=nil;a.sPetalCast=nil;a.sWaterSportRemaining=nil;a.statuses.s_psychic=nil
   if w.mistyStats then w.mistyStats.remove(a,'s:psychic')end
  end
  -- Do not remove already released stationary fields here.
 end
 function G.clear(s)
  for _,a in pairs(s.fighters or {})do G.leave(s.world,a)end
  for _,a in ipairs(s.world.actors)do G.leave(s.world,a)end
  s.world.sGroundFields={};s.world.sGroundFX={}
 end
 function G.attach(s)
  local w=s.world;w.sGroundFields={};w.sGroundFX={}
  w.groundTerrainAt=function(x,y)return Terrain.sample(s,{x=x,y=y})end
  assert(w.mistyStats,'S requires R mistyStats shield/stage interface')
  w.mistyStats.addShieldProvider(w,'s:water_sport',function(a,b,r,c)
   if r.move_type=='FIRE'and not B.config(r).damage_mode and G.waterAt(w,b)then return .5 end
  end)
  local decoy=w.decoyUtilityContact
  w.decoyUtilityContact=function(a,b,r,c)
   local rev=revision(r);return rev=='s_gas'or rev=='s_smog'or(decoy and decoy(a,b,r,c))or false
  end
  local start=w.onAttackStarted
  w.onAttackStarted=function(a,c,r)
   if start then start(a,c,r)end
   local t=B.config(r);local rev=t.revision
   if rev=='s_magnitude'then
    c.sMagnitude=true;c.tacticalArea=not not a.tacticalControlled;c.sNativeRelease=c.release;c.sBodyCue=r.release_events[c.facing+1].ticks*w.library.timebase.seconds_per_tick
    c.sChargeFraction=0;c.sChargeDelay=c.qStartupDelay or 0
    c.sAIHold=a.hp/a.maxHP>.65 and .80 or .25
    c.release=math.max(c.sNativeRelease,c.sChargeDelay+.80)
    c.bodyEnd=math.max(c.bodyEnd or 0,c.release+t.recovery);a.sMagnitude=c
   elseif rev=='s_petals'then c.mistyNativePower=30;c.sPetalPulse=0;a.sPetalCast=c
   elseif rev=='s_secret'then c.mistyNativePower=70
   elseif rev=='s_psychic'then c.mistyNativePower=90 end
  end
  local before=w.beforeActorStep
  w.beforeActorStep=function(a,input,dt)
   if before then before(a,input,dt)end
   local c=a.attack
   if c and c.sMagnitude and not c.released then
    local nextAge=c.age+dt;local age=math.max(0,nextAge-c.sChargeDelay)
    local held=a.id~=1 and age<c.sAIHold or a.id==1 and Channel.held(s,a,c.key)
    if a.unionHeld then held=Channel.held(s,a,c.key) end
    if a.id~=1 and (a.tacticalControlled or c.tacticalArea)then held=a.tacticalControlled and a.aiAreaHeld==true end
    if not c.sMagnitudeRequested then
     c.sChargeFraction=age>=.80-1e-8 and 1 or math.min(1,age/.80)
     if not held or age>=.80-1e-8 then
      c.sMagnitudeRequested=true
      if not held and nextAge<c.sNativeRelease then c.sChargeFraction=0 end
      c.release=math.max(c.sNativeRelease,nextAge)
      local t=B.config(w.library.moves[c.key]);local remaining=0
      for _,clip in ipairs(w.library.bodies[tostring(a.species)].clips)do if clip.id==w.library.moves[c.key].body_clip then
       remaining=math.max(0,clip.directions[c.facing+1].duration_ticks*w.library.timebase.seconds_per_tick-c.sBodyCue)/(t.body_speed or 1)/(t.post_release_speed or 1)
      end end
      c.bodyEnd=math.max(c.release+t.recovery,c.release+remaining)
     end
    end
   elseif c and revision(w.library.moves[c.key])=='s_petals'and not c.sThirdReleased then
    local pulse=math.floor((c.age+dt-c.release)/.28+1e-8)
    if pulse>c.sPetalPulse and pulse<3 then
     c.sPetalPulse=pulse;local dx,dy
     if a.id~=1 and not s.unionSeat then
      local aim=a.aiAim;local x=input.aimx or aim and aim.x;local y=input.aimy or aim and aim.y
      if x and y then dx,dy=x-a.x-a.emitterX,y-a.y-a.emitterY end
     elseif (w.humanManualAim and w.humanManualAim(a))or not a.lockTarget then
      if input.aimx then dx,dy=input.aimx-a.x-a.emitterX,input.aimy-a.y-a.emitterY end
     else local target=S.lockedTarget(w,a);if target then dx,dy=target.x+target.hurtX-a.x-a.emitterX,target.y+target.hurtY-a.y-a.emitterY end end
     if dx and(dx~=0 or dy~=0)then c.dx,c.dy=S.aimDirection(a,dx,dy);c.facing=S.facing(c.dx,c.dy);a.facing=c.facing end
    end
   end
  end
  local melee=w.customMelee
  w.customMelee=function(a,c,r)
   if revision(r)=='s_petals'and c.pulse==2 and not c.sThirdReleased then
    c.sThirdReleased=true;local applied=B.status(a,{status='confuse',status_duration=1},w,a)
    if w.afterStatus then w.afterStatus(a,a,r,c,applied)end
   end
   return melee and melee(a,c,r)
  end
  local released=w.onAttackReleased
  w.onAttackReleased=function(a,c,r)
   if released then released(a,c,r)end
   if revision(r)=='s_secret'then c.sTerrain=Terrain.sample(s,a)end
  end
  local release=w.releaseRevision
  w.releaseRevision=function(a,c,r)
   local t=B.config(r);local rev=t.revision
   if rev=='s_quake'then
    G.radial(w,a,c,r,100,100,14);w.shake={power=2.8,remaining=.23};return true
   elseif rev=='s_magnitude'then
    local power,radius,push=G.magnitude(c.sChargeFraction);c.sMagnitudePower=power
    G.radial(w,a,c,r,power,radius,push);w.shake={power=1.8,remaining=.23};a.sMagnitude=nil;return true
   elseif rev=='sandstorm' then
    local storm=field(w,a,c,r,rev,t.radius,t.ground_seconds)
    storm.nextDeposit=0
    storm.nextTick=1
    storm.damagePoints=100*t.damage_fraction
    return true
   elseif rev=='s_gas'then field(w,a,c,r,'gas',30,5);return true
   elseif rev=='s_smog'then
    -- Native20BP once, with no inherited poison payload on the initial pulse.
    c.mistyNativePower=20;local prior=c.damageScale or 1
    for _,b in ipairs(w.actors)do if b.id~=a.id and active(w,b)then
     local d,dx,dy=range(a,b)
     if d<=42+b.hurtRadius and not S.wallTime(w,a.x,a.y,dx,dy,0)then c.hadHit=S.hit(w,a,b,r,b.x+b.hurtX,b.y+b.hurtY,c)or c.hadHit end
    end end
    c.damageScale=prior;field(w,a,c,r,'smog',42,2);return true
   elseif rev=='s_water'then
    if w.surfaces then w.surfaces:wet(a.x,a.y,36) end
    field(w,a,c,r,'water',36,7);G.extinguish(w)
    if t.impact then local e=S.effect(w,t.impact,a.x,a.y,c.facing);if e then e.offsetScale=0;e.impactKey=c.key end end
    return true
   end
   return release and release(a,c,r)
  end
  local push=w.hitPush
  w.hitPush=function(a,b,r,c,shot)
   local rev=revision(r)
   if rev=='s_quake'or rev=='s_magnitude'then return c.sRadialPush or 0
   elseif rev=='s_secret'then return c.sTerrain and c.sTerrain.kind=='water'and 12 or 0 end
   return push and push(a,b,r,c,shot)
  end
  local hit=w.afterHit
  w.afterHit=function(a,b,r,c,amount,shot)
   if hit then hit(a,b,r,c,amount,shot)end
   if amount<=0 then return end
   local t=B.config(r);local rev=t.revision
   if rev=='s_psychic'then
    local applied=B.status(b,{status='s_psychic',status_duration=5},w,a)
    if applied then w.mistyStats.set(b,'s:psychic',5,{stages={spDef=-1},label='SP.DEF -1',statusKey='s_psychic'})end
    if w.afterStatus then w.afterStatus(a,b,r,c,applied)end
    w.sGroundFX[#w.sGroundFX+1]={kind='psychic',target=b,age=0,duration=.32}
   elseif rev=='s_secret'then
    local kind=c.sTerrain and c.sTerrain.kind or 'stone'
    if kind=='grass'then
     local applied=B.status(b,{status='slow',status_duration=4,status_multiplier=.70},w,a)
     if w.afterStatus then w.afterStatus(a,b,r,c,applied)end
    elseif kind=='stone'and not S.startupArmored(w,b)then b.hurt=b.hurt+.25 end
    local id=kind=='grass'and t.terrain_leaf_fx or kind=='water'and t.terrain_water_fx or t.terrain_stone_fx
    if id then S.effect(w,id,b.x+b.hurtX,b.y+b.hurtY,c.facing,b)end
   end
  end
  local step=w.stepRevisions
  w.stepRevisions=function(dt)
   if step then step(dt)end
   if w.winner then return end
   for _,a in ipairs(w.actors)do
    if a.sMagnitude and a.attack~=a.sMagnitude then a.sMagnitude=nil end
    if a.sPetalCast and a.attack~=a.sPetalCast then a.sPetalCast=nil end
   end
   for i=#w.sGroundFX,1,-1 do local f=w.sGroundFX[i];f.age=f.age+dt;if f.age>=f.duration then table.remove(w.sGroundFX,i)end end
   for i=#w.sGroundFields,1,-1 do local f=w.sGroundFields[i];f.age=f.age+dt
    if f.kind=='sandstorm' and w.surfaces and f.age<f.duration-1e-8 and f.age+1e-8>=f.nextDeposit then
     w.surfaces:scatterSand(f)
     f.nextDeposit=f.nextDeposit+sandDepositInterval
    end
    if f.kind=='sandstorm' and f.age+1e-8>=f.nextTick then
     f.nextTick=f.nextTick+1
     for _,actor in ipairs(w.actors) do
      if active(w,actor) and S.castCanHit(actor,f.cast.id) and exposedToSand(actor) and B.phaseAmount(actor)<1 and visible(w,f,actor) then
       S.periodicDamage(w,f.owner,actor,f.damagePoints,'Sandstorm')
      end
     end
    end
    if f.age>=f.duration-1e-8 then table.remove(w.sGroundFields,i)
    elseif f.kind=='gas'then
     for _,b in ipairs(w.actors)do if b.id~=f.owner.id and active(w,b)and not f.attempted[b]and visible(w,f,b)then
      f.attempted[b]=true;G.statusAttempt(w,f,b,{status='poison',status_duration=6})
     end end
    elseif f.kind=='smog'and not f.checked and f.age>=.50-1e-8 then
     f.checked=true
     for _,b in ipairs(w.actors)do if b.id~=f.owner.id and active(w,b)and visible(w,f,b)then
      f.attempted[b]=true;G.statusAttempt(w,f,b,{status='poison',status_duration=6})
     end end
    end
   end
   G.extinguish(w)
   for _,a in ipairs(w.actors)do local patch=G.waterAt(w,a);a.sWaterSportRemaining=patch and patch.duration-patch.age or nil end
  end
  local utility=w.groundUtility
  w.groundUtility=function(a,o,key,t,d,brain)
   local rev=t.revision
   if not owned[rev]then if utility then return utility(a,o,key,t,d,brain)end;return false end
   if rev=='sandstorm' then
    return true,exposedToSand(o) and d<=t.radius and visible(w,{x=a.x,y=a.y,radius=t.radius},o) and 1.25 or nil,'Raise sand around a vulnerable foe'
   elseif rev=='s_water'then
    local seen=brain and brain.seenAttack
    return true,seen and seen.kind=='FIRE'and not G.waterAt(w,a)and 1.8 or nil,'Wet ground against observed Fire'
   elseif rev=='s_gas'or rev=='s_smog'then
    for _,f in ipairs(w.sGroundFields)do if f.owner==a and f.kind==(rev=='s_gas'and'gas'or'smog')and f.duration-f.age>1 then return true,nil end end
    return true,d<65 and not(o.statuses and(o.statuses.poison or o.statuses.toxic))and 1.2 or nil,'Place a cloud on the approach'
   elseif rev=='s_psychic'then return true,d<=t.range+(o.hurtRadius or 0) and 1.3 or nil,'Weaken nearby foes with a psychic pulse'
   elseif rev=='s_magnitude'then return true,1.15,'Charge a visible ground tremor'
   elseif rev=='s_quake'then return true,d<=100+(o.hurtRadius or 0)and 1.1 or nil,'Shake nearby ground'
   elseif rev=='s_petals'then return true,not a.statuses.confuse and 1.2 or nil,'Commit three steering petal strikes'
   elseif rev=='s_secret'then return true,1.1,'Use the ground beneath the caster' end
  end
 end
 function G.describe(w,a,c)
  local t=B.config(w.library.moves[c.key]);local radius=t.radius
  if c.sMagnitude and not c.released then local _,r=G.magnitude(c.sChargeFraction);radius=r end
  if c.sRadialRadius then radius=c.sRadialRadius end
  return {kind='circle',x=a.x,y=a.y,dx=c.dx,dy=c.dy,reach=radius,radius=0,clipX=a.x,clipY=a.y,clip='radial',groundOffset=0}
 end
 function G.draw(w,f,x,y)
  local g=love.graphics;g.push('all')
  if f.kind=='psychic'then
   g.setColor(.93,.65,1,.7*(1-f.age/f.duration));for i=1,2 do g.ellipse('line',x,y-9,5+f.age*25+i*3,3+f.age*12+i*2)end
  elseif f.kind=='quake'then
   g.setColor(.83,.69,.43,.6*(1-f.age/f.duration));g.circle('line',x,y,f.radius*(.65+.35*f.age/f.duration))
  elseif f.kind=='sandstorm' then
   local fade=math.min(1,f.age/.2,(f.duration-f.age)/.4)
   g.setColor(.80,.59,.27,.09*fade)
   g.circle('fill',x,y,f.radius)
   g.setColor(.96,.80,.49,.55*fade)
   for i=0,47 do
    local angle=i*math.pi/24
    g.rectangle('fill',math.floor(x+math.cos(angle)*f.radius),math.floor(y+math.sin(angle)*f.radius),1,1)
   end
   for i=1,58 do
    local dy=f.radius*.94*math.sin(i*2.399+f.age*.55)
    local halfWidth=math.sqrt(f.radius*f.radius-dy*dy)-3
    local phase=(i*.618+f.age*(.45+i%4*.08))%1
    local dx=(2*phase-1)*halfWidth
    local bright=i%3==0
    g.setColor(bright and 1 or .67,bright and .84 or .47,bright and .50 or .23,.72*fade)
    g.rectangle('fill',math.floor(x+dx),math.floor(y+dy),bright and 3 or 2,1)
   end
  elseif f.kind=='water'then
   g.setColor(.33,.66,.93,.16*math.min(1,(f.duration-f.age)/.5));g.ellipse('fill',x,y,f.radius,f.radius*.35)
   g.setColor(.66,.87,1,.5);g.ellipse('line',x,y,f.radius*(.82+.06*math.sin(f.age*7)),f.radius*.28)
  else
   local alpha=math.min(1,(f.duration-f.age)/.5)
   g.setColor(.58,.36,.69,.13*alpha);g.circle('fill',x,y,f.radius)
   g.setColor(.80,.62,.85,.45*alpha)
   for i=1,24 do local angle=i*2.399+f.age*.25;local r=f.radius*math.sqrt(i/24);g.rectangle('fill',math.floor(x+math.cos(angle)*r),math.floor(y+math.sin(angle)*r),2,1)end
  end
  g.pop()
 end
 return G
end
