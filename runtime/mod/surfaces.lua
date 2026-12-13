-- Battle surfaces: a coarse grid of ground states that moves write and
-- fighters, projectiles and other moves read. States are layered on top of
-- the native tiles (tall grass and Surf water); nothing here edits the map.
--
--   wet     puddles from Water moves and rain. Conduct Electric; put out
--           fire; freeze into ice.
--   burn    flames on tall grass from Fire moves. Spread, hurt and can burn
--           whoever stands in them, then leave scorched grass.
--   scorch  burnt grass; cannot reignite for this battle.
--   ice     frozen ground or Surf water. Slippery; frozen water is solid
--           footing; Fire melts it.
--
-- Plus cross-move rules: Electric conduction, steam from fire meeting water
-- or ice, wind from Gust/Air Cutter pushing clouds and fanning flames, and
-- projectile clashes (Water/Fire cancel, Fire burns Grass, Ice freezes Water).
-- All timers use combat time; the grid steps with the 120 Hz simulation.
return function(kernel,ground,Terrain)
  local S,B=kernel.sim,kernel.behaviors
  local Types=require("src.core.game3.battle.types")
  local floor,sqrt,max,min,abs=math.floor,math.sqrt,math.max,math.min,math.abs
  local U={}
  -- Shared timing/interaction tuning; move radii and eligibility follow below.
  U.T={
    cell=8,
    grassEvasion=.20, seedSeconds=1, seedRadius=9, sandPatchRadius=9,
    sandAccuracy=.8, webWalkSpeed=.65,
    sludgeInterval=.5, sludgePoints=2, sludgePoison=3, sludgePoisonChance=.2,
    spreadInterval=.35,  -- each flame tries to spread this often (s)
    spreadChance=.4, spreadGenerationScale=.5,
    burnSeconds=10, ringIgnitionRange=40, defaultIgnition=.5, flameBend=math.rad(24),
    burnFirstTick=.25, burnTick=.5, burnPoints=3, burnStatusChance=.15, burnStatusSeconds=4,
    shockRadius=40, shockCells=80, shockPoints=6, shockStagger=.25, shockNumb=1.5, shockRepeat=.6,
    targetNumb=2,
    iceAccel=3.2,        -- 1/s: how quickly walking velocity follows input on ice
    iceGlide=1.1,        -- 1/s: decay of a released glide
    windRadius=20, windPush=.35, windTravel=60, windFan=.25,
    rainPuddleEvery=.5, rainPuddleRadius=10, rainDouse=.5,
    clashPadding=2,
  }
  local T=U.T
  local wetRadius={WATER_GUN=10,BUBBLE=8,WATER_PULSE=14,BUBBLEBEAM=6,HYDRO_PUMP=16}
  local webRadius={STRING_SHOT=14,PIN_MISSILE=6,TWINEEDLE=9}
  local wind={GUST=true,AIR_CUTTER=true}
  local function moveName(recipe) return recipe and recipe.id and (recipe.borrowedFrom or recipe.id):match(":MOVE_(.+)$") or "" end
  local function moveType(recipe) return recipe and recipe.move_type or "NORMAL" end
  local function hasType(a,id) local b=a.battler;return b and (b.type1==id or b.type2==id) or false end
  local function grounded(a) return a.hp>0 and not a.withdrawn and not a.toss and B.phaseAmount(a)<1 end

  -- -------------------------------------------------------------------------
  -- Grid
  local G={}
  G.__index=G
  function U.new(s)
    local w=s.world
    local g=setmetatable({s=s,w=w,cols=math.ceil(w.w/T.cell),rows=math.ceil(w.h/T.cell),cells={},base={},
      growing={},spreadable={},fires={},shocks={},webCount=0,nextRain=0,steamCount=0,rng=love.math.newRandomGenerator(w.rngState or love.math.random(1,2147483646))},G)
    return g
  end
  function G:index(x,y)
    local cx,cy=floor(x/T.cell),floor(y/T.cell)
    if cx<0 or cy<0 or cx>=self.cols or cy>=self.rows then return nil end
    return cy*self.cols+cx,cx,cy
  end
  function G:center(i) local cx,cy=i%self.cols,floor(i/self.cols);return (cx+.5)*T.cell,(cy+.5)*T.cell end
  -- Native terrain beneath a cell, sampled once: "solid" (inside a wall),
  -- "grass", "water" or "stone".
  local function inWall(w,x,y)
    for _,r in ipairs(w.walls or {}) do
      if x>r.x and x<r.x+r.w and y>r.y and y<r.y+r.h then return r end
    end
    return false
  end
  function G:baseAt(i)
    local b=self.base[i]
    if b==nil then
      local x,y=self:center(i)
      local wall=inWall(self.w,x,y)
      if wall and wall.unloaded then return "solid" end
      if wall then b="solid"
      elseif (ground.nativeWater or ground.inWater)(self.s.ground,x,y) then b="water"
      else
        local ok,sample=pcall(Terrain.sample,self.s,{x=x,y=y})
        b=ok and sample and sample.kind=="grass" and "grass" or "stone"
      end
      self.base[i]=b
    end
    return b
  end
  function G:cell(i,create)
    local c=self.cells[i]
    if not c and create then c={};self.cells[i]=c end
    return c
  end
  function G:at(x,y) local i=self:index(x,y);return i and self.cells[i],i end
  function G:wetAt(x,y) local c=self:at(x,y);return c and c.wet and true or false end
  function G:iceAt(x,y) local c=self:at(x,y);return c and c.ice and true or false end
  function G:burningAt(x,y) local c=self:at(x,y);return c and c.burn and true or false end
  -- Cells whose centers fall inside a circle.
  function G:each(x,y,r,fn)
    local c0,r0=floor((x-r)/T.cell),floor((y-r)/T.cell)
    local c1,r1=floor((x+r)/T.cell),floor((y+r)/T.cell)
    for cy=max(0,r0),min(self.rows-1,r1) do
      for cx=max(0,c0),min(self.cols-1,c1) do
        local px,py=(cx+.5)*T.cell,(cy+.5)*T.cell
        if (px-x)^2+(py-y)^2<=r*r+T.cell*T.cell*.25 then fn(cy*self.cols+cx,px,py) end
      end
    end
  end
  local function prune(self,i)
    local c=self.cells[i]
    if c and not c.wet and not c.burn and not c.scorch and not c.ice and not c.sludge and not c.sand and not c.seedTeam and not c.grassTeam and not c.web then self.cells[i]=nil end
  end

  -- Presentation callbacks; the field view wires these to vfx.
  function G:steam(x,y,n) self.steamCount=self.steamCount+1;if self.onSteam then self.onSteam(x,y,n or 3) end end
  function G:ignited(x,y) if self.onIgnite then self.onIgnite(x,y) end end

  -- -------------------------------------------------------------------------
  -- Writers
  local function extinguish(self,i,c)
    c.burn,c.owner,c.spread,c.burnCastId,c.burnGeneration=nil,nil,nil,nil,nil
    c.scorch=true
    self.fires[i]=nil
  end

  -- A rooted cell belongs to the planter's side through switches and knockouts.
  local function openSoil(self,i)
    local base=self:baseAt(i)
    local c=self.cells[i]
    return base~="solid" and base~="water" and not (c and
      (c.burn or c.scorch or c.ice or c.sludge or c.seedTeam or c.grassTeam))
  end

  local function sprout(self,i,c)
    c.grassTeam,c.seedTeam=c.seedTeam,nil
    self.growing[i]=nil
  end

  local neighbors={{T.cell,0},{-T.cell,0},{0,T.cell},{0,-T.cell}}
  local function waterPlant(self,i)
    if not self.spreadable[i] then return end
    local c=self.cells[i]
    if not c or c.ice or c.sludge then return end
    if c.seedTeam then sprout(self,i,c) end
    self.spreadable[i]=nil
    local x,y=self:center(i)
    for _,d in ipairs(neighbors) do
      local j=self:index(x+d[1],y+d[2])
      if j and openSoil(self,j) and not S.wallTime(self.w,x,y,d[1],d[2],0) then
        self:cell(j,true).grassTeam=c.grassTeam
      end
    end
  end

  function G:plant(x,y,owner,matureRadius)
    if not owner then return end
    local team=owner.team or owner.id
    local watered={}
    self:each(x,y,matureRadius or T.seedRadius,function(i,px,py)
      if S.wallTime(self.w,x,y,px-x,py-y,0) then return end
      local existing=self.cells[i]
      if matureRadius and existing and existing.seedTeam==team and not existing.ice and not existing.sludge then
        sprout(self,i,existing)
        return
      end
      if not openSoil(self,i) then return end
      local c=self:cell(i,true)
      self.spreadable[i]=true
      if matureRadius then c.grassTeam=team
      else c.seedTeam=team;self.growing[i]=T.seedSeconds end
      if c.wet then watered[#watered+1]=i end
    end)
    for _,i in ipairs(watered) do waterPlant(self,i) end
  end

  function G:coverEvasion(a)
    local c=self:at(a.x,a.y)
    if c and c.grassTeam and c.grassTeam==(a.team or a.id) and not c.ice and grounded(a) then
      return T.grassEvasion
    end
    return 0
  end

  function G:wet(x,y,r,wake)
    local doused=false
    self:each(x,y,r,function(i,px,py)
      local base=self:baseAt(i)
      if base=="solid" or (wake and S.wallTime(self.w,x,y,px-x,py-y,0)) then return end
      local c=self:cell(i,true)
      if c.burn then extinguish(self,i,c);doused=true;self:steam(px,py,2) end
      if not c.ice then
        c.sludge,c.sludgeSkin=nil,nil
        waterPlant(self,i)
        if base~="water" then c.wet=true end
        if wake then c.wakeAt=self.w.time end
      end
      prune(self,i)
    end)
    return doused
  end

  function G:depositSand(x,y,r,muddy,owner,field)
    self:each(x,y,r,function(i,px,py)
      if field then
        local dx,dy=px-field.x,py-field.y
        if dx*dx+dy*dy>field.radius^2 or S.wallTime(self.w,field.x,field.y,dx,dy,0) then return end
      elseif S.wallTime(self.w,x,y,px-x,py-y,0) then return end
      local base=self:baseAt(i)
      if base=="solid" or base=="water" then return end
      local c=self:cell(i,true)
      if c.burn then extinguish(self,i,c) end
      c.sand=true
      c.sandTeam=owner and (owner.team or owner.id)
      if muddy and not c.ice then c.wet=true end
    end)
  end

  function G:scatterSand(storm)
    for _=1,8 do
      local angle=self.rng:random()*2*math.pi
      local distance=sqrt(self.rng:random())*storm.radius
      local x,y=storm.x+math.cos(angle)*distance,storm.y+math.sin(angle)*distance
      local i=self:index(x,y)
      if i and self:baseAt(i)~="water" and self:baseAt(i)~="solid"
        and not S.wallTime(self.w,storm.x,storm.y,x-storm.x,y-storm.y,0) then
        self:depositSand(x,y,T.sandPatchRadius,false,storm.owner,storm)
        return
      end
    end
  end

  function G:sandAccuracy(a)
    local c=self:at(a.x,a.y)
    if c and c.sandTeam and c.sandTeam~=(a.team or a.id) and not c.wet and not c.ice and grounded(a) then
      return T.sandAccuracy
    end
    return 1
  end

  local function clearsWeb(t) return t=="FIRE" or t=="FLYING" end
  local function removeWeb(self,i,c)
    if c and c.web then
      c.web=nil
      self.webCount=self.webCount-1
      prune(self,i)
    end
  end

  function G:webPatch(x,y,r)
    self:each(x,y,r,function(i,px,py)
      local base=self:baseAt(i)
      if base=="solid" or base=="water" or S.wallTime(self.w,x,y,px-x,py-y,0) then return end
      local c=self:cell(i,true)
      if not c.web and not c.burn then c.web=true;self.webCount=self.webCount+1 end
    end)
  end

  function G:clearWeb(x,y,r)
    if self.webCount==0 then return end
    self:each(x,y,r,function(i,px,py)
      local c=self.cells[i]
      if c and c.web and not S.wallTime(self.w,x,y,px-x,py-y,0) then removeWeb(self,i,c) end
    end)
  end

  function G:depositSludge(x,y,r,owner,slowUntil,castId)
    self:each(x,y,r,function(i,px,py)
      if S.wallTime(self.w,x,y,px-x,py-y,0) or self:baseAt(i)=="solid" then return end
      local c=self:cell(i,true)
      if not c.burn and not c.ice then
        c.sludge,c.sludgeCastId=owner or true,castId
        if slowUntil then c.sludgeSkin={team=owner.team or owner.id,expires=slowUntil} end
      end
    end)
  end
  -- A wave rolls once per cell per cast. Individual projectiles keep their
  -- own contact history so a later particle can ignite a missed cell.
  local ignition={EMBER=1}
  local function ignitesGrass(self,i,px,py,chance,source)
    if source and source.ringOriginX then
      if i==self:index(source.ringOriginX,source.ringOriginY) then return true end
      local dx,dy=px-source.ringOriginX,py-source.ringOriginY
      chance=1-sqrt(dx*dx+dy*dy)/T.ringIgnitionRange
    end
    return not chance or chance>=1 or chance>0 and self.rng:random()<chance
  end
  local function heatCell(self,i,px,py,owner,castId,chance,source,generation)
    if source then
      source.heatedCells=source.heatedCells or {}
      if source.heatedCells[i] then return false end
      source.heatedCells[i]=true
    end
    local c=self.cells[i]
    local base=self:baseAt(i)
    removeWeb(self,i,c)
    if c and c.seedTeam and not c.ice then
      c.seedTeam=nil;self.growing[i],self.spreadable[i]=nil,nil
    end
    if c and c.ice then
      c.ice,c.wetUnderIce,c.frostUntil,c.frostTeam=nil,nil,nil,nil
      if base~="water" then c.wet=true end
      self:steam(px,py,2)
    elseif c and (c.wet or c.sludge) then
      c.wet,c.sludge,c.sludgeSkin=nil,nil,nil;self:steam(px,py,2)
    elseif base=="water" then
      self:steam(px,py,2)
    elseif c and c.burn then
      -- A direct move can seed a new front without extending the cell's lifetime.
      if not generation and c.burnGeneration>0 and ignitesGrass(self,i,px,py,chance,source) then
        c.burnGeneration,c.owner,c.burnCastId=0,owner,castId
      end
    elseif ((c and c.grassTeam) or (base=="grass" and not (c and c.sand))) and not (c and (c.burn or c.scorch))
        and ignitesGrass(self,i,px,py,chance,source) then
      c=self:cell(i,true)
      c.grassTeam,c.seedTeam=nil,nil
      self.spreadable[i],self.growing[i]=nil,nil
      c.burn=true;c.burnAge=0;c.burnGeneration=generation or 0
      c.owner,c.burnCastId=owner,castId;c.spread=T.spreadInterval*self.rng:random()
      self.fires[i]=c
      self:ignited(px,py)
      return true
    end
    prune(self,i)
    return false
  end
  function G:heat(x,y,r,owner,castId,chance,source,generation)
    local lit=false
    self:each(x,y,r,function(i,px,py)
      if (px==x and py==y) or not S.wallTime(self.w,x,y,px-x,py-y,0) then
        lit=heatCell(self,i,px,py,owner,castId,chance,source,generation) or lit
      end
    end)
    return lit
  end
  function G:heatRing(x,y,inner,outer,owner,cast)
    local half=T.cell/2
    local extent=outer+half*math.sqrt(2)
    local blocked=S.coverQuery(self.w,x,y,extent,0)
    self:each(x,y,extent,function(i,px,py)
      if cast.heatedCells and cast.heatedCells[i] then return end
      local dx,dy=abs(px-x),abs(py-y)
      -- Nearest and farthest points of the cell against the swept annulus.
      if max(dx-half,0)^2+max(dy-half,0)^2<=outer^2 and (dx+half)^2+(dy+half)^2>=inner^2
          and not blocked(px-x,py-y) then
        heatCell(self,i,px,py,owner,cast.id,nil,cast)
      end
    end)
  end
  -- Walk the ground cells in the actual collision-clipped segment. Use the
  -- distance at entry so crossing a boundary between ticks gives the same roll.
  local function heatTrail(grid,x,y,dx,dy,owner,cast,source,startChance,chanceDrop)
    local cx,cy=floor(x/T.cell),floor(y/T.cell)
    local sx,sy=dx<0 and -1 or 1,dy<0 and -1 or 1
    local tx=dx==0 and math.huge or ((cx+(sx>0 and 1 or 0))*T.cell-x)/dx
    local ty=dy==0 and math.huge or ((cy+(sy>0 and 1 or 0))*T.cell-y)/dy
    local txStep=dx==0 and math.huge or T.cell/abs(dx)
    local tyStep=dy==0 and math.huge or T.cell/abs(dy)
    local entry=0
    while entry<1 do
      if cx>=0 and cy>=0 and cx<grid.cols and cy<grid.rows then
        local i=cy*grid.cols+cx
        if not (source.heatedCells and source.heatedCells[i]) then
          local chance=max(0,startChance-entry*chanceDrop)
          local px,py=grid:center(i)
          heatCell(grid,i,px,py,owner,cast.id,chance,source)
        end
      end
      entry=min(tx,ty)
      if tx==entry then cx=cx+sx;tx=tx+txStep end
      if ty==entry then cy=cy+sy;ty=ty+tyStep end
    end
  end
  local function projectileTrail(p,dx,dy,distance,reach,offset)
    local chance,drop=T.defaultIgnition,0
    if p.curvature then -- Flamethrower weakens as the particle travels.
      chance=.5*(1-p.distance/reach);drop=.5*distance/reach
    end
    heatTrail(p.surfaceGrid,p.x,p.y+offset,dx,dy,p.caster,p.attack,p,chance,drop)
  end
  -- Ice: freezes puddles and Surf water; snuffs flames.
  function G:freeze(x,y,r,frostOwner)
    local froze=false
    self:each(x,y,r,function(i)
      if self:baseAt(i)=="solid" then return end
      local c=self:cell(i,true)
      if c.burn then extinguish(self,i,c) end
      if not c.ice then c.wetUnderIce=c.wet end
      c.wet=nil;c.ice=true;froze=true
      if frostOwner then
        c.frostTeam=frostOwner.team or frostOwner.id
        c.frostUntil=self.w.time+3
      end
    end)
    return froze
  end
  -- -------------------------------------------------------------------------
  -- Electric conduction through connected puddles and Surf water.
  function G:conductive(i)
    local c=self.cells[i]
    if c and (c.ice or c.sand) then return false end
    if not ((c and c.wet) or self:baseAt(i)=="water") then return false end
    local x,y=self:center(i)
    for _,patch in pairs(self.w.mudPatches or {}) do
      if (x-patch.x)^2+(y-patch.y)^2<=(patch.radius or 36)^2 then return false end
    end
    return true
  end
  function G:conduct(x,y,owner,directTarget,castId,key)
    local start,sx,sy=self:index(x,y)
    if not start or not self:conductive(start) then return false end
    local region,list,queue,head={},{},{start},1
    region[start]=true
    local ox,oy=self:center(start)
    while head<=#queue and #list<T.shockCells do
      local i=queue[head];head=head+1;list[#list+1]=i
      local cx,cy=i%self.cols,floor(i/self.cols)
      for _,d in ipairs({{1,0},{-1,0},{0,1},{0,-1}}) do
        local nx,ny=cx+d[1],cy+d[2]
        if nx>=0 and ny>=0 and nx<self.cols and ny<self.rows then
          local j=ny*self.cols+nx
          local px,py=(nx+.5)*T.cell,(ny+.5)*T.cell
          if not region[j] and (px-ox)^2+(py-oy)^2<=T.shockRadius^2 and self:conductive(j) then
            region[j]=true;queue[#queue+1]=j
          end
        end
      end
    end
    local w=self.w
    local shocked={}
    for _,a in ipairs(w.actors) do
      local i=grounded(a) and self:index(a.x,a.y)
      if i and region[i] and S.castCanHit(a,castId) and not hasType(a,Types.ID.GROUND) then
        if a==directTarget then
          B.status(a,{status="numb",status_duration=T.targetNumb,status_chance=1,status_multiplier=.7},w,owner)
          shocked[#shocked+1]=a
        elseif w.time>=(a.surfaceShockAt or -math.huge)+T.shockRepeat then
          a.surfaceShockAt=w.time
          S.periodicDamage(w,owner or a,a,T.shockPoints,"shock")
          if a.hp>0 then
            if not S.startupArmored(w,a) then a.hurt=max(a.hurt,T.shockStagger) end
            B.status(a,{status="numb",status_duration=T.shockNumb,status_chance=1,status_multiplier=.7},w,owner)
          end
          shocked[#shocked+1]=a
        end
      end
    end
    local color=self.onShock and self.onShock(list,x,y,shocked,key)
    self.shocks[#self.shocks+1]={cells=list,age=0,duration=.35,x=x,y=y,color=color or {1,1,.6}}
    return true,shocked,list
  end

  -- -------------------------------------------------------------------------
  -- Projectile and move hooks
  local function groundPoint(w,p) return p.x,p.y+S.projectileGroundOffset(w,p) end
  function G:projectileEnded(p,recipe,reason,victim)
    local w=self.w
    local t=moveType(recipe)
    local x,y=groundPoint(w,p)
    if victim and victim.hp then x,y=victim.x,victim.y end
    local name=moveName(recipe)
    local owner=p.caster or w.actors[p.owner]
    if clearsWeb(t) then self:clearWeb(x,y,p.radius or S.config(recipe).radius or 5) end
    if webRadius[name] then
      if reason=="terrain" then x,y=x-(p.dx or 0),y-(p.dy or 0) end
      if reason=="expiry" or reason=="contact" or reason=="terrain" then self:webPatch(x,y,webRadius[name]) end
    elseif name=="BULLET_SEED" or name=="BARRAGE" or name=="LEECH_SEED" then
      if reason=="expiry" then self:plant(x,y,p.caster or w.actors[p.owner]) end
    elseif name=="MUD_SHOT" or name=="MUD_SLAP" then
      self:depositSand(x,y,8,true,owner)
    elseif name=="SAND_ATTACK" or name=="ACID" or name=="SLUDGE" or name=="SLUDGE_BOMB" then
      if reason~="contact" and reason~="expiry" and reason~="terrain" then return end
      -- Sample the open side of a wall hit so the splash lands in front of it.
      if reason=="terrain" then x,y=x-(p.dx or 0),y-(p.dy or 0) end
      if name=="SAND_ATTACK" then
        self:depositSand(x,y,9,false,owner)
      else
        self:depositSludge(x,y,name=="ACID" and 8 or 12,p.caster or w.actors[p.owner],nil,p.attack and p.attack.id)
      end
    elseif t=="WATER" and reason~="clash" then
      self:wet(x,y,wetRadius[moveName(recipe)] or 8)
    elseif t=="FIRE" and name~="FLAMETHROWER" and reason~="clash" and reason~="extinguished" then
      self:heat(x,y,5,owner,p.attack and p.attack.id,ignition[name] or T.defaultIgnition,p)
    elseif t=="ICE" and reason~="clash" then
      self:freeze(x,y,10)
    elseif t=="ELECTRIC" and reason~="contact" and reason~="clash" then
      self:conduct(x,y,p.caster or w.actors[p.owner],nil,p.attack and p.attack.id,p.key)
    end
  end
  function G:moveReleased(a,attack,recipe)
    local name=moveName(recipe)
    if self.webCount>0 and (clearsWeb(moveType(recipe)) or name=="WHIRLWIND") then
      local tune=S.config(recipe)
      if tune.kind=="melee" then
        local reach,width=tune.range,tune.radius or 0
        self:each(a.x,a.y,reach+width,function(i,px,py)
          local c=self.cells[i]
          if not c or not c.web then return end
          local dx,dy=px-a.x,py-a.y
          if kernel.combat_shapes.touchesSector(dx,dy,attack.dx,attack.dy,reach,
            math.rad(tune.contact_half_angle or 0),width+T.cell/2)
            and not S.wallTime(self.w,a.x,a.y,dx,dy,0) then removeWeb(self,i,c) end
        end)
      end
    end
    if name=="OVERHEAT" then
      attack.ringOriginX,attack.ringOriginY=a.x,a.y
      self:heatRing(a.x+a.emitterX,a.y,0,S.config(recipe).range,a,attack)
      return
    elseif name=="SURF" then
      -- Follow the rider's actual path, including early stops against cover.
      attack.onLungeTravel=function() self:wet(a.x,a.y,10,true) end
      attack.onLungeTravel()
    elseif name=="FLAME_WHEEL" then
      attack.onLungeTravel=function(x,y)
        heatTrail(self,x,y,a.x-x,a.y-y,a,attack,attack,T.defaultIgnition,0)
      end
    end
    if name=="INGRAIN" then self:plant(a.x,a.y,a,14);return end
    if name=="ACID_ARMOR" then self:depositSludge(a.x,a.y,10,a,nil,attack.id);return end
    if name~="CUT" and name~="ROCK_SMASH" then return end
    local tune=S.config(recipe)
    local smash=name=="ROCK_SMASH"
    local width=smash and tune.radius or 0
    self:each(a.x,a.y,tune.range+width,function(i,px,py)
      local c=self.cells[i]
      if not c then return end
      local dx,dy=px-a.x,py-a.y
      if S.wallTime(self.w,a.x,a.y,dx,dy,0) then return end
      if smash and c.ice then
        local along=dx*attack.dx+dy*attack.dy
        local across=dx*attack.dy-dy*attack.dx
        if along<0 or (max(0,along-tune.range)^2+across^2)>width^2 then return end
        c.ice,c.wet,c.wetUnderIce,c.frostUntil,c.frostTeam=nil,c.wetUnderIce,nil,nil,nil
      elseif not smash and not c.ice then
        c.grassTeam,c.seedTeam=nil,nil
        self.spreadable[i],self.growing[i]=nil,nil
      end
      prune(self,i)
    end)
  end

  function G:damageHit(target,attack,damage,recipe,owner)
    local t=moveType(recipe)
    if clearsWeb(t) then self:clearWeb(target.x,target.y,7) end
    if damage<=0 then return end
    if t=="ELECTRIC" then self:conduct(target.x,target.y,owner,target,attack.id,attack.key)
    elseif t=="FIRE" and S.config(recipe).kind~="projectile" then
      self:heat(target.x,target.y,4,owner,attack.id,ignition[moveName(recipe)] or T.defaultIgnition,attack)
    elseif t=="ICE" then self:freeze(target.x,target.y,8)
    elseif t=="WATER" and S.config(recipe).kind~="projectile" then self:wet(target.x,target.y,8) end
  end

  local function endProjectile(w,i,p,reason)
    local recipe=w.library.moves[p.key]
    S.endProjectile(w,p,recipe,reason)
    table.remove(w.projectiles,i)
  end
  -- Grounded embers and projectile clashes.
  function G:projectiles()
    local w=self.w
    for i=#w.projectiles,1,-1 do
      local p=w.projectiles[i]
      if self.webCount>0 and not p.ended then
        local recipe=w.library.moves[p.key]
        if clearsWeb(moveType(recipe)) then
          local x,y=groundPoint(w,p)
          self:clearWeb(x,y,p.radius or S.config(recipe).radius or 5)
        end
      end
      if p.grounded and not p.ended then
        local recipe=w.library.moves[p.key]
        if moveType(recipe)=="FIRE" then
          local x,y=groundPoint(w,p)
          local c,cellId=self:at(x,y)
          if c and (c.wet or c.ice) or cellId and self:baseAt(cellId)=="water" then
            self:heat(x,y,4,p.caster,p.attack and p.attack.id,ignition[moveName(recipe)] or T.defaultIgnition,p);endProjectile(w,i,p,"extinguished")
          elseif not p.surfaceLit then
            p.surfaceLit=true;self:heat(x,y,5,p.caster or w.actors[p.owner],p.attack and p.attack.id,ignition[moveName(recipe)] or T.defaultIgnition,p)
          end
        end
      end
    end
    -- Opposing shots meet on the ground plane.
    local list=w.projectiles
    local n=#list
    if n<2 then return end
    local dead={}
    for a=1,n-1 do
      local p=list[a]
      if not dead[p] and not p.grounded then
        local tp=moveType(w.library.moves[p.key])
        for b=a+1,n do
          local q=list[b]
          if not dead[q] and not q.grounded and q.owner~=p.owner then
            local tq=moveType(w.library.moves[q.key])
            local pair=tp..":"..tq
            local rule=U.clash[pair]
            if rule then
              local px,py=groundPoint(w,p);local qx,qy=groundPoint(w,q)
              local reach=(p.radius or S.config(w.library.moves[p.key]).radius or 3)+(q.radius or S.config(w.library.moves[q.key]).radius or 3)+T.clashPadding
              if (px-qx)^2+(py-qy)^2<=reach*reach then
                local mx,my=(px+qx)/2,(py+qy)/2
                if rule.first then dead[p]=true end
                if rule.second then dead[q]=true end
                if rule.effect=="steam" then self:steam(mx,my,4)
                elseif rule.effect=="ice" then
                  -- The intercepted Water shot supplies the water even over
                  -- dry ground; freeze it before the shot's end callback.
                  self:wet(mx,my,6);self:freeze(mx,my,6);self:steam(mx,my,1)
                elseif rule.effect=="ash" and self.onAsh then self.onAsh(mx,my) end
                if self.onClash then self.onClash(mx,my,tp,tq) end
                if dead[p] then break end
              end
            end
          end
        end
      end
    end
    for i=#list,1,-1 do if dead[list[i]] then endProjectile(w,i,list[i],"clash") end end
  end
  -- first/second: which of (type A, type B) is destroyed.
  U.clash={
    ["WATER:FIRE"]={first=true,second=true,effect="steam"},["FIRE:WATER"]={first=true,second=true,effect="steam"},
    ["FIRE:GRASS"]={second=true,effect="ash"},["GRASS:FIRE"]={first=true,effect="ash"},
    ["FIRE:BUG"]={second=true,effect="ash"},["BUG:FIRE"]={first=true,effect="ash"},
    ["ICE:WATER"]={second=true,effect="ice"},["WATER:ICE"]={first=true,effect="ice"},
    ["ICE:FIRE"]={first=true,second=true,effect="steam"},["FIRE:ICE"]={first=true,second=true,effect="steam"},
  }

  -- Beams freeze or soak their path.
  function G:beamsAndZones()
    local w=self.w
    local function trace(beam,t,x,y,dx,dy,reach)
      local old=beam.surfacePath
      local changed=not old or old.x~=x or old.y~=y or old.dx~=dx or old.dy~=dy
        or w.time>=(old.refresh or 0)
      local from=changed and 0 or min(beam.surfaceReach or 0,reach)
      for d=from,reach,6 do
        if t=="ICE" then self:freeze(x+dx*d,y+dy*d,6) else self:wet(x+dx*d,y+dy*d,8) end
      end
      beam.surfaceReach=max(0,reach-6)
      if changed then beam.surfacePath={x=x,y=y,dx=dx,dy=dy,refresh=w.time+.2} end
    end
    for _,beam in ipairs(w.beams) do
      local recipe=w.library.moves[beam.key]
      local t=moveType(recipe)
      if t=="ICE" or t=="WATER" then
        local owner=w.actors[beam.owner]
        local lift=owner and -owner.emitterY or 0
        trace(beam,t,beam.x,beam.y+lift,beam.dx,beam.dy,beam.length or 0)
      end
    end
    -- Aurora Beam is a held link rather than one of the generic beam actors.
    -- Use only its current collision-clipped ray, not the cosmetic afterimage.
    for _,link in pairs(w.links or {}) do
      local a,c=link.owner,link.cast
      local recipe=c and w.library.moves[c.key]
      if a and c and a.attack==c and not c.channelStopped and moveType(recipe)=="ICE" then
        trace(link,"ICE",a.x+a.emitterX,a.y,link.dx,link.dy,link.length or 0)
      end
    end
  end

  -- Wind: Gust/Air Cutter shove clouds along their flight and fan flames.
  function G:wind(dt)
    local w=self.w
    for _,p in ipairs(w.projectiles) do
      local recipe=w.library.moves[p.key]
      if wind[moveName(recipe)] and not p.grounded then
        local x,y=groundPoint(w,p)
        local speed=(p.speed or S.config(recipe).speed or 100)
        local push=speed*T.windPush*dt
        local function shove(cloud)
          if (cloud.x-x)^2+(cloud.y-y)^2>(T.windRadius+(cloud.radius or 0)*.5)^2 then return end
          local used=cloud.windTravel or 0
          if used>=T.windTravel then return end
          local step=min(push,T.windTravel-used)
          local nx,ny=cloud.x+p.dx*step,cloud.y+p.dy*step
          if not S.wallTime(w,cloud.x,cloud.y,nx-cloud.x,ny-cloud.y,0) then
            cloud.x,cloud.y=nx,ny;cloud.windTravel=used+step
          end
        end
        for _,c in ipairs(w.mistClouds or {}) do shove(c) end
        for _,f in ipairs(w.sGroundFields or {}) do if f.kind=="gas" or f.kind=="smog" then shove(f) end end
        for _,patch in ipairs(w.qSporePatches or {}) do shove(patch) end
        -- Fan nearby flames forward.
        self:each(x,y,16,function(i,px,py)
          local c=self.cells[i]
          if c and c.burn and self.rng:random()<T.windFan*T.spreadGenerationScale^c.burnGeneration then
            self:heat(px+p.dx*T.cell*1.5,py+p.dy*T.cell*1.5,3,c.owner,c.burnCastId,nil,nil,c.burnGeneration+1)
          end
        end)
      end
    end
  end

  -- -------------------------------------------------------------------------
  -- Per-tick update
  function G:step(dt)
    local w=self.w
    if w.winner then return end
    for i,remaining in pairs(self.growing) do
      local c=self.cells[i]
      if not c.ice and not c.sludge then
        if remaining<=dt+1e-8 then sprout(self,i,c) else self.growing[i]=remaining-dt end
      end
    end
    local raining=w.weather and w.weather.name=="rain"
    local spreads={}
    for i,c in pairs(self.fires) do
      c.burnAge=c.burnAge+dt
      if c.burnAge+1e-8>=T.burnSeconds or raining and self.rng:random()<T.rainDouse*dt then
        extinguish(self,i,c)
        if self.onBurntOut then local x,y=self:center(i);self.onBurntOut(x,y) end
      else
        c.spread=c.spread-dt
        if c.spread<=0 then c.spread=T.spreadInterval;spreads[#spreads+1]=i end
      end
    end
    for _,i in ipairs(spreads) do
      local c=self.cells[i]
      if c and c.burn and self.rng:random()<T.spreadChance*T.spreadGenerationScale^c.burnGeneration then
        local cx,cy=i%self.cols,floor(i/self.cols)
        local d=neighbors[1+floor(self.rng:random()*4)]
        local x,y=(cx+.5)*T.cell+d[1],(cy+.5)*T.cell+d[2]
        local j=self:index(x,y)
        local target=j and self.cells[j]
        if j and (self:baseAt(j)=="grass" or (target and target.grassTeam)) and not (target and (target.wet or target.ice)) then self:heat(x,y,1,c.owner,c.burnCastId,nil,nil,c.burnGeneration+1) end
      end
    end
    if raining then
      self.nextRain=self.nextRain-dt
      if self.nextRain<=0 then
        self.nextRain=T.rainPuddleEvery
        for i in pairs(self.spreadable) do waterPlant(self,i) end
        local x,y,width,height=0,0,w.w,w.h
        if self.s.ground.region then
          -- Keep local rainfall at battle density as the fighters travel.
          local actor=w.actors[1]
          width,height=math.min(width,31*16),math.min(height,27*16)
          x,y=max(0,min(w.w-width,actor.x-width/2)),max(0,min(w.h-height,actor.y-height/2))
        end
        self:wet(x+self.rng:random()*width,y+self.rng:random()*height,T.rainPuddleRadius)
      end
    end
    self:projectiles()
    self:beamsAndZones()
    self:wind(dt)
    for i=#self.shocks,1,-1 do local e=self.shocks[i];e.age=e.age+dt;if e.age>=e.duration then table.remove(self.shocks,i) end end
    -- Standing in flames.
    for _,a in ipairs(w.actors) do
      local c=grounded(a) and self:at(a.x,a.y)
      if c and c.sludge and S.castCanHit(a,c.sludgeCastId) and not c.ice and not hasType(a,Types.ID.POISON) and not hasType(a,Types.ID.STEEL) then
        a.sludgeExposure=(a.sludgeExposure or 0)+dt
        local owner=type(c.sludge)=="table" and c.sludge or nil
        while a.sludgeExposure+1e-8>=T.sludgeInterval and a.hp>0 and not w.winner do
          a.sludgeExposure=math.max(0,a.sludgeExposure-T.sludgeInterval)
          local damage=S.periodicDamage(w,owner or a,a,T.sludgePoints,"sludge")
          if damage>0 and a.hp>0 and B.roll(w,T.sludgePoisonChance) and not a.statuses.toxic then
            local old=a.statuses.poison
            if (not old or old.remaining<T.sludgePoison) and B.status(a,{status="poison",status_duration=T.sludgePoison},w,owner) then
              local poison=a.statuses.poison
              poison.sourceActor=owner
              if old then poison.elapsed,poison.ticks=old.elapsed,old.ticks end
            end
          end
        end
      else a.sludgeExposure=nil end
      if c and c.burn and S.castCanHit(a,c.burnCastId) and not hasType(a,Types.ID.FIRE) then
        a.surfaceBurn=(a.surfaceBurn or (T.burnTick-T.burnFirstTick))+dt
        if a.surfaceBurn>=T.burnTick then
          a.surfaceBurn=a.surfaceBurn-T.burnTick
          local owner=c.owner and c.owner.hp and c.owner or a
          S.periodicDamage(w,owner,a,T.burnPoints,"flames")
          if a.hp>0 and not a.statuses.burn and self.rng:random()<T.burnStatusChance then
            B.status(a,{status="burn",status_duration=T.burnStatusSeconds,status_chance=1},w,owner)
          end
        end
      else a.surfaceBurn=nil end
    end
  end

  -- -------------------------------------------------------------------------
  -- Ice movement: walking velocity eases toward input; releasing glides.
  function G:onIce(a) return grounded(a) and not hasType(a,Types.ID.ICE) and self:iceAt(a.x,a.y) end
  function G:walk(a,dx,dy)
    local step=1/120
    if a.ledgeClimb then a.slipVX,a.slipVY=0,0;return dx,dy end
    local cell=self:at(a.x,a.y)
    if grounded(a) and cell then
      local scale=1
      if cell.sand and cell.wet and not cell.ice and not hasType(a,Types.ID.GROUND) then scale=.75 end
      local skin=cell.sludgeSkin
      if skin and cell.sludge and not cell.ice and skin.expires>self.w.time and skin.team~=(a.team or a.id) then
        scale=scale*.7
      end
      if cell.ice and cell.frostUntil and cell.frostUntil>self.w.time and cell.frostTeam~=(a.team or a.id) then scale=scale*.75 end
      if cell.web and not hasType(a,Types.ID.BUG) then scale=scale*T.webWalkSpeed end
      if self.w.terrainPenalty then scale=self.w.terrainPenalty(a,scale) end
      scale=B.effectiveSlow(a,scale)
      dx,dy=dx*scale,dy*scale
    end
    if not self:onIce(a) then a.slipVX,a.slipVY=dx/step,dy/step;return dx,dy end
    local vx,vy=a.slipVX or 0,a.slipVY or 0
    local k=1-math.exp(-T.iceAccel*step)
    vx,vy=vx+(dx/step-vx)*k,vy+(dy/step-vy)*k
    a.slipVX,a.slipVY=vx,vy;a.slipWalked=true
    return vx*step,vy*step
  end
  function G:beforeActor(a,input,dt)
    -- Walls stop momentum: measure what actually happened since last tick.
    if a.slipX and a.slipVX then
      local mx,my=(a.x-a.slipX)/dt,(a.y-a.slipY)/dt
      local speed,actual=sqrt(a.slipVX^2+a.slipVY^2),sqrt(mx*mx+my*my)
      if actual<speed*.6 then a.slipVX,a.slipVY=mx,my end
    end
    a.slipX,a.slipY=a.x,a.y
    local wants=(input.mx or 0)~=0 or (input.my or 0)~=0 or input.goal
    if self:onIce(a) and not wants and (a.slipVX or 0)^2+(a.slipVY or 0)^2>4 then
      local free=not a.ledgeClimb and not a.attack and not a.dodge and not a.knockback and a.hurt==0 and not B.blocked(a,"move")
      if free then
        S.move(self.w,a,a.slipVX*dt,a.slipVY*dt)
        a.moving=true
      end
      local k=math.exp(-T.iceGlide*dt)
      a.slipVX,a.slipVY=a.slipVX*k,a.slipVY*k
    elseif not self:onIce(a) and not wants then a.slipVX,a.slipVY=0,0 end
  end

  local function unsafe(a,c)
    return c and ((c.burn and not hasType(a,Types.ID.FIRE)) or
      (c.sludge and not c.ice and not hasType(a,Types.ID.POISON) and not hasType(a,Types.ID.STEEL)))
  end
  function G:steer(a,input)
    if not input or input.dodge or (a.knockback and a.knockback.launchDX) or not grounded(a) then return end
    local c=self:at(a.x,a.y)
    if unsafe(a,c) then
      local best,bx,by=math.huge,0,0
      for ring=1,4 do
        for k=0,7 do
          local ang=k/8*2*math.pi
          local x,y=a.x+math.cos(ang)*ring*T.cell,a.y+math.sin(ang)*ring*T.cell
          local cc=self:at(x,y)
          if not unsafe(a,cc) and not S.wallTime(self.w,a.x,a.y,x-a.x,y-a.y,a.r) then
            local d=ring+(k%2)*.1
            if d<best then best,bx,by=d,math.cos(ang),math.sin(ang) end
          end
        end
        if best<math.huge then break end
      end
      if best<math.huge then input.mx,input.my=bx,by;input.goal=nil end
      return
    end
    local mx,my=input.mx or 0,input.my or 0
    if mx==0 and my==0 then return end
    local ahead=self:at(a.x+mx*12,a.y+my*12)
    if unsafe(a,ahead) then
      for _,turn in ipairs({.8,-.8,1.6,-1.6}) do
        local cs,sn=math.cos(turn),math.sin(turn)
        local nx,ny=mx*cs-my*sn,mx*sn+my*cs
        local cell=self:at(a.x+nx*12,a.y+ny*12)
        if not unsafe(a,cell) then input.mx,input.my=nx,ny;return end
      end
      input.mx,input.my=0,0
    end
  end

  -- -------------------------------------------------------------------------
  -- Rendering (always on: these states change the rules, so they must show
  -- even when the optional vfx layer is disabled). (ox, oy) = screen of (0,0).
  local function hash(x,y,seed) local n=math.sin(x*127.1+y*311.7+(seed or 0)*74.7)*43758.5453;return n-floor(n) end
  local function has(self,cx,cy,key)
    if cx<0 or cy<0 or cx>=self.cols or cy>=self.rows then return false end
    local c=self.cells[cy*self.cols+cx]
    if key=="water" then return self.base[cy*self.cols+cx]=="water" end
    return c and c[key] and true or false
  end
  -- An 8x8 tile with rounded outer corners so neighboring cells read as one blob.
  local function blob(self,gfx,x,y,cx,cy,key,alt)
    local n=has(self,cx,cy-1,key) or (alt and has(self,cx,cy-1,alt))
    local s=has(self,cx,cy+1,key) or (alt and has(self,cx,cy+1,alt))
    local e=has(self,cx+1,cy,key) or (alt and has(self,cx+1,cy,alt))
    local wv=has(self,cx-1,cy,key) or (alt and has(self,cx-1,cy,alt))
    for row=0,7 do
      local l,r=0,0
      if row<2 then if not n and not wv then l=2-row end;if not n and not e then r=2-row end end
      if row>5 then if not s and not wv then l=row-5 end;if not s and not e then r=row-5 end end
      -- Ragged exposed edges read as liquid/ice rather than tiles.
      if not wv then l=l+floor(hash(cx,cy*8+row,1)*2) end
      if not e then r=r+floor(hash(cx,cy*8+row,2)*2) end
      if (row==0 and not n) or (row==7 and not s) then l,r=l+1+floor(hash(cx,cy,row)*2),r+1+floor(hash(cy,cx,row)*2) end
      if 8-l-r>0 then gfx.rectangle("fill",x+l,y+row,8-l-r,1) end
    end
    return n,s,e,wv
  end
  -- Native-pixel tufts, with open space between the thin blades and a few
  -- flowering tips. Cache the sprites so rendering a meadow costs one draw per cell.
  local tufts={
    {"........","..h.....","..m..l..","l.m.lm..",".mh.m..l",".dmhm.ml","..ddmmd.","...ss..."},
    {"........",".....h..",".l...m..","..m.hm.l","..d.m.ml",".hmdmmd.","..ddds..","........"},
    {"...f....","..ftf...","...t..l.",".l.m.hm.","..md.m..","..dmm..l","...ddmd.","....ss.."},
    {"........","........","..l...h.","...m..m.",".l.dmhm.","..mddm.l","...dddm.","....ss.."},
    {"........","......l.","..h..lm.",".lm..m..","..mld..h","...dmlm.","..sddds.","........"},
    {"........","..ft....",".ftf..h.","..m..lm.",".ldh.m..","..mmdm.l","...dddm.","....ss.."},
    {"........","........","........","....h..l","l...m.l.",".mhmdm..","..ddmd..","...ss..."},
    {".....h..","....lm..","..l.m..h","..m.dm.m",".hlddmm.","..mdmm..","...dd...","....s..."},
  }
  local grassImage,grassQuads
  local function drawTuft(gfx,x,y,cx,cy,team)
    if not grassImage then
      local ink={d={.16,.34,.20,1},m={.27,.50,.25,1},l={.52,.70,.32,1},
        h={.66,.78,.40,1},s={.12,.24,.17,.52}}
      local pixels=love.image.newImageData(8*#tufts,16)
      grassQuads={}
      for side=1,2 do
        ink.f=side==1 and {.69,.93,.97,1} or {1,.81,.52,1}
        ink.t=side==1 and {.30,.64,.71,1} or {.83,.49,.28,1}
        grassQuads[side]={}
        for k,rows in ipairs(tufts) do
          local ox,oy=8*(k-1),8*(side-1)
          for row,line in ipairs(rows) do for col=1,8 do
            local color=ink[line:sub(col,col)]
            if color then pixels:setPixel(ox+col-1,oy+row-1,unpack(color)) end
          end end
          grassQuads[side][k]=gfx.newQuad(ox,oy,8,8,pixels:getDimensions())
        end
      end
      grassImage=gfx.newImage(pixels);grassImage:setFilter("nearest","nearest")
    end
    local variant=1+floor(hash(cx,cy,17)*#tufts)
    local jx=floor(hash(cx,cy,11)*5)-2
    local jy=floor(hash(cx,cy,29)*5)-2
    local mirror=hash(cx,cy,7)<.5
    local light=.90+.10*hash(cx,cy,39)
    gfx.setColor(light,light,light,1)
    gfx.draw(grassImage,grassQuads[team==1 and 1 or 2][variant],
      x+jx+(mirror and 8 or 0),y+jy,0,mirror and -1 or 1,1)
  end

  local function drawGroundFire(gfx,x,y,cx,cy,time,life)
    gfx.setColor(.95,.42,.1,.28*life);gfx.rectangle("fill",x,y+3,8,5)
    -- Tapered tongues: 3 px red base, 2 px orange body, 1 px flickering tip.
    for k=0,1 do
      local fx=x+1+k*4
      local frame=floor(time*12+k*5)
      local h=floor((5+5*hash(cx*3+k,cy,frame))*life+.5)
      local lean=floor(hash(cx,cy*3+k,frame)*3)-1
      local body=max(1,floor(h*.55))
      gfx.setColor(.82,.2,.05,.9);gfx.rectangle("fill",fx,y+8-body,3,body)
      gfx.setColor(1,.55,.12,.95);gfx.rectangle("fill",fx+1,y+8-h+1,1,h-1)
      gfx.rectangle("fill",fx+(lean>0 and 1 or 0),y+8-body-1,2,2)
      gfx.setColor(.95,.32,.08,.85);gfx.rectangle("fill",fx+1+lean,y+8-h,1,1)
      gfx.setColor(1,.95,.55,1);gfx.rectangle("fill",fx+1,y+6,1,2)
    end
  end

  function G:draw(ox,oy)
    local gfx=love.graphics
    local time=self.w.time
    gfx.push("all")
    local camera=self.s.lastCamera
    local function drawCell(i,c)
      local cx,cy=i%self.cols,floor(i/self.cols)
      local x,y=floor(ox+cx*T.cell+.5),floor(oy+cy*T.cell+.5)
      if camera and (x < -16 or y < -16 or x > camera.width+16 or y > camera.height+16) then return end
      if c.scorch and not c.burn then
        for k=0,11 do
          local px,py=floor(hash(cx,cy,k)*8),floor(hash(cy,cx,k+3)*8)
          gfx.setColor(.13,.09,.05,.42);gfx.rectangle("fill",x+px,y+py,2,1)
        end
        gfx.setColor(.2,.13,.07,.22);gfx.rectangle("fill",x+1,y+2,6,4)
      end
      if c.sand then
        if c.wet then gfx.setColor(.39,.26,.15,.66) else gfx.setColor(.84,.69,.42,.63) end
        blob(self,gfx,x,y,cx,cy,"sand")
        gfx.setColor(.42,.31,.18,.72)
        gfx.rectangle("fill",x+2,y+3,2,1)
        gfx.rectangle("fill",x+5,y+5,1,1)
      end
      if c.wet and not c.sand then
        -- Fresh foam settles into the regular wet tile over one second.
        local wake=c.wakeAt and max(0,1-(time-c.wakeAt)) or 0
        gfx.setColor(.16,.36+.35*wake,.74+.26*wake,.5+.4*wake)
        local n,south=blob(self,gfx,x,y,cx,cy,"wet")
        if not n then gfx.setColor(.78,.92,1,.65);gfx.rectangle("fill",x+2,y+1,4,1) end
        if not south then gfx.setColor(.08,.18,.42,.45);gfx.rectangle("fill",x+2,y+6,4,1) end
        if hash(cx,cy,floor(time*2.5))>.7 then gfx.setColor(.92,.98,1,.85);gfx.rectangle("fill",x+floor(hash(cx,cy,9)*5)+1,y+floor(hash(cy,cx,9)*4)+2,2,1) end
      end
      if c.grassTeam then
        drawTuft(gfx,x,y,cx,cy,c.grassTeam)
      elseif c.seedTeam then
        local offset=floor(hash(cx,cy,17)*3)
        gfx.setColor(.32,.27,.15,.9);gfx.rectangle("fill",x+2+offset,y+5,3,2)
        if c.seedTeam==1 then gfx.setColor(.55,.85,.8,1) else gfx.setColor(.93,.69,.38,1) end
        gfx.rectangle("fill",x+3+offset,y+5,1,1)
      end
      if c.sludge then
        gfx.setColor(.36,.12,.46,.74)
        blob(self,gfx,x,y,cx,cy,"sludge")
        gfx.setColor(.82,.48,.85,.85)
        local bubble=floor(hash(cx,cy,2)*4)+1
        gfx.rectangle("fill",x+bubble,y+3,2,1)
        if c.sludgeSkin and c.sludgeSkin.expires>self.w.time and not c.ice then
          local rise=floor(time*5+bubble)%4
          gfx.setColor(.94,.75,.94,.85)
          gfx.rectangle("fill",x+6-bubble,y+5-rise,1+(rise==3 and 1 or 0),1)
        end
      end
      if c.ice then
        local onWater=self.base[i]=="water"
        gfx.setColor(.70,.90,1,(onWater and .82 or .62))
        local n,_,_,west=blob(self,gfx,x,y,cx,cy,"ice")
        gfx.setColor(1,1,1,.7)
        if not n then gfx.rectangle("fill",x+1,y,6,1) end
        if not west then gfx.rectangle("fill",x,y+1,1,5) end
        if c.frostUntil and c.frostUntil>time then
          local glint=floor(time*5+cx+cy)%4
          gfx.setColor(.83,1,1,.95);gfx.rectangle("fill",x+2+glint,y+2,1,3);gfx.rectangle("fill",x+1+glint,y+3,3,1)
        end
        if hash(cx,cy,3)>.55 then gfx.setColor(1,1,1,.55);gfx.rectangle("fill",x+2,y+5,1,1);gfx.rectangle("fill",x+3,y+4,1,1);gfx.rectangle("fill",x+4,y+3,1,1) end
      end
      if c.web then
        -- Fine spokes and cross-threads leave the underlying floor visible.
        local knot=2+floor(hash(cx,cy,23)*3)
        gfx.setLineWidth(1);gfx.setLineStyle("rough")
        gfx.setColor(.28,.32,.37,.55)
        gfx.line(x,y+2,x+knot,y+5,x+7,y+7)
        gfx.setColor(.89,.92,.92,.85)
        gfx.line(x,y+1,x+knot,y+4,x+7,y+6)
        gfx.line(x+6,y,x+knot,y+4,x+1,y+7)
        gfx.setColor(.77,.82,.85,.68)
        gfx.line(x+1,y+2,x+4,y+2,x+6,y+4,x+6,y+5)
      end
      if c.burn then
        drawGroundFire(gfx,x,y,cx,cy,time,min(1,c.burnAge/.15,(T.burnSeconds-c.burnAge)/.3))
      end
    end
    for i,c in pairs(self.cells) do drawCell(i,c) end
    for _,trail in ipairs(self.w.cinderTrails or {}) do
      for _,p in ipairs(trail.points) do
        if not self:burningAt(p.x,p.y) then
          local age=time-p.born
          drawGroundFire(gfx,floor(ox+p.x)-4,floor(oy+p.y)-7,floor(p.x),floor(p.y),time,
            max(0,min(1,age/.12,(p.expires-time)/.2)))
        end
      end
    end
    for _,e in ipairs(self.shocks) do
      local a=1-e.age/e.duration
      for _,i in ipairs(e.cells) do
        local cx,cy=i%self.cols,floor(i/self.cols)
        local x,y=floor(ox+cx*T.cell+.5),floor(oy+cy*T.cell+.5)
        gfx.setColor(e.color[1],e.color[2],e.color[3],.35*a);gfx.rectangle("fill",x,y,8,8)
        local seed=floor(e.age*40)
        gfx.setColor(1,1,1,.9*a)
        gfx.rectangle("fill",x+floor(hash(cx,cy,seed)*7),y+floor(hash(cy,cx,seed)*7),1,1)
        gfx.rectangle("fill",x+floor(hash(cx,cy,seed+1)*7),y+floor(hash(cy,cx,seed+1)*7),2,1)
      end
    end
    gfx.pop()
  end

  -- -------------------------------------------------------------------------
  function U.attach(s)
    local w=s.world
    local g=U.new(s)
    w.surfaces=g;s.surfaces=g
    -- Frozen Surf water is solid footing for water presentation/movement.
    s.ground.frozen=function(x,y) return g:iceAt(x,y) end
    local released=w.onAttackReleased
    w.onAttackReleased=function(a,c,r)
      if released then released(a,c,r) end
      g:moveReleased(a,c,r)
    end
    local spawned=w.onProjectileSpawned
    w.onProjectileSpawned=function(a,c,r,p)
      if spawned then spawned(a,c,r,p) end
      local name=moveName(r)
      if name=="FLAMETHROWER" then
        local reach=p.range or S.config(r).range
        w.trajectoryRng=w.trajectoryRng or {rngState=w.rngState or 1729}
        p.curvature=(2*B.random(w.trajectoryRng)-1)*T.flameBend/reach
      end
      if name=="FLAMETHROWER" or name=="WILL_O_WISP" then
        p.surfaceGrid,p.onTravel=g,projectileTrail
      end
    end
    local ended=w.onProjectileEnded
    w.onProjectileEnded=function(owner,p,recipe,reason,victim,connected,obstacle)
      if ended then ended(owner,p,recipe,reason,victim,connected,obstacle) end
      g:projectileEnded(p,recipe,reason,victim)
    end
    -- Casts don't store their owner; find it from the live attack or a shot.
    local function ownerOf(attack)
      for _,a in ipairs(w.actors) do if a.attack==attack then return a end end
      for _,p in ipairs(w.projectiles) do if p.attack==attack then return w.actors[p.owner] or p.caster end end
      return w.lastSurfaceCaster
    end
    local started=w.onAttackStarted
    w.onAttackStarted=function(a,c,r) if started then started(a,c,r) end;c.surfaceOwner=a end
    local hit=w.onDamageHit
    w.onDamageHit=function(target,attack,damage,recipe,armored)
      if hit then hit(target,attack,damage,recipe,armored) end
      g:damageHit(target,attack,damage,recipe,attack.surfaceOwner or ownerOf(attack))
    end
    local walk=w.walkVector
    w.walkVector=function(a,dx,dy)
      if walk then dx,dy=walk(a,dx,dy) end
      return g:walk(a,dx,dy)
    end
    local before=w.beforeActorStep
    w.beforeActorStep=function(a,input,dt)
      if before then before(a,input,dt) end
      g:beforeActor(a,input or {},dt)
    end
    local after=w.afterStep
    w.afterStep=function(dt)
      if after then after(dt) end
      g:step(dt)
    end
    return g
  end
  -- Adjust AI inputs (every actor except the player's) before the sim step.
  function U.steerAI(s,inputs)
    local g=s.surfaces
    if not g or not inputs then return inputs end
    for id,input in pairs(inputs) do
      local a=s.world.actors[id]
      if a and id~=1 and not a.tacticalControlled then g:steer(a,input) end
    end
    return inputs
  end
  return U
end
