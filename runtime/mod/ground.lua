-- A connected patch of the live route, measured in the arena's native pixels.
local Collision = require("src.core.game3.collision")
local Field = require("src.core.game3.field")
local Objects = require("src.core.game3.objects")
local Player = require("src.core.game3.player")
local Follower = require("src.world.game3.Follower")
local Ground = {}
local cell = 16
local neighbors = {{0,1},{-1,0},{0,-1},{1,0}}

-- Use the same water classifications as native Surf/fishing. Read the actual
-- tile, not nearby water artwork (a bridge's deck must remain dry).
function Ground.waterCell(x,y)
  return Collision.inBounds(x,y) and
    (Collision.isWater(x,y) or Collision.isSurfable(Collision.behavior(x,y)))
end

-- A hooked rod is resolved while the avatar still faces the tile it cast into.
-- Surf and walking encounters share the battle hook but have different pools.
function Ground.fishingCast(pool)
  if not pool or not (pool.method or ''):match('^rod[012]$') then return end
  local delta=({up={0,-1},down={0,1},left={-1,0},right={1,0}})[Player.facing]
  local x,y=Player.cellX+delta[1],Player.cellY+delta[2]
  if Ground.waterCell(x,y) then return {cellX=x,cellY=y} end
end

-- Some transitions (such as fall holes) are identified by their behavior.
-- Others have an active warp event even when the source artwork lacks one.
local function warpCell(x,y)
  return Collision.inBounds(x,y) and
    (Collision.warpAt(x,y)~=nil or Collision.isWarpMetatileBehavior(Collision.behavior(x,y)))
end

function Ground.nativeWater(stage,x,y)
  local cx,cy=math.floor(x/cell),math.floor(y/cell)
  return cx>=0 and cy>=0 and cx<stage.columns and cy<stage.rows
    and stage.water and stage.water[cy*stage.columns+cx]==true or false
end
-- Battle ice (surfaces.lua) turns Surf water into solid footing.
function Ground.inWater(stage,x,y)
  return Ground.nativeWater(stage,x,y) and not (stage.frozen and stage.frozen(x,y))
end

function Ground.facing(dx,dy,fallback)
  if dx==0 and dy==0 then return fallback end
  if math.abs(dx)>math.abs(dy) then return dx<0 and "left" or "right" end
  return dy<0 and "up" or "down"
end

function Ground.camera(x,y,width,height,margin)
  margin=margin or 0
  local function origin(center,viewport,mapSize)
    local room=mapSize-viewport
    local low,high=0,room
    if room<0 then low,high=room/2,room/2 end
    return math.floor(math.max(low-margin,math.min(high+margin,center-viewport/2)))
  end
  return origin(x,width,Collision._widthCells*cell),origin(y,height,Collision._heightCells*cell)
end

local function adjacent(id,dir,columns,rows)
  local x,y=id%columns+dir[1],math.floor(id/columns)+dir[2]
  if x>=0 and x<columns and y>=0 and y<rows then return y*columns+x end
end

function Ground.walkBlocked(world,x,y,dx,dy,r,sim)
  if sim.wallTime(world,x,y,dx,dy,r)then return true end
  for _,body in ipairs(world.solidBodies or {})do
    local hit=sim.circleSweep(x,y,dx,dy,body.x,body.y,r+body.r)
    local approaching=(x-body.x)*dx+(y-body.y)*dy<0
    if not body.trainerCrossing and hit and (hit>0 or approaching or dx==0 and dy==0)then return true end
  end
  return false
end

-- Reconstruct the completed search a few cells at a time. Each link points
-- toward the destination, so stepping into the next cell preserves the route.
local function pursuitSegment(search,start,actor,world,sim,visited)
  if search.done and not search.path then
    search.path={}
    search.backtrack=search.best
  end
  if search.at~=world.time then
    while visited<search.budget and search.parents[search.backtrack] do
      local parent=search.parents[search.backtrack]
      search.path[parent]=search.backtrack
      search.backtrack=parent
      visited=visited+1
    end
  end
  search.visited,search.at=visited,world.time
  local node=search.path and search.path[start]
  if not node then return actor.x,actor.y,false end

  -- Skip intermediate centres only across a clear, footprint-sized segment.
  local wx,wy
  for step=1,search.lookahead do
    local nx=(node%search.columns+.5)*cell
    local ny=(math.floor(node/search.columns)+.5)*cell
    if Ground.walkBlocked(world,actor.x,actor.y,nx-actor.x,ny-actor.y,actor.r,sim) then break end
    wx,wy=nx,ny
    node=search.path[node]
    if not node then break end
  end
  if wx then return wx,wy,true end

  -- A moved obstacle or an off-centre approach invalidated this segment.
  search.start,search.path=nil,nil
  return actor.x,actor.y,false
end

-- When a trainer or ledge blocks pursuit, steer to the next reachable cell
-- centre. Combat positions and steering between waypoints remain continuous.
function Ground.waypoint(stage,actor,target,world,sim,search)
  local columns,rows=stage.columns,stage.rows
  local start=math.floor(actor.y/cell)*columns+math.floor(actor.x/cell)
  local goal=math.floor(target.y/cell)*columns+math.floor(target.x/cell)
  -- Small target movements behind the same cover should not repeatedly
  -- discard a multi-decision search. Refresh as we approach its endpoint.
  if search and search.lookahead and search.goal and search.columns==columns then
    local gx,gy=(search.goal%columns+.5)*cell,(math.floor(search.goal/columns)+.5)*cell
    if math.abs(target.x-gx)<=3*cell and math.abs(target.y-gy)<=3*cell
        and (math.abs(actor.x-gx)>4*cell or math.abs(actor.y-gy)>4*cell) then goal=search.goal end
  end
  local following=search and search.path and search.path[start]
  if search and ((search.start~=start and not following) or search.goal~=goal or search.world~=world or search.columns~=columns or search.rows~=rows
    or search.passable~=stage.passable or search.walls~=world.walls or search.bodies~=world.solidBodies
    or search.bodyCount~=#(world.solidBodies or {}) or search.wallCount~=#world.walls or search.radius~=actor.r
    or search.width~=world.w or search.height~=world.h)then
    search.start,search.goal,search.world=start,goal,world;search.columns,search.rows=columns,rows
    search.passable,search.walls,search.bodies=stage.passable,world.walls,world.solidBodies
    search.bodyCount,search.wallCount,search.radius=#(world.solidBodies or {}),#world.walls,actor.r
    search.width,search.height,search.at=world.w,world.h,nil
    search.path,search.backtrack=nil,nil
    search.parents=search.lookahead and {} or nil
    search.queue,search.first,search.best,search.distance,search.i,search.done={start},{[start]=start},start,math.huge,1,false
  end
  local queue,first=search and search.queue or {start},search and search.first or {[start]=start}
  local best,distance=search and search.best or start,search and search.distance or math.huge
  local i,visited=search and search.i or 1,0
  while i<=#queue and not (search and (search.done or search.at==world.time)) and (not search or visited<(search.budget or 256))do
    local id=queue[i]
    i=i+1;visited=visited+1
    local x,y=(id%columns+.5)*cell,(math.floor(id/columns)+.5)*cell
    local d=(x-target.x)^2+(y-target.y)^2
    if d<distance then best,distance=id,d end
    if id==goal then
      best=id
      if search then search.done=true end
      break
    end
    for _,dir in ipairs(neighbors) do
      local nextId=adjacent(id,dir,columns,rows)
      if stage.passable[nextId] and not first[nextId] then
        local nx,ny=x+dir[1]*cell,y+dir[2]*cell
        local sx,sy=x,y
        if id==start then sx,sy=actor.x,actor.y end
        if not Ground.walkBlocked(world,sx,sy,nx-sx,ny-sy,actor.r,sim) then
          first[nextId]=id==start and nextId or first[id]
          if search and search.parents then search.parents[nextId]=id end
          queue[#queue+1]=nextId
        end
      end
    end
  end
  if search then
    search.i,search.best,search.distance=i,best,distance
    search.done=search.done or i>#queue
    if search.lookahead then return pursuitSegment(search,start,actor,world,sim,visited) end
    search.visited,search.at=visited,world.time
  end
  local nextId=first[best]
  return (nextId%columns+.5)*cell,(math.floor(nextId/columns)+.5)*cell,nextId~=start
end

-- Search walkable exits in the current view, favoring short paths away from
-- Red. If he has cornered the Pokémon, it can still run to the farthest tile.
function Ground.escapePath(stage,world,actor,red,sim,offscreen)
  local columns=stage.columns
  local start=math.floor(actor.y/cell)*columns+math.floor(actor.x/cell)
  local queue={{x=actor.x,y=actor.y,id=start,steps=0}}
  local seen={[start]=true}
  local dx,dy=sim.normalize(actor.x-red.x,actor.y-red.y)
  local best,corner,bestScore,far,firstExit=nil,queue[1],math.huge,-1,nil
  local i=1
  while i<=#queue do
    local q=queue[i];i=i+1
    if firstExit and q.steps>firstExit+6 then break end
    local gap=(q.x-red.x)^2+(q.y-red.y)^2
    if gap>far then corner,far=q,gap end
    if offscreen(q.x,q.y) then
      firstExit=firstExit or q.steps
      local progress=(q.x-actor.x)*dx+(q.y-actor.y)*dy
      local score=q.steps*cell-.65*progress
      if score<bestScore then best,bestScore=q,score end
    else
      for _,dir in ipairs(neighbors) do
        local id=adjacent(q.id,dir,columns,stage.rows)
        if stage.passable[id] and not seen[id] then
          local x,y=(id%columns+.5)*cell,(math.floor(id/columns)+.5)*cell
          if not Ground.walkBlocked(world,q.x,q.y,x-q.x,y-q.y,actor.r,sim) then
            seen[id]=true
            queue[#queue+1]={x=x,y=y,id=id,steps=q.steps+1,parent=q}
          end
        end
      end
    end
  end
  local path={}
  local node=best or corner
  while node.parent do path[#path+1]={x=node.x,y=node.y};node=node.parent end
  return path
end

-- Resolve a neutral blink through the same footprint-sized passages that
-- walking can use. The preferred point can sit between tile centres.
function Ground.teleportLanding(stage,world,actor,foe,sim,camera,random)
  local r,columns,rows=actor.r,stage.columns,stage.rows
  local function fits(x,y)
    if x<r or y<r or x>=world.w-r or y>=world.h-r then return false end
    if not stage.passable[math.floor(y/cell)*columns+math.floor(x/cell)] then return false end
    if sim.wallTime(world,x,y,0,0,r) then return false end
    for _,other in ipairs(world.actors) do
      if other~=actor and other.hp>0 and not other.withdrawn and (x-other.x)^2+(y-other.y)^2<(r+other.r+1)^2 then return false end
    end
    for _,body in ipairs(world.solidBodies or {}) do
      if (x-body.x)^2+(y-body.y)^2<(r+body.r)^2 then return false end
    end
    return true
  end
  local bx,by
  if foe and sim.trackable(foe) and not foe.withdrawn then
    local dir=sim.dirs[foe.facing+1]
    local gap=math.max(20,r+foe.r+5)
    bx,by=foe.x-dir[1]*gap,foe.y-dir[2]*gap
    if not fits(bx,by) then bx,by=nil,nil
    elseif not Ground.walkBlocked(world,actor.x,actor.y,bx-actor.x,by-actor.y,r,sim) then return bx,by end
  end
  local width,height=camera and camera.width or 240,camera and camera.height or 160
  local left=camera and camera.x-stage.ox or actor.x-width/2
  local top=camera and camera.y-stage.oy or actor.y-height/2
  local start=math.floor(actor.y/cell)*columns+math.floor(actor.x/cell)
  local queue,seen={{id=start,x=actor.x,y=actor.y}},{[start]=true}
  local choices={}
  local i=1
  while i<=#queue do
    local node=queue[i];i=i+1
    if bx and math.abs(node.x-bx)<=cell and math.abs(node.y-by)<=cell
      and not Ground.walkBlocked(world,node.x,node.y,bx-node.x,by-node.y,r,sim) then return bx,by end
    if node.id~=start and node.x-r>=left and node.x+r<left+width
      and node.y-r>=top and node.y+r<top+height and fits(node.x,node.y) then choices[#choices+1]=node end
    for _,dir in ipairs(neighbors) do
      local id=adjacent(node.id,dir,columns,rows)
      if stage.passable[id] and not seen[id] then
        local x,y=(id%columns+.5)*cell,(math.floor(id/columns)+.5)*cell
        if not Ground.walkBlocked(world,node.x,node.y,x-node.x,y-node.y,r,sim) then
          seen[id]=true;queue[#queue+1]={id=id,x=x,y=y}
        end
      end
    end
  end
  if #choices>0 then
    local spot=choices[math.min(#choices,1+math.floor(random(world)*#choices))]
    return spot.x,spot.y
  end
  return actor.x,actor.y
end

-- Walk from the surviving fighter (or the opening trainer) through adjacent cells.
-- Validate the entire walk with both bodies' clearance, not just the landing
-- tile. Bound detours so a visible pocket beyond a wall cannot win by distance.
local function walkToSpawn(stage,world,actor,sim,radius,stride,rankLanding,origin)
  local player=origin or world.actors[1]
  local columns,rows=stage.columns,stage.rows
  local step=stride or cell
  local mid=step==cell and .5 or 0
  local gridWidth,gridHeight=columns*cell/step,rows*cell/step
  local function tileAt(x,y)return stage.passable[math.floor(y/cell)*columns+math.floor(x/cell)]end
  local start=math.floor(player.y/step+.5-mid)*gridWidth+math.floor(player.x/step+.5-mid)
  local queue,seen={{id=start,x=player.x,y=player.y,steps=0}},{[start]=true}
  local choices,fallback={},nil
  local preferred,preferredDistance
  local i=1
  while i<=#queue do
    local node=queue[i];i=i+1
    local distance=math.sqrt((node.x-player.x)^2+(node.y-player.y)^2)
    local free=distance>=player.r+actor.r+4
    if not origin then
      for _,other in ipairs(world.actors)do
        if other~=actor and other.hp>0 and not other.withdrawn and
            (node.x-other.x)^2+(node.y-other.y)^2<(actor.r+other.r+8)^2 then free=false end
      end
      for _,body in ipairs(world.solidBodies or {})do
        if body.trainerCrossing and (node.x-body.x)^2+(node.y-body.y)^2<(actor.r+body.r+2)^2 then free=false end
      end
      -- A larger opponent may wait outside a passage only the lead fits through.
      -- In that case verify its own landing footprint and at least one usable exit.
      if free and radius<actor.r then
        free=false
        for _,dir in ipairs(neighbors)do
          if tileAt(node.x+dir[1]*step,node.y+dir[2]*step)
              and not Ground.walkBlocked(world,node.x,node.y,dir[1]*step,dir[2]*step,actor.r,sim) then
            free=true;break
          end
        end
      end
    end
    if free and rankLanding then
      local score=rankLanding(node.x,node.y,step)
      if score and (not preferredDistance or score<preferredDistance) then
        preferred,preferredDistance=node,score
      end
    elseif free then
      if stage.staticNpc then
        local dx=node.x+stage.ox-(stage.staticNpc.cellX+.5)*cell
        local dy=node.y+stage.oy-(stage.staticNpc.cellY+.5)*cell
        local gap=dx*dx+dy*dy
        if not preferredDistance or gap<preferredDistance then preferred,preferredDistance=node,gap end
      end
      if distance>=80 and distance<=112 and node.steps*step<=distance+32 then choices[#choices+1]=node end
      if distance<=112 and (not fallback or distance>fallback.distance)then
        node.distance=distance;fallback=node
      end
    end
    -- Keep trainer replacements nearby even on stages spanning several maps.
    if node.steps*step<9*cell or origin and not preferred then
      for _,dir in ipairs(neighbors)do
        local id=adjacent(node.id,dir,gridWidth,gridHeight)
        if id and not seen[id]then
          local x,y=(id%gridWidth+mid)*step,(math.floor(id/gridWidth)+mid)*step
          if tileAt(x,y) and not Ground.walkBlocked(world,node.x,node.y,x-node.x,y-node.y,radius,sim)then
            seen[id]=true;queue[#queue+1]={id=id,x=x,y=y,steps=node.steps+1,parent=node}
          end
        end
      end
    end
  end
  local spot=preferred or #choices>0 and choices[love.math.random(#choices)] or fallback
  if not spot then return false end
  actor.x,actor.y=spot.x,spot.y
  actor.spawnPathRadius=radius
  actor.spawnPath={}
  while spot do table.insert(actor.spawnPath,1,{x=spot.x,y=spot.y});spot=spot.parent end
  return true
end

-- A survivor can be standing on the next Pokémon's send-out spot.
function Ground.placeReplacement(stage,world,actor,other,sim,front,origin)
  local columns,rows=stage.columns,stage.rows
  local function fits(x,y)
    if not stage.passable[math.floor(y/cell)*columns+math.floor(x/cell)]then return false end
    if x<actor.r or y<actor.r or x>world.w-actor.r or y>world.h-actor.r then return false end
    if sim.rockTime(world,x,y,0,0,actor.r)then return false end
    for _,other in ipairs(world.actors)do
      if other~=actor and other.hp>0 and not other.withdrawn and (x-other.x)^2+(y-other.y)^2<(actor.r+other.r+2)^2 then return false end
    end
    if sim.wallTime(world,x,y,0,0,actor.r) then return false end
    for _,body in ipairs(world.solidBodies) do
      if (x-body.x)^2+(y-body.y)^2<(actor.r+body.r)^2 then return false end
    end
    return true
  end
  local goalX,goalY=actor.x,actor.y
  if front then goalX,goalY=front.x+front.dx*front.gap,front.y+front.dy*front.gap end
  local best,bx,by=math.huge,nil,nil
  local function rank(x,y,stride)
    local score=(x-goalX)^2+(y-goalY)^2
    if front then
      local dx,dy=x-front.x,y-front.y
      if dx*front.dx+dy*front.dy<0 then score=score+64^2 end
      local shortfall=math.max(0,front.gap-math.sqrt(dx*dx+dy*dy))
      score=score+4*shortfall^2
    end
    if score>=best or not fits(x,y) then return end
    if front then
      -- A legal landing circle can still be wedged in a pocket. Prefer
      -- two clear, body-width paths out; one exit suffices in narrow rooms.
      local exits=0
      for _,dir in ipairs(neighbors) do
        local dx,dy=dir[1]*(stride or cell),dir[2]*(stride or cell)
        if fits(x+dx,y+dy) and not Ground.walkBlocked(world,x,y,dx,dy,actor.r,sim) then
          exits=exits+1
          if exits==2 then break end
        end
      end
      if exits==0 then return
      elseif exits==1 then score=score+32^2 end
    end
    return score
  end
  if origin then
    -- A landing with several exits can still be inside a fenced enclosure.
    -- Certify a path the surviving fighter can walk before ranking any spot.
    if rank(goalX,goalY)==0 and not Ground.walkBlocked(world,origin.x,origin.y,
        goalX-origin.x,goalY-origin.y,origin.r,sim) then
      actor.x,actor.y=goalX,goalY
      actor.spawnPathRadius=origin.r
      actor.spawnPath={{x=origin.x,y=origin.y},{x=goalX,y=goalY}}
      return true
    end
    return walkToSpawn(stage,world,actor,sim,origin.r,cell,rank,origin)
        or walkToSpawn(stage,world,actor,sim,origin.r,cell/2,rank,origin)
  end
  local function consider(x,y)
    local score=rank(x,y)
    if score and score<best then best,bx,by=score,x,y end
  end
  consider(goalX,goalY)
  if best~=0 then
    for id=0,rows*columns-1 do
      if stage.passable[id] then consider((id%columns+.5)*cell,(math.floor(id/columns)+.5)*cell) end
    end
  end
  -- Two adjacent clear tiles can fit a large body between their centers.
  if not bx then
    for id in pairs(stage.passable) do
      local x,y=(id%columns+.5)*cell,(math.floor(id/columns)+.5)*cell
      consider(x+cell/2,y);consider(x,y+cell/2);consider(x+cell/2,y+cell/2)
    end
  end
  if not bx then return false end
  actor.x,actor.y=bx,by
  return true
end

local function placeReachableWild(stage,world,actor,sim,rankLanding)
  local leadRadius=world.actors[1].r
  if walkToSpawn(stage,world,actor,sim,math.max(leadRadius,actor.r),cell,rankLanding) then return true end
  if actor.r>leadRadius and walkToSpawn(stage,world,actor,sim,leadRadius,cell,rankLanding) then return true end
  -- Narrow shorelines and rock shelves can have a clear lane half a tile off center.
  return walkToSpawn(stage,world,actor,sim,leadRadius,cell/2,rankLanding)
end

function Ground.placeWild(stage,world,actor,sim,hook,preferredLanding)
  if not hook then
    if preferredLanding and placeReachableWild(stage,world,actor,sim,preferredLanding) then return true end
    return placeReachableWild(stage,world,actor,sim)
  end
  local function rank(water)
    return function(x,y)
      local dx,dy=x-hook.x,y-hook.y
      local distance=math.sqrt(dx*dx+dy*dy)
      if distance>4*cell or Ground.inWater(stage,x,y)~=water then return end
      local cx,cy=math.floor((x+stage.ox)/cell),math.floor((y+stage.oy)/cell)
      if hook.events[cy*hook.mapWidth+cx] or Collision.warpAt(cx,cy) or Objects.at(cx,cy) then return end
      -- The walk certifies access from the lead. Also clear the direct flight
      -- from the hook so it cannot leap through a wall into a connected inlet.
      if Ground.walkBlocked(world,hook.x,hook.y,dx,dy,2,sim)
          or Ground.walkBlocked(world,x,y,0,0,actor.r,sim) then return end
      return math.abs(distance-36)
    end
  end
  return placeReachableWild(stage,world,actor,sim,rank(false))
    or placeReachableWild(stage,world,actor,sim,rank(true))
end

-- Choose a horizontal sparring lane on the currently edited floor. The old
-- fixed pixels could land inside new rocks. Check each species' full radius,
-- trainer bodies and the lane between fighters; prefer the middle of the room.
function Ground.placeDojo(stage,world,sim)
  local a,b=world.actors[1],world.actors[2]
  local function fits(actor,x,y)
    if sim.wallTime(world,x,y,0,0,actor.r+2) then return false end
    for _,body in ipairs(world.solidBodies) do
      if (x-body.x)^2+(y-body.y)^2<(actor.r+body.r+4)^2 then return false end
    end
    return true
  end
  local best,choice=math.huge,nil
  for y=0,stage.rows-1 do for x=0,stage.columns-1 do
    local ax,ay=(x+.5)*cell,(y+.5)*cell
    if stage.passable[y*stage.columns+x] and fits(a,ax,ay) then
      for dx=4,8 do
        local bx=ax+dx*cell
        if x+dx<stage.columns and stage.passable[y*stage.columns+x+dx] and fits(b,bx,ay)
          and bx-ax>a.r+b.r+16 and not sim.wallTime(world,ax,ay,bx-ax,0,math.max(a.r,b.r)+2) then
          local clear=true
          for _,body in ipairs(world.solidBodies) do
            if body.x>ax and body.x<bx and math.abs(body.y-ay)<math.max(a.r,b.r)+body.r+2 then clear=false end
          end
          local score=((ax+bx)/2-world.w/2)^2+(ay-world.h*.55)^2+(dx*cell-80)^2
          if clear and score<best then best=score;choice={ax,ay,bx,ay} end
        end
      end
    end
  end end
  if choice then a.x,a.y,b.x,b.y=unpack(choice);return true end
  -- A future cramped layout may have no straight lane; keep a valid pair.
  return Ground.placeReplacement(stage,world,a,b,sim) and Ground.placeReplacement(stage,world,b,a,sim)
end

-- Plan both retreats together. Endpoints and every walking segment are
-- reachable; a wall behind either trainer can be solved by moving sideways.
function Ground.planTrainers(passable,world,red,rival,columns,rows,sim,options)
  options=options or {}
  local function id(body)return math.floor(body.y/cell)*columns+math.floor(body.x/cell)end
  red.startX,red.startY=red.x,red.y;rival.startX,rival.startY=rival.x,rival.y
  local rid,oid=id(red),id(rival);passable[rid],passable[oid]=true,true
  local function search(body,other,target)
    local start=id(body);local queue={{id=start,x=body.x,y=body.y,path={{x=body.x,y=body.y}},steps=0}}
    local seen={[start]=true};local i=1
    -- An authored destination can lie beyond the usual eight-step retreat.
    -- Stop when BFS finds it; the collected reachable tiles also supply fallbacks.
    local targetId=target and target.y*columns+target.x
    while i<=#queue do
      local q=queue[i];i=i+1
      if q.id==targetId then break end
      if target or q.steps<8 then for _,dir in ipairs(neighbors)do
        local dest=adjacent(q.id,dir,columns,rows)
        if dest and passable[dest] and not seen[dest] and dest~=id(other)then
          local x,y=(dest%columns+.5)*cell,(math.floor(dest/columns)+.5)*cell
          if not sim.wallTime(world,q.x,q.y,x-q.x,y-q.y,body.r)then
            local path={};for j,p in ipairs(q.path)do path[j]=p end
            path[#path+1]={x=x,y=y};seen[dest]=true
            queue[#queue+1]={id=dest,x=x,y=y,path=path,steps=q.steps+1}
          end
        end
      end end
    end
    return queue
  end
  local first=search(red,rival,options.redTarget)
  local second=options.fixedOpponent and {{x=rival.x,y=rival.y,path={{x=rival.x,y=rival.y}},steps=0}}
    or search(rival,red)
  local best,chosen=math.huge,nil
  for _,a in ipairs(first)do for _,b in ipairs(second)do
    local dx,dy=b.x-a.x,b.y-a.y;local distance=math.sqrt(dx*dx+dy*dy)
    if distance>=32 then
      local score=math.abs(distance-96)*8+(a.steps+b.steps)*3
      if options.laneCenter then
        local cx,cy=(a.x+b.x)*.5-options.laneCenter.x,(a.y+b.y)*.5-options.laneCenter.y
        score=score+3*math.sqrt(cx*cx+cy*cy)
      end
      if options.redTarget then
        local tx,ty=(options.redTarget.x+.5)*cell,(options.redTarget.y+.5)*cell
        score=(a.x-tx)^2+(a.y-ty)^2
      elseif options.redRetreat then
        -- Prefer the authored side of the arena, but only among reachable,
        -- collision-checked paths. A blocked aisle can still use a safe detour.
        local vx,vy=options.redRetreat.x,options.redRetreat.y
        local rx,ry=a.x-b.x,a.y-b.y
        local along,side=rx*vx+ry*vy,math.abs(rx*vy-ry*vx)
        score=score+side*12+math.max(0,-along)*24
      end
      if not options.fixedOpponent then score=score+math.abs(a.steps-b.steps)*2 end
      if distance<96 and not options.redTarget then score=score+(96-distance)*8 end
      -- Use the trainers' real footprint here: an 8px probe can touch the
      -- wall behind a stationary leader and reject an otherwise open aisle.
      if score<best and not sim.wallTime(options.combatWorld or world,a.x,a.y,dx,dy,math.max(red.r,rival.r))then
        local clear=true
        for _,body in ipairs(world.solidBodies)do
          if body~=red and body~=rival and sim.circleSweep(a.x,a.y,dx,dy,body.x,body.y,body.r+8)then clear=false end
        end
        -- Keep the simultaneous walking paths from crossing each other.
        for tick=0,32 do
          local ax,ay=Ground.pathPosition(a.path,tick/32)
          local bx,by=Ground.pathPosition(b.path,tick/32)
          if (ax-bx)^2+(ay-by)^2<(red.r+rival.r)^2 then clear=false;break end
        end
        if clear then best=score;chosen={a,b,distance}end
      end
    end
  end end
  if chosen then
    for i,body in ipairs({red,rival})do
      local spot=chosen[i];body.x,body.y,body.path=spot.x,spot.y,spot.path
    end
  else
    red.path={{x=red.x,y=red.y}};rival.path={{x=rival.x,y=rival.y}}
  end
  passable[id(red)],passable[id(rival)]=nil,nil
  return chosen and chosen[3] or math.sqrt((red.x-rival.x)^2+(red.y-rival.y)^2)
end

function Ground.pathPosition(path,progress)
  local f=math.max(0,math.min(1,progress))*(#path-1)
  local i=math.min(#path-1,math.floor(f)+1)
  if i<1 then return path[1].x,path[1].y,0,0 end
  local a,b=path[i],path[i+1];local t=f-(i-1)
  return a.x+(b.x-a.x)*t,a.y+(b.y-a.y)*t,b.x-a.x,b.y-a.y
end

-- Target the space between trainer and opponent; if blocked, prefer a nearby
-- point on that same side instead of the outgoing Pokémon's old position.
function Ground.placeSendOut(stage,world,actor,trainer,other,sim)
  actor.waterBlend=nil
  actor.waterTerrain,actor.waterTransition,actor.waterHold=nil,nil,false
  actor.ledgeClimb,actor.ledgeX,actor.ledgeY=nil,nil,nil
  local dx,dy=sim.normalize(other.x-trainer.x,other.y-trainer.y)
  if dx==0 and dy==0 then dx,dy=0,1 end
  local baseRadius=world.rules.actor_defaults.ground_radius
  local gap=math.max(24,trainer.r+actor.r+6)+32*math.max(0,actor.r/baseRadius-1)
  local origin=other==stage.rival and trainer or other
  return Ground.placeReplacement(stage,world,actor,other,sim,{x=trainer.x,y=trainer.y,dx=dx,dy=dy,gap=gap},origin)
end

local function revealBarrier(wall,world,actor)
  if world.actors[actor.id]~=actor or actor.withdrawn or actor.hp<=0 then return end
  local now=world.time
  local last=wall.contacts[actor]
  if not last or now-last>.12 then wall.revealedAt=now end
  wall.contacts[actor]=now
end
-- These are centers of the walkable fighting floors, in map tiles. Lance's
-- entry corridor and the Champion's entrance extend well outside their arena.
local leagueFloors={
  FR_POKEMON_LEAGUE_LORELEIS_ROOM={6,6}, FR_POKEMON_LEAGUE_BRUNOS_ROOM={6,6},
  FR_POKEMON_LEAGUE_AGATHAS_ROOM={6,6}, FR_POKEMON_LEAGUE_LANCES_ROOM={6,9},
  FR_POKEMON_LEAGUE_CHAMPIONS_ROOM={6,9},
}
function Ground.stage(game, world,opponent,sim,fixedOpponent,staticNpc,hook,region)
  local map=game.data.maps[game.session.map]
  local layout=map.midLayout or {}
  local mapWidth,mapHeight=layout.trueWidth or Collision._widthCells,layout.trueHeight or Collision._heightCells
  local left,top=region and region.left or 0,region and region.top or 0
  local columns,rows=region and region.right-left or mapWidth,region and region.bottom-top or mapHeight
  local ox,oy=left*cell,top*cell
  local surgeBattle=fixedOpponent and opponent and game.session.map=='FR_VERMILION_CITY_GYM'
  world.w,world.h=columns*cell,rows*cell
  world.walls={}
  if hook then
    hook.x,hook.y=(hook.cellX+.5)*cell-ox,(hook.cellY+.5)*cell-oy
    hook.events,hook.mapWidth={},map.width
    for _,rows in ipairs({map.coordEvents or {},map.bgEvents or {}})do
      for _,event in ipairs(rows)do hook.events[event.y*map.width+event.x]=true end
    end
  end
  local barriers=map.kantoMazeFloors and {}
  local passable, cells, water, trainerPassable, trainerOnlyWalls, ledges = {}, {}, {}, {}, {}, {}
  local trainer = {x=Player.px+8-ox, y=Player.py+8-oy, r=6,trainerCrossing=true}
  local rival=opponent and {x=opponent.cellX*cell+8-ox,y=opponent.cellY*cell+8-oy,r=6,trainerCrossing=true,npc=opponent}
  local trainerCrossings = {trainer,rival}
  world.solidBodies = {trainer}
  if rival then world.solidBodies[2]=rival end
  local first = world.actors[1]
  local follower = Follower.current()
  local fx = (follower and follower.px or Player.px)+8-ox
  local fy = (follower and follower.py or Player.py)+8-oy
  if (fx-trainer.x)^2+(fy-trainer.y)^2>32^2 then fx,fy=trainer.x,trainer.y end
  -- An angler on Surf is at water elevation 1. The adjacent shore used by
  -- battle actors is checked at the native dismount elevation instead.
  local elevation=hook and Player.surfing and 3 or Player.elevation
  for cy=0,mapHeight-1 do
    local y=cy-top
    local run
    for cx=0,mapWidth-1 do
      local x=cx-left
      local id = y*columns+x
      local ok, reason = Collision.canEnter(game,cx,cy,{elevation=elevation,surfing=false})
      local wet=Ground.waterCell(cx,cy)
      local warp=warpCell(cx,cy)
      local landOK=ok
      local ridge=Collision.ledgeFacings(cx,cy)
      if wet then water[id]=true end
      if warp then
        -- The transition surface is battle floor at any elevation. A scripted
        -- obstruction or an NPC occupying it still has its own collision.
        local override=Field.metatileOverrideAt(game.session.map,cx,cy)
        if override and override.impassable then ok,reason=false,"tile"
        elseif Objects.blocks(cx,cy,nil,0) then ok,reason=false,"entity"
        else ok,reason=true,nil end
      elseif ridge then
        ledges[id]=ridge
        ok,reason=Collision.canEnter(game,cx,cy,{elevation=0,battleLedges=true})
      elseif wet then
        ok,reason=Collision.canEnter(game,cx,cy,{elevation=0,surfing=true})
      end
      if warp or ridge or (wet and not (rival and opponent.cellX==cx and opponent.cellY==cy)) then
        trainerOnlyWalls[#trainerOnlyWalls+1]={x=x*cell,y=y*cell,w=cell,h=cell}
      end
      if staticNpc and staticNpc.cellX==cx and staticNpc.cellY==cy and reason=="entity" then
        ok=warp or wet or Collision.isWalkable(cx,cy)
      end
      if rival and opponent.cellX==cx and opponent.cellY==cy then
        -- The opposing trainer has its own movable body for the introduction.
      elseif ok then
        passable[id]=true
        -- Keep Red’s starting tile reserved for native trainer staging.
        if cx~=Player.cellX or cy~=Player.cellY then
          if landOK and not wet and not warp then trainerPassable[id]=true end
        end
      elseif reason=="entity" then
        local npc=Objects.at(cx,cy)
        local body={x=x*cell+8,y=y*cell+8,r=6,eventObject=npc}
        if npc and (tonumber(npc.trainerType) or 0)>0
            and (warp or wet or ridge or Collision.isWalkable(cx,cy)) then
          body.trainerCrossing=true
          trainerCrossings[#trainerCrossings+1]=body
          passable[id]=true
        end
        world.solidBodies[#world.solidBodies+1]=body
      else
        local wall={x=x*cell,y=y*cell,w=cell,h=cell}
        if barriers and cx>=0 and cy>=0 and cx<map.width and cy<map.height then
          local tile=map.midLayout:cellAt(cx,cy)
          if tile.coll==7 and map.kantoMazeFloors[tile.mid] then
            wall.onBodyContact=revealBarrier
            wall.contacts={}
            barriers[#barriers+1]=wall
          end
        end
        -- Merge ordinary neighboring wall tiles without merging Koga's
        -- individually revealed panels or bridging a walkable tile.
        if not wall.onBodyContact and run and run.x+run.w==wall.x then run.w=run.w+cell
        else
          world.walls[#world.walls+1]=wall
          run=not wall.onBodyContact and wall or nil
        end
      end
    end
  end
  if rival then
    -- Trainer retreats use dry paths; Pokémon navigation includes the pool.
    local battleWalls=world.walls
    local dryWalls={};for _,wall in ipairs(battleWalls)do dryWalls[#dryWalls+1]=wall end
    for _,wall in ipairs(trainerOnlyWalls)do dryWalls[#dryWalls+1]=wall end
    world.walls=dryWalls
    local floor=leagueFloors[game.session.map]
    Ground.planTrainers(trainerPassable,world,trainer,rival,columns,rows,assert(sim),{
      fixedOpponent=fixedOpponent,
      laneCenter=floor and {x=(floor[1]+.5)*cell-ox,y=(floor[2]+.5)*cell-oy},
      -- The southern floor between the two corner cans in the authored east room.
      redTarget=surgeBattle and {x=17,y=12} or nil,
      redRetreat=fixedOpponent and game.session.map=='FR_PEWTER_CITY_GYM' and {x=0,y=1} or nil,
      -- Water blocks the trainers' walking paths, but is valid fighting space
      -- between their endpoints. This lets Red retreat around Misty's pool.
      combatWorld={w=world.w,h=world.h,walls=battleWalls},
    })
    world.walls=battleWalls
    for _,body in ipairs({trainer,rival})do
      passable[math.floor(body.startY/cell)*columns+math.floor(body.startX/cell)]=true
    end
    for _,body in ipairs({trainer,rival})do
      passable[math.floor(body.y/cell)*columns+math.floor(body.x/cell)]=true
    end
    fx,fy=trainer.startX,trainer.startY
  end
  -- The authored east room opens through column 11 between the wall ends at
  -- rows 1 and 6. Seal it before finding reachable spawn and navigation cells.
  local arenaGate
  if surgeBattle and columns==24 and rows==21 then
    arenaGate={x=11*cell+5,y=2*cell,w=6,h=4*cell}
    world.walls[#world.walls+1]=arenaGate
    for y=2,5 do passable[y*columns+11]=nil end
  end
  local nearest, best
  for id in pairs(passable) do
    if (rival or math.abs((id%columns)*cell+8-trainer.x)+
        math.abs(math.floor(id/columns)*cell+8-trainer.y)<=cell+.01) then
      local x,y=(id%columns)*cell+8,math.floor(id/columns)*cell+8
      local score=(x-fx)^2+(y-fy)^2
      if not best or score<best or score==best and id<nearest then nearest,best=id,score end
    end
  end
  if not nearest or best>32^2 then return end
  local visited={[nearest]=true}
  local queue={nearest}
  local index=1
  first.x,first.y=(nearest%columns)*cell+8,math.floor(nearest/columns)*cell+8
  -- Keep spawns visible even with the original 15-by-10 tile framing.
  local cameraX,cameraY=Ground.camera(ox+first.x,oy+first.y,240,160)
  local farthest,fallback=0,nil
  while index<=#queue do
    local id=queue[index]
    index=index+1
    local x,y=id%columns,math.floor(id/columns)
    local px,py=x*cell+8,y*cell+8
    local dist=math.sqrt((px-first.x)^2+(py-first.y)^2)
    local sx,sy=ox+px-cameraX,oy+py-cameraY
    -- Keep the sprite inside the opening shot and clear of the HP bars.
    if rival and dist>=24 then
      local score=(px-rival.startX)^2+(py-rival.startY)^2
      if not fallback or score<fallback.score then fallback={x=px,y=py,score=score} end
    elseif not rival and dist>=32 and sx>=12 and sx<=228 and sy>=42 and sy<=135 then
      cells[#cells+1]={x=px,y=py,distance=dist}
      farthest=math.max(farthest,dist)
    elseif not rival and dist>=cell and dist<=66 and (not fallback or dist>fallback.distance) then
      fallback={x=px,y=py,distance=dist}
    end
    for _,dir in ipairs(neighbors) do
      local nextId=adjacent(id,dir,columns,rows)
      if passable[nextId] and not visited[nextId] then
        visited[nextId]=true
        queue[#queue+1]=nextId
      end
    end
  end
  local outer={}
  for _,spot in ipairs(cells) do
    if spot.distance>=farthest-8 then outer[#outer+1]=spot end
  end
  local spawn=world.practice and {x=-world.w,y=-world.h} or #outer>0 and outer[love.math.random(#outer)] or fallback
  if not spawn then return end
  world.actors[2].x,world.actors[2].y=spawn.x,spawn.y
  local stage={ox=ox,oy=oy,columns=columns,rows=rows,region=region,staticNpc=staticNpc,elevation=Player.elevation,arenaGate=arenaGate,barriers=barriers,
    trainer=trainer,rival=rival,trainerCrossings=trainerCrossings,follower=follower,passable=region and passable or visited,water=water,ledges=ledges,
    retreatDuration=rival and math.max(.82,(math.max(#trainer.path,#rival.path)-1)*cell/64) or 0}
  if region then region:attach(stage,world,elevation) end
  return stage
end

return Ground
