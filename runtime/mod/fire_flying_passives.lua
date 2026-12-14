local fire = require("src.core.game3.battle.types").ID.FIRE

return function(s, kernel, has)
  local w, B = s.world, kernel.behaviors
  local smokeReady, cinderReady, windReady, windUntil = {}, {}, {}, {}
  if s.track then s.track(smokeReady,cinderReady,windReady,windUntil) end
  w.cinderTrails = {}
  w.passiveCooldown("smolder",smokeReady)
  w.passiveCooldown("cinder_step",cinderReady)
  w.passiveCooldown("tailwind",windReady)
  w.passiveChecks.fleet = function(a) return a.voluntaryMotion and "active" end
  w.passiveChecks.glancing_flight = w.passiveChecks.fleet

  local function burn(user, foe)
    local b = foe.battler
    if not b or b.type1 == fire or b.type2 == fire or foe.hp <= 0 then return false end
    local old = foe.statuses.burn
    if old and old.remaining >= 4 then return false end
    if not B.status(foe,{status="burn",status_duration=4},w,user) then return false end
    foe.statuses.burn.sourceActor=user
    -- Refreshing a running burn keeps its damage-tick progress.
    if old then
      foe.statuses.burn.elapsed, foe.statuses.burn.ticks = old.elapsed, old.ticks
    end
    return true
  end

  w.walkSpeedScale = function(a)
    if has(a,"fleet") then return 1.12 end
    if has(a,"hot_blood") and a.hp < a.maxHP*.5 then return 1.2 end
    if has(a,"tailwind") and (windUntil[a.battler.mon] or 0) > w.time then return 1.5 end
    return 1
  end
  local evade = w.onDodgeEvade
  w.onDodgeEvade = function(a, attacker, recipe, cast)
    if evade then evade(a,attacker,recipe,cast) end
    if has(a,"tailwind") and kernel.sim.hostile(a,attacker) and w.time >= (windReady[a.battler.mon] or 0) then
      windReady[a.battler.mon], windUntil[a.battler.mon] = w.time+6, w.time+5
      a.statuses.tailwind = {remaining=5,elapsed=0,ticks=0}
    end
  end
  local reduce = w.reduceDirectHit
  w.reduceDirectHit = function(owner, target, recipe, cast, amount, contact)
    if contact and contact.projectile and target.voluntaryMotion and has(target,"glancing_flight") then
      amount = math.max(1,math.floor(amount*.8))
    end
    return reduce(owner,target,recipe,cast,amount,contact)
  end
  local hit = w.afterHit
  w.afterHit = function(owner,target,recipe,cast,damage,shot)
    hit(owner,target,recipe,cast,damage,shot)
    if damage<=0 or not has(owner,"smolder") or cast.smolderChecked then return end
    if owner.hp<=0 or owner.withdrawn or w.actors[owner.id]~=owner or not kernel.sim.hostile(owner,target) then return end
    cast.smolderChecked = true
    local mon = owner.battler.mon
    if w.time >= (smokeReady[mon] or 0) and B.roll(w,.2) and burn(owner,target) then smokeReady[mon]=w.time+5; w.passiveUsed(owner) end
  end

  local function cooled(x,y)
    local cell,i = s.surfaces:at(x,y)
    return not i or (cell and (cell.wet or cell.ice)) or s.surfaces:baseAt(i)=="water"
  end
  local function drop(trail,x,y)
    local quenched = cooled(x,y)
    s.surfaces:heat(x,y,5,trail.owner)
    if not quenched then
      trail.points[#trail.points+1]={x=x,y=y,born=w.time,expires=w.time+5}
    end
  end
  w.onDodgeTravel = function(a,d,x,y)
    if not has(a,"cinder_step") or d.cinders==false then return end
    local dx,dy=a.x-x,a.y-y
    local length=math.sqrt(dx*dx+dy*dy)
    if length==0 then return end
    if not d.cinders then
      if w.time < (cinderReady[a.battler.mon] or 0) then d.cinders=false;return end
      cinderReady[a.battler.mon]=w.time+4
      w.passiveUsed(a)
      d.cinders={owner=a,points={},touched={},nextPoint=4}
      w.cinderTrails[#w.cinderTrails+1]=d.cinders
      drop(d.cinders,x,y)
    end
    local trail=d.cinders
    local offset=trail.nextPoint
    while offset<=length+1e-8 do
      drop(trail,x+dx*offset/length,y+dy*offset/length)
      offset=offset+4
    end
    trail.nextPoint=offset-length
  end
  local step=w.afterStep
  w.afterStep=function(dt)
    step(dt)
    if w.winner then return end
    for i=#w.cinderTrails,1,-1 do
      local trail=w.cinderTrails[i]
      for j=#trail.points,1,-1 do
        local p=trail.points[j]
        if w.time>=p.expires or cooled(p.x,p.y) then
          table.remove(trail.points,j)
        else
          for _,a in ipairs(w.actors) do
            local mon=a.battler and a.battler.mon
            if a.hp>0 and not a.withdrawn and mon and not trail.touched[mon] and not a.toss and B.phaseAmount(a)==0
              and kernel.sim.hostile(a,trail.owner)
              and (a.x-p.x)^2+(a.y-p.y)^2<=(a.r+3)^2 then
              if burn(trail.owner,a) then trail.touched[mon]=true end
            end
          end
        end
      end
      if #trail.points==0 and not (trail.owner.dodge and trail.owner.dodge.cinders==trail) then table.remove(w.cinderTrails,i) end
    end
    for _,a in ipairs(w.actors) do
      if has(a,"tailwind") and windUntil[a.battler.mon] then
        local remaining=windUntil[a.battler.mon]-w.time
        if remaining<=0 then a.statuses.tailwind=nil;windUntil[a.battler.mon]=nil
        elseif a.statuses.tailwind then a.statuses.tailwind.remaining=remaining
        else a.statuses.tailwind={remaining=remaining,elapsed=5-remaining,ticks=0} end
      end
    end
  end
end
