local Pokemon = require("src.core.game3.pokemon")
local Trainers = require("src.core.game3.scripting.trainers")
local Sight = require("src.core.game3.trainer_sight")
local Types = require("src.core.game3.battle.types")
local Class = require("src.core.game3.constants.firered.trainer_classes").byName

-- One group per badge or League member. Giovanni and the Elite Four carry
-- their specialties through all of their story fights.
local specialists = {
  {map="FR_PEWTER_CITY_GYM",414}, {map="FR_CERULEAN_CITY_GYM",415},
  {map="FR_VERMILION_CITY_GYM",416}, {map="FR_CELADON_CITY_GYM",417},
  {map="FR_FUCHSIA_CITY_GYM",418}, {map="FR_SAFFRON_CITY_GYM",420},
  {map="FR_CINNABAR_ISLAND_GYM",419}, {map="FR_VIRIDIAN_CITY_GYM",350,348,349},
  {410,735}, {411,736}, {412,737}, {413,738},
}
-- The same individual can move to another party slot between battles. The
-- final two recruits join for Blue's Champion rematch.
local rivalLines = {{16,17,18},{63,64,65},{248},{19,20},{58,59},{102,103},{111,112},{130},{214}}
local tolerance = 50
local legends = {
  [144]=true,[145]=true,[146]=true,[150]=true,[151]=true, -- Kanto
  [243]=true,[244]=true,[245]=true,[249]=true,[250]=true,[251]=true, -- Johto
}

return function(leaders, statTotal)
  local R = {}
  local catalog, roots, paths, choices
  local function prepare()
    if catalog then return end
    catalog, roots, paths, choices = {}, {}, {{},{},{}}, {}
    local parents = {}
    for id=1,251 do
      for _, evolution in ipairs(Pokemon.evolutions(id)) do parents[evolution.target] = id end
    end
    for id=1,251 do
      local root = id
      while parents[root] do root = parents[root] end
      roots[id] = root
      if not legends[id] then
        catalog[#catalog+1] = {id=id,total=statTotal(id),types=Pokemon.types(id)}
        paths[1][#paths[1]+1] = {id}
        for _, second in ipairs(Pokemon.evolutions(id)) do
          paths[2][#paths[2]+1] = {id,second.target}
          for _, third in ipairs(Pokemon.evolutions(second.target)) do
            paths[3][#paths[3]+1] = {id,second.target,third.target}
          end
        end
      end
    end
  end

  -- Keep the full acceptable list so ordinary species have equal odds.
  local function pool(original, kind)
    local byType = choices[original] or {}
    choices[original] = byType
    local key = kind or "any"
    if not byType[key] then
      local eligible, target = {}, statTotal(original)
      for _, mon in ipairs(catalog) do
        if (not kind or mon.types[1]==kind or mon.types[2]==kind) and math.abs(mon.total-target)<=tolerance then
          eligible[#eligible+1] = mon.id
        end
      end
      byType[key] = eligible
    end
    return byType[key]
  end

  local function drawSpecies(original, kind, used, rng)
    local candidates = pool(original,kind)
    local fresh, different = {}, {}
    for _, id in ipairs(candidates) do
      if id~=original then
        different[#different+1] = id
        if not used[id] then fresh[#fresh+1] = id end
      end
    end
    if #fresh>0 then return fresh[rng:random(#fresh)] end
    if not used[original] then
      for _, id in ipairs(candidates) do if id==original then return id end end
    end
    if #different>0 then return different[rng:random(#different)] end
    return assert(candidates[1],"No trainer replacement for species "..original)
  end

  local function themeTrainers(game, parties, rng)
    local groups, granted = {}, {}
    for i, spec in ipairs(specialists) do
      local ids = {}
      for _, tid in ipairs(spec) do ids[tid] = true end
      if spec.map then
        for _, npc in ipairs(assert(game.data.maps[spec.map]).objects) do
          local tid = Sight.getTrainerId({def=npc})
          if tid and parties[tid] then ids[tid] = true end
        end
      end
      local options = {}
      for kind=Types.ID.NORMAL,Types.ID.DARK do
        local viable = kind~=Types.ID.MYSTERY
        for tid in pairs(ids) do
          for _, row in ipairs(parties[tid]) do
            if #pool(row.species,kind)==0 then viable=false; break end
          end
          if not viable then break end
        end
        if viable then table.insert(options,rng:random(#options+1),kind) end
      end
      groups[i] = {ids=ids,options=options}
    end
    -- Bipartite matching keeps all twelve themes distinct even when the last
    -- trainer can only use a type already drawn by an earlier trainer.
    local function assign(index, visited)
      for _, kind in ipairs(groups[index].options) do
        if not visited[kind] then
          visited[kind] = true
          if not granted[kind] or assign(granted[kind],visited) then
            granted[kind] = index
            return true
          end
        end
      end
    end
    for i=1,#groups do assert(assign(i,{}),"Unable to match trainer specialties") end
    local themes = {}
    for kind, index in pairs(granted) do
      for tid in pairs(groups[index].ids) do themes[tostring(tid)] = kind end
    end
    return themes
  end

  local function rivalTeam(balls,rng)
    local used, mapping = {}, {}
    for _, id in ipairs(balls or {1,4,7}) do used[roots[id]] = true end
    for _, line in ipairs(rivalLines) do
      local options, best, closest = {}, math.huge, {}
      for _, path in ipairs(paths[#line]) do
        if not used[roots[path[1]]] and roots[path[1]]~=roots[line[1]] then
          local gap = 0
          for stage, id in ipairs(path) do
            gap = math.max(gap,math.abs(statTotal(id)-statTotal(line[stage])))
          end
          if gap<=tolerance then options[#options+1] = path end
          if gap<best then best,closest=gap,{} end
          if gap==best then closest[#closest+1] = path end
        end
      end
      if #options==0 then options=closest end
      local chosen = options[rng:random(#options)]
      used[roots[chosen[1]]] = true
      for stage, id in ipairs(line) do mapping[id] = chosen[stage] end
    end
    return mapping
  end

  function R.roll(game, balls, seed)
    prepare()
    local rng = love.math.newRandomGenerator(seed)
    local parties = {}
    local pack = assert(Trainers.pack())
    for tid=1,pack.trainerCount do
      local trainer = pack.trainers[tid]
      if trainer and #trainer.party>0 then parties[tid] = leaders.party(tid,trainer.party) end
    end
    local plan = {seed=seed,teams={},themes=themeTrainers(game,parties,rng)}
    local rival = rivalTeam(balls,rng)
    for tid=1,pack.trainerCount do
      local rows = parties[tid]
      if rows then
        local team, used = {}, {}
        local class = pack.trainers[tid].class
        local blue = class==Class.TRAINER_CLASS_RIVAL_EARLY or class==Class.TRAINER_CLASS_RIVAL_LATE or class==Class.TRAINER_CLASS_CHAMPION
        for slot, row in ipairs(rows) do
          local id
          if blue then
            if slot==#rows then id=row.species -- the ball choice is resolved by Trainers.foeFromId
            else id=assert(rival[row.species],"Unexpected rival partner") end
          else
            id=drawSpecies(row.species,plan.themes[tostring(tid)],used,rng)
          end
          team[slot],used[id] = id,true
        end
        plan.teams[tostring(tid)] = team
      end
    end
    return plan
  end

  function R.party(plan, native, tid, towerKey)
    local rows, team
    if towerKey then
      -- Tower rows scale with the player's level and all use trainer ID zero.
      -- The course/floor/opponent key gives each a stable draw of its own.
      prepare()
      local rng = love.math.newRandomGenerator(plan.seed+towerKey)
      rows, team = native, {}
      local used = {}
      for slot, row in ipairs(rows) do
        local id = drawSpecies(row.species,nil,used,rng)
        team[slot],used[id] = id,true
      end
    else
      rows,team = leaders.party(tid,native),assert(plan.teams[tostring(tid)])
      -- Fill the middle slot in two-member playtest saves without rerolling either end.
      if tid==415 and #team==2 then
        prepare()
        local middle=drawSpecies(rows[2].species,plan.themes["415"],{[team[1]]=true,[team[2]]=true},
          love.math.newRandomGenerator(plan.seed+tid))
        team={team[1],middle,team[2]}
      end
    end
    assert(#rows==#team)
    for slot, row in ipairs(rows) do
      local original = row.kantoOriginalStarter or row.species
      local authored = leaders.lateParties[tid] and leaders.lateParties[tid][slot]
        or (leaders.movesets[tid] or {})[original]
      local moves = authored and (authored.slotMoves and authored.slotMoves[slot] or authored.moves)
      row.kantoTrainerKit = moves and #moves or 4
      row.species = row.kantoOriginalStarter and row.species or team[slot]
      row.moves, row.nickname = nil, nil
    end
    return rows
  end
  return R
end
