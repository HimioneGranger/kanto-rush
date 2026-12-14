local Pokemon = require("src.core.game3.pokemon")
local Damage = require("src.core.game3.battle.damage")
local Types = require("src.core.game3.battle.types").ID
local P = {}
local definitions = {}
P.definitions = definitions
local function passive(id, name, description)
  definitions[id] = {id=id, name=name, description=description}
  return id
end
local pools = {
  [Types.STEEL] = {
    passive("plating", "Plating", "Take 12% less Physical damage."),
    passive("tempered", "Tempered", "Two hits of one type build a ward."),
    passive("mirrored_surface", "Mirrored Surface", "May reflect an entire projectile volley."),
  },
  [Types.DRAGON] = {
    passive("scale_ward", "Scale Ward", "Resist the type of a super-effective hit."),
    passive("gathering_power", "Gathering Power", "Land different moves to build damage."),
    passive("majestic", "Majestic", "Resist slows and recover from stuns."),
  },
  [Types.DARK] = {
    passive("opportunist", "Opportunist", "Deal 25% more during a foe's recovery."),
    passive("hunter", "Hunter", "Move faster toward your target."),
    passive("siphon", "Siphon", "Hits can steal up to 5 stamina."),
  },
  [Types.BUG] = {
    passive("shed_skin", "Shed Skin", "Harmful conditions last 30% less time."),
    passive("swarm", "Swarm", "Low HP halves attack stamina costs."),
    passive("sticky_contact", "Sticky Contact", "Melee hits can slow foes for 3 s."),
  },
  [Types.GHOST] = {
    passive("haunting_step", "Haunting Step", "Dodge through a foe, hit to regain STA."),
    passive("lingering_fear", "Lingering Fear", "Near misses slow enemy stamina regen."),
    passive("last_wisp", "Last Wisp", "Heal once when an opponent faints."),
  },
  [Types.ICE] = {
    passive("frostbite", "Frostbite", "Your hits can slow a foe for 4 s."),
    passive("ice_armor", "Ice Armor", "After 5 s, halve the next direct hit."),
    passive("cold_trail", "Cold Trail", "Ice moves let you leave an icy trail."),
  },
  [Types.PSYCHIC] = {
    passive("interrogator", "Interrogator", "Deal more damage to confused foes."),
    passive("mind_shield", "Mind Shield", "Spending move stamina builds a shield."),
    passive("insight", "Insight", "Lock on to evade that foe more often."),
  },
  [Types.GROUND] = {
    passive("compacted", "Compacted", "Standing still armors move startup."),
    passive("firm_footing", "Firm Footing", "Resist pushes and terrain penalties."),
    passive("sand_wake", "Sand Wake", "Dodges leave dust that spoils aim."),
  },
  [Types.ROCK] = {
    passive("stone_guard", "Stone Guard", "Periodically halve an incoming hit."),
    passive("heavy_impact", "Heavy Impact", "Physical hits push foes farther."),
    passive("wall_shelter", "Wall Shelter", "Walls boost Defense and stamina regen."),
  },
  [Types.GRASS] = {
    passive("take_root", "Take Root", "Stand still 1 s to heal 10% over 5 s."),
    passive("perennial", "Perennial", "Revive once with 2 s of protection."),
    passive("clinging_growth", "Clinging Growth", "May root and slow melee attackers."),
  },
  [Types.POISON] = {
    passive("venomous", "Venomous", "Damaging moves may poison a foe."),
    passive("toxic_hunger", "Toxic Hunger", "Hit a poisoned foe to heal 5% HP."),
    passive("sludge_skin", "Sludge Skin", "Hits leave a 20 px patch of sludge."),
  },
  [Types.FIRE] = {
    passive("smolder", "Smolder", "Damaging moves may burn the foe."),
    passive("hot_blood", "Hot Blood", "Low HP boosts speed and windup by 20%."),
    passive("cinder_step", "Cinder Step", "Dodging leaves a 5 s trail of fire."),
  },
  [Types.FLYING] = {
    passive("fleet", "Fleet", "Move 12% faster in combat."),
    passive("tailwind", "Tailwind", "Evade a hit for 5 s of 50% extra speed."),
    passive("glancing_flight", "Glancing Flight", "Moving softens projectile hits."),
  },
  [Types.NORMAL] = {
    passive("composure", "Composure", "Stand still to raise both defenses."),
    passive("versatility", "Versatility", "Switch move types to save stamina."),
    passive("well_nourished", "Well Nourished", "Battle medicine is twice as potent."),
  },
  [Types.ELECTRIC] = {
    passive("capacitor", "Capacitor", "35% chance to stun melee attackers."),
    passive("electrostatic", "Electrostatic", "Ignore accuracy and evasion penalties."),
    passive("quick_charge", "Quick Charge", "Rest 1.5 s for 50% faster windup."),
  },
  [Types.WATER] = {
    passive("water_skin", "Water Skin", "Wet ground heals up to 20 times a fight."),
    passive("flowing_footwork", "Flowing Footwork", "Dodges travel farther."),
    passive("drench", "Drench", "Water moves give longer-lasting effects."),
  },
  [Types.FIGHTING] = {
    passive("second_wind", "Second Wind", "Melee hits refund a third of their cost."),
    passive("combination", "Combination", "Each move landed adds 10% to the next."),
    passive("braced", "Braced", "Take 30% less during Physical startup."),
  },
}
-- Build from permanent species data. A dual-type individual becomes eligible
-- when both complete pools ship, so all six choices are available on day one.
local choices = {}
function P.pool(species)
  if not species then return end
  if choices[species] then return choices[species] end
  if not Pokemon.isInternalSpecies(species) then return end
  local types = Pokemon.types(species)
  -- The native types accessor also returns Normal/Normal for a missing row.
  if not (Pokemon._types and Pokemon._types[species]) then return end
  local first, second = pools[types[1]], pools[types[2]]
  if not first or not second then return end
  local list = {}
  for _, id in ipairs(first) do list[#list+1] = definitions[id] end
  if first ~= second then
    for _, id in ipairs(second) do list[#list+1] = definitions[id] end
  end
  choices[species] = list
  return list
end

function P.resolve(mon)
  local species = Pokemon.speciesOf(mon)
  local options = P.pool(species)
  if not options then
    if species and mon.kantoPassiveSpecies ~= species then
      mon.kantoPassiveId, mon.kantoPassiveSpecies = nil, nil
    end
    return
  end
  if mon.kantoPassiveSpecies == species then
    for _, ability in ipairs(options) do
      if ability.id == mon.kantoPassiveId then return ability end
    end
  end
  -- No gameplay RNG is consumed when opening Summary, reloading or migrating.
  -- Mix the whole PID and both halves of the OT identity, then take a bucket
  -- from the high bits. Species gives each evolved form an independent draw.
  local trainer = tonumber(mon.otId) or 0
  local secret = trainer >= 65536 and math.floor(trainer / 65536) or tonumber(mon.otSecretId) or 0
  local hash = 317
  for _, value in ipairs({species, trainer % 65536, secret % 65536, mon.personality or 0}) do
    hash = (hash * 48271 + (tonumber(value) or 0)) % 2147483647
  end
  hash = (hash * 48271) % 2147483647
  hash = (hash * 48271) % 2147483647
  local ability = options[1 + math.floor(hash * #options / 2147483647)]
  mon.kantoPassiveId, mon.kantoPassiveSpecies = ability.id, species
  return ability
end

function P.attach(s, kernel, fireFlying, grassPoison, groundRock, icePsychic, bugGhost, dragonDark, steel, damaging)
  local w, B = s.world, kernel.behaviors
  local chains, healing = {}, {}
  w.combinationCount=function(a)
    local chain=a.battler and chains[a.battler.mon]
    return chain and chain.count or 0
  end
  local function has(actor, id)
    return actor and actor.battler and actor.battler.customPassive == id
  end
  local uses, shockReady = {}, {}
  -- The portrait reads the same cooldowns as combat. Drawing a cue never
  -- rolls a chance, spends a charge, or advances a timer.
  local flashes = {}
  if s.track then s.track(chains,healing,uses,shockReady,flashes) end
  w.passiveChecks = {}
  w.passiveUsed = function(a)
    local flash=flashes[a.battler.mon] or {}
    flash.id,flash.untilTime=a.battler.customPassive,w.time+.8
    flashes[a.battler.mon]=flash
  end
  w.passiveCooldown = function(id, timers, field)
    w.passiveChecks[id] = function(a)
      local value = timers[a.battler.mon]
      if field and value then value = value[field] end
      if w.time >= (value or 0) then return "ready" end
    end
  end
  w.passiveCue = function(a)
    if not a.battler or a.hp<=0 or a.withdrawn then return end
    local id = a.battler.customPassive
    local flash = flashes[a.battler.mon]
    if flash and flash.id==id and flash.untilTime>w.time then return "triggered" end
    local check = w.passiveChecks[id]
    if check then return check(a) end
  end
  w.passiveCooldown("capacitor",shockReady)
  w.passiveChecks.quick_charge = function(a) return a.quickChargeReady and "ready" end
  w.passiveChecks.hot_blood = function(a) return a.hp<a.maxHP*.5 and "active" end
  w.passiveChecks.flowing_footwork = function(a) return a.dodge and "active" end
  w.passiveChecks.majestic = function(a)
    return (a.hurt>0 or a.statuses.stun or a.statuses.slow) and "active"
  end
  w.onPassiveStatusApplied = function(a,status,owner,extended,harmful)
    if extended and has(owner,"drench") then w.passiveUsed(owner) end
    if harmful and has(a,"shed_skin") then w.passiveUsed(a) end
  end
  w.passiveChecks.braced = function(a)
    local startup = a.attack and not a.attack.released and a.attack or a.chargingHydro
    local move = startup and w.library.moves[startup.key]
    return move and move.category=="physical" and "active"
  end
  local function moveType(actor, recipe)
    if (recipe.borrowedFrom or recipe.id):match(":MOVE_HIDDEN_POWER$") then
      local _, element = Damage.hiddenPower(actor.battler.mon)
      return element
    end
    return Types[recipe.move_type]
  end
  local function memory(actor)
    local mon = actor.battler.mon
    if not uses[mon] then uses[mon] = {quiet=0, still=0, discountReady=0, composureReady=0} end
    return uses[mon]
  end
  w.composureReady=function(a)
    local state=a.battler and uses[a.battler.mon]
    return has(a,'composure') and w.time>=(state and state.composureReady or 0)
  end
  w.passiveCostScale = function(actor, key)
    if key == "dodge" or not has(actor, "versatility") then return 1 end
    local state = memory(actor)
    return state.lastType and state.lastType ~= moveType(actor, w.library.moves[key]) and w.time >= state.discountReady and .5 or 1
  end
  w.passiveChecks.versatility = function(a)
    for _,key in pairs(a.moves) do
      if w.library.moves[key] and w.passiveCostScale(a,key)<1 then return "ready" end
    end
  end
  local function accepted(actor, use, recipe)
    if has(actor, "versatility") then
      local state = memory(actor)
      use.costScale = w.passiveCostScale(actor, use.key)
      if use.costScale < 1 then state.discountReady = w.time + 2; w.passiveUsed(actor) end
      state.lastType = moveType(actor, recipe)
    elseif has(actor, "hot_blood") and actor.hp < actor.maxHP*.5 then
      use.startupRate = 1.2
    elseif has(actor, "quick_charge") then
      local state = memory(actor)
      if state.quiet >= 1.5 - 1e-8 then use.startupRate = 1.5; w.passiveUsed(actor) end
      state.quiet, actor.quickChargeReady = 0, nil
    end
  end
  -- Stored charging starts before a regular attack object exists. Its eventual
  -- discharge is part of that same input, including an early tap release.
  w.onStoredChargeStart = accepted
  local start = w.onAttackStarted
  w.onAttackStarted = function(actor, cast, recipe)
    if start then start(actor, cast, recipe) end
    if not actor.hydroFiring then accepted(actor, cast, recipe) end
    if has(actor,"combination") and damaging(w,recipe,cast) then
      -- An empty node represents a missed cast. Keep its predecessor on the
      -- cast so a projectile can still land after another move has started.
      local mon = actor.battler.mon
      cast.combinationMon, cast.combinationPrevious = mon, chains[mon]
      cast.combinationNode = {}
      chains[mon] = cast.combinationNode
    end
  end
  w.ignoresAccuracy = function(actor) return has(actor, "electrostatic") end
  w.itemEffectScale = function(actor) return has(actor, "well_nourished") and 2 or 1 end
  w.dodgeBonus = function(actor) return has(actor, "flowing_footwork") and 8 or 0 end
  w.statusDurationScale = function(owner, recipe)
    return recipe.move_type == "WATER" and has(owner, "drench") and 1.3 or 1
  end
  local reduce = w.reduceDirectHit
  w.reduceDirectHit = function(owner, target, recipe, cast, amount)
    if has(target, "braced") and w.passiveChecks.braced(target) then
      amount = math.max(1, math.floor(amount * .7))
      w.passiveUsed(target)
    end
    return reduce and reduce(owner, target, recipe, cast, amount) or amount
  end
  local afterHit = w.afterHit
  w.afterHit = function(owner, target, recipe, cast, damage, shot)
    if afterHit then afterHit(owner, target, recipe, cast, damage, shot) end
    if damage <= 0 or owner.hp <= 0 or owner.withdrawn then return end
    if has(target, "capacitor") and not shot and B.config(recipe).kind == "melee" then
      local mon = target.battler.mon
      cast.capacitorChecked = cast.capacitorChecked or {}
      if not cast.capacitorChecked[mon] then
        cast.capacitorChecked[mon] = true
        local stun = owner.statuses.stun
        if w.time >= (shockReady[mon] or 0) and B.roll(w, .35)
          and owner.battler and owner.battler.type1 ~= Types.GROUND and owner.battler.type2 ~= Types.GROUND
          and B.status(owner, {status="stun",status_duration=math.max(.6,stun and stun.remaining or 0)}, w, target) then
          shockReady[mon] = w.time + 4
          w.passiveUsed(target)
        end
      end
    end
    if has(owner, "second_wind") and not cast.secondWind and kernel.sim.hostile(owner,target)
      and B.config(recipe).kind == "melee" and (not shot or B.config(recipe).revision == "toss" or cast.vitalThrowDistance) then
      owner.stamina = math.min(100, owner.stamina + (cast.staminaPaid or 0) / 3)
      cast.secondWind = true
      w.passiveUsed(owner)
    elseif cast.combinationNode and owner.battler and cast.combinationMon == owner.battler.mon
      and not cast.combinationNode.count and kernel.sim.hostile(owner,target) then
      cast.combinationNode.count = 1 + (cast.combinationPrevious and cast.combinationPrevious.count or 0)
      w.passiveUsed(owner)
    end
  end
  w.waterSkinRemaining = function(a)
    local state=a.battler and healing[a.battler.mon]
    return has(a,"water_skin") and math.max(0,20-(state and state.pulses or 0)) or 0
  end
  w.passiveChecks.water_skin = function(a)
    local state = healing[a.battler.mon]
    if (state and state.pulses >= 20) or a.hp>=a.maxHP or a.toss or B.phaseAmount(a)>0 then return end
    local cell,i=s.surfaces:at(a.x,a.y)
    if i and not (cell and cell.ice) and ((cell and cell.wet) or s.surfaces:baseAt(i)=="water") then return "active" end
  end
  local afterStep = w.afterStep
  w.afterStep = function(dt)
    if afterStep then afterStep(dt) end
    if w.winner then return end
    for _, actor in ipairs(w.actors) do
      if actor.hp > 0 and not actor.withdrawn and (has(actor,"quick_charge") or has(actor,"composure")) then
        local state = memory(actor)
        if has(actor,"quick_charge") then
          state.quiet = math.min(1.5, state.quiet + dt)
          actor.quickChargeReady = state.quiet >= 1.5 - 1e-8
        else
          local continuous = state.lastStep and math.abs(w.time - dt - state.lastStep) < 1e-6
          if continuous and (actor.x ~= state.x or actor.y ~= state.y) then state.still = 0
          elseif not continuous then state.still = dt
          else state.still = state.still + dt end
          state.lastStep, state.x, state.y = w.time, actor.x, actor.y
          if state.still >= .75 - 1e-8 and w.time >= state.composureReady then
            state.composureReady, state.buffUntil = w.time + 10, w.time + 5
            actor.statuses.composure = {remaining=5,elapsed=0,ticks=0}
          elseif continuous and not actor.statuses.composure then
            state.buffUntil = nil
          elseif not continuous then
            local remaining = (state.buffUntil or 0) - w.time
            actor.statuses.composure = remaining > 0 and {remaining=remaining,elapsed=5-remaining,ticks=0} or nil
          end
        end
      end
      if has(actor, "water_skin") and actor.hp > 0 and not actor.withdrawn then
        local mon = actor.battler.mon
        local state = healing[mon]
        if w.passiveChecks.water_skin(actor) then
          if not state then
            state = {elapsed=0, fraction=0, pulses=0}
            healing[mon] = state
          end
          state.elapsed = state.elapsed + dt
          while state.elapsed >= 1-1e-8 and state.pulses < 20 and actor.hp < actor.maxHP do
            state.elapsed, state.pulses = state.elapsed-1, state.pulses+1
            local amount = state.fraction + actor.maxHP*.015
            local whole = math.floor(amount+1e-8)
            state.fraction = amount-whole
            if whole>0 then B.heal(actor,whole) end
          end
        elseif state and actor.hp >= actor.maxHP then
          state.elapsed, state.fraction = 0, 0
        end
      end
    end
  end
  fireFlying(s,kernel,has)
  grassPoison(s,kernel,has)
  groundRock(s,kernel,has)
  icePsychic(s,kernel,has,moveType)
  bugGhost(s,kernel,has,damaging)
  local function combinationPercent(owner,cast)
    if not cast.combinationNode or not owner.battler or cast.combinationMon ~= owner.battler.mon then return 0 end
    -- All contacts of one cast keep its first landed contact's multiplier.
    if cast.combinationNode.count then return (cast.combinationNode.count-1)*10 end
    return (cast.combinationPrevious and cast.combinationPrevious.count or 0)*10
  end
  dragonDark(s,kernel,has,moveType,combinationPercent)
  steel(s,kernel,has,moveType)
end
return P
