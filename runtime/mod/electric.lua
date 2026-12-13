-- Procedural native-pixel electricity; all animation follows combat time.
return function(kernel)
 local S,B,Shapes=kernel.sim,kernel.behaviors,kernel.combat_shapes
 local E={}
 function E.attach(w)
  w.electric={}
  w.releaseElectric=function(a,cast,recipe)
   local tune=S.config(recipe)
   local fx={world=w,owner=a,cast=cast,recipe=recipe,tune=tune,kind=tune.electric_kind,
    x=a.x+a.emitterX,y=a.y+a.emitterY,dx=cast.dx,dy=cast.dy,age=0,hit={},reach=0}
   w.electric[#w.electric+1]=fx
   if fx.kind=='bolt' then
    local wall,rock=S.wallTime(w,fx.x,fx.y,fx.dx*tune.range,fx.dy*tune.range,tune.radius,-a.emitterY)
    fx.reach=tune.range*(wall or 1)
    for _,b in ipairs(w.actors) do
     if b.id~=a.id then
      local t=S.circleSweep(fx.x,fx.y,fx.dx*tune.range,fx.dy*tune.range,b.x+b.hurtX,b.y+b.hurtY,b.hurtRadius+tune.radius)
      if t and (not wall or t<wall) then
       cast.hadHit=S.hit(w,a,b,recipe,b.x+b.hurtX,b.y+b.hurtY,cast) or cast.hadHit
      end
     end
    end
    if rock and w.hitObstacle then w.hitObstacle(rock,recipe,cast) end
    if not cast.hadHit then S.event(w,'miss',a,'Miss') end
   end
  end
  w.stepElectric=function(dt)
   for i=#w.electric,1,-1 do
    local f=w.electric[i];local t=f.tune;local previous=f.reach
    f.age=f.age+dt
    if f.kind=='wave' then
     f.reach=math.min(t.range,f.age*t.wave_speed)
     local inner=math.max(0,previous-8)
     for _,b in ipairs(w.actors) do
      if b.id~=f.owner.id and not f.hit[b.id] and b.hp>0 then
       local x,y=b.x+b.hurtX-f.x,b.y+b.hurtY-f.y
       local r=b.hurtRadius+t.radius
       if math.sqrt(x*x+y*y)+r>=inner
           and Shapes.touchesSector(x,y,f.dx,f.dy,f.reach,math.rad(t.cone_degrees),r)
           and not S.wallTime(w,f.x,f.y,x,y,0,-f.owner.emitterY) then
        -- One contact attempt per target, including Protect/dodges/immunity.
        f.hit[b.id]=true
        f.cast.hadHit=S.hit(w,f.owner,b,f.recipe,b.x+b.hurtX,b.y+b.hurtY,f.cast) or f.cast.hadHit
       end
      end
     end
    end
    if f.kind=='bolt' and f.age>=.18 or f.kind=='wave' and f.age>=t.range/t.wave_speed then
     if f.kind=='wave' and not f.cast.hadHit then S.event(w,'miss',f.owner,'Miss') end
     table.remove(w.electric,i)
    end
   end
  end
 end
 local g=love.graphics
 local function line(x1,y1,x2,y2,width)
  width=width or 1
  local inset=math.floor(width/2)
  x1,y1,x2,y2=math.floor(x1+.5),math.floor(y1+.5),math.floor(x2+.5),math.floor(y2+.5)
  local dx,dy=math.abs(x2-x1),-math.abs(y2-y1)
  local sx,sy=x1<x2 and 1 or -1,y1<y2 and 1 or -1
  local error=dx+dy
  while true do
   g.rectangle('fill',x1-inset,y1-inset,width,width)
   if x1==x2 and y1==y2 then break end
   local e=2*error
   if e>=dy then error=error+dy;x1=x1+sx end
   if e<=dx then error=error+dx;y1=y1+sy end
  end
 end
 function E.orb(x,y,age)
  local tick=math.floor(age*18)
  for oy=-4,4 do for ox=-4,4 do
   local r=ox*ox+oy*oy
   if r<=18 then
    if r<=5 then g.setColor(1,1,.88) else g.setColor(1,.84,.15) end
    g.rectangle('fill',math.floor(x+ox),math.floor(y+oy),1,1)
   end
  end end
  for i=0,5 do
   local a=(i/6+tick*.037)*2*math.pi
   local dx,dy=math.cos(a),math.sin(a);local length=6+(tick+i)%3
   g.setColor(.55,.94,1)
   line(x+dx*3,y+dy*3,x+dx*5-dy*2,y+dy*5+dx*2)
   g.setColor(1,1,.7)
   line(x+dx*5-dy*2,y+dy*5+dx*2,x+dx*length,y+dy*length)
  end
 end
 local function stroke(segments,widths,colors,alpha)
  -- Finish each layer across the whole path before drawing its core, so
  -- segment joins cannot paint yellow squares over neighboring white cores.
  for layer,width in ipairs(widths) do
   local c=colors[layer];g.setColor(c[1],c[2],c[3],(c[4] or 1)*(alpha or 1))
   for _,p in ipairs(segments) do line(p[1],p[2],p[3],p[4],width) end
  end
 end
 E.stroke=stroke
 function E.draw(f,x,y)
  local tick=math.floor(f.age*24)
  if f.kind=='bolt' then
   local alpha=math.max(0,math.min(1,(.18-f.age)/.08))
   for strand=2,1,-1 do
    local px,py=x,y;local path={}
    local segments=math.max(1,math.ceil(f.reach/5))
    for i=1,segments do
     local d=f.reach*i/segments
     local side=i==segments and 0 or (((i*37+tick*17+strand*7)%11-5)/5)*(strand==1 and 3 or 5)
     local nx,ny=x+f.dx*d-f.dy*side,y+f.dy*d+f.dx*side
     path[#path+1]={px,py,nx,ny};px,py=nx,ny
    end
    if strand==1 then stroke(path,{7,5,3},{{1,1,.2,.45},{1,1,.65},{1,1,1}},alpha)
    else stroke(path,{5,3,1},{{.4,1,1,.45},{.65,1,1},{1,1,1}},alpha) end
   end
  else
   local px,py;local path,branches={},{}
   for i=0,24 do
    local angle=math.rad(-f.tune.cone_degrees+2*f.tune.cone_degrees*i/24)
    local dx,dy=Shapes.rotate(f.dx,f.dy,angle)
    local d=math.max(0,f.reach-2+(i+tick)%4)
    local wall=S.wallTime(f.world,f.x,f.y,dx*d,dy*d,0,-f.owner.emitterY)
    if wall then px,py=nil,nil
    else
     local nx,ny=x+dx*d,y+dy*d
     if px then path[#path+1]={px,py,nx,ny} end
     if i%4==tick%4 then branches[#branches+1]={nx,ny,nx-dx*8-dy*2,ny-dy*8+dx*2} end
     px,py=nx,ny
    end
   end
   stroke(branches,{3,1},{{.5,1,1},{1,1,1}})
   stroke(path,{7,5,3},{{1,.9,.2,.45},{1,1,.55},{1,1,1}})
  end
 end

 return E
end
