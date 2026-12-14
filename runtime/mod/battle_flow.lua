-- Temporary battle-flow mechanics. Install as mod/battle_flow.lua; factory(K).
-- No persistent Pokemon, learned moves, recipes, or settings are changed.
return function(K)
 local S,B=K.sim,K.behaviors
 local T={}
 local function active(w,a)return a and a.hp>0 and not a.withdrawn and w.actors[a.id]==a end
 local function distance(a,b)local dx,dy=b.x-a.x,b.y-a.y;return math.sqrt(dx*dx+dy*dy),dx,dy end
 local function visible(w,a,b,range)
  if not active(w,a)or not active(w,b)or not B.trackable(b)then return false end
  local d,dx,dy=distance(a,b)
  return d<=range and not S.wallTime(w,a.x,a.y,dx,dy,0)
 end
 local function revision(r)return r and(r.adaptation and B.config(r).revision or r.tuning and r.tuning.revision)end
 local revisions={flow_explosion=true,flow_selfdestruct=true,flow_follow=true,flow_help=true,flow_mean=true,flow_trick=true,flow_twister=true}
 function T.owns(r)return r and revisions[revision(r)]or false end
 function T.damaging(w,c,r)
  if c.echoKey then r=w.library.moves[c.echoKey]
  elseif c.mirror and c.mirror.key then r=w.library.moves[c.mirror.key]end
  if not r then return false end
  local t=B.config(r);return (t.damage or 0)>0 and not t.no_damage
 end
 function T.reason(s,a,key,ownOnly)
  local r=s.world.library.moves[key];if not r then return end
  if revision(r)=='flow_help'then
   local mon=s.tFlow.adapters.reserve(a)
   if not mon then return a.id~=1 and 'No healthy teammate' or 'Select a healthy reserve' end
  elseif revision(r)=='flow_follow'then
   if ownOnly then return end
   local b=S.target(s.world,a)
   if not visible(s.world,a,b,96)then return 'No visible foe within 96 px' end
  end
 end
 T.rangeMessage="Too far from trainer!"
 function T.outOfTrainerRange(s,a)
  local red=s.ground and s.ground.trainer
  return not s.lab and a.id==1 and red and (a.x-red.x)^2+(a.y-red.y)^2>(25*16)^2
 end
 function T.canVoluntary(s,a,action)
  if action~='switch'and action~='escape'then return true end
  if action=='switch' and T.outOfTrainerRange(s,a) then return false,T.rangeMessage end
  if action=='escape' and s.world.escapeHold and s.world.escapeHold(a)<1 then return true end
  local link=s.tFlow and s.tFlow.mean[a]
  if link and a.statuses.t_mean and visible(s.world,link.owner,a,75)then return false,'Mean Look prevents '..(action=='switch'and 'switching' or 'escape')end
  return true
 end
 function T.atomicSwap(w,a,b)
  if not active(w,a)or not active(w,b)or not B.trackable(a)or not B.trackable(b)then return false,'Target left' end
  if a.dodge or b.dodge or B.phaseAmount(a)>0 or B.phaseAmount(b)>0 or a.teleport or b.teleport then return false,'Target evaded' end
  if not visible(w,a,b,70)then return false,'Out of sight or range' end
  local function legal(actor,x,y)
   if S.wallTime(w,x,y,0,0,actor.r)then return false end
   for _,o in ipairs(w.solidBodies or {})do
    if (x-o.x)^2+(y-o.y)^2<(actor.r+o.r)^2-1e-7 then return false end
   end
   for _,o in ipairs(w.actors)do if o~=a and o~=b and active(w,o)then
    if(x-o.x)^2+(y-o.y)^2<(actor.r+o.r)^2-1e-7 then return false end
   end end
   return true
  end
  -- Validate BOTH endpoints before either write; old actor footprints are omitted.
  if not legal(a,b.x,b.y)or not legal(b,a.x,a.y)then return false,'Endpoint blocked' end
  local ax,ay,bx,by=a.x,a.y,b.x,b.y
  a.x,a.y,b.x,b.y=bx,by,ax,ay
  a.knockback,b.knockback=nil,nil
  a.tTrickFade={remaining=.18,x=ax,y=ay};b.tTrickFade={remaining=.18,x=bx,y=by}
  return true
 end
 local function lane(w,a,c,r)
  local t=B.config(r);local x,y=a.x+a.emitterX,a.y+a.emitterY
  local stop=S.wallTime(w,x,y,c.dx*t.range,c.dy*t.range,t.radius,-a.emitterY)
  for _,b in ipairs(w.actors)do if b.id~=a.id and active(w,b)and B.trackable(b)then
   local hit=S.circleSweep(x,y,c.dx*t.range,c.dy*t.range,b.x+b.hurtX,b.y+b.hurtY,t.radius+b.hurtRadius)
   if hit and(not stop or hit<stop)then
    c.hadHit=S.hit(w,a,b,r,b.x+b.hurtX,b.y+b.hurtY,c)or c.hadHit
   end
  end end
 end
 local function fx(w,id,a,c)
  if id then local effect=S.effect(w,id,a.x+a.hurtX,a.y+a.hurtY,c.facing);if effect then effect.offsetScale=0 end end
 end
 local function sacrifice(s,a,c,r)
  local w=s.world;local t=B.config(r)
  c.mistyNativePower=revision(r)=='flow_explosion'and 250 or 160
  c.mistyNoExplosionDefenseHalving=true;c.tSelfKOCast=true
  assert(S.beginOutcome and S.endOutcome,'BattleFlow requires the scoped outcome transaction')
  S.beginOutcome(w)
  local ok,err=pcall(function()
   local e=S.effect(w,t.release,a.x,a.y,c.facing,nil,t.release_speed)
   if e then e.offsetScale=0;e.tSelfKOBlast=true;e.tBlastVisualAge=e.age end
   w.shake={power=2.2,remaining=.23}
   for _,b in ipairs(w.actors)do if b.id~=a.id and active(w,b)then
    local d,dx,dy=distance(a,b)
    if d<=t.radius+b.hurtRadius and not S.wallTime(w,a.x,a.y,dx,dy,0)then
     local nx,ny=S.normalize(dx,dy)
     c.hadHit=S.hit(w,a,b,r,b.x+b.hurtX,b.y+b.hurtY,c,nil,nx,ny)or c.hadHit
    end
   end end
   if w.hitAreaObstacles then w.hitAreaObstacles(a.x,a.y,t.radius,r,c)end
   local hp=a.hp;a.hp=0;B.interrupt(a);a.age=0;a.dodge=nil;a.knockback=nil
   if hp>0 and a.onHealthChange then a.onHealthChange(a,-hp,c)end
   -- Snapshot final HP before committing either side's outcome.
   w.tFlow.lastTransaction={cast=c,playerFainted=w.actors[1].hp<=0,foeFainted=w.actors[2].hp<=0}
  end)
  S.endOutcome(w)
  if not ok then error(err)end
 end
 local function firstEmissionPending(c,r)
  return not c.released or(B.config(r).channel and(c.shots or 0)==0)
 end
 local function commit(s,a,c,r)
  local w=s.world;local f=c.tFollowCandidate
  if c.tFollowPoint or not f or not firstEmissionPending(c,r)then return end
  if w.humanManualAim and w.humanManualAim(a)then return end
  if not active(w,f)or not f.statuses.t_follow or f.statuses.t_follow.used or not visible(w,a,f,96)then return end
  c.tFollowPoint={x=f.x+f.hurtX,y=f.y+f.hurtY,groundX=f.x,groundY=f.y,source=f}
  f.statuses.t_follow.used=true;f.statuses.t_follow=nil
  w.tFlow.reticles[c]={owner=a,cast=c,x=f.x,y=f.y}
 end
 function T.leave(s,a)
  local f=s.tFlow;if not f then return end
  a.statuses.t_follow=nil;a.statuses.t_mean=nil;a.statuses.t_trick=nil;a.statuses.t_help=nil;a.tTrickFade=nil
  for b,link in pairs(f.mean)do if b==a or link.owner==a then b.statuses.t_mean=nil;f.mean[b]=nil end end
  for i=#f.tricks,1,-1 do local p=f.tricks[i];if p.owner==a or p.target==a then p.target.statuses.t_trick=nil;table.remove(f.tricks,i)end end
  for c,p in pairs(f.reticles)do if p.owner==a or c.tFollowPoint and c.tFollowPoint.source==a then f.reticles[c]=nil end end
  -- Reserve marks deliberately survive the caster's withdrawal.
 end
 function T.clear(s)
  if not s.tFlow then return end
  for _,a in ipairs(s.world.actors)do T.leave(s,a)end
  s.tFlow.marks={};s.tFlow.vortices={};s.tFlow.mean={};s.tFlow.tricks={};s.tFlow.reticles={};s.tFlow.handTransfers={}
  s.world.outcomeDepth=nil;s.world.outcomePending=nil;s.tPartyCenters=nil
 end
 function T.attach(s,adapters)
  local w=s.world
  s.tFlow={adapters=assert(adapters),marks={},mean={},tricks={},vortices={},reticles={},handTransfers={}}
  w.tFlow=s.tFlow
  local unavailable=w.moveUnavailable
  w.moveUnavailable=function(a,key,ownOnly)return T.reason(s,a,key,ownOnly)or(unavailable and unavailable(a,key,ownOnly))end
  local can=w.canAttack
  w.canAttack=function(a,key,ownOnly)
   local why=T.reason(s,a,key,ownOnly)
   if why then if a.id==1 then s.notice,s.noticeUntil=why,s.age+1.5 end;return false end
   return not can or can(a,key,ownOnly)
  end
  local started=w.onAttackStarted
  w.onAttackStarted=function(a,c,r)
   if started then started(a,c,r)end
   local t=B.config(r);local rev=t.revision
   if rev=='flow_explosion'or rev=='flow_selfdestruct'then
    local tell=rev=='flow_explosion'and .75 or .45
    local tick=w.library.timebase.seconds_per_tick
    c.bodyStart=c.qStartupDelay or 0;c.release=c.bodyStart+tell
    c.qTellSeconds=tell;c.qBodyCue=r.release_events[c.facing+1].ticks*tick
    local duration=c.qBodyCue
    for _,clip in ipairs(w.library.bodies[tostring(a.species)].clips)do
     if clip.id==r.body_clip then duration=clip.directions[c.facing+1].duration_ticks*tick;break end
    end
    c.bodyEnd=c.release+math.max(t.recovery,math.max(0,duration-c.qBodyCue)/((t.body_speed or 1)*(t.post_release_speed or 1)))
   elseif rev=='flow_help'then c.tReserve=adapters.reserve(a)end
   if t.kind=='projectile'then
    local b=S.target(w,a)
    local aimAssisted=a.id~=1 and not s.unionSeat or a.lockTarget==b.id
    if aimAssisted and b.statuses.t_follow and visible(w,a,b,96)then c.tFollowCandidate=b end
    if c.tFollowCandidate and c.release<=.30 then commit(s,a,c,r)end
   end
  end
  local released=w.onAttackReleased
  w.onAttackReleased=function(a,c,r)
   if released then released(a,c,r)end
   local parent=a.attack
   if parent and parent~=c and parent.tHelpingHandMultiplier and T.damaging(w,c,r)then
    c.tHelpingHandMultiplier=parent.tHelpingHandMultiplier
   end
   if T.damaging(w,c,r)and not c.tHelpingHandMultiplier then
    local identity=adapters.identity(a);local mark=s.tFlow.marks[identity]
    if mark and mark.remaining>0 then
     c.tHelpingHandMultiplier=1.3;s.tFlow.marks[identity]=nil;a.statuses.t_help=nil
    end
   end
  end
  local before=w.beforeActorStep
  w.beforeActorStep=function(a,input,dt)
   if before then before(a,input,dt)end
   local c=a.attack
   if c and c.tFollowCandidate and firstEmissionPending(c,w.library.moves[c.key])and c.age+dt>=math.max(0,c.release-.30)then commit(s,a,c,w.library.moves[c.key])end
  end
  -- Q invokes this FIRST, before Kinesis and authored fan/spread.
  local aim=w.commitProjectileAim
  w.commitProjectileAim=function(a,c,r,shot,dx,dy)
   if aim then dx,dy=aim(a,c,r,shot,dx,dy)end
   local p=c.tFollowPoint
   if p and not(w.humanManualAim and w.humanManualAim(a))and not(B.config(r).channel and(shot or 1)>1)then
    dx,dy=S.aimDirection(a,p.x-a.x-a.emitterX,p.y-a.y-a.emitterY)
   end
   return dx,dy
  end
  local spawned=w.onProjectileSpawned
  w.onProjectileSpawned=function(a,c,r,p)
   if spawned then spawned(a,c,r,p)end
   if c.tFollowPoint and not(w.humanManualAim and w.humanManualAim(a))and not(B.config(r).channel and(p.shot or 1)>1)then
    p.tFollowPoint={x=c.tFollowPoint.x,y=c.tFollowPoint.y}
   end
  end
  local native=w.contactDamage
  w.contactDamage=function(a,b,r,c,shot,count,contact)
   local rev=revision(r)
   if rev=='flow_mean'or rev=='flow_trick'then return 0 end
   if native then return native(a,b,r,c,shot,count,contact)end
   return B.damage(a,b,B.config(r),w)
  end
  local decoy=w.decoyUtilityContact
  w.decoyUtilityContact=function(a,b,r,c)
   local rev=revision(r)
   return rev=='flow_mean'or rev=='flow_trick'or(decoy and decoy(a,b,r,c))or false
  end
  local after=w.afterHit
  w.afterHit=function(a,b,r,c,amount,shot)
   if after then after(a,b,r,c,amount,shot)end
   local rev=revision(r)
   if rev=='flow_mean'and B.status(b,{status='t_mean',status_duration=5},w,a)then
    s.tFlow.mean[b]={owner=a,remaining=5}
    if w.afterStatus then w.afterStatus(a,b,r,c,true)end
   elseif rev=='flow_trick'and B.status(b,{status='t_trick',status_duration=.60},w,a)then
    s.tFlow.tricks[#s.tFlow.tricks+1]={owner=a,target=b,remaining=b.statuses.t_trick.remaining*(.55/.60),cast=c}
    if w.afterStatus then w.afterStatus(a,b,r,c,true)end
   end
  end
  local melee=w.customMelee
  w.customMelee=function(a,c,r)
   if revisions[revision(r)]then return true end
   return melee and melee(a,c,r)
  end
  local release=w.releaseRevision
  w.releaseRevision=function(a,c,r)
   local t=B.config(r);local rev=t.revision
   if rev=='flow_explosion'or rev=='flow_selfdestruct'then sacrifice(s,a,c,r);return true
   elseif rev=='flow_follow'then
    local applied=B.status(a,{status='t_follow',status_duration=4},w,a)
    if applied and w.afterStatus then w.afterStatus(a,a,r,c,true)end
    fx(w,t.impact,a,c);return true
   elseif rev=='flow_help'then
    local mon=c.tReserve
    if mon and adapters.healthy(mon)and mon~=adapters.identity(a)then
     s.tFlow.marks[mon]={remaining=8,side=a.id,source=adapters.identity(a)};fx(w,t.impact,a,c)
     s.tFlow.handTransfers[#s.tFlow.handTransfers+1]={identity=mon,age=0,side=a.id}
     if w.afterStatus then w.afterStatus(a,a,r,c,true)end
    end
    return true
   elseif rev=='flow_mean'or rev=='flow_trick'then lane(w,a,c,r);return true
   elseif rev=='flow_twister'then
    s.tFlow.vortices[#s.tFlow.vortices+1]={owner=a,cast=c,recipe=r,x=a.x,y=a.y,dx=c.dx,dy=c.dy,age=0,seen={},admitted={}}
    return true
   end
   return release and release(a,c,r)
  end
  local step=w.stepRevisions
  w.stepRevisions=function(dt)
   if step then step(dt)end
   local f=s.tFlow
   for i=#f.handTransfers,1,-1 do local p=f.handTransfers[i];p.age=p.age+dt;if p.age>=.45 then table.remove(f.handTransfers,i)end end
   for mon,mark in pairs(f.marks)do
    mark.remaining=mark.remaining-dt
    if mark.remaining<=0 or not adapters.healthy(mon)then f.marks[mon]=nil end
   end
   for _,a in ipairs(w.actors)do
    if not active(w,a)then T.leave(s,a)
    else
     local mark=f.marks[adapters.identity(a)]
     a.statuses.t_help=mark and {remaining=mark.remaining,multiplier=1.3}or nil
     if a.tTrickFade then a.tTrickFade.remaining=a.tTrickFade.remaining-dt;if a.tTrickFade.remaining<=0 then a.tTrickFade=nil end end
    end
   end
   for b,link in pairs(f.mean)do
    if not b.statuses.t_mean or not visible(w,link.owner,b,75)then b.statuses.t_mean=nil;f.mean[b]=nil end
   end
   for i=#f.tricks,1,-1 do local p=f.tricks[i];p.remaining=p.remaining-dt
    if not active(w,p.owner)or not active(w,p.target)or not p.target.statuses.t_trick then table.remove(f.tricks,i)
    elseif p.remaining<=0 then
     if not p.target.statuses.protect and not p.target.statuses.safeguard then T.atomicSwap(w,p.owner,p.target)end
     p.target.statuses.t_trick=nil;table.remove(f.tricks,i)
    end
   end
   for c,p in pairs(f.reticles)do if not firstEmissionPending(c,w.library.moves[c.key])or p.owner.attack~=c or not active(w,p.owner)then f.reticles[c]=nil end end
   for i=#f.vortices,1,-1 do local v=f.vortices[i];local used=math.min(dt,.70-v.age);v.age=v.age+dt
    if w.winner or not active(w,v.owner)or used<=0 then table.remove(f.vortices,i)
    else
     local travel=36/.70*used;local stop=S.wallTime(w,v.x,v.y,v.dx*travel,v.dy*travel,0)
     local fraction=stop and math.max(0,stop-.001)or 1;v.x,v.y=v.x+v.dx*travel*fraction,v.y+v.dy*travel*fraction
     if stop then v.dx,v.dy=0,0 end
     for _,b in ipairs(w.actors)do if b.id~=v.owner.id and active(w,b)then
      local dx,dy=b.x-v.x,b.y-v.y;local inside=dx*dx+dy*dy<=(24+b.hurtRadius)^2 and not S.wallTime(w,v.x,v.y,dx,dy,0)
      if inside and not v.seen[b]then
       v.seen[b]=true;local hp=b.hp
       S.hit(w,v.owner,b,v.recipe,b.x+b.hurtX,b.y+b.hurtY,v.cast)
       v.admitted[b]=b.hp<hp
      end
      if inside and v.admitted[b]and b.hp>0 and not b.statuses.protect and not S.dodgeInvulnerable(w,b)and B.phaseAmount(b)==0 then
       local nx,ny=S.normalize(-dx,-dy);S.sweepBody(w,b,nx*16*used,ny*16*used,false)
      end
     end end
    end
   end
  end
  w.tFlowReason=function(a,key)return T.reason(s,a,key,ownOnly)end
  local utility=w.flowUtility
  w.flowUtility=function(a,o,key,t,d,brain)
   local rev=t.revision
   if not revisions[rev]then if utility then return utility(a,o,key,t,d,brain)end;return false end
   if T.reason(s,a,key,ownOnly)then return true,nil end
   if rev=='flow_help'then
    local reserve=adapters.reserve(a)
    return true,reserve and not s.tFlow.marks[reserve]and 1.6 or nil,'Prepare selected teammate'
   elseif rev=='flow_follow'then
    local seen=brain and brain.seenAttack
    local shots=seen and seen.delivery=='projectile'and w.time-seen.at<=8
    return true,shots and not a.statuses.t_follow and 1.45 or nil,'Commit an observed projectile aim'
   elseif rev=='flow_explosion'or rev=='flow_selfdestruct'then
    return true,a.hp/a.maxHP<=.35 and d<=t.radius+(o.hurtRadius or 0)and 1.35 or nil,'Risk a final close blast'
   elseif rev=='flow_mean'then return true,d<=45+(o.hurtRadius or 0)and not(o.statuses and o.statuses.t_mean)and 1.2 or nil,'Prevent a nearby retreat'
   elseif rev=='flow_trick'then return true,d<=70 and a.hp/a.maxHP<.7 and 1.2 or nil,'Trade positions to reposition'
   elseif rev=='flow_twister'then return true,1.1,'Draw the foe through a moving vortex' end
  end
 end
 -- Draw only. Coordinates are foot/world anchors transformed by view.add.
 function T.drawMarker(s,kind,value,x,y)
  local g=love.graphics;local time=s.world.time
  g.push('all')
  if kind=='lane'then
   local a,c=value.actor,value.cast;local t=B.config(s.world.library.moves[c.key])
   local stop=S.wallTime(s.world,a.x+a.emitterX,a.y+a.emitterY,c.dx*t.range,c.dy*t.range,t.radius,-a.emitterY)
   local reach=t.range*(stop or 1);g.setColor(.88,.65,1,.45)
   g.line(x+a.emitterX,y+a.emitterY,x+a.emitterX+c.dx*reach,y+a.emitterY+c.dy*reach)
  elseif kind=='vortex'then
   local clip=s.world.library.effects['310'];local frame=clip and clip.directions[value.cast.facing+1]
   -- Native funnel is emitted by view's drawClip adapter; rings remain a readable fallback.
   g.setColor(.63,.83,1,.65);for j=1,3 do local r=5+j*5;g.ellipse('line',x,y-j*5,r,r*.34)end
  elseif kind=='reticle'then
   g.setColor(1,.78,.40,.9);g.circle('line',x,y,7);g.line(x-10,y,x-4,y);g.line(x+4,y,x+10,y);g.line(x,y-10,x,y-4);g.line(x,y+4,x,y+10)
  elseif kind=='trick'then
   g.setColor(.92,.68,1,.8);g.ellipse('line',x,y,10+math.sin(time*20),4)
  elseif kind=='mean'then
   g.setColor(.84,.58,.96,.85);g.ellipse('line',x,y-20,5,3);g.rectangle('fill',x-1,y-22,2,4)
  elseif kind=='follow'then
   g.setColor(1,.82,.42,.8);g.circle('line',x,y-18,4+math.sin(time*8))
  end
  g.pop()
 end
 -- Winner/ack/cinematic paths stop Sim.step. Advance only the tagged native
 -- blast's drawing clock; its simulation age and every gameplay timer stay put.
 function T.advanceBlastVisuals(s,dt)
  local w=s.world
  if not w.winner or dt<=0 or s.evolving or s.choosingReplacement then return end
  for _,e in ipairs(w.effects)do if e.tSelfKOBlast then
   e.tBlastVisualAge=math.min(e.duration,math.max(e.age,e.tBlastVisualAge or e.age)+dt)
  end end
 end
 function T.blastVisualAge(e)
  if not e.tSelfKOBlast then return e.age end
  local age=math.max(e.age,e.tBlastVisualAge or e.age)
  if age<e.duration then return age end
 end
 function T.blastVisualsPlaying(s)
  for _,e in ipairs(s.world.effects)do
   if e.tSelfKOBlast and T.blastVisualAge(e)~=nil then return true end
  end
  return false
 end
 -- One stable scale/center for the whole native clip, rather than resizing
 -- each animation frame. Native world-space Helping Hand playback is unchanged.
 function T.helpHUDGeometry(clip,target,age)
  local left,top,right,bottom=math.huge,math.huge,-math.huge,-math.huge
  for _,track in ipairs(clip.directions)do for _,frame in ipairs(track.frames)do
   left=math.min(left,-frame.origin[1]);top=math.min(top,-frame.origin[2])
   right=math.max(right,frame.rect[3]-frame.origin[1]);bottom=math.max(bottom,frame.rect[4]-frame.origin[2])
  end end
  local scale=math.min(1,12/math.max(1,right-left,bottom-top))
  local width,height=(right-left)*scale,(bottom-top)*scale
  local f=math.max(0,math.min(1,age/.45))
  local x,y=target.x+(1-f)*12,target.y-(1-f)*12
  local panel=target.panel
  if panel then
   x=math.max(panel.x+width/2+1,math.min(panel.x+panel.w-width/2-1,x))
   y=math.max(panel.y+height/2+1,math.min(panel.y+panel.h-height/2-1,y))
  end
  return {x=x,y=y,scale=scale,centerX=(left+right)/2,centerY=(top+bottom)/2,width=width,height=height}
 end
 function T.drawHUD(s,drawClip)
  local clip=s.world.library.effects['312']
  for _,p in ipairs(s.tFlow and s.tFlow.handTransfers or {})do
   local target=s.tPartyCenters and s.tPartyCenters[p.identity]
   if target and clip then
    local fit=T.helpHUDGeometry(clip,target,p.age);local g=love.graphics
    g.push('all');g.translate(fit.x,fit.y);g.scale(fit.scale,fit.scale);g.translate(-fit.centerX,-fit.centerY)
    drawClip(clip,0,p.age,0,0,false,1,0)
    g.pop()
   end
  end
 end
 return T
end
