-- Fighting stances and counters for the Celadon stretch.
return function(K)
  local S,B=K.sim,K.behaviors
  local E={}

  function E.leave(actor)
    for _,key in ipairs({'identified','odor_sleuth','acid_armor','vital_throw','mirror_coat'}) do
      actor.statuses[key]=nil
    end
  end

  function E.attach(s)
    local w=s.world
    w.mistyStats.addShieldProvider(w,'acid_armor',function(_,b,r)
      if b.statuses.acid_armor and r.category=='physical' then
        return b.statuses.acid_armor.multiplier
      end
    end)

    local start=w.onAttackStarted
    w.onAttackStarted=function(a,c,r)
      if start then start(a,c,r) end
      local t=B.config(r)
      if t.status=='identified' and not a.manualAim then
        c.markTarget=S.lockedTarget(w,a) or (a.id~=1 and not s.unionSeat and S.target(w,a))
      elseif t.revision=='revenge' or t.revision=='dynamic_punch' then
        w.oContactMoves.retell(w,a,c,r,t.revision=='revenge' and .55 or .4)
      end
    end
    local before=w.beforeHit
    w.beforeHit=function(a,b,r,c,shot)
      if B.config(r).status=='identified' and
          (not S.hostile(a,b) or (c.markTarget and c.markTarget~=b)) then return false end
      return not before or before(a,b,r,c,shot)
    end
    local afterStatus=w.afterStatus
    w.afterStatus=function(a,b,r,c,ok)
      if afterStatus then afterStatus(a,b,r,c,ok) end
      if ok and B.config(r).status=='identified' then c.markTarget=b end
    end
    local allow=w.allowContactStatus
    w.allowContactStatus=function(a,b,r,c,damage,shot)
      if c.reflectedHP or c.vitalThrowDistance then return false end
      return not allow or allow(a,b,r,c,damage,shot)
    end

    local ending=w.attackEndTime
    w.attackEndTime=function(a,c,r,endsAt)
      if ending then endsAt=ending(a,c,r,endsAt) end
      local rev=B.config(r).revision
      if not c.hadHit and (rev=='dynamic_punch' or rev=='extreme_speed') then
        local active=K.combat_shapes.contactTiming(w,c,B.config(r))
        return math.max(endsAt,c.release+active+(rev=='dynamic_punch' and .45 or .35))
      end
      return endsAt
    end

    w.revengePending={}
    w.reduceDirectHit=function(a,b,r,c,amount)
      local brace=b.attack
      if brace and S.startupArmored(w,b) and B.config(w.library.moves[brace.key]).revision=='revenge' then
        brace.mistyNativePower=120
        amount=math.max(1,math.floor(amount*.75))
      end
      if not S.hostile(a,b) or c.reflectedHP or c.vitalThrowDistance then return amount end
      local t=B.config(r)
      local physical=r.category=='physical'
      local dx,dy=b.x-a.x,b.y-a.y
      local distance=math.sqrt(dx*dx+dy*dy)
      if not physical and r.category~='special' then return amount end
      local key=physical and 'vital_throw' or 'mirror_coat'
      local stance=b.statuses[key]
      if not stance or (physical and (distance>24 or t.kind~='melee' and t.kind~='vines')) then return amount end
      b.statuses[key]=nil
      local reduced=math.floor(amount/2)
      local saved=math.min(b.hp,amount)-math.min(b.hp,reduced)
      local castKey=stance.moveKey
      if castKey and w.library.moves[castKey] then
        w.revengePending[#w.revengePending+1]={owner=b,foe=a,mon=b.battler.mon,foeMon=a.battler.mon,
          key=castKey,physical=physical,saved=saved}
      end
      return reduced
    end
    local step=w.stepRevisions
    w.stepRevisions=function(dt)
      if step then step(dt) end
      if #w.revengePending==0 then return end
      local ready=w.revengePending;w.revengePending={}
      for _,counter in ipairs(ready) do
        local a,b=counter.owner,counter.foe
        if not w.winner and a.hp>0 and b.hp>0 and not a.withdrawn and not b.withdrawn
            and a.battler.mon==counter.mon and b.battler.mon==counter.foeMon then
          local dx,dy
          if counter.physical then dx,dy=a.x-b.x,a.y-b.y
          else dx,dy=b.x+b.hurtX-a.x-a.emitterX,b.y+b.hurtY-a.y-a.emitterY end
          local distance=math.sqrt(dx*dx+dy*dy)
          if distance>0 then dx,dy=dx/distance,dy/distance
          else local dir=S.dirs[a.facing+1];dx,dy=dir[1],dir[2] end
          local c={id=w.nextAttack,key=counter.key,age=0,release=0,released=true,hit={},
            dx=dx,dy=dy,facing=S.facing(dx,dy)}
          w.nextAttack=w.nextAttack+1
          local r=w.library.moves[c.key]
          if counter.physical then
            c.vitalThrowDistance=distance+B.pushDistance(26);c.mistyNativePower=70
            S.hit(w,a,b,r,b.x+b.hurtX,b.y+b.hurtY,c)
          elseif counter.saved>0 then
            c.reflectedHP=counter.saved*2
            B.projectile(w,a,c,r,S,1)
          end
        end
      end
    end
  end
  return E
end
