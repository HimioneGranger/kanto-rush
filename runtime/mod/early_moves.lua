-- Early-Kanto field behaviors. Wrappers preserve the earlier move hooks.
local Types=require('src.core.game3.battle.types')
return function(K,Channel)
 local S,B=K.sim,K.behaviors
 local E={}
 function E.motion(a,b)
  local dx,dy=S.normalize(b.x+b.hurtX-a.x-a.emitterX,b.y+b.hurtY-a.y-a.emitterY)
  local vx,vy=b.moveVX or 0,b.moveVY or 0
  local away=vx*dx+vy*dy;local side=math.abs(vx*dy-vy*dx)
  return {retreat=away>8 and away>=side*.5,strafe=side>8 and side>=math.abs(away)}
 end
 function E.attach(s)
  local w=s.world;w.earlyFX={}
  local damage=w.contactDamage
  w.contactDamage=function(a,b,r,c,shot,count,contact)
   -- Native stat probes may pass only a recipe ID. Preserve that contract.
   if not r.adaptation then r=w.library.moves[r.id] or r end
   local t=r.adaptation and B.config(r) or r.tuning or {}
   if t.revision=='karate' or t.revision=='hyperfang' then
    local motion=E.motion(a,b);c.earlyContact=motion;contact=motion
   end
   -- Grass immunity belongs to the status itself, not the Normal/status
   -- branch of the native damage formula (which otherwise returns zero).
   if t.revision=='leech_seed' and (b.battler.type1==Types.ID.GRASS or b.battler.type2==Types.ID.GRASS) then return nil end
   return damage(a,b,r,c,shot,count,contact)
  end
  local function held(a,c)
   if a.id==1 or a.unionHeld then return Channel.held(s,a,c.key) end
   -- AI commits for a brief defensive window, then returns to choosing moves.
   return c.age<c.release+.8
  end
  local function breakGuard(a)
   a.statuses.withdraw=nil
   B.status(a,{status='stun',status_duration=1},w,a)
   S.event(w,'stun',a,'Guard broken')
  end
  w.absorbDamage=function(a,loss)
   local guard=a.statuses.withdraw
   if loss<=0 or not guard or not a.attack or guard.cast~=a.attack or a.withdrawn or not held(a,guard.cast) then return false end
   guard.lastHit=w.time
   a.stamina=math.max(0,a.stamina-loss)
   S.event(w,'blocked',a,'Withdraw',a.x,a.y)
   if a.stamina==0 then breakGuard(a) end
   return true
  end
  local release=w.releaseRevision
  w.releaseRevision=function(a,c,r)
   local t=B.config(r)
   if t.revision=='withdraw' then
    if held(a,c) then
     if a.stamina<=0 then breakGuard(a);return true end
     a.statuses.withdraw={remaining=math.huge,cast=c,cue='guard'}
     c.holdUntil=math.huge;c.bodyEnd=math.huge
     S.event(w,'self',a,'Withdraw')
    end
    return true
   elseif t.revision=='psychic_pulse' then
    w.earlyFX[#w.earlyFX+1]={kind='psychic',x=a.x+a.emitterX,y=a.y+a.emitterY,
     angle=math.atan2(c.dy,c.dx),range=t.range,age=0,duration=.24}
   end
   return release and release(a,c,r)
  end
  local start=w.onAttackStarted
  w.onAttackStarted=function(a,c,r)
   if start then start(a,c,r) end
   local t=B.config(r)
   if t.revision~='mega_punch' and t.revision~='mega_kick' then return end
   c.megaCharge=0;c.tacticalContact=not not a.tacticalControlled
   c.sBodyCue=r.release_events[c.facing+1].ticks*w.library.timebase.seconds_per_tick
   c.megaRecovery=math.max(t.recovery,(c.bodyEnd or 0)-c.release)
   c.release=math.huge
   if t.revision=='mega_kick' then
    c.contactReach=t.range*.5
    c.totalReach=t.range*.75
   end
  end
  w.beforeActorStep=function(a,input,dt)
   local c=a.attack
   if c and c.megaCharge and not c.released then
    local r=w.library.moves[c.key];local t=B.config(r)
    local pressing=a.id==1 and Channel.held(s,a,c.key) or a.id~=1 and c.megaCharge<1
    if a.unionHeld then pressing=Channel.held(s,a,c.key) end
    if a.id~=1 and (a.tacticalControlled or c.tacticalContact) then pressing=a.tacticalControlled and a.aiContactHeld==true end
    if not pressing then c.megaReleaseRequested=true end
    if c.age>=(c.qStartupDelay or 0) then
     if c.megaReleaseRequested then
      Channel.aim(s,a,c)
      c.release=c.age
      c.bodyEnd=c.release+c.megaRecovery
      c.damageScale=(c.damageScale or 1)*(.25+c.megaCharge)
      a.cooldowns[c.key]=math.max(a.cooldowns[c.key] or 0,t.cooldown)
     else
      c.megaCharge=c.megaCharge+dt/1.25
      if c.megaCharge>=1-1e-8 then c.megaCharge=1 end
     end
     if c.contactReach then
      c.totalReach=t.range*(.75+1.25*c.megaCharge)
      c.lungeDistance=c.totalReach-c.contactReach
     end
    end
   end
   local guard=a.statuses.withdraw
   if not guard or guard.cast~=a.attack then return end
   local c=guard.cast
   if a.stamina<=0 then breakGuard(a)
   elseif not held(a,c) then
    a.statuses.withdraw=nil;c.holdUntil=c.age
    c.bodyEnd=c.age+B.config(w.library.moves[c.key]).recovery
   end
  end
  local after=w.afterHit
  w.afterHit=function(a,b,r,c,amount,shot)
   if after then after(a,b,r,c,amount,shot) end
   if amount<=0 then return end
   local t=B.config(r)
   if t.revision=='mega_punch' and not S.startupArmored(w,b) then
    B.status(b,{status='stun',status_duration=.2+1.3*(c.megaCharge or 0)},w,a)
   elseif t.revision=='hyperfang' and c.earlyContact and c.earlyContact.retreat then
    B.status(b,{status='root',status_duration=1,status_chance=1},w,a)
   elseif t.revision=='karate' and c.earlyContact and c.earlyContact.strafe then
    w.earlyFX[#w.earlyFX+1]={kind='chop',target=b,age=0,duration=.18}
   end
  end
  local push=w.hitPush
  w.hitPush=function(a,b,r,c,shot)
   if B.config(r).revision=='hyperfang' and c.earlyContact and c.earlyContact.retreat then return 0 end
   return push and push(a,b,r,c,shot)
  end
  local status=w.afterStatus
  w.afterStatus=function(a,b,r,c,applied)
   if status then status(a,b,r,c,applied) end
   if applied and B.config(r).revision=='leech_seed' then b.statuses.seed.sourceActor=a end
  end
  w.validateStatus=function(a,key,status)
   if key=='withdraw' then return a.hp>0 and a.attack~=nil and a.attack==status.cast and not a.withdrawn end
   if key~='seed' or not status.sourceActor then return true end
   local source=status.sourceActor
   -- Once planted, separation and intervening cover do not break the seed.
   return source.hp>0 and not source.withdrawn and not a.withdrawn and w.actors[source.id]==source
  end
  w.onPeriodicDamage=function(a,b,amount,key)
   if key=='seed' then
    w.earlyFX[#w.earlyFX+1]={kind='seed',x=b.x+b.hurtX,y=b.y+b.hurtY,target=a,age=0,duration=.35}
   end
  end
  local step=w.stepRevisions
  w.stepRevisions=function(dt)
   if step then step(dt) end
   for i=#w.earlyFX,1,-1 do
    local fx=w.earlyFX[i];fx.age=fx.age+dt
    if fx.age>=fx.duration then table.remove(w.earlyFX,i) end
   end
  end
 end
 return E
end
