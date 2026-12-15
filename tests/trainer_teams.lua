-- Run inside a disposable, ROM-backed LÖVE profile with play.py verify --encounters.
return function(game)
  assert(love.filesystem.getIdentity():match("^kanto%-rush%-verify%-"))
  io.stdout:setvbuf("no")
  love.math.setRandomSeed(92351)
  local function module(name)
    return assert(love.filesystem.load("mods/kanto_field/"..name..".lua"))()
  end
  local Trainers = require("src.core.game3.scripting.trainers")
  local Pokemon = require("src.core.game3.pokemon")
  local Types = require("src.core.game3.battle.types")
  local Battle = require("src.core.game3.battle")
  local Starters = require("kanto_starters")
  local Events = require("src.mods.Runtime")
  local Runtime = require("src.core.game3.runtime")
  local Schema = require("src.core.game3.save_schema_firered")
  local Space = require("src.core.game3.scripting.space")
  local Text = require("src.core.game3.scripting.text_ir")
  local Tower = require("src.core.game3.trainer_tower")
  local leaders = module("leaders")
  leaders.movesets, leaders.lateParties = module("gym_movesets"), module("late_boss_parties")
  local bst = module("wild_shuffle").statTotal
  local randomizer = module("trainer_teams")(leaders,bst)
  local lib = module("library")
  for _, file in ipairs(lib.parts) do
    local part = assert(love.filesystem.load("mods/kanto_field/"..file))()
    for group, rows in pairs(part) do for key, value in pairs(rows) do lib[group][key] = value end end
  end
  local loadout = module("loadout")(lib,module("native_move"))
  local function activate(s)
    Runtime.session, game.session, Space.store = s, s, s
  end
  local regular = Schema.newGame({name="RED"})
  activate(regular)
  Events.emit("save.created",{game=game,save=regular})
  assert(not regular.modData.kantoTrainerTeams)
  local baseline, count, slots = {}, 0, 0
  for id, trainer in pairs(Trainers.pack().trainers) do
    if id>0 and #trainer.party>0 then
      local foe = Trainers.foeFromId(id)
      baseline[id] = leaders.party(id,foe.party)
      assert(not foe.party[1].kantoTrainerKit)
      slots, count = slots+#baseline[id], count+1
    end
  end
  assert(count>=700)
  local misty=baseline[415]
  assert(#misty==3 and misty[1].species==120 and misty[1].level==18)
  assert(misty[2].species==60 and misty[2].level==19)
  assert(misty[3].species==121 and misty[3].level==21)
  assert(#leaders.moves(lib,415,60,2)==4)
  local legacy={teams={["415"]={54,131,55}}}
  local oldTeam=randomizer.party(legacy,Trainers.foeFromId(415).party,415)
  assert(#oldTeam==3 and oldTeam[1].species==54 and oldTeam[2].species==131 and oldTeam[3].species==55)
  legacy={seed=10,themes={["415"]=Types.ID.WATER},teams={["415"]={54,55}}}
  local filled=randomizer.party(legacy,Trainers.foeFromId(415).party,415)
  assert(filled[1].species==54 and filled[3].species==55 and filled[2].kantoTrainerKit==4)
  assert(filled[2].species==randomizer.party(legacy,Trainers.foeFromId(415).party,415)[2].species)
  local bosses = {414,415,416,417,418,420,419,350,410,411,412,413}
  local legendary = {[144]=true,[145]=true,[146]=true,[150]=true,[151]=true,
    [243]=true,[244]=true,[245]=true,[249]=true,[250]=true,[251]=true}
  local function rival(id)
    local class = Trainers.get(id).class
    return class==81 or class==89 or class==90
  end
  local function evolves(from,to)
    for _,e in ipairs(Pokemon.evolutions(from)) do if e.target==to then return true end end
  end
  local parent = {}
  for dex=1,251 do
    for _,e in ipairs(Pokemon.evolutions(dex)) do parent[e.target] = dex end
  end
  local function checkRoll(plan)
    local types, partners = {}, {}
    for _, id in ipairs(bosses) do
      local t = assert(plan.themes[tostring(id)])
      assert(not types[t] and t~=Types.ID.MYSTERY)
      types[t] = true
    end
    for _, pair in ipairs({{414,142},{350,348},{350,349},{410,735},{411,736},{412,737},{413,738}}) do
      assert(plan.themes[tostring(pair[1])]==plan.themes[tostring(pair[2])])
    end
    for id, original in pairs(baseline) do
      local rolled = assert(plan.teams[tostring(id)])
      assert(#rolled==#original)
      for slot, species in ipairs(rolled) do
        local before = original[slot].species
        assert(species>=1 and species<=251 and not legendary[species])
        local kind = plan.themes[tostring(id)]
        if kind then
          local member = Pokemon.types(species)
          assert(member[1]==kind or member[2]==kind)
        end
        if rival(id) then
          if slot==#rolled then assert(before==species)
          else
            assert(math.abs(bst(before)-bst(species))<=50, "rival BST outside tolerance on this seed")
            assert(not partners[before] or partners[before]==species)
            partners[before]=species
          end
        else assert(math.abs(bst(before)-bst(species))<=50) end
      end
    end
    local families = {}
    for _,original in ipairs({16,63,248,19,58,102,111,130,214}) do
      local root = assert(partners[original])
      while parent[root] do root = parent[root] end
      assert(not families[root])
      families[root] = true
    end
    for _,line in ipairs({{16,17,18},{63,64,65},{19,20},{58,59},{102,103},{111,112}}) do
      for i=2,#line do assert(evolves(partners[line[i-1]],partners[line[i]])) end
    end
  end
  -- Blue still needs a distinct partner for Tyranitar when all of the
  -- closest families are reserved as possible starter choices.
  local scarce = randomizer.roll(game,{58,147,246},1)
  local rematch = baseline[739]
  for slot, row in ipairs(rematch) do
    if row.species==248 then
      local substitute = scarce.teams["739"][slot]
      assert(bst(substitute)==540 and substitute~=248)
    end
  end
  local seen, nThemes = {}, 0
  for seed=1,128 do
    local plan = randomizer.roll(game,nil,seed)
    checkRoll(plan)
    local kind = plan.themes["414"]
    if not seen[kind] then seen[kind],nThemes = true,nThemes+1 end
  end
  assert(nThemes>3)
  print(("PASS %d trainer records, %d slots per seed, 128 seeds, distinct specialties and returning rival partners"):format(count,slots))

  local shuffled = Schema.newGame({name="LEAF"})
  -- A branching line, a non-evolving Pokémon and a baby exercise all rival branches.
  local balls = {133,132,172}
  shuffled.modData.kantoStarters = balls
  activate(shuffled)
  local guideKey = "g3:081925ac"
  local function advice() return Text.toPlain(Space.ensureBundle(nil).text[guideKey],{}) end
  local regularAdvice = advice()
  Events.emit("save.created",{game=game,save=shuffled,randomTrainers=true})
  local plan = assert(shuffled.modData.kantoTrainerTeams)
  assert(advice()~=regularAdvice and advice():find(Types.name(plan.themes["415"]),1,true),advice())
  local reroll = randomizer.roll(game,balls,plan.seed)
  for id,team in pairs(plan.teams) do
    assert(table.concat(team,",")==table.concat(reroll.teams[id],",") and plan.themes[id]==reroll.themes[id])
  end
  local restored = Schema.fromSaveTable(Schema.toSaveTable(shuffled))
  activate(restored)
  Events.emit("save.loaded",{game=game,save=restored})
  local function checkMoves(row,slot,id,facility)
    local mon = Battle.makeFieldFoe(row)
    mon.fieldTrainerSlot, mon.kantoTrainerKit, mon.kantoOriginalStarter = slot, row.kantoTrainerKit, row.kantoOriginalStarter
    local moves = loadout.enemy(mon,id,facility)
    assert(#moves>0 and #moves<=row.kantoTrainerKit, ("loadout %d/%d"):format(id,slot))
    local used = {}
    for _,key in ipairs(moves) do
      assert(not used[key] and tonumber(key:match("^(%d+):"))==row.species,key)
      used[key] = true
    end
  end
  for id, original in pairs(baseline) do
    local foe = Trainers.foeFromId(id)
    assert(#foe.party==#original and foe.species==foe.party[1].species)
    for slot, row in ipairs(foe.party) do
      local before = original[slot]
      local expected = plan.teams[tostring(id)][slot]
      if rival(id) and slot==#original then expected = Starters.rival(balls,before.species) end
      assert(row.species==expected and row.level==before.level and row.heldItem==before.heldItem and row.iv==before.iv)
      checkMoves(row,slot,id)
    end
  end
  local function towerTeam(session,mode,floor,opponent)
    activate(session)
    Tower.setChallengeId(session,mode)
    Tower.record(session).floorsCleared = floor
    return Tower.battleFoe(session,Tower.floor(mode,floor),opponent)
  end
  local Party = require("src.core.game3.party")
  for _,s in ipairs({restored,regular}) do assert(Party.giveMon(s,25,35)) end
  local towerCount = 0
  for mode=0,Tower.NUM_CHALLENGE_TYPES-1 do
    for floor=0,Tower.MAX_FLOORS-1 do
      local row = assert(Tower.floor(mode,floor))
      local opponents = row.challengeType==Tower.CHALLENGE_TYPE.KNOCKOUT and #row.trainers or 1
      for op=0,opponents-1 do
        local before = towerTeam(regular,mode,floor,op)
        local after = towerTeam(restored,mode,floor,op)
        local repeatFoe = towerTeam(restored,mode,floor,op)
        assert(#before.party==#after.party and before.doubleBattle==after.doubleBattle and after.species==after.party[1].species)
        for slot, mon in ipairs(after.party) do
          assert(mon.level==35 and mon.species==repeatFoe.party[slot].species)
          assert(math.abs(bst(mon.species)-bst(before.party[slot].species))<=50)
          checkMoves(mon,slot,0,true)
        end
        towerCount = towerCount+1
      end
    end
  end
  activate(regular)
  Events.emit("save.loaded",{game=game,save=regular})
  assert(advice()==regularAdvice and not Trainers.foeFromId(414).party[1].kantoTrainerKit)
  print(("PASS reloaded trainer parties, field moves, rival starter branches, profile switching and %d Trainer Tower fights"):format(towerCount))

  -- Talk to Brock and inspect the opponents actually staged in the field battle.
  activate(restored)
  local gym = game.data.maps.FR_PEWTER_CITY_GYM
  local brock
  for _,npc in ipairs(gym.objects) do if npc.localId==1 then brock=npc end end
  assert(brock,"Brock missing")
  restored.map,restored.x,restored.y,restored.facing = "FR_PEWTER_CITY_GYM",brock.x,brock.y+1,"up"
  game:_enterField(restored,"continue")
  local function frames(n) for _=1,n do coroutine.yield() end end
  frames(45)
  local battle
  for i=1,720 do
    if i%12==1 then game:gamepadpressed(nil,"a") end
    if i%12==2 then game:gamepadreleased(nil,"a") end
    frames(1)
    for _,layer in ipairs(require("src.ui.game3.stack")._layers) do
      if layer.id=="kanto_field_battle" then battle=layer.mod end
    end
    if battle then break end
  end
  assert(battle and battle.trainerId==414,"Brock field battle did not start")
  assert(#battle.opponents==#baseline[414] and #battle.world.actors[2].moves>0)
  for slot,mon in ipairs(battle.opponents) do
    assert(mon.species==plan.teams["414"][slot] and mon.level==baseline[414][slot].level and mon.kantoTrainerKit)
  end
  print("PASS talked to Brock and entered the randomized multi-member Gym battle")
  assert(love.filesystem.write("trainer_teams-verified.txt","ok"))
  love.event.quit(0)
end
