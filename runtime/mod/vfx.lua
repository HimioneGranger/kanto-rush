-- Procedural combat effects: particles, additive glows, pixel rings, slash
-- marks, ground decals and camera trauma. Nothing here loads art from disk:
-- glow sprites and decals are generated as ImageData at first use.
--
-- Positions are world (arena) coordinates. Particles carry a ground position
-- (x, y) plus a height z, so debris can arc, bounce and settle at the feet of
-- the fighter it came from. Everything is snapped to native pixels.
--
-- Simulation time comes from the combat clock (frozen by hit lag, pause and
-- selection; slowed by slow motion). Camera trauma decays on real time so a
-- hit freeze can still shake.
local g=love.graphics
local floor,sqrt,sin,cos,pi,min,max,abs,exp=math.floor,math.sqrt,math.sin,math.cos,math.pi,math.min,math.max,math.abs,math.exp

local V={}
V.__index=V
-- game.kantoVfxDisabled (set by QA drivers for A/B captures) restores the
-- previous presentation. The mod sandbox has no environment access.
V.enabled=true

-- Bright-to-dark ramps. Particles step through them without interpolation,
-- which keeps colors on a small palette like the native effect art.
V.palettes={
  NORMAL={{1,1,1},{1,.96,.82},{.86,.82,.72},{.58,.55,.5}},
  FIRE={{1,1,.78},{1,.86,.3},{1,.55,.12},{.86,.24,.06},{.38,.16,.1}},
  WATER={{1,1,1},{.72,.93,1},{.36,.72,1},{.18,.42,.86}},
  ELECTRIC={{1,1,1},{1,1,.55},{1,.86,.18},{.86,.6,.08}},
  GRASS={{.86,1,.6},{.52,.9,.32},{.26,.66,.2},{.13,.4,.13}},
  ICE={{1,1,1},{.82,.98,1},{.55,.88,1},{.32,.62,.9}},
  FIGHTING={{1,.96,.85},{1,.7,.38},{.86,.4,.2},{.52,.2,.12}},
  POISON={{1,.85,1},{.86,.55,.95},{.62,.3,.78},{.36,.16,.46}},
  GROUND={{.96,.88,.66},{.84,.7,.44},{.64,.5,.3},{.4,.3,.18}},
  FLYING={{1,1,1},{.88,.94,1},{.7,.8,.95},{.5,.58,.75}},
  PSYCHIC={{1,.9,1},{1,.6,.86},{.86,.36,.76},{.52,.2,.52}},
  BUG={{.94,1,.6},{.74,.86,.3},{.5,.62,.18},{.3,.38,.12}},
  ROCK={{.92,.86,.74},{.74,.66,.52},{.54,.46,.34},{.34,.28,.2}},
  GHOST={{.92,.86,1},{.66,.56,.92},{.42,.32,.7},{.24,.16,.42}},
  DRAGON={{.94,.9,1},{.66,.56,1},{.42,.3,.9},{.24,.16,.6}},
  DARK={{.9,.86,.84},{.6,.54,.52},{.38,.32,.32},{.2,.16,.18}},
  STEEL={{1,1,1},{.86,.9,.94},{.64,.68,.76},{.42,.46,.54}},
  DUST={{1,.98,.92},{.94,.9,.8},{.84,.78,.68}},
  SMOKE={{.62,.58,.56},{.46,.43,.43},{.32,.3,.32}},
  SPLASH={{1,1,1},{.78,.94,1},{.5,.8,1}},
  GOLD={{1,1,.86},{1,.9,.45},{1,.72,.2}},
}
function V.palette(kind) return V.palettes[kind or "NORMAL"] or V.palettes.NORMAL end
-- Soft screen-flash tints by move type.
V.flashColors={FIRE={1,.82,.6},WATER={.78,.9,1},ELECTRIC={1,1,.72},GRASS={.86,1,.76},ICE={.86,1,1},
  PSYCHIC={1,.82,1},POISON={.94,.82,1},GHOST={.86,.8,1},DRAGON={.9,.86,1},FIGHTING={1,.88,.76}}
function V.flashColor(kind) return V.flashColors[kind or ""] or {1,.98,.88} end

-- ---------------------------------------------------------------------------
-- Pixel primitives
local function dot(x,y) g.rectangle("fill",x,y,1,1) end
local function line(x0,y0,x1,y1)
  x0,y0,x1,y1=floor(x0+.5),floor(y0+.5),floor(x1+.5),floor(y1+.5)
  local dx,dy=abs(x1-x0),-abs(y1-y0)
  local sx,sy=x0<x1 and 1 or -1,y0<y1 and 1 or -1
  local err=dx+dy
  for _=1,256 do
    dot(x0,y0)
    if x0==x1 and y0==y1 then return end
    local e2=2*err
    if e2>=dy then err=err+dy;x0=x0+sx end
    if e2<=dx then err=err+dx;y0=y0+sy end
  end
end
V.line=line
local function hash(x,y,seed)
  local n=sin(x*127.1+y*311.7+(seed or 0)*74.7)*43758.5453
  return n-floor(n)
end
V.hash=hash
local seen={}
-- An outlined ellipse with no doubled pixels (alpha stays even). `keep` may
-- drop pixels to make a ring disintegrate as it expands.
local function ring(cx,cy,rx,ry,keep,seed)
  cx,cy=floor(cx+.5),floor(cy+.5)
  local n=max(8,floor(2*pi*max(rx,ry)*1.6))
  for k in pairs(seen) do seen[k]=nil end
  for i=0,n-1 do
    local a=i/n*2*pi
    local x,y=floor(cx+cos(a)*rx+.5),floor(cy+sin(a)*ry+.5)
    local key=x*8192+y
    if not seen[key] then
      seen[key]=true
      if not keep or hash(x,y,seed)>=keep then dot(x,y) end
    end
  end
end
V.ring=ring
local function disc(cx,cy,rx,ry)
  cx,cy=floor(cx+.5),floor(cy+.5)
  ry=ry or rx
  local h=floor(ry+.5)
  if h<=0 then g.rectangle("fill",cx-floor(rx+.5),cy,2*floor(rx+.5)+1,1);return end
  for dy=-h,h do
    local half=floor(rx*sqrt(max(0,1-(dy/ry)^2))+.5)
    g.rectangle("fill",cx-half,cy+dy,2*half+1,1)
  end
end
V.disc=disc

-- ---------------------------------------------------------------------------
-- Generated textures
local bayer={0,8,2,10,12,4,14,6,3,11,1,9,15,7,13,5}
local function vnoise(x,y,seed)
  local ix,iy=floor(x),floor(y);local fx,fy=x-ix,y-iy
  local a,b,c,d=hash(ix,iy,seed),hash(ix+1,iy,seed),hash(ix,iy+1,seed),hash(ix+1,iy+1,seed)
  local ux,uy=fx*fx*(3-2*fx),fy*fy*(3-2*fy)
  return a+(b-a)*ux+(c-a)*uy+(a-b-c+d)*ux*uy
end
local function image(data)
  local img=g.newImage(data);img:setFilter("nearest","nearest");return img
end
-- A white radial light with four dithered bands; tinted and drawn additively.
local glowCache={}
function V.glowImage(r)
  r=max(2,min(48,floor(r+.5)))
  if glowCache[r] then return glowCache[r],r end
  local size=r*2+1
  local data=love.image.newImageData(size,size)
  for y=0,size-1 do for x=0,size-1 do
    local d=sqrt((x-r)^2+(y-r)^2)/r
    local v=max(0,1-d);v=v*v
    local level=floor(v*4+bayer[(y%4)*4+x%4+1]/16)/4
    data:setPixel(x,y,1,1,1,min(1,level))
  end end
  glowCache[r]=image(data)
  return glowCache[r],r
end
local decalCache={}
local function decalData(kind,r,variant)
  local seed=variant*17+r*3+#kind
  local rng=love.math.newRandomGenerator(seed)
  local rx,ry=r,max(2,floor(r*.7+.5))
  local w,h=rx*2+3,ry*2+3
  local data=love.image.newImageData(w,h)
  local cx,cy=rx+1,ry+1
  local function put(x,y,c,a)
    if x<0 or y<0 or x>=w or y>=h then return end
    local _,_,_,old=data:getPixel(x,y)
    if a>old then data:setPixel(x,y,c[1],c[2],c[3],a) end
  end
  if kind=="crack" then
    local dark,lit={.12,.09,.07},{.95,.9,.78}
    local function branch(x,y,angle,length,depth)
      for _=1,floor(length) do
        put(floor(x+.5),floor(y+.5),dark,.5)
        put(floor(x+.5),floor(y+1.5),lit,.22)
        angle=angle+(rng:random()-.5)*.9
        x,y=x+cos(angle),y+sin(angle)*.7
        if depth<2 and rng:random()<.08 then branch(x,y,angle+(rng:random()<.5 and -1 or 1)*(.6+rng:random()*.5),length*.45,depth+1) end
      end
    end
    local arms=4+floor(rng:random()*3)
    for i=1,arms do branch(cx,cy,(i+rng:random()*.6)/arms*2*pi,r*(.55+rng:random()*.45),0) end
    for dy=-1,1 do for dx=-1,1 do put(cx+dx,cy+dy,dark,.42) end end
  else
    local colors={scorch={{.07,.05,.05},{.16,.1,.07},{.24,.15,.09}},
      wet={{.08,.16,.28},{.12,.22,.36},{.16,.28,.42}},
      scuff={{.22,.16,.1},{.28,.2,.12},{.34,.25,.15}}}
    local palette=colors[kind] or colors.scuff
    local peak=kind=="scorch" and .62 or kind=="wet" and .42 or .3
    for y=0,h-1 do for x=0,w-1 do
      local d=sqrt(((x-cx)/rx)^2+((y-cy)/ry)^2)
      local n=vnoise(x*.45,y*.45,seed)*.6+vnoise(x*.15,y*.15,seed+9)*.4
      local v=(1-d)*1.5+n*.7-.55
      if v>0 then
        local band=min(3,1+floor((1-min(1,v))*3))
        local level=floor(min(1,v*1.6)*3+bayer[(y%4)*4+x%4+1]/16)/3
        if level>0 then data:setPixel(x,y,palette[band][1],palette[band][2],palette[band][3],peak*level) end
      end
    end end
  end
  return data
end
function V.decalImage(kind,r,variant)
  r=max(2,min(40,floor(r+.5)))
  local key=kind..":"..r..":"..variant
  if not decalCache[key] then decalCache[key]=image(decalData(kind,r,variant)) end
  return decalCache[key]
end

-- ---------------------------------------------------------------------------
-- Instance
function V.new(disabled)
  local self=setmetatable({enabled=V.enabled and not disabled,particles={},rings={},splashes={},glows={},slashes={},decals={},live={},bolts={},
    trauma=0,kickX=0,kickY=0,shakeTime=0,cap=700,decalCap=48,
    rng=love.math.newRandomGenerator(os.time())},V)
  return self
end
function V:random(a,b)
  local r=self.rng:random()
  if not a then return r end
  return a+(b-a)*r
end
local function range(self,value,default)
  if value==nil then return default end
  if type(value)=="table" then return self:random(value[1],value[2]) end
  return value
end

-- Emit `n` particles. Options: x,y,z (ground point/height), n, speed, dir
-- {dx,dy} + spread (radians; default full circle), vz (upward), gravity,
-- drag, life, size, ramp, kind ("px","streak","puff","leaf","bubble"),
-- add (additive), bounce, grow ({from,to} radius for puffs), jitter (spawn radius).
function V:emit(o)
  if not self.enabled then return end
  local n=floor(range(self,o.n,1)+.5)
  local baseAngle=o.dir and math.atan2(o.dir[2],o.dir[1]) or 0
  local spread=o.dir and (o.spread or .8) or pi
  for _=1,n do
    if #self.particles>=self.cap then table.remove(self.particles,1) end
    local angle=baseAngle+(self:random()*2-1)*spread
    local speed=range(self,o.speed,0)
    local jitter=o.jitter or 0
    local ja=self:random()*2*pi;local jr=jitter*sqrt(self:random())
    self.particles[#self.particles+1]={
      x=o.x+cos(ja)*jr,y=o.y+sin(ja)*jr*.7,z=max(0,(o.z or 0)+range(self,o.zJitter,0)),thick=o.thick,edge=o.edge,shrink=o.shrink,
      vx=cos(angle)*speed,vy=sin(angle)*speed*(o.flatten or .75),vz=range(self,o.vz,0),
      gravity=o.gravity or 0,drag=o.drag or 0,life=range(self,o.life,.3),age=0,
      size=floor(range(self,o.size,1)+.5),ramp=o.ramp or V.palettes.NORMAL,kind=o.kind or "px",
      add=o.add,bounce=o.bounce or 0,grow=o.grow,alpha=o.alpha or 1,fade=o.fade or .5,
      phase=self:random()*6.28,delay=range(self,o.delay,0),rest=o.rest}
  end
end
function V:addRing(o)
  if not self.enabled then return end
  o.age=-(o.delay or 0);o.ramp=o.ramp or V.palettes.NORMAL;o.squash=o.squash or 1;o.seed=self:random(0,999)
  self.rings[#self.rings+1]=o
end
function V:addGlow(o)
  if not self.enabled then return end
  o.age=-(o.delay or 0);self.glows[#self.glows+1]=o
end
function V:addSlash(o)
  if not self.enabled then return end
  o.age=-(o.delay or 0);self.slashes[#self.slashes+1]=o
end
-- A jagged electric arc between two screen-plane points, re-jittered as it lives.
function V:addBolt(o)
  if not self.enabled then return end
  o.age=-(o.delay or 0);o.seed=self:random(0,999);o.color=o.color or {1,1,.6}
  self.bolts[#self.bolts+1]=o
end
function V:addDecal(kind,x,y,r,o)
  if not self.enabled then return end
  o=o or {}
  if #self.decals>=self.decalCap then table.remove(self.decals,1) end
  local img=V.decalImage(kind,r,floor(self:random(0,3)))
  self.decals[#self.decals+1]={img=img,x=x,y=y,age=0,life=o.life or 24,fadeIn=o.fadeIn or .08,alpha=o.alpha or 1}
end
-- Persistent per-frame lights (e.g. a burning projectile). Rebuilt by the
-- caller every update; kept between updates so a frozen frame stays lit.
function V:clearLive() for i=#self.live,1,-1 do self.live[i]=nil end end
-- groundY adds a squashed light pool on the floor beneath the source; the
-- source itself only gets a small additive core so native art stays crisp.
function V:live_glow(x,y,r,color,alpha,groundY) self.live[#self.live+1]={x=x,y=y,r=r,color=color,alpha=alpha,groundY=groundY} end
function V:addTrauma(amount,dx,dy,kick)
  if not self.enabled then return end
  self.trauma=min(1,self.trauma+amount)
  if dx and kick then self.kickX,self.kickY=self.kickX+dx*kick,self.kickY+dy*kick end
  local k=sqrt(self.kickX^2+self.kickY^2)
  if k>5 then self.kickX,self.kickY=self.kickX*5/k,self.kickY*5/k end
end

local function step(list,dt)
  for i=#list,1,-1 do
    local e=list[i]
    e.age=e.age+dt
    if e.age>=e.life then list[i]=list[#list];list[#list]=nil end
  end
end
function V:update(dt)
  if dt<=0 then return end
  local ps=self.particles
  for i=#ps,1,-1 do
    local p=ps[i]
    if p.delay>0 then p.delay=p.delay-dt
    else
      p.age=p.age+dt
      if p.age>=p.life then ps[i]=ps[#ps];ps[#ps]=nil
      else
        if p.drag>0 then local k=exp(-p.drag*dt);p.vx,p.vy=p.vx*k,p.vy*k end
        if p.gravity~=0 or p.vz~=0 or p.z>0 then
          p.vz=p.vz-p.gravity*dt;p.z=p.z+p.vz*dt
          if p.z<0 then
            if p.bounce>0 and p.vz<-25 then p.z=0;p.vz=-p.vz*p.bounce;p.vx,p.vy=p.vx*.55,p.vy*.55
            else p.z=0;p.vz=0;if p.gravity>0 then p.vx,p.vy=p.vx*.2,p.vy*.2 end end
          end
        end
        p.x,p.y=p.x+p.vx*dt,p.y+p.vy*dt
        if p.kind=="leaf" then p.x=p.x+sin(p.age*9+p.phase)*10*dt end
      end
    end
  end
  step(self.splashes,dt)
  step(self.rings,dt);step(self.glows,dt);step(self.slashes,dt);step(self.decals,dt);step(self.bolts,dt)
end
-- Real-time camera response. Trauma squared drives a smooth multi-sine
-- shake; the kick is a short directional shove that springs back.
function V:present(dt)
  self.shakeTime=self.shakeTime+dt
  self.trauma=max(0,self.trauma-dt*2.4)
  local k=exp(-dt*26)
  self.kickX,self.kickY=self.kickX*k,self.kickY*k
end
function V:camera()
  local amp=5*self.trauma^1.5
  local t=self.shakeTime
  local ox=amp*(sin(t*67.3)+sin(t*29.1+1.7))*.5
  local oy=amp*(sin(t*59.9+.6)+sin(t*31.7+2.9))*.5
  ox,oy=ox+self.kickX,oy+self.kickY
  local function round(v) return v>=0 and floor(v+.5) or -floor(-v+.5) end
  return round(ox),round(oy)
end

-- ---------------------------------------------------------------------------
-- Drawing. (ox, oy) is the screen position of world (0, 0).
local function rampColor(ramp,t)
  local c=ramp[min(#ramp,floor(t*#ramp)+1)]
  return c[1],c[2],c[3]
end
local function particleAlpha(p,t)
  local fade=p.fade
  if t<=1-fade then return p.alpha end
  return p.alpha*max(0,(1-t)/fade)
end
local function drawParticle(p,ox,oy)
  if p.delay>0 then return end
  local t=p.age/p.life
  local r,gg,b=rampColor(p.ramp,t)
  g.setColor(r,gg,b,particleAlpha(p,t))
  local x,y=floor(ox+p.x+.5),floor(oy+p.y-p.z+.5)
  local kind=p.kind
  if kind=="streak" then
    local len=p.thick and .045 or .035
    local tx,ty=x-p.vx*len,y-(p.vy-p.vz)*len
    if p.edge then
      local a=particleAlpha(p,t)
      g.setColor(p.edge[1],p.edge[2],p.edge[3],a*.8)
      line(x,y+1,tx,ty+1)
      g.setColor(r,gg,b,a)
    end
    line(x,y,tx,ty)
    if p.thick then line(x+1,y,tx+1,ty) end
  elseif kind=="puff" then
    local grow=p.grow or {1,3}
    local radius=grow[1]+(grow[2]-grow[1])*sqrt(t)
    local a=particleAlpha(p,t)
    g.setColor(.42,.34,.24,a*.45)
    disc(x,y+1,radius,radius*.8)
    g.setColor(r,gg,b,a)
    disc(x,y,radius,radius*.8)
  elseif kind=="leaf" then
    if floor(p.age*14+p.phase)%2==0 then g.rectangle("fill",x,y,2,1) else g.rectangle("fill",x,y,1,2) end
  elseif kind=="bubble" then
    local s=p.size
    if s<=1 then dot(x,y-1);dot(x-1,y);dot(x+1,y);dot(x,y+1) else ring(x,y,s,s) end
  else
    local s=p.size
    if p.shrink then s=max(1,floor(s*(1-t)+.5)) end
    g.rectangle("fill",x-floor(s/2),y-floor(s/2),s,s)
  end
end
local function drawRing(e,ox,oy)
  if e.age<0 then return end
  local t=e.age/e.life
  local ease=1-(1-t)^2
  local radius=e.r0+(e.r1-e.r0)*ease
  local r,gg,b=rampColor(e.ramp,t)
  local alpha=(e.alpha or 1)*(1-t^1.5)
  g.setColor(r,gg,b,alpha)
  local keep=e.breakup and t*e.breakup or nil
  if e.edge and radius>=7 then
    g.setColor(e.edge[1],e.edge[2],e.edge[3],alpha*.6)
    ring(ox+e.x,oy+e.y,radius+1,(radius+1)*e.squash,keep,e.seed+2)
    g.setColor(r,gg,b,alpha)
  end
  ring(ox+e.x,oy+e.y,radius,radius*e.squash,keep,e.seed)
  if (e.width or 1)>1 and radius>2 then
    g.setColor(r,gg,b,alpha*.55)
    ring(ox+e.x,oy+e.y,radius-1,(radius-1)*e.squash,keep,e.seed+1)
  end
end
local function drawGlow(x,y,radius,color,alpha)
  local img,r=V.glowImage(radius)
  g.setColor(color[1],color[2],color[3],alpha)
  g.draw(img,floor(x+.5)-r,floor(y+.5)-r)
end
local function drawBolt(e,ox,oy)
  if e.age<0 then return end
  local t=e.age/e.life
  local x0,y0,x1,y1=ox+e.x0,oy+e.y0,ox+e.x1,oy+e.y1
  local dx,dy=x1-x0,y1-y0
  local len=sqrt(dx*dx+dy*dy)
  if len<1 then return end
  local nx,ny=-dy/len,dx/len
  local segments=max(2,floor(len/6))
  local seed=e.seed+floor(e.age*30)
  local px,py=x0,y0
  local alpha=1-t
  for i=1,segments do
    local f=i/segments
    local j=i<segments and (hash(i,seed,3)*2-1)*min(4,len*.15) or 0
    local qx,qy=x0+dx*f+nx*j,y0+dy*f+ny*j
    g.setColor(e.color[1]*.8,e.color[2]*.7,e.color[3]*.2,alpha*.8)
    line(px,py+1,qx,qy+1)
    g.setColor(1,1,1,alpha)
    line(px,py,qx,qy)
    px,py=qx,qy
  end
end
local function drawSlash(e,ox,oy)
  if e.age<0 then return end
  local t=e.age/e.life
  local wipe=min(1,.55+t/.3)
  local alpha=t<.35 and 1 or max(0,1-(t-.35)/.65)
  local px,py=-e.dy,e.dx -- slash runs across the hit direction
  local count=e.count or 3
  for i=1,count do
    local offset=(i-(count+1)/2)*(e.spacing or 4)
    local cx,cy=ox+e.x+e.dx*offset,oy+e.y+e.dy*offset
    local half=(e.length or 9)*(1-abs(i-(count+1)/2)*.18)
    local x0,y0=cx-px*half+e.dx*2,cy-py*half+e.dy*2
    local x1,y1=x0+(px*2*half-e.dx*4)*wipe,y0+(py*2*half-e.dy*4)*wipe
    local c=e.edge or {1,.86,.5}
    local dark=e.dark or {.3,.12,.08}
    g.setColor(dark[1],dark[2],dark[3],alpha*.7)
    line(x0+1,y0+1,x1+1,y1+1)
    g.setColor(c[1],c[2],c[3],alpha)
    line(x0+1,y0,x1+1,y1)
    g.setColor(1,1,1,alpha)
    line(x0,y0,x1,y1)
  end
end
function V:drawFloor(ox,oy)
  if not self.enabled or (#self.decals==0 and #self.live==0) then return end
  g.push("all")
  for _,d in ipairs(self.decals) do
    local a=d.alpha*min(1,d.age/d.fadeIn)
    local left=d.life-d.age
    if left<6 then a=a*left/6 end
    g.setColor(1,1,1,a)
    local w,h=d.img:getDimensions()
    g.draw(d.img,floor(ox+d.x-w/2+.5),floor(oy+d.y-h/2+.5))
  end
  for pass=1,2 do
    g.setBlendMode(pass==1 and "add" or "alpha")
    for _,e in ipairs(self.live) do
      if e.groundY then
        local img,r=V.glowImage(e.r*1.6)
        local c=e.color
        g.setColor(c[1],c[2],c[3],e.alpha*(pass==1 and .9 or .35))
        g.draw(img,floor(ox+e.x+.5)-r,floor(oy+e.groundY+.5)-floor(r/2),0,1,.5)
      end
    end
  end
  g.pop()
end
function V:drawOver(ox,oy)
  if not self.enabled then return end
  g.push("all")
  g.setLineWidth(1)
  g.setBlendMode("add")
  for _,e in ipairs(self.live) do drawGlow(ox+e.x,oy+e.y,e.groundY and max(2,floor(e.r*.5)) or e.r,e.color,e.alpha) end
  for _,e in ipairs(self.glows) do
    if e.age>=0 then
      local t=e.age/e.life
      drawGlow(ox+e.x,oy+e.y-(e.z or 0),e.r*(e.grow and (1+t*e.grow) or 1),e.color,(e.alpha or 1)*(1-t)^2)
    end
  end
  for _,e in ipairs(self.rings) do if e.add then drawRing(e,ox,oy) end end
  for _,p in ipairs(self.particles) do if p.add then drawParticle(p,ox,oy) end end
  g.setBlendMode("alpha")
  for _,e in ipairs(self.live) do if not e.groundY then drawGlow(ox+e.x,oy+e.y,max(2,e.r-2),e.color,e.alpha*.45) end end
  for _,e in ipairs(self.glows) do
    if e.age>=0 then
      local t=e.age/e.life
      drawGlow(ox+e.x,oy+e.y-(e.z or 0),max(2,e.r*.7*(e.grow and (1+t*e.grow) or 1)),e.color,(e.alpha or 1)*.4*(1-t)^2)
    end
  end
  for _,e in ipairs(self.rings) do if not e.add then drawRing(e,ox,oy) end end
  for _,p in ipairs(self.particles) do if not p.add then drawParticle(p,ox,oy) end end
  for _,e in ipairs(self.slashes) do drawSlash(e,ox,oy) end
  for _,e in ipairs(self.bolts) do drawBolt(e,ox,oy) end
  g.pop()
end
-- A pixel-exact ellipse shadow sized to the body.
function V.shadow(x,y,width,scale,alpha)
  local rx=max(5,floor(width*.3*(scale or 1)+.5))
  local ry=max(2,floor(rx*.36+.5))
  g.setColor(.10,.15,.08,alpha)
  disc(x,y,rx,ry)
end

return V
