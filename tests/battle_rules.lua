-- ROM-backed regression for the southern Route 6 trainer and combat rules.
return function(game)
  assert(love.filesystem.getIdentity():match("^kanto%-rush%-verify%-"))
  io.stdout:setvbuf("no")
  love.math.setRandomSeed(146)
  local function module(name)
    return assert(love.filesystem.load("mods/kanto_field/"..name..".lua"))()
  end
  local S,ground,damage=module("kernel").sim,module("ground"),module("damage")
  local Pokemon=require("src.core.game3.pokemon")
  local State=require("src.core.game3.battle.state")
  local pace=damage.walkSpeed
  local function individual(id,level,iv,ev,personality)
    return State.makeBattler({species=Pokemon.speciesFromNational(id),level=level,
      personality=personality or 25,ivs={spe=iv or 15},evs={spe=ev or 0}},"player").mon
  end
  for id=1,251 do
    local mon=individual(id,1)
    local low,high=mon.speed,individual(id,100).speed
    local minimum=pace(mon)
    mon.speed=low-1
    assert(pace(mon)==minimum)
    local previous,gain=minimum,math.huge
    for q=low+1,high do
      mon.speed=q
      local nextPace=pace(mon)
      assert(nextPace>previous and nextPace-previous<gain)
      previous,gain=nextPace,nextPace-previous
    end
    mon.speed=high+1
    assert(pace(mon)==previous and math.abs(previous-2*minimum)<1e-8)
  end
  -- Neutral examples from the 5x preview. The live stat, including training
  -- and nature, determines progress within the same species.
  local function speed(id,level) return pace(individual(id,level))/16 end
  assert(math.abs(speed(79,1)-1.5)<1e-8 and math.abs(speed(79,100)-3)<1e-8)
  assert(math.abs(speed(4,25)-3.394014085)<1e-8)
  assert(speed(78,7)<3 and speed(78,8)>3 and math.abs(speed(78,25)-3.799580386)<1e-8)
  assert(pace(individual(4,25,0,0,2))<pace(individual(4,25)))
  assert(pace(individual(4,25,31,252,10))>pace(individual(4,25)))
  for _,level in ipairs({1,10,25,50,100}) do
    print(("Lv. %d tiles/s  Slowpoke %.2f  Wartortle %.2f  Charmander %.2f  Pikachu %.2f  Rapidash %.2f  Electrode %.2f"):format(
      level,speed(79,level),speed(8,level),speed(4,level),speed(25,level),speed(78,level),speed(101,level)))
  end

  local Schema=require("src.core.game3.save_schema_firered")
  local session=Schema.newGame({name="LEAF",gender=1})
  require("src.mods.Runtime").emit("save.created",{game=game,save=session})
  assert(require("src.core.game3.party").giveMon(session,8,26))
  session.map,session.x,session.y,session.facing="FR_ROUTE_6",12,33,"right"
  game:_enterField(session,"continue")
  local function frames(n) for _=1,n do coroutine.yield() end end
  game.driverSpeed=6;frames(45)
  local Stack=require("src.ui.game3.stack")
  local s
  for i=1,720 do
    if i%12==1 then game:gamepadpressed(nil,"a") end
    if i%12==2 then game:gamepadreleased(nil,"a") end
    frames(1)
    if Stack.top() and Stack.top().id=="kanto_field_battle" then s=Stack.top().mod;break end
  end
  assert(s and s.trainerId==146 and s.opponents[2].species==20 and s.opponents[2].level==16)
  local w,stage=s.world,s.ground
  local a,b=w.actors[1],w.actors[2]
  assert(s.walkSpeed==pace(a.battler.mon) and b.walkSpeed==pace(b.battler.mon))
  -- Check the actual Battle Options toggle and awards with a fresh profile.
  do
    local save=Schema.newGame({name="LEAF",gender=1})
    local options={}
    local ctx={game={options=options,session=save},options=options,session=save}
    require("src.core.game3.options").bind(save,options)
    local share
    for _,row in ipairs(require("src.ui.game3.option_rows").build(ctx)) do
      if row.id=="kantoExpShare" then share=row end
    end
    local party=require("src.core.game3.party")
    assert(party.giveMon(save,4,25) and party.giveMon(save,7,25))
    local lead,bench=save.party[1],save.party[2]
    local award=module("experience")
    local loadout=module("loadout")(w.library,module("native_move"))
    local function checkAward(label,benchEarns)
      assert(share.value(ctx)==label)
      local before,resting=lead.exp,bench.exp
      award({game=ctx.game,team=save.party,teamSlots={1,2},slot=1,mon=lead,
        participants={[1]=true},foe={species=19,level=5},fighters={},keepLoadouts={}},w.library,loadout)
      assert(lead.exp>before and (bench.exp>resting)==benchEarns)
    end
    checkAward("OFF",false)
    assert(share.step(ctx,1))
    checkAward("ON",true)
    assert(Schema.fromSaveTable(Schema.toSaveTable(save)).options.kantoExpShare==true)
    assert(share.step(ctx,-1))
    checkAward("OFF",false)
    bench.item=require("src.core.game3.constants.firered.items").byName.ITEM_EXP_SHARE
    checkAward("OFF",true)
    print("PASS Party EXP Share defaults off, toggles both ways and respects held Exp. Share")
  end
  local function checkPath()
    local path=assert(b.spawnPath)
    assert(path[1].x==a.x and path[1].y==a.y and path[#path].x==b.x and path[#path].y==b.y)
    for i=2,#path do
      local p,q=path[i-1],path[i]
      assert(not ground.walkBlocked(w,p.x,p.y,q.x-p.x,q.y-p.y,a.r,S))
    end
    assert(not ground.walkBlocked(w,b.x,b.y,0,0,b.r,S))
  end
  checkPath()
  for i=1,360 do if not s.transfer then break end;frames(1) end
  assert(not s.transfer)
  -- A mid-battle level-up refreshes movement before the next opponent arrives.
  local before=s.walkSpeed
  s.mon.level=28
  Pokemon.applyStats(s.mon)
  s.leveledSlots={[s.slot]=true}
  s.rewardFlow.afterRewards(function()end)
  assert(s.walkSpeed>before and s.walkSpeed==pace(s.mon) and a.walkSpeed==s.walkSpeed)
  -- Measure one second of unobstructed walking, then apply the Thunder Badge.
  local track=S.new(w.library)
  track.walls={}
  local runner=track.actors[1]
  S.setSpecies(track,runner,78)
  damage.bind(runner,individual(78,25))
  runner.x,runner.y=24,24
  damage.refreshWalkSpeed({world=track},runner)
  for _=1,120 do S.stepControl(track,runner,{mx=1},1/120) end
  assert(math.abs((runner.x-24)/16-3.799580386)<1e-8)
  runner.fieldBadges={badges={[3]=true}}
  damage.refreshWalkSpeed({world=track},runner)
  assert(runner.walkSpeed==pace(runner.battler.mon)*1.1)
  print("PASS 5x walking curve for 251 species, level-up, travel and badge")
  S.setSpecies(w,b,20)
  for _,x in ipairs({9,10,11,12,13}) do
    a.x,a.y=(x+.5)*16-stage.ox,33.5*16-stage.oy
    assert(ground.placeSendOut(stage,w,b,stage.rival,a,S))
    checkPath()
  end
  -- The strip under the eastern fence has several open cells on row 35.
  -- Give its middle cell the best possible score, with the lead on the road.
  a.x,a.y=11.5*16-stage.ox,32.5*16-stage.oy
  local px,py=15.5*16-stage.ox,35.5*16-stage.oy
  assert(not ground.walkBlocked(w,px,py,0,0,b.r,S))
  local pocket={x=px-24,y=py,dx=1,dy=0,gap=24}
  assert(ground.placeReplacement(stage,w,b,a,S,pocket,a))
  checkPath()
  assert(b.x~=px or b.y~=py)
  -- A multi-exit enclosure is locally passable. Put the preferred landing
  -- inside it, then seal off the remaining floor to test failure handling.
  local arena=S.new(w.library)
  local floor={columns=12,rows=8,passable={}}
  for i=0,95 do floor.passable[i]=true end
  arena.w,arena.h,arena.solidBodies=192,128,{}
  arena.walls={{x=80,y=0,w=16,h=128}}
  local lead,rat=arena.actors[1],arena.actors[2]
  S.setSpecies(arena,lead,8);S.setSpecies(arena,rat,20)
  lead.x,lead.y=40,56
  local trainer={x=168,y=56,r=6}
  assert(ground.placeSendOut(floor,arena,rat,trainer,lead,S) and rat.x<80)
  arena.walls[2]={x=0,y=0,w=80,h=128}
  assert(not ground.placeSendOut(floor,arena,rat,trainer,lead,S))
  print("PASS Route 6 opening, Raticate replacements and sealed landing fallback")

  -- Drive the actual encounter hooks, synchronizing the release tick.
  S.setSpecies(w,b,21)
  local impact=module("impact")
  local terrain,bodies=w.walls,w.solidBodies
  local dt=1/120
  s.cut,s.intro,s.introPrompt=nil,0,nil
  w.walls,w.solidBodies={},{}
  local function reset(gap)
    a.x,a.y=200-stage.ox,536-stage.oy
    b.x,b.y=a.x+gap,a.y
    for _,actor in ipairs({a,b}) do
      actor.invulnerable,actor.hurt,actor.dodgeRecovery=0,0,0
      actor.attack,actor.knockback,actor.lockTarget=nil,nil,nil
      actor.cooldowns,actor.stamina,actor.staminaDelay={},100,0
      actor.manualAim=true
    end
    w.walls,w.projectiles,s.hitLag,s.hitFeedback={},{},0,nil
    s.vfx.trauma=0
  end
  local function cast(actor,key,dir)
    assert(S.attack(w,actor,key,actor.x+dir*100,actor.y+actor.emitterY,{}),key)
    local c=actor.attack
    c.age=c.release
    return c
  end
  local function windup(actor,key,dir,remaining,rate)
    local c=cast(actor,key,dir)
    -- Leave this much combat time to release after the next simulation tick.
    c.startupRate=rate
    c.age=c.release-(remaining+dt)*(rate or 1)
    return c
  end
  local hp1,hp2=a.hp,b.hp
  S.setSpecies(w,a,4)
  for _,reverse in ipairs({false,true}) do
    reset(24)
    -- 40 vs 80 qualifies exactly, independent of cast order.
    if reverse then cast(b,"021:MOVE_DRILL_PECK",-1) end
    cast(a,"004:MOVE_SCRATCH",1)
    if not reverse then cast(b,"021:MOVE_DRILL_PECK",-1) end
    S.step(w,dt,{})
    assert(s.hitLag==.22 and not a.attack and not b.attack and a.hp==hp1 and b.hp==hp2)
  end
  -- Test the inclusive boundary with normal and Quick Claw startup.
  for _,rate in ipairs({1,1.5}) do
    reset(24)
    local pending=windup(a,"004:MOVE_SCRATCH",1,.05,rate)
    local incoming=cast(b,"021:MOVE_DRILL_PECK",-1)
    S.step(w,dt,{})
    assert(s.hitLag==.22 and not a.attack and not b.attack and a.hp==hp1 and b.hp==hp2)
    assert(incoming.released and not pending.released and not pending.hadHit)
    assert(a.stamina==100-pending.staminaPaid*.5 and b.stamina==100-incoming.staminaPaid*.5)
    assert(impact.clashPose(s,a).attack.age==pending.release)
    -- Outside body range, the active strike can persist into the next tick.
    reset(42)
    incoming=cast(a,"004:MOVE_SCRATCH",1)
    pending=windup(b,"021:MOVE_DRILL_PECK",-1,.0501,rate)
    S.step(w,dt,{})
    assert(s.hitLag==0 and a.attack==incoming and b.attack==pending and not pending.released)
    S.step(w,dt,{})
    assert(s.hitLag==.22 and not a.attack and not b.attack and not pending.released)
  end
  reset(22)
  windup(a,"004:MOVE_SCRATCH",1,.01)
  windup(b,"021:MOVE_DRILL_PECK",-1,.02)
  S.step(w,dt,{})
  assert(s.hitLag==0 and not a.attack.released and not b.attack.released and a.hp==hp1 and b.hp==hp2)
  S.setSpecies(w,a,8)
  -- An out-of-band windup cannot win or lose a breakthrough before release.
  reset(42)
  cast(a,"008:MOVE_TACKLE",1)
  windup(b,"021:MOVE_DRILL_PECK",-1,.03)
  S.step(w,dt,{})
  assert(s.hitLag==0 and a.attack and b.attack)
  reset(64)
  cast(a,"008:MOVE_BITE",1)
  windup(b,"021:MOVE_PECK",-1,.02)
  S.step(w,dt,{})
  assert(s.hitLag==0 and a.attack and b.attack)
  reset(42)
  windup(a,"008:MOVE_WATER_GUN",1,.03)
  cast(b,"021:MOVE_PECK",-1)
  S.step(w,dt,{})
  assert(s.hitLag==0 and not a.attack.released and b.attack and #w.projectiles==0)
  print("PASS 50 ms melee grace, accelerated windup, power and reach limits")
  reset(22)
  local left=cast(a,"008:MOVE_BITE",1)
  local right=cast(b,"021:MOVE_PECK",-1)
  local cooldown=a.cooldowns[left.key]
  S.step(w,dt,{})
  assert(not a.attack and not b.attack and a.hp==hp1 and b.hp==hp2)
  assert(s.hitLag==.22 and s.hitFeedback.clash and s.vfx.trauma>=.9)
  assert(left.staminaPaid>10 and a.stamina==100-left.staminaPaid*.5 and b.stamina==100-right.staminaPaid*.5)
  assert(a.staminaDelay>0 and math.abs(a.cooldowns[left.key]-cooldown+dt)<1e-6)
  assert(not S.dodge(w,a,1,0))
  local x1,x2,time=a.x,b.x,w.time
  local pose1,flash1=impact.clashPose(s,a)
  local pose2,flash2=impact.clashPose(s,b)
  assert(pose1.attack==left and pose2.attack==right and flash1>=.8 and flash1==flash2)
  s.update(.11)
  local _,fading=impact.clashPose(s,a)
  assert(fading>0 and fading<flash1 and s.hitLag==.11)
  s.update(.11)
  assert(s.hitLag==0 and w.time==time and a.x==x1 and b.x==x2)
  assert(impact.clashPose(s,a)==a and impact.clashPose(s,b)==b)
  S.step(w,dt,{})
  assert(a.x<x1 and a.x>x1-8 and b.x>x2 and b.x<x2+8)
  for _=2,15 do S.step(w,dt,{}) end
  assert(math.abs(x1-a.x-8)<1e-6 and math.abs(b.x-x2-8)<1e-6)
  assert(not a.knockback and not b.knockback and a.dodgeRecovery>0 and b.dodgeRecovery>0)
  reset(22)
  cast(a,"008:MOVE_BITE",1)
  cast(b,"021:MOVE_PECK",-1)
  S.step(w,dt,{})
  x1,x2=a.x,b.x
  w.walls={{x=x1-a.r-5,y=a.y-20,w=2,h=40}}
  s.update(.22)
  for _=1,15 do S.step(w,dt,{}) end
  assert(math.abs(x1-a.x-3)<.01 and math.abs(b.x-x2-8)<1e-6)
  assert(a.hp==hp1 and b.hp==hp2 and a.hurt==0 and b.hurt==0)
  print("PASS tied melee holds contact, flashes, shakes and slides both fighters up to eight pixels")
  reset(22)
  local heavy=cast(b,"021:MOVE_DRILL_PECK",-1)
  local light=cast(a,"008:MOVE_TACKLE",1)
  S.step(w,dt,{})
  assert(a.hp<hp1 and b.hp==hp2 and not a.attack and heavy.hadHit and a.stamina==100-light.staminaPaid)
  assert(s.hitLag<.22 and impact.clashPose(s,a)==a and impact.clashPose(s,b)==b)
  print("PASS simultaneous melee, half refund, recovery, cooldown and strong breakthrough")
  reset(42)
  local c=cast(a,"008:MOVE_BITE",1)
  local d=cast(b,"021:MOVE_DRILL_PECK",-1)
  w.walls={{x=a.x+20,y=a.y-24,w=2,h=48}}
  S.step(w,dt,{})
  assert(a.attack==c and b.attack==d and s.hitLag==0)
  reset(42)
  cast(a,"008:MOVE_BITE",1)
  cast(b,"021:MOVE_PECK",1)
  S.step(w,dt,{})
  assert(s.hitLag==0)

  local function shot(owner,key,x,dir)
    local p={key=key,x=a.x+x,y=a.y-6,dx=dir,dy=0,age=0,distance=0,
      speed=2400,range=120,radius=3,owner=owner.id,caster=owner,groundOffset=6,
      attack={id=w.nextAttack,key=key},shot=1,facing=0}
    w.nextAttack=w.nextAttack+1
    w.projectiles[#w.projectiles+1]=p
    return p
  end
  reset(108)
  local p=shot(a,"008:MOVE_WATER_GUN",34,1)
  local q=shot(b,"008:MOVE_WATER_GUN",60,-1)
  local extra=shot(b,"008:MOVE_WATER_GUN",84,-1)
  S.step(w,dt,{})
  assert(p.ended=="clash" and q.ended=="clash" and #w.projectiles==1 and w.projectiles[1]==extra and s.hitLag==0)
  assert(not a.knockback and not b.knockback and not s.hitFeedback and s.vfx.trauma==0)
  reset(108)
  p=shot(a,"008:MOVE_WATER_GUN",34,1)
  local steam=s.surfaces.steamCount
  q=shot(b,"004:MOVE_EMBER",60,-1)
  S.step(w,dt,{})
  assert(p.ended=="clash" and q.ended=="clash" and #w.projectiles==0)
  assert(s.surfaces.steamCount==steam+1)
  reset(108)
  w.walls={{x=a.x+42,y=a.y-24,w=2,h=48}}
  p=shot(a,"008:MOVE_WATER_GUN",34,1)
  q=shot(b,"008:MOVE_WATER_GUN",60,-1)
  S.step(w,dt,{})
  assert(p.ended=="terrain" and q.ended=="terrain")
  reset(108)
  p=shot(a,"060:MOVE_BUBBLE",34,1)
  q=shot(b,"088:MOVE_SLUDGE",60,-1)
  S.step(w,dt,{})
  assert(p.ended=="clash" and not q.ended and w.projectiles[1]==q)
  print("PASS swept ranged clashes, volley survival, steam, power and cover priority")

  -- Follow the ordinary trainer announcement into a real replacement.
  reset(42)
  w.walls,w.solidBodies=terrain,bodies
  a.x,a.y=9.5*16-stage.ox,33.5*16-stage.oy
  b.hp,w.winner=0,1
  s.cut={phase="announce",nextName="Raticate"}
  game:gamepadpressed(nil,"a")
  game:gamepadreleased(nil,"a")
  b=w.actors[2]
  assert(s.enemySlot==2 and b.species==20 and s.transfer and s.transfer.actor==b)
  checkPath()
  assert(s.brain.walkSpeed==pace(b.battler.mon))
  print("PASS trainer sent out level 16 Raticate on Route 6")

  -- Reuse the first opponent as a reserve to exercise a mandatory send-out
  -- with no legal footprint. Trainer scripts must be cancelled, never won.
  s.opponents[3]=s.opponents[1]
  s.opponents[3].hp=s.opponents[3].maxHp
  s.transfer,s.cut=nil,{phase="announce",nextName="Spearow"}
  w.walls={{x=0,y=0,w=w.w,h=w.h}}
  b.hp,w.winner=0,1
  game:gamepadpressed(nil,"a")
  game:gamepadreleased(nil,"a")
  assert(s.outcome=="cancel" and not s.cut and not s.transfer)
  w.walls=terrain
  game:gamepadpressed(nil,"a")
  game:gamepadreleased(nil,"a")
  for _=1,180 do
    frames(1)
    if not Stack.top() then break end
  end
  assert(not Stack.top() and not require("src.core.game3.field").isLocked())
  print("PASS blocked mandatory replacement returns control")
  assert(love.filesystem.write("battle_rules-verified.txt","ok"))
  love.event.quit(0)
end
