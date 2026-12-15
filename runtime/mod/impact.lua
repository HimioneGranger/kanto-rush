local Impact={}
local settle=.075

-- Hurt poses no longer slow time. Pause/selection remain independent.
function Impact.updateClock(s)
  s.clock:set("hurt",nil)
end

-- Actual HP removed, normalized for level/species: 5% = 40 ms,
-- 10% = 60 ms, 25% = 120 ms; capped at 180 ms. Every direct
-- damaging contact qualifies, including channel particles and armor.
function Impact.duration(damage,maxHP)
  if damage<=0 then return 0 end
  return math.min(.18,.020+.4*damage/math.max(1,maxHP))
end

local function liftNumbers(numbers,actor)
  for _,number in ipairs(numbers) do
    if number.actor==actor and number.age<.7 then number.y=number.y-10 end
  end
end

function Impact.healthChange(s,actor,amount,attack)
  if amount==0 or s.world.actors[actor.id]~=actor then return end
  local height=s.world.library.bodies[tostring(actor.species)].idle_height
  local numbers=s.healthNumbers
  liftNumbers(numbers,actor)
  numbers[#numbers+1]={actor=actor,x=actor.x,y=actor.y-height-10,age=0,
    effectiveness=amount<0 and attack and attack.effectiveness and attack.effectiveness[actor] or nil,
    healing=amount>0,text=string.format(amount>0 and "+%d" or "%d",math.abs(amount))}
end

local function contactPopup(s,actor,text)
  liftNumbers(s.healthNumbers,actor)
  local height=s.world.library.bodies[tostring(actor.species)].idle_height
  s.healthNumbers[#s.healthNumbers+1]={actor=actor,x=actor.x,y=actor.y-height-10,age=0,text=text,healing=false}
end

function Impact.noEffect(s,actor)
  if actor.noEffectAt and s.world.time-actor.noEffectAt<1 then return false end
  actor.noEffectAt=s.world.time
  contactPopup(s,actor,"No effect!")
  return true
end

function Impact.missed(s,actor)
  contactPopup(s,actor,"Missed!")
end

function Impact.rangePopup(s,actor,text)
  if actor.rangePopupAt and s.world.time-actor.rangePopupAt<.6 then return end
  actor.rangePopupAt=s.world.time
  contactPopup(s,actor,text)
end

function Impact.tooTired(s,actor)
  -- A held channel can retry every simulation step while waiting for stamina.
  if actor.tiredPopupAt and s.world.time-actor.tiredPopupAt<1 then return false end
  actor.tiredPopupAt=s.world.time
  contactPopup(s,actor,"Too tired!")
  return true
end

function Impact.drawPopup(text,x,y,age,healing,effectiveness)
  local Font=require("src.ui.game3.frlg_font")
  local alpha=math.min(1,(1-age)/.35)
  local ink=healing and {.35,1,.48,alpha} or {1,.94,.87,alpha}
  effectiveness=effectiveness or 1
  if not healing and effectiveness>0 and effectiveness<1 then
    ink={141/255,43/255,44/255,alpha}
  end
  local width=Font.measure(text,{small=true})
  local tx,ty=math.floor(x-width/2),math.floor(y)
  local shadow={.08,.12,.12,alpha}
  if not healing and effectiveness>1 then
    for _,offset in ipairs({{-1,0},{1,0},{0,-1},{0,1}}) do
      Font.draw(text,tx+offset[1],ty+offset[2],{small=true,
        colors={fg={1,.75,.16,alpha},shadow={0,0,0,0},bg={0,0,0,0}}})
    end
    shadow={0,0,0,0}
  end
  Font.draw(text,tx,ty,{small=true,
    colors={fg=ink,shadow=shadow,bg={0,0,0,0}}})
end

function Impact.updateNumbers(s,dt)
  for i=#s.healthNumbers,1,-1 do
    local number=s.healthNumbers[i]
    number.age=number.age+dt
    if number.age>=1 or number.actor.withdrawn or s.world.actors[number.actor.id]~=number.actor then
      table.remove(s.healthNumbers,i)
    end
  end
end

function Impact.hit(s,target,attack,damage,authoredDamage,soft,armored)
  local follow=target.impact and attack.id~=nil and target.impact.cast==attack.id
  local weight=authoredDamage>=16 and 3 or authoredDamage>=9 and 2 or 1
  local duration=Impact.duration(damage,target.maxHP)
  -- Hold the crest at contact for another 3–6 frames at 60 Hz.
  if attack.hydroPower and damage>0 then duration=duration+.05+.05*attack.hydroPower end
  if duration>=s.hitLag then
    s.hitLag=duration
    s.hitFeedback={age=0,duration=duration,power=math.min(3,1+math.floor(damage/math.max(1,target.maxHP)*8)),
      flash=.12*math.min(1,damage/math.max(1,target.maxHP)/.25)}
  end
  if not armored then target.hurt=soft and .045 or math.max(target.hurt,.18+(weight-1)*.035)end
  -- The encounter clock already includes the unused part of this update.
  -- Date the flash at the substep that connected, even on a slow frame.
  target.impact={cast=attack.id,start=s.age-s.accumulator,
    dx=attack.dx or 0,dy=attack.dy or 0,
    pixels=armored and 0 or follow and 1 or weight,brightness=follow and .58 or .88}
end

-- Consume clock-scaled time without building a backlog of simulation steps. The
-- encounter clock (items, presentation and the flash) holds at contact too.
function Impact.consume(s,budget)
  local held=math.min(s.hitLag,budget)
  s.hitLag=math.max(0,s.hitLag-held)
  if s.hitFeedback then s.hitFeedback.age=s.hitFeedback.age+held end
  s.age=s.age-held
  return budget-held
end

local shake={{1,0},{-1,1},{0,-1},{1,1},{-1,0},{0,1},{1,-1},{-1,-1}}
function Impact.screen(s)
  local f=s.hitFeedback
  if s.hitLag<=1e-8 or not f then return 0,0,0 end
  local q=math.min(1,f.age/f.duration)
  local offset=shake[math.floor(f.age*60)%#shake+1]
  local pixels=math.max(1,math.ceil(f.power*(1-.5*q)))
  -- With procedural effects enabled, camera motion comes from vfx trauma.
  if s.vfx and s.vfx.enabled then pixels=0 end
  return offset[1]*pixels,offset[2]*pixels,f.flash*(1-.65*q),f.color
end

-- Only the native fixed simulation pauses. Game:update still services audio,
-- input callbacks, presentation and rendering, and no catch-up is accumulated.
function Impact.nativeFrame(s,game,dt,nextHook)
  local fixed=game.fixedUpdate
  local own=rawget(game,"fixedUpdate")
  game.fixedUpdate=function(owner,step)
    if s.hitLag>0 then s.update(step) else fixed(owner,step) end
  end
  local ok,err=pcall(nextHook,game,dt)
  game.fixedUpdate=own
  if not ok then error(err) end
end

-- The simulation cancels both attacks immediately. Keep their contact frames
-- for drawing only and fade the white flash on the hitlag clock.
function Impact.clashPose(s,actor)
  local slide,f=actor.knockback,s.hitFeedback
  if not (slide and slide.clashCast and slide.remaining==slide.duration
      and s.hitLag>0 and f and f.clash) then return actor,0 end
  local flash=math.min(.82,math.max(0,1-1.4*f.age/f.duration))
  return setmetatable({attack=slide.clashCast},{__index=actor}),flash
end

function Impact.pose(actor,now)
  local hit=actor.impact
  if not hit then return 0,0,0 end
  local strength=math.max(0,1-math.max(0,now-hit.start)/(hit.settle or settle))
  local kick=hit.pixels*strength*strength
  return hit.brightness*strength,math.floor(hit.dx*kick+.5),math.floor(hit.dy*kick+.5)
end

return Impact
