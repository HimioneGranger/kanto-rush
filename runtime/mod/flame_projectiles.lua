-- Each cast feeds a moving 2D grid of temperature, fuel and gas velocity.
-- The simulation runs at twice the arena resolution. Only the display pass
-- snaps to game pixels and maps temperature to a palette.
local g = love.graphics
local Flame = {}
local solverHz, appearanceHz = 60, 12
local dt, resolution, velocityRange = 1/solverHz, 2, 128
local empty = {}
local profiles = {
  EMBER        = {radius=2.3, jet=30},
  FLAMETHROWER = {radius=3.5, jet=86, spread=3.2},
  FIRE_BLAST   = {travels=true, radius=5.0, jet=50, spokes=true},
  WILL_O_WISP  = {travels=true, radius=4.2, jet=18, palette=1},
  SACRED_FIRE  = {travels=true, radius=5.1, jet=48, palette=2},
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
    extern float span, oldSpan, clock;
    vec4 gas(Image field, vec2 uv) {
      if (min(uv.x,uv.y) < 0.0 || max(uv.x,uv.y) >= 1.0) return vec4(0.,0.,0.5,0.5);
      return Texel(field,uv);
    }
    // Curl of sin(x + 0.8 sin(y)) sin(y). The bend and the independent
    // orientations keep the eddies from lining up in rows across the arena.
    vec2 eddy(vec2 phase) {
      float sy=sin(phase.y), cy=cos(phase.y);
      float bent=phase.x+0.8*sy, slope=cos(bent)*sy;
      return vec2(cy*(sin(bent)+0.8*slope),-slope);
    }
    vec4 effect(vec4 color, Image field, vec2 uv, vec2 screen) {
      vec2 world = origin + uv*span;
      vec2 oldUV = (uv*span + shift)/oldSpan;
      vec2 velocity = (gas(field,oldUV).ba - 0.5)*256.0;
      // Curl of two traveling stream functions. The two scales roll the edge
      // of a rising plume into vortices and break the thinner tongues apart.
      mat2 coarse = mat2(0.8,0.6,-0.6,0.8);
      mat2 fine = mat2(0.96,-0.28,0.28,0.96);
      vec2 a = (world*coarse)*0.19 + vec2(-clock*3.4,clock*5.6);
      vec2 b = (world*fine)*0.43 + vec2(clock*4.1,clock*8.2);
      b += 1.6*vec2(sin(clock*2.1),cos(clock*2.6));
      vec2 curl = 38.0*(coarse*eddy(a)) + 17.0*(fine*eddy(b));
      vec2 air = curl + vec2(0.0,-30.0);
      vec2 back = oldUV - (velocity + air)/(60.0*oldSpan);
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
      float opacity = smoothstep(.08,.42,t);
      if (opacity == 0.) discard;
      vec3 rim = vec3(1.,.14,.07), red = vec3(.99,.26,.08), orange = vec3(1.,.48,.08);
      vec3 gold = vec3(1.,.74,.19), core = vec3(1.,.94,.55), hot = vec3(1.,1.,.85);
      if (palette == 1.) {
        rim=vec3(.54,.32,.88); red=vec3(.56,.38,.90); orange=vec3(.57,.43,.89);
        gold=vec3(.62,.68,.98); core=vec3(.78,.89,1.); hot=vec3(.94,.98,1.);
      } else if (palette == 2.) {
        red=vec3(.93,.37,.08); orange=vec3(1.,.62,.12); gold=vec3(1.,.84,.27);
        core=vec3(1.,.98,.68);
      }
      vec3 ink = t<.22 ? rim : t<.34 ? red : t<.51 ? orange : t<.71 ? gold : t<.94 ? core : hot;
      // The held frame is composited as a premultiplied canvas.
      return vec4(ink*opacity,opacity);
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

local function recycle(size,pair)
  if idle[size] then
    for _,canvas in ipairs(pair) do canvas:release() end
  else
    idle[size]=pair
  end
end

-- Keep the last second of source positions (plus the previous second while
-- the current one fills). The wake cools in under a second. A halo gives
-- rising and sideways gas room beyond both the old and the current sources.
local function domain(f)
  local epoch=math.floor((f.tick-1)/solverHz)
  if epoch~=f.epoch then
    f.previous,f.recent,f.epoch=f.recent,nil,epoch
  end
  if #f.sources>0 then
    local r=f.recent or {left=f.left,right=f.right,top=f.top,bottom=f.bottom}
    r.left,r.right=math.min(r.left,f.left),math.max(r.right,f.right)
    r.top,r.bottom=math.min(r.top,f.top),math.max(r.bottom,f.bottom)
    f.recent=r
  end
  local r=f.recent or f.previous
  local old=f.previous or r
  local left,right=math.min(r.left,old.left),math.max(r.right,old.right)
  local top,bottom=math.min(r.top,old.top),math.max(r.bottom,old.bottom)
  local halo=96
  local size=64*math.ceil((math.max(right-left,bottom-top)+2*halo)/64)
  return math.floor((left+right-size)/2),math.floor((top+bottom-size)/2),size
end

local function simulate(f)
  local spec=f.profile
  local x,y,size=domain(f)
  local previous,oldSize=f.pair,f.size
  if oldSize~=size then f.pair=targets(size) end
  local pair,inlet=f.pair,inlets[size]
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
  g.origin(); g.setCanvas(pair[2])
  g.setBlendMode("replace","premultiplied")
  g.setShader(advance); advance:send("inlet",inlet)
  advance:send("origin",{x,y}); advance:send("shift",{x-(f.x or x),y-(f.y or y)})
  advance:send("span",size); advance:send("oldSpan",oldSize or size)
  advance:send("clock",f.tick*dt+f.phase)
  g.setColor(1,1,1,1)
  local input=(previous or pair)[1]
  local scale=size/(oldSize or size)
  g.draw(input,0,0,0,scale,scale)
  if previous and previous~=pair then recycle(oldSize,previous) end
  pair[1],pair[2]=pair[2],pair[1]
  f.x,f.y,f.size=x,y,size
end

-- Publish palette-mapped frames on the battle clock. A solitary traveling
-- shot carries its held image. A multi-source jet or a cooling wake holds
-- its frame in arena space, including while the camera moves.
local function present(f)
  local index=math.floor((f.tick-1)*appearanceHz/solverHz)
  local source=f.profile.travels and #f.sources==1 and f.sources[1]
  if index~=f.frameIndex then
    if not f.frame or f.frame:getWidth()~=f.size then
      if f.frame then f.frame:release() end
      f.frame=g.newCanvas(f.size,f.size,{dpiscale=1})
      f.frame:setFilter("nearest","nearest")
    end
    g.setCanvas(f.frame); g.clear(0,0,0,0)
    g.setShader(display); display:send("span",f.size); display:send("palette",f.profile.palette or 0)
    g.draw(f.pair[1],0,0,0,1/resolution)
    f.frameIndex,f.frameX,f.frameY=index,f.x,f.y
    f.offsetX,f.offsetY=0,0
    f.anchor=source
  end
  if source and f.anchor and source.p==f.anchor.p then
    f.offsetX,f.offsetY=source.x-f.anchor.x,source.y-f.anchor.y
  end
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
        field={cast=cast,profile=spec,sources={},tick=0,phase=((cast.id or 0)%47)*.37,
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
    f.tick=f.tick+1
    f.cooling=#f.sources>0 and 0 or (f.cooling or 0)+dt
    if f.cooling>.55 then
      recycle(f.size,f.pair)
      f.frame:release()
      table.remove(layers,i)
    else
      simulate(f)
      present(f)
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
    local left,top=f.frameX+f.offsetX,f.frameY+f.offsetY
    add(left+f.frame:getWidth()/2,f.sortY,function(x,y)
      g.setColor(1,1,1,1)
      g.setBlendMode("alpha","premultiplied")
      g.draw(f.frame,math.floor(x-f.frame:getWidth()/2+.5),math.floor(y+top-f.sortY+.5))
    end,f.sortY)
  end
end
return Flame
