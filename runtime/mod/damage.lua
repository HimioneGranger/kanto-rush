local State=require("src.core.game3.battle.state")
local Damage=require("src.core.game3.battle.damage")
local moves=require("src.core.game3.constants.firered.moves").byName
local nativeMove,MistyStats,B,Held=...

local Pokemon=require("src.core.game3.pokemon")
local FieldDamage={}
-- Surge accounts for both types when choosing coverage against Rock or Ground.
local Types=require("src.core.game3.battle.types")
function FieldDamage.surgeMatchup(recipe,tune,observation)
  local first,second=observation.type1,observation.type2
  local rock,ground=Types.ID.ROCK,Types.ID.GROUND
  if first~=rock and second~=rock and first~=ground and second~=ground then return 0 end
  if tune.kind=="self" or ((tune.no_damage or (tune.damage or 0)<=0) and not recipe.id:match(":MOVE_THUNDER_WAVE$")) then return 0 end
  local mult=Types.effectiveness(Types.ID[recipe.move_type],first,second)
  if mult==0 then return nil end
  if tune.revision=="sonic_boom" then return .35 end -- fixed damage ignores resistance
  if mult>1 then return .55 end
  return mult<1 and -.45 or 0
end

local walkSteepness=5
function FieldDamage.walkSpeed(mon)
  local base=Pokemon.stats(mon.species).spe
  local tilesPerSecond=4.4-240/(base+85)
  -- Compare the summary stat to this species at levels 1 and 100 with
  -- a neutral nature, 15 Speed IVs and no EVs. Training can hit the cap early.
  local reference=2*base+15
  local low,high=math.floor(reference/100)+5,reference+5
  local progress=math.max(0,math.min(1,(mon.speed-low)/(high-low)))
  local growth=walkSteepness*progress/(1+(walkSteepness-1)*progress)
  return 16*tilesPerSecond*(.75+.75*growth)
end

function FieldDamage.refreshWalkSpeed(s,actor)
  local pace=FieldDamage.walkSpeed(actor.battler.mon)
  if actor.fieldBadges and actor.fieldBadges.badges[3] then pace=pace*1.1 end
  actor.walkSpeed,actor.speed,actor.aiBaseSpeed=pace,pace,pace
  if actor==s.world.actors[1] then s.walkSpeed=pace end
end

function FieldDamage.bind(actor,mon)
  local previousMon=actor.battler and actor.battler.mon
  actor.shiny=Pokemon.isShiny(mon)
  actor.battler=State.makeBattler(mon,actor.id==1 and "player" or "enemy")
  local passive = actor.battler.customPassive and Pokemon.customPassive(mon)
  actor.negativeDurationScale = actor.battler.customPassive=="shed_skin" and .7 or nil
  actor.controlLossScale = actor.battler.customPassive=="majestic" and .75 or nil
  actor.passiveName = passive and passive.name
  if previousMon ~= mon or actor.battler.customPassive ~= "ice_armor" then actor.iceQuiet,actor.icePlate=nil,nil end
  if actor.battler.customPassive ~= "insight" then actor.insightTarget,actor.insightBattler,actor.insightTime=nil,nil,nil end
  if actor.battler.customPassive ~= "quick_charge" then actor.quickChargeReady=nil end
  if actor.statuses and actor.battler.customPassive ~= "tailwind" then actor.statuses.tailwind=nil end
  if actor.statuses and actor.battler.customPassive ~= "composure" then actor.statuses.composure=nil end
  actor.hp,actor.maxHP=mon.hp,mon.maxHp
end

local function ignoresResistance(owner,target)
  return owner.statuses.odor_sleuth~=nil or not not B.identifiedBy(owner,target)
end
local function calculateBudget(owner,target,moveId,power,ignorePhysicalBuffs,cast)
  local user,foe=owner.battler,target.battler
  user.mon.hp,foe.mon.hp=owner.hp,target.hp
  user.status=owner.statuses.burn and "BRN" or user.mon.status
  if moveId==moves.MOVE_FACADE then
    user.status=owner.statuses.burn and 'BRN' or owner.statuses.toxic and 'TOX' or owner.statuses.poison and 'PSN'
      or (owner.statuses.numb or owner.statuses.paralyze) and 'PAR' or user.mon.status
  end
  foe.status=target.statuses.burn and "BRN" or foe.mon.status
  local bypass=ignorePhysicalBuffs or cast and cast.mistyBypassPhysical==true
  for _,key in ipairs({"attack","defense","spAtk","spDef"}) do
    user.stages[key]=MistyStats.stage(owner,key)
    foe.stages[key]=MistyStats.stage(target,key,key=="defense" and bypass)
  end
  if cast and cast.overloadStage then user.stages.spAtk=cast.overloadStage end
  -- Explicit cast power leaves native Flail/Low Kick/other dynamic powers
  -- untouched when absent. Helping Hand uses the existing cast.damageScale.
  power=cast and cast.mistyNativePower or power
  -- Native held effects read battler.item. Shadow that field for this calculation
  -- only, preserving both the active battler and its party record.
  local direHit=owner.statuses.dire_hit
  if direHit then user=setmetatable({focusEnergy=true},{__index=user}) end
  local hp,info=MistyStats.withNative(owner,target,bypass,function()
    if Held then user,foe=Held.damageBattler(owner,user),Held.damageBattler(target,foe) end
    return Damage.calc(user,foe,moveId,{noCrit=not direHit or (cast and cast.heldCritical~=nil),noRandom=true,power=power,
      badgeState=owner.fieldBadges or target.fieldBadges,
      neutralizeTypeDisadvantage=ignoresResistance(owner,target),
      noExplosionDefenseHalving=cast and cast.mistyNoExplosionDefenseHalving})
  end)
  if info.effectiveness==0 or info.failed then return nil,info end
  return hp,info
end

function FieldDamage.contact(owner,target,recipe,cast,shot,count,contact)
  -- Preserve the calculator's actual type/ability result for presentation.
  -- Volley budgets retain it with the cast, just like their damage budget.
  local function budget(user,foe,id,power,ignorePhysicalBuffs)
    local amount,info=calculateBudget(user,foe,id,power,ignorePhysicalBuffs,cast)
    cast.effectiveness=cast.effectiveness or {}
    cast.effectiveness[foe]=info.effectiveness
    cast.damageType=info.moveType
    return amount
  end
  local id=nativeMove(recipe)
  local tune=recipe.tuning
  if cast.reflectedHP then
    local susceptible=budget(owner,target,cast.counterReply and moves.MOVE_KARATE_CHOP or moves.MOVE_PSYCHIC,1)
    return susceptible and math.min(cast.reflectedHP,math.max(1,math.floor(target.maxHP*.3)))
  end
  if tune and tune.revision=='heavy_cut' then
    local amount=budget(owner,target,id==moves.MOVE_SHEER_COLD and moves.MOVE_POWDER_SNOW or moves.MOVE_SCRATCH,1)
    return amount and math.max(1,math.floor(target.maxHP*.45))
  end
  if tune and tune.revision=='triple_kick' then return budget(owner,target,id,10*math.min(3,shot or 1)) end
  if id==moves.MOVE_BEAT_UP then return budget(owner,target,id,15) end
  if tune and tune.status=='identified' then return 0 end
  if tune and tune.revision=='p_icicles' then return budget(owner,target,id,10)end
  if tune and tune.revision=='p_rock' then return budget(owner,target,id,25)end
  if tune and tune.revision=="stock_spit" then return budget(owner,target,id,({45,80,115})[cast.stockCount or 1])end
  if tune and tune.revision=="future" then return budget(owner,target,id,80)end
  if tune and (tune.revision=='dragon_fixed' or tune.revision=='super_fang' or tune.revision=='endeavor') then
    local hp=budget(owner,target,id);if not hp then return nil end
    local cap=tune.revision=='dragon_fixed' and math.ceil(target.maxHP*.4) or math.max(1,math.floor(target.maxHP*.35))
    return math.min(hp,cap)
  end
  if tune and tune.revision=='sonic_boom' then
    local hp=budget(owner,target,id)
    return hp and math.min(hp,math.ceil(target.maxHP*.4))
  end
  if tune and tune.revision=='sand_tomb' then return budget(owner,target,id,15) end
  if tune and tune.revision=='toss' then return budget(owner,target,id)end
  if tune and tune.revision=='thrash' then return budget(owner,target,id,id==moves.MOVE_OUTRAGE and 40 or 35)end
  if tune and tune.revision=='solar' then
    local hp=budget(owner,target,id);return hp and math.max(1,math.floor(hp*(.15+.85*(cast.solarPower or 0)))) or nil
  end
  -- Native damage skips type checks for zero-power status moves. Reuse the
  -- native Electric immunity/ability check without dealing probe damage.
  if id==moves.MOVE_THUNDER_WAVE then
    return budget(owner,target,id,1) and 0 or nil
  end
  if tune and tune.no_damage then return budget(owner,target,id,1) and 0 or nil end
  if tune and tune.revision=='drill' then
    local full=budget(owner,target,id,nil,true);local guarded=budget(owner,target,id)
    return guarded and math.floor((full+guarded)/2) or nil
  end
  if tune and tune.revision=='pursuit' and contact and contact.retreat then return budget(owner,target,id,80)end
  if tune and tune.revision=='slash' and cast.dodgeSlash then return budget(owner,target,id,95)end
  if tune and tune.strafe_power and contact and contact.strafe then return budget(owner,target,id,tune.strafe_power) end
  if tune and tune.revision=="hydro" then local hp=budget(owner,target,id);return hp and math.max(1,math.floor(hp*(.15+1.35*(cast.hydroPower or 0)))) end
  if tune and tune.vine_early_power then
    return budget(owner,target,id,contact and contact.sweet and tune.vine_sweet_power or tune.vine_early_power)
  end
  if tune and tune.projectile_far_power and contact and contact.distance>=contact.range*tune.projectile_power_threshold then
    return budget(owner,target,id,tune.projectile_far_power)
  end
  if recipe.tuning and recipe.tuning.channel then
    local hp=budget(owner,target,id)
    return hp and math.max(1,math.floor(hp*recipe.tuning.damage_fraction)) or nil
  end
  -- Ember and Bubble each share one FireRed damage roll across their volley. A true multihit
  -- move goes through the native calculator at full power for each hit.
  if tune and tune.revision=='volley' then
    local hp=budget(owner,target,id);if not hp then return nil end
    return math.floor(hp*shot/3+.5)-math.floor(hp*(shot-1)/3+.5)
  end
  if id~=moves.MOVE_EMBER and not (tune and (tune.shared_volley_damage or tune.revision=="tri_attack")) then return budget(owner,target,id) end
  cast.budgets=cast.budgets or {}
  local damage=cast.budgets[target]
  cast.budgetPierce=cast.budgetPierce or {}
  local pierce=ignoresResistance(owner,target)
  if damage==nil or cast.budgetPierce[target]~=pierce then
    cast.budgetPierce[target]=pierce
    cast.budgets[target]=nil
    damage=budget(owner,target,id)
    if damage==nil then return nil end
    cast.budgets[target]=damage
  end
  local function cumulative(index) return math.floor(damage*index/count+.5) end
  return cumulative(shot)-cumulative(shot-1)
end

-- Residual amounts in the arena recipes are points on their 100 HP scale.
function FieldDamage.residual(target,points)
  return math.max(1,math.floor(target.maxHP*points/100))
end
return FieldDamage
