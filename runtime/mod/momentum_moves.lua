-- O contact/momentum moves. Native HP/stat damage and ordinary contact geometry
-- remain shared; this module owns casts, collision-safe rushes and earned effects.
return function(K)
 local S,B,Shapes=K.sim,K.behaviors,K.combat_shapes
 local O={meteorSource='o:meteor_mash',superSource='o:superpower'}
 O.roll={uses=5,basePower=12,distance=20,seconds=.20,finalPush=15}
 function O.rollPower(use)return O.roll.basePower*2^(use-1)end
 local rushes={o_megahorn={distance=44,seconds=.26},o_meteor={distance=22,seconds=.18},o_roll=O.roll}
 local function active(w,a)return a and a.hp>0 and not a.withdrawn and w.actors[a.id]==a end
 local function config(r)return r.adaptation and B.config(r)or r.tuning or{}end
 function O.reach(t)return(t.range or 0)+(rushes[t.revision]and rushes[t.revision].distance or 0)end
 function O.recovering(w,a)
  local c=a and a.attack
  if not c or a.hp<=0 or a.hurt>0 or a.sleep>0 or a.dodge or B.blocked(a,'attack')or not c.released then return false end
  local t=config(w.library.moves[c.key])
  if c.oStopped then return c.age>=(c.oStopAt or c.age)end
  if t.channel then return c.channelStopped and c.age>=(c.channelStoppedAt or c.age)or false end
  local active,count,interval=Shapes.contactTiming(w,c,t)
  local finish=c.release+(count-1)*interval
  if t.revision=='p_hyper'then finish=c.release -- P's instantaneous line enters recovery on release.
  elseif t.kind=='melee'or t.kind=='beam'then finish=finish+active
  elseif t.kind=='vines'then finish=finish+(t.vine_extend or 0)+(t.vine_retract or 0)end
  return c.age>=finish
 end
 function O.retell(w,a,c,r,seconds)
  local t=config(r);local tick=w.library.timebase.seconds_per_tick
  local cue=r.release_events[c.facing+1].ticks*tick;local duration=cue
  for _,clip in ipairs(w.library.bodies[tostring(a.species)].clips)do
   if clip.id==r.body_clip then duration=clip.directions[c.facing+1].duration_ticks*tick;break end
  end
  local delay=c.qStartupDelay or 0
  c.bodyStart=delay;c.release=delay+seconds;c.qTellSeconds=seconds;c.qBodyCue=cue
  c.bodyEnd=c.release+math.max(0,duration-cue)/((t.body_speed or 1)*(t.post_release_speed or 1))
 end
 function O.stop(a,c,seconds,reason)
  if c.oStopped then return end
  c.oStopped=true;c.oStopAt=c.age;c.oRecovery=seconds;c.oEndAt=c.age+seconds;c.oStopReason=reason
  c.bodyEnd=c.oEndAt;c.assistTarget=nil
 end
 function O.motion(w,a,c,r)
  local t=config(r);local spec=rushes[t.revision]
  if not spec then return false end
  if c.oStopped then return true end
  local phase=math.max(0,math.min(spec.seconds,c.age-c.release))
  local used=math.max(0,phase-(c.oPhase or 0));c.oPhase=phase
  if used>0 then
   local x,y=a.x,a.y;local obstacle=S.sweepBody(w,a,c.dx*spec.distance*used/spec.seconds,c.dy*spec.distance*used/spec.seconds,true)
   c.oDistance=(c.oDistance or 0)+math.sqrt((a.x-x)^2+(a.y-y)^2)
   -- Enemy footprints and trainers return "body". They clip movement without
   -- masquerading as terrain or swallowing the contact query immediately after.
   if obstacle=='wall'then c.oWallPending=true end
  end
  c.remainingLunge=c.oWallPending and 0 or spec.distance*(1-phase/spec.seconds)
  return false -- Shared melee sector/LOS/accuracy/hit latches still own contact.
 end
 function O.steal(a,b)
  local amount=math.min(8,math.max(0,b.stamina or 0),math.max(0,100-(a.stamina or 0)))
  b.stamina=(b.stamina or 0)-amount;a.stamina=(a.stamina or 0)+amount
  return amount
 end
 function O.drawback(w,a,c)
  if c.oDrawback then return end
  c.oDrawback=true
  if active(w,a)then
   w.mistyStats.set(a,O.superSource,4,{stages={attack=-1,defense=-1},label='ATK/DEF -1'})
  end
 end
 function O.clear(s)s.world.oContactFX={};s.world.oSuperpowerPending={}end
 function O.attach(s)
  local w=s.world;w.oContactFX={};w.oSuperpowerPending={};w.oContactMoves=O
  assert(w.mistyStats,'O requires R temporary stat interface')
  -- The active actor slot can be rebound on a switch. Momentum belongs to
  -- the individual party member for this battle.
  local uses={}
  if s.track then s.track(uses) end
  local function owner(a)return (a.battler and a.battler.mon) or a end
  function w.rolloutNext(a)return (uses[owner(a)] or 0)+1 end
  local function isRoll(key)
   local r=w.library.moves[key];return r and config(r).revision=='o_roll'
  end
  local function locked(a,key)
   if uses[owner(a)] and not isRoll(key) then
    -- Mid-battle move reassignment can remove the only usable Rollout slot.
    for _,slot in pairs(a.moves)do if isRoll(slot)then return true end end
   end
  end
  local unavailable,can=w.moveUnavailable,w.canAttack
  w.moveUnavailable=function(a,key,ownOnly)
   if locked(a,key)then return 'Locked into Rollout!' end
   return unavailable and unavailable(a,key,ownOnly)
  end
  w.canAttack=function(a,key,ownOnly)
   return not locked(a,key) and (not can or can(a,key,ownOnly))
  end
  local start=w.onAttackStarted
  w.onAttackStarted=function(a,c,r)
   if start then start(a,c,r)end
   local rev=config(r).revision
   if rev=='o_roll' then
    c.rolloutUse=w.rolloutNext(a);c.mistyNativePower=O.rollPower(c.rolloutUse)
    if c.rolloutUse<O.roll.uses then uses[owner(a)]=c.rolloutUse else uses[owner(a)]=nil end
   else uses[owner(a)]=nil end
   if rev=='o_horn'then O.retell(w,a,c,r,.6);c.mistyNativePower=105;c.mistyBypassPhysical=true
   elseif rev=='o_megahorn'then O.retell(w,a,c,r,.45) end
  end
  local release=w.onAttackReleased
  w.onAttackReleased=function(a,c,r)
   if release then release(a,c,r)end
   if config(r).revision=='o_superpower'and not c.oDrawbackQueued then
    c.oDrawbackQueued=true
    -- Resolve the hit with the current stats, then pay the stat cost. Keep
    -- missed/blocked or interrupted-after-release casts liable as well.
    w.oSuperpowerPending[#w.oSuperpowerPending+1]={owner=a,cast=c,recipe=r}
   end
  end
  local before=w.beforeHit
  w.beforeHit=function(a,b,r,c,shot)
   if before and before(a,b,r,c,shot)==false then return false end
   local rev=config(r).revision
   if rushes[rev]then c.oEnemyContact=true end
   if rev=='o_meteor'then
    c.oRecoverySnapshot=c.oRecoverySnapshot or{};c.oRecoverySnapshot[b]=O.recovering(w,b)
   end
  end
  local push=w.hitPush
  w.hitPush=function(a,b,r,c,shot)
   if config(r).revision=='o_roll' then return c.rolloutUse==O.roll.uses and O.roll.finalPush or 0 end
   return push and push(a,b,r,c,shot)
  end
  local contact=w.contactDamage
  w.contactDamage=function(a,b,r,c,shot,count,info)
   if not r.adaptation then r=w.library.moves[r.id]or r end
   local rev=config(r).revision
   if rev=='o_horn'then c.mistyNativePower=105;c.mistyBypassPhysical=true
   elseif rev=='o_roll'then c.mistyNativePower=O.rollPower(c.rolloutUse or w.rolloutNext(a)) end
   -- Flail deliberately leaves native power unset so Damage.flailPower owns
   -- every HP band. A preview never increments a combo or earns a stat benefit.
   return contact(a,b,r,c,shot,count,info)
  end
  local after=w.afterHit
  w.afterHit=function(a,b,r,c,amount,shot)
   if after then after(a,b,r,c,amount,shot)end
   local t=config(r);local rev=t.revision
   -- afterHit is an admitted contact, including Endure at1HP. Immunity,
   -- Protect and decoy absorption return before this hook in the shared path.
   if rev=='o_superpower'then O.drawback(w,a,c)
   elseif rev=='o_meteor'and c.oRecoverySnapshot and c.oRecoverySnapshot[b]then
    w.mistyStats.set(a,O.meteorSource,6,{stages={attack=1},label='ATK +1'})
   end
   if amount<=0 then return end
   if rev=='o_body'then B.status(b,{status='numb',status_duration=4,status_multiplier=.7,status_chance=.25},w,a)
   elseif rev=='o_thief'then
    local stolen=O.steal(a,b)
    if stolen>0 then w.oContactFX[#w.oContactFX+1]={owner=a,x=b.x+b.hurtX,y=b.y+b.hurtY,age=0,duration=.3,amount=stolen}end
   end
  end
  local melee=w.customMelee
  w.customMelee=function(a,c,r)
   if rushes[config(r).revision]then return O.motion(w,a,c,r)end
   return melee and melee(a,c,r)
  end
  local actorStep=w.beforeActorStep
  w.beforeActorStep=function(a,input,dt)
   if actorStep then actorStep(a,input,dt)end
   local c=a.attack
   if c and rushes[config(w.library.moves[c.key]).revision]then
    if c.oEndAt and c.age+dt>=c.oEndAt-1e-8 then a.attack=nil;a.age=0 end
   end
  end
  local step=w.stepRevisions
  w.stepRevisions=function(dt)
   if step then step(dt)end
   for i=#w.oSuperpowerPending,1,-1 do
    local p=w.oSuperpowerPending[i];local a,c=p.owner,p.cast
    local window=Shapes.contactTiming(w,c,config(p.recipe))
    if c.oDrawback or not active(w,a)or a.attack~=c or c.spentContact or c.age>=c.release+window then
     O.drawback(w,a,c);table.remove(w.oSuperpowerPending,i)
    end
   end
   for _,a in ipairs(w.actors)do
    local c=a.attack
    if c and c.oWallPending then
     c.oWallPending=nil;local t=config(w.library.moves[c.key]);local recovery=t.recovery
     if t.revision=='o_megahorn'and not c.oEnemyContact then recovery=.55 end
     O.stop(a,c,recovery,'wall')
    end
   end
   for i=#w.oContactFX,1,-1 do
    local e=w.oContactFX[i];e.age=e.age+dt
    if e.age>=e.duration or not active(w,e.owner)then table.remove(w.oContactFX,i)end
   end
  end
 end
 function O.drawCast(w,a,c,r,x,y,drawClip)
  local t=config(r);local rev=t.revision
  if c.oStopped then return end
  local tipX,tipY=x+a.emitterX+c.dx*t.range,y+a.emitterY+c.dy*t.range
  if rev=='o_horn'and c.age<c.release then
   local effect=w.library.effects[tostring(t.impact)]
   if effect then drawClip(effect,(c.facing+math.floor(c.age*18))%8,c.age,tipX,tipY,true,.8,0)end
  elseif(rev=='o_megahorn'or rev=='o_meteor')and c.age>=c.release then
   local spec=rushes[rev]
   if c.age-c.release<=spec.seconds then
    local effect=w.library.effects[tostring(t.area_effect)]
    if effect then drawClip(effect,c.facing,c.age-c.release,tipX,tipY,true,.8)end
   end
  elseif rev=='o_roll'and c.age>=c.release and c.age-c.release<=O.roll.seconds then
   local effect=w.library.effects[tostring(t.area_effect)]
   if effect then
    local g=love.graphics;local size=math.max(.25,math.min(1,(w.library.bodies[tostring(a.species)].idle_width or 24)/70))
    local distance=rushes.o_roll.distance
    local age=math.min(1,(c.oDistance or 0)/distance)*effect.directions[c.facing+1].duration_ticks*w.library.timebase.seconds_per_tick
    g.push();g.translate(x,y+a.hurtY);g.scale(size,size)
    drawClip(effect,c.facing,age,0,0,false,.55+.075*((c.rolloutUse or 1)-1));g.pop()
   end
  end
 end
 function O.drawGlint(e,x,y)
  local g=love.graphics;local t=e.age/e.duration
  local tx,ty=e.owner.x+e.owner.hurtX-e.x,e.owner.y+e.owner.hurtY-e.y
  local px,py=math.floor(x+tx*t),math.floor(y+ty*t-math.sin(t*math.pi)*7)
  g.setColor(1,.72,.2,1-t*.5);g.rectangle('fill',px-1,py-2,3,5);g.rectangle('fill',px-2,py-1,5,3)
  g.setColor(1,1,.65,1);g.rectangle('fill',px,py,1,1)
 end
 return O
end
