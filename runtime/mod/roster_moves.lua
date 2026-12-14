-- Field effects for the remaining Rescue Team learnsets.
local Types = require('src.core.game3.battle.types')
return function(K, stats)
  local S, B = K.sim, K.behaviors
  local R = {}
  local function present(w,a)
    return a and a.hp>0 and not a.withdrawn and w.actors[a.id]==a
  end
  local function setHP(a,hp)
    local previous=a.hp
    a.hp=math.max(1,math.min(a.maxHP,math.floor(hp)))
    if a.onHealthChange and previous~=a.hp then a.onHealthChange(a,a.hp-previous) end
  end
  local function copyable(w,b)
    local moves={}
    for slot=1,4 do
      local key=b.moves[slot]
      local r=key and w.library.moves[key]
      if r and not r.borrowedFrom and B.config(r).revision~='transform' then moves[slot]=key end
    end
    return moves
  end
  local function dreamMoves(w,a,ownOnly)
    local options={}
    for slot=1,4 do
      local key=a.moves[slot]
      local r=key and w.library.moves[key]
      if r and not r.borrowedFrom then
        local t=B.config(r)
        -- A sleeping user can perform a normal autonomous attack. Moves requiring
        -- a second button edge or another sleep call cannot be delegated.
        local rev=t.revision
        if t.damage>0 and not t.no_damage and not t.channel and rev~='mega_punch' and rev~='mega_kick'
          and rev~='solar' and rev~='hydro' and rev~='snore' and t.kind~='self'
          and (a.cooldowns[key] or 0)<=0 and (not w.moveUnavailable or not w.moveUnavailable(a,key,ownOnly)) then
          options[#options+1]=key
        end
      end
    end
    return options
  end
  function R.leave(w,a)
    if a.rosterForm then
      local original=a.rosterForm
      S.setSpecies(w,a,original.species)
      a.moves,a.shiny,a.unownForm=original.moves,original.shiny,original.unownForm
    end
    a.rosterForm,a.pendingForm,a.perishAt,a.dreamCast=nil,nil,nil,nil
    a.statuses.torment,a.statuses.ancient_ward,a.statuses.perish_song=nil,nil,nil
  end
  local function mark(w,a)
    a.perishAt=w.time+3
    B.status(a,{status='perish_song',status_duration=3},w,a)
  end
  function R.attach(s)
    local w=s.world
    w.rosterSpikes={}
    local wishes={}
    if s.track then s.track(wishes) end
    w.wishRemaining=function(a)return math.max(0,(wishes[a.id] or 0)-w.time)end
    w.sleepTalkOptions=function(a,ownOnly)return dreamMoves(w,a,ownOnly)end
    local function reason(a,key,ownOnly)
      local t=B.config(w.library.moves[key])
      if a.statuses.torment and a.lastReleasedMove==key then return 'Choose a different move' end
      if t.revision=='snore' or t.revision=='sleep_talk' then
        if a.sleep<=0 then return 'Must be asleep' end
        if t.revision=='sleep_talk' and #dreamMoves(w,a,ownOnly)==0 then return 'No ready attack to call' end
      elseif t.revision=='belly_drum' and a.hp<=math.ceil(a.maxHP/4) then return 'Not enough HP'
      elseif t.revision=='transform' then
        if a.rosterForm then return 'Already transformed' end
        if not ownOnly then
          local b=S.target(w,a)
          if not present(w,b) or not next(copyable(w,b)) then return 'No fighting form to copy' end
        end
      end
    end
    local unavailable,can=w.moveUnavailable,w.canAttack
    w.moveUnavailable=function(a,key,ownOnly) return reason(a,key,ownOnly) or unavailable and unavailable(a,key,ownOnly) end
    w.canAttack=function(a,key,ownOnly) return not reason(a,key,ownOnly) and (not can or can(a,key,ownOnly)) end
    local release=w.releaseRevision
    w.releaseRevision=function(a,c,r)
      local t=B.config(r)
      local rev=t.revision
      if rev=='amnesia' then
        stats.set(a,rev,8,{stages={spDef=2},label='Amnesia'})
      elseif rev=='bulk_up' then
        stats.set(a,rev,8,{stages={attack=1,defense=1},label='Bulk Up'})
      elseif rev=='belly_drum' or rev=='memento' then
        setHP(a,a.hp-math.ceil(a.maxHP/4))
        if rev=='belly_drum' then stats.set(a,rev,7,{stages={attack=3},label='Belly Drum'}) end
      elseif rev=='perish_song' then mark(w,a)
      elseif rev=='wish' then wishes[a.id]=w.time+2
      elseif rev=='spikes' then
        w.rosterSpikes[#w.rosterSpikes+1]={x=a.x,y=a.y,owner=a,castId=c.id}
      elseif rev=='transform' then
        local b=S.target(w,a)
        if present(w,b) then
          local moves=copyable(w,b)
          if next(moves) then a.pendingForm={species=b.species,moves=moves,shiny=b.shiny,unownForm=b.unownForm} end
        end
      elseif rev=='sleep_talk' then
        local options=dreamMoves(w,a)
        if #options>0 then
          local key=options[math.floor(B.random(w)*#options)+1]
          a.dreamCast={parent=c,key=key}
        end
      end
      return release and release(a,c,r)
    end
    local before,pay=w.beforeActorStep,w.payAction
    w.beforeActorStep=function(a,input,dt)
      if before then before(a,input,dt) end
      local dream=a.dreamCast
      if dream then
        a.dreamCast=nil
        if a.attack==dream.parent then
          a.attack=nil
          a.callingSleepMove=dream.key
          local started=S.attack(w,a,dream.key,a.tacticalControlled and input.aimx or nil,a.tacticalControlled and input.aimy or nil,input)
          a.callingSleepMove=nil
          if not started then a.attack=dream.parent end
        end
      end
    end
    w.payAction=function(a,key)
      if a.callingSleepMove==key then return true end
      return pay(a,key)
    end
    local hit=w.afterHit
    w.afterHit=function(a,b,r,c,amount,shot)
      if hit then hit(a,b,r,c,amount,shot) end
      local rev=B.config(r).revision
      if rev=='ancient_ward' and amount>0 then B.status(a,{status='ancient_ward',status_duration=5},w,a)
      elseif rev=='pain_split' then
        local mean=(a.hp+b.hp)/2
        setHP(a,mean);setHP(b,mean)
      elseif rev=='skill_swap' then
        stats.remove(a,rev);stats.remove(b,rev)
        local atk=stats.rawValue(b,'attack')-stats.rawValue(a,'attack')
        local spa=stats.rawValue(b,'spAtk')-stats.rawValue(a,'spAtk')
        stats.set(a,rev,6,{raw={attack=atk,spAtk=spa},label='Skill Swap'})
        stats.set(b,rev,6,{raw={attack=-atk,spAtk=-spa},label='Skill Swap'})
      elseif rev=='perish_song' then mark(w,b)
      elseif rev=='memento' then stats.set(b,rev,7,{stages={attack=-2,spAtk=-2},label='Memento'})
      elseif r.id:match(':MOVE_SPIDER_WEB$') then s.surfaces:webPatch(b.x,b.y,12) end
    end
    local direct=w.reduceDirectHit
    w.reduceDirectHit=function(a,b,r,c,amount,contact)
      if direct then amount=direct(a,b,r,c,amount,contact) end
      if amount>0 and b.statuses.ancient_ward then
        b.statuses.ancient_ward=nil
        amount=math.max(1,math.floor(amount*.5))
      end
      return amount
    end
    local damage=w.contactDamage
    w.contactDamage=function(a,b,r,c,...)
      local value=damage(a,b,r,c,...)
      if value and w.weather and w.weather.name=='sun' then
        if r.move_type=='FIRE' then value=math.floor(value*1.25+.5)
        elseif r.move_type=='WATER' then value=math.floor(value*.75+.5) end
      end
      return value
    end
    local released=w.onAttackReleased
    w.onAttackReleased=function(a,c,r)
      if released then released(a,c,r) end
      if r.id:match(':MOVE_POWDER_SNOW$') then s.surfaces:freeze(a.x,a.y,22,a)
      elseif B.config(r).revision=='special_overload' then
        -- Snapshot the caster's pre-release stages for the whole burst, including late projectile hits.
        c.overloadStage=stats.stage(a,'spAtk')
        stats.set(a,'special_overload',7,{stages={spAtk=-2},label=r.name})
      end
    end
    local finish=w.finishMelee
    w.finishMelee=function(a,c)
      if finish then finish(a,c) end
      if B.config(w.library.moves[c.key]).revision=='jump_crash' and not c.hadHit then
        a.stamina=math.max(0,a.stamina-(c.key:match('HI_JUMP_KICK$') and 12 or 6))
      end
    end
    local step=w.stepRevisions
    w.stepRevisions=function(dt)
      if step then step(dt) end
      if w.winner then return end
      local weather=w.weather
      if weather and weather.name=='hail' then
        weather.nextChip=weather.nextChip or w.time+1
        if w.time>=weather.nextChip then
          weather.nextChip=weather.nextChip+1
          for _,a in ipairs(w.actors) do
            if present(w,a) and S.castCanHit(a,weather.castId) and a.battler.type1~=Types.ID.ICE and a.battler.type2~=Types.ID.ICE then
              S.periodicDamage(w,a,a,5,'Hail')
            end
          end
        end
      end
      for _,a in ipairs(w.actors) do
        if present(w,a) then
          if wishes[a.id] and w.time>=wishes[a.id] then
            wishes[a.id]=nil;B.heal(a,a.maxHP*.25)
          end
          if a.perishAt and w.time>=a.perishAt then
            a.perishAt=nil;S.periodicDamage(w,a,a,60,'Perish Song')
          end
          if a.pendingForm and not a.attack then
            local form=a.pendingForm
            a.pendingForm=nil
            a.rosterForm={species=a.species,moves=a.moves,shiny=a.shiny,unownForm=a.unownForm}
            S.setSpecies(w,a,form.species)
            a.moves,a.shiny,a.unownForm=form.moves,form.shiny,form.unownForm
          end
          for i=#w.rosterSpikes,1,-1 do
            local p=w.rosterSpikes[i]
            if S.castCanHit(a,p.castId) and S.hostile(p.owner,a) and B.phaseAmount(a)<1 and (a.x-p.x)^2+(a.y-p.y)^2<=(8+a.r)^2 then
              table.remove(w.rosterSpikes,i)
              S.periodicDamage(w,p.owner,a,18,'Spikes')
            end
          end
        end
      end
    end
  end
  return R
end
