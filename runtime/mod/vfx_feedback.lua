-- Combat events -> procedural effects. Listens to the world's existing hooks
-- (damage contacts, projectile ends, ground bursts, knockback, dodges and
-- knockouts) and spawns presentation only; no rule or timing outside the
-- knockout freeze changes. See vfx.lua for the renderer.
return function(kernel,lib,VFX,ground,flames,waterMoves,electricMoves)
  local S=kernel.sim
  local F={}
  local P=VFX.palettes
  local claw={SCRATCH=true,FURY_SWIPES=true,SLASH=true,METAL_CLAW=true,CRUSH_CLAW=true,DRAGON_CLAW=true,FALSE_SWIPE=true,CUT=true}
  local bite={BITE=true,CRUNCH=true,HYPER_FANG=true,SUPER_FANG=true,POISON_FANG=true,LEECH_LIFE=true}
  local debrisTypes={ROCK=true,GROUND=true,FIGHTING=true,STEEL=true}
  F.koFreeze=.30

  local function name(recipe) return recipe and recipe.id and recipe.id:match(":MOVE_(.+)$") or "" end
  local function kind(recipe) return recipe and recipe.move_type or "NORMAL" end
  local function palette(recipe,t)
    return t=="ELECTRIC" and electricMoves.ramp(recipe.id) or VFX.palette(t)
  end
  local function bright(ramp) return ramp[1] end
  local function mid(ramp) return ramp[math.min(#ramp,2)] end
  local function dark(ramp) return ramp[#ramp] end
  local function wet(s,x,y) return ground.inWater and ground.inWater(s.ground,x,y) end

  -- Dust on land, droplets on water.
  local function dust(s,fx,x,y,n,o)
    o=o or {}
    if wet(s,x,y) then
      fx:emit{x=x,y=y,z=0,n=n,speed={20,60},vz={40,90},gravity=320,life={.25,.45},ramp=P.SPLASH,size=1,dir=o.dir,spread=o.spread}
      fx:addRing{x=x,y=y,r0=2,r1=7+(o.radius or 4),life=.35,ramp=P.SPLASH,squash=.45,alpha=.8}
    else
      fx:emit{x=x,y=y,z=1,n=n,kind="puff",speed=o.speed or {10,38},dir=o.dir,spread=o.spread,vz={4,14},drag=5,
        life=o.life or {.3,.55},ramp=P.DUST,grow=o.grow or {1,3},alpha=.75,fade=.6,jitter=o.jitter or 3}
    end
  end
  F.dust=dust

  local function addHitRing(fx, ring)
    local radiusScale = 0.75
    ring.r0 = ring.r0 * radiusScale
    ring.r1 = ring.r1 * radiusScale
    -- A shorter path takes proportionally less time at 1.5x radial speed.
    ring.life = ring.life * radiusScale / 1.5
    fx:addRing(ring)
  end

  local function typeExtras(fx,t,ramp,x,y,z,dx,dy,q,channel)
    local light=channel and .35 or 1
    if t=="FIRE" then
      fx:emit{x=x,y=y,z=z,n=math.floor((4+q*30)*light),speed={10,40},vz={25,70},gravity=-20,drag=3,life={.3,.6},ramp=P.FIRE,add=true,jitter=4}
      if not channel then fx:emit{x=x,y=y,z=z+2,n=3,kind="puff",speed={4,12},vz={14,24},drag=2,life={.5,.8},ramp=P.SMOKE,grow={1,4},alpha=.45,fade=.7} end
    elseif t=="WATER" then
      fx:emit{x=x,y=y,z=z,n=math.floor((5+q*30)*light),speed={30,90},dir={dx,dy},spread=1.4,vz={40,110},gravity=380,life={.3,.5},ramp=P.SPLASH,bounce=0}
    elseif t=="ELECTRIC" then
      fx:emit{x=x,y=y,z=z,n=math.floor((5+q*24)*light),kind="streak",speed={90,180},vz={-60,60},drag=10,life={.07,.16},ramp=ramp,add=true}
    elseif t=="GRASS" or t=="BUG" then
      fx:emit{x=x,y=y,z=z,n=math.floor((3+q*16)*light),kind="leaf",speed={20,55},dir={dx,dy},spread=1.6,vz={20,50},gravity=60,drag=2.5,life={.5,.9},ramp=ramp}
    elseif t=="ICE" then
      fx:emit{x=x,y=y,z=z,n=math.floor((5+q*20)*light),speed={30,80},vz={20,70},gravity=240,life={.3,.55},ramp=P.ICE,size={1,2},bounce=.3,add=true}
    elseif t=="POISON" then
      fx:emit{x=x,y=y,z=z,n=math.floor((3+q*14)*light),kind="bubble",speed={6,20},vz={12,30},drag=2,life={.4,.7},ramp=P.POISON,size={1,2}}
    elseif t=="PSYCHIC" or t=="GHOST" or t=="DRAGON" then
      addHitRing(fx,{x=x,y=y-z,r0=3,r1=10+q*40,life=.32,ramp=ramp,add=true,breakup=.6,delay=.04})
      fx:emit{x=x,y=y,z=z,n=math.floor((3+q*14)*light),speed={10,30},vz={10,30},drag=2,life={.4,.7},ramp=ramp,add=true}
    elseif debrisTypes[t] then
      fx:emit{x=x,y=y,z=z,n=math.floor((3+q*20)*light),speed={30,90},dir={dx,dy},spread=1.3,vz={40,110},gravity=360,life={.6,1.1},ramp=P.ROCK,size={1,2},bounce=.35,fade=.25}
    end
  end

  -- The shared hit response: light, ring, sparks, type extras, ground scar,
  -- screen trauma and a type-tinted flash.
  local function hit(s,target,attack,damage,recipe,armored)
    local fx=s.vfx
    local w=s.world
    local t=kind(recipe)
    local tune=S.config(recipe)
    local channel=tune.channel
    local q=math.min(1,damage/math.max(1,target.maxHP))
    local ramp=palette(recipe,t)
    local x,y=target.x+target.hurtX,target.y
    local z=math.max(2,-target.hurtY)
    local dx,dy=attack.dx or 0,attack.dy or 0
    if dx==0 and dy==0 then dx,dy=0,1 end
    local super=attack.effectiveness and (attack.effectiveness[target] or 1)>1
    local ko=target.hp<=0
    local scale=channel and .45 or 1
    -- No light burst on ordinary hits (playtest feedback); knockouts keep theirs.
    if not channel then
      addHitRing(fx,{x=x,y=y-z,r0=3,r1=math.min(28,10+q*44),life=.18+q*.25,ramp=ramp,edge=ramp[math.min(#ramp,3)],breakup=.7})
      if super then addHitRing(fx,{x=x,y=y-z,r0=4,r1=math.min(32,14+q*50),life=.3,ramp=t=="ELECTRIC" and ramp or P.GOLD,width=2,delay=.03}) end
    end
    local sparks=math.floor(math.min(20,5+q*40)*(super and 1.5 or 1)*scale+.5)
    fx:emit{x=x,y=y,z=z,n=sparks,kind="streak",speed={80,190},dir={dx,dy},spread=1.25,vz={-30,60},drag=8,life={.12,.26},ramp=ramp,edge=dark(ramp),thick=q>=.1}
    typeExtras(fx,t,ramp,x,y,z,dx,dy,q,channel)
    local move=name(recipe)
    if claw[move] then
      fx:addSlash{x=x,y=y-z,dx=dx,dy=dy,life=.28,count=3,length=math.min(16,9+q*30),spacing=4,edge=mid(ramp),dark=dark(ramp)}
    elseif bite[move] then
      fx:addSlash{x=x,y=y-z-3,dx=1,dy=0,life=.2,count=2,length=5,spacing=7,edge={1,.6,.6}}
    end
    if not channel and q>=.12 then
      local kindOfScar=t=="FIRE" and "scorch" or debrisTypes[t] and "crack" or t=="WATER" and "wet" or "scuff"
      if wet(s,target.x,target.y) then kindOfScar=nil end
      if kindOfScar then fx:addDecal(kindOfScar,target.x+dx*3,target.y+dy*2,math.min(14,5+q*30)) end
    end
    local trauma=.27+1.8*q
    if channel then trauma=math.min(trauma,.18) end
    fx:addTrauma(trauma,dx,dy,channel and 0 or math.min(3,1+q*10))
    if s.hitFeedback then s.hitFeedback.color=t=="ELECTRIC" and mid(ramp) or VFX.flashColor(t) end
    if ko then F.knockout(s,target,attack,recipe,x,y,z,dx,dy,ramp) end
  end

  -- Final blow: hold the frame a little longer with the fallen fighter lit
  -- white, then burst outward.
  function F.knockout(s,target,attack,recipe,x,y,z,dx,dy,ramp)
    local fx=s.vfx
    s.hitLag=math.max(s.hitLag,F.koFreeze)
    if s.hitFeedback then
      s.hitFeedback.duration=math.max(s.hitFeedback.duration,F.koFreeze)
      s.hitFeedback.flash=math.max(s.hitFeedback.flash,.24)
    end
    if target.impact then target.impact.brightness=1;target.impact.settle=.45;target.impact.pixels=math.max(target.impact.pixels,3) end
    fx:addGlow{x=x,y=y,z=z,r=26,life=.5,color=bright(ramp),alpha=.85,grow=.4}
    fx:addRing{x=x,y=y-z,r0=4,r1=44,life=.55,ramp=ramp,add=true,width=2,breakup=.8}
    fx:addRing{x=x,y=y,r0=6,r1=40,life=.6,ramp=P.DUST,squash=.5,width=2,breakup=.9,delay=.05}
    fx:emit{x=x,y=y,z=z,n=26,kind="streak",speed={110,230},vz={-40,80},drag=6,life={.18,.36},ramp=ramp,add=true}
    fx:emit{x=x,y=y,z=z,n=12,speed={8,24},vz={20,40},drag=1.5,life={.8,1.3},ramp=ramp,add=true,size={1,2},jitter=6}
    dust(s,fx,target.x,target.y,8,{speed={20,60},grow={2,5},life={.5,.9},jitter=8,radius=12})
    fx:addDecal(kind(recipe)=="FIRE" and "scorch" or "crack",target.x,target.y+1,14)
    fx:addTrauma(1,dx,dy,4)
  end

  local function endProjectile(s,owner,p,recipe,reason,victim,connected,obstacle)
    local fx=s.vfx
    if not recipe or reason=="clash" then return end
    local t=kind(recipe)
    local ramp=palette(recipe,t)
    local x,y=p.fxX or p.x,p.fxY or p.y
    local z=math.max(0,(p.groundOffset or S.projectileGroundOffset(s.world,p)))
    if p.grounded then z=0 end
    if reason=="terrain" then
      fx:emit{x=x,y=y+z,z=z,n=6,kind="streak",speed={50,120},dir={-(p.dx or 0),-(p.dy or 0)},spread=1.3,drag=8,life={.08,.18},ramp=ramp,add=true}
      if debrisTypes[t] then fx:emit{x=x,y=y+z,z=z,n=5,speed={20,60},vz={30,80},gravity=360,life={.5,.9},ramp=P.ROCK,bounce=.3} end
    end
    if t=="FIRE" and (p.grounded or reason=="expiry") and not victim then
      fx:addDecal("scorch",p.x,p.y+(p.grounded and 0 or z),5,{life=12})
      fx:emit{x=x,y=y,z=0,n=2,kind="puff",speed={2,8},vz={10,18},drag=2,life={.5,.8},ramp=P.SMOKE,grow={1,3},alpha=.4}
    elseif t=="WATER" and reason~="contact" and not wet(s,p.x,p.y+z) then
      fx:addDecal("wet",p.x,p.y+z,4,{life=10})
    end
  end

  local trailRate={FIRE=60,ELECTRIC=34,WATER=18,ICE=22,GRASS=10,BUG=10,POISON=12,PSYCHIC=16,GHOST=16,DRAGON=16,ROCK=8,GROUND=8}
  local glowFor={FIRE={7,.55},ELECTRIC={6,.5},ICE={5,.35},PSYCHIC={5,.35},GHOST={5,.3},DRAGON={6,.35},WATER={4,.18}}
  local function projectiles(s,fx,dt)
    local w=s.world
    local count=#w.projectiles
    local density=math.min(1,6/math.max(1,count))
    for _,p in ipairs(w.projectiles) do
      if not flames.profile(p) and not waterMoves.projectile(p) then
        local recipe=lib.moves[p.key]
        local t=kind(recipe)
        local x,y=p.fxX or p.x,p.fxY or p.y
        local ramp=palette(recipe,t)
        local glow=glowFor[t]
        if glow then
          local flicker=t=="FIRE" and (fx.rng:random()*1.5) or 0
          local groundY=p.grounded and y+2 or p.y+S.projectileGroundOffset(w,p)
          fx:live_glow(x,y,glow[1]+flicker,ramp[math.min(#ramp,2)],glow[2]*(p.grounded and .8 or 1),groundY)
        end
        local rate=(trailRate[t] or 0)*density
        local chance=rate*dt
        while chance>0 do
          if fx.rng:random()<chance then
            if t=="FIRE" then
              fx:emit{x=x,y=y,z=0,n=1,speed={2,12},vz={10,34},life={.22,.45},ramp=ramp,size={1,2},shrink=true,jitter=2}
              if fx.rng:random()<.15 then fx:emit{x=x,y=y,z=1,n=1,kind="puff",speed={1,4},vz={8,16},drag=2,life={.4,.6},ramp=P.SMOKE,grow={1,2},alpha=.35} end
            elseif t=="ELECTRIC" then fx:emit{x=x,y=y,z=0,n=1,kind="streak",speed={40,90},drag=12,life={.05,.1},ramp=ramp,add=true}
            elseif t=="WATER" then fx:emit{x=x,y=y,z=0,n=1,speed={4,12},vz={0,20},gravity=200,life={.2,.35},ramp=P.SPLASH,jitter=2}
            elseif t=="GRASS" or t=="BUG" then fx:emit{x=x,y=y,z=0,n=1,kind="leaf",speed={4,12},gravity=40,life={.3,.5},ramp=ramp}
            elseif t=="POISON" then fx:emit{x=x,y=y,z=0,n=1,kind="bubble",speed={2,6},vz={6,14},life={.3,.5},ramp=ramp,size=1}
            elseif t=="ROCK" or t=="GROUND" then fx:emit{x=x,y=y,z=0,n=1,speed={2,8},vz={0,10},gravity=120,life={.2,.35},ramp=P.DUST}
            else fx:emit{x=x,y=y,z=0,n=1,speed={2,10},life={.25,.45},ramp=ramp,add=true,jitter=2} end
          end
          chance=chance-1
        end
      end
    end
  end

  -- Ground shock: staggered disintegrating rings, a crater, flying rubble and
  -- dust that follows the leading edge outward.
  function F.quake(s,x,y,radius,power)
    local fx=s.vfx
    radius=math.max(16,radius or 60)
    power=power or 1
    for i=0,2 do
      fx:addRing{x=x,y=y,r0=4,r1=radius*(1-i*.18),life=.45+i*.06,ramp=P.DUST,squash=.55,width=2,breakup=.85,delay=i*.07,alpha=.9}
    end
    fx:addRing{x=x,y=y,r0=3,r1=radius*.55,life=.25,ramp=P.NORMAL,squash=.55,add=true,breakup=.6}
    fx:addDecal("crack",x,y+1,math.min(26,8+radius*.18*power))
    fx:emit{x=x,y=y,z=2,n=math.floor(10+14*power),speed={40,130},vz={60,150},gravity=380,life={.7,1.2},ramp=P.ROCK,size={1,2},bounce=.35,fade=.25,jitter=6}
    fx.quakes=fx.quakes or {}
    fx.quakes[#fx.quakes+1]={x=x,y=y,radius=radius,age=0,duration=.45,next=0}
    fx:addTrauma(.55+.35*power)
  end
  local function quakeDust(s,fx,dt)
    if not fx.quakes then return end
    for i=#fx.quakes,1,-1 do
      local q=fx.quakes[i]
      q.age=q.age+dt
      local t=math.min(1,q.age/q.duration)
      local r=q.radius*(1-(1-t)^2)
      q.next=q.next-dt
      if q.next<=0 then
        q.next=.03
        for _=1,3 do
          local a=fx.rng:random()*2*math.pi
          local px,py=q.x+math.cos(a)*r,q.y+math.sin(a)*r*.55
          dust(s,fx,px,py,1,{speed={4,14},grow={1,3},life={.3,.5},jitter=1})
        end
      end
      if t>=1 then table.remove(fx.quakes,i) end
    end
  end

  -- Steam: big pale puffs that rise and spread.
  function F.steam(s,x,y,n)
    local fx=s.vfx
    fx:emit{x=x,y=y,z=2,n=n or 3,kind="puff",speed={4,14},vz={14,30},drag=1.5,life={.7,1.2},ramp={{1,1,1},{.92,.94,.96},{.8,.83,.86}},grow={2,6},alpha=.7,fade=.7,jitter=4}
  end
  local function surfaceHooks(s,fx,g)
    g.onSteam=function(x,y,n) F.steam(s,x,y,n) end
    g.onIgnite=function(x,y)
      fx:emit{x=x,y=y,z=1,n=4,speed={6,20},vz={20,50},gravity=-10,drag=2,life={.3,.6},ramp=P.FIRE,size={1,2},shrink=true}
    end
    g.onBurntOut=function(x,y)
      fx:emit{x=x,y=y,z=2,n=1,kind="puff",speed={2,6},vz={10,18},drag=2,life={.6,.9},ramp=P.SMOKE,grow={1,4},alpha=.45,fade=.7}
    end
    g.onShock=function(cells,x,y,shocked,key)
      local ramp=electricMoves.ramp(key) or P.ELECTRIC
      for _,a in ipairs(shocked) do
        fx:addBolt{color=ramp[3],x0=x,y0=y-2,x1=a.x+a.hurtX,y1=a.y+a.hurtY,life=.28}
        fx:emit{x=a.x+a.hurtX,y=a.y,z=math.max(2,-a.hurtY),n=6,kind="streak",speed={70,140},drag=10,life={.08,.16},ramp=ramp,edge=dark(ramp)}
      end
      for k=1,math.min(6,#cells) do
        local i=cells[1+math.floor(fx.rng:random()*#cells)]
        local cx,cy=g:center(i)
        fx:addBolt{color=ramp[3],x0=x,y0=y,x1=cx,y1=cy,life=.2,delay=fx.rng:random()*.08}
      end
      fx:addTrauma(.3)
      return mid(ramp)
    end
    g.onClash=function(x,y,a,b,melee,tie,dx,dy)
      local heavy=melee and tie
      for i,kind in ipairs({a,b}) do
        local ramp=VFX.palette(kind)
        local side=i==1 and 1 or -1
        fx:emit{x=x,y=y,z=8,n=heavy and 12 or 6,kind="streak",speed={80,heavy and 230 or 155},
          dir=heavy and {-dy*side,dx*side} or nil,spread=1.15,
          drag=7,life={.12,.26},ramp=ramp,edge=dark(ramp),add=true}
        if heavy then
          -- Two bright strokes meet at the contact point during the freeze.
          fx:addSlash{x=x,y=y-8,dx=dx*side,dy=dy*side,count=1,length=20,life=.09,edge=P.GOLD[2]}
        end
      end
      fx:addRing{x=x,y=y-8,r0=3,r1=heavy and 27 or 16,life=.22,ramp=P.NORMAL,breakup=.35}
      if melee then
        fx:addRing{x=x,y=y-8,r0=1,r1=14,life=.12,ramp=P.ELECTRIC}
        if heavy then
          fx:addGlow{x=x,y=y,z=8,r=11,life=.12,color=P.GOLD[2],alpha=.5}
          fx:addTrauma(.94,dx,dy,2.5)
        else fx:addTrauma(.36) end
      end
    end
    g.onAsh=function(x,y)
      fx:emit{x=x,y=y,z=8,n=6,speed={10,30},vz={10,30},gravity=40,drag=2,life={.5,.9},ramp=P.SMOKE,kind="leaf"}
    end
  end
  local function observe(s,fx,dt)
    local w=s.world
    fx:clearLive()
    local g=s.surfaces
    if g then
      local lights=0
      for i in pairs(g.fires) do
        local x,y=g:center(i)
        if lights<24 then lights=lights+1;fx:live_glow(x,y-4,6,P.FIRE[2],.5,y) end
        if fx.rng:random()<dt*5 then fx:emit{x=x+fx.rng:random()*6-3,y=y,z=4,n=1,speed={2,8},vz={20,45},gravity=-10,life={.3,.6},ramp=P.FIRE,size=1} end
        if fx.rng:random()<dt*.8 then fx:emit{x=x,y=y,z=6,n=1,kind="puff",speed={1,4},vz={12,22},drag=1.5,life={.7,1.1},ramp=P.SMOKE,grow={1,4},alpha=.35,fade=.7} end
      end
    end
    projectiles(s,fx,dt)
    quakeDust(s,fx,dt)
    -- Consume the sim's own shake requests (Earthquake/Magnitude, blasts).
    if w.shake and w.shake~=fx.lastShake then
      fx.lastShake=w.shake
      fx:addTrauma(math.min(1,w.shake.power/3))
    end
    for _,f in ipairs(w.sGroundFX or {}) do
      if f.kind=="quake" and not f.vfx then f.vfx=true;F.quake(s,f.x,f.y,f.radius,math.min(1.2,f.radius/100)) end
    end
    for _,burst in ipairs(w.bursts or {}) do
      if not burst.vfx and burst.key and S.config(lib.moves[burst.key]).phase_kind=="earth" then
        burst.vfx=true
        F.quake(s,burst.x,burst.groundY or burst.y,burst.radius or 24,.5)
      end
    end
    fx.kb=fx.kb or setmetatable({},{__mode="k"})
    fx.dodges=fx.dodges or setmetatable({},{__mode="k"})
    for _,a in ipairs(w.actors) do
      if a.hp>0 and not a.withdrawn then
        local state=fx.kb[a]
        local slide=a.knockback
        if slide then
          if not state or state.slide~=slide then state={slide=slide,lastX=a.x,lastY=a.y,trail=0};fx.kb[a]=state end
          state.remaining=slide.remaining
          local moved=math.sqrt((a.x-state.lastX)^2+(a.y-state.lastY)^2)
          state.trail=state.trail+moved;state.lastX,state.lastY=a.x,a.y
          if state.trail>=4 then
            state.trail=state.trail-4
            dust(s,fx,a.x-slide.dx*a.r*.6,a.y-slide.dy*a.r*.4,1,{dir={-slide.dx,-slide.dy},spread=.9,speed={8,24},grow={1,2},life={.25,.4}})
            if slide.distance>=12 and not wet(s,a.x,a.y) then fx:addDecal("scuff",a.x,a.y,2,{life=10}) end
          end
        elseif state then
          -- A slide that stops early hit a wall, stone or another body.
          if (state.remaining or 0)>.012 and state.slide.distance>=6 then
            local sx,sy=state.slide.dx,state.slide.dy
            local cx,cy=a.x+sx*a.r,a.y+sy*a.r*.7
            dust(s,fx,cx,cy,6,{dir={-sx,-sy},spread=1.4,speed={20,60},grow={1,4},life={.35,.6},radius=6})
            fx:emit{x=cx,y=cy,z=6,n=6,speed={30,80},dir={-sx,-sy},spread=1.2,vz={40,90},gravity=360,life={.5,.9},ramp=P.ROCK,bounce=.3}
            fx:addRing{x=cx,y=cy-6,r0=2,r1=12,life=.2,ramp=P.NORMAL,add=true,breakup=.5}
            fx:addDecal("crack",cx,cy+1,6,{life=18})
            fx:addTrauma(.45,sx,sy,3)
          end
          fx.kb[a]=nil
        end
        if a.dodge and fx.dodges[a]~=a.dodge then
          fx.dodges[a]=a.dodge
          local ddx,ddy=a.dodge.dx or 0,a.dodge.dy or 0
          dust(s,fx,a.x-ddx*a.r*.5,a.y-ddy*a.r*.4,3,{dir={-ddx,-ddy},spread=1,speed={10,30},grow={1,3},life={.25,.45}})
        end
      end
    end
  end

  function F.attach(s)
    local fx=VFX.new(s.game and s.game.kantoVfxDisabled)
    s.vfx=fx
    if not fx.enabled then return fx end
    local w=s.world
    local afterStep=w.afterStep
    w.afterStep=function(dt)
      if afterStep then afterStep(dt) end
      if not (w.winner or s.cut or s.transfer) then flames.update(s,dt) end
    end
    local onHit=w.onDamageHit
    w.onDamageHit=function(target,attack,damage,recipe,armored)
      if onHit then onHit(target,attack,damage,recipe,armored) end
      hit(s,target,attack,damage,recipe,armored)
    end
    local ended=w.onProjectileEnded
    w.onProjectileEnded=function(owner,p,recipe,reason,victim,connected,obstacle)
      if ended then ended(owner,p,recipe,reason,victim,connected,obstacle) end
      waterMoves.ended(s,p)
      endProjectile(s,owner,p,recipe,reason,victim,connected,obstacle)
    end
    if s.surfaces then surfaceHooks(s,fx,s.surfaces) end
    fx.observe=function(dt) observe(s,fx,dt) end
    return fx
  end
  -- Combat-clock update (after hit lag): observe the world, then advance.
  function F.update(s,dt)
    local fx=s.vfx
    if not fx or not fx.enabled or dt<=0 then return end
    if s.flameFields and (s.world.winner or s.cut or s.transfer) then flames.update(s,dt,true) end
    fx.observe(dt)
    fx:update(dt)
  end
  return F
end
