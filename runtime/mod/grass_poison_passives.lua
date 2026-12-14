local Types = require("src.core.game3.battle.types").ID

return function(s, kernel, has)
  local w, B, S = s.world, kernel.behaviors, kernel.sim
  -- Keep cooldowns and the spent revival with the individual through party switches.
  local histories = {}
  if s.track then s.track(histories) end
  w.passiveCooldown("clinging_growth",histories,"clingReady")
  w.passiveCooldown("venomous",histories,"venomReady")
  w.passiveCooldown("sludge_skin",histories,"sludgeReady")
  w.passiveCooldown("toxic_hunger",histories,"hungerReady")
  w.passiveChecks.perennial = function(a)
    local state=histories[a.battler.mon]
    if not state or not state.revivedAt then return "ready" end
  end
  w.passiveChecks.take_root = function(a)
    if a.statuses.take_root then return "active" end
  end
  local function history(a)
    local mon = a.battler.mon
    if not histories[mon] then histories[mon] = {} end
    return histories[mon]
  end

  local function active(a)
    return a and a.hp>0 and not a.withdrawn and w.actors[a.id]==a
  end

  local function healFraction(a,state,amount)
    if a.hp>=a.maxHP then state.fraction=0; return end
    amount = (state.fraction or 0)+amount
    local whole = math.floor(amount+1e-8)
    if whole>0 then B.heal(a,whole) end
    state.fraction = a.hp<a.maxHP and amount-whole or 0
  end

  w.onLethalDamage = function(a)
    if not has(a,"perennial") or a.withdrawn or w.actors[a.id]~=a then return end
    local state = history(a)
    if state.revivedAt then return end
    state.revivedAt = w.time
    a.hp = math.max(1,math.floor(a.maxHP*.05))
    a.invulnerable = math.max(a.invulnerable,2)
    a.statuses.perennial = {remaining=2,elapsed=0,ticks=0}
    a.onHealthChange(a,a.hp)
  end
  w.revivalProtected = function(a)
    local state = a.battler and histories[a.battler.mon]
    return state and state.revivedAt and w.time<state.revivedAt+2-1e-8
  end

  local function cling(defender,attacker)
    local root = attacker.statuses.root
    local vineSeconds = .8
    local duration = math.max(vineSeconds,(root and root.remaining or 0)/(attacker.negativeDurationScale or 1))
    if not B.status(attacker,{status="root",status_duration=duration},w,defender) then return end
    attacker.statuses.root.vinesStarted = w.time
    attacker.statuses.root.vineSeconds = vineSeconds*(attacker.negativeDurationScale or 1)
    -- Only the three seconds after the root apply the movement penalty.
    if B.status(attacker,{status="clinging_growth",status_duration=vineSeconds+3,status_multiplier=.8},w,defender) then
      attacker.statuses.clinging_growth.slowSeconds=3*(attacker.negativeDurationScale or 1)
    end
    return true
  end

  local function poison(a,b,cast)
    if cast.venomousChecked then return end
    cast.venomousChecked = true
    local state = history(a)
    local mon,old = b.battler,b.statuses.poison
    if w.time<(state.venomReady or 0) or not mon or mon.type1==Types.POISON or mon.type2==Types.POISON
      or mon.type1==Types.STEEL or mon.type2==Types.STEEL or b.statuses.toxic or (old and old.remaining>=5) then return end
    if B.roll(w,.2) and B.status(b,{status="poison",status_duration=5},w,a) then
      w.passiveUsed(a)
      state.venomReady = w.time+5
      local effect = b.statuses.poison
      effect.sourceActor = a
      if old then effect.elapsed,effect.ticks=old.elapsed,old.ticks end
    end
  end

  local afterHit = w.afterHit
  w.afterHit = function(a,b,recipe,cast,damage,shot)
    local wasPoisoned = b.statuses.poison or b.statuses.toxic
    afterHit(a,b,recipe,cast,damage,shot)
    if damage<=0 then return end

    if has(b,"sludge_skin") then
      local state=history(b)
      if w.time>=(state.sludgeReady or 0) and not (cast.sludgeSkin and cast.sludgeSkin[b.battler.mon]) then
        cast.sludgeSkin=cast.sludgeSkin or {}
        cast.sludgeSkin[b.battler.mon]=true
        w.passiveUsed(b)
        state.sludgeReady=w.time+8
        s.surfaces:depositSludge(b.x,b.y,20,b,w.time+4)
      end
    end

    if not active(a) or not S.hostile(a,b) then return end
    if active(b) and has(b,"clinging_growth") and not shot and B.config(recipe).kind=="melee" then
      local state=history(b)
      local mon=b.battler.mon
      cast.clingingGrowth=cast.clingingGrowth or {}
      if not cast.clingingGrowth[mon] then
        cast.clingingGrowth[mon]=true
        if w.time>=(state.clingReady or 0) and B.roll(w,.25) and cling(b,a) then
          w.passiveUsed(b)
          state.clingReady=w.time+6
        end
      end
    end
    if has(a,"venomous") then
      poison(a,b,cast)
    elseif has(a,"toxic_hunger") and wasPoisoned and not cast.toxicHunger then
      local state=history(a)
      if w.time>=(state.hungerReady or 0) then
        w.passiveUsed(a)
        state.hungerReady,cast.toxicHunger=w.time+6,true
        healFraction(a,state,math.max(1,a.maxHP*.05))
      end
    end
  end

  local after = w.afterStep
  w.afterStep = function(dt)
    after(dt)
    if w.winner then return end
    for _,a in ipairs(w.actors) do
      if active(a) and has(a,"take_root") then
        local state=history(a)
        local previous = w.time-dt
        local seconds = math.max(0,math.min(dt,(state.rootUntil or previous)-previous))
        if seconds>0 then healFraction(a,state,a.maxHP*.02*seconds) end
        if not state.lastStep or math.abs(previous-state.lastStep)>1e-7 then state.still=0 end
        if a.voluntaryMotion or (state.x and (a.x~=state.x or a.y~=state.y)) then
          state.still=0
        else
          state.still=state.still+dt
          if state.still>=1-1e-8 then
            state.still=state.still-1
            state.rootUntil=w.time+5
          end
        end
        local remaining=(state.rootUntil or 0)-w.time
        if remaining>1e-8 then
          local status=a.statuses.take_root or {ticks=0}
          status.remaining,status.elapsed=remaining,5-remaining
          a.statuses.take_root=status
        else
          a.statuses.take_root=nil
        end
        state.lastStep,state.x,state.y=w.time,a.x,a.y
      end
    end
  end
end
