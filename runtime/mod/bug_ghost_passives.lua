return function(s,kernel,has,damaging)
  local w,S,B=s.world,kernel.sim,kernel.behaviors
  local stickyReady,hauntReady,fearReady,wispUsed={},{},{},{}
  if s.track then s.track(stickyReady,hauntReady,fearReady,wispUsed) end
  w.passiveCooldown("sticky_contact",stickyReady)
  w.passiveCooldown("haunting_step",hauntReady)
  w.passiveCooldown("lingering_fear",fearReady)
  w.passiveChecks.last_wisp=function(a) return not wispUsed[a.battler.mon] and "ready" end
  w.passiveChecks.swarm=function(a) return a.hp*3<a.maxHP and "active" end
  local function active(a)
    return a and a.hp>0 and not a.withdrawn and w.actors[a.id]==a
  end
  local function swarm(a,r,cast)
    return has(a,"swarm") and a.hp*3<a.maxHP and r and damaging(w,r,cast)
  end
  local cost=w.passiveCostScale
  w.passiveCostScale=function(a,key)
    if key~="dodge" and swarm(a,w.library.moves[key]) then return .5 end
    return cost(a,key)
  end
  w.upkeepScale=function(a,cast,r)
    if swarm(a,r,cast) then return .5 end
    return cast.costScale or 1
  end

  local travel=w.onDodgeTravel
  w.onDodgeTravel=function(a,d,x,y)
    travel(a,d,x,y)
    if not has(a,"haunting_step") or d.hauntMarked or (a.x==x and a.y==y) then return end
    local mon=a.battler.mon
    if w.time<(hauntReady[mon] or 0) then return end
    local dx,dy=a.x-x,a.y-y
    local length2=dx*dx+dy*dy
    local nearest,first
    for _,b in ipairs(w.actors) do
      if active(b) and S.hostile(a,b) and not b.toss and B.phaseAmount(b)==0 then
        -- Cross the foe's center line inside its footprint. Merely touching
        -- its near edge before the dodge ends does not earn a mark.
        local t=((b.x-x)*dx+(b.y-y)*dy)/length2
        if t>=0 and t<=1 and (x+t*dx-b.x)^2+(y+t*dy-b.y)^2<=b.r*b.r and (not first or t<first) then
          nearest,first=b,t
        end
      end
    end
    if not nearest then return end
    local old=nearest.statuses.haunting_mark
    if B.status(nearest,{status="haunting_mark",status_duration=4},w,a) then
      local mark=nearest.statuses.haunting_mark
      mark.sources=old and old.sources or {}
      mark.sources[mon]=mark.remaining
      if old then mark.remaining=math.max(old.remaining,mark.remaining) end
      d.hauntMarked=true
      w.passiveUsed(a)
      hauntReady[mon]=w.time+6
    end
  end

  -- Remember who was close during the attacking frames. A ghost that walks up
  -- during recovery cannot claim the miss, and a later swing can still connect.
  w.observeMelee=function(a,c)
    for _,b in ipairs(w.actors) do
      if has(b,"lingering_fear") and active(b) and S.hostile(a,b) and B.phaseAmount(b)==0 and not b.statuses.protect and b.invulnerable<=0 then
        local dx,dy=b.x-a.x,b.y-a.y
        if dx*dx+dy*dy<=16*16 and not S.wallTime(w,a.x,a.y,dx,dy,0) then
          c.nearMisses=c.nearMisses or {}
          if c.nearMisses[b]==nil then c.nearMisses[b]=true end
        end
      end
    end
  end
  w.finishMelee=function(a,c)
    if not c.nearMisses or not active(a) then return end
    for _,b in ipairs(w.actors) do
      if c.nearMisses[b] and active(b) and w.time>=(fearReady[b.battler.mon] or 0) then
        if B.status(a,{status="lingering_fear",status_duration=4},w,b) then fearReady[b.battler.mon]=w.time+5; w.passiveUsed(b) end
      end
    end
  end

  local hit=w.afterHit
  w.afterHit=function(a,b,r,c,amount,shot)
    hit(a,b,r,c,amount,shot)
    if amount<=0 or not active(a) or not S.hostile(a,b) then return end
    local mon=a.battler.mon
    if has(a,"sticky_contact") and not shot and B.config(r).kind=="melee" and not c.stickyChecked then
      c.stickyChecked=true
      if w.time>=(stickyReady[mon] or 0) and B.status(b,{status="sticky_contact",status_duration=3,status_multiplier=.7},w,a) then
        w.passiveUsed(a)
        stickyReady[mon]=w.time+5
      end
    elseif has(a,"haunting_step") then
      local mark=b.statuses.haunting_mark
      if not c.hauntingTarget and mark and mark.sources[mon] then
        c.hauntingTarget=b.battler.mon
        w.passiveUsed(a)
        mark.sources[mon]=nil
        if not next(mark.sources) then b.statuses.haunting_mark=nil end
      end
      if c.hauntingTarget==b.battler.mon then a.stamina=math.min(100,a.stamina+100*amount/b.maxHP) end
    end
  end
  w.onFighterFainted=function(foe)
    for _,a in ipairs(w.actors) do
      if has(a,"last_wisp") and active(a) and S.hostile(a,foe) and not wispUsed[a.battler.mon] then
        w.passiveUsed(a)
        wispUsed[a.battler.mon]=true
        B.heal(a,math.max(1,math.floor(foe.maxHP*.25)))
      end
    end
  end
end
