-- The field simulation stays stopped while this clock runs. Camera positions
-- are resolved at draw time so resizing during a pan keeps its endpoints.
local StatGrowth=require("src.ui.game3.stat_growth")
local C={}
local duration={faint=.24,toOpponent=.78,reveal=.40,toPlayer=.80,wildFaint=.60,toField=.80}
local function phaseDuration(c)
  return c.phase=="toField" and (c.returnDuration or duration.toField) or duration[c.phase]
end
local function ease(t)
  t=math.min(1,math.max(0,t))
  return t*t*(3-2*t)
end
local function phase(c,name)
  c.phase,c.time=name,0
end
local hookDelay,flightTime=.12,.68
function C.startWild(s,hook)
  s.wildIntro={phase=hook and 'fishing' or 'focus',time=0,hook=hook}
  if hook then s.introPrompt=nil end
end

-- Keep the simulation actor at the validated landing. Draw and depth-sort
-- its single real sprite along the arc while the encounter clock is stopped.
function C.fishingPose(s,a)
  local c=s.wildIntro
  if not c or c.phase~='fishing' or a~=s.world.actors[2] then return a.x,a.y,0,0 end
  local t=math.max(0,math.min(1,(c.time-hookDelay)/flightTime))
  local hook=c.hook
  local x=hook.x+(a.x-hook.x)*ease(t)
  local y=hook.y+(a.y-hook.y)*ease(t)
  local buried=1-ease(t/.22)
  local wet=buried+(a.waterTerrain==1 and ease((t-.78)/.22) or 0)
  return x,y,4*26*t*(1-t),buried,wet
end

function C.updateWild(s,dt,vfx)
  local c=s.wildIntro
  local previous=c.time
  c.time=c.time+dt
  if c.phase=='fishing' then
    local audio=require('src.core.game3.audio')
    local se=require('src.core.game3.se_ids')
    if previous<hookDelay and c.time>=hookDelay then
      vfx.dust(s,s.vfx,c.hook.x,c.hook.y,10)
      audio.playSe(se.SE_PUDDLE)
    end
    if c.time>=hookDelay+flightTime then
      local b=s.world.actors[2]
      vfx.dust(s,s.vfx,b.x,b.y,10)
      audio.playSe(b.waterTerrain==1 and se.SE_PUDDLE or se.SE_LEDGE)
      s.audio:cry(b,'encounter')
      s.introPrompt=true
      phase(c,'focus')
    end
    return
  end
  -- Even an immediate confirm finishes the initial pan before returning.
  if c.phase=='focus' and c.time>=1.15 and not s.introPrompt and not c.waitCries then
    phase(c,'return')
  elseif c.phase=='return' and c.time>=duration.toPlayer then
    s.wildIntro=nil;s.intro=0
  end
end
function C.start(s,nextName,rewards)
  s.cut={phase="faint",time=0,fallen=s.enemyName,nextName=nextName,wild=not s.trainerId,
    rewards=rewards,rewardIndex=1,returnDuration=math.max(.8,s.ground.retreatDuration or 0)}
  s.clock:set("knockout",.4)
  s.attack,s.dodge=nil,nil
end
function C.reinforce(s,name,deploy,resume)
  s.cut={phase='toOpponent',time=0,nextName=name,deploy=deploy,resume=resume,reinforcement=true}
  s.attack,s.dodge,s.pendingChannel=nil,nil,nil
end
function C.battleContinues(s)
  local c=s.cut
  if c.nextName or s.rocket and s.rocket:reserve()then return true end
  for i=2,#s.world.actors do
    local foe=s.world.actors[i]
    if foe.hp>0 and not foe.withdrawn then return true end
  end
  return false
end
local function showOpponent(s)
  local c=s.cut
  if s.rewardFlow and not c.evolutionsDone then
    c.evolutionsDone=true
    if C.battleContinues(s)then
      s.rewardFlow.afterRewards(function()showOpponent(s)end)
      return
    end
    -- Final KO: retain leveledSlots through closing dialogue/camera return.
    -- finish() owns the post-battle evolution checkpoint.
  end
  if c.nextName then phase(c,"announce")
  elseif c.groupContinue then phase(c,"toPlayer")
  elseif s.trainerId then phase(c,"dialogue"); s.page=1
  else phase(c,"wildFaint") end
end
function C.advance(s,sendOut)
  local c=s.cut
  if c.phase=="faintText" or c.phase=="rewards" then
    if c.phase=="rewards" then
      local reward=c.rewards[c.rewardIndex]
      if c.statWindow then
        StatGrowth.advance()
        if StatGrowth.isOpen() then return end
        c.statWindow=nil
      elseif reward.levelStep then
        StatGrowth.open(reward.mon,reward.levelStep.oldStats,reward.levelStep.newStats)
        c.statWindow=true
        return
      end
      if reward.moveTutorialEnd then
        s.game.session.modData.kantoMoveTutorialSeen=true;s.moveTutorialPending=nil
      end
      if reward.learnedMove and s.rewardFlow then
        s.rewardFlow.assign(reward,function()
          c.rewardIndex=c.rewardIndex+1
          if c.rewards[c.rewardIndex]then phase(c,"rewards")else showOpponent(s)end
        end)
        return
      end
      c.rewardIndex=c.rewardIndex+1
    end
    if c.rewards[c.rewardIndex] then phase(c,"rewards") else showOpponent(s) end
  elseif c.phase=="announce" then
    if c.deploy then c.deploy()else sendOut(s)end
    phase(c,"reveal")
  end
end
function C.closeStats(s)
  if s.cut and s.cut.statWindow then
    StatGrowth.close({silent=true})
    s.cut.statWindow=nil
  end
end
function C.update(s,dt,finish,transfer)
  local c=s.cut
  local hold=phaseDuration(c)
  if not hold then return end
  c.time=c.time+dt
  if c.phase=="faint" then
    local fallen=c.actor or s.world.actors[2]
    fallen.age=fallen.age+dt
  end
  if c.time<hold then return end
  if c.phase=="faint" then
    s.clock:set("knockout",nil)
    phase(c,"toOpponent")
  elseif c.phase=="toOpponent" then
    if c.reinforcement then phase(c,"announce")
    else
      phase(c,"faintText")
      if s.ground.rival then
        local fallen=c.actor or s.world.actors[2]
        transfer.start(s,fallen,fallen.fieldTrainer or s.ground.rival,"recall")
      end
    end
  elseif c.phase=="reveal" then
    phase(c,"toPlayer")
  elseif c.phase=="toPlayer" then
    s.cut=nil
    s.focusX,s.focusY=nil,nil -- the return shot ends on the active fighter
    if c.resume then c.resume()end
  elseif c.phase=="wildFaint" then
    phase(c,c.resume and not c.groupFinal and "toPlayer"or "toField")
  elseif c.phase=="toField" then
    s.cut=nil
    finish(s,"win")
  end
end
function C.endDialogue(s)
  s.page=nil
  phase(s.cut,"toField")
end
-- Follow in stage coordinates, independent of viewport size and render rate.
-- Only the desired focus is tethered. A dodge or teleport can outrun the camera.
function C.follow(s,dt)
  local a=s.preview or s.world.actors[s.unionSeat or 1]
  local tx,ty=a.x,a.y
  local foe=s.world.actors[a.lockTarget]
  local escaping=s.safari and s.safari.pilot and s.safari.pilot.phase=="fleeing"
  if foe and foe.hp>0 and not foe.withdrawn and not escaping then
    local dx,dy=(foe.x-a.x)*.5,(foe.y-a.y)*.5
    local distance=math.sqrt(dx*dx+dy*dy)
    local scale=distance>100 and 100/distance or 1
    tx,ty=tx+dx*scale,ty+dy*scale
  end
  local x,y=s.focusX or a.x,s.focusY or a.y
  local dx,dy=tx-x,ty-y
  local distance=math.sqrt(dx*dx+dy*dy)
  local step=s.walkSpeed*dt
  if distance<=math.min(step,.05) then
    s.focusX,s.focusY=tx,ty
  else
    -- Ease the last few pixels when an actor stops or the target changes.
    local fraction=math.min(step/distance,1-math.exp(-16*dt))
    s.focusX,s.focusY=x+dx*fraction,y+dy*fraction
  end
end
function C.camera(s,width,height,ground)
  local a=s.world.actors[1]
  local stage=s.ground
  if s.practice and not s.returnPan then return ground.camera(stage.ox+a.x,stage.oy+a.y,width,height)end
  local function origin(x,y)
    return math.floor(stage.ox+x-width/2),math.floor(stage.oy+y-height/2)
  end
  local ax,ay=origin(a.x,a.y)
  if s.captureTransition and s.returnedToField and not s.returnPan then
    local red=stage.trainer
    return math.floor(stage.ox+(red.startX or red.x)-width/2),math.floor(stage.oy+(red.startY or red.y)-height/2)
  end
  if s.returnPan then
    local p=s.returnPan;local from=p.from
    local sx,sy=from and from.x or ax,from and from.y or ay
    if from then sx=sx+(from.width-width)/2;sy=sy+(from.height-height)/2 end
    if p.fade then return sx,sy end
    local red=stage.trainer
    local ex=math.floor(stage.ox+(red.startX or red.x)-width/2)
    local ey=math.floor(stage.oy+(red.startY or red.y)-height/2)
    if p.toActor then ex,ey=ax,ay end
    local t=ease(p.age/p.duration)
    return math.floor(sx+(ex-sx)*t+.5),math.floor(sy+(ey-sy)*t+.5)
  end
  if s.wildIntro then
    local b=s.world.actors[2]
    -- Exploration already renders connected maps/border beyond map edges.
    -- Don't clamp this shot to a narrow route: that can leave the appearing
    -- Pokemon at the screen edge even after the pan has finished.
    local x,y,lift=C.fishingPose(s,b)
    local bx,by=origin(x,y-10-lift*.25)
    local c=s.wildIntro
    local t=c.phase=='return' and ease(c.time/duration.toPlayer) or 0
    return math.floor(bx+(ax-bx)*t+.5),math.floor(by+(ay-by)*t+.5)
  end
  local c=s.cut
  if not c or c.phase=="faint" or c.phase=="toOpponent" then
    ax,ay=origin(s.focusX or a.x,s.focusY or a.y)
  end
  if not c then return ax,ay end
  local subject=stage.rival or c.actor or s.world.actors[s.targetId or 2]
  -- Leave room above the ground anchor for the trainer and the incoming sprite.
  local bx,by=origin(subject.x,subject.y-10)
  local t=1
  if c.phase=="faint" then t=0
  elseif c.phase=="toOpponent" then t=ease(c.time/duration.toOpponent)
  elseif c.phase=="toPlayer" then t=1-ease(c.time/phaseDuration(c))
  elseif c.phase=="toField" then
    -- Match FireRed's actual exploration camera on the last frame.
    local red=stage.trainer
    ax=math.floor(stage.ox+(red.startX or red.x)-width/2)
    ay=math.floor(stage.oy+(red.startY or red.y)-height/2)
    t=1-ease(c.time/phaseDuration(c))
  end
  return math.floor(ax+(bx-ax)*t+.5),math.floor(ay+(by-ay)*t+.5)
end
function C.message(s)
  if s.transfer then return end
  if s.page then return s.pages[s.page] end
  if s.introPrompt then return s.introText end
  if s.tutorialMessage and s.tutorialMessage()then return s.tutorialMessage()end
  if s.outcome then return s.resultText end
  if s.world.winner and s.world.winner~=1 and s.hitLag==0 and not s.lossRead then
    return s.playerName.." fainted!"
  end
  local c=s.cut
  if not c then return end
  if c.phase=="faintText" then return c.fallen.." fainted!" end
  if c.phase=="rewards" then
    local reward=c.rewards[c.rewardIndex]
    return s.keyboard and reward.keyboardText or reward.text
  end
  if c.phase=="announce" then
    return s.trainerName.." sends out "..c.nextName.."!"
  end
end
function C.enemyAlpha(c)
  if c.reinforcement then return 1 end
  if c.wild then
    if c.phase=="toField" or c.resume and c.phase=="toPlayer"then return 0 end
    return c.phase=="wildFaint" and 1-ease(c.time/duration.wildFaint) or 1
  end
  if c.phase=="faint" or c.phase=="toOpponent" or c.phase=="reveal" or c.phase=="toPlayer" then return 1 end
  return 0
end
function C.barAmount(c)
  if c.phase=="toPlayer" then return math.min(1,(duration.toPlayer-c.time)/.25) end
  return 1-C.returnProgress(c)
end
function C.returnProgress(c)
  return c and c.phase=="toField" and ease(c.time/phaseDuration(c)) or 0
end
return C
