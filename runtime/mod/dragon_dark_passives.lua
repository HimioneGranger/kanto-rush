local Types = require("src.core.game3.battle.types")

return function(s, kernel, has, moveType, combinationPercent)
  local w, sim = s.world, kernel.sim
  local wards, powers, siphonReady = {}, {}, {}
  if s.track then s.track(wards,powers,siphonReady) end

  w.passiveCooldown("siphon",siphonReady)
  local function current(states, actor, passive)
    local state = has(actor, passive) and states[actor.battler.mon]
    if state and state.expires > w.time then return state end
  end
  w.scaleWard = function(actor) return current(wards, actor, "scale_ward") end
  w.gatheringPower = function(actor) return current(powers, actor, "gathering_power") end

  local guard = w.guardDirectDamage
  w.guardDirectDamage = function(target, amount, owner, recipe, cast)
    local ward = w.scaleWard(target)
    if ward and recipe and (cast.damageType or moveType(owner, recipe)) == ward.element then
      return math.max(1, math.floor(amount * .7))
    end
    return guard(target, amount, owner, recipe, cast)
  end

  local boost = w.boostDirectDamage
  w.boostDirectDamage = function(owner, target, cast, amount)
    amount = boost(owner, target, cast, amount)
    if not sim.hostile(owner, target) then return amount end
    local percent = combinationPercent(owner,cast)
    local power = w.gatheringPower(owner)
    if power then
      percent = 5 * power.stacks
    elseif has(owner, "opportunist") and w.oContactMoves.recovering(w, target) then
      w.passiveUsed(owner)
      percent = 25
    end
    if percent == 0 then return amount end
    -- Small hits in a volley share rounding so a 1 HP pellet can earn its bonus.
    cast.damageRemainders = cast.damageRemainders or {}
    local bonus = amount * percent + (cast.damageRemainders[target] or 50)
    cast.damageRemainders[target] = bonus % 100
    return amount + math.floor(bonus / 100)
  end

  local hit = w.afterHit
  w.afterHit = function(owner, target, recipe, cast, damage, shot)
    hit(owner, target, recipe, cast, damage, shot)
    if damage <= 0 or not sim.hostile(owner, target) then return end

    local effectiveness = cast.effectiveness and cast.effectiveness[target]
    if has(target, "scale_ward") and target.hp > 0 and effectiveness and effectiveness > 1 then
      local mon = target.battler.mon
      cast.wardGranted = cast.wardGranted or {}
      if not cast.wardGranted[mon] then
        cast.wardGranted[mon] = true
        local element = cast.damageType or moveType(owner, recipe)
        local label = Types.name(element):lower():gsub("^%l", string.upper)
        wards[mon] = {element=element, label=label, expires=w.time+5}
      end
    end
    if owner.hp <= 0 or owner.withdrawn or w.actors[owner.id] ~= owner then return end
    local mon = owner.battler.mon
    if has(owner, "gathering_power") and not cast.powerChecked then
      cast.powerChecked = true
      local power = w.gatheringPower(owner) or {moves={}, stacks=0}
      local key = (recipe.borrowedFrom or recipe.id):match("[^:]+$")
      if not power.moves[key] then
        power.moves[key] = true
        power.stacks = math.min(3, power.stacks + 1)
        power.expires = w.time + 5
        powers[mon] = power
      end
    elseif has(owner, "siphon") and not cast.siphoned and w.time >= (siphonReady[mon] or 0) and target.stamina > 0 then
      local stolen = math.min(5, target.stamina)
      target.stamina = target.stamina - stolen
      owner.stamina = math.min(100, owner.stamina + stolen)
      w.passiveUsed(owner)
      siphonReady[mon], cast.siphoned = w.time + 5, true
    end
  end

  local walk = w.walkSpeedScale
  w.walkSpeedScale = function(actor, mx, my)
    local scale = walk(actor)
    if not mx or not has(actor, "hunter") then return scale end
    local foe = w.focusedOpponent(actor)
    if foe then
      local dx, dy = foe.x - actor.x, foe.y - actor.y
      local approaching = mx*dx + my*dy
      if approaching > 1e-6 then w.passiveUsed(actor); return scale * 1.2 end
    end
    return scale
  end
end
