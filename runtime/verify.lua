-- Exercise the story entry point inside a disposable profile created by play.py.
return function(game)
  assert(love.filesystem.getIdentity():match("^kanto%-rush%-verify%-"))
  io.stdout:setvbuf("no")
  local function frames(n) for _=1,n do coroutine.yield() end end
  local function ui(button)
    game:gamepadpressed(nil,button)
    frames(1)
    game:gamepadreleased(nil,button)
    frames(2)
  end
  local function stick(axis,value,hold)
    game:gamepadaxis(nil,axis,value)
    frames(hold or 1)
    game:gamepadaxis(nil,axis,0)
    frames(2)
  end
  local function waitFor(label, cond, step, limit)
    for _=1,limit do
      if cond() then return end
      step()
    end
    local scene=game.boot and game.boot.newGame
    if scene then
      local names=require("src.ui.game3.new_game_scene")
      for _,t in ipairs(scene.tasks) do for name,fn in pairs(names) do if fn==t.func then print("Active intro task",name) end end end
      print("Intro UI",scene.win and scene.win.menu and scene.win.menu.kind,scene.naming and scene.naming.stage,scene.printer and scene.printer.state)
    end
    error("Timed out during " .. label .. " (" .. tostring(game.phase) .. ", " ..
          tostring(game.boot and game.boot.phase) .. ")")
  end
  local Saves=require("src.core.SaveData")
  local Boot=require("src.ui.game3.boot")
  local function titleMenu()
    waitFor("title menu",function()
      local boot=game.boot
      return boot and boot.phase=="menu" and not boot.fadeThen and not boot.menuFade:fadeActive()
    end,function() if game.boot.phase=="menu" then frames(2) else ui("a") end end,500)
    local expected = game.boot.hasContinue and "CONTINUE,NEW GAME,COMBAT LAB,EXIT" or "NEW GAME,COMBAT LAB,EXIT"
    assert(table.concat(Boot.menuItems(game.boot), ",") == expected, "Unexpected title menu choices")
  end
  local function chooseTitle(label)
    titleMenu()
    local items=Boot.menuItems(game.boot)
    for index,item in ipairs(items) do
      if item==label then
        while game.boot.menuIndex<index do ui("dpdown") end
        while game.boot.menuIndex>index do ui("dpup") end
        ui("a")
        return
      end
    end
    error("Missing title action "..label)
  end
  local function pickProfile(index)
    chooseTitle("CONTINUE")
    waitFor("profile list",function() return game.boot.phase=="profiles" end,function() frames(2) end,100)
    local picker=game.boot.picker
    assert(game.boot.profiles[index])
    local previous=Saves.activeSlot("firered")
    while picker.index<index do ui("dpdown") end
    while picker.index>index do ui("dpup") end
    assert(Saves.activeSlot("firered")==previous, "Browsing changed the active profile")
    ui("a")
  end
  local function loadProfile(index)
    pickProfile(index)
    ui("a")
    waitFor("selected trainer",function() return game.session~=nil end,function() frames(2) end,100)
  end
  local function deleteSelected()
    ui("dpdown");ui("a")
    assert(game.boot.picker.screen=="confirm" and game.boot.picker.choice==1)
    ui("dpdown");ui("a")
  end
  local function goToTitle()
    game:returnToTitle({skipIntro=true})
    titleMenu()
  end
  local Runtime=require("src.mods.Runtime")
  assert(#(Runtime.errors or {})==0, "Mod failed to load")
  local maps=0
  for _ in pairs(game.kantoMapPatches or {}) do maps=maps+1 end
  assert(maps==47 and game.kantoMapPatches.FR_OAKS_LAB, "Expected 47 story maps including Oak's lab")
  game.driverSpeed=8
  local Items=require("src.core.game3.items_data")
  local id=require("src.core.game3.constants.firered.items").byName.ITEM_X_SPECIAL
  assert(Items.info(500).iconItem==id, "Ability Capsule icon override missing")
  local bag=require("src.ui.game3.bag_chrome")
  assert(bag.iconImage(500), "Could not render the Ability Capsule icon")
  waitFor("project credit",function() return game.boot.phase=="kanto_credit" end,function() ui("start") end,500)
  frames(30)
  assert(game.boot.phase=="kanto_credit" and game.boot.timer>=0.3, "Credit must wait for input after fading in")
  game:mousepressed(120,80,1,false)
  frames(1)
  game:mousereleased(120,80,1,false)
  assert(game.boot.phase=="title", "Clicking the credit should open the Kanto Rush title")
  frames(20)
  waitFor("main menu",function() return game.boot.phase=="menu" end,function() ui("a") end,500)
  local function newGameOptions()
    chooseTitle("NEW GAME")
    waitFor("New Game options",function() return game.boot.phase=="new_game_options" end,function() frames(2) end,100)
    local menu=game.boot.setupMenu
    assert(menu.cursor==1 and not menu.skipIntro and menu.mode==1 and not menu.shuffleWild and not menu.randomTrainers)
  end
  local function startTrainer(mode)
    newGameOptions()
    if mode then ui("dpright") end
    ui("dpdown")
    if mode then ui(mode=="all" and "dpleft" or "dpright") end
    ui("dpdown")
    if mode then ui("dpright") end
    ui("dpdown")
    if mode then ui("dpright") end
    ui("dpdown");ui("a")
    local scene=assert(game.boot.newGame)
    local shrink,playerName,rivalName=false,nil,nil
    if mode then scene.oakPrint=function() error("Oak dialogue in skipped intro") end end
    waitFor("new trainer in bedroom",function() return game.phase=="field" end,function()
      local menu=scene.win and scene.win.menu
      shrink=shrink or (scene.shrinkTimer or 0)>0
      if mode and menu and menu.kind=="gender" and menu.cursor==0 then ui("dpdown")
      elseif menu and menu.kind=="names" and menu.cursor==0 then ui("dpdown")
      elseif scene.naming then
        if scene.naming.rival then rivalName=scene.rivalName else playerName=scene.playerName end
        ui("start");ui("a")
      else ui("a") end
    end,6000)
    local save=assert(game.session)
    assert(shrink and save.map=="FR_PLAYERS_HOUSE_2F")
    assert((save.modData.kantoWildShuffle~=nil)==(mode~=nil))
    assert((save.modData.kantoTrainerTeams~=nil)==(mode~=nil))
    assert(require("src.core.game3.dex").nationalEnabled(save))
    if mode then
      assert(save.modData.kantoWildShuffle.roster==251 and not save.modData.kantoWildShuffle.guests)
      assert(next(save.modData.kantoWildShuffle.maps))
      assert(save.gender==1 and save.name==playerName and save.rivalName==rivalName)
      local allowed={}
      for _,id in ipairs(require("kanto_starters").pool(mode)) do allowed[id]=true end
      assert(#save.modData.kantoStarters==3)
      for _,id in ipairs(save.modData.kantoStarters) do
        assert(allowed[id],"duplicate or ineligible starter")
        allowed[id]=nil
      end
    else assert(not save.modData.kantoStarters) end
    return save
  end
  local randomRun=love.filesystem.getInfo("profiles-verified.txt")
  if not randomRun and love.filesystem.getInfo("story-verified.txt") then
    titleMenu()
    assert(#game.boot.profiles==2 and Saves.activeSlot("firered")=="slot2")
    local oldFile="saves/firered/slot1.lua"
    local old=assert(love.filesystem.read("legacy-reference.lua"))
    assert(love.filesystem.read(oldFile)==old)
    loadProfile(1)
    assert(game.session.name=="LEAF" and game.session.money==1234 and #game.session.party==0)
    waitFor("field quick save",function() return game:quickSaveAllowed() end,function() frames(2) end,300)
    game.session.money=1357
    game:keypressed("f1");game:keyreleased("f1")
    old=assert(love.filesystem.read(oldFile))
    assert(Saves.load().money==1357)
    game.session.money=123
    game:keypressed("f2");game:keyreleased("f2")
    assert(game.session.money==1357, "F2 reloaded another profile")
    goToTitle()
    loadProfile(2)
    assert(game.session.party[1].species==4 and game.session.map=="FR_OAKS_LAB")
    goToTitle()
    pickProfile(2)
    ui("dpdown");ui("a");ui("a") -- Cancel is the default.
    assert(#Saves.listSlots("firered")==2 and game.boot.picker.screen=="actions")
    ui("dpdown");ui("a")
    assert(game.boot.picker.screen=="confirm")
    ui("dpdown");ui("a")
    assert(#game.boot.profiles==1 and love.filesystem.read(oldFile)==old)
    ui("a")
    deleteSelected()
    assert(game.boot.phase=="menu" and not game.boot.hasContinue and Boot.menuItems(game.boot)[1]=="NEW GAME")
    assert(#Saves.listSlots("firered")==0 and not Saves.activeSlot("firered"))
    Saves.refreshSlotResolution("firered")
    assert(#Saves.listSlots("firered")==0, "Deleted backups must not reappear as profiles")
    -- A damaged checkpoint can still be removed from Continue.
    assert(love.filesystem.write("saves/firered/slot4.lua","incomplete"))
    Saves.refreshSlotResolution("firered")
    Boot.setHasContinue(game.boot,false)
    assert(#game.boot.profiles==1 and not game.boot.profiles[1].playable)
    pickProfile(1)
    ui("a") -- The unavailable trainer offers Back and Delete.
    assert(game.boot.picker.screen=="list")
    ui("a");deleteSelected()
    assert(not game.boot.hasContinue and not love.filesystem.getInfo("saves/firered/slot4.lua"))
    print("PASS cold restart, independent trainers, F1/F2 and confirmed deletion")
    newGameOptions()
    ui("a");ui("dpdown");ui("dpright");ui("b")
    assert(#Saves.listSlots("firered")==0)
    local save=startTrainer("all")
    assert(love.filesystem.write("all-starters.txt",table.concat(save.modData.kantoStarters,",")))
    print("PASS Skip Intro, both names, shrink animation and all-species starter draw")
    assert(love.filesystem.write("profiles-verified.txt","Profiles verified after restart"))
    love.event.quit(0)
    return
  end
  if not randomRun then
    local Stack=require("src.ui.game3.stack")
    local function ready()
      return game.boot and game.boot.phase=="menu" and not game.boot.fadeThen
        and not (game.boot.menuFade and game.boot.menuFade:fadeActive())
    end
    waitFor("title menu fade",ready,function() frames(2) end,100)
    love.math.setRandomSeed(1407)
    stick("lefty",1)
    ui("a")
    waitFor("Combat Lab editor",function() return game.kantoCombatLab.editing end,function() frames(2) end,100)
    assert(game.session.combatLab and game.session.map=="FR_COMBAT_LAB_1")
    assert(Stack.fullscreen(),"Lab setup must cover the field")
    local function taps(key,n) for i=1,n do ui(key) end end
    assert(game:saveGame()==false,"Saving in the Lab editor must be disabled")
    -- Choose a Lab-only player and assign a type passive and a compatible TM.
    stick("lefty",.2);stick("righty",1) -- drift and aim leave the selection alone
    stick("lefty",1,21);frames(25) -- hold for two rows, then center to stop repeating
    stick("lefty",1);ui("a");ui("a") -- player, species #004
    taps("rightshoulder",4);taps("dpright",3);stick("leftx",1);ui("a") -- #152 Chikorita
    stick("lefty",1);stick("leftx",1)
    ui("dpdown");ui("a");taps("leftshoulder",6);ui("a") -- first passive
    ui("dpdown");ui("a");ui("dpdown");ui("a") -- first held item
    ui("dpdown");ui("a");taps("leftshoulder",6);stick("lefty",1);ui("a") -- Attract (TM45)
    ui("b");taps("dpdown",2);ui("a") -- second enemy
    ui("a")
    for i=1,43 do game.kantoCombatLab.input("up") end -- first species in the grid
    taps("dpright",12);ui("a") -- #013 Weedle, Bug/Poison
    taps("dpdown",2);ui("a");ui("rightshoulder");ui("a") -- last of six passives
    ui("dpdown");ui("dpright") -- Boss AI
    taps("dpdown",8);ui("a");ui("rightshoulder");ui("a");ui("b") -- last move in slot 8
    ui("dpdown");ui("a") -- third enemy
    taps("dpdown",3);ui("dpleft");stick("leftx",-1);ui("b") -- Trainer -> Wild -> Passive
    taps("dpup",3);stick("lefty",-1) -- Arena
    for i=1,4 do
      ui("dpright")
      assert(game.session.map=="FR_COMBAT_LAB_"..(i%4+1))
    end
    ui("dpup");ui("a");ui("a") -- position, grab player
    assert(not Stack.fullscreen(),"Position fighters must show the arena")
    game:gamepadaxis(nil,"lefty",1);frames(30);game:gamepadaxis(nil,"lefty",0)
    ui("back") -- begin directly while positioning the player
    local s=assert(Stack.top().mod)
    local player=s.world.actors[1]
    assert(s.lab and #s.world.actors==4 and s.world.actors[3].labSkill=="gym")
    assert(player.species==152 and s.mon.level==26 and s.mon.item>0)
    assert(player.passiveName=="Clinging Growth" and player.moves[1]=="152:MOVE_ATTRACT",
      "Chikorita should be able to select its Grass passive and TM45")
    local startX,startY=player.x,player.y
    assert(startY>200 and player.moves[1] and s.world.library.moves[player.moves[1]].adaptation.species==152)
    local boss=s.world.actors[3]
    assert(boss.species==13 and boss.passiveName=="Venomous" and boss.moves[8]=="013:MOVE_STRING_SHOT")
    local equipped=0
    for _,move in pairs(boss.moves) do
      assert(move=="013:MOVE_POISON_STING" or move=="013:MOVE_STRING_SHOT")
      equipped=equipped+1
    end
    assert(equipped==2 and s.opponents[2].level==25 and game:saveGame()==false)
    print("PASS species-restricted player TM and passive, dual-type boss passive and two legal moves in eight slots")
    local target=s.world.actors[4]
    assert(target.labSkill=="passive" and target.hp>0 and not target.withdrawn)
    local beforeStep=s.world.beforeActorStep
    local passiveSteps,activeInputs=0,0
    s.world.beforeActorStep=function(actor,input,dt)
      if actor==target then
        assert(not next(input),"Passive enemy received a combat input")
        passiveSteps=passiveSteps+1
      elseif actor==boss and next(input) then
        activeInputs=activeInputs+1
      end
      beforeStep(actor,input,dt)
    end
    ui("leftshoulder");frames(30)
    waitFor("mixed enemy AI",function() return passiveSteps>=120 and activeInputs>0 end,function() frames(1) end,300)
    s.world.beforeActorStep=beforeStep
    print("PASS passive enemy received no inputs alongside an active boss")
    ui("start");local paused=s.world.time;frames(6);assert(s.world.time==paused);ui("start")
    ui("dpdown");paused=s.world.time;frames(5);assert(s.world.time==paused)
    ui("back");assert(game.kantoCombatLab.editing)
    ui("dpup");ui("b");ui("b") -- snap from Return to title to Begin live combat
    assert(game.kantoCombatLab.editing)
    ui("a");local retry=Stack.top().mod
    assert(retry.world~=s.world and retry.world.actors[1].hp==retry.world.actors[1].maxHP)
    assert(retry.lab.fighters[1].x==startX and retry.lab.fighters[1].y==startY)
    assert(retry.world.actors[4].labSkill=="passive")
    local sim=assert(love.filesystem.load("mods/kanto_field/kernel.lua"))().sim
    do
      local world=sim.new(retry.world.library)
      world.walls={}
      local attacker,defender=unpack(world.actors)
      attacker.x,attacker.y,defender.x,defender.y=32,64,64,64
      local key="004:MOVE_SCRATCH"
      local cast={id=1,key=key,dx=1,dy=0,facing=2}
      assert(sim.hit(world,attacker,defender,world.library.moves[key],64,64,cast))
      local slide=assert(defender.knockback)
      local frames=math.ceil(slide.duration*120)
      for _=1,frames do sim.step(world,slide.duration/frames,{[defender.id]={my=1}}) end
      local axis=slide.distance/math.sqrt(2)
      assert(math.abs(defender.x-64-axis)<.001 and math.abs(defender.y-64-axis)<.001,
        "Holding sideways should deflect the full shove by 45 degrees")
    end
    local function verifyFinalFaint(battle,actor)
      -- Stretch the cry past the visual hold even on a muted verification machine.
      local cryPlaying=battle.audio.cryPlaying
      local holdCry=true
      function battle.audio:cryPlaying() return holdCry or cryPlaying(self) end
      actor.hp=0
      sim.finishRound(battle.world)
      waitFor("faint animation",function() return battle.endAge>=.9 end,function() frames(1) end,500)
      assert(not game.kantoCombatLab.editing and actor.age>=.8 and battle.audio:state(actor).fainted)
      holdCry=false
      waitFor("editor after faint and cry",function() return game.kantoCombatLab.editing end,function() frames(2) end,900)
    end
    verifyFinalFaint(retry,retry.world.actors[1])
    taps("dpdown",3);ui("a");ui("a") -- reopen the player's species picker
    stick("leftx",1);ui("back") -- start with the confirmed species
    local group=Stack.top().mod
    assert(group.lab and group.world.actors[1].species==152)
    for i=2,3 do
      group.world.actors[i].hp=0
      sim.finishRound(group.world)
      frames(2)
      assert(not game.kantoCombatLab.editing and not group.world.winner)
    end
    verifyFinalFaint(group,group.world.actors[4])
    -- Remove every enemy and exercise a move in an empty arena.
    for i=1,3 do
      taps("dpdown",4);ui("a");ui("dpup");ui("dpup");ui("a")
    end
    ui("a");frames(10)
    local solo=Stack.top().mod
    assert(solo.world.practice and solo.world.actors[2].withdrawn)
    ui("leftshoulder");frames(40)
    local ids=require("src.core.game3.constants.firered.items").byName
    player=solo.world.actors[1]
    for i=1,2 do
      player.hp=math.floor(player.maxHP/2)
      local hp=player.hp
      ui("x");assert(player.hp>hp and solo.item==ids.ITEM_POTION,"Unlimited potion failed")
      waitFor("item cooldown",function()return solo.world.time>=solo.itemReady end,function()frames(5)end,180)
    end
    local count=0
    repeat
      assert(not Items.displayName(solo.item):lower():find("berry"))
      assert(not require("src.core.game3.battle.catching").isBall(solo.item))
      ui("dpdown");count=count+1
    until solo.item==ids.ITEM_POTION or count>20
    assert(count==15,"Unexpected Lab supply list")
    ui("start");ui("start") -- resume after cycling the item selector
    verifyFinalFaint(solo,player)
    print("PASS player, final group opponent and solo faints finish their animation and cry before editing")
    -- Reproduce a previous release's single flat checkpoint in this disposable identity.
    local Schema=require("src.core.game3.save_schema_firered")
    local legacy=Schema.newGame({name="LEAF",money=1234})
    local body=Saves.encode(Schema.toSaveTable(legacy))
    assert(love.filesystem.write("save_firered.lua",body))
    assert(love.filesystem.write("legacy-reference.lua",body))
    Saves.refreshSlotResolution("firered")
    ui("dpup");ui("a")
    assert(game.phase=="boot" and not game.session)
    print("PASS Combat Lab title entry, four arenas, species grid, group AI, pause and reset")
    waitFor("main menu after Lab",function()return game.boot.phase=="menu"end,function()ui("a")end,300)
  end
  titleMenu()
  if randomRun then
    assert(table.concat(Saves.load().modData.kantoStarters,",")==love.filesystem.read("all-starters.txt"))
    local Starters=require("kanto_starters")
    local function contains(mode,species)
      for _,id in ipairs(Starters.pool(mode)) do if id==species then return true end end
      return false
    end
    assert(contains("three",172) and not contains("three",25)) -- Pichu -> Pikachu -> Raichu
    assert(contains("all",132) and not contains("three",132)) -- Ditto
    assert(contains("all",133) and not contains("three",133)) -- Eevee has multiple two-stage paths
  else
    assert(#game.boot.profiles==1 and game.boot.profiles[1].name=="LEAF")
  end
  local session=startTrainer(randomRun and "three" or nil)
  assert(Saves.activeSlot("firered")=="slot2" and Saves.load().map==session.map)
  if randomRun then
    local wild=Saves.encode(session.modData.kantoWildShuffle)
    local expected=table.concat(session.modData.kantoStarters,",")
    goToTitle();loadProfile(2)
    session=game.session
    assert(table.concat(session.modData.kantoStarters,",")==expected)
    assert(require("src.core.game3.dex").nationalEnabled(session))
    assert(Saves.encode(session.modData.kantoWildShuffle)==wild, "Continue changed wild encounters")
  else
    assert(Saves.readSlotSource("firered","slot1")==love.filesystem.read("legacy-reference.lua"))
    print("PASS New Game saved the bedroom in a separate profile after legacy migration")
  end
  local speedOption=require("src.core.GameSpeed").optionKey(game:speedCategory())
  for _,trigger in ipairs({"triggerleft","triggerright"}) do
    local speed=game.options[speedOption]
    game:gamepadaxis(nil,trigger,1)
    frames(1)
    game:gamepadaxis(nil,trigger,0)
    assert(game.options[speedOption]==speed,"Default trigger changed field speed: "..trigger)
  end
  local Player=require("src.core.game3.player")
  local Map=require("src.core.game3.map")
  local Collision=require("src.core.game3.collision")
  local Message=require("src.ui.game3.message")
  local Choice=require("src.ui.game3.choice")
  local Field=require("src.core.game3.field")
  local Space=require("src.core.game3.scripting.space")
  local Naming=require("src.ui.game3.naming")
  local Stack=require("src.ui.game3.stack")
  local Flags=require("src.core.game3.scripting.flags")
  local function battle()
    for _,l in ipairs(Stack._layers) do if l.id=="kanto_field_battle" then return l.mod end end
  end
  local dirs={{"right",1,0},{"up",0,-1},{"down",0,1},{"left",-1,0}}
  local function direction(targetX,targetY)
    local queue={{Player.cellX,Player.cellY}}
    local seen={[Player.cellX..","..Player.cellY]=true}
    local at=1
    while at<=#queue do
      local row=queue[at]; at=at+1
      for _,d in ipairs(dirs) do
        local x,y=row[1]+d[2],row[2]+d[3]
        local key=x..","..y
        if not seen[key] and Collision.canEnter(game,x,y,{dir=d[1],fromX=row[1],fromY=row[2],elevation=Player.elevation}) then
          if x==targetX and y==targetY then return row[3] or d[1] end
          seen[key]=true
          queue[#queue+1]={x,y,row[3] or d[1]}
        end
      end
    end
  end
  local function step(key)
    local x,y=Player.cellX,Player.cellY
    game:keypressed(key)
    for i=1,26 do
      frames(1)
      if Player.moving or x~=Player.cellX or y~=Player.cellY then break end
    end
    game:keyreleased(key); frames(14)
  end
  local function walk(x,y)
    local start=Map.current
    for i=1,75 do
      if Map.current~=start or (Player.cellX==x and Player.cellY==y) then return end
      local key=direction(x,y)
      assert(key,"No path in "..start.." from "..Player.cellX..","..Player.cellY.." to "..x..","..y)
      step(key)
    end
    error("Walk timed out: "..Map.current.." at "..Player.cellX..","..Player.cellY.." to "..x..","..y)
  end
  frames(100)
  local StartMenu=require("src.ui.game3.start_menu")
  ui("start")
  assert(StartMenu.isOpen())
  local firstRow=StartMenu.cursor
  stick("lefty",1);assert(StartMenu.cursor~=firstRow)
  stick("lefty",-1);assert(StartMenu.cursor==firstRow)
  ui("b")
  walk(10,2)
  waitFor("bedroom stairs",function() return Map.current=="FR_PLAYERS_HOUSE_1F" end,function() step("left") end,15)
  frames(60);walk(4,8)
  waitFor("front door",function() return Map.current=="FR_PALLET_TOWN" end,function() step("down") end,15)
  frames(60);walk(12,1)
  local function dialogue()
    if Choice.isOpen() or Message.isOpen() then ui("a")
    else frames(3) end
  end
  waitFor("Oak escort to lab",function() return Map.current=="FR_OAKS_LAB" and Flags.getVar(Space.store,nil,0x4055)==2 and not Player.moving and not Field.isLocked() and not Space.vm:isRunning() and not Message.isOpen() end,dialogue,2500)
  print("PASS walked from bedroom to Oak's lab")
  frames(20)
  local ball=assert(require("src.core.game3.objects").find(7), "Charmander ball missing")
  walk(ball.cellX,ball.cellY+1)
  waitFor("settle at starter ball",function() return not Player.moving end,function() frames(1) end,120)
  game:keypressed("up")
  waitFor("face starter ball",function() return Player.facing=="up" end,function() frames(1) end,45)
  game:keyreleased("up"); frames(4)
  assert(Player.cellX==ball.cellX and Player.cellY==ball.cellY+1)
  local MonPic=require("src.ui.game3.mon_pic")
  local Pokemon=require("src.core.game3.pokemon")
  local selected=randomRun and session.modData.kantoStarters[3] or 4
  local sawPortrait,sawName=false,false
  ui("a")
  waitFor("choose starter",function()
    return session.party[1] and Flags.getVar(Space.store,nil,0x4055)==3 and not Field.isLocked() and not Space.vm:isRunning() and not Message.isOpen()
  end,function()
    if MonPic.isActive() then
      assert(MonPic.species==selected,"Starter portrait does not match the ball")
      sawPortrait=true
      if (Message.currentPage() or ""):find(Pokemon.name(selected),1,true) then sawName=true end
    end
    if Choice.isOpen() and session.party[1] then ui("b")
    elseif Naming.isOpen() then ui("start"); ui("a")
    else dialogue() end
  end,1800)
  assert(sawPortrait and (not randomRun or sawName),"Missing starter preview")
  assert(session.party[1].species==selected,"Selected species "..tostring(session.party[1].species))
  assert((session.modData.kantoStarterTrained==true)==(randomRun~=nil),"Unexpected starter training")
  waitFor("starter follower",require("src.world.game3.Follower").actor,function() frames(1) end,120)
  print("PASS received the selected starter",session.party[1].species)
  walk(10,6); walk(8,6)
  game:keypressed("down")
  for _=1,180 do frames(1); if Space.vm:isRunning() then break end end
  game:keyreleased("down")
  waitFor("first rival battle",battle,dialogue,1800)
  local s=assert(battle())
  assert(s.firstBattle and s.trainerId==326)
  waitFor("rival tutorial",function() return s.intro<=0 and not s.tutorial and not s.introPrompt and not s.transfer end,function() ui("a") end,1500)
  local a,b=s.world.actors[1],s.world.actors[2]
  if randomRun then
    local starters=session.modData.kantoStarters
    assert(s.foe.species==starters[2] and s.mon.species==starters[3])
    assert(s.world.library.bodies[tostring(a.species)] and s.world.library.bodies[tostring(b.species)])
    local library=s.world.library
    local loadout=assert(love.filesystem.load("mods/kanto_field/loadout.lua"))()(library)
    local party=require("src.core.game3.party")
    local expected={[63]="MOVE_CONFUSION",[129]="MOVE_TACKLE",[132]="MOVE_TRANSFORM",
      [187]="MOVE_TACKLE",[235]="MOVE_QUICK_ATTACK",[273]="MOVE_EXPLOSION",
      [280]="MOVE_CONFUSION",[360]="MOVE_COUNTER"}
    local function checkSlots(dex,slots)
      local damaging,matched=false,false
      for _,key in pairs(slots) do
        local tune=library.moves[key].adaptation
        damaging=damaging or (tune.kind~="self" and not tune.no_damage and (tune.damage or 0)>0)
          or tune.status=="counter_ready" or tune.status=="mirror_coat"
        matched=matched or key:match(":(MOVE_.+)$")==expected[dex]
      end
      assert(damaging or (dex==132 and #slots==1),"No damaging starter attack for "..dex)
      assert(not expected[dex] or matched,"Missing expected starter move for "..dex)
    end
    checkSlots(a.species,a.moves)
    checkSlots(b.species,b.moves)
    for _,id in ipairs(require("kanto_starters").pool("all")) do
      local fresh={modData={}}
      local _,_,mon=party.giveMon(fresh,id,5)
      local native=table.concat(mon.moves,",")
      loadout.trainStarter(fresh,mon)
      local dex=Pokemon.national(id)
      checkSlots(dex,loadout.equipped(fresh,mon))
      assert(table.concat(mon.moves,",")==native,"Starter training changed native moves")
      mon.kantoOriginalStarter=4
      checkSlots(dex,loadout.enemy(mon,326))
    end
    print("PASS level-five field attacks for randomized player and rival starters")
    assert(#(Runtime.errors or {})==0)
    game:gamepadpressed(nil,"back")
    waitFor("concede randomized practice battle",function() return s.outcome=="lose" end,function() frames(1) end,300)
    game:gamepadreleased(nil,"back")
    waitFor("leave randomized practice battle",function()
      return not battle() and not Field.isLocked() and not Space.vm:isRunning() and not Message.isOpen()
    end,function() ui("a") end,3000)
    assert(session.party[1].species==selected and session.map=="FR_OAKS_LAB")
    print("PASS randomized starter preview, grant, rival and practice battle concession after Continue")
    assert(love.filesystem.write("starters-verified.txt","Randomized starters verified"))
    love.event.quit(0)
    return
  end
  local hp=b.hp
  local cast
  local hit=false
  local function fight()
    local dx,dy=b.x-a.x,b.y-a.y
    local n=math.max(1,math.sqrt(dx*dx+dy*dy))
    game:gamepadaxis(nil,"rightx",dx/n); game:gamepadaxis(nil,"righty",dy/n)
    game:gamepadaxis(nil,"leftx",n>12 and dx/n or 0); game:gamepadaxis(nil,"lefty",n>12 and dy/n or 0)
    if a.attack then cast=a.attack; frames(1) else ui("leftshoulder") end
    hit=hit or (b.hp<hp and cast and cast.released)
  end
  waitFor("first rival battle result",function() return s.world.winner end,fight,12000)
  assert(hit,"A released player move must deal damage in the field battle")
  print("PASS gamepad Scratch dealt damage, first rival battle result",s.world.winner==1 and "win" or "loss")
  for _,axis in ipairs({"rightx","righty","leftx","lefty"}) do game:gamepadaxis(nil,axis,0) end
  waitFor("return to exploration",function() return not battle() and not Field.isLocked() and not Space.vm:isRunning() and not Message.isOpen() end,
    function() ui("a") end,3000)
  assert(game.session==session and game.phase=="field" and #(Runtime.errors or {})==0)
  assert(not package.loaded["src.import.RomImporter"] and not package.loaded["src.import.LauncherView"])
  print("PASS resumed exploration in "..session.map)
  -- Enter again with Continue available and compare the original slot byte-for-byte.
  assert(game:saveGame())
  local saveFile=require("src.core.SaveData").saveFilename()
  local saved=assert(love.filesystem.read(saveFile))
  game:returnToTitle({skipIntro=true})
  chooseTitle("COMBAT LAB")
  waitFor("saved-slot Lab entry",function()return game.kantoCombatLab.editing end,function()frames(2)end,100)
  assert(game:saveGame()==false)
  ui("dpup");ui("a");titleMenu()
  assert(love.filesystem.read(saveFile)==saved)
  loadProfile(2)
  waitFor("Continue after the Lab",function()return game.session and game.session.party[1] end,function()frames(2)end,200)
  assert(game.session.map==session.map and game.session.party[1].personality==session.party[1].personality)
  print("PASS existing story slot survived Combat Lab and Continue loaded the same starter")
  assert(love.filesystem.write("story-verified.txt","New Game, starter, first rival field battle and return\n"))
  love.event.quit(0)
end
