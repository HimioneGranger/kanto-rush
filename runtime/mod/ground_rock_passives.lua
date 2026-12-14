return function(s,kernel,has)
  local w,S,B=s.world,kernel.sim,kernel.behaviors
  local guardReady, dustReady={},{}
  if s.track then s.track(guardReady,dustReady) end
  w.sandWakes={}
  w.passiveCooldown("sand_wake",dustReady)
  w.passiveChecks.compacted=function(a)
    if w.stationaryArmor(a) then return a.attack and not a.attack.released and "active" or "ready" end
  end

  w.stationaryArmor=function(a)
    return has(a,"compacted") and not (a.moving or a.voluntaryMotion or a.knockback or a.toss or a.dodge)
  end
  w.forcedTravelScale=function(a)
    if has(a,"firm_footing") then w.passiveUsed(a);return .6 end
    return 1
  end
  w.terrainPenalty=function(a,scale)
    if scale<1 and has(a,"firm_footing") then w.passiveUsed(a); return (1+scale)*.5 end
    return scale
  end
  local terrain=w.movementScale
  w.movementScale=function(a)
    return w.terrainPenalty(a,terrain and terrain(a) or 1)
  end

  w.stoneGuardReady=function(a)
    return has(a,"stone_guard") and w.time+1e-8>=(guardReady[a.battler.mon] or 0)
  end
  w.guardDirectDamage=function(a,amount)
    if not w.stoneGuardReady(a) then return amount end
    guardReady[a.battler.mon]=w.time+10
    return math.max(1,math.floor(amount*.5))
  end
  w.physicalPush=function(a,r,c,push,allowNudge)
    if not has(a,"heavy_impact") or r.category~="physical" or a.withdrawn or a.hp<=0 or w.actors[a.id]~=a then return push end
    if push and push>0 then w.passiveUsed(a); return push*1.3 end
    -- An early swing with a separate finishing push is already a knockback move.
    if allowNudge and not c.heavyNudge then
      w.passiveUsed(a)
      c.heavyNudge=true
      return 4
    end
    return push
  end
  w.wallShelterAt=function(a,x,y)
    if not has(a,"wall_shelter") or a.hp<=0 or a.withdrawn or w.actors[a.id]~=a then return false end
    local reach=a.r+12
    if math.min(x,y,w.w-x,w.h-y)<=reach then return true end
    for _,rect in ipairs(w.walls) do
      local dx=math.max(rect.x-x,0,x-rect.x-rect.w)
      local dy=math.max(rect.y-y,0,y-rect.y-rect.h)
      if dx*dx+dy*dy<=reach*reach then return true end
    end
    for _,rock in ipairs(w.solidBodies or {}) do
      if rock.breakable and (rock.x-x)^2+(rock.y-y)^2<=(reach+rock.r)^2 then return true end
    end
    return false
  end
  w.wallShelter=function(a)return w.wallShelterAt(a,a.x,a.y)end

  local travel=w.onDodgeTravel
  w.onDodgeTravel=function(a,d,x,y)
    if travel then travel(a,d,x,y) end
    if not has(a,"sand_wake") or d.sandWakeChecked or (x==a.x and y==a.y) then return end
    d.sandWakeChecked=true
    if w.time+1e-8<(dustReady[a.battler.mon] or 0) then return end
    w.passiveUsed(a)
    dustReady[a.battler.mon]=w.time+6
    w.sandWakes[#w.sandWakes+1]={owner=a,x=x,y=y,radius=12,born=w.time,inside={}}
  end

  local step=w.afterStep
  w.afterStep=function(dt)
    step(dt)
    for i=#w.sandWakes,1,-1 do
      local cloud=w.sandWakes[i]
      if w.winner or w.time-cloud.born>=3-1e-8 then
        table.remove(w.sandWakes,i)
      else
        for _,foe in ipairs(w.actors) do
          local dx,dy=foe.x-cloud.x,foe.y-cloud.y
          local inside=foe.hp>0 and not foe.withdrawn and not foe.toss and B.phaseAmount(foe)==0
            and S.hostile(cloud.owner,foe) and dx*dx+dy*dy<=(cloud.radius+foe.r)^2
            and not S.wallTime(w,cloud.x,cloud.y,dx,dy,0)
          if inside and not cloud.inside[foe] then
            B.status(foe,{status="sand_wake",status_duration=4,status_multiplier=.8},w,cloud.owner)
          end
          cloud.inside[foe]=inside or nil
        end
      end
    end
  end
end
