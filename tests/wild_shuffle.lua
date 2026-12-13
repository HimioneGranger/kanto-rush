-- LÖVE story driver. Uses the imported FireRed tables from a disposable profile.
return function(game)
  assert(love.filesystem.getIdentity():match("^kanto%-rush%-verify%-"))
  local function module(name)
    return assert(love.filesystem.load("mods/kanto_field/"..name..".lua"))()
  end
  local Pokemon = require("src.core.game3.pokemon")
  local Sections = require("src.import.gba.map_sections_extract")
  local encode = require("src.core.SaveSerializer").encode
  local policy = module("encounters")
  policy.rescueSpecies = module("library").rescueScales
  policy.eachWildPool = module("wild_pools")
  local shuffle = module("wild_shuffle")
  local opening = {FR_VIRIDIAN_FOREST=true, FR_ROUTE_1=true, FR_ROUTE_2=true, FR_ROUTE_22=true, FR_ROUTE_3=true}
  local pools = {}
  policy.eachWildPool(function(pool, variant)
    policy.addHabitats(pool, {omitWildVictreebel=true})
    pool.section = Sections.getInfo(game.data.maps[pool.map].regionMapSectionId, pool.map).id
    pool.locked = variant or pool.map:find("_CHAMBER$") or pool.map:find("POKEMON_TOWER") or pool.map:find("SSANNE")
    pools[#pools+1] = pool
  end)
  local function size(t)
    local n = 0
    for _ in pairs(t) do n = n+1 end
    return n
  end
  local function inspectResidents(plan)
    local areas, reachable, maps, methods, early, odds = {}, {}, {}, {}, {}, {}
    local function mark(index, id, place)
      index[id] = index[id] or {}
      index[id][place] = true
    end
    local cut, surf, strength = false, false, false
    for _, native in ipairs(pools) do
      local p = {map=native.map, method=native.method, slots=native.slots, weights=native.weights}
      shuffle.apply(p, plan)
      assert(#p.slots == #native.slots and p.weights == native.weights)
      local from, to, shares, sum = {}, {}, {}, 0
      for i, row in ipairs(p.slots) do
        local orig, id = native.slots[i], row.species
        assert(row.minLevel == orig.minLevel and row.maxLevel == orig.maxLevel)
        if native.locked then assert(id == orig.species) end
        if id ~= orig.species then assert(policy.wildAllowed(p.map, Pokemon.national(id))) end
        assert((from[orig.species] or id) == id and (to[id] or orig.species) == orig.species)
        from[orig.species], to[id] = id, orig.species
        if p.weights[i] > 0 then
          shares[id] = (shares[id] or 0) + p.weights[i]
          sum = sum + p.weights[i]
          mark(areas, id, native.section)
          -- Both halves of Route 21 have a land table. Only the northern
          -- half has grass. Count the actual named habitat separately.
          if p.map ~= "FR_ROUTE_21_SOUTH" or p.method ~= "land" then
            mark(reachable, id, native.section)
          end
          mark(maps, id, p.map)
          mark(methods, id, p.map.."/"..p.method)
          if opening[p.map] and p.method == "land" then early[id] = true end
          if p.map == "FR_ROUTE_25" and p.method == "land" then cut = cut or Pokemon.canLearnTmIndex(id,50) end
          if p.map == "FR_ROUTE_6" and p.method == "land" then
            surf = surf or Pokemon.canLearnTmIndex(id,52)
            strength = strength or Pokemon.canLearnTmIndex(id,53)
          end
        end
      end
      for id, share in pairs(shares) do
        local key = id.."/"..p.method
        odds[key] = odds[key] or {}
        table.insert(odds[key],share/sum)
      end
    end
    for _, shares in pairs(odds) do table.sort(shares) end
    assert(cut and surf and strength)
    local coverage = {}
    for id in pairs(areas) do
      coverage[id] = {size(areas[id]), size(reachable[id] or {}), size(maps[id]), size(methods[id])}
    end
    return encode(coverage), size(early), size(areas), odds
  end
  -- Read an encounter through the game's real slot hook and cross-check the
  -- actual Pokédex provider across two profiles, then switch back to vanilla.
  local function verifyLiveForest(plan)
    local Runtime = require("src.core.game3.runtime")
    local Encounters = require("src.core.game3.encounters")
    local Data = require("src.core.game3.pokedex_data")
    local session = {modData={kantoWildShuffle=plan}}
    Runtime.session, game.session = session, session
    local map = "FR_VIRIDIAN_FOREST"
    local actual = assert(Encounters.rollSweetScent(map, "land").wildPool)
    if plan then
      local shares = {}
      for i,row in ipairs(actual.slots) do
        local id = row.species
        local entry = shares[id] or {weight=0, lo=100, hi=0}
        entry.weight = entry.weight + actual.weights[i]
        entry.lo,entry.hi = math.min(entry.lo,row.minLevel),math.max(entry.hi,row.maxLevel)
        shares[id] = entry
      end
      for id=1,251 do
        local entry=shares[id]
        if entry then print("Forest",plan.seed,Pokemon.name(id),entry.weight,entry.lo,entry.hi) end
      end
    end
    local native = Encounters.tableFor(map).land.slots
    local expected = {}
    for i, row in ipairs(native) do
      local swaps = plan and plan.maps[map] or {}
      local id = swaps[tostring(row.species)] or row.species
      assert(actual.slots[i].species == id and actual.slots[i].minLevel == row.minLevel)
      expected[id] = true
    end
    local extra={map=map,method="land",slots=native,weights={20,20,10,10,10,10,5,5,4,4,1,1}}
    policy.addHabitats(extra,plan)
    shuffle.apply(extra,plan)
    assert(#actual.slots==#extra.slots)
    for i,row in ipairs(extra.slots) do
      assert(actual.slots[i].species==row.species)
      expected[row.species]=true
    end
    for id, entry in pairs(Data.habitatProvider()) do
      assert((entry.maps[map] == true) == (expected[id] == true))
      expected[id] = nil
    end
    assert(not next(expected))
    local victreebel = Data.habitatProvider()[Pokemon.speciesFromNational(71)]
    if plan and plan.omitWildVictreebel then
      assert(not victreebel, "Unexpected wild Victreebel habitat")
    elseif not plan or not next(plan.maps) then
      assert(victreebel and victreebel.maps.FR_SAFARI_ZONE_EAST)
    end
  end
  local function verifyCatchRates()
    local Catching = require("src.core.game3.battle.catching")
    local Schema = require("src.core.game3.save_schema_firered")
    local shuffled = Schema.newGame({name="LEAF"})
    require("src.mods.Runtime").emit("save.created",{game=game,save=shuffled,shuffleWild=true})
    shuffled = Schema.fromSaveTable(Schema.toSaveTable(shuffled))
    local regular = {modData={kantoTrainerTeams={},kantoStarters={1,4,7}}}
    local wild = {wild=true}
    local mon = {species=214,level=4,hp=1,maxHp=20} -- Heracross
    local target = {species=mon.species,mon=mon}
    local function odds(session, state, ball)
      return Catching.catchOdds(ball or 4, target, state or wild, session)
    end
    assert(odds(regular)==43 and odds(shuffled)==116)
    assert(odds(nil,{wild=true,session=shuffled})==116)
    -- A roll between the two shake thresholds fails only on the regular save.
    local function roll() return 48000 end
    assert(not Catching.tryCatch(4,target,{wild=true},regular,roll))
    assert(Catching.tryCatch(4,target,{wild=true},shuffled,roll))
    assert(odds(shuffled,wild,3)==174 and odds(shuffled,wild,2)==232)
    target.status="SLP"
    assert(odds(shuffled)==232 and odds(shuffled,wild,3)==255)
    target.status=nil
    for _,flag in ipairs({"singleWild","wildScripted","legendary","roamer","safari"}) do
      assert(odds(shuffled,{wild=true,[flag]=true})==43,flag)
    end
    assert(odds(shuffled,{wild=false})==43)
    -- A Great Ball at half HP cancels the HP factor, exposing the exact base rate.
    mon.hp=mon.maxHp/2
    for _,case in ipairs({{1,45},{2,120},{5,120},{6,100},{10,100},{11,80},{15,80},{16,60},{20,60},{21,45}}) do
      mon.level=case[1]
      assert(odds(shuffled,wild,3)==case[2] and odds(regular,wild,3)==45, "Heracross Lv. "..mon.level)
    end
    assert(Pokemon.speciesMeta(214).catchRate==45)
    mon.species,target.species,mon.level=16,16,4 -- Pidgey's natural rate is higher.
    assert(odds(shuffled)==170 and odds(regular)==170)
    print("PASS shuffled catch rates, level boundaries, special encounters and ordinary saves")
  end
  local function verifyEarlyCatches()
    local Schema = require("src.core.game3.save_schema_firered")
    local Runtime = require("src.core.game3.runtime")
    local Dex = require("src.core.game3.dex")
    local Encounters = require("src.core.game3.encounters")
    local Battle = require("src.core.game3.battle")
    local Catching = require("src.core.game3.battle.catching")
    local session = Schema.newGame({name="LEAF"})
    require("src.mods.Runtime").emit("save.created",{game=game,save=session,shuffleWild=false})
    assert(Dex.nationalEnabled(session) and Dex.countCaught(session.dex,"national")==0)
    Runtime.session, game.session = session, session
    local caught = {}
    for _,map in ipairs({"FR_ROUTE_1","FR_ROUTE_6","FR_POKEMON_MANSION_B1F"}) do
      session.map=map
      local pool = assert(Encounters.rollSweetScent(map,"land").wildPool)
      for _,row in ipairs(pool.slots) do
        local dex = Pokemon.national(row.species)
        assert(dex<=251)
        local region = dex>151 and map
        if region and not caught[region] then
          local mon = Battle.makeFieldFoe({species=row.species,level=row.minLevel},session)
          local target = {species=row.species,mon=mon}
          Dex.registerEncounter(session.dex,row.species,session)
          assert(Dex.isSeen(session.dex,row.species))
          assert(Catching.tryCatch(4,target,{wild=true},session,function() return 0 end))
          assert(Catching.storeCaught(session,target,4).firstTimeCaught)
          caught[region]=row.species
        end
      end
    end
    local restored = Schema.fromSaveTable(Schema.toSaveTable(session))
    assert(size(caught)==3 and #restored.party==3 and Dex.nationalEnabled(restored))
    for _,species in pairs(caught) do assert(Dex.isCaught(restored.dex,species)) end
  end
  local function verifyRoster()
    local Saves = require("src.core.SaveData")
    local Roster = require("kanto_roster")
    local Schema = require("src.core.game3.save_schema_firered")
    local Party = require("src.core.game3.party")
    local Dex = require("src.core.game3.dex")
    local Breeding = require("src.core.game3.breeding")
    local Evolution = require("src.core.game3.evolution")
    local session = Schema.newGame({name="LEAF"})
    local events = require("src.mods.Runtime")
    events.emit("save.created",{game=game,save=session})
    local eevee = {species=133, level=20, friendship=220, happiness=220}
    local runtime = require("src.core.game3.runtime")
    runtime.session, game.session = session, session
    local command = "kanto_field:forest_celebi"
    local action = assert(game.data.commands[command])
    local trigger = type(action)=="table" and action.fn or action
    local flags = require("src.core.game3.constants.firered.flags").byName
    local ctx = {runner={store=session,ctx={}}}
    local scripts = require("src.core.game3.scripting.space").ensureBundle(nil).scripts
    assert(scripts["g3:08163d31"][1].op==command and scripts["g3:08165271"][1].op=="end")
    assert(not trigger(ctx))
    session.flags[flags.FLAG_RESCUED_LOSTELLE] = true
    assert(not trigger(ctx))
    session.flags[flags.FLAG_SYS_CAN_LINK_WITH_RS] = true
    assert(trigger(ctx)==command and scripts[command][7].species==251 and scripts[command][7].level==50)
    Dex.setCaught(session.dex,251)
    assert(not trigger(ctx))
    local complete = require("src.core.game3.scripting.natives_queries").BY_NAME.HasAllMons
    local diplomaDex = session.dex
    session.dex = Dex.new()
    for id=1,250 do Dex.setCaught(session.dex,id) end
    Dex.setCaught(session.dex,Pokemon.speciesFromNational(252))
    assert(select(2,complete({}))==0 and Dex.countCaught(session.dex,"national")==250)
    Dex.setCaught(session.dex,251)
    assert(select(2,complete({}))==1 and Dex.countCaught(session.dex,"national")==251)
    session.dex = diplomaDex
    for _,id in ipairs({138,139,140,141,142}) do
      assert(Breeding.compatibility({{species=id,personality=0},{species=132,personality=1}},session)==0)
    end
    local date = os.date
    for _,case in ipairs({{"05",197},{"06",196},{"17",196},{"18",197}}) do
      os.date = function(fmt,...) if fmt=="%H" then return case[1] end return date(fmt,...) end
      assert(Evolution.levelTarget(eevee,session)==case[2], "Eevee at "..case[1])
    end
    os.date = date
    assert(Breeding.eggSpecies(184)==183 and Breeding.eggSpecies(202)==202)
    local old = Pokemon.speciesFromNational(252)
    assert(not Party.giveMon(session,old,5))
    local ok,_,mon = Party.giveMon(session,152,23,"BUDDY")
    assert(ok and not Roster.inspect(Schema.toSaveTable(session)))
    mon.species,mon.speciesId,mon.name,mon.heldItem = old,old,Pokemon.name(old),13
    local box = assert(select(3, Party.giveMon(session,4,8)))
    box.species,box.speciesId = Pokemon.speciesFromNational(255),Pokemon.speciesFromNational(255)
    session.storage.boxes[3].mons[12],session.party[2]=box,nil
    local daycare = require("src.core.game3.daycare")
    local deposited = assert(select(3,Party.giveMon(session,7,14,"SURF")))
    local mudkip = Pokemon.speciesFromNational(258)
    deposited.species,deposited.speciesId = mudkip,mudkip
    daycare.setMon(daycare.stateOf(session),1,deposited)
    session.party[2] = nil
    local egg = assert(select(3,Party.giveEgg(session,1)))
    egg.species,egg.speciesId = old,old
    session.dex.caught[old],session.dex.owned[old]=true,true
    assert(not Dex.isCaught(session.dex,old))
    session.modData.kantoStarters = {152,old,box.species}
    session.modData.kantoWildShuffle = {maps={},seed=17,guests={}}
    local slot = assert(Saves.createSlot("firered",true))
    assert(Saves.writeSlot("firered",slot,Schema.toSaveTable(session)))
    local original = assert(Saves.readSlotSource("firered",slot))
    local report = assert(Roster.inspect(Roster.read(slot)))
    assert(report.shuffle and report.map[old]~=152 and report.map[box.species]~=report.map[old])
    local profiles = require("kanto_profiles")
    local state = {}
    profiles.refresh(state)
    profiles.open(state)
    local function press(key)
      return profiles.update(state,{wasPressed=function(_,button) return button==key end})
    end
    press("a")
    press("a")
    assert(state.picker.screen=="migrate" and Saves.activeSlot("firered")==slot)
    press("b")
    assert(state.picker.screen=="actions")
    press("a")
    assert(press("a")=="continue")
    local updated = Saves.activeSlot("firered")
    assert(updated~=slot and Saves.activeSlot("firered")==updated and original==Saves.readSlotSource("firered",slot))
    local copy = assert(Roster.read(updated))
    events.emit("save.loading",{raw=copy})
    assert(not Roster.inspect(copy) and copy.modData.kantoWildShuffle.seed==17)
    assert(copy.party[1].species==report.map[old] and copy.party[1].nickname=="BUDDY" and copy.party[1].level==23 and copy.party[1].heldItem==13)
    assert(copy.storage.boxes[3].mons[12].species==report.map[box.species] and Dex.isCaught(copy.dex,report.map[old]) and not copy.dex.caught[old])
    assert(copy.party[2].isEgg and copy.party[2].species==report.map[old])
    local resident = daycare.mon(daycare.stateOf(copy),1)
    assert(resident.species==report.map[mudkip] and resident.nickname=="SURF")
    print("PASS legacy party, box, egg and Day Care migration, friendship evolutions and diploma")
  end
  verifyRoster()
  local function verifyInstalledRoster()
    local root = "firered/data/generated/gba/"
    local function pack(rel)
      return assert(love.filesystem.load(root..rel..".lua"))()
    end
    local lib = module("library")
    for _,file in ipairs(lib.parts) do
      if file:match("^field%-bodies%-") then
        local rows = module(file:sub(1,-5)).bodies
        for id,body in pairs(rows) do lib.bodies[id]=body end
      end
    end
    local catalog = module("lab/catalog").species
    assert(size(lib.bodies)==251 and size(catalog)==251)
    local dex,levels = pack("pokemon/dex"),pack("pokemon/learnsets")
    for id=1,251 do
      assert(lib.bodies[tostring(id)] and catalog[tostring(id)] and dex[id] and levels[id])
    end
    for id in pairs(dex) do assert(id<=251) end
    for id in pairs(levels) do assert(id<=251) end
    local gifts = require("src.core.game3.mystery_gift")
    for _,id in ipairs({138,139,140,141,142,277,410}) do
      local card={gift={kind="mon",species=id,level=20}}
      assert(gifts.deliverGift({},card)==gifts.DELIVER_NOTHING)
    end
    local cries = pack("audio/index")
    assert(cries.cryCount==251)
    local treecko = Pokemon.speciesFromNational(252)
    assert(not love.filesystem.getInfo(root.."pokemon/front/"..treecko..".rgba"))
    local sprites = assert(love.filesystem.load("asset_packs/pmd_red/sprites/pack.lua"))().entries
    assert(sprites.celebi and not sprites.treecko and not sprites.deoxys)
    local function checkTeam(node)
      if type(node)~="table" then return end
      if node.species then assert(node.species<=251) end
      for _,value in pairs(node) do if type(value)=="table" then checkTeam(value) end end
    end
    checkTeam(pack("trainers").trainers)
    checkTeam(pack("trainer_tower").floors)
    print("PASS installed sprites, cries, Pokédex, Combat Lab, story trainers and Trainer Tower")
  end
  verifyInstalledRoster()
  -- Check every authored share and trace the acquisition graph through the ROM evolutions.
  local caught = {}
  policy.eachWildPool(function(pool)
    policy.addHabitats(pool)
    local total=0
    for _,w in ipairs(pool.weights) do total=total+w end
    for i,row in ipairs(pool.slots) do
      assert(row.species<=251 and pool.weights[i]>0)
      caught[row.species]=true
    end
    for _,entry in ipairs((policy.habitats[pool.map] or {})[pool.method] or {}) do
      local share=0
      for i,row in ipairs(pool.slots) do
        if row.species==entry.species then share=share+pool.weights[i] end
      end
      assert(share*100/total==entry.weight, pool.map.." "..entry.species)
    end
  end)
  assert(size(caught)==161)
  for _,id in ipairs({138,140,142}) do assert(not caught[id]); caught[id]=true end
  for id=243,245 do caught[id]=true end -- Celio's roaming beasts
  for _,mons in pairs(policy.stationary) do for id in pairs(mons) do caught[id]=true end end
  caught[137]=true -- Power Plant terminal
  for pass=1,3 do
    for id=1,251 do
      if caught[id] then
        for _,e in ipairs(Pokemon.evolutions(id)) do caught[e.target]=true end
      end
    end
  end
  for id=1,251 do assert(caught[id],"Missing acquisition path for "..Pokemon.name(id)) end
  print("PASS 161 ordinary wild species and paths to all 251 entries")
  local baseline, original, species, nativeOdds = inspectResidents(nil)
  local total, lowest, highest = 0, math.huge, 0
  for seed = 1,256 do
    local plan = shuffle.roll(game, policy, seed)
    local coverage, early, _, odds = inspectResidents(plan)
    for key, shares in pairs(nativeOdds) do
      assert(odds[key] and #odds[key] == #shares, "Changed encounter method for "..key)
      for i, share in ipairs(shares) do
        local ratio = odds[key][i]/share
        assert(ratio >= 0.5 and ratio <= 2, "Rarity outside tolerance for "..key)
      end
    end
    assert(coverage == baseline, "Lost or merged habitat on seed "..seed)
    assert(early >= original, "Opening routes lost variety on seed "..seed)
    assert(next(plan.maps), "Empty shuffle")
    if seed <= 3 then
      assert(encode(plan) == encode(shuffle.roll(game,policy,seed)))
      verifyLiveForest(plan)
    end
    total, lowest, highest = total + early, math.min(lowest,early), math.max(highest,early)
  end
  verifyCatchRates()
  verifyEarlyCatches()
  verifyLiveForest(nil)
  assert(total/256 > original)
  assert(inspectResidents(nil) == baseline, "Modified the original pools")
  print("PASS 256 seeds", #pools.." pools", species.." original wild species", "opening baseline", original,
    "shuffled mean", total/256, "range", lowest, highest)
  assert(love.filesystem.write("wild_shuffle-verified.txt","ok"))
  love.event.quit(0)
end
