-- Route 1 regression checks for play.py verify --encounters.
return function(game)
  assert(love.filesystem.getIdentity():match("^kanto%-rush%-verify%-"))
  io.stdout:setvbuf("no")
  local function frames(n) for _=1,n do coroutine.yield() end end
  local function press(button)
    game:gamepadpressed(nil,button)
    frames(1)
    game:gamepadreleased(nil,button)
    frames(2)
  end
  local function waitFor(label,ready,advance)
    for _=1,600 do
      if ready() then return end
      if advance then advance() else frames(1) end
    end
    error("Timed out during "..label)
  end
  local Stack=require("src.ui.game3.stack")
  local function battle()
    local top=Stack.top()
    if top and top.id=="kanto_field_battle" then return top.mod end
  end
  local Field=require("src.core.game3.field")
  local Player=require("src.core.game3.player")
  local Encounters=require("src.core.game3.encounters")
  local Flags=require("src.core.game3.scripting.flags")
  local Schema=require("src.core.game3.save_schema_firered")
  local session=Schema.newGame({name="LEAF",gender=1})
  require("src.mods.Runtime").emit("save.created",{game=game,save=session})
  session.map,session.x,session.y="FR_ROUTE_1",12,24
  assert(require("src.core.game3.party").giveMon(session,1,40))
  local mon=session.party[1]
  require("src.core.game3.pokemon").replaceMove(mon,4,230)
  game:_enterField(session,"continue")
  local ids=require("src.ui.game3.screens").flags(session).IDS
  Flags.setFlag(require("src.core.game3.scripting.space").store,nil,ids.SYS_POKEMON_GET,true)
  frames(90)
  press("leftshoulder")
  frames(30)
  local Summary=require("src.ui.game3.summary_menu")
  local page=assert(Summary._movePage)
  assert(#page.rows>5 and page.first==1)
  local BagChrome=require("src.ui.game3.bag_chrome")
  local function arrows(expected)
    local drawn={}
    local draw=BagChrome.drawArrow
    BagChrome.drawArrow=function(dir,...)
      drawn[dir]=true
      return draw(dir,...)
    end
    frames(6)
    BagChrome.drawArrow=draw
    assert((drawn.up or false)==(expected~="down"))
    assert((drawn.down or false)==(expected~="up"))
  end
  arrows("down")
  for i=1,4 do press("dpdown") end
  assert(page.cursor==5 and page.first==2)
  arrows("both")
  for i=6,#page.rows do press("dpdown") end
  assert(page.first+3==#page.rows)
  arrows("up")
  local last=page.first
  assert(page.click(230,25) and page.first==last-1 and page.mode=="list")
  assert(page.click(230,110) and page.first==last and page.mode=="list")
  press("b")
  frames(30)
  print("PASS Known Moves scroll",#page.rows)

  press("x")
  local s=assert(battle())
  assert(s.practice and s.ground.follower.hidden)
  local practicePace=s.walkSpeed
  assert(practicePace>s.world.rules.actor_defaults.speed) -- Lv. 40 Bulbasaur
  game:gamepadaxis(nil,"leftx",1)
  frames(75)
  assert(s.world.actors[1].speed==practicePace)
  game:gamepadaxis(nil,"leftx",0)
  local a=s.world.actors[1]
  local f=s.ground.follower
  local x,y=f.px+8-s.ground.ox,f.py+8-s.ground.oy
  local start=s.fieldViewOptions(240,160).cameraX
  local finish=Player.px+8-120
  local time=s.world.time
  press("x")
  local p=assert(s.returnPan)
  assert(p.runner and p.length and p.length>12)
  waitFor("pan midpoint",function()return p.age>=p.duration*.45 end)
  assert(p.runner.moving and p.runner.x~=a.x and p.runner.x~=x)
  local mid=s.fieldViewOptions(240,160).cameraX
  assert(mid<start and mid>finish and s.world.time==time)
  waitFor("practice return",function()return not battle() end)
  assert(not f.hidden and math.abs(p.runner.x-x)<.01 and math.abs(p.runner.y-y)<.01)
  print("PASS practice run and camera return")

  local move=require("src.core.game3.field_moves").sweetScentFromMenu({mon=mon})
  assert(move.ok and Encounters.terrainAt(Player.cellX,Player.cellY)=="land")
  Field.executeFieldMove(move)
  assert(Field.isLocked())
  waitFor("Sweet Scent encounter",battle)
  local wild=battle()
  assert(wild.walkSpeed==practicePace)
  print("PASS follower and battle walking pace match",practicePace/16,"tiles/s")
  -- A group can bring up its tutorial after the opening pan.
  waitFor("wild intro",function()return wild.world.time>0 end,function()press("a")end)
  game:gamepadpressed(nil,"back")
  waitFor("escape",function()return wild.outcome=="run" end)
  game:gamepadreleased(nil,"back")
  press("a")
  waitFor("wild return",function()return not battle() end)
  assert(not Field.isLocked())
  press("start")
  assert(require("src.ui.game3.start_menu").isOpen())
  print("PASS Sweet Scent returned control to the field")
  assert(love.filesystem.write("field_actions-verified.txt","ok"))
  love.event.quit(0)
end
