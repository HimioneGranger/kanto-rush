local Player=require("src.core.game3.player")
local Follower=require("src.world.game3.Follower")
local Pokemon=require("src.core.game3.pokemon")
local Objects=require("src.core.game3.objects")
local Space=require("src.core.game3.scripting.space")
local FieldMoves=require("src.core.game3.field_moves")

return function(sim,ground)
  local P={}
  local function copy(value)
    if type(value)~="table" then return value end
    local result={}
    for k,v in pairs(value) do result[k]=copy(v) end
    return result
  end

  function P.create(game,library)
    local mon=game.session.party[1]
    local follower=Follower.current()
    if not mon or not follower or follower.hidden or Pokemon.isEgg(mon) or (mon.hp or 0)<=0
        or not library.bodies[tostring(Pokemon.national(mon.species))] then return end
    local w=sim.new(library)
    w.practice=true
    local stage=ground.stage(game,w,nil,sim)
    if not stage then return end
    -- Several move implementations use a stable second actor even during KO
    -- presentation. A withdrawn, off-map endpoint lets those moves whiff.
    local a,empty=w.actors[1],w.actors[2]
    empty.hp,empty.withdrawn,empty.moves=0,true,{}
    w.target=function(actor)return sim.target(w,actor)end
    local facing=follower.facing or Player.facing
    a.facing=({up=4,down=0,left=6,right=2})[facing] or 0
    local dir=sim.dirs[a.facing+1]
    local lead=copy(mon)
    return {practice=true,world=w,ground=stage,game=game,mon=lead,team={lead},opponents={},
      slot=1,swapRemaining=0,age=0,accumulator=0,hitLag=0,intro=0,blackout=0,walkSpeed=a.speed,
      ax=dir[1],ay=dir[2],lx=0,ly=0,rx=0,ry=0,keys={},held={},healthNumbers={},cancel=function()end}
  end

  -- The native follower stays on its trail tile while the practice copy runs
  -- home. Plan once against the frozen stage, skipping clear stretches.
  function P.beginReturn(s)
    s.audio:close()
    local stage,w,p=s.ground,s.world,s.returnPan
    local a,f=w.actors[1],stage.follower
    local goal={x=f.px+8-stage.ox,y=f.py+8-stage.oy}
    p.runner={x=a.x,y=a.y,facing=a.facing}
    local search={budget=512,lookahead=6}
    local point={x=a.x,y=a.y,r=a.r}
    p.path=point
    local length=0
    -- Bound the search even when a move has cut off the route home.
    for _=1,24 do
      local x,y,found=goal.x,goal.y,true
      if ground.walkBlocked(w,point.x,point.y,x-point.x,y-point.y,a.r,sim) then
        x,y,found=ground.waypoint(stage,point,goal,w,sim,search)
      end
      if not found then break end
      local dx,dy=x-point.x,y-point.y
      local distance=math.sqrt(dx*dx+dy*dy)
      point.next={x=x,y=y,r=a.r}
      point.distance,point.offset=distance,length
      length=length+distance
      point=point.next
      if x==goal.x and y==goal.y then
        p.length=length
        p.duration=math.max(.32,math.min(1.35,length/128+.12))
        return
      end
    end
    -- A blocked trail tile or an unreachable pocket must never trap Red.
    p.path=nil
    p.goal=goal
  end

  function P.stepReturn(s,dt)
    local p=s.returnPan
    local t=math.min(1,(p.age+dt)/p.duration)
    local runner=p.runner
    if p.goal then
      runner.alpha=math.max(0,1-3*math.min(t,1-t))
      if t>=.5 then runner.x,runner.y=p.goal.x,p.goal.y end
      return
    end
    -- Ease the run and the camera together, including on a short recall.
    local distance=p.length*t*t*(3-2*t)
    local point=p.path
    while point.next.next and distance>=point.next.offset do point=point.next end
    local dx,dy=point.next.x-point.x,point.next.y-point.y
    local fraction=point.distance>0 and (distance-point.offset)/point.distance or 1
    runner.x,runner.y=point.x+dx*fraction,point.y+dy*fraction
    runner.facing=sim.facing(dx,dy,runner.facing)
    runner.moving=p.length>1
  end

  function P.attachCut(s)
    local w=s.world
    local previous=w.onAttackReleased
    w.onAttackReleased=function(a,cast,recipe)
      if previous then previous(a,cast,recipe) end
      if not cast.key:match(":MOVE_CUT$") then return end
      for i=#w.solidBodies,1,-1 do
        local body=w.solidBodies[i]
        local npc=body.eventObject
        local def=npc and npc.def
        if def and (def.graphicsId or def.gfx)==FieldMoves.GFX_IDS.CUT_TREE then
          local dx,dy=body.x-a.x,body.y-a.y
          if dx*dx+dy*dy<=sim.config(recipe).range^2
              and not sim.wallTime(w,a.x,a.y,dx,dy,0) then
            if not FieldMoves.hasBadge({store=Space.store,session=s.game.session},"CUT") then
              s.notice,s.noticeUntil="The Cascade Badge is needed to cut trees.",s.age+2
              return
            end
            if Objects.removeObject(npc.localId or def.localId or def.index) then
              table.remove(w.solidBodies,i)
            end
          end
        end
      end
    end
  end
  return P
end
