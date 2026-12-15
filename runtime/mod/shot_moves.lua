-- P: admitted-contact marks, real projectile paths and one-budget bursts.
return function(K)
 local S,B,Shapes=K.sim,K.behaviors,K.combat_shapes
 local P={}
 function P.wavePoint(p,distance)
  local v=p.pWave;local side=5*math.sin(distance*math.pi*2/36)
  return v.x+v.dx*distance-v.dy*side,v.y+v.dy*distance+v.dx*side
 end
 function P.continuousRotation(p)
  -- Native FX64 repeats the same east-facing crescent in every direction.
  return math.atan2(p.dy,p.dx)
 end
 function P.leave(w,a)if a then a.statuses.p_acid=nil end end
 function P.clear(s)
  for _,a in pairs(s.fighters or {})do P.leave(s.world,a)end
  for _,a in ipairs(s.world.actors)do P.leave(s.world,a)end
  s.world.pShotFX={}
 end
 local function occluded(w,p,b,obstacle)
  local groundOffset=S.projectileGroundOffset(w,p);local tx,ty=b.x+b.hurtX,b.y+b.hurtY
  if S.wallTime(w,p.x,p.y,tx-p.x,ty-p.y,0,groundOffset)then return true end
  -- A projectile still stops at the very rock it destroys. Preserve that
  -- original occluder for this one burst even if native terrain removed it.
  if obstacle and obstacle.r then
   return S.circleSweep(p.x,p.y+groundOffset,tx-p.x,ty-p.y,obstacle.x,obstacle.y,obstacle.r)~=nil
  end
  return false
 end
 function P.burst(w,p,r,obstacle)
  if p.pBurst then return false end;p.pBurst=true
  w.pShotFX[#w.pShotFX+1]={kind='water',x=p.x,y=p.y,age=0,duration=.3,radius=14,effect=B.config(r).area_effect,facing=p.facing}
  local a=p.caster or w.actors[p.owner]
  for _,b in ipairs(w.actors)do if b.id~=a.id and b.hp>0 then
   local tx,ty=b.x+b.hurtX,b.y+b.hurtY
   if (tx-p.x)^2+(ty-p.y)^2<=(14+b.hurtRadius)^2 and not occluded(w,p,b,obstacle)then
    S.hit(w,a,b,r,tx,ty,p.attack,p.shot,p.dx,p.dy,{distance=p.distance,range=B.config(r).range,projectile=true})
   end
  end end
  return true
 end
 local function finish(w,p,r,reason,victim,connected,obstacle)
  return S.endProjectile(w,p,r,reason,victim,connected,obstacle)
 end
 function P.stepWave(w,p,r,dt)
  local target=S.guidedTarget(w,p)
  if target then
   local v=p.pWave
   v.dx,v.dy=Shapes.turn(v.dx,v.dy,target.x+target.hurtX-p.x,target.y+target.hurtY-p.y,math.rad(100)*dt)
   local x,y=P.wavePoint(p,p.distance)
   v.x,v.y=v.x+p.x-x,v.y+p.y-y
  end
  local t=B.config(r);local distance=math.min(t.range,p.distance+t.speed*dt)
  local pieces=math.max(1,math.ceil(distance-p.distance));local old=p.distance
  for i=1,pieces do
   local nextDistance=old+(distance-old)*i/pieces
   local x,y=P.wavePoint(p,nextDistance);local dx,dy=x-p.x,y-p.y
   local wall,rock=S.wallTime(w,p.x,p.y,dx,dy,0,S.projectileGroundOffset(w,p));local victim
   local hit=wall
   for _,b in ipairs(w.actors)do if b.id~=p.owner and S.castCanHit(b,p.attack.id) and b.hp>0 and B.phaseAmount(b)<1 then
    local at=S.circleSweep(p.x,p.y,dx,dy,b.x+b.hurtX,b.y+b.hurtY,t.radius+b.hurtRadius)
    if at and(not hit or at<hit)then
     if S.dodgeInvulnerable(w,b)then
      if w.onDodgeEvade then w.onDodgeEvade(b,p.caster,r,p.attack)end
     else hit=at;victim=b end
    end
   end end
   p.dx,p.dy=S.normalize(dx,dy);p.facing=S.facing(p.dx,p.dy,p.facing)
   if hit then
    p.x,p.y=p.x+dx*hit,p.y+dy*hit;p.distance=nextDistance
    local connected=false
    if victim then
     local reflected
     connected,reflected=S.hit(w,p.caster,victim,r,p.x,p.y,p.attack,p.shot,p.dx,p.dy,{projectile=true,shotObject=p})
     if reflected then return false end
    elseif rock and w.hitObstacle then w.hitObstacle(rock,r,p.attack,p.shot)end
    finish(w,p,r,victim and 'contact'or 'terrain',victim,connected,rock);return true
   end
   p.x,p.y=x,y;p.distance=nextDistance
  end
  p.age=p.age+dt
  if p.distance>=t.range then finish(w,p,r,'expiry');return true end
  return false
 end
 local function hitLine(w,a,c,r)
  local t=B.config(r);local x,y=a.x+a.emitterX,a.y+a.emitterY
  local wall=S.wallTime(w,x,y,c.dx*t.range,c.dy*t.range,t.radius,-a.emitterY)
  for _,b in ipairs(w.actors)do if b.id~=a.id and b.hp>0 and B.trackable(b)then
   local tx,ty=b.x+b.hurtX,b.y+b.hurtY
   local at=S.circleSweep(x,y,c.dx*t.range,c.dy*t.range,tx,ty,t.radius+b.hurtRadius)
   if at and(not wall or at<wall)then S.hit(w,a,b,r,tx,ty,c)end
  end end
  return t.range*(wall or 1)
 end
 function P.attach(s)
  local w=s.world;w.pShotFX={}
  local beforeHit=w.beforeHit
  w.beforeHit=function(a,b,r,c,shot)
   if beforeHit and beforeHit(a,b,r,c,shot)==false then return false end
   if B.config(r).revision=='p_water'then
    c.pWaterAttempted=c.pWaterAttempted or {}
    if c.pWaterAttempted[b]then return false end
    c.pWaterAttempted[b]=true
   end
  end
  local damage=w.contactDamage
  w.contactDamage=function(a,b,r,c,...)
   if not r.adaptation then r=w.library.moves[r.id]or r end
   local amount=damage(a,b,r,c,...)
   c.pAcidCandidates=c.pAcidCandidates or {}
   local mark=r.category=='physical' and b.statuses.p_acid
   c.pAcidCandidates[b]=mark or nil
   return amount and mark and amount>0 and math.max(1,math.floor(amount*1.2+.5))or amount
  end
  local hit=w.afterHit
  w.afterHit=function(a,b,r,c,amount,...)
   if hit then hit(a,b,r,c,amount,...)end
   if amount<=0 then return end
   local mark=c.pAcidCandidates and c.pAcidCandidates[b]
   if mark and b.statuses.p_acid==mark then b.statuses.p_acid=nil end
   if B.config(r).revision=='p_acid'then B.status(b,{status='p_acid',status_duration=6},w,a)end
  end
  local utility=w.decoyUtilityContact
  w.decoyUtilityContact=function(a,b,r,c)
   if B.config(r).revision=='p_ray'then return true end
   return utility and utility(a,b,r,c)or false
  end
  local start=w.onAttackStarted
  w.onAttackStarted=function(a,c,r)
   if start then start(a,c,r)end
   local t=B.config(r)
   if t.revision=='p_hyper'then
    c.qBodyCue=r.release_events[c.facing+1].ticks*w.library.timebase.seconds_per_tick
    c.qTellSeconds=.65;c.bodyStart=c.qStartupDelay or 0
    c.release=c.bodyStart+.65;c.bodyEnd=c.release+.95;c.assistTarget=nil
    c.pHyperEmission=w.emission and w.emission(w,a,c,r)
   end
  end
  local before=w.beforeActorStep
  w.beforeActorStep=function(a,input,dt)
   if before then before(a,input,dt)end
   local c=a.attack
   if c and not c.released and B.config(w.library.moves[c.key]).revision=='p_hyper' and c.age<c.release-.25 then
    local x,y
    if a.id~=1 and not s.unionSeat then
     if input.aimx then x,y=input.aimx-a.x-a.emitterX,input.aimy-a.y-a.emitterY
     elseif a.aiAim then x,y=a.aiAim.x-a.x-a.emitterX,a.aiAim.y-a.y-a.emitterY end
    elseif a.manualAim or not a.lockTarget then
     if input.aimx then x,y=input.aimx-a.x-a.emitterX,input.aimy-a.y-a.emitterY end
    else
     local b=S.lockedTarget(w,a)
     if b then x,y=b.x+b.hurtX-a.x-a.emitterX,b.y+b.hurtY-a.y-a.emitterY end
    end
    if x and(x~=0 or y~=0)then
     c.dx,c.dy=S.aimDirection(a,x,y);c.facing=S.facing(c.dx,c.dy);a.facing=c.facing
     c.qBodyCue=w.library.moves[c.key].release_events[c.facing+1].ticks*w.library.timebase.seconds_per_tick
    end
   end
   if c and not c.released and B.config(w.library.moves[c.key]).revision=='p_hyper'then
    c.pHyperEmission=w.emission and w.emission(w,a,c,w.library.moves[c.key])
   end
  end
  local endTime=w.attackEndTime
  w.attackEndTime=function(a,c,r,default)
   if B.config(r).revision=='p_hyper'then return c.release+.95 end
   return endTime and endTime(a,c,r,default)or default
  end
  local direction=w.projectileDirection
  w.projectileDirection=function(a,c,r,shot,dx,dy)
   if direction then dx,dy=direction(a,c,r,shot,dx,dy)end
   local rev=B.config(r).revision
   if rev=='p_rock'or rev=='p_icicles'then
    c.pThrowHeading=c.pThrowHeading or {dx,dy}
    return c.pThrowHeading[1],c.pThrowHeading[2]
   end
   return dx,dy
  end
  local spawn=w.onProjectileSpawned
  w.onProjectileSpawned=function(a,c,r,p)
   if spawn then spawn(a,c,r,p)end
   if B.config(r).revision=='p_ray'then p.pWave={x=p.x,y=p.y,dx=p.dx,dy=p.dy}end
  end
  local projectileStep=w.stepProjectile
  w.stepProjectile=function(p,r,dt)
   if B.config(r).revision=='p_ray'then return true,P.stepWave(w,p,r,dt)end
   if projectileStep then return projectileStep(p,r,dt)end
   return false
  end
  local ended=w.onProjectileEnded
  w.onProjectileEnded=function(a,p,r,reason,victim,connected,obstacle)
   if ended then ended(a,p,r,reason,victim,connected,obstacle)end
   if reason~='clash' and B.config(r).revision=='p_water'then P.burst(w,p,r,obstacle)end
  end
  local release=w.releaseRevision
  w.releaseRevision=function(a,c,r)
   local t=B.config(r)
   if t.revision=='p_hyper'then
    c.spentContact=true;c.holdUntil=c.release+.95
    local length=hitLine(w,a,c,r)
    local emission=w.emission and w.emission(w,a,c,r);c.pHyperEmission=emission
    w.beams[#w.beams+1]={owner=a.id,key=c.key,attack=c,x=a.x+a.emitterX,y=a.y+a.emitterY,
     dx=c.dx,dy=c.dy,facing=c.facing,length=length,age=0,duration=.4,muzzle=a.emitterForward,emission=emission}
    local fx=S.effect(w,t.release,a.x+a.emitterX+c.dx*a.emitterForward,a.y+a.emitterY+c.dy*a.emitterForward,c.facing)
    if fx then fx.emission=emission end
    return true
   elseif t.revision=='p_voice'then
    local x,y=a.x+a.emitterX,a.y+a.emitterY
    w.pShotFX[#w.pShotFX+1]={kind='voice',owner=a,x=x,y=y,dx=c.dx,dy=c.dy,emitterY=a.emitterY,
     radius=80,facing=c.facing,age=0,duration=.4,effect=t.area_effect}
    for _,b in ipairs(w.actors)do if b.id~=a.id and b.hp>0 and B.trackable(b)then
     local dx,dy=b.x+b.hurtX-x,b.y+b.hurtY-y
     if Shapes.touchesSector(dx,dy,c.dx,c.dy,80,math.rad(35),b.hurtRadius)
       and not S.wallTime(w,x,y,dx,dy,0,-a.emitterY)then S.hit(w,a,b,r,b.x+b.hurtX,b.y+b.hurtY,c)end
    end end
    return true
   end
   return release and release(a,c,r)
  end
  local step=w.stepRevisions
  w.stepRevisions=function(dt)
   if step then step(dt)end
   for i=#w.pShotFX,1,-1 do
    local f=w.pShotFX[i];f.age=f.age+dt
    if f.age>=f.duration or w.winner then table.remove(w.pShotFX,i)end
   end
  end
 end
 function P.hyperMuzzle(a,c,x,y,emissionOffset)
  local px,py=x+a.emitterX+c.dx*a.emitterForward,y+a.emitterY+c.dy*a.emitterForward
  if emissionOffset then local ex,ey=emissionOffset(c.pHyperEmission,0);px,py=px+ex,py+ey end
  return px,py
 end
 function P.drawActor(w,a,x,y,emissionOffset)
  local g=love.graphics
  if a.statuses.p_acid then
   g.setColor(.65,1,.25,.85);g.rectangle('fill',x+4,y+a.hurtY-6,2,3)
   g.setColor(.25,.65,.1,.7);g.rectangle('fill',x-4,y+a.hurtY-2,2,2)
  end
  local c=a.attack
  if c and not c.released and B.config(w.library.moves[c.key]).revision=='p_hyper'then
   local progress=math.max(0,math.min(1,(c.age-(c.qStartupDelay or 0))/.65))
   local px,py=P.hyperMuzzle(a,c,x,y,emissionOffset)
   g.setColor(1,.85,.45,.3+.5*progress);g.circle('fill',px,py,2+4*progress)
   g.setColor(1,1,.8,.8);g.circle('line',px,py,3+5*progress)
  end
 end
 function P.drawBeam(beam,x,y,drawClip,clip,tick,emissionOffset)
  if not clip then return end
  local alpha=math.max(0,1-beam.age/beam.duration)
  local age=beam.age/beam.duration*clip.directions[beam.facing+1].duration_ticks*tick
  local muzzle=beam.muzzle or 8
  for distance=muzzle,beam.length,15 do
   local ex,ey=0,0
   if emissionOffset then ex,ey=emissionOffset(beam.emission,distance-muzzle)end
   drawClip(clip,beam.facing,age,x+beam.dx*distance+ex,y+beam.dy*distance+ey,false,alpha,0)
  end
 end
 -- Pixel-center sector/cover mask. Runs are local logical-pixel rectangles;
 -- they need no stencil attachment and retain native art inside the same cone.
 function P.voiceMask(w,f)
  local runs={};local reach=f.radius or 80;local bound=math.ceil(reach)
  local cover=S.coverQuery(w,f.x,f.y,reach,-f.emitterY)
  local cosine=math.cos(math.rad(35))
  for iy=-bound,bound-1 do
   local start
   for ix=-bound,bound do
    local dx,dy=ix+.5,iy+.5;local square=dx*dx+dy*dy
    local inside=ix<bound and square<=reach*reach
     and dx*f.dx+dy*f.dy>=math.sqrt(square)*cosine
     and not cover(dx,dy)
    if inside and not start then start=ix
    elseif not inside and start then runs[#runs+1]={start,iy,ix-start,1};start=nil end
   end
  end
  return runs
 end
 function P.drawFX(w,f,x,y,drawClip,clip,tick)
  local g=love.graphics;local fraction=math.min(1,f.age/f.duration)
  if f.kind=='water'then
   g.setColor(.55,.85,1,.8*(1-fraction));g.circle('line',x,y,f.radius*fraction)
   if clip then
    g.push('all');g.translate(x,y);local scale=.35+.55*fraction;g.scale(scale,scale)
    drawClip(clip,f.facing,f.age,0,0,false,.65*(1-fraction),0);g.pop()
   end
   return
  end
  local angle=math.atan2(f.dy,f.dx);local runs=P.voiceMask(w,f)
  local sx,sy,sw,sh=g.getScissor()
  g.push('all')
  local ok,err=pcall(function()
   for _,run in ipairs(runs)do
    -- Field painting supplies translation plus uniform scale, without rotation.
    -- Shared rounded endpoints partition adjacent rows without alpha overlap.
    local ax,ay=g.transformPoint(x+run[1],y+run[2])
    local bx,by=g.transformPoint(x+run[1]+run[3],y+run[2]+run[4])
    local left,top=math.floor(math.min(ax,bx)+.5),math.floor(math.min(ay,by)+.5)
    local right,bottom=math.floor(math.max(ax,bx)+.5),math.floor(math.max(ay,by)+.5)
    if sx then left,top=math.max(left,sx),math.max(top,sy);right,bottom=math.min(right,sx+sw),math.min(bottom,sy+sh)end
    if right>left and bottom>top then
     g.setScissor(left,top,right-left,bottom-top)
     for i=1,3 do
      local radius=80*((fraction+(i-1)/3)%1)
      g.setColor(.9,.85,1,.7*(1-fraction));g.arc('line','open',x,y,radius,angle-math.rad(35),angle+math.rad(35))
      if clip then drawClip(clip,f.facing,f.age,x+f.dx*radius,y+f.dy*radius,false,.5*(1-fraction),0)end
     end
    end
   end
  end)
  g.pop()
  if not ok then error(err)end
 end
 return P
end
