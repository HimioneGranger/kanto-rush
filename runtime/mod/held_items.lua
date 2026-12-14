-- Held equipment belongs to the individual, including when the field actor is
-- reused for an opponent, transformed, or temporarily taken off the field.
local Items = require("src.core.game3.items_data")
local NativeHeld = require("src.core.game3.battle.held_items")
local Moves = require("src.core.game3.battle.moves")
local Rules = require("src.core.game3.battle.rules")
local Pokemon = require("src.core.game3.pokemon")
local I = {}
for name, number in pairs(require("src.core.game3.constants.firered.items").byName) do
  I[name:sub(6)] = number
end
local H = {ids=I}

function H.item(a)
  if not a or not a.battler or a.statuses.item_suppressed then return 0 end
  return a.battler.item or 0
end

-- Keep the native damage routine for ordinary gear. Replace the four doubled
-- stats locally, after other field stat contributions have been calculated.
local speciesBoost = {
  [I.LIGHT_BALL]={stat="spAtk",[25]=true},
  [I.THICK_CLUB]={stat="attack",[104]=true,[105]=true},
}
function H.damageBattler(a, b)
  local item = H.item(a)
  local boost = speciesBoost[item]
  if boost and boost[Pokemon.national(b.species)] then
    local stat = boost.stat
    local mon = setmetatable({[stat]=math.floor(b.mon[stat]*1.5)}, {__index=b.mon})
    return setmetatable({item=0,mon=mon}, {__index=b})
  end
  if item~=b.item or item==I.CHOICE_BAND or (item==I.METAL_POWDER and a.rosterForm) then
    return setmetatable({item=0}, {__index=b})
  end
  return b
end

local function evolutionItem(mon,from,to)
  local item=Items.toNumericId(mon.item or mon.heldItem)
  if not item or item==0 then return end
  for _,row in ipairs(Pokemon.evolutions(from)) do
    if tonumber(row.method or row[1])==6 and tonumber(row.param or row[2])==item
        and (not to or tonumber(row.target or row[3])==to) then return item end
  end
end

function H.evolutions(mod)
  mod.hooks:wrap("evolution.allow_level_target",function(nextHook,mon,target,session)
    if mon.level>=40 and evolutionItem(mon,Pokemon.speciesOf(mon),target) then return true end
    return nextHook(mon,target,session)
  end)
  mod.hooks:wrap("evolution.check",function(nextHook,game,mon,row,trigger)
    if trigger.kind=="levelup" and row.methodId==6 and mon.level>=40
        and Items.toNumericId(mon.item or mon.heldItem)==row.param then return true end
    -- Wearing the branch item reserves Slowpoke for Slowking through Lv. 37.
    if trigger.kind=="levelup" and row.methodId==4 and evolutionItem(mon,Pokemon.speciesOf(mon)) then return false end
    return nextHook(game,mon,row,trigger)
  end)
  mod.events:on("pokemon.evolved",function(ev)
    local mon=ev.mon
    if evolutionItem(mon,ev.fromSpeciesId,ev.toSpeciesId) then mon.item,mon.heldItem=0,0 end
  end)
end

local cures = {
  [I.CHERI_BERRY]={"numb","paralyze"}, [I.CHESTO_BERRY]={"sleep"},
  [I.PECHA_BERRY]={"poison","toxic"}, [I.RAWST_BERRY]={"burn"},
  [I.ASPEAR_BERRY]={"freeze"}, [I.PERSIM_BERRY]={"confuse"},
  [I.LUM_BERRY]={"numb","paralyze","sleep","poison","toxic","burn","freeze","confuse"},
  [I.MENTAL_HERB]={"q_attract","confuse"},
}
local curesHP = {[I.ORAN_BERRY]=10,[I.BERRY_JUICE]=20,[I.SITRUS_BERRY]=30}
local flavor = {[I.FIGY_BERRY]=0,[I.WIKI_BERRY]=1,[I.MAGO_BERRY]=2,[I.AGUAV_BERRY]=3,[I.IAPAPA_BERRY]=4}
local pinch = {[I.LIECHI_BERRY]="attack",[I.GANLON_BERRY]="defense",[I.SALAC_BERRY]="speed",
  [I.PETAYA_BERRY]="spAtk",[I.APICOT_BERRY]="spDef"}
local stats = {"attack","defense","speed","spAtk","spDef"}
local drops = {weaken=true, exposed=true,special_exposed=true,inaccurate=true,sand_wake=true,
  slow=true,frostbite=true,sticky_contact=true,mud_blind=true,s_psychic=true,p_acid=true,q_kinesis=true}
local function clearDrops(a)
  local changed = (a.weaken or 0)>0
  a.weaken,a.weakenStages=0,nil
  for key in pairs(drops) do
    if a.statuses[key] then a.statuses[key]=nil; changed=true end
  end
  for source,entry in pairs(a.mistyStatContributions or {}) do
    local touched=false
    for _,part in ipairs({entry.stages,entry.raw}) do
      for k,v in pairs(part) do
        if v<0 then part[k]=nil; touched,changed=true,true end
      end
    end
    if touched and not next(entry.stages) and not next(entry.raw) then a.mistyStatContributions[source]=nil end
  end
  -- Curse combines a speed penalty and beneficial stages in one status.
  if a.statuses.curse_boost and (a.statuses.curse_boost.multiplier or 1)<1 then
    a.statuses.curse_boost.multiplier=1;changed=true
  end
  return changed
end

function H.attach(s,kernel,nativeMove,conditions)
  local w,B,S=s.world,kernel.behaviors,kernel.sim
  local histories={}
  if s.track then s.track(histories) end
  local function history(a)
    local mon=a.battler.mon
    if not histories[mon] then histories[mon]={clawUses=0,leftoverTicks=0,leftoverTime=0} end
    return histories[mon]
  end
  local function cue(a,item)
    a.heldItemCue={id=item,untilTime=w.time+.85}
  end
  local function consume(a,item)
    local b=a.battler
    b.item,b.mon.item,b.mon.heldItem=0,0,0
    cue(a,item)
  end
  local function effect(a,k,duration,multiplier)
    a.statuses[k]={remaining=duration,elapsed=0,ticks=0,multiplier=multiplier or 1}
  end
  local function wardActive(a,key,deadline)
    if not deadline then return false end
    local left=deadline-w.time
    if left<=0 then a.statuses[key]=nil;return false end
    if not a.statuses[key] then effect(a,key,left) end
    a.statuses[key].remaining=left
    return true
  end
  local function check(a)
    if not a.battler or a.withdrawn or a.hp<=0 then return end
    local h=history(a)
    if wardActive(a,"white_ward",h.whiteUntil) then clearDrops(a) end
    if wardActive(a,"mental_ward",h.mentalUntil) then B.cleanse(a,cures[I.MENTAL_HERB]) end
    local item=H.item(a)
    if item==0 then return end
    local keys=cures[item]
    if keys then
      for _,key in ipairs(keys) do
        if a.statuses[key] or (key=="sleep" and a.sleep>0) then
          consume(a,item)
          B.cleanse(a,keys);conditions.sync(a)
          if item==I.MENTAL_HERB then h.mentalUntil=w.time+10;effect(a,"mental_ward",10) end
          return
        end
      end
    elseif item==I.WHITE_HERB then
      if clearDrops(a) then consume(a,item);h.whiteUntil=w.time+10;effect(a,"white_ward",10) end
    elseif item==I.LEPPA_BERRY then
      if a.stamina<20 then consume(a,item);a.stamina=math.min(100,a.stamina+50) end
    elseif (curesHP[item] or flavor[item]) and a.hp*2<=a.maxHP then
      consume(a,item)
      B.heal(a,curesHP[item] or math.max(1,math.floor(a.maxHP/8)))
      if flavor[item] and NativeHeld.flavorRelation(a.battler.mon.personality,flavor[item])<0 then
        B.status(a,{status="confuse",status_duration=2},w,a)
      end
    elseif a.hp*4<=a.maxHP and (pinch[item] or item==I.LANSAT_BERRY or item==I.STARF_BERRY) then
      local stat=pinch[item]
      if item==I.STARF_BERRY then
        local options={}
        for _,k in ipairs(stats) do if k=="speed" or w.mistyStats.stage(a,k)<6 then options[#options+1]=k end end
        stat=options[1+math.floor(B.random(w)*#options)]
      end
      if stat and stat~="speed" and w.mistyStats.stage(a,stat)>=6 then return end
      consume(a,item)
      if stat=="speed" then effect(a,"berry_speed",8,item==I.STARF_BERRY and 1.4 or 1.25)
      elseif stat then
        w.mistyStats.set(a,"held_berry",8,{stages={[stat]=item==I.STARF_BERRY and 2 or 1},label=stat.." up"})
      else effect(a,"berry_focus",8) end
    end
  end
  w.escapeHold=function(a) return H.item(a)==I.SMOKE_BALL and .25 or 1 end
  w.checkHeldItems=check
  w.heldStatusBlocked=function(a,key)
    if not a.battler then return false end
    local h=history(a)
    return (h.mentalUntil or 0)>w.time and (key=="q_attract" or key=="confuse")
      or (h.whiteUntil or 0)>w.time and drops[key]
  end

  local function action(key) return key:match(":(MOVE_.+)$") or key end
  local function locked(a,key)
    return H.item(a)==I.CHOICE_BAND and a.choiceMove and a.choiceMove~=action(key)
        and not a.callingSleepMove
  end
  local can,reason=w.canAttack,w.moveUnavailable
  w.canAttack=function(a,key,ownOnly) return not locked(a,key) and (not can or can(a,key,ownOnly)) end
  w.moveUnavailable=function(a,key,ownOnly)
    if locked(a,key) then return "Choice Band: switch to change moves" end
    return reason and reason(a,key,ownOnly)
  end
  local function accepted(a,c)
    local item=H.item(a)
    if item==I.CHOICE_BAND and not a.choiceMove then a.choiceMove=action(c.key);cue(a,item) end
    if item==I.QUICK_CLAW then
      local h=history(a)
      if h.clawUses<4 then
        h.clawUses=h.clawUses+1
        cue(a,item)
        return true
      end
    end
  end
  local start,charge=w.onAttackStarted,w.onStoredChargeStart
  w.onAttackStarted=function(a,c,r)
    if start then start(a,c,r) end
    if not a.hydroFiring and not a.callingSleepMove and accepted(a,c) then
      c.startupRate=(c.startupRate or 1)*1.5
    end
  end
  w.onStoredChargeStart=function(a,c,r)
    if charge then charge(a,c,r) end
    local t=B.config(r)
    local field=t.revision=="solar" and "solarCharge" or "hydroCharge"
    a.heldClawCharges=a.heldClawCharges or {}
    if (a[field] or 0)<=0 then a.heldClawCharges[field]=accepted(a,c) end
    -- Quicken entry into the charging pose. Keep player-controlled charge
    -- buildup and stamina spent per unit of stored power intact.
    if H.item(a)==I.QUICK_CLAW and a.heldClawCharges[field] then c.chargeStart=.18/1.5 end
  end
  local walk=w.walkVector
  w.walkVector=function(a,x,y)
    if walk then x,y=walk(a,x,y) end
    local speed=(H.item(a)==I.MACHO_BRACE and .8 or 1)*B.multiplier(a,"berry_speed")
    return x*speed,y*speed
  end

  w.heldAccuracy=function(a,b,cast)
    local item=H.item(b)
    if item~=I.BRIGHT_POWDER and item~=I.LAX_INCENSE then return true end
    cast.heldAccuracy=cast.heldAccuracy or {}
    local mon=b.battler.mon
    if cast.heldAccuracy[mon]==nil then cast.heldAccuracy[mon]=B.roll(w,item==I.BRIGHT_POWDER and .90 or .95) end
    return cast.heldAccuracy[mon]
  end
  w.heldHitScale=function(a,r,c)
    if B.config(r).no_damage then return 1 end
    local item=H.item(a)
    local scale=item==I.CHOICE_BAND and 1.5 or 1
    local species=a.battler and a.battler.species
    if item==I.SCOPE_LENS or (item==I.LUCKY_PUNCH and species==113)
        or (item==I.STICK and species==83) or a.statuses.berry_focus then
      if c.heldCritical==nil then
        local row=Moves.get(nativeMove(r))
        local criticalUser=a.battler
        if item~=criticalUser.item then criticalUser=setmetatable({item=item},{__index=criticalUser}) end
        local stage=Rules.crit.stage(criticalUser,row)+(a.statuses.berry_focus and 2 or 0)
        if a.statuses.dire_hit then stage=stage+2 end
        c.heldCritical=B.roll(w,1/Rules.crit.CHANCE[math.min(4,stage)])
      end
      if c.heldCritical then scale=scale*1.5 end
    end
    return scale
  end
  local protected=w.revivalProtected
  w.revivalProtected=function(a)
    return (a.focusBandUntil or 0)>w.time or (protected and protected(a))
  end
  w.heldSurvival=function(a,c,damage)
    if damage<a.hp or H.item(a)~=I.FOCUS_BAND then return damage end
    local h=history(a)
    c.focusRolls=c.focusRolls or {}
    if h.focusSaved or c.focusRolls[a.battler.mon] then return damage end
    c.focusRolls[a.battler.mon]=true
    if B.roll(w,.10) then
      h.focusSaved=true;a.focusBandUntil=w.time+2
      cue(a,I.FOCUS_BAND);return math.max(0,a.hp-1)
    end
    return damage
  end
  local hit=w.afterHit
  w.afterHit=function(a,b,r,c,damage,shot)
    if hit then hit(a,b,r,c,damage,shot) end
    if damage<=0 or not a.battler or a.hp<=0 or a.withdrawn or not S.hostile(a,b) then return end
    local item=H.item(a)
    if item==I.SHELL_BELL and a.hp<a.maxHP then
      c.bellDamage=(c.bellDamage or 0)+damage
      local total=math.max(1,math.floor(c.bellDamage/8))
      B.heal(a,total-(c.bellPaid or 0));c.bellPaid=total
    elseif item==I.KINGS_ROCK and b.hp>0 then
      c.rockChecked=c.rockChecked or {}
      local mon=b.battler.mon
      if not c.rockChecked[mon] then
        c.rockChecked[mon]=true
        local row=Moves.get(nativeMove(r))
        if row and math.floor((row.flags or 0)/32)%2==1 and not S.startupArmored(w,b) and B.roll(w,.1) then
          b.hurt=b.hurt+.5;B.interrupt(b);cue(a,item)
        end
      end
    end
  end
  local before=w.beforeActorStep
  w.beforeActorStep=function(a,input,dt)
    check(a) -- Send-out ailments and any pending effects resolve before input.
    if before then before(a,input,dt) end
  end
  local step=w.afterStep
  w.afterStep=function(dt)
    if step then step(dt) end
    if w.winner then return end
    for _,a in ipairs(w.actors) do
      if a.battler and a.hp>0 and not a.withdrawn then
        check(a)
        if H.item(a)==I.LEFTOVERS and a.hp<a.maxHP then
          local h=history(a)
          if h.leftoverTicks<5 then
            h.leftoverTime=h.leftoverTime+dt
            if h.leftoverTime>=4-1e-8 then
              h.leftoverTime=h.leftoverTime-4;h.leftoverTicks=h.leftoverTicks+1
              B.heal(a,math.max(1,math.floor(a.maxHP/32)));cue(a,I.LEFTOVERS)
            end
          end
        end
      end
    end
  end
end
return H
