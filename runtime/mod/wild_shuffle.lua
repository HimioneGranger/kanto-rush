local Pokemon = require("src.core.game3.pokemon")
local Sections = require("src.import.gba.map_sections_extract")
local Shuffle = {}

-- The field bridge marks scripted, legendary, roaming and Safari fights
-- singleWild. The native fallback keeps their individual flags instead.
function Shuffle.baseCatchRate(nextHook, mon, battle, session)
  local rate = nextHook()
  if not (session and session.modData and session.modData.kantoWildShuffle)
    or battle.singleWild or battle.wildScripted or battle.legendary or battle.roamer or battle.safari then
    return rate
  end
  local level = mon and mon.level
  if not level or level < 2 or level > 20 then return rate end
  local minimum = level <= 5 and 120 or level <= 10 and 100 or level <= 15 and 80 or 60
  return math.max(rate, minimum)
end

-- Nearby stretches where seeing a different species on the next route matters.
local neighbors = {}
for i, stretch in ipairs({
  {"ROUTE_1", "ROUTE_22", "ROUTE_2", "VIRIDIAN_FOREST", "ROUTE_3"},
  {"ROUTE_4", "ROUTE_24", "ROUTE_25", "ROUTE_5", "ROUTE_6", "ROUTE_11"},
  {"ROUTE_9", "ROUTE_10", "ROUTE_8", "ROUTE_7"},
  {"ROUTE_12", "ROUTE_13", "ROUTE_14", "ROUTE_15"},
  {"ROUTE_16", "ROUTE_17", "ROUTE_18"},
}) do
  for _, name in ipairs(stretch) do neighbors["FR_"..name] = i end
end

local function phase(map)
  if map:find("CERULEAN_CAVE") or map:find("RUBY_PATH") or map:find("THREE_ISLAND_PORT")
    or map:match("^FR_FOUR_ISLAND") or map:match("^FR_FIVE_ISLAND")
    or map:match("^FR_SIX_ISLAND") or map:match("^FR_SEVEN_ISLAND") then return "postgame" end
  if map:find("ISLAND") and (map:find("SEVII_") or map:match("^FR_TWO_ISLAND")
    or map:match("^FR_THREE_ISLAND")) or map:find("MT_EMBER") then return "sevii" end
  return "mainland"
end

local function habitat(map, method)
  if method ~= "land" then return method end
  if map:find("CAVE") or map:find("TUNNEL") or map:find("MT_MOON")
    or map:find("SEAFOAM") or map:find("VICTORY_ROAD") or map:find("RUBY_PATH")
    or map:find("SUMMIT_PATH") then return "cave" end
  if map:find("MANSION") or map:find("POWER_PLANT") then return "building" end
  return "grass"
end

function Shuffle.statTotal(species)
  local t = assert(Pokemon.stats(species))
  return t.hp + t.atk + t.def + t.spa + t.spd + t.spe
end

-- Definition templates never change during a roll. Each record describes one
-- species across every floor and encounter method in its named map section.
local function populations(game, policy, plan)
  local areas, nodes, stationary = {}, {}, {}
  local function areaOf(map)
    local section = Sections.getInfo(game.data.maps[map].regionMapSectionId, map)
    return section.resolved and section.id or map
  end
  for map, species in pairs(policy.stationary) do
    local area = areaOf(map)
    stationary[area] = stationary[area] or {}
    for dex in pairs(species) do stationary[area][Pokemon.speciesFromNational(dex)] = true end
  end
  stationary[areaOf("FR_POWER_PLANT")][137] = true
  policy.eachWildPool(function(pool, variant)
    policy.addHabitats(pool, plan)
    local map = pool.map
    local area = areaOf(map)
    areas[area] = areas[area] or {}
    local shares, total = {}, 0
    for i, row in ipairs(pool.slots) do
      local w = pool.weights[i]
      if w > 0 then
        local id = row.species
        local share = shares[id] or {weight=0, levels=0}
        shares[id] = share
        share.weight = share.weight + w
        share.levels = share.levels + w * (row.minLevel + row.maxLevel) / 2
        total = total + w
      end
    end
    for id, share in pairs(shares) do
      local node = areas[area][id]
      if not node then
        node = {area=area, id=id, maps={}, parts={}, stats=Shuffle.statTotal(id)}
        nodes[#nodes+1], areas[area][id] = node, node
      end
      node.maps[map] = true
      if pool.method == "land" then node.stretch = neighbors[map] or node.stretch end
      local kind = phase(map).."/"..habitat(map, pool.method)
      table.insert(node.parts, {kind=kind, chance=share.weight/total, level=share.levels/share.weight})
      -- Keep script-dependent, transient and switchable populations in place.
      if (stationary[area] and stationary[area][id]) or variant or map:find("_CHAMBER$") or map:find("POKEMON_TOWER")
        or map:find("SSANNE") or not policy.wildAllowed(map, Pokemon.national(id)) then
        node.fixed = true
      end
      -- These two grass encounters are available before the player needs the
      -- HMs. Whoever inherits them must still be able to do the field work.
      if map == "FR_ROUTE_25" and id == 1 then node.cut = true end
      if map == "FR_ROUTE_6" and id == 7 then node.surfStrength = true end
    end
  end)
  for _, node in ipairs(nodes) do
    node.mapCount = 0
    for _ in pairs(node.maps) do node.mapCount = node.mapCount + 1 end
    table.sort(node.parts, function(a,b)
      if a.kind ~= b.kind then return a.kind < b.kind end
      if a.chance ~= b.chance then return a.chance < b.chance end
      return a.level < b.level
    end)
  end
  table.sort(nodes, function(a,b)
    if a.area ~= b.area then return a.area < b.area end
    return a.id < b.id
  end)
  return nodes, stationary
end

-- A 200-point base-stat gap retains 80% of the weight of an exact match
-- when other preferences are equal.
function Shuffle.matchWeight(statDelta, otherDifference)
  return 1 / (1 + otherDifference + statDelta/800)
end

local function fit(a, b)
  if a.mapCount ~= b.mapCount or #a.parts ~= #b.parts then return end
  if a.cut and not Pokemon.canLearnTmIndex(b.id, 50) then return end
  if a.surfStrength and not (Pokemon.canLearnTmIndex(b.id, 52) and Pokemon.canLearnTmIndex(b.id, 53)) then return end
  local difference = 0
  for i, p in ipairs(a.parts) do
    local q = b.parts[i]
    local ratio = math.max(p.chance,q.chance) / math.min(p.chance,q.chance)
    local levels = math.abs(p.level-q.level)
    if p.kind ~= q.kind or ratio > 2 or levels > 16 then return end
    difference = difference + ratio-1 + levels/24
  end
  return Shuffle.matchWeight(math.abs(a.stats-b.stats), difference/#a.parts)
end

function Shuffle.roll(game, policy, seed)
  local plan = {seed=seed, maps={}, roster=251, omitWildVictreebel=true}
  local nodes, occupied = populations(game, policy, plan)
  local rng = love.math.newRandomGenerator(seed)
  local counts = {}
  for i, a in ipairs(nodes) do
    occupied[a.area] = occupied[a.area] or {}
    occupied[a.area][a.id] = true
    if a.stretch then
      local c = counts[a.stretch] or {}
      counts[a.stretch] = c
      c[a.id] = (c[a.id] or 0) + 1
    end
    local j = rng:random(i)
    nodes[i], nodes[j] = nodes[j], a
  end
  local function diversity(a, incoming)
    if not a.stretch then return 0 end
    local c = counts[a.stretch]
    return ((c[incoming] or 0) == 0 and 1 or 0) - (c[a.id] == 1 and 1 or 0)
  end
  local function replace(a, incoming)
    a.fixed = true
    occupied[a.area][a.id], occupied[a.area][incoming] = nil, true
    if a.stretch then
      local c = counts[a.stretch]
      c[a.id], c[incoming] = c[a.id]-1, (c[incoming] or 0)+1
    end
    for map in pairs(a.maps) do
      local swaps = plan.maps[map] or {}
      plan.maps[map] = swaps
      swaps[tostring(a.id)] = incoming
    end
  end
  for i, a in ipairs(nodes) do
    if not a.fixed then
      local partner, sum = nil, 0
      for j=i+1,#nodes do
        local b = nodes[j]
        if not b.fixed and a.area ~= b.area and a.id ~= b.id
          and not occupied[a.area][b.id] and not occupied[b.area][a.id] then
          local weight = fit(a,b)
          if weight and (not (b.cut or b.surfStrength) or fit(b,a)) then
            local gain = a.stretch == b.stretch and 0 or diversity(a,b.id) + diversity(b,a.id)
            -- Protect the opening stretch even if a later stretch would benefit.
            if gain >= 0 and (a.stretch ~= 1 or b.stretch == 1 or diversity(a,b.id) >= 0)
              and (b.stretch ~= 1 or a.stretch == 1 or diversity(b,a.id) >= 0) then
              weight = weight * 4^gain
              sum = sum + weight
              -- Weighted reservoir sampling gives each eligible partner a
              -- final probability of its own weight divided by their sum.
              if rng:random()*sum < weight then partner = b end
            end
          end
        end
      end
      if partner then replace(a,partner.id); replace(partner,a.id) end
    end
  end
  return plan
end

-- Keep cached ROM rows immutable across pools, saves and returns to the title.
function Shuffle.apply(pool, plan)
  local swaps = plan and plan.maps[pool.map]
  if not swaps then return end
  local slots = {}
  for i, row in ipairs(pool.slots) do
    local id = swaps[tostring(row.species or row[1])]
    if id then
      local copy = {}
      for k,v in pairs(row) do copy[k] = v end
      if row.species then copy.species = id else copy[1] = id end
      row = copy
    end
    slots[i] = row
  end
  pool.slots = slots
end

return Shuffle
