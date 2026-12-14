-- Stationary fields and expanding fronts share combat time and cover geometry.
return function(K)
 local S,B=K.sim,K.behaviors
 local Z={}
 function Z.kind(t)return t.revision=='fire_ring' or t.revision=='scent_patch' or t.revision=='heat_ring' or t.revision=='sand_tomb'end
 function Z.point(w,a,c,t)
  local x,y=a.x+a.emitterX,a.y+a.emitterY
  if t.revision=='heat_ring' then return x,y end
  local reach=t.range;local target=S.lockedTarget(w,a)
  if target and not a.manualAim then
   local dx,dy=target.x+target.hurtX-x,target.y+target.hurtY-y
   reach=math.min(reach,math.sqrt(dx*dx+dy*dy))
  end
  if t.revision=='sand_tomb' and c.groundX and (a.id~=1 and not a.unionHeld or target and not a.manualAim) then
   local dx,dy=c.groundX-a.x,c.groundY-a.y
   reach=math.min(t.range,math.sqrt(dx*dx+dy*dy))
  end
  local wall=S.wallTime(w,x,y,c.dx*reach,c.dy*reach,0,-a.emitterY)
  if wall then reach=math.max(0,reach*wall-1)end
  return x+c.dx*reach,y+c.dy*reach
 end
 function Z.find(w,c)for _,f in ipairs(w.combatZones or {})do if f.cast==c then return f end end end
 function Z.clear(w)w.combatZones={}end
 -- Swept segment against an annulus: detects a fast crossing even if both
 -- endpoints are outside, while a body remaining in the empty center is safe.
 local function crosses(px,py,x,y,inner,outer)
  local dx,dy=x-px,y-py;local den=dx*dx+dy*dy
  local t=den>0 and math.max(0,math.min(1,-(px*dx+py*dy)/den))or 0
  local nx,ny=px+t*dx,py+t*dy
  return nx*nx+ny*ny<=outer*outer and math.max(px*px+py*py,x*x+y*y)>=inner*inner
 end
 local function visible(w,f,b)
  return not S.wallTime(w,f.x,f.y,b.x+b.hurtX-f.x,b.y+b.hurtY-f.y,0,-f.emitterY)
 end
 -- A target can dodge through the pit. Once hit it can be pulled again on
 -- re-entry, but never pays the entry damage twice for the same cast.
 local function sandContact(w,f,b,dt)
  if b.dodge or B.phaseAmount(b)>0 or not visible(w,f,b) then f.coreTime[b]=nil;return end
  local dx,dy=f.x-b.x,f.y-f.emitterY-b.y
  local distance=math.sqrt(dx*dx+dy*dy)
  if distance>f.radius+b.hurtRadius then f.coreTime[b]=nil;return end
  if not f.hit[b] then
   f.hit[b]=S.hit(w,f.owner,b,f.recipe,b.x+b.hurtX,b.y+b.hurtY,f.cast,1)
  end
  local admitted=f.cast.sandVictims and f.cast.sandVictims[b]
  if not admitted or b.statuses.protect or b.hp<=0 then f.coreTime[b]=nil;return end
  if distance>.01 then
   local fraction=math.min(1,12*dt/distance)
   S.sweepBody(w,b,dx*fraction,dy*fraction,false)
  end
  if (b.x-f.x)^2+(b.y-(f.y-f.emitterY))^2>5^2 then f.coreTime[b]=nil;return end
  local time=(f.coreTime[b] or 0)+dt
  if time>=.5-1e-8 then
   time=time-.5
   S.periodicDamage(w,f.owner,b,2,'Sand Tomb')
  end
  f.coreTime[b]=time
 end
 function Z.attach(s)
  local w=s.world;w.combatZones={}
  local start=w.onAttackStarted
  w.onAttackStarted=function(a,c,r)
   if start then start(a,c,r)end
   if B.config(r).revision=='skull' then a.statuses.skull_guard={remaining=math.huge,elapsed=0,ticks=0,cast=c}end
  end
  local validate=w.validateStatus
  w.validateStatus=function(a,key,status)
   if key=='skull_guard' then return a.hp>0 and not a.withdrawn and a.attack==status.cast and a.attack.age<a.attack.release end
   return not validate or validate(a,key,status)
  end
  local release=w.releaseRevision
  w.releaseRevision=function(a,c,r)
   local t=B.config(r)
   if Z.kind(t) then
    local x,y=Z.point(w,a,c,t)
    local f={owner=a,cast=c,recipe=r,tune=t,kind=t.revision,x=x,y=y,emitterY=a.emitterY,
     age=0,reach=0,duration=t.revision=='heat_ring' and t.range/t.wave_speed or t.status_duration,
     radius=t.radius,previous={},inside={},last={},hit={},nextMote=0}
    if f.kind=='fire_ring' then
      -- The stationary rim and its damage contacts share its ground-plane center.
      c.ringOriginX,c.ringOriginY=f.x,f.y-f.emitterY
    elseif f.kind=='heat_ring' then
      c.ringOriginX,c.ringOriginY=a.x,a.y
    elseif f.kind=='sand_tomb' then
      f.coreTime={}
      if w.surfaces then w.surfaces:depositSand(x,y-a.emitterY,f.radius,false,a) end
    end
    -- Bound persistent fields per side and kind; a new cast replaces its predecessor.
    for i=#w.combatZones,1,-1 do local old=w.combatZones[i]
     if old.owner.id==a.id and old.kind==f.kind then table.remove(w.combatZones,i)end
    end
    w.combatZones[#w.combatZones+1]=f
    S.event(w,'self',a,r.name);return true
   elseif t.revision=='skull' then a.statuses.skull_guard=nil
   elseif t.revision=='light_screen' then
    B.status(a,t,w,a);a.statuses.light_screen.pulse=.22
    S.event(w,'self',a,'Light Screen');return true
   end
   return release and release(a,c,r)
  end
  local damage=w.contactDamage
  w.contactDamage=function(a,b,r,c,shot,count,contact)
   if not r.adaptation then r=w.library.moves[r.id] or r end
   local amount=damage(a,b,r,c,shot,count,contact);c.screenContact=nil
   if (not w.mistyStats or not w.mistyStats.managesShields(w,a,b,r,c))and amount and amount>0 and b.statuses.light_screen and r.category=='special' and not B.config(r).damage_mode then
    amount=math.max(1,math.floor(amount*.5));c.screenContact=b
   end
   return amount
  end
  local after=w.afterHit
  w.afterHit=function(a,b,r,c,amount,shot)
   if after then after(a,b,r,c,amount,shot)end
   if amount>0 and B.config(r).revision=='sand_tomb' then
    c.sandVictims=c.sandVictims or {}
    c.sandVictims[b]=true
   end
   if not b.attack then b.statuses.skull_guard=nil end
   if amount>0 and c.screenContact==b and b.statuses.light_screen then b.statuses.light_screen.pulse=.22 end
  end
  local step=w.stepRevisions
  w.stepRevisions=function(dt)
   if step then step(dt)end
   for _,a in ipairs(w.actors)do
    local screen=a.statuses.light_screen
    if screen then screen.pulse=math.max(0,(screen.pulse or 0)-dt)end
   end
   if w.winner then return end
   for i=#w.combatZones,1,-1 do
    local f=w.combatZones[i];local prior=f.reach;local used=math.min(dt,f.duration-f.age)
    f.age=f.age+used
    if f.kind=='heat_ring' then
     f.reach=math.min(f.tune.range,f.age*f.tune.wave_speed)
     if w.surfaces then w.surfaces:heatRing(f.x,f.y-f.emitterY,math.max(0,prior-f.radius),f.reach+f.radius,f.owner,f.cast) end
    elseif f.kind=='fire_ring' and w.surfaces and not f.surfaceLit then
     w.surfaces:heatRing(f.x,f.y-f.emitterY,math.max(0,f.radius-2.5),f.radius+2.5,f.owner,f.cast)
     f.surfaceLit=true
    end
    for _,b in ipairs(w.actors)do if b.id~=f.owner.id and S.castCanHit(b,f.cast.id) and b.hp>0 and not b.withdrawn then
     local x,y=b.x+b.hurtX-f.x,b.y+b.hurtY-f.y;local d=math.sqrt(x*x+y*y)
     local previous=f.previous[b] or {x,y};f.previous[b]={x,y}
     if f.kind=='sand_tomb' then
      sandContact(w,f,b,used)
     elseif f.kind=='scent_patch' then
      -- Occupancy is measured at the feet; scent reveals camouflage without
      -- permitting attacks against underground/airborne phase invulnerability.
      local inPatch=(b.x-f.x)^2+(b.y-(f.y-f.emitterY))^2<=f.radius^2
      if inPatch and visible(w,f,b) and not S.dodgeInvulnerable(w,b) and B.phaseAmount(b)<1 then
       local admitted=B.status(b,{status='scented',status_duration=1},w,f.owner)
       if admitted and f.age>=(f.nextMote or 0)then
        S.effect(w,f.tune.area_effect,b.x+b.hurtX,b.y+b.hurtY,f.cast.facing,b)
        f.nextMote=f.age+1
       end
      end
     else
      local inner,outer
      if f.kind=='fire_ring' then inner=math.max(0,f.radius-2.5-b.hurtRadius);outer=f.radius+2.5+b.hurtRadius
      else inner=math.max(0,prior-f.radius-b.hurtRadius);outer=f.reach+f.radius+b.hurtRadius end
      local touches=crosses(previous[1],previous[2],x,y,inner,outer)
      local attempt=touches and (f.kind=='heat_ring' and not f.hit[b] or f.kind=='fire_ring' and not f.inside[b] and w.time>=(f.last[b]or -1))
      f.inside[b]=d>=inner and d<=outer
      if attempt and visible(w,f,b) then
       f.last[b]=w.time+1;f.hit[b]=true
       local dx,dy=S.normalize(x,y)
       f.cast.hadHit=S.hit(w,f.owner,b,f.recipe,b.x+b.hurtX,b.y+b.hurtY,f.cast,1,dx,dy)or f.cast.hadHit
      end
     end
    end end
    if f.age>=f.duration-1e-8 then table.remove(w.combatZones,i)end
   end
  end
 end
 -- Sample the whole circle evenly even while only the first few flames
 -- are visible. Each tongue keeps its own shape and flicker as it expands.
 local function heatFlames(f)
  local rng=love.math.newRandomGenerator(f.cast.id or 1)
  local layers={}
  for layer=1,3 do
   local list={}
   local rotation=rng:random()*2*math.pi
   for i=1,math.ceil(2*math.pi*f.tune.range/5)+1 do
    local angle=rotation+i*2.39996323
    list[i]={dx=math.cos(angle),dy=math.sin(angle),offset=(layer-2)*3+rng:random()*3-1.5,
     width=rng:random(3,6),height=rng:random(3,10),lean=rng:random(-2,2),
     phase=rng:random()*2*math.pi,rate=rng:random(12,25),spark=rng:random()<.18,
     burnout=.57+.43*rng:random()}
   end
   layers[layer]=list
  end
  return layers
 end
 local function drawHeatWave(f,x,y,cover)
  f.flames=f.flames or heatFlames(f)
  local g=love.graphics
  local count=math.max(3,math.ceil(2*math.pi*f.reach/5))
  local progress=f.reach/f.tune.range
  for layer,flames in ipairs(f.flames)do
   for i=1,count do
    local p=flames[i]
    local flicker=math.sin(p.phase+f.age*p.rate)
    local radius=math.max(0,f.reach+p.offset+flicker)
    local dx,dy=p.dx*radius,p.dy*radius
    local life=math.min(1,math.max(0,(p.burnout-progress)/.43))
    if life>0 and (life>.35 or flicker>1-life*5) and not cover(dx,dy)then
     local px,py=math.floor(x+dx),math.floor(y+dy)
     local h=math.max(1,math.floor((p.height+2*flicker)*life))
     local width=math.max(1,math.ceil(p.width*life))
     local lean=math.floor(p.lean+flicker+.5)
     g.setColor(.82,.14+.035*layer,.035,1)
     g.rectangle('fill',px-2,py-math.floor(h*.6),width,math.max(1,math.ceil(h*.6)))
     g.setColor(1,.39+.1*layer+.07*flicker,.06,1)
     local shoulder=math.max(1,math.floor(h*.68))
     g.rectangle('fill',px-1,py-shoulder,math.max(1,width-1),shoulder)
     g.rectangle('fill',px+lean,py-h,math.max(1,width-3),h-shoulder+1)
     g.setColor(1,.83+.09*flicker,.38,1)
     g.rectangle('fill',px,py-math.floor(h*.4),math.min(2,width),math.floor(h*.4)+1)
     if p.spark and life>.45 and flicker>0 then
      g.rectangle('fill',px+lean*2,py-h-2-math.floor(flicker*3),1,2)
     end
    end
   end
  end
 end
 -- Render on native pixel coordinates at foot height, clipped along the same
 -- radial lines as damage. Pixel flames replace the omitted battlefield art.
 function Z.draw(w,f,x,y)
  local g=love.graphics;local fade=math.min(1,(f.duration-f.age)/.25)
  local cover=S.coverQuery(w,f.x,f.y,f.kind=='heat_ring' and f.reach+6 or f.radius,-f.emitterY)
  if f.kind=='heat_ring' then
   drawHeatWave(f,x,y,cover)
   return
  end
  if f.kind=='sand_tomb' then
   -- Broken concentric banks and three curling streams funnel grains into
   -- the dark five-pixel sink. All samples use the pit's cover mask.
   local radius=f.radius
   for ring=1,4 do
    local bank=radius*(.24+.2*(ring-1))
    for i=0,39 do
     local angle=i*math.pi/20
     local r=bank+1.4*math.sin(3*angle+ring-f.age*1.5)
     local dx,dy=r*math.cos(angle),r*math.sin(angle)
     if not cover(dx,dy) then
      g.setColor(.55,.34,.13,(.18+.06*ring)*fade)
      g.rectangle('fill',math.floor(x+dx)-2,math.floor(y+dy),4,2)
     end
    end
   end
   for arm=0,2 do
    for i=0,39 do
     local t=i/39
     local radiusHere=4+(radius-4)*t
     local angle=arm*math.pi*2/3+4.4*t-f.age*2.8
     local dx,dy=math.cos(angle)*radiusHere,math.sin(angle)*radiusHere
     if not cover(dx,dy) then
      local px,py=math.floor(x+dx),math.floor(y+dy)
      g.setColor(.59,.38,.15,.7*fade);g.rectangle('fill',px-1,py,3,2)
      g.setColor(.98,.79,.46,(1-.38*t)*fade);g.rectangle('fill',px,py-1,2,1)
     end
    end
   end
   g.setColor(.32,.19,.10,.88*fade);g.ellipse('fill',x,y,5,3)
   g.setColor(.17,.11,.08,.85*fade);g.ellipse('fill',x,y,3,2)
   for i=1,32 do
    local t=(i*.618-f.age*.48)%1
    local r=2+t*radius
    local angle=i*2.4+4*t-f.age*2.8
    local dx,dy=r*math.cos(angle),r*math.sin(angle)
    if not cover(dx,dy) then
     g.setColor(1,.86,.56,(.62+.3*t)*fade)
     g.rectangle('fill',math.floor(x+dx),math.floor(y+dy-2*math.sin(math.pi*t)),1+i%2,1)
    end
   end
   return
  end
  if f.kind=='scent_patch' then
   g.setColor(.88,.55,.85,.18*fade);g.circle('line',x,y,f.radius)
   for i=1,28 do
    local angle=i*2.39996+f.age*.12;local radius=f.radius*math.sqrt(i/28)
    local dx,dy=math.cos(angle)*radius,math.sin(angle)*radius
    if not cover(dx,dy)then
     g.setColor(1,.65,.9,.65*fade);g.rectangle('fill',math.floor(x+dx),math.floor(y+dy-3-math.sin(f.age*3+i)*2),2,2)
    end
   end
   return
  end
  local r=f.radius
  local count=math.max(8,math.ceil(2*math.pi*r/4));local tick=math.floor(f.age*18)
  for i=1,count do
   local angle=i/count*2*math.pi;local dx,dy=math.cos(angle)*r,math.sin(angle)*r
   if not cover(dx,dy)then
    local px,py=math.floor(x+dx),math.floor(y+dy);local h=3+(i*7+tick*3)%5
    g.setColor(1,.2,.04,.65*fade);g.rectangle('fill',px-2,py-h,4,h+2)
    g.setColor(1,.68,.12,.9*fade);g.rectangle('fill',px-1,py-h+2,2,h)
    g.setColor(1,.95,.55,.85*fade);g.rectangle('fill',px,py-1,1,2)
   end
  end
 end
 function Z.drawScreen(a,x,y)
  local screen=a.statuses.light_screen;if not screen then return end
  local g=love.graphics;local flash=(screen.pulse or 0)>0;local r=math.max(7,a.hurtRadius+4)
  local fade=math.min(1,screen.remaining/.3)
  local points={}
  for i=0,5 do local angle=-math.pi/2+i*math.pi/3
   points[#points+1]=math.floor(x+math.cos(angle)*r+.5);points[#points+1]=math.floor(y+math.sin(angle)*r+.5)
  end
  g.setColor(.6,.85,1,(flash and .3 or .08)*fade);g.polygon('fill',points)
  g.setColor(.8,.96,1,(flash and 1 or .45)*fade);g.setLineWidth(1);g.polygon('line',points)
 end
 return Z
end
