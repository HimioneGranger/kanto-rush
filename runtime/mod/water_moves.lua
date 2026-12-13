-- Draw in arena pixels, independent of screen scale. Projectile motion follows
-- combat ticks, while the water surface and foam change twelve times a second.
local K, emitters = ...
local g = love.graphics
local W = {}
local jets = {WATER_GUN=true, HYDRO_PUMP=true}
local bubbles = {BUBBLE=true, BUBBLEBEAM=true}
local function move(key)
  return key and key:match(":MOVE_(.+)$")
end
function W.projectile(p)
  if p.shockwave then return end
  local name=move(p.key)
  if jets[name] or bubbles[name] or name=="WATER_PULSE" or name=="OCTAZOOKA" then return name end
end

local function frame(age) return math.floor(age*12) end
local function round(x) return math.floor(x+.5) end

-- A single screen-aligned quad keeps the pixel grid upright even for diagonal
-- shots. Each shader works in integer offsets from the effect's anchor.
local quad
local common=[[
  extern vec4 bounds;
  extern float tick;
  vec2 pixel(vec2 uv) { return floor(uv*bounds.zw)+bounds.xy; }
  const vec3 deep=vec3(.12,.34,.69), blue=vec3(.12,.57,.94);
  const vec3 aqua=vec3(.19,.81,1.), light=vec3(.60,.95,1.), foam=vec3(.96,1.,1.);
]]
local jet, orb, ripple
local function shaders()
  if quad then return end
  quad=g.newMesh({{0,0,0,0},{1,0,1,0},{1,1,1,1},{0,1,0,1}},"fan","static")
  jet=g.newShader(common..[[
    extern vec2 axis;
    extern float span, radius;
    vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen) {
      vec2 p=pixel(uv);
      float d=-dot(p,axis);
      float y=dot(p,vec2(-axis.y,axis.x));
      // Disturbances convect toward the nose. Keep the nozzle narrow,
      // then let pressure fluctuations corrugate the free surface.
      float u=clamp(d/span,0.,1.);
      float a=sin(d*.23+tick*1.7), b=sin(d*.48+tick*2.4+a);
      float center=(a*.10+b*.05)*radius;
      float width=radius*(1.-.42*u+.08*b+.05*sin(d*.93+tick));
      float chop=sin(d*.87+tick*3.2+2.*y+sin(d*.43+tick));
      float side=y-center;
      float edge=length(vec2(max(0.,max(-d,d-span)),side));
      float depth=width-edge+.48*chop;
      if (depth<0.) discard;
      float stream=sin(side*1.9+a+sin(d*.16+tick*2.));
      float froth=sin(d*.56+tick*2.6+side*.8)+b*.55;
      vec3 ink=depth<.85 ? deep : depth<1.6 ? blue : aqua;
      if (depth>.65 && stream>.26) ink=light;
      if (side>0. && stream<-.45) ink=blue;
      if (depth>.9 && ((stream>.80 && froth>-.6) || (d<radius*1.6 && froth>.1))) ink=foam;
      return vec4(ink,color.a*(depth<.65 ? .78 : .97));
    }
  ]])
  orb=g.newShader(common..[[
    extern float radius, mode;
    vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen) {
      vec2 p=pixel(uv);
      float r=length(p);
      float depth=radius-r;
      if (depth<0.) discard;
      float shine=length(p+vec2(.35,.45)*radius);
      float glint=length(p-vec2(.38,.49)*radius);
      vec3 ink;
      float alpha=1.;
      if (mode==0.) {
        // A clear bubble has a bright meniscus and a transparent center.
        ink=depth<.9 ? deep : p.y>0. ? aqua : light;
        if (depth>1.6) { ink=blue; alpha=.30; }
        if (glint<1.05) { ink=light; alpha=.9; }
      } else if (mode==1.) {
        float swirl=sin(.62*p.x+tick*1.6+sin(p.y*.6-tick));
        ink=depth<.9 ? deep : depth<2. ? blue : swirl>.6 ? light : aqua;
      } else {
        ink=depth<1. ? vec3(.12,.09,.24) : vec3(.24,.19,.44);
        if (glint<1.5) ink=vec3(.51,.39,.70);
      }
      if (shine<radius*.30) { ink=foam; alpha=1.; }
      return vec4(ink,alpha*color.a);
    }
  ]])
  ripple=g.newShader(common..[[
    extern float radius, thickness, squash;
    vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen) {
      vec2 p=pixel(uv);
      p.y/=squash;
      float r=length(p);
      float chop=sin(p.x*.41+p.y*.32+tick*1.6)+.55*sin(p.y*.76-p.x*.18-tick);
      float crest=radius-r+chop*thickness*.14;
      if (crest<0. || crest>thickness) discard;
      float t=crest/thickness;
      vec3 ink=t<.12 ? blue : t<.38+.12*chop ? foam : t<.62 ? light : aqua;
      return vec4(ink,color.a*(1.-.65*t));
    }
  ]])
end

local function paint(shader,x,y,l,t,r,b,tick,alpha,mesh)
  g.setShader(shader)
  shader:send("bounds",{l,t,r-l+1,b-t+1})
  shader:send("tick",tick)
  g.setColor(1,1,1,alpha or 1)
  g.draw(mesh or quad,round(x)+l,round(y)+t,0,r-l+1,b-t+1)
  g.setShader()
end

-- Clip expanding ground waves against the same cover as the attack. Only
-- these large circular waves need a radial mesh instead of the shared quad.
local fan
local function coveredDisk(world,field,reach)
  local rays=96
  if not fan then
    fan=g.newMesh(rays+2,"fan","stream")
    fan:setVertex(1,.5,.5,.5,.5,1,1,1,1)
  end
  local cover=K.sim.coverQuery(world,field.x,field.groundY or field.y,reach,0)
  for i=0,rays do
    local a=i*2*math.pi/rays
    local dx,dy=math.cos(a),math.sin(a)
    local r=.5*(cover(dx*reach,dy*reach) or 1)
    local u,v=.5+r*dx,.5+r*dy
    fan:setVertex(i+2,u,v,u,v,1,1,1,1)
  end
  return fan
end

local function wave(x,y,radius,width,squash,tick,alpha,world,field)
  shaders()
  local w=math.ceil(radius+width*.25)
  local h=math.ceil(w*squash)
  ripple:send("radius",radius); ripple:send("thickness",width); ripple:send("squash",squash)
  local mask=world and coveredDisk(world,field,w+.5)
  paint(ripple,x,y,-w,-h,w,h,tick,alpha,mask)
end

local function bead(x,y,r,alpha,ink)
  x,y=round(x),round(y)
  if ink then g.setColor(.23,.16,.40,alpha) else g.setColor(.14,.61,.94,alpha) end
  g.rectangle("fill",x,y,r+1,r+1)
  if ink then g.setColor(.62,.54,.91,alpha) else g.setColor(.86,1,1,alpha) end
  g.rectangle("fill",x,y,r,1)
end

-- Droplets lose forward momentum and fall away from the column under gravity.
local function stream(x,y,dx,dy,span,radius,tick,alpha,sparse)
  if span<.5 then return end
  shaders()
  local tx,ty=-dx*span,-dy*span
  local pad=math.ceil(radius*1.6)
  jet:send("axis",{dx,dy}); jet:send("span",span); jet:send("radius",radius)
  paint(jet,x,y,math.min(0,round(tx))-pad,math.min(0,round(ty))-pad,
    math.max(0,round(tx))+pad,math.max(0,round(ty))+pad,tick,alpha)
  for i=1,math.ceil(span/(sparse and 26 or 5)) do
    local age=(i*.618+tick*.21)%1
    local d=(i*.37+age*.20)%1*span
    local side=(i%2==0 and 1 or -1)*(radius*.72+age*(4+i%5))
    local px,py=x-dx*d-dy*side,y-dy*d+dx*side+age*age*6
    bead(px,py,1,(1-age*.6)*alpha)
    if not sparse and i%3==0 then bead(px-dx*2,py-dy*2,1,.75*alpha) end
  end
end

-- Use the same projected mouth and convergence point as the projectile head.
-- The tail leaves the muzzle after a short burst and drains into the splash.
local function jetVector(p,name)
  local pump=name=="HYDRO_PUMP"
  local power=p.attack and p.attack.hydroPower or 0
  -- Vary the breakup point across the fan, without moving any leading edge.
  local length=pump and 38+power*(23+19*math.sin((p.shot or 1)*2.4)) or 57
  local span=math.min(length,p.distance)
  local ex,ey=emitters.offset(p.emission,p.distance)
  local sx,sy=emitters.offset(p.emission,p.distance-span)
  local dx,dy=p.dx*span+ex-sx,p.dy*span+ey-sy
  -- Follow Water Gun's short recoil at the mouth, then detach the tail.
  local a=p.caster
  if not pump and a and not (p.attack and p.attack.isMirrorReturn) and p.distance<length then
    local attach=math.min(1,(length-p.distance)/12)
    local mx,my=a.x+a.emitterX+p.dx*a.emitterForward,a.y+a.emitterY+p.dy*a.emitterForward
    dx=dx+attach*(p.x-p.dx*span-mx)
    dy=dy+attach*(p.y-p.dy*span-my)
  end
  local reach=math.sqrt(dx*dx+dy*dy)
  if reach<.5 then return 0,0,0 end
  return dx/reach,dy/reach,reach
end

local function hose(p,name,x,y,dx,dy,reach,elapsed)
  local pump=name=="HYDRO_PUMP"
  local span=reach-elapsed*340
  if span<=0 then return end
  local tick=frame(p.age+elapsed)+(p.shot or 1)*3
  stream(x,y,dx,dy,span,pump and 3.8 or 4.3,tick,
    (pump and .84 or 1)*math.min(1,span/7),pump)
end

function W.drawShot(p,name,x,y,progress)
  if jets[name] then
    local dx,dy,span=jetVector(p,name)
    hose(p,name,x,y,dx,dy,span,0)
    return
  end
  shaders()
  local tick=frame(p.age)
  local phase=tick+(p.shot or 1)*2
  local r,mode,alpha=5,0,1
  if bubbles[name] then
    r=(name=="BUBBLE" and 4.1 or 4.5)+.5*math.sin(phase*1.5)
    y=y+math.sin(phase)*1.5
    if name=="BUBBLE" then alpha=math.min(1,(1-progress)/.18) end
  elseif name=="WATER_PULSE" then
    mode,r=1,5.8+math.sin(phase)
    wave(x,y,7+tick%4,2,1,tick,1-tick%4*.17)
  else
    mode=2
    for i=1,3 do
      local d=math.min(p.distance,i*5)
      bead(x-p.dx*d,y-p.dy*d+math.sin(i+tick)*i,3-i%3,.85,true)
    end
  end
  orb:send("radius",r); orb:send("mode",mode)
  local pad=math.ceil(r)
  paint(orb,x,y,-pad,-pad,pad,pad,tick,alpha)
end

function W.cannon(beam,a,x,y)
  local span=beam.length-a.emitterForward
  local fade=math.min(1,(beam.duration-beam.age)/.13)
  stream(x+beam.dx*beam.length,y+beam.dy*beam.length,beam.dx,beam.dy,span,8*fade,frame(beam.age),fade)
end

-- An expanding crown with ballistic drops. Use event age, never render-time
-- randomness, so hit lag and pause freeze the complete splash.
local function splash(x,y,age,size,ink)
  local tick=frame(age)
  local t=tick/4
  if t>=1 then return end
  if not ink then wave(x,y,size*(.35+.65*t),2,.56,tick,1-t) end
  for i=1,math.ceil(size) do
    local angle=i*2.4
    local reach=size*(.2+.8*t)
    local px=x+math.cos(angle)*reach
    local py=y+math.sin(angle)*reach*.5-size*t*(3.4+i%4*.5-4*t)
    bead(px,py,tick<2 and 2 or 1,1-t*.7,ink)
  end
end

function W.ended(s,p)
  local name=W.projectile(p)
  if not name or name=="WATER_PULSE" then return end
  local list=s.vfx.splashes
  local ex,ey=emitters.offset(p.emission,p.distance)
  local f={x=p.x+ex,y=p.y+ey,age=0,life=1/3,name=name}
  if jets[name] then
    f.shot=p
    f.dx,f.dy,f.span=jetVector(p,name)
  end
  list[#list+1]=f
end

local function drawSplash(f,x,y)
  if f.shot then hose(f.shot,f.name,x,y,f.dx,f.dy,f.span,f.age) end
  local size=f.name=="WATER_GUN" and 11 or bubbles[f.name] and 5 or 7
  splash(x,y,f.age,size,f.name=="OCTAZOOKA")
end

function W.pulse(f,x,y)
  local tick=frame(f.age)
  wave(x,y,f.radius*(tick+1)/4,3,1,tick,1-tick*.18)
  splash(x,y,f.age,9)
end

local function burst(w,b,x,y)
  local tick=frame(b.age)
  local t=math.min(1,(tick+1)/5)
  local radius=b.radius*(1-(1-t)^2)
  wave(x,y,radius,math.min(radius,6+radius*.14),1,tick,math.min(1,(1-t)*2+.18),w,b)
  if move(b.key)=="DIVE" then
    -- A crown erupts on resurfacing. The center rises fastest, with the
    -- outer sheets tipping outward before falling back under gravity.
    for i=-2,2 do
      local dx=i*10*t
      local dy=-t*(120-100*t-10*math.abs(i))
      local len=math.sqrt(dx*dx+dy*dy)
      stream(x+dx,y+dy,dx/len,dy/len,len*(1-t*t),4,tick+i,1-t*t,true)
    end
    splash(x,y,b.age,17)
  end
end

function W.pool(w,f,x,y)
  local tick=frame(f.age)
  local fade=math.min(1,(f.duration-f.age)*2)
  for i=1,4 do
    local t=(tick+3*i)%14/14
    local dx,dy=math.sin(i*2.4)*18,math.cos(i*2.4)*15
    wave(x+dx,y+dy,2+t*10,1.6,.5,tick,(1-t)*.72*fade)
  end
  if f.age<.5 then wave(x,y,f.radius*(tick+1)/6,4,1,tick,1-tick/6,w,f) end
end

local function waterfall(a,c,x,y)
  local age=c.age-c.release
  local tick=frame(age)
  local dx,dy=c.dx,c.dy
  local r=a.hurtRadius+4
  stream(x+dx*r,y+dy*r,dx,dy,2*r+age*65,r,tick,.86)
  splash(x-dx*r,y-dy*r,age,11)
end

function W.collect(s,add)
  local w=s.world
  for _,f in ipairs(s.vfx.splashes) do
    add(f.x,f.y,function(x,y)drawSplash(f,x,y)end)
  end
  for _,b in ipairs(w.bursts) do
    local name=move(b.key)
    if name=="SURF" or name=="DIVE" then
      add(b.x,b.groundY,function(x,y)burst(w,b,x,y)end,b.groundY-1)
    end
  end
  for _,a in ipairs(w.actors) do
    local c=a.attack
    if c and c.released and move(c.key)=="WATERFALL" then
      local tune=K.sim.config(w.library.moves[c.key])
      if c.age-c.release<tune.lunge_seconds then
        add(a.x,a.y,function(x,y)waterfall(a,c,x,y)end,a.y-.1)
      end
    end
  end
end

-- Only replace clips belonging to this move. Several unrelated abilities
-- share the same native effect IDs.
function W.effect(e,x,y)
  if move(e.chargeKey)=="DIVE" then
    local tick=frame(e.age)
    wave(x,y+6,6+tick*3,3,.55,tick,1-e.age/e.duration)
    splash(x,y+6,e.age,11)
    return true
  end
  local release=move(e.releaseKey)
  if release and (jets[release] or bubbles[release] or release=="WATER_PULSE"
      or release=="OCTAZOOKA" or release=="HYDRO_CANNON" or release=="DIVE") then return true end
  local name=move(e.impactKey)
  if not name then return false end
  if name=="SURF" then
    local tick=frame(e.age)
    local fall=math.min(1,(e.duration-e.age)/.22)
    local height=math.min(34,10+tick*12)
    stream(x,y+6,0,1,height,10,tick,fall)
    splash(x,y+6,e.age%(1/3),12*fall)
  elseif name=="HYDRO_CANNON" or name=="WATERFALL" then
    splash(x,y,e.age,14)
  elseif name=="WATER_SPORT" then
    splash(x,y,e.age,19)
  elseif name=="CRABHAMMER" or name=="CLAMP" then
    splash(x,y,e.age,name=="CRABHAMMER" and 12 or 6)
    return false
  elseif not (jets[name] or bubbles[name] or name=="OCTAZOOKA") then
    return false
  end
  return true
end
return W
