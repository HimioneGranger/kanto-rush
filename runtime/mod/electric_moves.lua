-- Electric discharges follow the simulation's anchors. Rebuild the paths at
-- 12 fps in native pixels without advancing the combat or particle RNG.
local K,stroke=...
local g=love.graphics
local E={}
local sin,cos,pi=math.sin,math.cos,math.pi
local function frame(age) return math.floor(age*12) end
local function move(key) return key and key:match(":MOVE_(.+)$") end
local function noise(seed)
  return (sin(seed*37.81+5.7)*43758.5453%1)*2-1
end

local white={1,1,.96}
local gold={{1,.50,.025,.92},{1,.92,.09},white}
local blue={{.21,.19,.66,.86},{.27,.83,1},white}
local spark={{1,.68,.025},white}
local ion={{.27,.45,.91},{.71,1,1}}
local heavy,medium,fine={7,5,3},{5,3,1},{3,1}
local glow={{1,.72,.06,.022}}
local fringe={11}
local function segment(path,x,y,u,v)
  path[#path+1]={x,y,u,v}
end

-- Split a leader into successively smaller kinks. End points stay locked
-- to the source and contact, including partial bolts stopped by cover.
local function arc(path,x,y,u,v,seed,bend,levels)
  if levels==0 then segment(path,x,y,u,v);return end
  local t=.5+.14*noise(seed)
  local dx,dy=u-x,v-y
  local k=bend*noise(seed+19)
  local mx,my=x+dx*t-dy*k,y+dy*t+dx*k
  arc(path,x,y,mx,my,seed*2+1,bend,levels-1)
  arc(path,mx,my,u,v,seed*2+2,bend,levels-1)
end

local function lightning(x,y,dx,dy,length,tick,alpha,vertical)
  if length<1 then return end
  local path,forks={},{}
  -- Long forward steps and short backwards cuts give the discharge its
  -- lightning silhouette. Vary the spacing and fork lengths per flash.
  local count=math.max(1,math.floor(length/24+.5))
  local step=length/count
  local function point(d,side)
    return x+dx*d-dy*side,y+dy*d+dx*side
  end
  local px,py=x,y
  for i=1,count-1 do
    local seed=tick*23+i
    local sign=(i+tick)%2==0 and 1 or -1
    local d=step*(i+.21*noise(seed))
    local side=sign*(vertical and 11 or 7)*(.82+.3*noise(seed+9))
    local u,v=point(d+3,side)
    arc(path,px,py,u,v,seed,.18,2)
    local ex,ey=point(math.min(length,d+14+9*noise(seed+3)),side*2.6)
    arc(forks,u,v,ex,ey,seed+5,.36,3)
    px,py=u,v
    if i%2==1 then
      px,py=point(d-2,-side*.55)
      segment(path,u,v,px,py)
    end
  end
  local ex,ey=point(length,0)
  arc(path,px,py,ex,ey,tick,.12,2)
  stroke(path,fringe,glow,alpha)
  stroke(forks,fine,ion,alpha)
  stroke(path,vertical and heavy or medium,gold,alpha)
end

-- A broken, angular halo. A gap travels around the perimeter on each tick.
local function halo(x,y,r,tick,colors,alpha,squash)
  local path={}
  local px,py
  for i=0,14 do
    local a=(i+tick*.45)*pi/7
    local d=r*(1+.2*noise(tick*31+i%14))
    local u,v=x+cos(a)*d,y+sin(a)*d*(squash or 1)
    if px and (i+tick)%7~=0 then segment(path,px,py,u,v) end
    px,py=u,v
  end
  stroke(path,fine,colors,alpha)
end

local function sparks(x,y,r,tick,colors,alpha,count)
  local path={}
  for i=1,count do
    local a=2*pi*i/count+.38*noise(tick*7+i)
    local dx,dy=cos(a),sin(a)
    local d=r*(.82+.23*noise(tick*17-i))
    local k=d*.18
    segment(path,x+dx*d*.48,y+dy*d*.48,x+dx*d*.76-dy*k,y+dy*d*.76+dx*k)
    segment(path,x+dx*d*.76-dy*k,y+dy*d*.76+dx*k,x+dx*d*.68+dy*k,y+dy*d*.68-dx*k)
    segment(path,x+dx*d*.68+dy*k,y+dy*d*.68-dx*k,x+dx*d,y+dy*d)
  end
  stroke(path,fine,colors,alpha)
end

-- Solid stepped bands are still readable against light sand and water.
local function core(x,y,r,colors)
  x,y=math.floor(x+.5),math.floor(y+.5)
  for i=1,3 do
    g.setColor(colors[i])
    local size=math.floor(r*(1-(i-1)*.31))
    for j=-size,size do
      local w=math.floor(math.sqrt(size*size-j*j))
      g.rectangle("fill",x-w,y+j,w*2+1,1)
    end
  end
end

local function tail(x,y,dx,dy,length,tick,colors)
  local path={}
  for side=-1,1,2 do
    local d=length*(.85+side*.15*noise(tick))
    arc(path,x,y,x-dx*d-dy*side*5,y-dy*d+dx*side*5,13*tick+side,.21,3)
  end
  stroke(path,fine,colors,.9)
end

-- Pinwheel of hot plasma. Sample at native pixel centers so the twisting
-- bands keep a sharp, limited palette at every display scale.
local plasma,quad
local function cannon(x,y,r,tick)
  if not plasma then
    quad=g.newMesh({{0,0,0,0},{1,0,1,0},{1,1,1,1},{0,1,0,1}},"fan","static")
    plasma=g.newShader([[
      extern float span;
      extern float radius, phase;
      vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen) {
        vec2 p=floor(uv*span)-floor(span*.5);
        float d=length(p)/radius;
        if (d>1.02) discard;
        float arc=sin(3.*atan(p.y,p.x+.001)+5.*d-phase)+.4*sin(.93*p.x+phase);
        vec3 ink=d>.87 ? vec3(.29,.16,.62) : vec3(.42,.36,1.);
        if (d<.64+.14*arc) ink=vec3(1.,.64,.05);
        if (d<.55+.13*arc) ink=vec3(1.,.95,.14);
        if (d<.34+.12*arc || (d<.84 && arc>1.)) ink=vec3(1.);
        return vec4(ink,1.);
      }
    ]])
  end
  sparks(x,y,r+7,tick,spark,1,6)
  halo(x,y,r+2,tick,ion,1)
  x,y=math.floor(x+.5),math.floor(y+.5)
  local pad=math.ceil(r)+1
  local span=pad*2+1
  plasma:send("span",span);plasma:send("radius",r);plasma:send("phase",tick*1.55)
  g.setShader(plasma)
  g.draw(quad,x-pad,y-pad,0,span,span)
  g.setShader()
end

function E.projectile(p,x,y)
  local name=move(p.key)
  local tick=frame(p.age)
  if name=="THUNDERSHOCK" then
    tail(x,y,p.dx,p.dy,math.min(p.distance,16),tick,spark)
    sparks(x,y,9,tick,spark,1,4)
    core(x,y,4,gold)
  elseif name=="SHOCK_WAVE" then
    -- Match the end of homing and the sudden acceleration.
    local fast=p.age>=.35
    tail(x,y,p.dx,p.dy,math.min(p.distance,fast and 29 or 12),tick,ion)
    halo(x,y,fast and 9 or 7,tick,fast and spark or ion,1)
    core(x,y,fast and 5 or 4,blue)
  elseif name=="ZAP_CANNON" then
    tail(x,y,p.dx,p.dy,math.min(p.distance,22),tick,ion)
    cannon(x,y,9+tick%2,tick)
  else return false end
  return true
end

function E.draw(f,x,y)
  local tick=frame(f.age)
  if f.kind=="bolt" then
    lightning(x,y,f.dx,f.dy,f.reach,tick,math.min(1,(.18-f.age)/.08))
    return
  end
  -- Split the wave wherever the same cover query as combat blocks a ray.
  local cover=K.sim.coverQuery(f.world,f.x,f.y,f.reach,-f.owner.emitterY)
  local path,forks={},{}
  local px,py
  for i=0,24 do
    local angle=math.rad(f.tune.cone_degrees*(i/12-1))
    local dx,dy=K.combat_shapes.rotate(f.dx,f.dy,angle)
    local d=math.max(0,f.reach-2+2*noise(i+tick*43))
    if cover(dx*d,dy*d) then
      px,py=nil,nil
    else
      local u,v=x+dx*d,y+dy*d
      if px then segment(path,px,py,u,v) end
      if (i+tick)%4==0 then
        local back=math.min(d,12+5*noise(i-tick))
        arc(forks,u,v,u-dx*back,v-dy*back,i+tick,.35,2)
      end
      px,py=u,v
    end
  end
  stroke(forks,fine,spark,1)
  stroke(path,medium,blue,1)
end

local melee={THUNDERPUNCH=true,SPARK=true,VOLT_TACKLE=true}
local windup={THUNDERBOLT=true,THUNDER=true,THUNDER_WAVE=true,THUNDERSHOCK=true,ZAP_CANNON=true}
local function cast(a,c,name,x,y)
  local tick=frame(c.age)
  local progress=math.min(1,c.age/math.max(.001,c.release))
  local r=a.hurtRadius+3
  local dx,dy=c.dx,c.dy
  if name=="THUNDERPUNCH" then
    local reach=progress*r
    sparks(x+dx*reach,y+dy*reach,10,tick,spark,1,5)
    core(x+dx*reach,y+dy*reach,4,gold)
  elseif melee[name] then
    local tackle=name=="VOLT_TACKLE"
    halo(x,y,r,tick,tackle and spark or ion,1)
    if tackle then halo(x,y,r+4,-tick,spark,.85) end
    sparks(x,y,r+5,tick,spark,.95,tackle and 7 or 5)
    if c.released then
      tail(x,y,dx,dy,tackle and 33 or 18,tick,tackle and ion or spark)
    end
  elseif name=="ZAP_CANNON" then
    cannon(x+dx*a.emitterForward,y+dy*a.emitterForward,2+6*progress,tick)
  else
    sparks(x,y,r*(1.7-.85*progress),tick,name=="THUNDER_WAVE" and ion or spark,.9,5)
    if name=="THUNDERBOLT" then core(x+dx*r,y+dy*r,2+3*progress,gold) end
  end
end

function E.collect(w,add)
  for _,a in ipairs(w.actors) do
    if a.hp>0 and not a.withdrawn then
      local c=a.attack
      local name=c and move(c.key)
      if c and (melee[name] or windup[name]) then
        local t=K.sim.config(w.library.moves[c.key])
        if not c.released or (melee[name] and c.age-c.release<(t.lunge_seconds or .12)) then
          add(a.x+a.emitterX,a.y+a.emitterY,function(x,y)cast(a,c,name,x,y)end,a.y+.1)
        end
      end
      local charged=a.statuses.charged
      if charged then
        local tick=frame(w.time)
        local source=w.library.moves[charged.moveKey]
        local duration=source and K.sim.config(source).status_duration
        local age=duration and duration-charged.remaining or 1
        if age<.7 or tick%9<2 then
          add(a.x+a.hurtX,a.y+a.hurtY,function(x,y)
            local r=a.hurtRadius+4
            if age<.7 then
              local outer=r+math.max(0,12-20*age)
              halo(x,y,outer,tick,ion,1)
              halo(x,y,r,-tick,spark,1)
              sparks(x,y,outer+4,tick,spark,1-age/.7,5)
            else sparks(x,y,r+3,tick,spark,.85,3) end
          end,a.y+.1)
        end
      end
    end
  end
end

-- The native clips are shared by unrelated moves. Only replace a clip with
-- an explicit matching cast key, retaining the standard hit flash and shake.
function E.effect(e,x,y)
  local pre=move(e.precastKey)
  if pre and (windup[pre] or melee[pre]) then return true end
  local release=move(e.releaseKey)
  if release=="SHOCK_WAVE" or release=="ZAP_CANNON" or release=="VOLT_TACKLE" then return true end
  local name=move(e.impactKey)
  if not name then return false end
  local tick=frame(e.age)
  local t=e.age/e.duration
  if name=="THUNDER" then
    if t<.7 then
      local offset=12*noise(tick+4)
      local length=math.sqrt(160^2+offset^2)
      lightning(x+offset,y-160,-offset/length,160/length,length,tick,math.min(1,(.7-t)*4),true)
    end
    halo(x,y+7,12+13*t,tick,ion,1-t,.42)
    sparks(x,y+4,20+6*t,tick,spark,1-t,8)
  elseif name=="CHARGE" then
    return true -- follows the charged actor
  elseif melee[name] or name=="SHOCK_WAVE" then
    local heavyHit=name=="THUNDERPUNCH" or name=="VOLT_TACKLE"
    sparks(x,y,heavyHit and 22 or 16,tick,spark,1-t,heavyHit and 8 or 5)
    halo(x,y,8+t*8,tick,ion,1-t)
  else return false end
  return true
end
return E
