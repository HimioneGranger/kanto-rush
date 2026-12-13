-- Convert live combat geometry to fuel inlets in arena pixels. These are
-- read-only samples: no combat events, extra collision bodies or random rolls.
local kernel, emitters = ...
local sim, shapes = kernel.sim, kernel.combat_shapes
local Sources = {}
local empty = {}
local projectiles = {
  EMBER        = {radius=2.3, jet=30},
  FLAMETHROWER = {radius=3.5, jet=86, spread=3.2},
  FIRE_BLAST   = {travels=true, radius=5.0, jet=50, spokes=true},
  WILL_O_WISP  = {travels=true, radius=4.2, jet=18, palette=1},
  SACRED_FIRE  = {travels=true, radius=5.1, jet=48, palette=2},
}
-- Faster cooling keeps the safe interior of a ring readable. Blast Burn
-- must go completely dark between its three separate contact windows.
local rings = {
  fire_ring   = {floor=true, retention=.90, swirl=48, lift=30, spacing=4},
  heat_ring   = {floor=true, retention=.78, jet=100, lift=12, spacing=5},
  blast_rings = {floor=true, retention=.90, jet=26, lift=85, spacing=5, linger=0},
}
local overheat = {floor=true, retention=.91}
local melee = {FIRE_PUNCH={retention=.92}, FLAME_WHEEL={retention=.91}}
local impact = {retention=.90}

function Sources.profile(p)
  if not p.water and not p.shockwave then return projectiles[p.key:match(":MOVE_(.+)$")] end
end

function Sources.isRing(zone)
  return rings[zone.kind]~=nil
end

function Sources.isImpact(e)
  return e.impactKey and melee[e.impactKey:match(":MOVE_(.+)$")]~=nil
end

local function field(s,cast,spec,sortY)
  local layers=s.flameFields
  if not layers then layers={}; s.flameFields=layers end
  for _,f in ipairs(layers) do
    if f.cast==cast and f.profile==spec then f.sortY=sortY; return f end
  end
  local f={cast=cast,profile=spec,sources={},tick=0,phase=((cast.id or 0)%47)*.37,sortY=sortY}
  layers[#layers+1]=f
  return f
end

local function feed(f,x,y,radius,vx,vy,strength,groundY)
  if #f.sources==0 then f.left,f.top,f.right,f.bottom=x,y,x,y end
  f.left,f.top=math.min(f.left,x),math.min(f.top,y)
  f.right,f.bottom=math.max(f.right,x),math.max(f.bottom,y)
  if groundY then f.hasLight=true end
  f.sources[#f.sources+1]={x=x,y=y,radius=radius,vx=vx,vy=vy,strength=strength,groundY=groundY}
end

local function projectile(s,p,spec)
  local w=s.world
  local tune=sim.config(w.library.moves[p.key])
  local x,y,progress=emitters.projectilePosition(w,p,tune,sim)
  local f=field(s,p.attack or p,spec,p.y+(p.emission and p.emission.groundOffset or 0)+.01)
  local vx,vy=p.dx*spec.jet,p.dy*spec.jet
  if p.grounded then vx,vy=0,-10 end
  feed(f,x,y,spec.radius+(spec.spread or 0)*progress,vx,vy,1)
  if spec.travels then f.follow,f.cx,f.cy=p,x,y end
end

local function ring(s,z)
  local spec=rings[z.kind]
  if not spec then return end
  local radius,width=z.radius,2.5
  if z.kind=="blast_rings" then
    local stage,inner,outer=shapes.ringBand(z)
    if not stage then return end
    radius,width=(inner+outer)/2,(outer-inner)/2
  elseif z.kind=="heat_ring" then
    radius,width=z.reach,z.radius
  end
  local cy=z.y-z.emitterY
  local cover=sim.coverQuery(s.world,z.x,z.y,radius,-z.emitterY)
  local count=math.max(1,math.ceil(2*math.pi*radius/spec.spacing))
  local spin,jet=spec.swirl or 0,spec.jet or 0
  local f
  for i=1,count do
    local angle=i*2*math.pi/count+z.age*spin/math.max(1,radius)
    local dx,dy=math.cos(angle),math.sin(angle)
    if not cover(dx*radius,dy*radius) then
      f=f or field(s,z.cast,spec,cy)
      local y=cy+dy*radius
      -- Uneven pressure around the circumference breaks up the rim into
      -- tongues. Vary fuel and lift, keeping the bases on the contact band.
      local pressure=.5+.3*math.sin(angle*9+z.age*8)+.2*math.sin(angle*17-z.age*12)
      local lift=spec.lift*(.35+pressure)
      feed(f,z.x+dx*radius,y-1-pressure*2,(width+1)*(.6+pressure*.65),
        dx*jet-dy*spin,dy*jet+dx*spin-lift,.7+.3*pressure,y)
    end
  end
end

-- Overheat hits a whole disk at once. Vent staggered plumes throughout
-- that disk, with an outward impulse and a short, diminishing fuel supply.
local function vent(s,b)
  local cover=sim.coverQuery(s.world,b.x,b.y,b.radius,b.groundY-b.y)
  local fade=1-b.age/b.duration
  local f
  for i=1,36 do
    local angle=i*2.4+.12*math.sin(i*7)
    local dx,dy=math.cos(angle),math.sin(angle)
    local r=b.radius*math.sqrt(i/36)*(.93-.26*fade)
    if not cover(dx*r,dy*r) then
      f=f or field(s,b,overheat,b.groundY)
      local y=b.groundY+dy*r
      feed(f,b.x+dx*r,y-3,3+fade*(4+math.sin(i*4)),dx*60,dy*60-24,math.min(1,fade*1.8),y)
    end
  end
end

local function contact(s,a,c,spec)
  local w=s.world
  local t=sim.config(w.library.moves[c.key])
  local elapsed=c.age-c.release
  local active=shapes.contactTiming(w,c,t)
  if elapsed>=active then return end
  local x,y=a.x+a.emitterX,a.y+a.emitterY
  if spec==melee.FIRE_PUNCH then
    local reach=(c.contactReach or t.range)*(.4+.6*math.min(1,elapsed/(active*.55)))
    local dx,dy=c.dx*reach,c.dy*reach
    local wall=sim.wallTime(w,x,y,dx,dy,0,-a.emitterY)
    if wall then dx,dy=dx*wall,dy*wall end
    local f=field(s,c,spec,a.y+dy+.01)
    f.follow,f.cx,f.cy=c,x+dx,y+dy
    feed(f,x+dx,y+dy,t.radius+1,c.dx*45,c.dy*45-42,1,a.y+dy)
    feed(f,x+dx*.76,y+dy*.76,t.radius*.68,c.dx*32,c.dy*32-22,.9)
  else
    -- The wheel rolls with the lunge, behind the fighter's silhouette.
    local f=field(s,c,spec,a.y-.01)
    f.follow,f.cx,f.cy=c,x,y
    local r=a.hurtRadius+4
    for i=1,12 do
      local angle=i*math.pi/6+elapsed*15
      local dx,dy=math.cos(angle),math.sin(angle)
      feed(f,x+dx*r,y+dy*r,5,c.dx*52-dy*70,c.dy*52+dx*70,1,dy>.6 and a.y or nil)
    end
  end
end

function Sources.collect(s)
  local w=s.world
  for _,p in ipairs(w.projectiles) do
    local spec=Sources.profile(p)
    if spec then projectile(s,p,spec) end
  end
  for _,z in ipairs(w.combatZones or empty) do ring(s,z) end
  for _,z in ipairs(w.finishers or empty) do ring(s,z) end
  for _,b in ipairs(w.bursts or empty) do
    if b.key and b.key:match(":MOVE_OVERHEAT$") then vent(s,b) end
  end
  for _,e in ipairs(w.effects or empty) do
    if Sources.isImpact(e) and e.age<.12 then
      local f=field(s,e,impact,e.y+10)
      for i=-1,1 do
        feed(f,e.x+i*4,e.y,5,i*45,-68+math.abs(i)*24,1)
      end
    end
  end
  for _,a in ipairs(w.actors or empty) do
    local c=a.attack
    if c and c.released then
      local spec=melee[c.key:match(":MOVE_(.+)$")]
      if spec then contact(s,a,c,spec) end
    end
  end
end
return Sources
