return function(s,kernel,has,moveType)
  local w,B,S=s.world,kernel.behaviors,kernel.sim
  local frostReady,minds={},{}
  if s.track then s.track(frostReady,minds) end

  w.passiveCooldown("frostbite",frostReady)
  local function active(a)
    return a and a.hp>0 and not a.withdrawn and w.actors[a.id]==a
  end
  w.boostDirectDamage=function(a,b,cast,amount)
    if not has(a,"interrogator") or not S.hostile(a,b) or not b.statuses.confuse then return amount end
    -- Carry rounding between pellets of the same attack against this foe.
    w.passiveUsed(a)
    cast.interrogatorRemainders=cast.interrogatorRemainders or {}
    local tenths=amount+(cast.interrogatorRemainders[b] or 5)
    cast.interrogatorRemainders[b]=tenths%10
    return amount+math.floor(tenths/10)
  end

  local hit=w.afterHit
  w.afterHit=function(a,b,r,c,damage,shot)
    hit(a,b,r,c,damage,shot)
    if damage<=0 or not has(a,"frostbite") or c.frostbiteChecked or not active(a) or not active(b) or not S.hostile(a,b) then return end
    c.frostbiteChecked=true
    local mon=a.battler.mon
    if w.time>=(frostReady[mon] or 0) and B.status(b,{status="frostbite",status_duration=4,status_multiplier=.75},w,a) then
      w.passiveUsed(a)
      frostReady[mon]=w.time+6
    end
  end

  -- Capacity and partial spending belong to the individual across switches.
  w.mindShield=function(a)
    local state=has(a,"mind_shield") and minds[a.battler.mon]
    local shield=state and state.shield
    if shield and shield.expires>w.time then return shield end
  end
  w.mindShieldProgress=function(a)
    local state=has(a,"mind_shield") and minds[a.battler.mon]
    return state and not w.mindShield(a) and state.spent or 0
  end
  w.moveStaminaSpent=function(a,amount)
    if not has(a,"mind_shield") or not active(a) or w.mindShield(a) then return end
    local mon=a.battler.mon
    local state=minds[mon] or {spent=0}
    minds[mon]=state
    state.spent=state.spent+amount
    if state.spent+1e-8>=35 then
      state.spent=0
      state.shield={hp=math.max(1,math.floor(a.maxHP*.07)),expires=w.time+5}
    end
  end
  local guard=w.guardDirectDamage
  w.guardDirectDamage=function(a,damage)
    if has(a,"ice_armor") then
      local plate=a.icePlate
      a.iceQuiet,a.icePlate=0,nil
      return plate and math.max(1,math.floor(damage*.5)) or damage
    end
    local shield=w.mindShield(a)
    if shield then
      local blocked=math.min(damage,shield.hp)
      shield.hp=shield.hp-blocked
      if shield.hp<=0 then minds[a.battler.mon].shield=nil end
      return damage-blocked
    end
    return guard(a,damage)
  end

  local ice=require("src.core.game3.battle.types").ID.ICE
  local start=w.onAttackStarted
  w.onAttackStarted=function(a,cast,recipe)
    if start then start(a,cast,recipe) end
    if has(a,"cold_trail") and moveType(a,recipe)==ice then
      a.statuses.cold_trail={remaining=2,expires=w.time+2,elapsed=0,ticks=0}
      w.passiveUsed(a)
    end
  end
  local function freezePath(a,x,y)
    local trail=a.statuses.cold_trail
    if not trail or trail.expires<=w.time or not has(a,"cold_trail") or (a.x==x and a.y==y) then return end
    local dx,dy=a.x-x,a.y-y
    local steps=math.ceil(math.sqrt(dx*dx+dy*dy)/4)
    for i=0,steps do s.surfaces:freeze(x+dx*i/steps,y+dy*i/steps,5,a) end
  end
  local travel=w.onDodgeTravel
  w.onDodgeTravel=function(a,d,x,y)
    travel(a,d,x,y)
    freezePath(a,x,y)
  end
  w.onWalkTravel=freezePath

  local function focus(a)
    if not active(a) then return end
    -- Field AI intentionally targets a foe even without a player lock input.
    local foe
    if a.id==1 then foe=w.actors[a.lockTarget or 0] else foe=S.target(w,a) end
    if active(foe) and S.hostile(a,foe) and B.trackable(foe) and (foe.teleportLockUntil or 0)<=w.time then return foe end
  end
  w.focusedOpponent=focus
  w.insightEvasion=function(a,attacker)
    if attacker and a.insightTarget==attacker and a.insightBattler==attacker.battler and (a.insightTime or 0)>=1-1e-8 and focus(a)==attacker then return .1 end
    return 0
  end
  local after=w.afterStep
  w.afterStep=function(dt)
    after(dt)
    if w.winner then return end
    for _,a in ipairs(w.actors) do
      local trail=a.statuses.cold_trail
      if trail then
        local remaining=trail.expires-w.time
        if remaining>0 then trail.remaining,trail.elapsed=remaining,2-remaining
        else a.statuses.cold_trail=nil end
      end
      if active(a) and has(a,"ice_armor") and not a.icePlate then
        a.iceQuiet=(a.iceQuiet or 0)+dt
        if a.iceQuiet>=5-1e-8 then a.icePlate=true end
      elseif has(a,"insight") then
        local foe=focus(a)
        if foe~=a.insightTarget or (foe and foe.battler~=a.insightBattler) then
          a.insightTime=0
          a.insightTarget,a.insightBattler=foe,foe and foe.battler
        end
        a.insightTime=foe and (a.insightTime or 0)+dt or 0
      end
    end
  end
end
