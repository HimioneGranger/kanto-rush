-- Reward menus own a modal layer; the field battle keeps its actors and clocks.
local Stack=require('src.ui.game3.stack')
local Message=require('src.ui.game3.message')
local Choice=require('src.ui.game3.choice')
local Summary=require('src.ui.game3.summary_menu')
local Pokemon=require('src.core.game3.pokemon')
local Evolution=require('src.core.game3.evolution')
local Audio=require('src.core.game3.audio')
local Scene=require('src.ui.game3.evolution_scene')
local TextIR=require('src.core.game3.scripting.text_ir')
local function box(text)return TextIR.toTextBox(TextIR.fromAscii(text),{maxWidth=208})end
local function canonical(key)return key:match('(MOVE_.+)$')end
return function(lib,loadout,Sim,damage)
 local R={}
 function R.prompt(session,party,slot,key,done,opts)
  opts=opts or {};local mon=party[slot];local s=opts.battle
  if s then
   s.rewardUI=true;s.attack,s.dodge,s.pendingChannel=nil,nil,nil;s.held,s.keys={},{}
   s.game.input:reset()
  end
  local alive=true;local age=0
  local function close()
   if not alive then return end
   alive=false;Message.reset();Choice.reset();Stack.pop('kanto_assign_move')
   if s then s.rewardUI=nil;s.game.input:reset()end
   done()
  end
  local layer={fieldViewOptions=s and s.fieldViewOptions}
  function layer.update(dt)age=age+(dt or 1/60);Message.tick()end
  function layer.handleInput(input)
   if age<.2 then return end
   if input:wasPressed('up')then Choice.move(-1)
   elseif input:wasPressed('down')then Choice.move(1)
   elseif input:wasPressed('a')then Choice.confirm()
   elseif input:wasPressed('b')then Choice.cancel()end
  end
  Stack.push('kanto_assign_move',layer,{isMenu=true,hideBelow=false})
  Message.showStay(box('Do you want to assign '..lib.moves[key].name..' to '..Pokemon.displayMonName(mon)..'?'),{session=session,speed=0})
  Choice.yesNo(function(yes)
   if not alive then return end
   Message.reset()
   if not yes then close();return end
   Summary.openMenu(party,slot,{session=session,fieldParty=true,fieldBattle=s~=nil,
    page=Summary.PAGE_MOVES,onClose=close})
   local page=Summary._movePage
   if page and page.selectMove then page.selectMove(key) end
  end)
 end
 -- Compare canonical names so evolution can change species keys without
 -- announcing the same move twice. Offer each new move before continuing.
 local function watchLearned(session,mon,options,offer)
  local known={}
  for _,key in ipairs(options)do known[canonical(key)]=true end
  return function(done)
   local learned={}
   for _,key in ipairs(loadout.available(session,mon))do
    local name=canonical(key)
    if not known[name]then
     known[name]=true
     learned[#learned+1]=key
    end
   end
   local index=0
   local function advance()
    index=index+1
    if learned[index]then offer(learned[index],advance) else done() end
   end
   advance()
  end
 end
 function R.rareCandyMoves(nextHook,session,party,slot)
  local mon=party[slot]
  if not session or not mon.personality then return nextHook(session,party,slot) end
  local slots,options=loadout.equipped(session,mon)
  loadout.save(session,mon,slots,true)
  local PartyMenu=require('src.ui.game3.party_menu')
  return watchLearned(session,mon,options,function(key,advance)
   PartyMenu.showMessage(box(Pokemon.displayMonName(mon)..' learned '..lib.moves[key].name..'!'),function()
    R.prompt(session,party,slot,key,advance)
   end)
  end)
 end
 function R.attach(s)
  local flow={};s.rewardFlow=flow
  function flow.refresh(slot,evolved)
   local mon=s.team[slot];local fighter=s.fighters[slot]
   local equipped=loadout.equipped(s.game.session,mon)
   s.keepLoadouts[slot]=equipped
   if not fighter then return end
   -- Assignment may open while transformed. Store edits for the real Pokémon.
   if fighter.rosterForm and not evolved then
    fighter.rosterForm.moves=equipped
    return
   end
   if evolved then fighter.rosterForm,fighter.pendingForm=nil,nil end
   local old={}
   for key,time in pairs(fighter.cooldowns)do
    local move=canonical(key);if move then old[move]=math.max(old[move]or 0,time)end
   end
   fighter.moves={};fighter.cooldowns={}
   for input,key in pairs(equipped)do
    local mimic=fighter.mimic
    fighter.moves[input]=not evolved and mimic and key==mimic.original and lib.moves[mimic.alias] and mimic.alias or key
    fighter.cooldowns[key]=old[canonical(key)]or (Sim.config(lib.moves[key]).cooldown or 0)
   end
   if evolved then
    fighter.mimic=nil;fighter.attack=nil;fighter.moving=false
    Sim.setSpecies(s.world,fighter,Pokemon.national(mon.species))
    damage.bind(fighter,mon)
    Sim.move(s.world,fighter,0,0)
    if slot==s.slot then s.playerName=Pokemon.displayMonName(mon)end
   end
  end
  function flow.assign(reward,done)
   R.prompt(s.game.session,s.team,reward.slot,reward.learnedMove,function()
    -- The summary permits changing party members; refresh every edited loadout.
    for slot in ipairs(s.team)do flow.refresh(slot)end
    done()
   end,{battle=s})
  end
  function flow.afterRewards(done,afterBattle)
   local leveled=s.leveledSlots;s.leveledSlots=nil
   local pending=not s.dojo and leveled and Evolution.pending(s.team,leveled,s.game.session)or {}
   local index=0
   local function nextEvolution()
    index=index+1;local entry=pending[index]
    if not entry then
     -- A level or evolution can change Speed while the same fight continues.
     if leveled and not afterBattle then
      for slot in pairs(leveled) do
       local fighter=s.fighters[slot]
       if fighter then damage.refreshWalkSpeed(s,fighter) end
      end
     end
     s.evolving=nil;s.game.input:reset();done();return
    end
    local slot=entry.partyIndex
    local learned=watchLearned(s.game.session,entry.mon,loadout.available(s.game.session,entry.mon),function(key,advance)
     s.rewardUI=true
     local layer={fieldViewOptions=s.fieldViewOptions}
     function layer.update()Message.tick()end
     function layer.handleInput(input)
      if input:wasPressed('a')or input:wasPressed('b')then Message.advance()end
     end
     Stack.push('kanto_evolution_learn',layer,{isMenu=true,hideBelow=false})
     Message.show(box(Pokemon.displayMonName(entry.mon)..' learned '..lib.moves[key].name..'!'),{session=s.game.session,speed=0,done=function()
      Stack.pop('kanto_evolution_learn')
      flow.assign({slot=slot,learnedMove=key},advance)
     end})
    end)
    s.evolving=true;s.attack,s.dodge,s.pendingChannel=nil,nil,nil;s.held,s.keys={},{ }
    s.game.input:reset()
    Scene.start(entry.mon,entry.toSpecies,{session=s.game.session,canStop=true,isBattle=not afterBattle,skipMoveLearning=true,
     savedSong=afterBattle and Audio._mapSong or nil,
     musicBookmark=not afterBattle and Audio.bookmarkBgm() or nil,
     onDone=function(result)
      if result~='evolved'then nextEvolution();return end
      flow.refresh(slot,true)
      learned(nextEvolution)
     end})
   end
   nextEvolution()
  end
  return flow
 end
 return R
end
