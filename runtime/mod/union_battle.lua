-- A temporary arena for two human controllers. Keep the same seat order on
-- both machines, including when the guest issued the challenge.
return function(api)
  local Sim,library=api.kernel.sim,api.library
  local ID=require("src.core.game3.constants.firered.items").byName
  local step=1/120
  local function trainerItem(s,side,a,action)
    local kit=side.kit
    if not kit or #kit==0 then return end
    if action==1 or action==2 then
      side.index=(side.index-1+(action==1 and -1 or 1))%#kit+1
    elseif action==3 and s.world.time>=side.itemReady then
      if api.items.applyActor(s,kit[side.index],a) then
        table.remove(kit,side.index)
        if side.index>#kit then side.index=1 end
        side.itemReady=s.world.time+api.items.cooldown
      end
    end
  end
  local function reserve(side,delta)
    local slot=side.selected or side.slot
    for _=1,#side.team do
      slot=(slot-1+delta)%#side.team+1
      if slot~=side.slot and side.team[slot].hp>0 then return slot end
    end
  end
  local function selectReserve(side)
    local mon=side.team[side.selected]
    if not mon or mon.hp<=0 or side.selected==side.slot then side.selected=reserve(side,1) end
    return side.selected
  end

  return function(teams,seat,seed,shadow,rules)
    local w=Sim.new(library)
    w.w,w.h,w.walls,w.rngState=368,304,{},seed
    w.solidBodies={}
    local stage={ox=16,oy=64,columns=23,rows=19,passable={},trainer={x=128,y=176}}
    for i=0,stage.columns*stage.rows-1 do stage.passable[i]=true end
    local s={world=w,unionSeat=seat,ground=stage,game={session={map="FR_UNION_ROOM_PLAZA"}},
      team=teams[1],opponents=teams[2],dojoTeam=true,slot=1,enemySlot=1,
      mon=teams[1][1],foe=teams[2][1],fighters={},fieldBadges={badges={}},
      clock=api.clock.new(),age=0,intro=0,endAge=0,accumulator=0,hitLag=0,held={},healthNumbers={},
      keys={},walkSpeed=w.actors[1].speed,sides={},ax=1,ay=0,swapRemaining=0,
      lastCamera={x=stage.ox,y=stage.oy,width=w.w,height=w.h}}
    if shadow then
      s.shadow=true
      -- State held by move hooks must also participate in a rewind.
      s.histories={}
      function s.track(...)
        for _,t in ipairs({...}) do s.histories[#s.histories+1]=t end
      end
    end
    local function deploy(i,slot,initial)
      local side=s.sides[i]
      local old=w.actors[i]
      local a=old
      if not initial then
        api.leave(s,old)
        old.withdrawn=true
        side.bench[side.slot]=old
        a=Sim.new(library).actors[i]
        w.actors[i]=a
        a.firstIncomingCast=w.nextAttack
      end
      local mon=side.team[slot]
      side.slot,side.selected=slot,nil
      selectReserve(side)
      if i==1 then s.slot,s.mon,s.fighters[slot]=slot,mon,a
      else s.enemySlot,s.foe=slot,mon end
      local name=api.bind(s,a,mon)
      if i==1 then s.playerName=name else s.enemyName=name end
      a.x,a.y=i==1 and 124 or 244,120
      if initial then a.cooldowns={}
      else
        a.x,a.y=old.x,old.y
        Sim.move(w,a,0,0)
        a.invulnerable=.35
        side.wait=3
        if side.bench[slot] then
          a.stamina,a.staminaDelay=side.bench[slot].stamina,side.bench[slot].staminaDelay
          side.bench[slot]=nil
        end
      end
      a.lockTarget=3-i
      a.facing=Sim.facing(side.ax,0)
    end
    for i=1,2 do
      s.sides[i]={team=teams[i],bench={},wait=0,ax=i==1 and 1 or -1,ay=0,concede=0}
      if rules.trainer then
        local side=s.sides[i]
        side.kit={ID.ITEM_POTION,ID.ITEM_FULL_HEAL,ID.ITEM_ETHER}
        side.index,side.itemReady=1,0
      end
      deploy(i,1,true)
    end
    s.selectedSlot=s.sides[1].selected
    s.unionReserve=function(a)
      local side=s.sides[a.id]
      return side.team[selectReserve(side)]
    end
    s.unionPass=function(a,callback) s.sides[a.id].pass=callback end
    api.initialize(s)
    w.humanManualAim=function(a) return a.manualAim end
    local function steer(world,a,side,c,edge)
      if edge and c.lock then Sim.toggleLock(world,a) end
      local aim=c.ax~=0 or c.ay~=0
      if aim then side.ax,side.ay=Sim.normalize(c.ax,c.ay)
      elseif c.mx~=0 or c.my~=0 then side.ax,side.ay=Sim.normalize(c.mx,c.my) end
      a.manualAim=aim or not a.lockTarget
      a.speed=a.walkSpeed*math.min(1,math.sqrt(c.mx*c.mx+c.my*c.my))
      a.unionHeld=c.held
      local x,y=a.x+a.emitterX+side.ax*100,a.y+a.emitterY+side.ay*100
      return {mx=c.mx,my=c.my,aimx=x,aimy=y,dodge=edge and c.dodge,
        attack=edge and c.slot and a.moves[c.slot] or nil}
    end

    local function control(i,c,edge)
      local side,a=s.sides[i],w.actors[i]
      side.wait=math.max(0,side.wait-step)
      for _,b in pairs(side.bench) do api.stamina.recover(b,step,8) end
      side.concede=c.forfeit and side.concede+1 or 0
      if edge and c.cycle~=0 then side.selected=reserve(side,c.cycle) end
      if edge and c.swap and side.wait<=0 and selectReserve(side) and not
          (a.attack or a.dodge or a.hurt>0 or a.sleep>0 or a.knockback or a.chargingHydro)
          and api.flow.canVoluntary(s,a,"switch") then
        deploy(i,side.selected)
        a=w.actors[i]
      end
      if edge and c.item~=0 then trainerItem(s,side,a,c.item) end
      local input=steer(w,a,side,c,edge)
      if i==1 then
        s.ax,s.ay,s.held=side.ax,side.ay,c.held
        s.swapRemaining,s.selectedSlot=side.wait,side.selected
      else
        a.aiAim=a.manualAim and {x=input.aimx,y=input.aimy} or nil
      end
      api.stamina.recover(a,step,14)
      return input
    end

    -- Replay just unconfirmed local controls on a disposable actor. This
    -- world has no live move hooks, damage, audio, or shared random draws.
    local function copy(t)
      if not t then return end
      local out={}
      for k,v in pairs(t) do out[k]=v end
      return out
    end
    local function clashFreeze()
      return s.hitLag>0 and s.hitFeedback and s.hitFeedback.clash
    end
    function s.predict(pending,first,last)
      if clashFreeze() then return end
      local active=w.actors[seat]
      if first>last or active.hp<=0 or active.knockback or active.toss or active.hurt>0 then return end
      local a,side=copy(active),copy(s.sides[seat])
      a.dodge,a.attack,a.cooldowns=copy(active.dodge),copy(active.attack),copy(active.cooldowns)
      a.statuses=copy(active.statuses)
      a.statuses.confuse=copy(active.statuses.confuse)
      local scratch={actors=copy(w.actors),rules=w.rules,library=library,w=w.w,h=w.h,walls={},
        solidBodies=w.solidBodies,time=w.time,nextAttack=w.nextAttack,rngState=w.rngState,
        confusionRng=copy(w.confusionRng),events={},effects={},trails={}}
      scratch.actors[seat]=a
      -- A predicted walk may reach the opponent, but it cannot push them.
      -- Keep the normal through-opponent behavior during a roll.
      local foe=w.actors[3-seat]
      local barriers=copy(w.solidBodies)
      barriers[#barriers+1]=foe
      function scratch.payAction(_,key)
        local cost=w.actionCost(a,key,api.cost(key))
        if a.stamina<cost then return false end
        a.stamina=a.stamina-cost
        return true
      end
      for n=first,last do
        local c=pending[n]
        if c.cycle~=0 then side.selected=reserve(side,c.cycle) end
        for tick=1,2 do
          local input=steer(scratch,a,side,c,tick==1)
          scratch.time=scratch.time+step
          a.age=a.age+step
          a.dodgeCooldown=math.max(0,a.dodgeCooldown-step)
          a.dodgeRecovery=math.max(0,a.dodgeRecovery-step)
          a.moving,a.voluntaryMotion=false,false
          scratch.solidBodies=(a.dodge or input.dodge or foe.dodge) and w.solidBodies or barriers
          Sim.stepControl(scratch,a,input,step)
          -- Hold the windup at release until both players agree on the cast.
          local cast=a.attack
          if cast and not cast.released then cast.age=math.min(cast.release,cast.age+step) end
        end
      end
      a.previewAim=side
      return a
    end

    function s.tick(commands,edge)
      s.age=s.age+step
      if clashFreeze() then api.consumeLag(s,step);return end
      local inputs={}
      for i=1,2 do inputs[i]=control(i,commands[i],edge) end
      local left,right=s.sides[1].concede>=120,s.sides[2].concede>=120
      if left or right then return left and right and 0 or left and 2 or 1,"forfeit" end
      Sim.beginOutcome(w)
      Sim.step(w,step,inputs)
      Sim.endOutcome(w)
      api.afterStep(s,step)
      local lost={}
      for i,a in ipairs(w.actors) do
        local side=s.sides[i]
        side.team[side.slot].hp=a.hp
        lost[i]=a.hp<=0 and not selectReserve(side)
      end
      if lost[1] or lost[2] then return lost[1] and lost[2] and 0 or lost[1] and 2 or 1,"knockout" end
      local knockout=w.winner~=nil
      w.winner=nil
      for i,side in ipairs(s.sides) do
        local pass=side.pass
        side.pass=nil
        local faint=w.actors[i].hp<=0
        if (faint or pass) and selectReserve(side) then
          deploy(i,side.selected)
          if pass and not faint then pass(w.actors[i]) end
        end
        if knockout then w.actors[i].lockTarget=3-i end
      end
    end
    return s
  end
end
