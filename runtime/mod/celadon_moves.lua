local Types=require("src.core.game3.battle.types")
local Damage=require("src.core.game3.battle.damage")

return function(K,loadout,damaging)
  local S,B=K.sim,K.behaviors
  local C={}
  local function restore(a)
    local old=a.conversionBase
    if old and old.battler==a.battler then a.battler.type1,a.battler.type2=old.first,old.second end
    a.conversionBase=nil
  end
  function C.leave(a)
    restore(a)
    for _,k in ipairs({"snatch","destiny_bond","taunt","conversion","counter_ready","grudge","imprison","sharpen","missile_lock"}) do a.statuses[k]=nil end
    a.lastDamageType,a.lastIncomingType,a.counterRush,a.lastReleasedMove=nil,nil,nil,nil
  end
  function C.attach(s)
    local w=s.world
    local function canonical(key)
      local r=w.library.moves[key]
      return (r and (r.borrowedFrom or r.id) or key):match("[^:]+$")
    end
    local function element(a,r)
      if canonical(r.id)=="MOVE_HIDDEN_POWER" then local _,id=Damage.hiddenPower(a.battler.mon);return id end
      return Types.ID[r.move_type]
    end
    local function resist(id)
      if id then
        for t=Types.ID.NORMAL,Types.ID.DARK do
          if t~=Types.ID.MYSTERY and Types.effectiveness(id,t)==.5 then return t end
        end
      end
    end
    local function target(a)
      local b
      if a.id==1 or s.unionSeat then b=S.lockedTarget(w,a) else b=S.target(w,a) end
      if b and S.hostile(a,b) and not b.withdrawn and B.trackable(b) then return b end
    end
    local function shared(a,b)
      local sealed,cheapest,cost,slot={},nil,math.huge,math.huge
      local free=false
      for i,key in pairs(b.moves) do
        local common=false
        for _,own in pairs(a.moves) do if w.sameMove(own,key) then common=true;break end end
        if common then
          local id=canonical(key);sealed[id]=true
          local n=loadout.cost(key)
          if n<cost or n==cost and i<slot then cheapest,cost,slot=id,n,i end
        else free=true end
      end
      if cheapest and not free then sealed[cheapest]=nil end
      return next(sealed) and sealed
    end
    local function reason(a,key,ownOnly)
      local id=canonical(key)
      if a.statuses.taunt and w.library.moves[key].category=="status" then return "Taunted" end
      if a.statuses.imprison and a.statuses.imprison.sealed[id] then return "Move sealed" end
      if id=="MOVE_CONVERSION" and not a.lastDamageType then return "Use a damaging move first" end
      if id=="MOVE_CONVERSION_2" and not resist(a.lastIncomingType) then return "No hit to adapt to" end
      if not ownOnly and id=="MOVE_LOCK_ON" then
        local b=target(a)
        if not b or (b.x-a.x)^2+(b.y-a.y)^2>96^2 then return "Lock onto a foe within range" end
      elseif not ownOnly and id=="MOVE_IMPRISON" then
        local b=target(a) or S.target(w,a)
        if not b or not shared(a,b) then return "No shared move to seal" end
      end
    end
    local unavailable,can=w.moveUnavailable,w.canAttack
    -- Planning skips target-dependent probes; native execution still validates them.
    w.moveUnavailable=function(a,key,ownOnly)return reason(a,key,ownOnly) or (unavailable and unavailable(a,key,ownOnly)) end
    w.canAttack=function(a,key,ownOnly)return not reason(a,key,ownOnly) and (not can or can(a,key,ownOnly)) end

    local release=w.onAttackReleased
    w.onAttackReleased=function(a,c,r)
      if release then release(a,c,r) end
      local t=B.config(r)
      if damaging(w,r,c) then a.lastDamageType=element(a,r) end
      local mark=a.statuses.missile_lock
      if mark and (t.kind=="projectile" or t.revision=="hydro" or t.revision=="comet") then
        if mark.foe and mark.foe.battler==mark.battler and B.trackable(mark.foe) and not mark.foe.withdrawn then
          c.guidedTarget,c.guidedBattler=mark.foe,mark.battler
        end
        a.statuses.missile_lock=nil
      end
    end
    local perform=w.releaseRevision
    w.releaseRevision=function(a,c,r)
      local t=B.config(r)
      if t.status=="conversion" then
        local id
        if canonical(r.id)=="MOVE_CONVERSION" then id=a.lastDamageType else id=resist(a.lastIncomingType) end
        if id then
          a.conversionBase=a.conversionBase or {battler=a.battler,first=a.battler.type1,second=a.battler.type2}
          a.battler.type1,a.battler.type2=id,id
          B.status(a,t,w,a);a.statuses.conversion.label=Types.name(id)
        end
      elseif t.status=="missile_lock" then
        local b=target(a)
        if b and (b.x-a.x)^2+(b.y-a.y)^2<=96^2 then
          B.status(a,t,w,a);a.statuses.missile_lock.foe=b;a.statuses.missile_lock.battler=b.battler
        end
      else return perform and perform(a,c,r) end
      S.effect(w,t.impact,a.x+a.hurtX,a.y+a.hurtY,c.facing,a)
      return true
    end
    local before=w.beforeHit
    w.beforeHit=function(a,b,r,c,shot)
      if B.config(r).revision=="spite" and (not b.lastReleasedMove or b.statuses.safeguard) then return false end
      if B.config(r).status=="imprison" and not shared(a,b) then return false end
      return not before or before(a,b,r,c,shot)
    end
    local status=w.afterStatus
    w.afterStatus=function(a,b,r,c,ok)
      if status then status(a,b,r,c,ok) end
      if ok and B.config(r).status=="imprison" then b.statuses.imprison.sealed=shared(a,b) or {} end
    end
    local damage=w.contactDamage
    w.contactDamage=function(a,b,r,c,shot,count,contact)
      local amount=damage(a,b,r,c,shot,count,contact)
      if amount and amount>0 and contact and contact.lineX and r.category=="physical" and a.statuses.sharpen then
        local reach=contact.range or B.config(r).range
        local distance=contact.distance or math.sqrt((b.x+b.hurtX-a.x-a.emitterX)^2+(b.y+b.hurtY-a.y-a.emitterY)^2)
        if reach and reach>0 and distance>=reach*.5 then
          c.sharpenTarget=b
          return math.floor(amount*1.4+.5)
        end
      end
      c.sharpenTarget=nil
      return amount
    end
    local hit=w.afterHit
    w.afterHit=function(a,b,r,c,n,shot)
      hit(a,b,r,c,n,shot)
      if B.config(r).revision=="spite" and b.lastReleasedMove then
        local key=b.lastReleasedMove
        b.cooldowns[key]=(b.cooldowns[key] or 0)+3
        if b.attack and b.attack.key==key and B.config(w.library.moves[key]).channel and not b.attack.channelStopped then
          b.attack.grudgeDelay=(b.attack.grudgeDelay or 0)+3
        end
      end
      if n<=0 then return end
      b.lastIncomingType=c.damageType or element(a,r)
      if c.sharpenTarget==b then a.statuses.sharpen=nil;c.sharpenTarget=nil end
      if not S.hostile(a,b) then return end
      if b.statuses.grudge then
        local key=c.key
        a.cooldowns[key]=(a.cooldowns[key] or 0)+3
        if a.attack==c and B.config(r).channel and not c.channelStopped then c.grudgeDelay=(c.grudgeDelay or 0)+3 end
        b.statuses.grudge=nil
      end
      local stance=b.statuses.counter_ready
      if stance and b.hp>0 and r.category=="physical" and not c.reflectedHP then
        b.statuses.counter_ready=nil
        local dx,dy=S.normalize(a.x-b.x,a.y-b.y)
        b.counterRush={castId=stance.castId,foe=a,battler=a.battler,key=stance.moveKey,dx=dx,dy=dy,elapsed=0,loss=n}
        b.facing=S.facing(dx,dy,b.facing)
      end
    end
    local step=w.stepRevisions
    w.stepRevisions=function(dt)
      if step then step(dt) end
      for _,a in ipairs(w.actors) do
        if a.conversionBase and not a.statuses.conversion then restore(a) end
        local rush=a.counterRush
        if rush then
          local b=rush.foe
          if w.winner or a.hp<=0 or b.hp<=0 or b.withdrawn or a.withdrawn or b.battler~=rush.battler or w.actors[b.id]~=b then
            a.counterRush=nil
          else
            local time=math.min(dt,.12-rush.elapsed);rush.elapsed=rush.elapsed+time
            local stop=S.sweepBody(w,a,rush.dx*250*time,rush.dy*250*time,true)
            local dx,dy=b.x-a.x,b.y-a.y
            if dx*dx+dy*dy<=(a.r+b.r+2)^2 and not S.wallTime(w,a.x,a.y,dx,dy,0) then
              a.counterRush=nil
              local cast={id=rush.castId,key=rush.key,facing=a.facing,dx=rush.dx,dy=rush.dy,reflectedHP=2*rush.loss,counterReply=true}
              S.hit(w,a,b,w.library.moves[rush.key],b.x,b.y,cast)
            elseif stop or rush.elapsed>=.12-1e-8 then a.counterRush=nil end
          end
        end
      end
    end
  end
  return C
end
