-- Each cast feeds a moving 2D grid of temperature, fuel and gas velocity.
-- The simulation runs at twice the arena resolution. Only the display pass
-- snaps to game pixels and maps temperature to a palette.
local g = love.graphics
local Flame = {}
local dt, resolution, velocityRange = 1/60, 2, 128
local empty = {}
local profiles = {
  EMBER        = {size=160, radius=2.3, jet=30},
  FLAMETHROWER = {size=320, radius=3.5, jet=86, spread=3.2},
  FIRE_BLAST   = {size=112, radius=5.0, jet=50, spokes=true},
  WILL_O_WISP  = {size=96,  radius=4.2, jet=18, palette=1},
  SACRED_FIRE  = {size=112, radius=5.1, jet=48, palette=2},
}

function Flame.profile(p)
  if not p.water and not p.shockwave then return profiles[p.key:match(":MOVE_(.+)$")] end
end

local inject, advance, display, quad
local function shaders()
  if advance then return end
  quad = g.newMesh({{-1,-1,0,0},{1,-1,1,0},{1,1,1,1},{-1,1,0,1}}, "fan", "static")
  inject = g.newShader([[
    vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen) {
      vec2 p = 2.0 * uv - 1.0;
      return vec4(color.rg, 1.0, color.a * (1.0 - smoothstep(0.04, 1.0, dot(p,p))));
    }
  ]])
  advance = g.newShader([[
    extern Image inlet;
    extern vec2 origin, shift;
    extern float span, clock;
    vec4 gas(Image field, vec2 uv) {
      if (min(uv.x,uv.y) < 0.0 || max(uv.x,uv.y) >= 1.0) return vec4(0.,0.,0.5,0.5);
      return Texel(field,uv);
    }
    vec4 effect(vec4 color, Image field, vec2 uv, vec2 screen) {
      vec2 world = origin + uv*span;
      vec2 oldUV = uv + shift/span;
      vec2 velocity = (gas(field,oldUV).ba - 0.5)*256.0;
      // Curl of two traveling stream functions. The two scales roll the edge
      // of a rising plume into vortices and break the thinner tongues apart.
      vec2 a = world*0.19 + vec2(-clock*3.4,clock*5.6);
      vec2 b = world*0.43 + vec2(clock*4.1,clock*8.2);
      b += 1.6*vec2(sin(clock*2.1),cos(clock*2.6));
      vec2 curl = 38.0*vec2(sin(a.x)*cos(a.y),-cos(a.x)*sin(a.y))
                + 17.0*vec2(sin(b.x)*cos(b.y),-cos(b.x)*sin(b.y));
      vec2 air = curl + vec2(0.0,-30.0);
      vec2 back = oldUV - (velocity + air)/(60.0*span);
      vec4 prev = gas(field,back);
      vec4 feed = Texel(inlet,uv);
      // Fuel-rich pockets burn brightest as they entrain fresh air. Vary the
      // inlet mixture in space and time rather than lighting each shot solid.
      float fold = sin(a.x + 1.8*sin(a.y)) + 0.6*sin(b.y + 1.4*sin(b.x));
      float mixing = 0.5 + 0.30*fold;
      float fuel = min(1.0, prev.g + feed.b*(0.28 + 0.28*mixing));
      float oxygen = clamp(1.0 - 0.7*fuel + 0.5*mixing,0.2,1.0);
      float burn = fuel * oxygen * 0.26;
      float ignition = feed.b*feed.b*(0.55 + 0.36*mixing);
      float loss = mix(0.027,0.007,mixing);
      float heat = clamp(max(prev.r*0.90 + burn*0.78 - loss,ignition),0.,1.);
      velocity = (prev.ba - 0.5)*256.0*0.94;
      velocity.y -= heat*3.0;
      velocity = mix(velocity,(feed.rg-0.5)*256.0/max(feed.b,0.001),feed.b*0.67);
      return vec4(heat,fuel-burn,clamp(0.5+velocity/256.0,0.0,1.0));
    }
  ]])
  display = g.newShader([[
    extern float span, palette;
    vec4 effect(vec4 color, Image field, vec2 uv, vec2 screen) {
      vec2 cell = (floor(uv*span)+0.5)/span;
      vec2 gas = Texel(field,cell).rg;
      float t = gas.r + 0.025*gas.g;
      if (t < 0.14) discard;
      vec3 rim = vec3(.57,.16,.12), red = vec3(.90,.24,.08), orange = vec3(1.,.48,.08);
      vec3 gold = vec3(1.,.74,.19), core = vec3(1.,.94,.55), hot = vec3(1.,1.,.85);
      if (palette == 1.) {
        rim=vec3(.25,.16,.44); red=vec3(.40,.27,.68); orange=vec3(.57,.43,.89);
        gold=vec3(.62,.68,.98); core=vec3(.78,.89,1.); hot=vec3(.94,.98,1.);
      } else if (palette == 2.) {
        red=vec3(.93,.37,.08); orange=vec3(1.,.62,.12); gold=vec3(1.,.84,.27);
        core=vec3(1.,.98,.68);
      }
      vec3 ink = t<.22 ? rim : t<.34 ? red : t<.51 ? orange : t<.71 ? gold : t<.94 ? core : hot;
      return vec4(ink,1.);
    }
  ]])
end

-- Reuse targets between casts. At most one idle pair per size is retained.
local idle, inlets = {}, {}
local function targets(size)
  local pair = idle[size]
  if pair then idle[size]=nil else
    local pixels = size*resolution
    local format = g.getCanvasFormats().rgba16f and "rgba16f" or "rgba8"
    pair = {}
    for i=1,2 do
      pair[i]=g.newCanvas(pixels,pixels,{format=format,dpiscale=1})
      pair[i]:setFilter("linear","linear")
    end
    if not inlets[size] then inlets[size]=g.newCanvas(pixels,pixels,{dpiscale=1}) end
  end
  g.setCanvas(pair[1]); g.clear(0,0,.5,.5)
  return pair
end

local function stamp(x,y,radius,vx,vy,strength)
  g.setColor(.5+vx/(2*velocityRange),.5+vy/(2*velocityRange),1,strength)
  g.draw(quad,x,y,0,radius,radius)
end

local function simulate(f)
  local spec, size = f.profile, f.profile.size
  -- Follow the live sources in arena space. Translate the old field by the
  -- exact origin delta so a moving caster or camera cannot drag the wake.
  local x,y = f.x,f.y
  if #f.sources>0 then
    x=math.floor((f.left+f.right-size)/2)
    y=math.floor((f.top+f.bottom-size)/2)-8
    -- Only shade the portion of the grid reached by this cast and its wake.
    f.minX=math.min(f.minX or f.left,f.left); f.maxX=math.max(f.maxX or f.right,f.right)
    f.minY=math.min(f.minY or f.top,f.top); f.maxY=math.max(f.maxY or f.bottom,f.bottom)
  end
  local left=math.max(0,math.floor(f.minX-x)-40)
  local top=math.max(0,math.floor(f.minY-y)-48)
  local right=math.min(size,math.ceil(f.maxX-x)+40)
  local bottom=math.min(size,math.ceil(f.maxY-y)+40)
  g.setScissor()
  if not f.pair then f.pair=targets(size) end
  local pair, inlet = f.pair, inlets[size]
  g.setCanvas(inlet); g.clear(.5,.5,0,0)
  g.origin(); g.scale(resolution); g.translate(-x,-y)
  g.setBlendMode("alpha","alphamultiply"); g.setShader(inject)
  for _,s in ipairs(f.sources) do
    local p,r = s.p,spec.radius+(spec.spread or 0)*s.progress
    local vx,vy = p.dx*spec.jet,p.dy*spec.jet
    if p.grounded then vx,vy=0,-10 end
    stamp(s.x,s.y,r,vx,vy,1)
    if spec.spokes then
      -- Five fuel jets, each depositing momentum into the surrounding gas.
      for i=0,4 do
        local angle=i*math.pi*.4-math.pi*.5
        local dx,dy=math.cos(angle),math.sin(angle)
        stamp(s.x+dx*6,s.y+dy*6,r*.80,vx+dx*38,vy+dy*38,.98)
        stamp(s.x+dx*11,s.y+dy*11,r*.57,vx+dx*65,vy+dy*65,.84)
      end
    end
  end
  g.origin(); g.setCanvas(pair[2]); g.clear(0,0,.5,.5)
  g.setScissor(left*resolution,top*resolution,(right-left)*resolution,(bottom-top)*resolution)
  g.setBlendMode("replace","premultiplied")
  g.setShader(advance); advance:send("inlet",inlet)
  advance:send("origin",{x,y}); advance:send("shift",{x-(f.x or x),y-(f.y or y)})
  advance:send("span",size); advance:send("clock",f.age+f.phase)
  g.setColor(1,1,1,1); g.draw(pair[1])
  pair[1],pair[2]=pair[2],pair[1]
  f.x,f.y=x,y
end

local function step(s,projectiles,sim,emitters)
  local layers=s.flameFields
  for _,f in ipairs(layers or empty) do
    f.sources={}; f.left,f.top,f.right,f.bottom=math.huge,math.huge,-math.huge,-math.huge
  end
  for _,p in ipairs(projectiles) do
    local spec=Flame.profile(p)
    if spec then
      if not layers then layers={}; s.flameFields=layers end
      local cast=p.attack or p
      local field
      for _,f in ipairs(layers) do if f.cast==cast and f.profile==spec then field=f; break end end
      if not field then
        field={cast=cast,profile=spec,sources={},age=0,phase=((cast.id or 0)%47)*.37,
          left=math.huge,top=math.huge,right=-math.huge,bottom=-math.huge}
        layers[#layers+1]=field
      end
      local tune=sim.config(s.world.library.moves[p.key])
      local x,y,progress=emitters.projectilePosition(s.world,p,tune,sim)
      field.sources[#field.sources+1]={p=p,x=x,y=y,progress=progress}
      field.left,field.top=math.min(field.left,x),math.min(field.top,y)
      field.right,field.bottom=math.max(field.right,x),math.max(field.bottom,y)
      field.sortY=p.y+(p.emission and p.emission.groundOffset or 0)+.01
    end
  end
  if not layers or #layers==0 then return end
  g.push("all"); g.origin(); g.setScissor(); g.setColorMask(true,true,true,true)
  shaders()
  for i=#layers,1,-1 do
    local f=layers[i]
    f.age=f.age+dt
    f.cooling=#f.sources>0 and 0 or (f.cooling or 0)+dt
    if f.cooling>.55 then
      local size=f.profile.size
      if not idle[size] then idle[size]=f.pair else for _,c in ipairs(f.pair) do c:release() end end
      table.remove(layers,i)
    else
      simulate(f)
    end
  end
  g.pop()
  if #layers==0 then s.flameFields=nil end
end

-- Sample positions at the combat tick, including frames that run several
-- physics steps. Residual heat can cool during the end-of-battle animation.
function Flame.update(s,elapsed,sim,emitters,coolingOnly)
  local sources=coolingOnly and empty or s.world.projectiles
  if #sources==0 and not s.flameFields then return end
  s.flameAccumulator=math.min((s.flameAccumulator or 0)+elapsed,4*dt)
  while s.flameAccumulator>=dt do
    s.flameAccumulator=s.flameAccumulator-dt
    step(s,sources,sim,emitters)
  end
end

function Flame.collect(s,add)
  for _,f in ipairs(s.flameFields or empty) do
    local size=f.profile.size
    add(f.x+size/2,f.sortY,function(x,y)
      g.setShader(display); display:send("span",size); display:send("palette",f.profile.palette or 0)
      g.setColor(1,1,1,1)
      g.draw(f.pair[1],math.floor(x-size/2+.5),math.floor(y+f.y-f.sortY+.5),0,1/resolution)
    end,f.sortY)
  end
end
return Flame
