-- At least one strike must be active. Power is independent of the target's
-- defenses, effectiveness, the attacker's level and damage rolls.
local Pokemon=require("src.core.game3.pokemon")
return function(kernel,nativeMove,surfaces)
  local S,Shapes=kernel.sim,kernel.combat_shapes
  local C={}
  local function power(tune,recipe,cast)
    if tune.no_damage or tune.channel or tune.stream_seconds or tune.cone_degrees
        or tune.revision=="toss" or tune.revision=="o_roll" or cast and cast.reflectedHP then return end
    local value=cast and cast.mistyNativePower
    if tune.revision=="p_icicles" then value=10
    elseif tune.revision=="p_rock" then value=25
    elseif tune.revision=="stock_spit" then value=({45,80,115})[cast.stockCount or 1] end
    if not value then
      local move=Pokemon.battleMove(nativeMove(recipe))
      value=move and move.power
    end
    -- 0 and 1 are native placeholders for status, fixed and variable damage.
    if value and value>1 then return value end
  end

  -- Inclusive 2:1 boundary. The stronger attack stays live outside the band.
  local function result(a,b)
    return a<=2*b,b<=2*a
  end

  local function feedback(s,x,y,a,b,melee,tie,dx,dy)
    if melee then
      local duration=tie and .22 or .065
      if s.hitLag<duration then
        s.hitLag=duration
        s.hitFeedback={clash=true,age=0,duration=duration,power=tie and 4 or 2,flash=tie and .18 or .09}
      end
    end
    if s.surfaces.onClash then s.surfaces.onClash(x,y,a,b,melee,tie,dx,dy) end
    if s.audio then s.audio:limited("auto_se_129",{x=x,y=y,id=0},.055,
      {gain=melee and .52 or .29,pitch=tie and 1.12 or .85,priority=3,maxAge=.28}) end
  end

  local function closest(strike,x,y)
    local a,c,t=strike.actor,strike.cast,strike.tune
    local ox,oy=a.x+a.emitterX,a.y+a.emitterY
    local dx,dy=Shapes.closestInSector(x-ox,y-oy,c.dx,c.dy,c.contactReach or t.range,math.rad(t.contact_half_angle or 0))
    return ox+dx,oy+dy
  end
  local function contact(w,left,right)
    local a,b=left.actor,right.actor
    local dx,dy=S.normalize(b.x-a.x,b.y-a.y)
    local c,d=left.cast,right.cast
    if dx*c.dx+dy*c.dy<.5 or dx*d.dx+dy*d.dy>-.5 then return end
    if S.wallTime(w,a.x,a.y,b.x-a.x,b.y-a.y,0) then return end
    -- Project the midpoint onto both sectors. Alternating projections catch
    -- oblique edges and unequal reaches without extending either hitbox.
    local x,y=(a.x+b.x)/2,(a.y+a.emitterY+b.y+b.emitterY)/2
    local r=left.tune.radius+right.tune.radius
    for _=1,8 do
      local ax,ay=closest(left,x,y)
      local bx,by=closest(right,ax,ay)
      if (ax-bx)^2+(ay-by)^2<=r*r then
        local mx,my=(ax+bx)/2,(ay+by-a.emitterY-b.emitterY)/2
        if not S.wallTime(w,a.x,a.y,mx-a.x,my-a.y,0) and not S.wallTime(w,b.x,b.y,mx-b.x,my-b.y,0) then
          return mx,my,dx,dy
        end
        return
      end
      x,y=bx,by
    end
  end
  local function stop(strike,dx,dy,tie)
    local a,c=strike.actor,strike.cast
    c.spentContact,c.remainingLunge=true,0
    a.attack,a.age=nil,0
    a.dodgeRecovery=math.max(a.dodgeRecovery,.15)
    if tie then
      if a.stamina then a.stamina=math.min(100,a.stamina+(c.staminaPaid or 0)*.5) end
      -- Show the cancelled windup's contact frame without releasing the move.
      c.age=math.max(c.age,c.release)
      -- Hold contact during hitlag, then slide apart within the recovery window.
      -- No launch vector for directional influence on a mutual recoil.
      a.knockback={dx=dx,dy=dy,distance=8,duration=.12,remaining=.12,wallStun=0,clashCast=c}
    end
  end
  local function tryClash(s,left,right,grace)
    local a,b=left.actor,right.actor
    if a.attack~=left.cast or b.attack~=right.cast or not S.hostile(a,b) or a.hp<=0 or b.hp<=0
        or not S.castCanHit(a,right.cast.id) or not S.castCanHit(b,left.cast.id) then return end
    local p,q=power(left.tune,left.recipe,left.cast),power(right.tune,right.recipe,right.cast)
    if not p or not q then return end
    local first,second=result(p,q)
    -- A windup can force a tie, never an early breakthrough in either direction.
    if grace and not (first and second) then return end
    local x,y,dx,dy=contact(s.world,left,right)
    if not x then return end
    if first then stop(left,-dx,-dy,second) end
    if second then stop(right,dx,dy,first) end
    feedback(s,x,y,left.recipe.move_type,right.recipe.move_type,true,first and second,dx,dy)
  end
  local function castOrder(a,b) return a.cast.id<b.cast.id end
  local function strikePairs(s,list,windups)
    -- Resolve active pairs first so a windup cannot steal an existing clash.
    table.sort(list,castOrder)
    for i,left in ipairs(list) do
      for j=i+1,#list do tryClash(s,left,list[j],false) end
    end
    if not windups then return end
    table.sort(windups,castOrder)
    for _,left in ipairs(list) do
      for _,right in ipairs(windups) do tryClash(s,left,right,true) end
    end
  end

  local function reached(w,p,path,t,shotContact)
    if not path.checked then
      local hit,_,victim,decoy=shotContact(w,p,path.recipe,path.tune,path.dx,path.dy,path.offset,true)
      path.checked,path.hit,path.body=true,hit,victim or decoy
    end
    return not path.hit or t<path.hit or path.body and t==path.hit
  end
  local function crossing(w,p,q,a,b,shotContact)
    local py,qy=p.y+a.offset,q.y+b.offset
    local radius=(p.radius or a.tune.radius)+(q.radius or b.tune.radius)+surfaces.T.clashPadding
    local t=S.circleSweep(p.x,py,a.dx-b.dx,a.dy-b.dy,q.x,qy,radius)
    if not t or not reached(w,p,a,t,shotContact) or not reached(w,q,b,t,shotContact) then return end
    local ax,ay=p.x+a.dx*t,py+a.dy*t
    local bx,by=q.x+b.dx*t,qy+b.dy*t
    if S.wallTime(w,ax,ay,bx-ax,by-ay,0) then return end
    local ta,tb=a.recipe.move_type,b.recipe.move_type
    local rule=surfaces.clash[ta..":"..tb]
    local first,second
    if rule then first,second=rule.first,rule.second
    elseif a.tune.kind=="projectile" and b.tune.kind=="projectile" then
      local left,right=power(a.tune,a.recipe,p.attack),power(b.tune,b.recipe,q.attack)
      if left and right then first,second=result(left,right) end
    end
    if first or second then
      return {t=t,x=(ax+bx)/2,y=(ay+by)/2,first=first,second=second,effect=rule and rule.effect,ta=ta,tb=tb}
    end
  end
  local function shotPairs(s,paths,shotContact)
    local w=s.world
    local list,events=w.projectiles,{}
    for i,p in ipairs(list) do
      if paths[p] then
        for j=i+1,#list do
          local q=list[j]
          if paths[q] and S.hostile(p.caster or w.actors[p.owner],q.caster or w.actors[q.owner]) then
            local e=crossing(w,p,q,paths[p],paths[q],shotContact)
            if e then e.i,e.j=i,j;events[#events+1]=e end
          end
        end
      end
    end
    -- Projectile list order is launch order, including pellets from one cast.
    table.sort(events,function(a,b)
      if a.t~=b.t then return a.t<b.t end
      if a.i~=b.i then return a.i<b.i end
      return a.j<b.j
    end)
    local function consume(p,t)
      local path=paths[p]
      p.x,p.y=p.x+t*path.dx,p.y+t*path.dy
      p.distance=p.distance+t*path.travel
      S.endProjectile(w,p,path.recipe,"clash")
    end
    for _,e in ipairs(events) do
      local p,q=list[e.i],list[e.j]
      if not p.ended and not q.ended then
        s.surfaces:clashEffect(e.x,e.y,e.effect)
        if e.first then consume(p,e.t) end
        if e.second then consume(q,e.t) end
        feedback(s,e.x,e.y,e.ta,e.tb,false,e.first and e.second)
      end
    end
    for i=#list,1,-1 do if list[i].ended=="clash" then table.remove(list,i) end end
  end

  function C.attach(s)
    s.world.clashGrace=.05
    s.world.clashStrikes=function(list,windups) strikePairs(s,list,windups) end
    s.world.clashShots=function(paths,shotContact) shotPairs(s,paths,shotContact) end
  end
  return C
end
