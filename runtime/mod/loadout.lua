local Bag=require("src.core.game3.bag")
local HM_CUT=require("src.core.game3.constants.firered.items").byName.ITEM_HM01_CUT
local Pokemon=require("src.core.game3.pokemon")
local Moves=require("src.core.game3.constants.firered.moves").byName

return function(lib,nativeMove)
  local L={}
  local costs={HIDDEN_POWER=18,PRESENT=16,CUT=14,SCRATCH=12,TACKLE=12,EMBER=24,GUST=22,METAL_CLAW=18,QUICK_ATTACK=20,
    THUNDERSHOCK=12,THUNDER=32,THUNDERBOLT=23,THUNDER_WAVE=20,BITE=15,ABSORB=12,DOUBLE_KICK=19,
    WATER_GUN=13,BUBBLE=11,RAZOR_LEAF=17,VINE_WHIP=13,
    FIRE_PUNCH=20,ICE_PUNCH=20,THUNDERPUNCH=21,ICE_BEAM=28,
    GROWL=14,SAND_ATTACK=16,PROTECT=30,BRICK_BREAK=22,STEEL_WING=20,WHIRLWIND=24,SMOKESCREEN=22,STRENGTH=22,
    ROCK_THROW=14,ROCK_TOMB=26,ROCK_SMASH=14,FLAMETHROWER=1.4,SWIFT=21,AGILITY=20,HARDEN=16,DIG=30,REST=32,DEFENSE_CURL=15,AERIAL_ACE=17}
  function L.cost(key)
    local recipe=lib.moves[key]
    if recipe and recipe.borrowedFrom then return L.cost(recipe.borrowedFrom)end
    local canonical=key:match('(MOVE_.+)$')
    return assert((lib.moveCosts or {})[canonical] or costs[key:match(":MOVE_(.+)")],key)
  end
  local function identity(mon)
    return table.concat({mon.otId or 0,mon.otSecretId or 0,mon.personality},":")
  end
  L.identity=identity
  local function canonical(key)return type(key)=='string' and key:match('(MOVE_.+)$')end
  local function ancestor(from,to)
    while to do
      if from==to then return true end
      to=(lib.evolutionParents or {})[tostring(to)]
    end
    return false
  end
  -- History belongs to the individual, not its current species. Stage levels
  -- also let a later implemented move become available without inventing levels
  -- that this Pokémon never spent in an earlier evolution stage.
  function L.remember(session,mon)
    if not session or not mon.personality then return nil end
    session.modData=session.modData or {}
    if session.modData.kantoDojo then return nil end
    local all=session.modData.kantoLearnedMoves or {}
    session.modData.kantoLearnedMoves=all
    local h=all[identity(mon)] or {version=1,known={},stages={}}
    all[identity(mon)]=h
    local dex=Pokemon.national(mon.species)
    h.stages[tostring(dex)]=math.max(h.stages[tostring(dex)] or 0,mon.level or 1)
    for stage,level in pairs(h.stages)do
      if ancestor(tonumber(stage),dex)then
        for move,how in pairs((lib.learnsetHistory or {})[stage] or {})do
          if how.level>0 and level>=how.level then h.known[move]=true end
        end
      end
    end
    -- Old saves have no history, but their explicit earlier-species assignments
    -- are evidence of knowledge. Never infer unrecorded ancestor level-ups.
    for _,key in pairs((session.modData.kantoLoadouts or {})[identity(mon)] or {})do
      local stage=type(key)=='string' and tonumber(key:match('^(%d+):'))
      local move=canonical(key)
      if stage and stage~=dex and ancestor(stage,dex) and
        ((lib.learnsetHistory or {})[tostring(stage)] or {})[move] then h.known[move]=true end
    end
    local knowsCutTechniques=session.bag and Bag.has(session.bag,HM_CUT,1)
    for move,how in pairs((lib.learnsetHistory or {})[tostring(dex)] or {})do
      local hm=Pokemon.isHmMove(Moves[move]) and Moves[move]
      if how.machine and (session.modData.kantoTrainingMachines or
          knowsCutTechniques and (move=="MOVE_VACUUM_CUT" or move=="MOVE_WIDE_SLASH") or
          hm and Pokemon.knowsMove(mon,hm)) then h.known[move]=true end
    end
    for _,name in ipairs({"MOVE_MEGA_PUNCH","MOVE_MEGA_KICK","MOVE_ROCK_SLIDE","MOVE_COUNTER","MOVE_SHADOW_BALL","MOVE_TAUNT","MOVE_FRUSTRATION","MOVE_SNATCH"}) do
      if Pokemon.knowsMove(mon,Moves[name]) then h.known[name]=true end
    end
    return h
  end
  local function available(session,mon,directOnly)
    local dex=Pokemon.national(mon.species)
    local pool=lib.fieldMoves[tostring(dex)] or {}
    local h=not directOnly and L.remember(session,mon)
    local options={}
    for _,row in ipairs(pool) do
      if session.modData.kantoDojo or
        (not row.inherited and (row.level>0 and mon.level>=row.level or row.machine and session.modData.kantoTrainingMachines)) or
        (h and h.known[canonical(row.key)]) then
        options[#options+1]=row.key
      end
    end
    return options
  end
  function L.save(session,mon,slots,explicit)
    if not mon.personality then return end
    local valid={}
    for _,key in ipairs(available(session,mon))do valid[key]=true end
    local saved=session.modData.kantoLoadouts or {}
    session.modData.kantoLoadouts=saved
    local out,used={false,false,false,false},{}
    for slot=1,4 do
      local move=canonical(slots[slot])
      local key=move and string.format('%03d:%s',Pokemon.national(mon.species),move)
      if key and valid[key] and not used[key]then out[slot]=key;used[key]=true end
    end
    saved[identity(mon)]=out
    if explicit then
      session.modData.kantoExplicitLoadouts=session.modData.kantoExplicitLoadouts or {}
      session.modData.kantoExplicitLoadouts[identity(mon)]=true
    end
  end
  L.available=available
  function L.taughtMachines(session,mon)
    local histories=session and session.modData and session.modData.kantoLearnedMoves
    local h=histories and mon.personality and histories[identity(mon)]
    return h and h.machines
  end
  -- Counter and Mirror Coat deal their damage in response to a hit.
  local function starterDamage(key)
    local tune=lib.moves[key].adaptation
    return tune.status=="counter_ready" or tune.status=="mirror_coat"
      or (tune.kind~="self" and not tune.no_damage and (tune.damage or 0)>0)
  end
  local function starterAttack(mon,slots)
    local dex=Pokemon.national(mon.species)
    if dex==132 then return end -- Ditto copies its opponent with Transform.
    for _,key in pairs(slots) do if starterDamage(key) then return end end
    local first
    for _,row in ipairs(lib.fieldMoves[tostring(dex)]) do
      if not row.inherited and row.level>0 and (not first or row.level<first.level)
          and starterDamage(row.key) then first=row end
    end
    if first then return first.key end
    -- Neither species has an attacking level-up move in its own field learnset.
    if dex==63 then return "063:MOVE_CONFUSION" end
    if dex==235 then return "235:MOVE_QUICK_ATTACK" end
  end
  local function equipStarterAttack(slots,key)
    for slot=1,4 do
      if not slots[slot] or slot==4 then slots[slot]=key;return end
    end
  end
  function L.trainStarter(session,mon)
    local slots=L.equipped(session,mon)
    local key=starterAttack(mon,slots)
    if key then
      L.remember(session,mon).known[canonical(key)]=true
      equipStarterAttack(slots,key)
      L.save(session,mon,slots)
    end
  end
  -- Select from the same RRT level-up pools as the player. Never grant a wild
  -- Pokémon the playtest's free machine kit or moves from future levels.
  function L.enemy(mon,trainerId,facility)
    local dex=Pokemon.national(mon.species)
    local slots,used={},{}
    if facility or trainerId and dex==235 then
      local mapped={}
      for _,row in ipairs(lib.fieldMoves[tostring(dex)] or {}) do
        local id=row.sketch or facility and nativeMove and nativeMove(lib.moves[row.key])
        if id and not lib.moves[row.key].rescueTechnique then mapped[id]=row.key end
      end
      for _,id in ipairs(mon.moves or {}) do
        if mapped[id] and not used[mapped[id]] then
          slots[#slots+1]=mapped[id];used[mapped[id]]=true
        end
      end
    end
    local options=available({modData={}},mon,true)
    local ranked={}
    for i,key in ipairs(options)do
      local recipe=lib.moves[key];local tune=recipe.adaptation
      local level=0
      for _,row in ipairs(lib.fieldMoves[tostring(Pokemon.national(mon.species))])do
        if row.key==key then level=row.level;break end
      end
      ranked[#ranked+1]={key=key,level=level,damage=(tune.damage or 0)>0,index=i}
    end
    table.sort(ranked,function(a,b)
      if a.damage~=b.damage then return a.damage end
      if a.level~=b.level then return a.level>b.level end
      return a.index<b.index
    end)
    local out=slots
    for _,candidate in ipairs(ranked) do
      if #out>=4 then break end
      if not used[candidate.key] then out[#out+1]=candidate.key end
    end
    local starter=mon.kantoOriginalStarter
    if mon.kantoTrainerKit or starter==1 or starter==4 or starter==7 then
      local key=starterAttack(mon,out)
      if key then equipStarterAttack(out,key) end
    end
    if facility and #out==0 then
      -- Tower levels scale to Red. Some fully evolved rental species have no
      -- field level-up action at that level and no mapped native selection.
      for _,row in ipairs(lib.fieldMoves[tostring(dex)] or {}) do
        if (lib.moves[row.key].adaptation.damage or 0)>0 then return {row.key} end
      end
    end
    if mon.kantoTrainerKit then
      -- Bosses retain their authored move budget. Draw extra field techniques
      -- from this species' supported learnset, including compatible machines.
      local pool=lib.fieldMoves[tostring(dex)]
      for _,key in ipairs(out) do used[key]=true end
      local extra={}
      for _,row in ipairs(pool) do
        if not used[row.key] and not lib.moves[row.key].borrowedFrom and not lib.moves[row.key].rescueTechnique then
          extra[#extra+1]=row.key
        end
      end
      local rng=love.math.newRandomGenerator(dex*65536+(trainerId or 0)*8+(mon.fieldTrainerSlot or 1))
      while #out<mon.kantoTrainerKit and #extra>0 and mon.kantoTrainerKit>4 do
        out[#out+1]=table.remove(extra,rng:random(#extra))
      end
      -- A cocoon, for example, may only have an inherited attacking move.
      if dex~=132 then
        for _,key in ipairs(out) do if starterDamage(key) then return out end end
        for _,row in ipairs(pool) do
          if starterDamage(row.key) then equipStarterAttack(out,row.key);break end
        end
      end
      return out
    end
    -- Brock's authored signature is part of his native trainer party.
    if trainerId==414 and Pokemon.national(mon.species)==95 then
      local key='095:MOVE_ROCK_TOMB'
      if lib.moves[key]then out[math.min(4,#out+1)]=key end
    end
    -- Misty and Surge teach their native signature TM to the whole team.
    local signature=trainerId==415 and 'WATER_PULSE' or trainerId==416 and 'SHOCK_WAVE'
    if signature then
      local key=string.format('%03d:MOVE_%s',Pokemon.national(mon.species),signature)
      if lib.moves[key]then
        local found=false;for _,move in ipairs(out)do if move==key then found=true end end
        if not found then out[math.min(4,#out+1)]=key end
      end
    end
    return out
  end
  function L.equipped(session,mon)
    local options=available(session,mon)
    local saved=session.modData.kantoLoadouts or {}
    local slots=(mon.personality and saved[identity(mon)]) or {}
    local keys,valid={},{}
    for _,key in ipairs(options) do valid[key]=true end
    local defaults=options
    local original=(lib.defaultFieldMoves or {})[tostring(Pokemon.national(mon.species))]
    if original then
      defaults={}
      for _,key in ipairs(original) do if valid[key] then defaults[#defaults+1]=key end end
    end
    -- Preserve explicit inputs first, then fill holes with unused moves.
    -- Positional defaults used to insert Growl twice when Ember was learned.
    local used={}
    for slot=1,4 do
      local move=canonical(slots[slot])
      local key=move and string.format('%03d:%s',Pokemon.national(mon.species),move)
      if key and valid[key] and not used[key]then keys[slot]=key;used[key]=true end
    end
    local explicit=(session.modData.kantoExplicitLoadouts or {})[identity(mon)]
    for _,list in ipairs(explicit and {} or {defaults,options})do
      for _,key in ipairs(list)do
        if not used[key]then
          for slot=1,4 do if not keys[slot]then keys[slot]=key;used[key]=true;break end end
        end
      end
    end
    -- Normalize legacy duplicates in memory; normal save flow owns disk writes.
    L.save(session,mon,keys)
    return keys,options
  end
  function L.evolved(session,mon,from)
    if not session or session.modData.kantoDojo then return end
    local previous={}
    for key,value in pairs(mon)do previous[key]=value end
    previous.species=from;previous.speciesId=from
    local slots=L.equipped(session,previous)
    L.remember(session,mon)
    L.save(session,mon,slots)
  end
  -- Machine knowledge belongs to this individual, even when all four attack
  -- inputs (or native move slots) are occupied. Reuse the evolution history.
  function L.learnMachine(session,mon,key)
    local valid=false
    for _,row in ipairs(lib.fieldMoves[tostring(Pokemon.national(mon.species))] or {})do
      if row.key==key then valid=true;break end
    end
    if not valid or not lib.moves[key] then return false end
    local slots=L.equipped(session,mon)
    local h=L.remember(session,mon)
    if not h then return false end
    local move=canonical(key)
    h.known[move]=true
    h.machines=h.machines or {};h.machines[move]=true
    L.save(session,mon,slots,true)
    return true
  end
  return L
end
