-- Detached finishers and safe attack copying. All timers use combat time.
return function(K)
 local S,B,Shapes=K.sim,K.behaviors,K.combat_shapes
 local F={}
 local function active(w,a)return a.hp>0 and not a.withdrawn and w.actors[a.id]==a end
 function F.copyable(r)
  local t=B.config(r)
  -- The original payload, native type and detached art are retained. Special
  -- state machines cannot be replayed without their own actor-side lifecycle.
  return (t.kind=='projectile' or t.kind=='beam') and t.damage>0 and not t.no_damage
   and not t.channel and not t.stream_seconds and not t.cone_degrees and not t.damage_mode
   and (not t.revision or t.revision=='volley') and not t.stockpile
 end
 function F.memory(w,a)
  local m=a.mirrorMemory
  if m and w.time-m.time<=5 and active(w,m.source) then return m end
 end
 function F.clear(w)
  w.finishers={};w.mirrorVolleys={}
  for _,a in ipairs(w.actors)do a.mirrorMemory=nil end
 end
 function F.find(w,c)for _,f in ipairs(w.finishers or {})do if f.cast==c then return f end end end
 function F.isField(t)return t.revision=='blast_rings' or t.revision=='frenzy'end
 local function roots(w,a,c,t,x,y)
  local result={};x,y=x or a.x+a.emitterX,y or a.y+a.emitterY
  for i=1,4 do
   local reach=t.range*i/4;local dx,dy=c.dx*reach,c.dy*reach
   if S.wallTime(w,x,y,dx,dy,0,-a.emitterY) then break end
   result[#result+1]={x=x+dx,y=y+dy,at=.25+(i-1)*.12,index=i}
  end
  return result
 end
 -- Footprint descriptors are shared with the player's hit indicators.
 function F.shapes(w,a,c,live)
  local t=B.config(w.library.moves[c.key]);local f=F.find(w,c)
  local x,y=f and f.x or a.x+a.emitterX,f and f.y or a.y+a.emitterY
  local out={}
  local function circle(cx,cy,r,inner)
   out[#out+1]={kind='circle',x=cx,y=cy,reach=r,inner=inner or 0,radius=0,dx=c.dx,dy=c.dy,
    clipX=x,clipY=y,clip='radial',groundOffset=-a.emitterY}
  end
  if t.revision=='blast_rings' then
   if live and f then
    local _,inner,outer=Shapes.ringBand(f);if outer then circle(x,y,outer,inner)end
   else for i=1,3 do local outer=t.range*(.4+.2*i);circle(x,y,outer,outer-t.radius)end end
  else
   for _,p in ipairs(f and f.roots or roots(w,a,c,t))do
    if not live or f and f.age>=p.at and f.age<p.at+.05 then circle(p.x,p.y,t.radius)end
   end
  end
  return out
 end
 local function beamHit(w,a,c,r)
  local t=B.config(r);local x,y=a.x+a.emitterX,a.y+a.emitterY
  local stop=S.wallTime(w,x,y,c.dx*t.range,c.dy*t.range,t.radius,-a.emitterY)
  for _,b in ipairs(w.actors)do if b.id~=a.id and active(w,b)then
   local hit=S.circleSweep(x,y,c.dx*t.range,c.dy*t.range,b.x+b.hurtX,b.y+b.hurtY,b.hurtRadius+t.radius)
   if hit and (not stop or hit<stop) then
    c.hadHit=S.hit(w,a,b,r,b.x+b.hurtX,b.y+b.hurtY,c)or c.hadHit
   end
  end end
 end
 function F.attach(s)
  local w=s.world;F.clear(w);w.mirrorCopyableMove=F.copyable
  local can=w.canAttack
  w.canAttack=function(a,key,ownOnly)
   if not ownOnly and B.config(w.library.moves[key]).revision=='mirror' and not F.memory(w,a)then
    if not a.mirrorNotice or w.time-a.mirrorNotice>=1 then
     S.event(w,'miss',a,'Mirror Move: nothing to copy');a.mirrorNotice=w.time
     if a.id==1 then s.notice,s.noticeUntil='Mirror Move: nothing to copy',s.age+1.5 end
    end
    return false
   end
   return not can or can(a,key,ownOnly)
  end
  local start=w.onAttackStarted
  w.onAttackStarted=function(a,c,r)
   if start then start(a,c,r)end
   if B.config(r).revision=='mirror' then c.mirror=F.memory(w,a)end
  end
  local before=w.beforeActorStep
  w.beforeActorStep=function(a,input,dt)
   if before then before(a,input,dt)end
   local c=a.attack
   if c and not c.released and B.config(w.library.moves[c.key]).revision=='cannon' then
    local target=not a.tacticalControlled and S.lockedTarget(w,a);local x,y
    if a.tacticalControlled or a.manualAim or a.id==1 and not target then
     if input.aimx then x,y=input.aimx-a.x-a.emitterX,input.aimy-a.y-a.emitterY end
    elseif target then x,y=target.x+target.hurtX-a.x-a.emitterX,target.y+target.hurtY-a.y-a.emitterY end
    if x and (x~=0 or y~=0)then c.dx,c.dy=S.aimDirection(a,x,y);c.facing=S.facing(c.dx,c.dy);a.facing=c.facing end
   end
  end
  local release=w.releaseRevision
  w.releaseRevision=function(a,c,r)
   local t=B.config(r)
   -- Record an opposing release, not a windup, hit or another copied cast.
   if not c.mirrored and t.revision~='mirror' and (t.damage or 0)>0 then
    for _,b in ipairs(w.actors)do if b.id~=a.id and active(w,b) then
     local dx,dy=b.x-a.x,b.y-a.y
     if dx*dx+dy*dy<=120^2 and not S.wallTime(w,a.x,a.y,dx,dy,0,0)then
      b.mirrorMemory=F.copyable(r) and {key=c.key,time=w.time,source=a}or nil
     end
    end end
   end
   if F.isField(t)then
    local f={owner=a,cast=c,recipe=r,tune=t,x=a.x+a.emitterX,y=a.y+a.emitterY,
     emitterY=a.emitterY,age=0,hit={},kind=t.revision,radius=t.range,
     tickSeconds=w.library.timebase.seconds_per_tick/(t.release_speed or 1)}
    if f.kind=='blast_rings' then c.ringOriginX,c.ringOriginY=a.x,a.y end
    f.duration=t.revision=='blast_rings' and 51*f.tickSeconds or .96
    if t.revision=='frenzy'then f.roots=roots(w,a,c,t,f.x,f.y)end
    w.finishers[#w.finishers+1]=f;return true
   elseif t.revision=='cannon' then
    local x,y=a.x+a.emitterX,a.y+a.emitterY
    local stop=S.wallTime(w,x,y,c.dx*t.range,c.dy*t.range,t.radius,-a.emitterY)
    w.beams[#w.beams+1]={owner=a.id,key=c.key,attack=c,x=x,y=y,dx=c.dx,dy=c.dy,
     facing=c.facing,length=t.range*(stop or 1),age=0,duration=.36}
    local fx=S.effect(w,t.release,x,y,c.facing)
    if fx then fx.releaseKey=c.key end
    beamHit(w,a,c,r);c.spentContact=true
    return true
   elseif t.revision=='mirror'then
    local m=c.mirror;if not m then return true end
    local source=w.library.moves[m.key];local st=B.config(source)
    local copy={id=c.id,key=m.key,age=0,release=0,facing=c.facing,dx=c.dx,dy=c.dy,
     damageScale=.7,mirrored=true,hit={},hadHit=false}
    c.copyCast=copy
    S.effect(w,t.impact,a.x+a.hurtX,a.y+a.hurtY,c.facing)
    B.release(w,a,copy,source,S)
    if st.kind=='beam'then beamHit(w,a,copy,source)
    elseif (st.hit_count or 1)>1 then
     w.mirrorVolleys[#w.mirrorVolleys+1]={owner=a,cast=copy,recipe=source,age=0,shots=1}
    end
    S.event(w,'self',a,'Mirror Move: '..source.name)
    if a.id==1 then s.notice,s.noticeUntil='Mirror Move: '..source.name,s.age+1.5 end
    return true
   end
   return release and release(a,c,r)
  end
  local push=w.hitPush
  w.hitPush=function(a,b,r,c,shot)
   if B.config(r).revision=='blast_rings'then return c.blastStage==3 and 12 or 0 end
   return push and push(a,b,r,c,shot)
  end
  local after=w.afterHit
  w.afterHit=function(a,b,r,c,amount,shot)
   if after then after(a,b,r,c,amount,shot)end
   if amount>0 and B.config(r).revision=='frenzy'then B.status(b,{status='root',status_duration=1},w,a)end
  end
  local step=w.stepRevisions
  w.stepRevisions=function(dt)
   if step then step(dt)end
   if w.winner then F.clear(w);return end
   for i=#w.mirrorVolleys,1,-1 do
    local v=w.mirrorVolleys[i];v.age=v.age+dt;local t=B.config(v.recipe)
    while active(w,v.owner) and v.shots<t.hit_count and v.age>=v.shots*t.hit_interval do
     v.shots=v.shots+1;B.projectile(w,v.owner,v.cast,v.recipe,S,v.shots)
    end
    if not active(w,v.owner) or v.shots>=t.hit_count then table.remove(w.mirrorVolleys,i)end
   end
   for i=#w.finishers,1,-1 do
    local f=w.finishers[i];f.age=f.age+dt
    if not active(w,f.owner) or f.age>=f.duration then table.remove(w.finishers,i)
    else
     local contacts={}
     if f.kind=='blast_rings'then
      local stage,inner,outer=Shapes.ringBand(f)
      if stage then
       contacts[1]={x=f.x,y=f.y,inner=inner,radius=outer,stage=stage}
       if w.surfaces and stage~=f.surfaceStage then
        w.surfaces:heatRing(f.x,f.y-f.emitterY,inner,outer,f.owner,f.cast)
        f.surfaceStage=stage
       end
      end
     else for _,p in ipairs(f.roots)do
      if not p.erupted and f.age>=p.at then
       p.erupted=true;contacts[#contacts+1]={x=p.x,y=p.y,radius=f.tune.radius,stage=1}
       local clip=w.library.effects[tostring(f.tune.area_effect)]
       local speed=clip.directions[f.cast.facing+1].duration_ticks*w.library.timebase.seconds_per_tick/.35
       local fx=S.effect(w,f.tune.area_effect,p.x,p.y-f.emitterY,f.cast.facing,nil,speed)
       fx.offsetScale=0
      end
     end end
     for _,p in ipairs(contacts)do for _,b in ipairs(w.actors)do
      local dx,dy=b.x+b.hurtX-p.x,b.y+b.hurtY-p.y;local distance=math.sqrt(dx*dx+dy*dy)
      local key=b.id..':'..p.stage
      if b.id~=f.owner.id and active(w,b) and not f.hit[key] and distance-b.hurtRadius<=p.radius
       and distance+b.hurtRadius>=(p.inner or 0)
       and not S.wallTime(w,f.x,f.y,b.x+b.hurtX-f.x,b.y+b.hurtY-f.y,0,-f.emitterY)then
       -- One admission/accuracy roll per band or entire root cast.
       f.hit[key]=true;f.cast.blastStage=p.stage
       f.cast.damageScale=f.kind=='blast_rings' and ({.47,.32,.21})[p.stage] or 1
       f.cast.hadHit=S.hit(w,f.owner,b,f.recipe,b.x+b.hurtX,b.y+b.hurtY,f.cast)or f.cast.hadHit
      end
     end end
    end
   end
  end
 end
 function F.draw(w,f,x,y)
  local g=love.graphics
  local cover=S.coverQuery(w,f.x,f.y,f.tune.range+f.tune.radius,-f.emitterY)
  if f.kind=='blast_rings'then
   local stage,inner,outer=Shapes.ringBand(f);if not stage then return end
   local count=math.ceil(outer*2*math.pi/3)
   for i=1,count do local angle=i/count*math.pi*2
    for band=0,2 do local r=inner+(outer-inner)*band/2;local dx,dy=math.cos(angle)*r,math.sin(angle)*r
     if not cover(dx,dy)then
      local px,py=math.floor(x+dx),math.floor(y+dy);local h=3+(i*7+math.floor(f.age*60))%6
      g.setColor(1,.22,.04,.9);g.rectangle('fill',px-1,py-h,3,h+1)
      g.setColor(1,.75,.12,1);g.rectangle('fill',px,py-h+2,2,h-1)
      g.setColor(1,.97,.65,1);g.rectangle('fill',px,py-1,1,2)
     end
    end
   end
  else
   for _,p in ipairs(f.roots)do
    local px,py=x+p.x-f.x,y+p.y-f.y;local age=f.age-p.at
    if age>=-.25 and age<.28 then
     for i=1,8 do local angle=i*math.pi/4;local r=f.tune.radius*.8
      local dx,dy=p.x-f.x+math.cos(angle)*r,p.y-f.y+math.sin(angle)*r
      if not cover(dx,dy)then
       local rx,ry=math.floor(x+dx),math.floor(y+dy)
       if age<0 then g.setColor(.65,.43,.18,.65);g.rectangle('fill',rx,ry,2,1)
       else
        local h=math.floor(16*math.sin(math.pi*math.min(1,age/.28)))
        g.setColor(.25,.4,.08,1);g.polygon('fill',rx-2,ry,rx+2,ry,rx+math.cos(angle)*3,ry-h)
        g.setColor(.65,.8,.2,1);g.line(rx,ry,rx+math.cos(angle)*3,ry-h)
       end
      end
     end
    end
   end
  end
 end
 function F.charge(a,x,y)
  local c=a.attack;local g=love.graphics
  local progress=math.min(1,c.age/c.release)
  local mx,my=x+a.emitterX+c.dx*a.emitterForward,y+a.emitterY+c.dy*a.emitterForward
  for i=1,8 do
   local phase=(c.age*2+i/8)%1;local angle=i*2.39996
   local radius=12*(1-phase)
   local px,py=math.floor(mx+math.cos(angle)*radius),math.floor(my+math.sin(angle)*radius)
   g.setColor(.3,.75,1,.4+.5*phase);g.rectangle('fill',px,py,2,2)
   g.setColor(.85,1,1,.8);g.rectangle('fill',px,py,1,1)
  end
  g.setColor(.65,.93,1,.2+.3*progress);g.circle('fill',mx,my,2+2*progress)
 end
 function F.cannon(beam,x,y,drawClip,clip,tick)
  local g=love.graphics;local fade=math.min(1,(beam.duration-beam.age)/.16)
  g.setColor(.2,.62,1,.7*fade);g.setLineWidth(10);g.line(x,y,x+beam.dx*beam.length,y+beam.dy*beam.length)
  g.setColor(.7,.94,1,.95*fade);g.setLineWidth(5);g.line(x,y,x+beam.dx*beam.length,y+beam.dy*beam.length)
  g.setColor(.95,1,1,fade);g.setLineWidth(2);g.line(x,y,x+beam.dx*beam.length,y+beam.dy*beam.length);g.setLineWidth(1)
  if clip then
   local age=beam.age/beam.duration*clip.directions[beam.facing+1].duration_ticks*tick
   for distance=8,beam.length-5,12 do drawClip(clip,beam.facing,age,x+beam.dx*distance,y+beam.dy*distance,false,.65*fade,0)end
  end
 end
 return F
end
