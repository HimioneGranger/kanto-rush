local Experience=require("src.core.game3.battle.experience")
local Pokemon=require("src.core.game3.pokemon")
local TextIR=require("src.core.game3.scripting.text_ir")
local function moveTutorial(s,pages)
  if s.game.session.modData.kantoMoveTutorialSeen or s.moveTutorialPending or s.dojo then return end
  local function split(text)return TextIR.splitPages(TextIR.toTextBox(TextIR.fromAscii(text),{maxWidth=208}))end
  local intro="Open SUMMARY, then KNOWN MOVES to assign battle moves."
  local pad,keys=split(intro),split(intro)
  for _,page in ipairs(split("In the field, press the left bumper to open your lead Pokemon's moves."))do pad[#pad+1]=page end
  for _,page in ipairs(split("In the field, press M to open your lead Pokemon's moves."))do keys[#keys+1]=page end
  s.moveTutorialPending=true
  for i=1,math.max(#pad,#keys)do
    pages[#pages+1]={text=pad[math.min(i,#pad)],keyboardText=keys[math.min(i,#keys)],moveTutorial=true,
      moveTutorialEnd=i==math.max(#pad,#keys)}
  end
end

-- Award to the bridge's battle-party copies. Use FireRed's original slot
-- numbers even when the field team skipped an egg or a fainted lead.
return function(s,lib,loadout)
  if s.trainerTower then return {} end
  local participants=s.participants
  if not participants then return {} end
  s.participants=nil

  local party,sentIn,priorMoves,known={},{},{},{}
  local player={mon=s.mon}
  for partyIndex,slot in pairs(s.teamSlots) do
    local mon=s.team[slot]
    party[partyIndex]=mon
    sentIn[partyIndex]=participants[slot]
    if slot==s.slot then player.partyIndex=partyIndex end
    -- Use persistent assignments, not temporary Mimic aliases. Bench Exp.
    -- Share holders may learn a move before ever entering.
    priorMoves[slot]=s.keepLoadouts[slot] or loadout.equipped(s.game.session,mon)
    known[slot]={};for _,key in ipairs(loadout.available(s.game.session,mon))do known[slot][key]=true end
  end
  local battle={session=s.game.session,playerParty=party,player=player,wild=not s.trainerId,kantoField=true}
  local partyShare=(s.game.session.options or {}).kantoExpShare==true
  battle.partyShare=partyShare
  local awards=Experience.awardFoe(battle,{mon=s.foe,participants=sentIn},{partyShare=partyShare})
  local pages={}
  if partyShare then
    local total=0
    for _,award in ipairs(awards)do total=total+award.result.gained end
    if total>0 then pages[1]={text="The party received "..total.." XP!"}end
  end
  for _,award in ipairs(awards) do
    local mon,result=award.mon,award.result
    local slot=s.teamSlots[award.partyIndex]
    local dex=tostring(Pokemon.national(mon.species))
    local name=mon.nickname
    if not name or name=="" then name=lib.bodies[dex].name end
    if not partyShare and award.announce~=false and result.gained>0 then
      pages[#pages+1]={text=name.." gained "..result.gained.." EXP."}
    end
    for _,step in ipairs(result.steps) do
      if step.grewTo then
        pages[#pages+1]={text=name.." grew to Lv. "..step.grewTo.."!",mon=mon,levelStep=step}
        for _,row in ipairs(lib.fieldMoves[dex]) do
          if row.level==step.grewTo and not row.inherited and not known[slot][row.key]then
            known[slot][row.key]=true
            pages[#pages+1]={text=name.." learned "..lib.moves[row.key].name.."!",learnedMove=row.key,mon=mon,slot=slot}
            moveTutorial(s,pages)
          end
        end
      end
    end
    local fighter=s.fighters[slot]
    if result.toLevel>result.fromLevel then
      loadout.save(s.game.session,mon,priorMoves[slot],true)
      local equipped=loadout.equipped(s.game.session,mon)
      s.keepLoadouts[slot]=equipped
      if fighter then
        fighter.moves={}
        for input,key in pairs(equipped)do
          local mimic=fighter.mimic
          fighter.moves[input]=mimic and key==mimic.original and lib.moves[mimic.alias] and mimic.alias or key
          if fighter.cooldowns[key]==nil then fighter.cooldowns[key]=(lib.moves[key].adaptation or lib.moves[key].tuning).cooldown or 0 end
        end
      end
    end
    if fighter and result.toLevel>result.fromLevel then
      fighter.hp,fighter.maxHP=mon.hp,mon.maxHp
    end
    if result.toLevel>result.fromLevel then
      s.leveledSlots=s.leveledSlots or {};s.leveledSlots[slot]=true
    end
  end
  return pages
end
