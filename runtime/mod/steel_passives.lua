local Types = require("src.core.game3.battle.types")

return function(s, kernel, has, moveType)
  local w, S, B = s.world, kernel.sim, kernel.behaviors
  local tempers, mirrorReady = {}, {}
  if s.track then s.track(tempers,mirrorReady) end

  w.passiveCooldown("mirrored_surface",mirrorReady)
  w.temperedWard = function(actor)
    local state = has(actor, "tempered") and tempers[actor.battler.mon]
    return state and state.ward
  end

  local guard = w.guardDirectDamage
  w.guardDirectDamage = function(target, amount, owner, recipe, cast)
    if has(target, "plating") and recipe and recipe.category == "physical" then
      -- Round the reduction over the whole volley, separately for each target.
      cast.platingRemainder = cast.platingRemainder or {}
      local mon = target.battler.mon
      local discount = amount * 12 + (cast.platingRemainder[mon] or 50)
      cast.platingRemainder[mon] = discount % 100
      if discount>=100 then w.passiveUsed(target) end
      return amount - math.floor(discount / 100)
    end
    local ward = w.temperedWard(target)
    if ward and recipe and ward.element == (cast.damageType or moveType(owner, recipe)) then
      local mon = target.battler.mon
      tempers[mon] = nil
      cast.temperedSeen = cast.temperedSeen or {}
      cast.temperedSeen[mon] = true
      return math.max(1, math.floor(amount * .6 + .5))
    end
    return guard(target, amount, owner, recipe, cast)
  end

  local hit = w.afterHit
  w.afterHit = function(owner, target, recipe, cast, amount, shot)
    hit(owner, target, recipe, cast, amount, shot)
    if amount <= 0 or target.hp <= 0 or not has(target, "tempered") then return end
    local mon = target.battler.mon
    cast.temperedSeen = cast.temperedSeen or {}
    if cast.temperedSeen[mon] then return end
    cast.temperedSeen[mon] = true
    local state = tempers[mon] or {lastHit={}}
    tempers[mon] = state
    if state.ward then return end
    local element = cast.damageType or moveType(owner, recipe)
    local last = state.lastHit[element]
    if last and w.time - last <= 5 + 1e-8 then
      local label = Types.name(element):lower():gsub("^%l", string.upper)
      state.ward = {element=element, label=label}
      state.lastHit = nil
    else
      state.lastHit[element] = w.time
    end
  end

  local function redirect(p, mirror)
    local shooter = mirror.shooter
    local dx, dy = S.normalize(shooter.x + shooter.hurtX - p.x, shooter.y + shooter.hurtY - p.y)
    if dx == 0 and dy == 0 then dx, dy = -p.dx, -p.dy end
    p.dx, p.dy = dx, dy
    p.facing = S.facing(dx, dy, p.facing)
    p.caster, p.owner, p.attack = mirror.defender, mirror.defender.id, mirror.cast
    p.returnTarget, p.tFollowPoint = shooter, nil
    p.distance, p.grounded, p.emission = 0, nil, nil
    if p.legHits then p.legHits,p.returnLeg,p.hitOnFlight={},nil,nil end
    if p.pWave then p.pWave = {x=p.x, y=p.y, dx=dx, dy=dy} end
  end

  -- Also covers particles emitted later by a held move or delayed volley.
  local step = w.stepProjectile
  w.stepProjectile = function(p, recipe, dt)
    if p.attack and p.attack.mirrorReturn then redirect(p, p.attack.mirrorReturn) end
    return step(p, recipe, dt)
  end

  w.mirrorProjectile = function(p, shooter, defender)
    if not has(defender, "mirrored_surface") or not S.hostile(shooter, defender) then return false end
    local cast, mon = p.attack, defender.battler.mon
    if cast.isMirrorReturn then return false end
    cast.mirrorChecked = cast.mirrorChecked or {}
    if cast.mirrorChecked[mon] then return false end
    cast.mirrorChecked[mon] = true
    if w.time < (mirrorReady[mon] or 0) or not B.roll(w, .25) then return false end
    w.passiveUsed(defender)
    mirrorReady[mon] = w.time + 5
    -- One return cast keeps multihit limits and charged power, with fresh
    -- target/damage bookkeeping independent of shots that already landed.
    local returning = {id=cast.id, isMirrorReturn=true, key=p.key, hydroPower=cast.hydroPower,
      stockCount=cast.stockCount, damageScale=cast.damageScale, mistyNativePower=cast.mistyNativePower,
      tHelpingHandMultiplier=cast.tHelpingHandMultiplier, facing=S.facing(-p.dx,-p.dy), dx=-p.dx, dy=-p.dy}
    local mirror = {defender=defender, shooter=shooter, cast=returning}
    cast.mirrorReturn = mirror
    for _, live in ipairs(w.projectiles) do
      if live.attack == cast and not live.ended then redirect(live, mirror) end
    end
    S.effect(w, defender.hitEffect, p.x, p.y, p.facing)
    return true
  end
end
