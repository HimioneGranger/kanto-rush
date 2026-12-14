-- Presentation only. Descriptors stay in collision coordinates; rendered pixels
-- use the same projection to foot height as cover queries, below all sprites.
return function(K,Vines,Terrain,Zones,Finishers,GroundZones)
 local S,B,Shapes=K.sim,K.behaviors,K.combat_shapes
 local I={dim=.24,bright=.60,contactFlash=3/60}
 local pi=math.pi
 local colors={FIRE={1,.77,.55},WATER={.60,.88,1},ICE={.75,.97,1},GRASS={.70,1,.68},
  ELECTRIC={1,.96,.60},PSYCHIC={1,.72,.94},POISON={.90,.74,1},GHOST={.86,.78,1},
  ROCK={1,.88,.68},GROUND={1,.85,.65},STEEL={.80,.91,1},FIGHTING={1,.80,.66}}
 function I.eligible(t)
  return t.revision~='fissure' and t.revision~='q_glare' and t.revision~='q_kinesis' and t.revision~='future' and t.kind~='projectile' and t.kind~='self' and t.kind~='beam'
   and t.electric_kind~='bolt' and t.revision~='drain' and (t.range or 0)>0
 end
 function I.visible(s)
  local a=s.world.actors[s.unionSeat or 1]
  return a.hp>0 and not a.withdrawn and not s.world.winner and not s.cut and not s.transfer
   and not s.page and not s.ball and not s.outcome and not s.introPrompt and (s.intro or 0)<=0
 end
 local function find(list,cast)
  for _,f in ipairs(list or {}) do if f.cast==cast or f.attack==cast then return f end end
 end
 -- No target hurt-radius is added: this is the attack footprint. Contact occurs
 -- when the opponent's hurtbox overlaps it, rather than only its center.
 function I.describe(w,a,c,live)
  if c.oStopped then return {}end
  local t=S.config(w.library.moves[c.key]);local x,y=a.x+a.emitterX,a.y+a.emitterY
  local function shape(kind,values)
   local p={kind=kind,x=x,y=y,dx=c.dx,dy=c.dy,reach=t.range,radius=t.radius or 0,
    half=math.rad(t.contact_half_angle or t.cone_degrees or 0),
    clipX=x,clipY=y,groundOffset=-a.emitterY,clip='radial'}
   for k,v in pairs(values or {})do p[k]=v end
   return p
  end
  if Zones and Zones.kind(t) then
   local f=live and Zones.find(w,c);local zx,zy=Zones.point(w,a,c,t)
   if f then zx,zy=f.x,f.y end
   if t.revision=='heat_ring' then
    local r=f and f.reach or t.range
    return {shape('circle',{x=zx,y=zy,clipX=zx,clipY=zy,reach=r+(live and t.radius or 0),inner=live and math.max(0,r-t.radius)or 0})}
   end
   return {shape('circle',{x=zx,y=zy,clipX=zx,clipY=zy,reach=t.radius+(t.revision=='fire_ring'and 2.5 or 0),
    inner=t.revision=='fire_ring'and math.max(0,t.radius-2.5)or 0})}
  end
  if Finishers and Finishers.isField(t) then return Finishers.shapes(w,a,c,live)end
  if t.revision=='r_haze'then return {shape('circle',{x=a.x,y=a.y,clipX=a.x,clipY=a.y,groundOffset=0})}end
  if t.revision=='flow_explosion'or t.revision=='flow_selfdestruct'then
   return {shape('circle',{x=a.x,y=a.y,reach=t.radius,radius=0,clipX=a.x,clipY=a.y,groundOffset=0})}
  end
  if t.revision=='flow_twister'then
   local field
   for _,v in ipairs(w.tFlow and w.tFlow.vortices or {})do if v.cast==c then field=v;break end end
   return {shape('circle',{x=field and field.x or a.x,y=field and field.y or a.y,reach=24,radius=0,clipX=a.x,clipY=a.y,groundOffset=0})}
  end
  if t.revision=='p_voice'then return {shape('sector',{half=math.rad(35),reach=80})}end
  if GroundZones and GroundZones.owns(t)and(t.revision=='s_quake'or t.revision=='s_magnitude'or t.revision=='s_gas'or t.revision=='s_smog')then return {GroundZones.describe(w,a,c)}end
  if not live and c.key:match(':MOVE_SURF$') then
   return {shape('sector',{reach=t.lunge_distance+t.range})}
  end
  if c.totalReach then return {shape('sector',{reach=live and c.contactReach or c.totalReach})} end
  if t.center_on_feet then return {shape('circle',{x=a.x,y=a.y,clipX=a.x,clipY=a.y,groundOffset=0})} end
  if t.kind=='area' then return {shape('circle')} end
  if t.kind=='strike' then
   local sx,sy=Shapes.strikePoint(w,a,c,t,B.trackable)
   return {shape('strike',{x=sx,y=sy,reach=t.radius,minRange=t.min_range,maxRange=t.range,clip='omit'})}
  end
  if t.kind=='ground' then
   local gx,gy=Terrain.markPoint(w,S,a,c)
   if not gx then return {} end
   return {shape('circle',{x=gx,y=gy,reach=t.radius,clipX=gx,clipY=gy,groundOffset=0})}
  end
  if t.kind=='vines' then
   local v=live and find(w.vines,c)
   local probe=v or {dx=c.dx,dy=c.dy,tune=t}
   local shapes={shape('circle',{x=x+c.dx*t.range,y=y+c.dy*t.range,reach=t.vine_sweet_padding or 0,clip='omit',weight=.85})}
   -- Telegraph the actual two tip trajectories, not the non-damaging vine body.
   for _,side in ipairs({-1,1}) do
    local points={};local px,py
    for i=0,48 do
     local phase=i/48;local tx,ty=Vines.point(probe,side,Vines.extension(probe,phase),phase)
     tx,ty=x+tx,y+ty
     if px and S.wallTime(w,px,py,tx-px,ty-py,t.radius,-a.emitterY) then break end
     points[#points+1]={tx,ty};px,py=tx,ty
    end
    shapes[#shapes+1]=shape('path',{points=points,clip='none',weight=.55,dotted=true})
    if v then
     local tx,ty=Vines.point(v,side,v.progress,v.phase)
     shapes[#shapes+1]=shape('circle',{x=v.x+tx,y=v.y+ty,reach=t.radius,clip='omit'})
    end
   end
   return shapes
  end
  if t.kind=='electric' and t.electric_kind=='wave' then
   local f=live and find(w.electric,c)
   return {shape('sector',{x=f and f.x or x,y=f and f.y or y,clipX=f and f.x or x,clipY=f and f.y or y,
    reach=f and f.reach or t.range,inner=f and math.max(0,f.reach-8-t.radius) or 0})}
  end
  local p=shape('sector')
  if t.kind=='electric' or not t.contact_half_angle then
   local stop=S.wallTime(w,x,y,c.dx*t.range,c.dy*t.range,t.radius,-a.emitterY)
   p.reach=t.range*(stop or 1)
  end
  return {p}
 end
 local function entry(w,a,c)
  local e=find(w.attackIndicators,c)
  if not e then
   e={owner=a,cast=c,color=colors[w.library.moves[c.key].move_type] or {.90,.94,1}}
   w.attackIndicators[#w.attackIndicators+1]=e
  end
  return e
 end
 function I.attach(s)
  local w=s.world;w.attackIndicators={}
  local release=w.releaseRevision
  w.releaseRevision=function(a,c,r)
   if a.id==(s.unionSeat or 1) and I.eligible(S.config(r)) then
    local e=entry(w,a,c)
    -- Instant circles/strikes must remain at their actual release position,
    -- even if the target or caster moves during the brief contact flash.
    e.fixed=I.describe(w,a,c,false);e.releasedAt=w.time
   end
   return release and release(a,c,r)
  end
  local after=w.afterStep
  w.afterStep=function(dt)if after then after(dt)end;I.step(s)end
 end
 function I.step(s)
  local w=s.world;local a=w.actors[s.unionSeat or 1];local c=a.attack
  for _,f in ipairs(w.finishers or {})do if f.owner==a then entry(w,a,f.cast)end end
  if c and I.eligible(S.config(w.library.moves[c.key])) then entry(w,a,c) end
  for index=#w.attackIndicators,1,-1 do
   local e=w.attackIndicators[index];local cast=e.cast;local t=S.config(w.library.moves[cast.key])
   local owned=e.owner==a and a.hp>0 and not a.withdrawn and not w.winner
   local current=owned and a.attack==cast
   local elapsed=cast.age-cast.release
   local live,windup=false,current and elapsed<0
   if current and not windup then
    if t.channel then live=not cast.channelStopped
    elseif t.kind=='vines' then
     local v=find(w.vines,cast)
     live=v and (not v.retractAge or v.retractAge<I.contactFlash)
     if live and v.retractAge and not e.vineContact then e.vineContact=I.describe(w,a,cast,true)end
    elseif t.kind=='electric' and t.electric_kind=='wave' then live=find(w.electric,cast)~=nil
    elseif t.kind=='ground' then live=t.warning_seconds==nil and elapsed<I.contactFlash
    elseif t.kind=='area' or t.kind=='strike' or t.kind=='electric' then live=elapsed<I.contactFlash
    else
     local active,count,interval=Shapes.contactTiming(w,cast,t)
     if t.revision=='comet' then count=math.min(count,2) end -- third punch is a projectile
     local pulse=math.floor(elapsed/interval)
     live=pulse<count and elapsed-pulse*interval<active
    end
   end
   -- A launched wave/ground warning can outlive the casting pose.
   if owned and not current then
    if t.kind=='electric' and t.electric_kind=='wave' then live=find(w.electric,cast)~=nil
    end
   end
   if owned and Zones and t.revision=='heat_ring' then live=Zones.find(w,cast)~=nil end
   -- A falling rock is still a warning until its actual landing/contact tick.
   if owned and t.kind=='ground' and e.releasedAt and t.warning_seconds~=nil then
    local landsAt=e.releasedAt+t.warning_seconds
    windup=w.time<landsAt
    live=w.time>=landsAt and w.time<landsAt+I.contactFlash
   end
   if owned and Finishers and Finishers.isField(t) and cast.released then
    local f=Finishers.find(w,cast)
    live=f and #Finishers.shapes(w,a,cast,true)>0
    windup=false
   end
   local hold=false
   if live then
    if e.phase~='active' then e.activeAt=w.time end
   elseif current and not (Finishers and Finishers.isField(t)) and not windup and e.phase=='active' and w.time-e.activeAt<I.contactFlash then
    -- Very short contact windows still get three readable 60 Hz frames.
    -- Preserve the contact footprint rather than following a retracting sprite.
    live,hold=true,true
   end
   if live or windup then
    local fixed=e.fixed and not (Finishers and Finishers.isField(t)) and t.revision~='heat_ring' and (t.kind=='area' or t.kind=='strike' or t.kind=='ground' or t.kind=='electric' and t.electric_kind=='bolt')
    if not hold then e.shapes=e.vineContact or (fixed and e.fixed) or I.describe(w,a,cast,live)end
    e.phase=windup and 'windup' or 'active'
    e.alpha=windup and I.dim or I.bright
   else
    e.alpha=0
   end
   if not owned or e.alpha<=0 then table.remove(w.attackIndicators,index) end
  end
 end

 local function arc(points,x,y,r,first,last)
  local count=math.max(1,math.ceil(math.abs(last-first)*r/2))
  for i=0,count do local theta=first+(last-first)*i/count;points[#points+1]={x+r*math.cos(theta),y+r*math.sin(theta)} end
 end
 function I.paths(p)
  if p.kind=='path' then return {p.points} end
  local points={};local angle=math.atan2(p.dy,p.dx)
  if p.kind=='circle' or p.kind=='strike' then
   arc(points,p.x,p.y,p.reach,0,2*pi)
   if p.kind=='strike' then
    local inner,outer={},{}
    arc(inner,p.clipX,p.clipY,p.minRange,0,2*pi);arc(outer,p.clipX,p.clipY,p.maxRange,0,2*pi)
    return {points,inner,outer}
   end
   if (p.inner or 0)>0 then local inner={};arc(inner,p.x,p.y,p.inner,0,2*pi);return {points,inner}end
  else
   -- Minkowski offset of the collision sector by the move radius: rounded
   -- outer corners, radial edges and rear cap. A zero-angle sector is a capsule.
   local lo,hi=angle-p.half,angle+p.half;local r=p.radius
   local lx,ly=p.x+p.reach*math.cos(lo),p.y+p.reach*math.sin(lo)
   local hx,hy=p.x+p.reach*math.cos(hi),p.y+p.reach*math.sin(hi)
   arc(points,p.x,p.y,r,hi+pi/2,lo+3*pi/2)
   arc(points,lx,ly,r,lo-pi/2,lo)
   arc(points,p.x,p.y,p.reach+r,lo,hi)
   arc(points,hx,hy,r,hi,hi+pi/2)
   points[#points+1]=points[1]
   if (p.inner or 0)>0 then
    local inner={};arc(inner,p.x,p.y,p.inner,lo-pi/2,hi+pi/2)
    return {points,inner}
   end
  end
  return {points}
 end
 local function inside(p,x,y)
  if p.kind=='strike' then
   local d=(x-p.clipX)^2+(y-p.clipY)^2
   return (x-p.x)^2+(y-p.y)^2<=(p.reach+.6)^2 and d>=(math.max(0,p.minRange-.6))^2 and d<=(p.maxRange+.6)^2
  end
  if (p.inner or 0)>0 then
   if p.kind=='circle' then return (x-p.x)^2+(y-p.y)^2>=(p.inner-.6)^2 and (x-p.x)^2+(y-p.y)^2<=(p.reach+.6)^2 end
   return (x-p.x)^2+(y-p.y)^2>=(p.inner-.6)^2
    and Shapes.touchesSector(x-p.x,y-p.y,p.dx,p.dy,p.reach,p.half,p.radius+.6)
  end
  return true
 end
 -- Cache a rasterized outline per live descriptor. Cover changes invalidate it;
 -- phase follows combat time separately and drawing never advances the effect.
 function I.pixels(w,e)
  local key={tostring(w.walls),w.w,w.h,#(w.walls or {})}
  for _,b in ipairs(w.solidBodies or {})do key[#key+1]=table.concat({b.x,b.y,b.r},',')end
  for _,p in ipairs(e.shapes or {})do
   for _,k in ipairs({'kind','x','y','dx','dy','reach','radius','half','inner','minRange','maxRange','clipX','clipY','groundOffset','clip','weight','dotted'})do key[#key+1]=tostring(p[k])end
   for _,q in ipairs(p.points or {})do key[#key+1]=q[1];key[#key+1]=q[2]end
  end
  key=table.concat(key,';')
  if e.cacheKey==key then return e.pixels end
  local pixels,seen,queries,visited={},{},{},{}
  for _,p in ipairs(e.shapes or {})do
   visited[p]={}
   if p.clip~='none' then
    local reach=math.max(p.maxRange or 0,math.abs(p.x-p.clipX)+p.reach,math.abs(p.y-p.clipY)+p.reach)+(p.radius or 0)+2
    queries[p]=S.coverQuery(w,p.clipX,p.clipY,reach,p.groundOffset)
   end
  end
  local function pixel(p,x,y,index)
   x,y=math.floor(x+.5),math.floor(y+.5)
   if not inside(p,x,y) or p.dotted and index%5>=2 then return end
   local pointId=x..':'..y
   if visited[p][pointId]then return end;visited[p][pointId]=true
   if queries[p] and queries[p](x-p.clipX,y-p.clipY) then return end
   local groundY=math.floor(y+(p.groundOffset or 0)+.5)
   local id=x..':'..groundY;local weight=p.weight or 1
   if seen[id] then seen[id][3]=math.max(seen[id][3],weight)
   else local v={x,y,weight,groundY};seen[id]=v;pixels[#pixels+1]=v end
  end
  for _,p in ipairs(e.shapes or {})do
   for _,path in ipairs(I.paths(p))do
    local previous;local distance=0
    for _,point in ipairs(path)do
     local x,y=point[1],point[2]
     if p.clip=='radial' then
      local dx,dy=x-p.clipX,y-p.clipY
      local stop=queries[p](dx,dy)
      if stop then local f=math.max(0,stop-.6/math.max(.01,math.sqrt(dx*dx+dy*dy)));x,y=p.clipX+dx*f,p.clipY+dy*f end
     end
     if previous then
      local steps=math.max(1,math.ceil(math.max(math.abs(x-previous[1]),math.abs(y-previous[2]))*2))
      for i=0,steps do pixel(p,previous[1]+(x-previous[1])*i/steps,previous[2]+(y-previous[2])*i/steps,math.floor(distance+i/2))end
      distance=distance+steps/2
     else pixel(p,x,y,0)end
     previous={x,y}
    end
   end
  end
  e.cacheKey,e.pixels=key,pixels
  return pixels
 end
 function I.draw(w,e,ox,oy,color)
  local g=love.graphics;color=color or e.color
  ox,oy=math.floor(ox+.5),math.floor(oy+.5)
  for _,p in ipairs(I.pixels(w,e))do
   g.setColor(color[1],color[2],color[3],e.alpha*p[3]);g.rectangle('fill',ox+p[1],oy+p[4],1,1)
  end
 end
 return I
end
