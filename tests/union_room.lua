-- Driver for union_room.py. Automated checks use disposable profiles.
return function(game)
  io.stdout:setvbuf("no")
  assert(love.filesystem.getIdentity():match("^kanto%-rush%-union%-"))
  assert(game.kantoMapPatches and game.kantoMapPatches.FR_OAKS_LAB)
  local seat = tonumber(os.getenv("KANTO_SEAT"))
  assert(seat == 1 or seat == 2)
  local names = {"RIVER", "SKY"}
  local name, other = names[seat], 3-seat
  local single=os.getenv("KANTO_SINGLE")=="1"
  local phase=os.getenv("KANTO_TRADE_PHASE") or "trade"
  local host=single and seat==1
  local exchange=os.getenv("KANTO_TEST_EXCHANGE").."/"
  local slot=other+9
  local function write(file,value)
    local f=assert(io.open(exchange..file,"w"))
    f:write(value)
    f:close()
  end
  local function read(file)
    local f=io.open(exchange..file,"r")
    if not f then return end
    local value=f:read("*a")
    f:close()
    return value
  end
  local Link = require("src.core.game3.link")
  local Client = require("src.online.Client")
  local Union = require("src.core.game3.link.union_room")
  local Plaza = require("src.core.game3.link.union_plaza_map")
  local Map = require("src.core.game3.map")
  local Player = require("src.core.game3.player")
  local Warp = require("src.core.game3.warp")
  local Message = require("src.ui.game3.message")
  local Choice = require("src.ui.game3.choice")
  local SaveMenu = require("src.ui.game3.save_menu")
  local tick
  local function wait(n)
    for _=1,n do
      if tick then tick() end
      coroutine.yield()
    end
  end
  local function tap(button)
    button=button or "a"
    game:gamepadpressed(nil,button)
    wait(1)
    game:gamepadreleased(nil,button)
    wait(5)
  end
  local function untilReady(label, ready, advance)
    local deadline = love.timer.getTime() + (host and 620 or 45)
    while not ready() do
      if game.kantoUnion and game.kantoUnion.error then
        if not host then error(game.kantoUnion.error) end
        -- Keep a manual host at the clerk so a delayed guest can still join.
        game.driverSpeed=1
        print(game.kantoUnion.error.." Press Enter to retry at the desk.")
        while true do wait(1) end
      end
      if love.timer.getTime() > deadline then
        error(table.concat({name, label, tostring(Map.current), Union.state,
          Client.state(), tostring(Link.connectError())}, " / "))
      end
      if advance then advance() else wait(1) end
    end
    print(name.." "..label)
  end

  local function identity(mon)
    return table.concat({mon.otId or 0,mon.otSecretId or 0,mon.personality},":")
  end
  local abort=read("abort")~=nil
  local function checkTrade(session)
    local received=assert(session.party[2])
    print(name,"received",received.name,received.nickname,received.level,received.otName,received.item)
    assert(not session.modData.kantoPendingTrade and #session.party==2)
    assert(identity(session.party[1])==read(name..".lead"),"Lead changed")
    if abort then
      assert(identity(received)==read(name..".id") and received.species==(seat==1 and 64 or 16))
      return
    end
    assert(received.species==(seat==1 and 16 or 65),"Wrong species after trade evolution")
    assert(received.nickname==(seat==1 and "GUST" or "SPOON"))
    assert(received.level==(seat==1 and 12 or 30))
    assert(identity(received)==read(names[other]..".id"),"Wrong individual")
    assert(received.otName==names[other] and received.item==(seat==1 and 139 or 0))
    local md=session.modData
    assert(md.kantoLearnedMoves[identity(received)] and not md.kantoLearnedMoves[read(name..".id")])
    assert(md.kantoExplicitLoadouts[identity(received)] and md.kantoLoadouts[identity(received)][2])
    assert(session.dex.seen[received.species])
  end
  local existing=phase=="play" and game:_hasContinueSave()
  if phase=="reload" or phase=="recover" or existing then
    game:_handleBootAction({action="continue"})
    game.driverSpeed=4
    print(name,"loaded map",game.session.map,game.phase)
    untilReady("Continue reached field",function()
      return game.phase=="field" and Map.current and not Warp.isBusy()
    end,function() tap("b") end)
    wait(40)
    assert(game.session.name==name and Map.current~=Plaza.MAP_ID,"Unsafe continue location")
    if phase=="reload" then
      local Saves=require("src.core.SaveData")
      local file=Saves.saveFilename(game.session.version)..".pretrade"
      local original=assert(Saves.decode(assert(Saves.persistenceFs().read(file))))
      assert(identity(original.party[2])==read(name..".id") and not original.modData.kantoPendingTrade)
      if seat==1 and not abort and read("rotated") then
        local previous=assert(Saves.persistenceFs().read(file..".prev"))
        assert(love.data.hash("sha256",previous)==read("rotated"))
      end
      print("PASS "..name.." pre-trade snapshot")
      checkTrade(game.session)
      print("PASS "..name.." cold Continue on "..Map.current)
      assert(love.filesystem.write("trade-verified","ok"))
      love.event.quit(0)
      return
    end
    if phase=="recover" then
      if seat==1 then checkTrade(game.session)
      else assert(game.session.modData.kantoPendingTrade and #game.session.party==1) end
    end
  else
    game:_handleBootAction({action="new_game",name=name,gender=seat-1,rivalName="BLUE"})
  end
  game.driverSpeed=4
  wait(240)
  local session = assert(game.session)
  assert(session.name == name)
  local Party = require("src.core.game3.party")
  if phase~="recover" and #session.party==0 then
    Party.giveMon(session, 25, 12, "")
    Party.giveMon(session, seat==1 and 64 or 16,seat==1 and 30 or 12,"")
    local offered=session.party[2]
    offered.nickname=seat==1 and "SPOON" or "GUST"
    if seat==2 then offered.item=139;offered.heldItem=139 end
    if phase~="play" then
      write(name..".lead",identity(session.party[1]))
      write(name..".id",identity(offered))
      local md=session.modData
      md.kantoLoadouts={[identity(offered)]={false,seat==1 and "064:MOVE_CONFUSION" or "016:MOVE_GUST",false,false}}
      md.kantoExplicitLoadouts={[identity(offered)]=true}
    end
  end
  local Flags = require("src.core.game3.scripting.flags")
  local Space = require("src.core.game3.scripting.space")
  if phase=="trade" and seat==1 then
    local function module(file)
      return assert(love.filesystem.load("mods/kanto_field/"..file..".lua"))()
    end
    local lib=module("library")
    for _,file in ipairs(lib.parts or {}) do
      for group,rows in pairs(module(file:sub(1,-5))) do
        for key,value in pairs(rows) do lib[group][key]=value end
      end
    end
    local loadout=module("loadout")(lib,module("native_move"))
    local check=module("union_validation")(lib)
    local offer=module("union_offer")(lib,loadout,check)
    local team=module("union_team")(check,loadout)
    local wire=require("src.link.Protocol")
    local json=require("src.link.Json")
    local text,why=offer.pack(session,2)
    assert(text,why)
    local recipient={party={},modData={}}
    assert(offer.read(text,recipient))
    assert(not offer.read(text,session))
    for _,mutate in ipairs({
      function(v) v.mon.hp=65535 end,
      function(v) v.mon.status="unknown" end,
      function(v) v.mon.personality=-1 end,
      function(v) v.mon.evs.hp=256 end,
      function(v) v.mon.extra=true end,
      function(v) v.slots[1]=v.slots[2] end,
      function(v) v.slots[1]="016:MOVE_GUST" end,
      function(v) v.history.stages["16"]=1 end,
      function(v) v.history.known.MOVE_UNKNOWN=true end,
      function(v) v.history.machines.MOVE_UNKNOWN=true end,
    }) do
      local data=json.decode(text)
      mutate(data)
      assert(not offer.read(wire.canonical(data),recipient))
    end
    local packed=team.pack(session)
    assert(#team.read(packed,{held=true})==2)
    local rows=json.decode(packed)
    rows[1]=rows[2]
    assert(not pcall(team.read,wire.canonical(rows),{}))
    rows=json.decode(packed)
    rows[1].moves[1]="064:MOVE_CONFUSION"
    assert(not pcall(team.read,wire.canonical(rows),{}))
    print("PASS offer and battle record validation")
  end
  local ids = require("src.ui.game3.screens").flags(session).IDS
  Flags.setFlag(Space.store, nil, assert(ids.SYS_POKEDEX_GET), true)
  Flags.setFlag(Space.store, nil, assert(ids.SYS_POKEMON_GET), true)

  -- Start at the Viridian 2F desk. Let the real clerk, save and warp scripts
  -- enter the plaza and send the join through the engine's online client.
  local center = "FR_VIRIDIAN_CITY_POKEMON_CENTER_2F"
  Map.load(nil, game, center, {x=6,y=4,facing="up"})
  session.x, session.y, session.facing = 6, 4, "up"
  Player.cellX, Player.cellY, Player.facing = 6, 4, "up"
  Player.targetX, Player.targetY, Player.px, Player.py = 6, 4, 96, 64
  wait(45)
  -- A post-trade Continue plays the Center's walk-away script on 2F.
  if Player.cellY>4 then
    game:keypressed("up")
    untilReady("returned to desk",function() return Player.targetY==4 end)
    game:keyreleased("up")
    wait(20)
  end
  if single and seat==2 then
    game.driverSpeed=1
    love.window.setTitle("Kanto Rush - SKY | Press Enter to talk to the clerk")
    while true do wait(1) end
  end
  if seat==1 then
    tap()
  else
    game:keypressed("return");wait(2);game:keyreleased("return")
  end
  untilReady("opened private desk",function() return game.kantoUnion end)
  local desk=game.kantoUnion
  assert(desk.stage=="menu")
  if phase~="play" then
    game.capturePath=love.filesystem.getSaveDirectory().."/desk.png"
    untilReady("captured desk",function() return love.filesystem.getInfo("desk.png") end)
  end
  local function privacy()
    assert(desk.stage=="privacy" and desk.privacy==1 and not desk.motion)
    local relay=os.getenv("KANTO_UNION_RELAY_ONLY")=="1" or (phase=="decline" and seat==2)
    if not relay then tap("dpdown") end
    tap()
  end
  if seat==1 then
    if phase~="play" then
      tap()
      tap("b")
      assert(desk.stage=="menu" and not desk.motion and not Link.online())
      tap()
      privacy()
      untilReady("first host invite",function() return desk.stage=="waiting" end)
      local first=desk.code
      tap("b")
      assert(desk.stage=="menu" and not Link.online())
      tap()
      privacy()
      untilReady("fresh invite",function() return desk.stage=="waiting" end)
      assert(desk.code~=first)
    else
      tap()
      if single then
        game.driverSpeed=1
        print("Choose relay only or allow direct P2P in the game window.")
        while desk.stage=="privacy" do wait(1) end
      else privacy() end
    end
    untilReady("hosting",function() return desk.stage=="waiting" end)
    assert(#desk.code==12)
    if host then print("Private invite "..desk.code) else write("invite",desk.code) end
  else
    tap("dpdown")
    tap()
    assert(desk.stage=="code")
    tap()
    assert(desk.code=="A")
    game.capturePath=love.filesystem.getSaveDirectory().."/entry.png"
    untilReady("captured keypad",function() return love.filesystem.getInfo("entry.png") end)
    tap("x")
    assert(desk.code=="")
    untilReady("invite available",function() return #(read("invite") or "")==12 end)
    for ch in read("invite"):lower():gmatch(".") do
      game:keypressed(ch);game:keyreleased(ch);wait(1)
    end
    assert(desk.code==read("invite"))
    game:keypressed("return");game:keyreleased("return")
    game.capturePath=love.filesystem.getSaveDirectory().."/privacy.png"
    untilReady("privacy disclosure",function() return love.filesystem.getInfo("privacy.png") end)
    tap("b")
    assert(desk.stage=="code" and not desk.motion and desk.code==read("invite"))
    tap("start")
    privacy()
  end
  if phase=="play" then
    game.driverSpeed=1
    love.window.setTitle("Kanto Rush - "..name.." | Union Room")
    while true do wait(1) end
  end
  if phase=="recover" then
    untilReady("resolved trade at desk",function()
      return desk.stage=="recovery" and desk.motion.trade.stage=="notice"
    end)
    local t=desk.motion.trade
    print(name,t.message,t.detail)
    assert(t.message==(seat==1 and "Trade resolved." or abort and "Trade cancelled." or "Trade complete!"))
    checkTrade(session)
    wait(120)
    Client.disconnect()
    love.event.quit(0)
    return
  end
  untilReady("route selected",function()return desk.stage=="enter" or desk.fallback=="ask" end)
  if desk.fallback=="ask" then
    assert(desk.pick==2 and not desk.motion.trade and Map.current==center)
    if phase=="trade" and seat==1 then
      game.capturePath=love.filesystem.getSaveDirectory().."/relay.png"
      untilReady("relay warning",function()return love.filesystem.getInfo("relay.png")end)
    end
    if phase=="decline" then assert(desk.motion.relayOnly) end
    if phase=="decline" and seat==2 then
      untilReady("other trainer agreed",function() return read("consent") end)
      wait(30)
      tap() -- Cancel is selected by default.
      assert(desk.stage=="menu" and not desk.motion and not Link.online())
    else
      tap("dpup")
      assert(desk.pick==1)
      tap()
      if phase=="decline" then
        assert(desk.fallback=="waiting" and desk.stage=="checking")
        write("consent","yes")
        local deadline=love.timer.getTime()+15
        while desk.stage~="error" do
          assert(desk.stage~="enter" and love.timer.getTime()<deadline)
          wait(1)
        end
      end
    end
  end
  if phase=="decline" then
    assert(Map.current==center and not desk.motion)
    write(name..".declined","ok")
    print("PASS "..name.." declined relay before admission")
    love.event.quit(0)
    return
  end
  untilReady("paired",function() return desk.stage=="enter" end)
  if os.getenv("KANTO_UNION_RELAY_ONLY")=="1" then
    assert(desk.motion.path=="relay" and not desk.fallback)
  end
  local motion=assert(desk.motion)
  local clock=love.timer.getTime
  local rec, lastSend, lastDisplay
  local moved, together, stopped = {}, 0, 0
  local function trace(kind, serial, x, y, face)
    local line=("%s %d %.6f %d %d %d\n"):format(kind,serial,clock(),x,y,face)
    assert(love.filesystem.append("motion.log",line))
  end
  tick=function()
    local serial
    rec,serial=motion.record,motion.display
    if motion.serial>0 and motion.serial~=lastSend then
      lastSend=motion.serial
      trace("send",lastSend,Player.moving and Player.targetX or Player.cellX,Player.moving and Player.targetY or Player.cellY,Union.FACE_DIR[Player.facing])
    end
    if not rec then return end
    if serial~=lastDisplay then
      lastDisplay=serial
      trace("draw",serial,rec.x,rec.y,rec.direction)
    end
    if rec.moving and (rec.px%16~=0 or rec.py%16~=0) then
      moved[rec.direction]=true
      if Player.moving then together=together+1 end
    elseif rec.y==17 and not rec.moving then
      stopped=stopped+1
    end
  end
  untilReady("entered "..Plaza.MAP_ID, function()
    return Map.current == Plaza.MAP_ID and Union.state == "main" and not Warp.isBusy()
  end, function()
    if Choice.active or SaveMenu.isOpen() or Message.isOpen() then tap() end
    wait(6)
  end)

  local function visible()
    local plaza, peer = Client.plaza(), Union.playerAt(slot)
    return Link.online() and plaza and plaza.you == seat + 9 and #plaza.members == 2
      and peer and not peer.gone and peer.online and (host or peer.name == names[other])
      and peer.id ~= Client.you().id and Union.vobjVisible(slot)
  end

  local function walk(key, axis, target)
    game:keypressed(key)
    local idle=0
    untilReady("walked "..key, function()
      return Player[axis] == target
    end,function()
      -- A background window can lose a held key on a focus change.
      idle=Player.moving and 0 or idle+1
      if idle==30 then
        game:keyreleased(key)
        game:keypressed(key)
        idle=0
      end
      wait(1)
    end)
    game:keyreleased(key)
    wait(20)
  end
  -- Use the same door and movement controls as a regular save.
  wait(30)
  assert(Player.cellX==(seat==1 and 11 or 13) and Player.cellY==23,"Entrance was not clear")
  walk("up","targetY",21)
  local outward=seat==1 and "left" or "right"
  local inward=seat==1 and "right" or "left"
  walk(outward,"targetX",seat==1 and 10 or 14)
  game.driverSpeed=1
  untilReady("sees "..names[other], function() return visible() and rec end)
  -- Only drive this controller. The other avatar must follow network data.
  write(name,"ready")
  untilReady("both clear",function() return read(names[other])=="ready" end)
  wait(45)
  walk("up","targetY",17)
  wait(25)
  walk(outward,"targetX",seat==1 and 9 or 15)
  walk("up","targetY",15)
  walk(inward,"targetX",seat==1 and 11 or 12)
  local peerX=seat==1 and 12 or 11
  untilReady("met face to face",function()
    return rec and motion.standing and not rec.moving and rec.x==peerX and rec.y==15
      and rec.direction==Union.FACE_DIR[outward] and Player.facing==inward
  end)
  assert(moved[2] and moved[3] and moved[4], "Missing vertical or horizontal remote animation")
  assert(stopped>=5 and together>=5, "Missing remote stop or simultaneous walking")
  print(name.." simultaneous frames "..together..", stopped frames "..stopped)
  local tag = require("src.ui.game3.link_tags").sources().byVobj[Union.vobjId(slot)]
  assert(tag and tag.near and tag.name == names[other], "Missing remote nameplate")
  wait(20)
  assert(visible() and Map.current == Plaza.MAP_ID and Union.state == "main")
  local peer = Union.playerAt(slot)
  game.capturePath = love.filesystem.getSaveDirectory().."/plaza.png"
  untilReady("captured plaza", function() return love.filesystem.getInfo("plaza.png") end)
  assert(visible())
  tap()
  untilReady("opened trainer menu",function() return motion.trade.stage=="talk" end)
  tap()
  untilReady("opened trainer prompt", function()
    return Union.partnerId == slot and (Message.isOpen() or Choice.active)
  end)
  write(name,"seen")
  print(("PASS %s (%s) sees %s (%s) in plaza %d"):format(
    name, Client.you().id, peer.name, peer.id, Client.plaza().instance))
  untilReady("peer confirmed", function() return read(names[other])=="seen" end)
  game.driverSpeed=1
  wait(60)
  tick=nil
  untilReady("finished greeting", function() return Union.state=="main" end,tap)
  local t=motion.trade
  local function stage(expected)
    untilReady("trade "..expected,function()
      if t.error or t.stage=="notice" and expected~="notice" then
        error(t.error or t.message.." "..t.detail)
      end
      return t.stage==expected
    end)
  end
  local function request()
    if seat==1 then
      tap();stage("talk");tap("dpdown");tap()
    else
      stage("request");tap("dpup");tap()
    end
    stage("party")
    tap("dpdown");tap()
    stage("review")
    assert(t.cursor==2,"Trade must default to Cancel")
  end
  wait(30)
  request()
  if seat==1 then
    game.capturePath=love.filesystem.getSaveDirectory().."/trade.png"
    untilReady("trade preview",function() return love.filesystem.getInfo("trade.png") end)
    tap()
  end
  stage("notice")
  assert(identity(session.party[2])==read(name..".id"))
  tap()
  write(name,"cancelled")
  untilReady("declined offer intact",function() return read(names[other])=="cancelled" end)
  wait(20)
  request()
  if phase=="trade" then
    local fs=require("src.core.SaveData").persistenceFs()
    local writeFile=fs.write
    if seat==2 then
      fs.write=function(path,...)
        if path:match("%.pretrade$") then return false end
        return writeFile(path,...)
      end
    end
    tap("dpup");tap()
    stage("notice")
    fs.write=writeFile
    if seat==2 then assert(t.message=="Save backup failed.") end
    assert(not session.modData.kantoPendingTrade and identity(session.party[2])==read(name..".id"))
    tap()
    if seat==1 then
      local name=require("src.core.SaveData").saveFilename(session.version)..".pretrade"
      local body=assert(fs.read(name))
      write("rotated",love.data.hash("sha256",body))
    end
    write(name,"backup")
    untilReady("backup failure leaves party intact",function() return read(names[other])=="backup" end)
    wait(20)
    request()
  end
  if (phase=="interrupt" and seat==1) or (abort and seat==2) then
    local send=Client.sendRaw
    function Client.sendRaw(msg)
      if msg.type=="kanto_trade" and msg.trade.op==(abort and "ready" or "commit") then
        print("Dropping trade message",msg.trade.op)
        Client.disconnect()
        return false
      end
      return send(msg)
    end
  elseif seat==2 then
    local save=game.saveGame
    function game:saveGame()
      if session.party[2] and identity(session.party[2])~=read(name..".id") then
        game.saveGame=save
        return false
      end
      return save(self)
    end
  end
  tap("dpup");tap()
  if phase=="interrupt" or abort then
    untilReady("simulated disconnect",function() return desk.lost end)
    love.event.quit(0)
    return
  end
  if seat==2 then stage("retry");tap() end
  stage("notice")
  print(name,t.message,t.detail)
  assert(t.message=="Trade complete!")
  checkTrade(session)
  tap()
  wait(20)
  local Protocol=require("src.link.Protocol")
  local Bag=require("src.core.game3.bag")
  local ID=require("src.core.game3.constants.firered.items").byName
  local function partyState()
    return Protocol.canonical({party=Protocol.packParty3(session.party),
      items={Bag.get(session.bag,ID.ITEM_POTION),Bag.get(session.bag,ID.ITEM_FULL_HEAL),Bag.get(session.bag,ID.ITEM_ETHER)},
      moves=session.modData.kantoLoadouts,learned=session.modData.kantoLearnedMoves})
  end
  local before=partyState()
  local function capture(file)
    game.capturePath=love.filesystem.getSaveDirectory().."/"..file
    untilReady(file,function()return love.filesystem.getInfo(file)end)
  end
  local function challenge(sender,accept)
    local custom=sender==1
    write(name,"battle"..sender)
    untilReady("both available",function()return read(names[other])=="battle"..sender end)
    wait(18)
    if seat==sender then
      tap();stage("talk");tap("dpdown");tap("dpdown");tap()
      stage("rules")
      assert(t.rules=="010")
      if not accept then
        tap("b");stage("talk");assert(t.cursor==3)
        tap();stage("rules")
      end
      if custom then
        tap();tap("dpdown");tap("dpleft");tap("dpdown");tap("dpright")
        assert(t.rules=="101")
        if not accept then capture("rules.png") end
        tap("dpdown")
      else tap("dpup") end
      assert(t.cursor==4)
      tap()
    else
      stage("request")
      assert(t.cursor==2 and t.challenge and t.rules==(custom and "101" or "010"))
      if not accept then capture("request.png") end
      if accept then tap("dpup") end
      tap()
    end
  end
  challenge(1,false)
  stage("notice")
  assert(t.message=="Battle cancelled.")
  tap()
  local raw=Client.sendRaw
  local dropped=0
  function Client.sendRaw(msg)
    if msg.type=="kanto_inputs" and msg.inputs and dropped<3 and msg.inputs.first>3 then
      dropped=dropped+1
      return true
    end
    return raw(msg)
  end
  challenge(2,true)
  stage("battle")
  local jitter=read("jitter")~=nil
  local function impair(match)
    if not jitter then return end
    local update=match.update
    local frame,queue=0,{}
    match.update=function(dt,packet)
      frame=frame+1
      if packet and frame%11~=0 then
        -- Delay windows by 3-7 updates and occasionally skip one. A newer
        -- window may arrive first, just as it can on an unordered channel.
        queue[#queue+1]={due=frame+3+(frame*3+seat)%5,packet=packet}
      end
      local arrived
      for i=#queue,1,-1 do
        if queue[i].due<=frame then
          arrived=arrived or queue[i].packet
          table.remove(queue,i)
        end
      end
      return update(dt,arrived)
    end
  end
  local m=t.match
  if read("drop-direct") then
    assert(motion.direct,"This test requires initial P2P")
    untilReady("lost P2P",function()return desk.fallback=="ask" end)
    local stopped=m.tick
    wait(30)
    assert(t.stage=="battle" and desk.pick==2 and m.tick==stopped)
    tap("dpup");tap()
    untilReady("resumed by consent",function()return not desk.fallback and motion.path=="relay" end)
  end
  impair(m)
  local state=m.state
  local actors=state.world.actors
  local river=seat==1 and m.seat or 3-m.seat
  local sky=3-river
  local toward=m.seat==1 and "right" or "left"
  print(name,"simulation side",m.seat)
  assert(identity(state.sides[river].team[2])==read("SKY.id") and identity(state.sides[sky].team[2])==read("RIVER.id"))
  assert(not state.sides[1].kit and not state.sides[2].kit)
  assert(state.sides[river].team[2].item>0 and state.sides[sky].team[2].level==30)
  assert(actors[1].species==25 and actors[2].species==25)
  untilReady("countdown",function() return m.tick>=370 or t.stage~="battle" end)
  assert(t.stage=="battle",t.message)
  if seat==1 then tap("y") else game:keypressed("tab");wait(4);game:keyreleased("tab") end
  untilReady("both switched",function()
    if t.stage~="battle" then error(t.message) end
    return actors[river].species==16 and actors[sky].species==65
  end)
  print(name,"loadouts",actors[1].moves[2],actors[2].moves[2])
  assert(t.fieldViewOptions and Union.onUnionRoomMap())
  local shown=assert(m.display)
  assert(m.hud.world.actors[1]==shown.world.actors[m.seat] and m.hud.world.actors[2]==shown.world.actors[3-m.seat])
  assert(m.hud.mon==shown.sides[m.seat].team[2] and m.hud.foe==shown.sides[3-m.seat].team[2])
  wait(12)
  game.capturePath=love.filesystem.getSaveDirectory().."/battle.png"
  untilReady("battle HUD",function()return love.filesystem.getInfo("battle.png")end)
  local pressedAt,initialX=love.timer.getTime(),actors[m.seat].x
  local visible,confirmed
  game:keypressed(toward)
  untilReady("moved together",function()
    local ms=1000*(love.timer.getTime()-pressedAt)
    if not visible and (m.preview or shown.world.actors[m.seat]).x~=initialX then visible=ms end
    if not confirmed and actors[m.seat].x~=initialX then confirmed=ms end
    if m.preview and not (actors[3-m.seat].dodge or m.preview.dodge) then
      local dx,dy=m.preview.x-shown.world.actors[3-m.seat].x,m.preview.y-shown.world.actors[3-m.seat].y
      assert(dx*dx+dy*dy>=(m.preview.r+actors[3-m.seat].r)^2-.01,"Predicted walk overlapped foe")
    end
    return visible and confirmed and actors[2].x-actors[1].x<32
  end)
  print(("%s movement response %.1f ms, confirmed %.1f ms"):format(name,visible,confirmed))
  assert(visible<=confirmed)
  game:keyreleased(toward)
  local attempted=false
  untilReady("battle result",function() return t.stage=="notice" end,function()
    -- Confusion has a short reach. Walk back into range after knockback
    -- instead of relying on delayed key releases to overshoot the target.
    if seat==2 and actors[2].x-actors[1].x>34 then
      game:keypressed(toward)
      wait(6)
      game:keyreleased(toward)
    elseif not attempted or seat==2 then tap("rightshoulder");attempted=true end
    wait(10)
  end)
  print(name,"battle",t.message,t.detail,m.tick,m.reason)
  assert(not t.fieldViewOptions and Union.onUnionRoomMap())
  assert(m.winner==sky and m.reason=="knockout" and t.message==(seat==2 and "You won!" or "SKY won!"))
  assert(state.sides[river].team[1].hp<=0 and state.sides[river].team[2].hp<=0)
  assert(before==partyState(),"Battle affected the real party")
  assert(love.filesystem.getInfo("battle.png") and dropped==3)
  Client.sendRaw=raw
  tap();wait(30)
  -- Exercise full parties in the disposable games. The extra reserves are
  -- never written to disk. Continue below still expects the two traded teams.
  for _,dex in ipairs({1,9,7,133}) do Party.giveMon(session,dex,dex==9 and 80 or 14,"") end
  assert(#session.party==6)
  local Pokemon=require("src.core.game3.pokemon")
  local trained=session.party[6]
  trained.evs={spa=252,spe=253,atk=5}
  Pokemon.applyStats(trained)
  trained.hp=1
  before=partyState()
  challenge(1,true)
  stage("battle")
  local rematch=t.match
  impair(rematch)
  assert(rematch.digest~=m.digest and rematch.state.team[2].hp>0)
  local battle=rematch.state
  assert(#battle.team==6 and #battle.opponents==6)
  for _,sim in ipairs({battle,rematch.display}) do
    for _,side in ipairs(sim.sides) do
      assert(#side.kit==3 and side.index==1)
      for _,mon in ipairs(side.team) do
        assert(mon.level==50 and mon.hp==mon.maxHp and mon.item==0 and not mon.heldItem)
      end
      local evolved,basic=side.team[4],side.team[5]
      assert(evolved.species==9 and basic.species==7 and evolved.maxHp>basic.maxHp)
      local scaled=side.team[6]
      assert(scaled.evs.spa==126 and scaled.evs.spe==126 and scaled.evs.atk==2)
      local st=Pokemon.calcStats(scaled.species,50,scaled.ivs,{spa=126,spe=126,atk=2},scaled.personality)
      assert(scaled.spAtk==st.spAtk and scaled.speed==st.speed and scaled.maxHp==st.maxHp)
    end
  end
  untilReady("rematch countdown",function()return rematch.tick>=370 end)
  capture("kit.png")
  tap("x") -- No HP missing, keep the Potion.
  tap("dpup")
  untilReady("both selected Ether",function()
    return battle.sides[1].index==3 and battle.sides[2].index==3
  end)
  tap("dpleft")
  untilReady("last reserves selected",function()
    return battle.sides[1].selected==6 and battle.sides[2].selected==6
  end)
  -- A held-up remote packet must not prevent local feedback, or let it
  -- spend stamina, release a move or alter the agreed actor.
  local mine=battle.world.actors[rematch.seat]
  local startX,sp,nextCast=mine.x,mine.stamina,battle.world.nextAttack
  local c={mx=1,my=0,ax=0,ay=0,cycle=0,dodge=true,held={}}
  local roll=battle.predict({c,c,c,c,c,c},1,6)
  assert(roll.dodge and roll.x>startX and not mine.dodge and mine.x==startX)
  c.dodge,c.slot=false,1
  local windup=battle.predict({c},1,1)
  assert(windup.attack and not windup.attack.released and not mine.attack)
  assert(battle.world.nextAttack==nextCast and mine.stamina==sp)
  -- Toggle lock without moving either fighter. Measure both the locally
  -- displayed response and the time until the shared simulation catches up.
  local localTimes,sharedTimes={},{}
  for i=1,6 do
    local at,previous=love.timer.getTime(),mine.lockTarget
    game:keypressed("q")
    wait(1)
    game:keyreleased("q")
    untilReady("aim response",function()
      return (rematch.preview or rematch.display.world.actors[rematch.seat]).lockTarget~=previous
    end)
    localTimes[i]=(love.timer.getTime()-at)*1000
    untilReady("aim confirmed",function() return mine.lockTarget~=previous end)
    sharedTimes[i]=(love.timer.getTime()-at)*1000
    wait(3)
  end
  table.sort(localTimes)
  table.sort(sharedTimes)
  print(("%s median lock toggle %.1f ms, confirmed %.1f ms (6 presses)"):format(name,
    (localTimes[3]+localTimes[4])/2,(sharedTimes[3]+sharedTimes[4])/2))
  -- Either client can finish the six round trips much earlier. Spend the
  -- Ether right after our own roll, before normal stamina recovery.
  tap("a")
  untilReady("local dodge",function()return mine.stamina<100 end)
  if seat==1 then tap("x") else game:keypressed("x");wait(3);game:keyreleased("x") end
  untilReady("both used Ether",function()
    assert(t.stage=="battle",t.message)
    return #battle.sides[1].kit==2 and #battle.sides[2].kit==2
  end)
  assert(battle.sides[1].index==1 and battle.sides[2].index==1)
  wait(40)
  local function attack()
    game:keypressed("1");wait(3);game:keyreleased("1");wait(8)
  end
  untilReady("both attacked",function()
    local cast={}
    for _,e in ipairs(battle.world.events) do if e.kind=="cast" then cast[e.actor]=true end end
    return cast[1] and cast[2]
  end,attack)
  if seat==1 then game:keypressed("r") end
  stage("notice")
  if seat==1 then game:keyreleased("r") end
  assert(m.rollback and rematch.rollback,"Rollback disabled")
  print(name,"battle transport",motion.direct and "direct" or "relay","rtt",motion.rtt,
    "loss",motion.loss,"buffer",rematch.buffer,"window",rematch.window,
    "corrections",m.rollback.count+rematch.rollback.count,"depth",math.max(m.rollback.deepest,rematch.rollback.deepest))
  if jitter then
    assert(rematch.buffer>0 and rematch.window>=6)
    assert(m.rollback.count+rematch.rollback.count>0)
    assert(math.max(m.rollback.peak,rematch.rollback.peak)<=16)
  end
  assert(session.party[4].level==80 and trained.evs.spa==252 and trained.hp==1)
  assert(rematch.reason=="forfeit" and rematch.winner==(seat==2 and rematch.seat or 3-rematch.seat),t.message)
  assert(before==partyState())
  tap();wait(24)
  challenge(2,true)
  stage("battle")
  local mismatch=t.match
  if seat==2 then mismatch.state.world.actors[1].hp=1 end
  stage("notice")
  assert(not mismatch.winner and (t.message=="Battle out of sync." or t.message=="Battle cancelled."),t.message)
  assert(before==partyState())
  for slot=6,3,-1 do table.remove(session.party,slot) end
  print("PASS "..name.." Union battle: both parties unchanged")
  tap();wait(30)
  if seat==2 then
    game:keypressed("down")
    untilReady("at exit",function() return Player.cellY>=23 or Message.isOpen() end)
    game:keyreleased("down")
    game:keypressed("down");wait(20);game:keyreleased("down")
    untilReady("back in Center",function() return Map.current==center and not Warp.isBusy() end,
      function() if Message.isOpen() or Choice.active then tap() else wait(2) end end)
    assert(not game.kantoUnion and not Link.online())
  else
    untilReady("guest disconnected",function() return desk.lost end)
    assert(not Union.vobjVisible(slot))
  end
  Client.disconnect()
  love.event.quit(0)
end
