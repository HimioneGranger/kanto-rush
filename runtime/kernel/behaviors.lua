-- Reusable payloads. No sprites, species IDs, move names, or native formulas.
local B={}
local Shapes=require('combat_shapes')
-- Base displacement of an outward move hit in field pixels.
function B.pushDistance(distance,fixed)
 if fixed or distance<=0 then return distance end
 return distance*1.5+2
end
function B.config(recipe)
 if not recipe._arena then
  local result={species=recipe.adaptation.species}
  local parts = recipe.behavior and {recipe.behavior, recipe.presentation, recipe.tuning} or {recipe.adaptation}
  for _,part in ipairs(parts)do for k,v in pairs(part)do result[k]=v end end
  -- Apply size after scoped review edits. The authored range stays in base pixels.
  if not result.fixed_range and (result.kind == 'melee' or result.kind == 'beam' or result.kind == 'area' or result.kind == 'strike') then
   result.range_scale = Shapes.reachScale(result.species)
   result.range = result.range * result.range_scale
   if result.kind == 'strike' then
    result.min_range = result.min_range * result.range_scale
    result.radius = result.radius * result.range_scale
   end
  end
  recipe._arena=result
 end
 return recipe._arena
end
function B.multiplier(a,status)
 local s=a.statuses and a.statuses[status]
 local value=s and s.multiplier or 1
 if status=="slow" and a.statuses and a.statuses.sticky_contact then value=math.min(value,a.statuses.sticky_contact.multiplier) end
 if status=="slow" and a.statuses and a.statuses.frostbite then value=math.min(value,a.statuses.frostbite.multiplier) end
 local growth=status=="slow" and a.statuses and a.statuses.clinging_growth
 if growth and growth.remaining<=(growth.slowSeconds or 3)+1e-8 then return math.min(value,growth.multiplier) end
 return value
end
local harmful={torment=true,taunt=true,imprison=true,sticky_contact=true,haunting_mark=true,lingering_fear=true,frostbite=true,sand_wake=true,clinging_growth=true,identified=true,item_suppressed=true,nightmare=true,mud_blind=true,s_psychic=true,p_acid=true,t_mean=true,t_trick=true,q_attract=true,q_kinesis=true,haunted=true,disabled=true,encore=true,special_exposed=true,sleep=true,weaken=true,exposed=true,slow=true,numb=true,poison=true,burn=true,toxic=true,freeze=true,paralyze=true,stun=true,confuse=true,root=true,inaccurate=true,seed=true,yawn=true,recovery_lock=true,bound=true,scented=true}
local stats={sticky_contact=true,frostbite=true,sand_wake=true,mud_blind=true,s_psychic=true,p_acid=true,q_kinesis=true,special_exposed=true,weaken=true,exposed=true,slow=true,inaccurate=true}
function B.random(world)
 world.rngState=((world.rngState or 1729)*48271)%2147483647
 return world.rngState/2147483647
end
function B.roll(world,chance)return chance>=1 or chance>0 and B.random(world)<chance end
function B.sleepMove(key)
 return type(key)=="string" and (key:match(":MOVE_SLEEP_TALK$") or key:match(":MOVE_SNORE$"))
end
function B.blocked(a,action,key)
 local s=a.statuses
 return (a.knockback and a.knockback.spinFacing~=nil) or a.toss or (a.sleep>0 and not B.sleepMove(key) and not (key and a.callingSleepMove==key)) or s.freeze or s.stun or (action=='move'and s.root)or(action~='move'and s.paralyze)or(action=='dodge'and (s.root or s.bound or s.binding))
end
local function markSource(a) return a.battler and a.battler.mon or a end
function B.identifiedBy(owner,target)
 local mark=target.statuses.identified
 return mark and mark.sources and mark.sources[markSource(owner)]~=nil
end
-- Hostile cancellation is distinct from a completed cast, voluntary release,
-- or switch. Use the receipt from this start, including fractional discounts.
function B.interrupt(a)
 local cast=a.attack
 local charge=a.chargingHydro
 -- Channels own release processing from tick one, but remain in windup
 -- until their first paid pulse. An ended stream has no refundable startup.
 local winding=cast and (not cast.released or (cast.shots==0 and not cast.channelStopped))
 local interrupted=winding and cast or charge
 if interrupted and a.cooldowns[interrupted.key] then
  a.cooldowns[interrupted.key]=math.min(1,a.cooldowns[interrupted.key])
 end
 local paid=(winding and cast.staminaPaid or 0)+(charge and charge.staminaPaid or 0)
 if a.stamina and paid>0 then a.stamina=math.min(100,a.stamina+paid*.5) end
 a.attack=nil
 a.chargingHydro=nil
end
function B.effectiveSlow(a,scale)
 if a.controlLossScale and scale<1 then return 1-(1-scale)*a.controlLossScale end
 return scale
end
local function primaryStatus(a,tune,world,owner,noFreeze)
 local status=tune.status;if not status or a.hp<=0 then return false end
 if status=='confuse' and a.statuses.confuse then return false end
 if world and world.heldStatusBlocked and world.heldStatusBlocked(a,status) then return false end
 if status=='freeze' and noFreeze then return false end
 if status=='sleep'and a.statuses.sleepless then return false end
 if not tune.unblockable_status and harmful[status]and owner~=a and(a.statuses.safeguard or a.statuses.protect or(stats[status]and a.statuses.mist))then return false end
 if world and not B.roll(world,tune.status_chance or 1)then return false end
 if status=='slow' and tune.freeze_slowed_seconds and (a.statuses.slow or B.multiplier(a,'slow')<1) then
  local frozen=B.status(a,{status='freeze',status_duration=tune.freeze_slowed_seconds},world,owner,noFreeze)
  if frozen then a.statuses.sticky_contact=nil;a.statuses.slow=nil;a.statuses.clinging_growth=nil;a.statuses.frostbite=nil end
  return frozen
 end
 local duration=tune.status_duration
 if status=='freeze' and not tune.freeze_override then duration=(world and world.rules and world.rules.combat or {}).freeze_duration or duration end
 if duration and harmful[status] then duration=duration*(a.negativeDurationScale or 1) end
 if duration and status=='stun' then duration=duration*(a.controlLossScale or 1) end
 if status=='sleep'then a.sleep=math.max(duration,a.statuses.nightmare and a.statuses.nightmare.remaining or 0);B.interrupt(a);a.dodge=nil;a.age=0;a.restPending=nil
 elseif status=='weaken'then a.weaken=duration;a.damageMultiplier=tune.damage_multiplier;a.weakenStages=tune.status_stages or 1
 else
  local sources
  if status=='identified' and owner then
   sources=a.statuses.identified and a.statuses.identified.sources or {}
   sources[markSource(owner)]=duration
  end
  a.statuses[status]={sources=sources,remaining=duration,multiplier=tune.status_multiplier or 1,elapsed=0,ticks=0,source=owner and owner.id,cue=tune.status_cue}
  if tune.status_stages then a.statuses[status].stages=tune.status_stages end
  if status=='regenerate' and tune.regen_fraction then
   a.statuses[status].healTotal=a.maxHP*tune.regen_fraction
   a.statuses[status].healTicks=duration
  end
  if tune.next_hit then a.statuses[status].remaining=math.huge end
  if status=='nightmare' then a.sleep=math.max(a.sleep,duration) end
  if status=='freeze'or status=='stun'or status=='paralyze'then B.interrupt(a);a.dodge=nil;a.age=0 end
 end
 return true
end
function B.status(a,tune,world,owner,noFreeze,recipe)
 local payload=tune
 if recipe and tune.status_duration and world and world.statusDurationScale then
  local scale=world.statusDurationScale(owner,recipe)
  if scale~=1 then payload=setmetatable({status_duration=tune.status_duration*scale},{__index=tune}) end
 end
 local applied=primaryStatus(a,payload,world,owner,noFreeze)
 if applied and world and world.onPassiveStatusApplied then
  world.onPassiveStatusApplied(a,tune.status,owner,payload~=tune,harmful[tune.status])
 end
 -- Each payload independently checks admission and chance. Mist blocking a
 -- slow must not suppress an unrelated poison; Protect still blocks both.
 if tune.additional_status then
  local secondary=B.status(a,tune.additional_status,world,owner,noFreeze,recipe)
  applied=applied or secondary
 end
 return applied
end
-- Count the initiating cast, so pellets, repeated swings and beam ticks
-- share one reduction for each victim. The hit that applies confusion keeps
-- its full duration even when later pellets from that same cast connect.
function B.confusionHit(target,cast,previous)
 local status=target.statuses.confuse
 if not status then return end
 cast.confusionContacts=cast.confusionContacts or {}
 if cast.confusionContacts[target] then return end
 cast.confusionContacts[target]=true
 if status==previous then
  status.remaining=status.remaining-1
  if status.remaining<=0 then target.statuses.confuse=nil end
 end
end
function B.cleanse(a,statuses)
 if statuses then
  for _,key in ipairs(statuses)do
   a.statuses[key]=nil
   if key=='sleep'then a.sleep=0;a.restPending=nil;a.statuses.nightmare=nil
   elseif key=='inaccurate'then a.statuses.sand_wake=nil
   elseif key=='slow'then a.statuses.clinging_growth=nil;a.statuses.frostbite=nil;a.statuses.sticky_contact=nil
   elseif key=='weaken'then a.weaken=0 end
  end
  return
 end
 a.sleep=0;a.weaken=0;a.restPending=nil
 for key in pairs(a.statuses)do if harmful[key]then a.statuses[key]=nil end end
end
function B.phaseAmount(a)
 local cast=a.attack
 if not cast or not cast.phaseKind then return 0 end
 local age=math.max(0,cast.age-(cast.qStartupDelay or 0))
 if age>=cast.phaseDuration then return 0 end
 local transition=math.min(.20,cast.phaseDuration/3)
 return math.min(1,age/transition,(cast.phaseDuration-age)/transition)
end
function B.trackable(a)
 return a.hp>0 and (not a.statuses.camouflage or a.statuses.scented) and B.phaseAmount(a)<1
end
function B.wakeOnHit(a)
 if not a.statuses.nightmare then a.sleep=0;a.restPending=nil end
end
function B.wake(a)
 if a.restPending then local amount=a.restPending;a.restPending=nil;B.cleanse(a);B.heal(a,a.maxHP*amount)end
end
function B.tick(a,dt,world,S)
 -- Stable order gives repeatable results even when several conditions tick together.
 local keys={};for key in pairs(a.statuses)do keys[#keys+1]=key end;table.sort(keys)
 for _,key in ipairs(keys)do
  local s=a.statuses[key]
  if s then
   local valid=not (world and world.validateStatus and world.validateStatus(a,key,s)==false)
   if not valid then s.remaining=0 end
   local used=math.min(dt,s.remaining);s.remaining=s.remaining-dt
   if key=="confuse" then s.elapsed=(s.elapsed or 0)+used end
   if s.sources then
    for source,left in pairs(s.sources) do
     s.sources[source]=left>dt and left-dt or nil
    end
   end
   if world and not world.winner and a.hp>0 and(key=='poison'or key=='burn'or key=='toxic'or key=='seed'or key=='regenerate'or key=='haunted'or key=='nightmare')then
    s.elapsed=s.elapsed+used
    while s.elapsed>=1-1e-8 and not world.winner and a.hp>0 do
     s.elapsed=s.elapsed-1;s.ticks=s.ticks+1
     if key=='regenerate'then
      local amount=3
      if s.healTotal then
       amount=math.floor(s.healTotal*math.min(s.ticks,s.healTicks)/s.healTicks+1e-8)
        -math.floor(s.healTotal*math.min(s.ticks-1,s.healTicks)/s.healTicks+1e-8)
      end
      B.heal(a,amount)
     else
      local owner=s.sourceActor or world.actors[s.source]or a
      local damage=S.periodicDamage(world,owner,a,key=='nightmare'and 5 or key=='haunted'and 4 or key=='burn'and 2 or key=='toxic'and (s.tickProfile and s.tickProfile[math.min(s.ticks,#s.tickProfile)]or math.min(8,s.ticks*2))or 3,key)
      if key=='seed'then B.heal(owner,damage)end
     end
    end
   end
   if s.remaining<=0 then
    a.statuses[key]=nil
    if valid and key=='yawn'and world and not world.winner then B.status(a,{status='sleep',status_duration=s.sleepDuration or 2},world,s.sourceActor or world.actors[s.source])end
   end
  end
 end
end
function B.heal(a,amount)
 local old=a.hp;if old<=0 then return 0 end
 a.hp=math.min(a.maxHP,a.hp+math.max(0,math.floor(amount)))
 local healed=a.hp-old
 if healed>0 and a.onHealthChange then a.onHealthChange(a,healed) end
 return healed
end
function B.damage(owner,target,tune,world)
 local base=tune.damage or 0
 if tune.damage_mode=='half_target'then return math.floor(target.hp/2)end
 if tune.damage_mode=='hp_difference'then return math.max(0,target.hp-owner.hp)end
 if tune.damage_mode=='fixed'then return math.min(target.hp,base)end
 if tune.damage_mode=='low_hp'then base=base+(tune.damage_bonus or 0)*(1-owner.hp/owner.maxHP)end
 local critical=world and B.roll(world,math.max(tune.crit_chance or 0,owner.statuses.critical and owner.statuses.critical.multiplier or 0))and 1.5 or 1
 local damage=math.max(0,math.floor(base*critical*(owner.weaken>0 and owner.damageMultiplier or 1)*B.multiplier(owner,'power')*B.multiplier(target,'guard')*B.multiplier(target,'exposed')))
 return damage -- the caller caps actual HP loss after distance and per-stage scaling
end
function B.accurate(world,owner,target,tune,mudMiss,cast)
 if tune.sure_hit or owner.statuses.sure_shot then return true end
 local certain=world and world.ignoresAccuracy and world.ignoresAccuracy(owner)
 if mudMiss and not certain then return false end
 local evasion=0
 if not B.identifiedBy(owner,target) and not target.statuses.scented then
  local status=target.statuses.evasion
  local cover=world and world.surfaces and world.surfaces:coverEvasion(target) or 0
  local insight=world and world.insightEvasion and world.insightEvasion(target,owner) or 0
  evasion=math.max(status and status.multiplier or 0,cover,insight)
 end
 local accuracy=owner.statuses.inaccurate
 local footing=world and world.surfaces and world.surfaces:sandAccuracy(owner) or 1
 local chance=math.min(accuracy and accuracy.multiplier or 1,B.multiplier(owner,"sand_wake"))*footing*(1-evasion)
 if certain then
  if (mudMiss or chance<1) and world.passiveUsed then world.passiveUsed(owner) end
  return true
 end
 if cast and world and world.heldAccuracy and not B.identifiedBy(owner,target) and not target.statuses.scented
     and not world.heldAccuracy(owner,target,cast) then return false end
 return B.roll(world,chance)
end
function B.useful(owner,target,tune)
 if tune.kind=='self'then
  if tune.rest then return owner.hp<owner.maxHP*.65 end
  if tune.heal_fraction then return owner.hp<=owner.maxHP*(1-tune.heal_fraction*.6)end
  if tune.regen_fraction then
   return owner.hp<=owner.maxHP*(1-tune.regen_fraction*.6) and not owner.statuses.regenerate
  end
  if tune.cleanse then
   if owner.sleep>0 or owner.weaken>0 then return true end
   for key in pairs(owner.statuses)do if harmful[key]then return true end end
   return false
  end
  if tune.cleanse_statuses then
   for _,key in ipairs(tune.cleanse_statuses)do
    if owner.statuses[key]or(key=='sleep'and owner.sleep>0)or(key=='weaken'and owner.weaken>0)then return true end
   end
   return false
  end
  target=owner
 end
 if tune.requires_sleep and target.sleep<=0 then return false end
 if tune.damage_mode=='hp_difference'and target.hp<=owner.hp then return false end
 if (tune.damage or 0)>0 then return true end
 if tune.status=='identified' then return not B.identifiedBy(owner,target) end
 if tune.status=='sleep'then return target.sleep<.3 end
 if tune.status=='weaken'then return target.weaken<.3 end
 local s=tune.status and target.statuses[tune.status]
 return not s or s.remaining<.3
end
function B.label(a)
 local labels={}
 if a.sleep>0 then labels[#labels+1]='Asleep' end
 if a.weaken>0 then labels[#labels+1]='Attack down' end
 for _,s in ipairs({{'poison','Poison'},{'toxic','Toxic'},{'burn','Burn'},{'freeze','Frozen'},{'paralyze','Paralyzed'},{'numb','Numb'},
 {'stun','Stunned'},{'recovery_lock','Recovery stopped'},{'root','Rooted'},{'confuse','Confused'},{'protect','Protected'},{'guard','Guard'},
 {'power','Attack up'},{'rage','Rage'},{'growth','Sp. Attack up'},{'focus','Focused'},{'mud_guard','Grounded'},{'bound','Bound'},{'binding','Binding'},
 {'light_screen','Light Screen'},{'scented','Scented'},{'skull_guard','Braced'},{'decoy','Decoys'},{'swagger','Swagger: Attack up'},
 {'defense_up','Defense up'},{'exposed','Defense down'},{'haste','Haste'},{'slow','Slowed'},{'inaccurate','Accuracy down'},
 {'evasion','Evasion'},{'critical','Focus'},{'endure','Endure'},{'safeguard','Safeguard'},{'mist','Mist'},{'seed','Seeded'},{'regenerate','Regenerating'},{'yawn','Drowsy'},{'sleepless','Sleepless'},{'sure_shot','Sure shot'},
 {'torment','Torment'},{'perish_song','Perish Song'},{'ancient_ward','Stone ward'},{'detect','Evade ready'},{'countering','Counter ready'},{'camouflage','Camouflaged'}})do
  if a.statuses[s[1]]then labels[#labels+1]=s[2]end
 end
 return table.concat(labels,' / ')
end

-- Delivery handlers separate contact geometry from damage/status/healing payloads.
local delivery={}
function delivery.electric(world,a,attack,recipe)
 world.releaseElectric(a,attack,recipe)
end
-- A circular strike, optionally acquired at the foe's current position on
-- release. Once spawned it stays fixed, including misses and blocked hits.
function delivery.strike(world,a,attack,recipe,S,tune,x,y)
 local sx,sy=Shapes.strikePoint(world,a,attack,tune,B.trackable)
 local fx=S.effect(world,tune.impact,sx,sy,attack.facing,nil,tune.impact_speed)
 if fx then fx.impactKey=attack.key end
 for _,target in ipairs(world.actors) do
  if target.id~=a.id and target.hp>0 then
   local tx,ty=target.x+target.hurtX,target.y+target.hurtY
   if (tx-sx)^2+(ty-sy)^2<=(tune.radius+target.hurtRadius)^2
       and not S.wallTime(world,x,y,tx-x,ty-y,0,-a.emitterY) then
    if S.hit(world,a,target,recipe,tx,ty,attack) then attack.hadHit=true end
   end
  end
 end
 if not attack.hadHit then S.event(world,'miss',a,'Miss') end
end
function delivery.self(world,a,attack,recipe,S,tune)
 if tune.forecast_seconds then a.forecast=tune.forecast_seconds end
 if tune.cleanse then B.cleanse(a)
 elseif tune.cleanse_statuses then B.cleanse(a,tune.cleanse_statuses)end
 local charges=math.max(1,a.stockpile or 0)
 if tune.stockpile=='store'then a.stockpile=math.min(3,(a.stockpile or 0)+1)end
 local healed=B.heal(a,(tune.heal_fraction or 0)*a.maxHP*(tune.stockpile=='heal'and charges or 1));
 if tune.stockpile=='heal'then a.stockpile=0 end
 if B.status(a,tune,world,a,nil,recipe) and a.statuses[tune.status] then
  a.statuses[tune.status].moveKey=attack.key
  a.statuses[tune.status].castId=attack.id
 end
 if tune.rest and a.sleep>0 then a.restPending=.5;a.attack=nil end
 local fx=S.effect(world,tune.impact,a.x+a.hurtX,a.y+a.hurtY,attack.facing,nil,tune.impact_speed)
 if fx then fx.impactKey=attack.key end
 S.event(world,'self',a,recipe.name..(healed>0 and '  +'..healed or ''))
end
function delivery.beam(world,a,attack,recipe,S,tune,x,y)
 local stop=S.wallTime(world,x,y,attack.dx*tune.range,attack.dy*tune.range,tune.radius,-a.emitterY)
 local duration=.24/(tune.release_speed or 1)
 if tune.finish_body and tune.beam then duration=math.max(duration,world.library.effects[tostring(tune.beam)].directions[attack.facing+1].duration_ticks*world.library.timebase.seconds_per_tick/(tune.release_speed or 1))end
 if tune.stream_seconds then duration=tune.stream_seconds end
 if tune.stream_seconds or tune.cone_degrees then attack.bodyEnd=math.max(attack.bodyEnd or 0,attack.release+duration)end
 table.insert(world.beams,{x=x,y=y,dx=attack.dx,dy=attack.dy,length=tune.stream_seconds and 0 or tune.range*(stop or 1),key=attack.key,facing=attack.facing,age=0,duration=duration,owner=a.id,attack=attack,
  emission=world.emission and world.emission(world,a,attack,recipe)})
end
function delivery.projectile(world,a,attack,recipe,S,tune,x,y,shot)
 local forward=a.emitterForward
 local dx,dy=attack.dx,attack.dy
 if world.projectileDirection then dx,dy=world.projectileDirection(a,attack,recipe,shot or 1,dx,dy)end
 local reach
 dx,dy,reach=Shapes.throwTrajectory(world,{dx=dx,dy=dy,shots=attack.shots or shot or 1},tune,B.random)
 local blocked,obstacle=S.wallTime(world,x,y,dx*forward,dy*forward,0,-a.emitterY)
 if blocked and not tune.through_walls then
  if obstacle and world.hitObstacle then world.hitObstacle(obstacle,recipe,attack,shot or 1) end
  S.event(world,'blocked',a,'Blocked')
  if S.endProjectile then
   S.endProjectile(world,{x=x+dx*forward*math.max(0,blocked-.001),y=y+dy*forward*math.max(0,blocked-.001),
    dx=dx,dy=dy,caster=a,owner=a.id,key=attack.key,attack=attack,shot=shot or 1,facing=S.facing(dx,dy),age=0,distance=0,groundOffset=-a.emitterY,groundLift=a.hurtY~=nil and(-a.hurtY-3)or nil},recipe,'emission',nil,false,obstacle)
  end
  return
 end
 local projectile={range=reach,x=x+dx*forward,y=y+dy*forward,dx=dx,dy=dy,owner=a.id,caster=a,key=attack.key,facing=S.facing(dx,dy),age=0,distance=0,attack=attack,shot=shot or 1,groundOffset=-a.emitterY,groundLift=a.hurtY~=nil and(-a.hurtY-3)or nil,
  emission=world.emission and world.emission(world,a,attack,recipe)}
 if tune.revision=="bonemerang" then projectile.legHits={} end
 table.insert(world.projectiles,projectile)
 if world.onProjectileSpawned then world.onProjectileSpawned(a,attack,recipe,projectile)end
end
function delivery.area(world,a,attack,recipe,S,tune,x,y)
 if tune.revision=='uproar' then B.status(a,{status='sleepless',status_duration=tune.status_duration},world,a) end
 if tune.area_effect and tune.revision~='poison' then S.effect(world,tune.area_effect,x,y,attack.facing,nil,tune.impact_speed)end
 if tune.ring_waves then
  local tick=world.library.timebase.seconds_per_tick/(tune.release_speed or 1)
  table.insert(world.bursts,{rings=true,castId=attack.id,x=x,y=y,owner=a.id,key=attack.key,facing=attack.facing,age=0,duration=51*tick,tickSeconds=tick,radius=tune.range})
  return
 end
 local connected=false
 table.insert(world.bursts,{x=x,y=y,groundY=a.y,key=attack.key,radius=tune.range,age=0,duration=.4})
 for _,target in ipairs(world.actors)do if target.id~=a.id and target.hp>0 then
  local dx,dy=target.x+target.hurtX-x,target.y+target.hurtY-y
  if tune.center_on_feet then dx,dy=target.x-x,target.y-y end
  if dx*dx+dy*dy<=(tune.range+target.hurtRadius+1e-7)^2 and not S.wallTime(world,x,y,dx,dy,0,tune.center_on_feet and 0 or -a.emitterY)then
   connected=S.hit(world,a,target,recipe,target.x+target.hurtX,target.y+target.hurtY,attack)or connected
  end
 end end
 if tune.impact_on_miss and not attack.playedImpact then
  local fx=S.effect(world,tune.impact,a.x+a.hurtX,a.y+a.hurtY,attack.facing,nil,tune.impact_speed)
  if fx then fx.impactKey=attack.key end
 end
 if world.hitAreaObstacles then
  connected=world.hitAreaObstacles(a.x,a.y,tune.range,recipe,attack) or connected
 end
 if not connected then S.event(world,'miss',a,'Miss')end
end
function delivery.melee()end -- active contact windows are stepped by the simulation
function delivery.vines(world,a,attack,recipe,S)
 assert(world.releaseVines,'Missing procedural vine delivery')(a,attack,recipe)
end
function delivery.ground(world,a,attack,recipe)
 world.placeGround(a,attack,recipe)
end
function B.projectile(world,a,attack,recipe,S,shot)
 local tune=B.config(recipe);delivery.projectile(world,a,attack,recipe,S,tune,a.x+a.emitterX,a.y+a.emitterY,shot)
end
function B.release(world,a,attack,recipe,S)
 local mud = a.statuses.mud_blind
 if mud and B.config(recipe).kind == 'projectile' then
  attack.mudMiss = not B.roll(world,mud.multiplier)
  a.statuses.mud_blind = nil
 end
 if world.snatchRecipient and B.config(recipe).kind=='self' then
  attack.supportRecipient=world.snatchRecipient(a,recipe)
 end
 if world.onAttackReleased then world.onAttackReleased(a,attack,recipe)end
 -- Move history, stamina and cooldown belong to the original caster. Only
 -- the self-targeted payload changes recipient.
 a=attack.supportRecipient or a
 if world.releaseRevision and world.releaseRevision(a,attack,recipe) then return end
 local tune=B.config(recipe);local x,y=a.x+a.emitterX,a.y+a.emitterY
 if tune.stockpile=='spend'then attack.stockpileBonus=(a.stockpile or 0)*8;a.stockpile=0 end
 if tune.blink then S.sweepBody(world,a,attack.dx*tune.blink,attack.dy*tune.blink,true);x,y=a.x+a.emitterX,a.y+a.emitterY end
 if tune.weather then world.weather={castId=attack.id,name=tune.weather,remaining=6,duration=6}end
 if tune.preview_only then S.event(world,'preview',a,'Animation preview: '..recipe.name)end
 if tune.shake_px then world.shake={power=tune.shake_px,remaining=.23}end
 if tune.center_on_feet then x,y=a.x,a.y end
 local offset=(tune.ring_waves or tune.center_on_feet) and 0 or a.emitterForward
 local fx=S.effect(world,tune.release,tune.ground_fx and a.x or x+attack.dx*offset,
  tune.ground_fx and a.y or y+attack.dy*offset,attack.facing,nil,tune.release_speed)
 if fx then fx.releaseKey=attack.key end
 if fx and not tune.center_on_feet and not tune.ground_fx and world.emission then fx.emission=world.emission(world,a,attack,recipe) end
 if tune.ring_waves and fx then fx.scale=tune.range/40 end
 assert(delivery[tune.kind],'Unsupported delivery family '..tostring(tune.kind))(world,a,attack,recipe,S,tune,x,y)
 if tune.recoil_distance then
  a.knockback={voluntary=true,dx=-attack.dx,dy=-attack.dy,distance=tune.recoil_distance,
   duration=tune.recoil_seconds,remaining=tune.recoil_seconds,wallStun=0}
 end
end
return B
