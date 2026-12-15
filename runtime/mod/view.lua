local BallOpen=require("src.core.game3.battle.ball_open")
local GameViewport = require("src.render.GameViewport")
local Font = require("src.ui.game3.frlg_font")
local Chrome = require("src.ui.game3.chrome")
local StatGrowth = require("src.ui.game3.stat_growth")
local Pokemon = require("src.core.game3.pokemon")
local OwSprites = require("src.core.game3.ow_sprites")
local BattleUI = require("src.core.game3.battle.ui")
local g = love.graphics

return function(mod, lib, kernel, ground,items,cinematic,impact,transfer,aimIndicator,vines,electric,emitters,attackIndicator,spriteFitting,setupMoves,zoneMoves,trickMoves,finisherMoves,combatControls,complexMoves,mistyStats,statusTiming,battleFlow,shotMoves,groundZones,water,highlight,vermilion,finale,confusionView,towerGhost,safariView,safariPilot,flames)
  local waterMoves=water.Moves
  local electricMoves=electric.Moves
  local clips, images, quads = {}, {}, {}
  local white={1,1,1}
  local triColors={{1,.25,.1},{.35,.8,1},{1,.9,.15}}
  local function register(clip)
    clips[clip.id]=clip
  end
  for _,body in pairs(lib.bodies) do for _,clip in ipairs(body.clips) do register(clip) end end
  for _,clip in pairs(lib.effects) do register(clip) end

  local frostShader
  local function drawClip(clip,facing,age,x,y,loop,alpha,offsetScale,shiny,form,frost)
    if not clip then return end
    if clip.id=='body.050.00' or clip.id=='body.051.00' then facing=2 end
    local frame=kernel.poses.frameAt(clip,facing,age,lib.timebase.seconds_per_tick,loop)
    local layout=form and lib.unownLayouts and lib.unownLayouts[form]
    if layout and clip.native and clip.native.species_id==201 then
      local pose=frame.native_pose_id
      local rect={pose%layout.frameColumns*layout.frameWidth,math.floor(pose/layout.frameColumns)*layout.frameHeight,layout.frameWidth,layout.frameHeight}
      frame=setmetatable({rect=rect,origin={layout.anchorX,layout.anchorY}},{__index=frame})
      clip={image="assets/body/"..form..".png",id=clip.id}
    end
    local r=frame.rect
    local path=shiny and clip.image:gsub("/body/","/shiny/") or clip.image
    if not images[path] then
      images[path]=mod.assets:image(path)
      images[path]:setFilter("nearest","nearest")
    end
    local image=images[path]
    local key=clip.image..":"..table.concat(r,",")
    if not quads[key] then quads[key]=g.newQuad(r[1],r[2],r[3],r[4],image:getDimensions()) end
    g.setColor(1,1,1,alpha or 1)
    offsetScale=offsetScale or 1
    local px,py=math.floor(x+frame.offset[1]*offsetScale-frame.origin[1]),math.floor(y+frame.offset[2]*offsetScale-frame.origin[2])
    g.draw(image,quads[key],px,py)
    if frost and frost>0 then
      if not frostShader then
        frostShader=g.newShader([[
          extern vec2 atlasSize;
          extern vec2 anchor;
          vec2 grain(vec2 cell) {
            return fract(sin(vec2(dot(cell,vec2(47.1,17.3)),dot(cell,vec2(13.5,71.7))))*2317.31);
          }
          vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen) {
            vec4 sprite=Texel(tex,uv);
            vec2 p=(floor(uv*atlasSize)-anchor)/6.5;
            float first=9.0, second=9.0;
            for (int y=-1;y<=1;y++) for (int x=-1;x<=1;x++) {
              vec2 tile=vec2(x,y);
              vec2 d=tile+0.2+0.6*grain(floor(p)+tile)-fract(p);
              float dist=dot(d,d);
              second=min(second,max(first,dist));
              first=min(first,dist);
            }
            float crack=1.0-smoothstep(0.04,0.15,second-first);
            float light=dot(sprite.rgb,vec3(0.25,0.60,0.15));
            return vec4(mix(vec3(0.72,0.86,0.95),vec3(1.0),crack),
              sprite.a*color.a*(0.26+0.58*crack)*smoothstep(0.02,0.32,light));
          }
        ]])
      end
      local previous=g.getShader()
      frostShader:send("atlasSize",{image:getDimensions()})
      frostShader:send("anchor",{r[1]+frame.origin[1],r[2]+frame.origin[2]})
      g.setShader(frostShader);g.setColor(1,1,1,(alpha or 1)*frost)
      g.draw(image,quads[key],px,py)
      g.setShader(previous)
    end
    return frame,px,py,clip
  end

  -- Different native poses form one mound, all on the same pixel grid.
  -- The top stone chips off after the first physical hit.
  local stones={
    {x=-4,y=-9,pose=3},
    {x=4,y=-9,pose=12},
    {x=0,y=-14,pose=0,cap=true},
    {x=-5,y=-4,pose=8},
    {x=5,y=-4,pose=14},
    {x=0,y=-5,pose=6},
  }
  local function boulder(effect,x,y,height,hp)
    local clip=lib.effects[tostring(effect)]
    for _,stone in ipairs(stones) do
      if hp>1 or not stone.cap then
        drawClip(clip,0,(stone.pose+.5)*lib.timebase.seconds_per_tick,
          x+stone.x,y-height+stone.y,false)
      end
    end
  end

  -- Two roller shutters meet at the centre of the opening. Draw one tile at a
  -- time so characters passing the ends sort correctly in the top-down view.
  local function drawArenaGate(add,gate,closed)
    local length=math.floor(gate.h*.5*closed+.5)
    for offset=0,gate.h-1,16 do
      local row=offset
      add(gate.x,gate.y+row,function(x,y)
        for i=0,15 do
          local at=row+i
          local depth=math.min(at,gate.h-1-at)
          if depth<length then
            local py=y+i-3
            g.setColor(.14,.17,.23,1);g.rectangle('fill',x,py,gate.w,1)
            if depth%8==0 then g.setColor(.77,.81,.81,1)
            elseif depth%8==7 then g.setColor(.31,.37,.42,1)
            else g.setColor(.47,.55,.60,1) end
            g.rectangle('fill',x+1,py,gate.w-2,1)
            if depth%8==2 or depth%8==3 then
              g.setColor(.98,.77,.27,1);g.rectangle('fill',x+2,py,2,1)
            end
          end
        end
        -- The motors are mounted against the two existing wall ends.
        if row==0 or row+16==gate.h then
          local py=row==0 and y-5 or y+12
          g.setColor(.19,.22,.27,1);g.rectangle('fill',x-2,py,gate.w+4,5)
          g.setColor(.55,.61,.63,1);g.rectangle('fill',x-1,py+1,gate.w+2,2)
          g.setColor(1,.78,.26,1);g.rectangle('fill',x+2,py+1,2,1)
        end
      end,gate.y+row+8)
    end
  end

  local function drawBarrier(add,wall,age)
    local fade=math.min(1,(.56-age)/.32)
    local entry=add(wall.x,wall.y,function(x,y)
      x,y=math.floor(x+.5),math.floor(y+.5)
      g.setColor(.56,.57,.97,.38*fade)
      g.rectangle('fill',x,y,16,16)
      g.setColor(.81,.86,1,.8*fade)
      g.rectangle('line',x+.5,y+.5,15,15)
      -- A narrow diagonal glint sweeps across the square once.
      local band=math.floor(age*68)-3
      for row=1,14 do
        local col=band-row
        if col>=1 and col<=14 then
          g.setColor(.91,1,1,.85*fade)
          g.rectangle('fill',x+col,y+row,math.min(2,15-col),1)
        end
      end
    end,-math.huge)
    entry.kind='combat_ground'
  end

  -- Hand each sprite to FireRed so fighters can cross behind Red and the grass.
  local function actors(s,list)
    s.hud.bodyBoxes={}
    local w=s.world
    if s.staticNpc then
      for i=#list,1,-1 do
        if list[i].eventObject==s.staticNpc then table.remove(list,i);break end
      end
    end
    local ball=s.ball
    local throwAge=ball and s.age-ball.start
    local ballVisible=ball and (not s.page or ball.target)
    local trainerProgress=math.min(1,s.age/(s.ground.retreatDuration or .82))*(1-cinematic.returnProgress(s.cut))
    local function trainerPosition(body)
      if not body.path then return body.x,body.y end
      return ground.pathPosition(body.path,trainerProgress)
    end
    if s.safari then
      local red=w.actors[1]
      for i,native in ipairs(list) do
        if native.kind=="player" then
          local sprite={}
          for k,v in pairs(native) do sprite[k]=v end
          sprite.x=s.ground.ox+red.x-8
          sprite.y=s.ground.oy+red.y-8
          sprite.sortY=sprite.y
          sprite.facing=s.safari.facing or native.facing
          local pilot=s.safari.pilot
          local rate=pilot and pilot.dash and 24 or pilot and pilot.sneaking and 4 or 8
          sprite.walkPhase=red.moving and math.floor(s.age*rate)%2 or 0
          if pilot and pilot.knockedDown and sprite.graphicsId then
            local lean=math.min(1,(.75-pilot.knockedDown)/.13,pilot.knockedDown/.13)
            sprite.draw=function(body,cx,cy)
              local x,y=body.x-cx+8,body.y-cy+13
              g.push()
              g.translate(x,y)
              g.rotate((pilot.chargeX<0 and -1 or 1)*lean*math.pi*.47)
              g.translate(-x,-y)
              OwSprites.draw(body.graphicsId,body.x,body.y,cx,cy,body.facing,0,false)
              g.pop()
            end
          end
          if pilot and pilot.dash then sprite.y=sprite.y-3*math.sin(math.pi*pilot.dash.left/.20) end
          list[i]=sprite
          break
        end
      end
    end
    if s.wildIntro and s.wildIntro.phase=="fishing" then
      local ticks=math.floor(s.wildIntro.time*60)
      for i,native in ipairs(list) do
        if native.kind=="player" then
          local frame,done=OwSprites.fishingFrame(native.facing,"putaway",math.max(0,ticks-7))
          if not done then
            local sprite={}
            for k,v in pairs(native)do sprite[k]=v end
            local dx,dy=OwSprites.fishingOffset(OwSprites.fishingAbsFrame(native.facing,frame),native.facing)
            sprite.graphicsId=OwSprites.playerGraphicsId(s.game,{fishing=true})
            sprite.fishing,sprite.fishFrame=true,frame
            sprite.x,sprite.y=native.x+dx,native.y+dy
            list[i]=sprite
          end
          break
        end
      end
    end
    if s.ground.rival then
      local t=trainerProgress
      for i,native in ipairs(list) do
        local body=native.kind=="player" and s.ground.trainer
          or (native.eventObject==s.ground.rival.npc and s.ground.rival)
        if body then
          local sprite={}
          for k,v in pairs(native) do sprite[k]=v end
          local x,y,dx,dy=ground.pathPosition(body.path,t)
          sprite.x,sprite.y=s.ground.ox+x-8,s.ground.oy+y-8
          sprite.sortY=sprite.y
          local returning=s.cut and s.cut.phase=="toField"
          local other=body==s.ground.trainer and s.ground.rival or s.ground.trainer
          if t<1 and (not returning or t>0)then
            sprite.facing=ground.facing(returning and -dx or dx,returning and -dy or dy,native.facing)
            local step=math.floor((#body.path-1)*16*t/4)
            sprite.walkPhase=step%2;sprite.stepFlip=step%4>=2
          elseif returning then
            sprite.facing=ground.facing(other.startX-body.startX,other.startY-body.startY,native.facing)
          elseif body==s.ground.rival then
            sprite.facing=ground.facing(other.x-body.x,other.y-body.y,native.facing)
          end
          list[i]=sprite
        end
      end
    end
    local function add(x,y,paint,sortY)
      local wx,wy=s.ground.ox+x,s.ground.oy+y
      local entry={kind="fighter",i=#list+1,x=wx-8,y=wy-8,
        sortY=sortY and s.ground.oy+sortY-8,elevation=s.ground.elevation,
        draw=function(_,cx,cy)
          g.push("all")
          paint(wx-cx,wy-cy)
          g.pop()
        end}
      list[#list+1]=entry
      return entry
    end
    -- Leave practice attacks, status poses and effects behind during recall.
    if s.practice and s.returnPan then
      local a,p=w.actors[1],s.returnPan
      local runner=p.runner
      local clip=clips[string.format("body.%03d.%02d",a.species,runner.moving and 0 or 7)]
      add(runner.x,runner.y,function(x,y)
        drawClip(clip,runner.facing,p.age*2,x,y,true,runner.alpha,1,a.shiny,a.unownForm)
      end)
      return
    end
    for _,patch in ipairs(w.rosterSpikes or {}) do
      local floor=add(patch.x,patch.y,function(x,y)
        for i=0,2 do
          local px=x+(i-1)*4
          local py=y+(i==1 and -2 or 1)
          g.setColor(.20,.21,.26,.9)
          g.polygon('fill',px-2,py+2,px+1,py-4,px+2,py+2)
          g.setColor(.84,.85,.91,.95)
          g.rectangle('fill',px,py-1,1,2)
        end
      end,-math.huge)
      floor.kind='combat_ground'
    end
    if s.ground.barriers then
      for _,wall in ipairs(s.ground.barriers)do
        local age=wall.revealedAt and w.time-wall.revealedAt
        if age and age<.56 then drawBarrier(add,wall,age)end
      end
    end
    if s.ground.arenaGate then
      local closure=math.min(1,s.age/.45)*(1-cinematic.returnProgress(s.cut))*(1-(s.blackout or 0))
      drawArenaGate(add,s.ground.arenaGate,closure)
    end
    local player=s.preview or w.actors[s.unionSeat or 1]
    local fx=s.vfx and s.vfx.enabled and s.vfx
    if fx then
      -- Ground scars sit under every other combat floor layer.
      local decals=add(0,0,function(x,y)fx:drawFloor(x,y)end,-math.huge)
      decals.kind='combat_ground';decals.fixedPriority,decals.priority,decals.subpriority=true,2,math.huge
    end
    if s.surfaces then
      -- Puddles, ice, flames and shocks change the rules, so they draw even
      -- with the optional effects layer disabled.
      local surfaces=add(0,0,function(x,y)s.surfaces:draw(x,y)end,-math.huge)
      surfaces.kind='combat_ground';surfaces.fixedPriority,surfaces.priority,surfaces.subpriority=true,2,math.huge
    end
    if not s.cut then
      for _,actor in ipairs(w.actors)do if actor.hp>0 and not actor.withdrawn then
        local sub=actor.substitute
        if sub then
          add(sub.x,sub.y,function(x,y)
            local fade=math.min(1,sub.remaining/.3)
            g.setColor(.15,.13,.18,.4*fade);g.ellipse('fill',x,y,sub.hurtRadius,3)
            kernel.combat_feedback.tintAmount({.43,.82,.69},.65)
            drawClip(clips[string.format('body.%03d.07',sub.species)],sub.facing,0,x,y,false,.85*fade,nil,actor.shiny,actor.unownForm)
          end)
        end
        if actor.statuses.barrier then
          add(actor.x,actor.y,function(x,y)
            g.setColor(.55,.9,1,.72)
            for layer=1,(actor.statuses.barrier.layers or 2) do
              g.ellipse('line',x+actor.hurtX,y+actor.hurtY,actor.hurtRadius+2*layer,actor.hurtRadius+3*layer)
            end
          end,actor.y+.2)
        end
        local cast=actor.attack
        if cast and cast.seam and not cast.released then
          local f=cast.seam
          local floor=add(f.x,f.y,function(x,y)finale.drawSeam(f,x,y,cast.age/cast.release)end,-math.huge)
          floor.kind='combat_ground';floor.fixedPriority,floor.priority,floor.subpriority=true,2,math.huge
        end
        for i,p in ipairs(trickMoves.copies(w,actor))do
          add(p.x,p.y,function(x,y)
            local size=mistyStats.visualScale(actor)
            local wet=ground.inWater(s.ground,p.x,p.y)
            g.push('all')
            if wet then
              water.clip(x,y)
              y=y+water.dip(lib.bodies[tostring(p.species)],size,1,w.time,p.species,p.facing)
            end
            g.translate(x,y);g.scale(size,size);g.translate(-x,-y)
            drawClip(clips[string.format('body.%03d.%02d',p.species,p.moving and 0 or 7)],p.facing,p.age,x,y,true,.47-i*.04,0,actor.shiny,actor.unownForm)
            g.pop()
          end,p.y-.1)
        end
      end end
      for _,p in ipairs(w.qSporePatches or {})do
        local floor=add(p.x,p.y,function(x,y)statusTiming.drawPatch(p,x,y)end,-math.huge)
        floor.kind='combat_ground';floor.fixedPriority,floor.priority,floor.subpriority=true,2,math.huge
        if p.effect then add(p.x,p.y,function(x,y)drawClip(lib.effects[tostring(p.effect)],p.facing,p.age,x,y,true,.5)end)end
      end
      for _,f in ipairs(w.futureStrikes or {})do
        local floor=add(f.x,f.y-f.emitterY,function(x,y)complexMoves.drawFuture(f,x,y)end,-math.huge)
        floor.kind='combat_ground';floor.fixedPriority,floor.priority,floor.subpriority=true,2,math.huge
      end
      for _,actor in ipairs(w.actors)do if actor.hp>0 and not actor.withdrawn then
        local root=actor.statuses.root
        if root and root.vinesStarted and w.time-root.vinesStarted<root.vineSeconds then
          local clip=lib.effects["187"] -- Frenzy Plant's erupting roots
          local facing=actor.facing
          local age=(w.time-root.vinesStarted)/root.vineSeconds
            *clip.directions[facing+1].duration_ticks*lib.timebase.seconds_per_tick
          add(actor.x,actor.y,function(x,y)
            g.push("all");g.translate(x,y);g.scale(.5,.5)
            drawClip(clip,facing,age,0,0,false,1,0)
            g.pop()
          end,actor.y+1)
        end
        add(actor.x,actor.y,function(x,y)complexMoves.drawActor(w,actor,x,y);statusTiming.drawActor(w,actor,x,y);shotMoves.drawActor(w,actor,x,y,emitters.offset)end,actor.y+1)
      end end
      for _,f in ipairs(w.finishers or {})do
        if not (fx and flames.isRing(f)) then
          add(f.x,f.y-f.emitterY,function(x,y)finisherMoves.draw(w,f,x,y)end)
        end
      end
      for _,coin in ipairs(w.coins or {}) do
        add(coin.x,coin.y,function(x,y)
          local bounce=math.max(0,1-coin.age/.35)*math.abs(math.sin(coin.age*18))*7
          vermilion.drawCoin(x,y-3-bounce,coin.age)
        end)
      end
      for _,f in ipairs(w.fissures or {}) do
        local floor=add(f.x,f.y,function(x,y)finale.drawSeam(f,x,y)end,-math.huge)
        floor.kind='combat_ground';floor.fixedPriority,floor.priority,floor.subpriority=true,2,math.huge
      end
      for _,zone in ipairs(w.combatZones or {})do
        if not (fx and flames.isRing(zone)) then
          local floor=add(zone.x,zone.y-zone.emitterY,function(x,y)zoneMoves.draw(w,zone,x,y)end,-math.huge)
          floor.kind='combat_ground';floor.fixedPriority,floor.priority,floor.subpriority=true,2,math.huge
        end
      end
      for _,patch in pairs(w.mudPatches or {})do
        local floor=add(patch.x,patch.y,function(x,y)setupMoves.drawMud(patch,x,y)end,-math.huge)
        floor.kind='combat_ground';floor.fixedPriority,floor.priority,floor.subpriority=true,2,math.huge
      end
    end
    if not s.safari and aimIndicator.visible(s,player) then
      local marker=add(player.x,player.y,function(x,y)
        aimIndicator.draw(s,player,lib.bodies[tostring(player.species)],x,y,kernel.sim)
      end)
      -- First in the engine's below-canopy actor layer, independent of Y/depth:
      -- ground is already drawn; every sprite and move effect paints over it.
      marker.kind="aim_indicator"
      marker.fixedPriority,marker.priority,marker.subpriority=true,2,math.huge
    end
    if attackIndicator.visible(s) then
      local originX,originY=player.x,player.y
      for _,entry in ipairs(w.attackIndicators or {}) do
        if entry.owner==w.actors[s.unionSeat or 1] then
          local marker=add(originX,originY,function(x,y)
            local ramp=fx and electricMoves.ramp(entry.cast.key)
            attackIndicator.draw(w,entry,x-originX,y-originY,ramp and ramp[2])
          end)
          marker.kind="attack_indicator"
          marker.fixedPriority,marker.priority,marker.subpriority=true,2,1e9
        end
      end
    end
    local showEffects=not s.cut or s.cut.phase=="faint"
    if showEffects then
      for _,burst in ipairs(w.bursts) do
        if not fx and burst.key and kernel.sim.config(lib.moves[burst.key]).phase_kind=="earth" then
          add(burst.x,burst.groundY,function(x,y)
            local progress=math.min(1,burst.age/burst.duration)
            g.setColor(.66,.47,.29,.65*(1-progress))
            g.circle("line",x,y,burst.radius*(.35+.65*progress))
          end)
        end
      end
      for _,trail in ipairs(w.trails) do
        add(trail.x,trail.y,function(x,y)
          local size=trail.mistyScale or 1
          local wet=ground.inWater(s.ground,trail.x,trail.y)
          g.push('all')
          if wet then
            water.clip(x,y)
            y=y+water.dip(lib.bodies[tostring(trail.species)],size,1,w.time-trail.age,trail.species,trail.facing)
          end
          g.translate(x,y);g.scale(size,size);g.translate(-x,-y)
          drawClip(clips[trail.clip or string.format("body.%03d.00",trail.species)],trail.facing,trail.poseAge,x,y,true,.30*math.max(0,1-trail.age/w.rules.dodge.trail_lifetime),nil,trail.shiny,trail.unownForm)
          g.pop()
        end)
      end
    end
    if showEffects then
      for _,v in ipairs(w.vines or {}) do
        if v.actor.hp>0 and not v.actor.withdrawn then
          add(v.x,v.y,function(x,y) vines.draw(v,x,y) end,v.actor.y-.1)
        end
      end
    end
    if battleFlow and s.tFlow and showEffects then
      for _,a in ipairs(w.actors)do
        local c=a.attack;local r=c and kernel.sim.config(lib.moves[c.key]).revision
        if c and not c.released and(r=='flow_mean'or r=='flow_trick')then add(a.x,a.y,function(x,y)battleFlow.drawMarker(s,'lane',{actor=a,cast=c},x,y)end,a.y-.01)end
      end
      for _,v in ipairs(s.tFlow.vortices)do
        add(v.x,v.y,function(x,y)
          drawClip(lib.effects[tostring(kernel.sim.config(v.recipe).area_effect)],v.cast.facing,v.age,x,y,true,1,0)
          battleFlow.drawMarker(s,'vortex',v,x,y)
        end,v.y+.01)
      end
      for _,p in pairs(s.tFlow.reticles)do add(p.x,p.y,function(x,y)battleFlow.drawMarker(s,'reticle',p,x,y)end,-w.h)end
      for _,p in ipairs(s.tFlow.tricks)do
        for _,a in ipairs({p.owner,p.target})do add(a.x,a.y,function(x,y)battleFlow.drawMarker(s,'trick',p,x,y)end,a.y-.01)end
      end
      for _,a in ipairs(w.actors)do
        local kind=a.statuses.t_mean and 'mean'or a.statuses.t_follow and 'follow'
        if kind then add(a.x,a.y,function(x,y)battleFlow.drawMarker(s,kind,a,x,y)end,a.y+.01)end
        if a.statuses.t_help then add(a.x,a.y,function(x,y)g.setColor(1,.85,.38,.65);g.ellipse('line',x,y,10,4)end,a.y-.01)end
      end
    end
    if groundZones and showEffects then
      for _,f in ipairs(w.sGroundFields or {})do
        add(f.x,f.y,function(x,y)
          groundZones.draw(w,f,x,y)
          if fx and f.kind=="water" then waterMoves.pool(w,f,x,y) end
          if f.kind=='gas'or f.kind=='smog'then
            local id=kernel.sim.config(f.recipe).area_effect
            drawClip(lib.effects[tostring(id)],f.facing,f.age,x,y,true,math.min(1,(f.duration-f.age)/.5),0)
          end
        end,f.y-.1)
      end
      for _,f in ipairs(w.sGroundFX or {})do
        local target=f.target;local px,py=target and target.x or f.x,target and target.y or f.y
        if (not target or not target.withdrawn) and not(fx and f.kind=='quake') then add(px,py,function(x,y)groundZones.draw(w,f,x,y)end,py+.01)end
      end
      for _,a in ipairs(w.actors)do
        local c=a.attack
        if c and c.sMagnitude and not c.released then
          local _,radius=groundZones.magnitude(c.sChargeFraction)
          add(a.x,a.y,function(x,y)
            g.setColor(.85,.73,.43,.55);g.circle('line',x,y,radius)
            g.setColor(1,.89,.6,.65);g.ellipse('line',x,y,5+3*math.sin(c.age*32),2)
          end,a.y-.01)
        end
      end
    end
    local function mistAge(f)
      local clip=lib.effects[tostring(f.effect)];if not clip then return 0 end
      local track=clip.directions[f.facing+1]
      local holdEnd=(f.duration or 6.5)-.5
      local hold=clip.hold_ticks and clip.hold_ticks[f.facing+1]
      if hold then
        local tick
        if f.age<.5 then tick=hold.start*f.age/.5
        elseif f.age<holdEnd then tick=hold.ages[math.floor((f.age-.5)/.14)%#hold.ages+1]
        else tick=hold["end"]+(track.duration_ticks-hold["end"])*math.min(1,(f.age-holdEnd)/.5)end
        return tick*lib.timebase.seconds_per_tick
      end
      local peak,area=1,0
      for i,frame in ipairs(track.frames)do local n=frame.rect[3]*frame.rect[4];if n>area then peak,area=i,n end end
      local first,last=math.max(1,peak-1),math.min(#track.frames,peak+1)
      local begin,finish=0,0
      for i,frame in ipairs(track.frames)do if i<first then begin=begin+frame.duration_ticks end;if i<=last then finish=finish+frame.duration_ticks end end
      local tick
      if f.age<.5 then tick=begin*f.age/.5
      elseif f.age<holdEnd then tick=begin+((f.age-.5)/lib.timebase.seconds_per_tick)%math.max(1,finish-begin)
      else tick=finish+(track.duration_ticks-finish)*math.min(1,(f.age-holdEnd)/.5) end
      return tick*lib.timebase.seconds_per_tick
    end
    for _,f in ipairs(w.mistClouds or {})do
      add(f.x,f.y-8,function(x,y)drawClip(lib.effects[tostring(f.effect)],f.facing,mistAge(f),x,y,false,1,0)end,-w.h)
    end
    for _,actor in ipairs(w.actors) do
      local actor=actor.id==s.unionSeat and player or actor
      local drawX,drawY,leap,buried,fishingWet=cinematic.fishingPose(s,actor)
      add(drawX,drawY,function(x,y)
        if actor==(ball and ball.actor or w.actors[2])and ballVisible and throwAge>=.36 and not ball.broken then return end
        if actor.withdrawn or actor.teleport or s.safari and actor.id==1 then return end
        local moving=s.transfer and s.transfer.actor==actor and s.transfer
        local material=moving and transfer.pose(moving)
        local alpha=s.cut and actor==(s.cut.actor or w.actors[2])and cinematic.enemyAlpha(s.cut)or 1
        if actor.id==1 then alpha=1-cinematic.returnProgress(s.cut) end
        if actor.id==2 and s.ghostOpacity then
          towerGhost.draw(s,x,y)
          alpha=alpha*(1-s.ghostOpacity)
          if alpha<=0 then return end
        end
        if s.safari and s.safari.pilot and s.safari.pilot.escaped and actor.id==2 then return end
        if material then alpha=material.alpha end
        local body=lib.bodies[tostring(actor.species)]
        local height=body.idle_height
        local wet=fishingWet or water.amount(s.ground,actor,ground)
        -- Airborne tosses clear the surface. The ground footprint/hurtbox stays
        -- fixed; only the displayed sprite dips below this waterline.
        if actor.toss then wet=0 end
        local waterline=y+water.surface(body,not material and mistyStats.visualScale(actor)or 1,wet,actor.facing)
        if material then
          local width=lib.bodies[tostring(actor.species)].idle_width
          transfer.drawFlash(material,x,y-height*.5,math.max(8,math.sqrt(width*height)*.5))
        end
        if alpha<=0 then return end
        if fx then
          s.vfx.shadow(x,y,body.idle_width,not material and mistyStats.visualScale(actor)or 1,.32*alpha*(1-wet))
        else
          g.setColor(.10,.15,.08,.32*alpha*(1-wet))
          g.ellipse("fill",x,y,6,2)
        end
        y=y+water.dip(body,not material and mistyStats.visualScale(actor)or 1,wet,w.time,actor.species,actor.facing)
        y=y+buried*(height+4)-leap
        if not material then y=y-water.Ledges.lift(actor)end
        if actor.toss then y=y-14*math.sin(math.pi*actor.toss.age/actor.toss.duration)end
        local phase=kernel.behaviors.phaseAmount(actor)
        if phase>0 then
          g.push()
          g.translate(x-actor.x,y-actor.y)
          kernel.combat_feedback.phaseMarker(actor,phase,w.time)
          g.pop()
          if phase>=1 then return end
        end
        local pose,clashFlash=impact.clashPose(s,actor)
        local clip,age,loop,dir=kernel.poses.select(pose,lib,clips)
        if s.safari and s.safari.pilot and actor.id==2 then
          local p=s.safari.pilot
          if p.phase=="pawing" then
            local swipe=clips[string.format("body.%03d.01",actor.species)]
            if swipe then clip,age,loop=swipe,(.85-p.remaining),false end
          end
        end
        if fishingWet then age=s.wildIntro.time end
        local wake=body.wake_clip and clips[body.wake_clip]
        if wake and actor.wokeAt and actor.hp>0 and actor.sleep==0 and actor.hurt==0 and not actor.statuses.stun
            and not pose.attack and not actor.dodge and not actor.moving then
          local elapsed=s.age-actor.wokeAt
          if elapsed<wake.directions[actor.facing+1].duration_ticks*lib.timebase.seconds_per_tick then
            clip,age,loop,dir=wake,elapsed,false,actor.facing
          end
        end
        local dodging=kernel.sim.dodgeInvulnerable(w,actor) and math.floor(actor.dodge.age/.045)%2==0
        local tint,dx,dy=impact.pose(actor,s.age)
        if actor.statuses.withdraw then
          local hit=actor.statuses.withdraw.lastHit
          if hit and w.time-hit<.12 then g.setColor(.85,.97,1,1) else g.setColor(.45,.85,1,.65) end
          g.setLineWidth(1)
          g.ellipse('line',x,y-height*.45,math.max(8,height*.5),math.max(6,height*.42))
        end
        if math.max(actor.hydroCharge or 0,actor.solarCharge or 0)>=1-1e-7 and math.floor(w.time*5)%2==0 then tint=math.max(tint,.75) end
        local drawCharge
        local charging=actor.chargingHydro or (actor.attack and actor.attack.megaCharge and not actor.attack.released and actor.attack)
        if charging then
          local r=lib.moves[charging.key]
          local solar=kernel.sim.config(r).revision=='solar'
          local charge=charging.megaCharge or (solar and actor.solarCharge or actor.hydroCharge) or 0
          local anchor=emitters.anchors[r.body_clip]
          local cx,cy=x,y-height*.5
          if charging.megaCharge then
            local kick=kernel.sim.config(r).revision=='mega_kick'
            cx=x+charging.dx*height*.28
            cy=y-height*(kick and .2 or .5)+charging.dy*height*.18
          elseif not solar then
            cx=x+(anchor and anchor[actor.facing+1][1] or actor.emitterX)
            cy=y+(anchor and anchor[actor.facing+1][2] or actor.emitterY)
          end
          local time=charging.age
          local qx,qy=kernel.poses.chargeShake(actor)
          dx,dy=dx+qx,dy+qy
          cx,cy=cx+qx,cy+qy
          drawCharge=function()
          for i=1,8 do
            local angle=i*math.pi/4+time*3
            local radius=3+12*(1-(time*1.4+i/8)%1)
            local px,py=math.floor(cx+math.cos(angle)*radius),math.floor(cy+math.sin(angle)*radius)
            if charging.megaCharge then g.setColor(1,.75,.35,.9)
            elseif solar then g.setColor(.8,1,.35,.85)
            else g.setColor(.35,.8,1,.9)end
            g.rectangle('fill',px,py,1,1)
            if not solar then g.setColor(.85,1,1,.8);g.rectangle('fill',px+1,py-1,1,1)end
          end
          -- A compact, pixel-aligned core makes even an idle native pose read
          -- as charging; the original sprite and all collision coordinates stay intact.
          if kernel.sim.config(r).revision=='mega_punch' then return end
          local size=1+math.floor(charge*3)
          if charging.megaCharge then g.setColor(1,.86,.5,.35+.4*charge)
          elseif solar then g.setColor(1,1,.55,.25+.25*charge)
          else g.setColor(.65,.95,1,.3+.3*charge)end
          g.rectangle('fill',math.floor(cx)-size,math.floor(cy)-size,size*2+1,size*2+1)
          end
        end
        local shakeX,shakeY=kernel.poses.channelShake(actor,lib)
        dx,dy=dx+shakeX,dy+shakeY
        if actor.splashHop then dy=dy-4*math.sin(math.pi*actor.splashHop.age/actor.splashHop.duration)end
        g.push('all')
        if wet>0 then water.clip(x,waterline)end
        if phase>0 then
          if actor.attack.phaseKind=="sky" then
            g.translate(0,-math.floor(24*phase+.5))
          else
            g.translate(x,y)
            g.scale(1,1-phase)
            g.translate(-x,-y)
          end
        end
        if material then
          tint,dx,dy=material.tint,0,0
          g.translate(x,y-height*.5)
          g.scale(material.scale,material.scale)
          g.translate(-x,-y+height*.5)
        end
        local size=not material and mistyStats.visualScale(actor)or 1
        if size~=1 then g.translate(x,y);g.scale(size,size);g.translate(-x,-y)end
        local roleColor=not material and mistyStats.roleTint(actor)
        if roleColor then tint=math.max(tint,.22+.07*math.sin(w.time*5))end
        if not material and clashFlash>tint then tint,roleColor=clashFlash,white end
        local previousShader
        if tint>0 then
          previousShader=g.getShader()
          kernel.combat_feedback.tintAmount(material and transfer.ink or roleColor or white,tint)
        end
        local offsetScale=kernel.poses.bodyOffsetScale(pose,lib,clip,dir or actor.facing)
        local fitX,fitY=0,0
        if not material then fitX,fitY=spriteFitting.offset(w,pose,clip,dir or actor.facing,age)end
        local fade=actor.tTrickFade;local fraction=fade and math.max(0,math.min(1,fade.remaining/.18))or 0
        if fade then drawClip(clip,dir or actor.facing,age,x+fade.x-actor.x,y+fade.y-actor.y,loop,alpha*fraction,offsetScale,actor.shiny,actor.unownForm)end
        local frame,px,py,drawnClip=drawClip(clip,dir or actor.facing,age,x+dx+fitX,y+dy+fitY,loop,(dodging and .35 or 1)*alpha*(1-phase)*(1-fraction),offsetScale,actor.shiny,actor.unownForm,actor.icePlate and not material and (1-tint))
        s.hud:body(drawnClip,frame,px,py)
        if tint>0 then g.setShader(previousShader) end
        g.pop()
        if wet>0 and phase<1 then water.wave(x,waterline,body.idle_width,w.time,alpha*wet*(1-phase))end
        if drawCharge and not material then drawCharge() end
        -- A ring of opening leaves rises from the feet on revival.
        local revive=actor.statuses.perennial
        if revive and not material then
          local age=2-revive.remaining
          if age<.85 then
            local t=age/.85
            for i=1,8 do
              local angle=i*math.pi/4+.45*t
              local radius=(5+body.idle_width*.24)*math.sin(t*math.pi*.7)
              local lx=math.floor(x+math.cos(angle)*radius)
              local ly=math.floor(y-2+math.sin(angle)*radius*.4-height*.65*t)
              g.setColor(.32,.84,.46,(1-t)*alpha)
              g.rectangle("fill",lx-1,ly,3,2)
              g.setColor(.88,1,.59,(1-t)*alpha)
              g.rectangle("fill",lx+1,ly-1,2,1)
            end
          end
        end
        if s.shinyEntries then s.shinyAppearance.draw(s,actor,x,y-height*.5,body.idle_width,height,alpha)end
        if actor.statuses.freeze and not material then
          -- Small native-pixel ice facets stay with the frozen fighter.
          for i=-1,1 do
            local sx,sy=math.floor(x+i*5),math.floor(y-3-math.abs(i)*2)
            g.setColor(.35,.75,1,.8)
            g.polygon('fill',sx-3,sy,sx,sy-8,sx+3,sy,sx,sy+2)
            g.setColor(.85,.98,1,1);g.rectangle('fill',sx,sy-6,1,5)
          end
        end
        if not material and not s.cut then
          local cue=kernel.combat_feedback.cue(actor,w.time)
          kernel.combat_feedback.mark(cue,x-12,y-height-4,w.time)
        end
        if not material and not s.cut and not s.transfer then
          if actor.statuses.sharpen then
            local edge=x+body.idle_width*.32
            local sy=y-height*(.4+.22*math.sin(w.time*6))
            g.setColor(1,1,.93,.9);g.line(edge-2,sy,edge+2,sy);g.line(edge,sy-2,edge,sy+2)
          end
          for _,caster in ipairs(w.actors) do
            local mark=caster.statuses.missile_lock
            if mark and mark.foe==actor and mark.battler==actor.battler then
              g.setColor(.45,.93,1,.85)
              local radius=9+2*math.cos(w.time*5)
              g.ellipse('line',x,y-1,radius,radius*.45)
              break
            end
          end
        end
        if actor.id==s.unionSeat then
          local top=y-lib.bodies[tostring(actor.species)].idle_height-6
          g.setColor(.24,.15,.08,1)
          g.polygon("fill",x-5,top-4,x+5,top-4,x,top+2)
          g.setColor(1,.86,.24,1)
          g.polygon("fill",x-3,top-3,x+3,top-3,x,top+1)
        end
        if not fishingWet and not s.cut and not s.transfer and player.lockTarget==actor.id then
          g.setColor(1,.88,.42,.95)
          g.line(x-9,y-4,x-9,y,x-6,y)
          g.line(x+9,y-4,x+9,y,x+6,y)
        end
      end)
    end
    if s.transfer then
      local moving=s.transfer
      local actor=moving.actor
      local tx,ty=trainerPosition(moving.trainer)
      local height=lib.bodies[tostring(actor.species)].idle_height
      add(actor.x,actor.y,function(x,y)
        transfer.drawBeam(moving,x+tx-actor.x,y+ty-actor.y-13,x,y-height*.5)
      end,math.max(actor.y,ty)+1)
    end
    if s.safari and s.safari.pilot and not ball and not s.returnPan then safariView.actors(s,add,lib) end
    if s.safari and s.safari.toss then
      local toss=s.safari.toss
      local red,b=w.actors[1],w.actors[2]
      local t=math.min(1,(s.age-toss.start)/.36)
      add(red.x+(b.x-red.x)*t,red.y+(b.y-red.y)*t-9-15*math.sin(t*math.pi),function(x,y)
        if toss.bait then g.setColor(.65,.39,.19) else g.setColor(.5,.52,.54) end
        g.rectangle("fill",math.floor(x)-2,math.floor(y)-2,4,3)
      end,math.max(red.y,b.y)+1)
    end
    if ballVisible then
      local red,b=s.safari and w.actors[1] or s.ground.trainer,ball.actor or w.actors[2]
      local t=math.min(1,throwAge/.36)
      local bx=red.x+(b.x-red.x)*t
      local by=red.y-12+(b.y-red.y+9)*t-16*math.sin(t*math.pi)
      add(bx,by,function(x,y)
        local img,quad=BattleUI.ballQuad(BallOpen.ballIdForItem(ball.itemId),ball.frame or 0)
        if img then
          g.setColor(1,1,1,1)
          g.draw(img,quad,x,y,ball.angle or 0,.7,.7,8,8)
        end
      end)
    end
    for _,actor in ipairs(w.actors) do
      local cue=actor.heldItemCue
      if cue and cue.untilTime>w.time and not actor.withdrawn then
        add(actor.x,actor.y-w.library.bodies[tostring(actor.species)].idle_height-13,function(x,y)
          require("src.ui.game3.bag_chrome").drawItemIcon(cue.id,math.floor(x-6),math.floor(y-6),.5)
        end)
      end
    end
    for _,number in ipairs(s.healthNumbers) do
      if not number.actor.withdrawn then
        add(number.x,number.y-18*number.age,function(x,y)
          impact.drawPopup(number.text,x,y,number.age,number.healing,number.effectiveness)
        end,w.h+1)
      end
    end
    if fx then
      -- Lights, sparks and debris draw last in the below-canopy layer
      -- (subpriority -1), including through knockout camera pans.
      local over=add(0,0,function(x,y)fx:drawOver(x,y)end)
      over.kind='combat_vfx';over.fixedPriority,over.priority,over.subpriority=true,2,-1
    end
    if not showEffects then return end
    for _,a in ipairs(w.actors)do
      if a.attack and not a.attack.released and kernel.sim.config(lib.moves[a.attack.key]).ice_charge then
        local cast=a.attack
        add(a.x+a.emitterX,a.y+a.emitterY,function(x,y)
          local q=math.min(1,cast.age/math.max(.01,cast.release))
          for i=1,10 do
            local theta=i*math.pi/5+cast.age*2
            local radius=18*(1-q)+4+(i%2)*3
            local px,py=math.floor(x+math.cos(theta)*radius),math.floor(y+math.sin(theta)*radius)
            local size=2+math.floor(q*2)
            g.setColor(.35,.8,1,1)
            g.polygon('fill',px,py-size*2,px+size,py,px,py+size*2,px-size,py)
            g.setColor(.9,1,1,1);g.rectangle('fill',px,py-1,1,2)
          end
        end,a.y+1)
      end
      if a.attack and not a.attack.released and kernel.sim.config(lib.moves[a.attack.key]).revision=='cannon' then
        add(a.x,a.y,function(x,y)finisherMoves.charge(a,x,y)end,a.y+.1)
      end
    end
    for _,f in ipairs(w.mistyStatFX or {})do
      local floor=add(f.x,f.y,function(x,y)mistyStats.drawFX(w,f,x,y)end,-math.huge)
      floor.kind='combat_ground';floor.fixedPriority,floor.priority,floor.subpriority=true,2,math.huge
    end
    for _,actor in ipairs(w.actors)do
      if actor.hp>0 and not actor.withdrawn and actor.statuses.reflect then
        add(actor.x+actor.hurtX,actor.y+actor.hurtY,function(x,y)mistyStats.drawReflect(actor,x,y)end,actor.y+1)
      end
    end
    if w.oContactMoves then
      for _,actor in ipairs(w.actors)do
        local c=actor.attack
        if c and actor.hp>0 and not actor.withdrawn then
          local r=w.library.moves[c.key]
          add(actor.x,actor.y,function(x,y)w.oContactMoves.drawCast(w,actor,c,r,x,y,drawClip)end,actor.y+2)
        end
      end
      for _,e in ipairs(w.oContactFX or{})do
        if e.owner.hp>0 and not e.owner.withdrawn and w.actors[e.owner.id]==e.owner then
          add(e.x,e.y,function(x,y)w.oContactMoves.drawGlint(e,x,y)end)
        end
      end
    end
    for _,f in ipairs(w.pShotFX or {})do
      add(f.x,f.y,function(x,y)
        if fx and f.kind=="water" then waterMoves.pulse(f,x,y)
        else shotMoves.drawFX(w,f,x,y,drawClip,lib.effects[tostring(f.effect)],lib.timebase.seconds_per_tick) end
      end)
    end
    for _,f in ipairs(w.trickFX or {})do add(f.x,f.y,function(x,y)trickMoves.drawFX(f,x,y)end)end
    if w.weather then
      local left,top,width,height=0,0,w.w,w.h
      local camera=s.lastCamera
      if s.ground.region and camera then
        left,top=camera.x-s.ground.ox,camera.y-s.ground.oy
        width,height=camera.width,camera.height
      end
      add(left,top,function(x,y)
        if w.weather.name=='sun' then
          g.setColor(1,.84,.45,.055)
          g.rectangle('fill',x,y,width,height)
        elseif w.weather.name=='hail' then
          g.setColor(.85,.94,1,.72)
          for i=1,65 do
            local px=(i*73-w.time*48-left)%width
            local py=(i*43+w.time*95-top)%height
            g.rectangle('fill',math.floor(x+px),math.floor(y+py),2,2)
          end
        elseif w.weather.name=='rain' then
          trickMoves.rain(w,x,y,left,top,width,height)
        end
      end,w.h+.1)
    end
    for _,actor in ipairs(w.actors)do
      if actor.hp>0 and not actor.withdrawn and actor.statuses.light_screen then
        add(actor.x+actor.hurtX,actor.y+actor.hurtY,function(x,y)zoneMoves.drawScreen(actor,x,y)end,actor.y+1)
      end
    end
    for _,link in ipairs(w.bindLinks or(w.bindLink and {w.bindLink}or{}))do
      add(link.owner.x,link.owner.y+link.owner.hurtY,function(x,y)setupMoves.drawLink(w,link,x,y)end,w.h)
    end
    for _,fx in ipairs(w.setupFX or {})do
      local x,y=fx.x,fx.y
      if fx.target then x,y=fx.target.x+fx.target.hurtX,fx.target.y+fx.target.hurtY end
      add(x,y,function(px,py)setupMoves.drawFX(fx,px,py)end)
    end
    for _,fx in ipairs(w.earlyFX or {})do
      local x,y=fx.x,fx.y
      if fx.kind=='chop' then x,y=fx.target.x+fx.target.hurtX,fx.target.y+fx.target.hurtY end
      add(x,y,function(px,py)
        local t=fx.age/fx.duration
        if fx.kind=='psychic' then
          g.setColor(.9,.5,1,(1-t)*.8);g.setLineWidth(2)
          g.arc('line','open',px,py,math.max(2,fx.range*t),fx.angle-.45,fx.angle+.45)
          g.setColor(1,.85,1,(1-t)*.9);g.setLineWidth(1)
          g.arc('line','open',px,py,math.max(2,fx.range*t*.65),fx.angle-.35,fx.angle+.35)
        elseif fx.kind=='chop' then
          g.setColor(1,1,.8,1-t);g.setLineWidth(2)
          g.line(px-5,py+6,px+5,py-6)
        elseif fx.kind=='seed' then
          local dx,dy=fx.target.x+fx.target.hurtX-fx.x,fx.target.y+fx.target.hurtY-fx.y
          g.setColor(.45,1,.4,1-t*.5)
          g.rectangle('fill',math.floor(px+dx*t),math.floor(py+dy*t-math.sin(t*math.pi)*5),2,2)
        end
      end)
    end
    for _,f in ipairs(w.mistClouds or {})do
      add(f.x,f.y-8,function(x,y)drawClip(lib.effects[tostring(f.effect)],f.facing,mistAge(f),x,y,false,.5,0)end,w.h)
    end
    for _,link in pairs(w.links or {})do
      local a=link.owner;local x,y=a.x+a.emitterX,a.y+a.emitterY
      local tx,ty=x+link.dx*link.length,y+link.dy*link.length
      if link.target then tx,ty=link.target.x+link.target.hurtX,link.target.y+link.target.hurtY end
      if link.kind~='drain' or link.target then
        add(x,y,function(px,py)
          local dx,dy=tx-x,ty-y
          if link.kind=='aurora' and link.sector and math.abs(link.delta or 0)>1e-6 then
            for i=2,#link.sector do
              local previous,current=link.sector[i-1],link.sector[i]
              g.setColor(.28,.88,1,(previous.alpha+current.alpha)*.5)
              g.polygon('fill',px,py,px+previous.x,py+previous.y,px+current.x,py+current.y)
            end
          end
          if link.kind=='drain' then g.setColor(.25,1,.35,.45);g.setLineWidth(4)
          else g.setColor(.3,.95,1,.65);g.setLineWidth(5)end
          g.line(px,py,px+dx,py+dy);g.setLineWidth(1);g.setColor(.8,1,.9,.9);g.line(px,py,px+dx,py+dy)
          if link.kind=='drain' then
            for i=0,3 do local t=(w.time*1.5+i/4)%1;g.circle('fill',px+dx*(1-t),py+dy*(1-t),1.5)end
          end
        end)
      end
    end
    for _,mark in ipairs(w.groundMarks) do
      local tune=kernel.sim.config(mark.recipe)
      local left=math.max(0,(mark.landsAt-w.time)/tune.warning_seconds)
      add(mark.x,mark.y,function(x,y)
        g.setColor(.20,.13,.07,.35)
        g.ellipse("fill",x,y,tune.radius,6)
        if mark.owner.id~=1 then
          g.setColor(1,.78,.29,.9)
          g.circle("line",x,y,tune.radius)
        end
        boulder(tune.stone_fx,x,y,26*left,2)
      end)
    end
    for _,rock in ipairs(w.solidBodies) do
      if rock.breakable then
        add(rock.x,rock.y,function(x,y)
          g.setColor(.14,.10,.06,.55)
          g.ellipse("fill",x,y,rock.r,4)
          boulder(rock.sprite,x,y,0,rock.hp)
        end)
      end
    end
    for _,field in ipairs(w.electric or {}) do
      local draw=fx and electricMoves.draw or electric.draw
      add(field.x,field.y,function(x,y) draw(field,x,y) end)
    end
    for _,beam in ipairs(w.beams) do
      local tune=kernel.sim.config(lib.moves[beam.key])
      local clip=lib.effects[tostring(tune.beam)]
      if tune.revision=='p_hyper'then
        add(beam.x,beam.y,function(x,y)shotMoves.drawBeam(beam,x,y,drawClip,clip,lib.timebase.seconds_per_tick,emitters.offset)end)
      elseif tune.revision=='cannon' then
        add(beam.x,beam.y,function(x,y)
          if fx then waterMoves.cannon(beam,w.actors[beam.owner],x,y)
          else finisherMoves.cannon(beam,x,y,drawClip,clip,lib.timebase.seconds_per_tick) end
        end)
      elseif tune.revision=='solar' then
        add(beam.x,beam.y,function(x,y)trickMoves.solar(beam,x,y)end)
      elseif clip then
        local speed=tune.range/((tune.stream_seconds or .85)*.65)
        local muzzle=w.actors[beam.owner].emitterForward
        local spacing=tune.beam_spacing or 14
        for distance=muzzle+(beam.age*speed)%spacing,beam.length,spacing do
          local phase=(distance-muzzle)/speed*(tune.release_speed or 1)
          local ex,ey=emitters.offset(beam.emission,distance-muzzle)
          add(beam.x+beam.dx*distance+ex,beam.y+beam.dy*distance+ey,function(x,y)
            g.translate(x,y)
            local scale=.58+.24*distance/tune.range
            g.scale(scale,scale)
            drawClip(clip,beam.facing,phase,0,0,true)
          end,beam.emission and (beam.y+beam.dy*distance+beam.emission.groundOffset+.01))
        end
      end
    end
    for _,cloud in ipairs(w.sandWakes or {}) do
      add(cloud.x,cloud.y,function(x,y)
        local age=w.time-cloud.born
        local alpha=math.max(0,math.min(1,age*12,(3-age)*4))
        g.setColor(.64,.47,.25,.28*alpha)
        g.ellipse("fill",x,y,cloud.radius,cloud.radius*.7)
        for i=1,21 do
          local angle=i*2.4+age*.8
          local radius=cloud.radius*math.sqrt(i/21)
          local px=x+math.cos(angle)*radius
          local py=y+math.sin(angle)*radius*.74-(age*7+i)%5
          g.setColor(.87,.71,.40,.8*alpha)
          g.rectangle("fill",math.floor(px),math.floor(py),1+i%2,1)
        end
      end)
    end
    if fx then
      flames.collect(s,add)
      waterMoves.collect(s,add)
      electricMoves.collect(w,add)
    end
    for _,p in ipairs(w.projectiles) do
      local recipe=lib.moves[p.key]
      local t=kernel.sim.config(recipe)
      local px,py,progress,arc=emitters.projectilePosition(w,p,t,kernel.sim)
      p.fxX,p.fxY=px,py
      add(px,py+arc,function(x,y)
        if p.shockwave then
          g.setColor(1,.95,.65,.9);g.setLineWidth(2);local angle=math.atan2(p.dy,p.dx)
          g.arc('line','open',x,y,7,angle-1,angle+1);return
        end
        if fx and recipe.move_type=="ELECTRIC" and electricMoves.projectile(p,x,y-arc) then return end
        local shot=fx and waterMoves.projectile(p)
        if shot then waterMoves.drawShot(p,shot,x,y-arc,progress);return end
        if p.water then
          g.setColor(.3,.75,1,.75);g.circle('fill',x,y,3);g.setColor(.8,1,1,.9);g.circle('line',x,y,3);return
        end
        if t.projectile_art=="snowflake" then
          local size=2+p.shot%3
          local angle=p.age*3+p.shot
          g.setLineWidth(1)
          g.setColor(.72,.90,1,math.min(1,(1-progress)*6))
          for spoke=0,2 do
            local dx,dy=size*math.cos(angle),size*math.sin(angle)
            g.line(x-dx,y-dy,x+dx,y+dy)
            angle=angle+math.pi/3
          end
          g.setColor(1,1,1,math.min(1,(1-progress)*6))
          g.rectangle('fill',math.floor(x),math.floor(y),1,1)
          return
        end
        if t.projectile_art=="coin" then vermilion.drawCoin(x,y,p.age);return end
        if t.projectile_art=="stock_orb" then complexMoves.orb(p,x,y);return end
        if t.projectile_art=="electric_orb" then electric.orb(x,y,p.age);return end
        if p.grounded then
          local blend,alphaMode=g.getBlendMode()
          g.setBlendMode("add","alphamultiply")
          flames.groundLight(x,y+3,1)
          g.setBlendMode(blend,alphaMode)
        end
        if t.arc_height then
          g.setColor(.14,.10,.06,.5)
          g.ellipse("fill",x,y+kernel.sim.projectileGroundOffset(w,p),4,2)
          y=y-arc
        end
        if fx and flames.profile(p) then return end
        if t.projectile_scale then g.translate(x,y);g.scale(t.projectile_scale,t.projectile_scale);x,y=0,0 end
        local clip=lib.effects[t.projectile_variant or tostring(t.projectile)]
        if clip then
          local age,loop=kernel.poses.projectilePlayback(clip,p,t,lib.timebase.seconds_per_tick)
          local flash=t.projectile_power_threshold and (p.distance-t.range*t.projectile_power_threshold)/t.speed
          if t.revision=='shock_wave' then flash=p.age-.35 end
          local previousShader
          if t.revision=='tri_attack' then
            previousShader=g.getShader()
            kernel.combat_feedback.tintAmount(triColors[p.shot],.8)
          end
          if flash and flash>=0 and flash<.14 then
            previousShader=g.getShader()
            kernel.combat_feedback.tintAmount(white,.65*(1-flash/.14))
          end
          if t.revision=='p_air'then
            g.push('all');g.translate(x,y);g.rotate(shotMoves.continuousRotation(p))
            drawClip(clip,2,age,0,0,loop);g.pop()
          else
            local alpha=t.projectile_fade_fraction and math.min(1,(1-progress)/t.projectile_fade_fraction)
            drawClip(clip,p.facing,age,x,y,loop,alpha)
          end
          if t.revision=="tri_attack" or (flash and flash>=0 and flash<.14) then g.setShader(previousShader) end
        end
      end,p.emission and (p.y+p.emission.groundOffset+.01))
    end
    for _,e in ipairs(w.effects) do
      local age=battleFlow.blastVisualAge(e)
      if age and not (fx and flames.isImpact(e)) then
        local ex,ey=emitters.offset(e.emission,0)
        add(e.x+ex,e.y+ey,function(x,y)
          if fx and (waterMoves.effect(e,x,y) or electricMoves.effect(e,x,y)) then return end
          if e.furyGlow then kernel.combat_feedback.tintAmount(white,e.furyGlow) end
          if e.drawScale and e.drawScale~=1 then
            g.push('all');g.translate(x,y);g.scale(e.drawScale,e.drawScale)
            drawClip(lib.effects[tostring(e.id)],e.facing,age*(e.playbackSpeed or 1),0,0,false,nil,e.offsetScale)
            g.pop()
          else
            drawClip(lib.effects[tostring(e.id)],e.facing,age*(e.playbackSpeed or 1),x,y,false,nil,e.offsetScale)
          end
        end,e.emission and (e.y+e.emission.groundOffset+.01))
      end
    end
  end

  local function text(s,x,y)
    Font.draw(s,x,y,{small=true,colors=Font.COLOR.WHITE})
  end
  local function controls(s,a,width,height,outOfRange)
    combatControls.drawMoves(s,a,width)
    combatControls.drawSelectors(s,width,height,outOfRange)
    local top=height-combatControls.footer
    if s.notice and s.age<(s.noticeUntil or 0) then
      s.hud:mark(0,top-15,width,15)
      g.setColor(.06,.11,.13,.93); g.rectangle("fill",0,top-15,width,15)
      text(s.notice,5,top-15)
    end
  end
  -- Use the ROM's field frame and normal dialogue font at the same size as
  -- a native conversation, independent of map zoom and the smaller combat HUD.
  local function dialogue(message,width,height,ratio,statWindow,top)
    g.push()
    g.translate(math.floor((width-240*ratio)/2),top and top-112*ratio or height-160*ratio)
    g.scale(ratio)
    Chrome.dialogueFrame()
    -- maxWidth clips glyphs; it does not wrap unpaginated encounter text.
    local _,endX,endY=Font.draw(Font.wrap(message,208),16,121,{maxWidth=208,colors=Font.COLOR.NORMAL})
    Chrome.promptArrow(math.min(222,endX+2),endY,math.floor(love.timer.getTime()*8)%4)
    if statWindow then StatGrowth.draw() end
    g.pop()
  end
  local view={}
  function view.faintDuration(actor)
    local clip=kernel.poses.select(actor,lib,clips)
    return clip and clip.directions[actor.facing+1].duration_ticks*lib.timebase.seconds_per_tick or 0
  end
  function view.fieldBody(id,facing,age,x,y,alpha,shiny)
    return drawClip(clips[id],facing,age,x,y,true,alpha,nil,shiny)
  end
  function view.field(s,width,height)
    if s.safari and (s.returnPan and s.returnPan.atField or not s.returnPan and s.returnedToField) then return {} end
    local x,y=cinematic.camera(s,width,height,ground)
    s.lastCamera={x=x,y=y,width=width,height=height}
    local t=math.min(1,s.age/.95)
    if s.practice and s.returnPan then
      return {cameraX=x,cameraY=y,cameraBlend=t*t*(3-2*t),collectActors=function(list) actors(s,list) end}
    end
    local dx,dy=impact.screen(s)
    if s.vfx and s.vfx.enabled then local vx,vy=s.vfx:camera();dx,dy=dx+vx,dy+vy end
    s.audioCamera={x=x+dx,width=width}
    return confusionView(s,{cameraX=x+dx,cameraY=y+dy,cameraBlend=t*t*(3-2*t),
      worldReach=s.ground.region and s.ground.region.reach,
      collectActors=function(list) actors(s,list) end})
  end
  function view.hud(s,viewport)
    local p=s.returnPan
    if s.practice and p then return end
    if p and p.fade then
      local alpha=math.min(1,p.age/.13,(p.duration-p.age)/.13)
      g.push("all");g.origin()
      g.setColor(0,0,0,alpha);g.rectangle("fill",0,0,viewport.width,viewport.height)
      g.pop()
      return
    end
    if s.captureTransition or s.rewardUI or s.evolving then return end
    -- Anchor the HUD to the window. Changing the map scale never changes
    -- the text size. Desktop pixels stay aligned at integer display scales.
    local pw,ph=GameViewport.pixelDimensions()
    local fit=math.min(pw/320,ph/200)
    local scale=fit>=1 and math.floor(fit) or math.min(1,pw/240,ph/160)
    local width,height=math.ceil(pw/scale),math.ceil(ph/scale)
    g.push("all")
    g.origin()
    g.scale(scale*viewport.width/pw,scale*viewport.height/ph)
    local a,b=s.world.actors[1],s.world.actors[2]
    if s.clock.shade>.001 then
      g.setColor(.10,.13,.17,.58*s.clock.shade)
      g.rectangle("fill",0,0,width,height)
    end
    local _,_,flash,tint=impact.screen(s)
    if flash>0 then
      tint=tint or {1,.98,.88}
      g.setColor(tint[1],tint[2],tint[3],flash)
      g.rectangle("fill",0,0,width,height)
    end
    if s.world.flashUntil and s.world.flashUntil>s.world.time then
      g.setColor(1,1,1,.92*math.min(1,(s.world.flashUntil-s.world.time)/.16))
      g.rectangle("fill",0,0,width,height)
    end
    local message=cinematic.message(s)
    local tutorial=s.tutorial and s.tutorial.index>0
    if s.practice then
      s.hud:begin(width,height,viewport,pw,ph,scale)
      combatControls.drawMoves(s,a,width)
      local label=s.notice and s.age<(s.noticeUntil or 0) and s.notice or "X  Return to trainer"
      local w=Font.measure(label,{small=true})+10
      s.hud:mark(3,height-20,w,17)
      g.setColor(.06,.11,.13,.82);g.rectangle("fill",3,height-20,w,17,2)
      text(label,8,height-19)
      combatControls.drawFeed(s,width,height)
      s.hud:finish()
    elseif not tutorial and (message or s.cut or s.transfer or s.intro>0 or (s.world.winner and s.hitLag==0) or s.ball) then
      local bars=s.intro>0 and math.min(1,s.age/.16) or 1
      if s.cut then bars=cinematic.barAmount(s.cut) end
      g.setColor(.04,.07,.09,.95)
      g.rectangle("fill",0,0,width,13*bars)
      g.rectangle("fill",0,height-13*bars,width,13*bars)
      -- Portraits stay visible for the introductions/send-outs that reveal
      -- them. Dialogue draws afterward so it keeps input/visual priority.
      s.hud:begin(width,height,viewport,pw,ph,scale)
      if not s.safari then s.portraits:draw(width,height,0) end
      s.hud:finish()
      if message then
        local fit=math.min(pw/240,ph/160)
        dialogue(message,width,height,(fit>=1 and math.floor(fit) or fit)/scale,s.cut and s.cut.statWindow)
      end
    else
      s.hud:begin(width,height,viewport,pw,ph,scale)
      local outOfRange
      if not s.safari then s.portraits:draw(width,height,math.min(combatControls.width,width-78)) end
      if s.safari and s.safari.pilot then
        safariView.hud(s,width,height,combatControls,safariPilot)
      elseif s.safari then
        local hints=s.keyboard and "X Ball   1 Bait   2 Rock   Hold R to leave" or "X Ball   LB Bait   RB Rock   Hold Back to leave"
        local label=s.enemyName.."   Safari Balls x"..s.safari.balls
        if s.safari.reaction then label=label.."   "..s.safari.reaction end
        if s.notice and s.age<(s.noticeUntil or 0) then label=s.notice end
        g.setColor(.06,.11,.13,.86);g.rectangle("fill",2,height-34,math.max(Font.measure(label,{small=true}),Font.measure(hints,{small=true}))+8,32,2)
        text(label,6,height-34);text(hints,6,height-19)
      elseif s.towerGhost=='hidden' then
        local hint=s.notice and s.age<(s.noticeUntil or 0) and s.notice or 'Hold Back / R to run away'
        text(hint,math.floor((width-Font.measure(hint,{small=true}))/2),height-17)
      else
        outOfRange=battleFlow.outOfTrainerRange(s,a)
        controls(s,a,width,height,outOfRange)
      end
      if not tutorial then combatControls.drawFeed(s,width,height) end
      if s.running then
        local label=s.canConcede and 'Conceding...' or 'Running away...'
        local size=Font.measure(label,{small=true})+12
        local x,y=math.floor((width-size)/2),height-combatControls.footer-22
        g.setColor(.04,.07,.09,.85);g.rectangle('fill',x,y,size,18,2)
        text(label,x+6,y)
        g.setColor(.85,.95,1,1);g.rectangle('fill',x+3,y+15,(size-6)*math.min(1,(s.runElapsed or 0)/(s.world.escapeHold and s.world.escapeHold(s.world.actors[1]) or 1)),2)
      end
      if battleFlow then battleFlow.drawHUD(s,drawClip)end
      if s.dojo then
        local hint=s.lab and "Select / R: edit" or "F3 setup / F4 reset"
        local tw=Font.measure(hint,{small=true})
        s.hud:mark(width-tw-4,37,tw,13)
        text(hint,width-tw-4,37)
      end
      if s.aiDebug then
        local b=s.brain;local foe=s.world.actors[s.targetId or 2]
        local rows={b.profile.name.." "..b.phase.." SP "..math.floor(foe.stamina).."/"..b.reserve.." Ranged "..math.floor((b.adaptation or 0)*100).."%",
          b.tacticalFallback or b.reason or "Observing"}
        if foe.tacticalControlled and b.tactics then
          local t=b.tactics;local plan=t.plan
          rows[1]=t.profile.name.." / "..t.skill.." SP "..math.floor(foe.stamina).."/"..b.reserve
          rows[3]=plan and string.format("%s -> %.0f,%.0f  risk %.1f",plan.kind,plan.x,plan.y,plan.risk or 0) or b.phase
          local alternative=t.candidates[2]
          rows[4]=alternative and string.format("Alternative: %s %.2f",alternative.desc and alternative.desc.name or alternative.kind,alternative.score) or "Observing alternatives"
          local item=s.aiItems and s.aiItems.last
          if item and item.mon==foe.battler.mon and s.world.time-item.at<2 then rows[4]='Item: '..item.name..' ('..item.remaining..' left)'end
          if t.unsupported and #t.unsupported>0 then rows[4]='Not modeled: '..table.concat(t.unsupported,', ')end
          rows[5]='Behavior: '..t.identity.name
        end
        local panelWidth=math.min(width-8,220);local x=math.floor((width-panelWidth)/2);local y=height-40-#rows*12
        s.hud:mark(x,y,panelWidth,#rows*12+4)
        g.setColor(.04,.07,.09,.85);g.rectangle("fill",x,y,panelWidth,#rows*12+4)
        for i,row in ipairs(rows)do
          if Font.measure(row,{small=true})>panelWidth-6 then
            while #row>0 and Font.measure(row..'...',{small=true})>panelWidth-6 do row=row:sub(1,-2)end
            rows[i]=row..'...'
          end
        end
        for i,row in ipairs(rows)do text(row,x+3,y+(i-1)*12)end
      end
      if s.clock.rates.pause or s.clock.rates.selector then
        local label=s.clock.rates.pause and (s.keyboard and "Paused   P to resume" or "Paused   Start to resume") or "Paused   Selecting"
        local w=Font.measure(label,{small=true})+12
        local x=s.clock.rates.pause and math.floor((width-w)/2)or width-w-4
        local y=s.clock.rates.pause and math.floor(height/2)-8 or 51
        s.hud:mark(x,y,w,16)
        g.setColor(.08,.12,.14,.94)
        g.rectangle("fill",x,y,w,16,2)
        text(label,x+6,y)
      end
      if outOfRange then combatControls.drawTrainerArrow(s,a,width,height) end
      s.hud:finish()
      if tutorial then
        local kind=s.tutorial.highlights[s.tutorial.index]
        local rect=kind=='moves' and s.moveHud or kind=='stamina' and s.staminaHud
          or kind=='selectors' and {x=2,y=height-combatControls.footer,w=width-4,h=combatControls.footer-2}
        s.tutorial.highlightRect=rect
        if rect then highlight.draw(rect,s.age-s.tutorial.pageStarted)end
        local fit=math.min(pw/240,ph/160)
        local ratio=(fit>=1 and math.floor(fit) or fit)/scale
        -- Middle-screen dialogue leaves both the upper move wheel and the
        -- lower selectors/stamina visible in the same paused combat layout.
        local top=math.max(34,math.floor(height*.4-24*ratio))
        if rect and rect.y>height/2 then top=math.min(top,rect.y-48*ratio-3)end
        s.tutorial.dialogueRect={x=(width-240*ratio)/2,y=top,w=240*ratio,h=48*ratio}
        dialogue(message,width,height,ratio,nil,top)
      end
    end
    if s.blackout>0 then
      g.setColor(0,0,0,s.blackout)
      g.rectangle("fill",0,0,width,height)
    end
    g.pop()
  end
  return view
end
