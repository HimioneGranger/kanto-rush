local mod = ...
local Stack = require("src.ui.game3.stack")
local Summary = require("src.ui.game3.summary_menu")
local Screens = require("src.ui.game3.screens")
local Help = require("src.ui.game3.help_system")
local Hud = require("src.ui.game3.hud")
local StartMenu = require("src.ui.game3.start_menu")
local Space = require("src.core.game3.scripting.space")
local Player = require("src.core.game3.player")
local Pokemon = require("src.core.game3.pokemon")
local Battle = require("src.core.game3.battle")
local Audio = require("src.core.game3.audio")
local Song = require("src.core.game3.song_ids")
local Catching = require("src.core.game3.battle.catching")
local CatchSeq = require("src.core.game3.battle.catch_seq")
local BattleText = require("src.core.game3.battle.battle_text")
local TextIR = require("src.core.game3.scripting.text_ir")
local Bag = require("src.core.game3.bag")
local Storage = require("src.core.game3.storage")
local Rng = require("src.core.game3.rng")
local Objects = require("src.core.game3.objects")
local Sight = require("src.core.game3.trainer_sight")
local Prize = require("src.core.game3.battle.prize")
local Trainers = require("src.core.game3.scripting.trainers")
local Dex = require("src.core.game3.dex")
local function module(file,...)
  return assert(loadstring(assert(mod:read(file)), "@"..file))(...)
end
local kernel = module("kernel.lua")
local Sim = kernel.sim
local library = module("library.lua")
mod.hooks:wrap("battle.move_category",function(nextHook,id)
  return library.moveCategories[id] or nextHook(id)
end)
for _,file in ipairs(library.parts or {}) do
  for group,rows in pairs(module(file)) do for key,value in pairs(rows) do library[group][key]=value end end
end
for species, profile in pairs(library.rescueScales or {}) do
  kernel["data.species_scales"][tonumber(species)] = profile
end
module("follower.lua")(mod,module("lab_follower.lua"),library)
local nativeMove = module("native_move.lua")
local Loadout = module("loadout.lua")(library,nativeMove)
local EncounterPolicy = module("encounters.lua")
EncounterPolicy.rescueSpecies = library.rescueScales
EncounterPolicy.eachWildPool = module("wild_pools.lua")
local WildShuffle = module("wild_shuffle.lua")
mod.hooks:wrap("catch.base_rate",WildShuffle.baseCatchRate)
function EncounterPolicy.resolvePool(pool, session)
  local plan = session and session.modData and session.modData.kantoWildShuffle
  EncounterPolicy.addHabitats(pool, plan)
  WildShuffle.apply(pool, plan)
end
mod.events:on("save.created", function(event)
  event.save.dex.nationalUnlocked = true
  if event.shuffleWild then
    local seed = love.math.random(1, 1000000000)
    local plan = WildShuffle.roll(event.game, EncounterPolicy, seed)
    event.save.modData.kantoWildShuffle = plan
  end
end)
local storyGame
mod.events:on("game.ready", function(event) storyGame=event.game end)
mod.events:on("save.loading", function(event)
  local save=event.raw
  save.dex=save.dex or {}
  save.dex.nationalUnlocked=true
  local md=save.modData
  if md and md.kantoPendingShuffleSeed then
    md.kantoWildShuffle=WildShuffle.roll(storyGame,EncounterPolicy,md.kantoPendingShuffleSeed)
    md.kantoPendingShuffleSeed=nil
  end
end)
EncounterPolicy.frequency=module("wild_frequency.lua")(mod,EncounterPolicy)
local Leaders = module("leaders.lua")
Leaders.movesets=module("gym_movesets.lua")
Leaders.lateParties=module("late_boss_parties.lua")
Leaders.validate(library)
local TrainerTeams=module("trainer_teams.lua")(Leaders,WildShuffle.statTotal)
mod.events:on("save.created",function(event)
  if event.randomTrainers then
    event.save.modData.kantoTrainerTeams=TrainerTeams.roll(event.game,event.save.modData.kantoStarters,love.math.random(1,1000000000))
  end
end)
mod.hooks:wrap("trainer.battle_party",function(nextHook,session,rows,id,towerKey)
  local native = nextHook(session,rows,id,towerKey)
  return TrainerTeams.party(session.modData.kantoTrainerTeams,native,id,towerKey)
end)
local Conditions = module("conditions.lua")
local SoundBank = module("combat_sound_bank.lua")
local SoundProfiles = module("combat_audio_profiles.lua")
SoundBank.configure(SoundProfiles.clips)
local CombatAudio = module("combat_audio.lua")(SoundBank,module("combat_sound_pool.lua"),kernel,SoundProfiles,module("combat_audio_auto.lua"))
local Items = module("items.lua")(kernel.behaviors,Conditions)
local Cinematic = module("cinematic.lua")
local Impact = module("impact.lua")
local HudStyle = module("hud_style.lua")
local CombatMeters = module("combat_meters.lua",HudStyle)
local PortraitHUD = module("portrait_hud.lua")(module("status_hud.lua"),HudStyle)
local HudVisibility = module("hud_visibility.lua")
local Transfer = module("transfer.lua")
local ShinyAppearance = module("shiny_appearance.lua")(mod)
local Misty = {}
Misty.Safari=module("safari_field.lua")
Misty.Safari.pilot=module("safari_pilot.lua")
Misty.FireFlyingPassives = module("fire_flying_passives.lua")
Misty.GrassPoisonPassives = module("grass_poison_passives.lua")
Misty.GroundRockPassives = module("ground_rock_passives.lua")
Misty.SteelPassives = module("steel_passives.lua")
Misty.DragonDarkPassives = module("dragon_dark_passives.lua")
Misty.BugGhostPassives = module("bug_ghost_passives.lua")
Misty.IcePsychicPassives = module("ice_psychic_passives.lua")
Misty.Passives = module("type_passives.lua")
module("ability_capsule.lua")(mod,Misty.Passives)
mod.hooks:wrap("pokemon.custom_passive",function(nextHook,mon)
  return Misty.Passives.resolve(mon) or nextHook(mon)
end)
Misty.Highlight=module("tutorial_highlight.lua")
Misty.TowerGhost=module("tower_ghost.lua")
Misty.Capture=module("capture.lua")(SoundBank)
Misty.Stats = module("misty_stats.lua")(kernel,module("misty_palettes.lua"))
Misty.Held = module("held_items.lua")
Misty.Held.evolutions(mod)
local FieldDamage = module("damage.lua",nativeMove,Misty.Stats,kernel.behaviors,Misty.Held)
local Balance = module("balance.lua")
Misty.Rewards=module("reward_flow.lua")(library,Loadout,Sim,FieldDamage)
mod.hooks:wrap("party.rare_candy_moves",Misty.Rewards.rareCandyMoves)
module("party_share.lua")(mod)
module("field_dialogue.lua")(mod)
module("starter_balls.lua")(mod,Loadout)
mod.hooks:wrap("intro.start_at_oak",function() return true end)
mod.hooks:wrap("battle.obedience_required",function() return false end)
module("second_fossil.lua")(mod)
module("roaming_beasts.lua")(mod)
module("mystic_ticket.lua")(mod)
module("celebi.lua")(mod)
-- Keep the native trade route; these four Kanto evolutions can also happen
-- through ordinary level-up (including Rare Candy). The engine checks Everstone.
do
  local targets={[64]=65,[67]=68,[75]=76,[93]=94}
  mod.hooks:wrap("evolution.check",function(nextHook,game,mon,row,trigger)
    if trigger.kind=="levelup" and row.methodId==5 and targets[Pokemon.speciesOf(mon)]==row.speciesId
        and (tonumber(mon.level) or 0)>=40 then return true end
    return nextHook()
  end)
end
local RockTerrain = module("rock_terrain.lua",nativeMove)
local Stamina = module("stamina.lua")
local Channel = module("channel.lua")(kernel,Stamina)
local Revision = module("move_revision.lua")(kernel,Stamina,Channel)
local EarlyMoves = module("early_moves.lua")(kernel,Channel)
local SetupMoves = module("setup_moves.lua")(kernel)
local TacticsMoves = module("tactics_moves.lua")(kernel,EarlyMoves,SetupMoves)
local ZoneMoves = module("zone_moves.lua")(kernel)
local TrickMoves = module("trick_moves.lua")(kernel)
local MoonMoves = module("moon_moves.lua")(kernel,Stamina)
local FinisherMoves = module("finisher_moves.lua")(kernel)
local ComplexMoves = module("complex_moves.lua")(kernel,FinisherMoves,Loadout,nativeMove)
Misty.Status = module("status_timing.lua")(kernel)
Misty.Flow = module("battle_flow.lua")(kernel)
Misty.Finale = module("surge_finale.lua")(kernel,Misty.Flow,Impact)
Misty.Exit = module("battle_exit.lua")(Misty.Flow)
Misty.Lifecycle = module("battle_flow_lifecycle.lua")(Misty.Flow)
Misty.Scope = module("scope_moves.lua")(kernel)
Misty.Celadon = module("celadon_moves.lua")(kernel,Loadout,Misty.Status.damaging)
Misty.Erika = module("erika_moves.lua")(kernel)
Misty.Momentum = module("momentum_moves.lua")(kernel)
Misty.Vermilion = module("vermilion_moves.lua")(kernel)
Misty.Shots = module("shot_moves.lua")(kernel)
local GroundTerrain = module("ground_terrain.lua")(require("src.core.game3.collision"),require("src.core.game3.mb"))
Misty.Ground = module("ground_zones.lua")(kernel,Channel,GroundTerrain)
local Vines = module("vines.lua")(kernel)
local Electric = module("electric.lua")(kernel)
Electric.Moves = module("electric_moves.lua",kernel,Electric.stroke,library.moves)
local Emitters = module("emitters.lua")
local BattleClock = module("battle_clock.lua")
local awardExperience = module("experience.lua")
local Zoom = require("src.render.Zoom")
local Renderer = require("src.render.Renderer")
local VideoMode = require("src.core.VideoMode")
local buildGym = module("pewter.lua")
mod.commands:register("kanto_field:koga_intro_shown",function(ctx)
  ctx.runner.ctx.trainerIntroShown=true
end)
mod.events:on("game.ready",function(ev)
  local game=ev.game
  game.quickFieldMoves = {
    cut_tree = "Cut", cut_grass = "Cut", dotted_hole = "Cut", surf = "Surf", strength = "Strength",
    rock_smash = "Rock Smash", waterfall = "Waterfall",
  }
  game.clipFieldToMap="connected"
  game.newMonShinyDenominator=500
  local options=require("src.core.game3.options").block(game.options)
  if not options.kantoFastTextInitialized then
    -- Migrate the native default once; retain an explicit Slow preference.
    if options.textSpeed==1 then options.textSpeed=2 end
    options.text_speed=options.textSpeed
    options.kantoFastTextInitialized=true
    if game.boot then require("src.ui.game3.boot").setTextSpeed(game.boot,options.textSpeed)end
    game:writeOptions()
  end
  Loadout.session=game.session
  SoundBank.prewarm()
  Misty.Capture.prewarm()
  buildGym(game)
  -- Reviewed maps ship with the mod. A preview replaces only its own map's
  -- default, so its baseline stays the immutable native/expanded layout.
  local mapPatchText=mod:read("map-edit.json")
  local defaultText=mod:read("map-defaults.json")
  local Story=module("map_story.lua")
  if mapPatchText or defaultText then
    local Patch=module("map_patch.lua")
    local cache=require("src.core.game3.dataset").cache()
    local source=module("map_source.lua")(Patch,function(rel)return cache:read("data/generated/gba/"..rel)end,
      buildGym,mod:read("pewter.lua"))
    local preview=mapPatchText and Patch.decode(mapPatchText)
    local patches={}
    for _,patch in ipairs(defaultText and Patch.decode(defaultText)or {})do
      if not preview or preview.map_id~=patch.map_id then patches[#patches+1]=patch end
    end
    if preview then patches[#patches+1]=preview end
    game.kantoMapPatches={}
    for _,patch in ipairs(patches)do
      local _,context,baseline=source.load(patch.map_id)
      if patch.storyEdits then module("story_maps.lua").expand(patch,baseline,context) end
      local applied=Patch.apply(assert(game.data.maps[patch.map_id]),baseline,patch,context,Space.ensureBundle(nil),game.data.maps)
      local report={patch=patch,baseline=baseline,applied=applied,hash=Patch.hash(patch)}
      game.kantoMapPatches[patch.map_id]=report;game.kantoMapPatch=report
      print("Map editor: applied "..#patch.changes.." terrain edits to "..patch.map_id)
    end
    local borderCopies=source.alignBorderCopies(game.data.maps,Space.ensureBundle(nil),game.kantoMapPatches)
    for id,report in pairs(game.kantoMapPatches)do
      report.story=Story.apply(id,game.data.maps[id],Space.ensureBundle(nil),report.patch)
      report.borderCopies=borderCopies[id]
    end
  end
  local mapData = game.data.maps
  game.fieldBackdrop = module("regional_terrain.lua").new(
    module("map_patch.lua").decode(assert(mod:read("kanto-backdrop.json"))), mapData,
    function(id, def) require("src.core.game3.map").ensureMidLayout(game, id, def) end, module("shore_tiles.lua"))
  game.startFieldFlight,game.canStartFieldFlight = module("field_flight.lua")(game, mod.assets, module("flight_minimap.lua"), Impact.drawPopup,
    module("flight_access.lua")(game,mod,module("flight_trainers.lua")))
  -- Install the custom sign after the editor has validated and moved native events.
  module("porygon_terminal.lua")(game.data.maps.FR_POWER_PLANT,Space.ensureBundle(nil))
  local gymLoad=Story.installKogaMaze(game.data.maps.FR_FUCHSIA_CITY_GYM,Space.ensureBundle(nil))
  local fuchsia=game.kantoMapPatches and game.kantoMapPatches.FR_FUCHSIA_CITY_GYM
  if fuchsia then fuchsia.story.onLoad=gymLoad end
  if not game.options.kantoViewportInitialized then
    if Zoom.offset==0 then
      game.options.zoom=Zoom.clampOffset(-1,Renderer:fitScale())
      Zoom.applyOptions(game.options)
    end
    game.options.kantoViewportInitialized=true
    game:writeOptions()
  end
end)
mod.events:on("pokemon.evolved",function(ev)
  Loadout.evolved(Loadout.session,ev.mon,ev.fromSpeciesId)
end)
local ground = module("ground.lua")
Misty.BattleRegion = module("battle_region.lua")
local Water = module("water.lua")
-- Stored on Misty: openEncounter is at LuaJIT's 60-upvalue limit.
Misty.Flames = module("flames.lua",module("flame_sources.lua",kernel,Emitters))
Water.Moves = module("water_moves.lua",kernel,Emitters)
Misty.Vfx = module("vfx_feedback.lua")(kernel,library,module("vfx.lua"),ground,Misty.Flames,Water.Moves,Electric.Moves)
Misty.Roster = module("roster_moves.lua")(kernel,Misty.Stats)
Misty.Surfaces = module("surfaces.lua")(kernel,ground,GroundTerrain)
Misty.Clashes = module("clashes.lua")(kernel,nativeMove,Misty.Surfaces)
Water.Ledges = module("ledges.lua")
local tacticalModel=module("ai_model.lua")(kernel,ground,Loadout.cost,module("ai_effects.lua"),module("ai_actions.lua"),module("ai_fields.lua"),module("ai_control.lua"),module("ai_zones.lua"),module("ai_copying.lua"),module("ai_survival.lua"),module("ai_conditions.lua"),module("ai_strikes.lua"),module("ai_mobility.lua"),module("ai_areas.lua"),module("ai_reactive.lua"),module("ai_team.lua"),module("ai_groups.lua"),module("ai_passives.lua"))
Misty.AITrial=module("ai_trial.lua")(not not library.dojo,library.tacticalFieldTrial==true,library.tacticalAI==true)
local tacticalAI=module("tactical_ai.lua")(kernel,tacticalModel,Stamina.dodgeCost,module("ai_behavior.lua"),Misty.AITrial,module("ai_prediction.lua"))
local itemPolicy=module("ai_items.lua")(kernel,tacticalModel)
local ItemRuntime=module("ai_items_runtime.lua")(kernel,Items,itemPolicy,Misty.AITrial)
local wild = module("wild_ai.lua")(Sim,ground,Loadout.cost,kernel.behaviors,Stamina.dodgeCost,tacticalAI)
local AimIndicator = module("aim_indicator.lua")
local AttackIndicator = module("attack_indicator.lua")(kernel,Vines,RockTerrain,ZoneMoves,FinisherMoves,Misty.Ground)
local SpriteFitting = module("sprite_fitting.lua")(kernel)
Misty.attachFeed=module("combat_feed.lua")
local CombatControls=module("combat_controls.lua")(kernel,Loadout,Items,HudStyle)
local view = module("view.lua")(mod,library,kernel,ground,Items,Cinematic,Impact,Transfer,AimIndicator,Vines,Electric,Emitters,AttackIndicator,SpriteFitting,SetupMoves,ZoneMoves,TrickMoves,FinisherMoves,CombatControls,ComplexMoves,Misty.Stats,Misty.Status,Misty.Flow,Misty.Shots,Misty.Ground,Water,Misty.Highlight,Misty.Vermilion,Misty.Finale,module("confusion_view.lua"),Misty.TowerGhost,module("safari_view.lua"),Misty.Safari.pilot,Misty.Flames)
module("old_man.lua")(mod,library,kernel,SoundBank,CombatAudio,Misty.Capture,Misty.Highlight)
module("sleeping_snorlax.lua")(mod,view.fieldBody)
module("pokedex_fieldwork.lua")(mod,EncounterPolicy,module("pokedex_habitats.lua"))
module("oak_fieldwork.lua")(mod)
module("encounter_sprites.lua")(mod,EncounterPolicy,view.fieldBody)
local active
do
  local habitat=module("safari_habitat.lua")
  local wildlife=module("safari_wildlife.lua")(habitat,library,kernel.combat_shapes,Water)
  local fieldView=module("safari_overworld_view.lua")(library,view.fieldBody,module("safari_view.lua").props,CombatControls,Water)
  Misty.Wildlife=module("safari_overworld.lua")(mod,habitat,wildlife,fieldView,EncounterPolicy,Misty.Capture)
end
Misty.Log=module("play_log.lua")(mod,function() return active end)
local layerId="kanto_field_battle"
local lossHold,lossFade,blackHold=1.15,1.1,.15

local function close(s)
  if active~=s then return end
  Misty.Log.event("combat.close",{map=s.game.session.map,outcome=s.outcome or s.world.winner})
  Misty.Capture.cancel(s)
  if s.audio then s.audio:close()end
  if s.hud then s.hud:close()end
  active=nil
  s.transfer=nil
  RockTerrain.clear(s.world)
  SetupMoves.clearBattle(s.world)
  ZoneMoves.clear(s.world)
  TrickMoves.clear(s.world)
  Misty.Stats.clear(s)
  Misty.Momentum.clear(s)
  ComplexMoves.clear(s)
  Misty.Status.clear(s)
  Misty.Flow.clear(s)
  s.tSimultaneous=nil
  Misty.Shots.clear(s)
  Misty.Ground.clear(s)
  FinisherMoves.clear(s.world)
  Cinematic.closeStats(s)
  Stack.pop(layerId)
  if s.ground.follower then s.ground.follower.hidden=s.followerHidden end
  if s.game.input then
    s.game.input:reset()
    -- Combat consumed axis events while native input was suspended. Rebuild
    -- only physical movement holds; confirmations/attacks need fresh presses.
    s.game.input:reconcile(true)
  end
end
Stack.onClear(function()
  local s=active
  if s then
    close(s)
    s.cancel()
  end
end)
mod.hooks:wrap("save.write",function(nextHook,game)
  if active or game and game.session and game.session.combatLab then return false end
  return nextHook()
end)
-- Scale each recipient's final award after native splits and held-item/trade
-- bonuses, before level-up/stat calculation.
mod.hooks:wrap("exp.gain",function(nextHook,ctx)
  local amount=nextHook(ctx)
  local scaled=Balance.experience(amount)
  if ctx.luckyEgg and ctx.battle and ctx.battle.kantoField and ctx.battle.partyShare then
    return math.floor(scaled*1.5)
  end
  return scaled
end)

local function control(s)
  local keys=s.keys
  local mx=s.lx+(keys.d and 1 or 0)-(keys.a and 1 or 0)+(keys.right and 1 or 0)-(keys.left and 1 or 0)
  local my=s.ly+(keys.s and 1 or 0)-(keys.w and 1 or 0)+(keys.down and 1 or 0)-(keys.up and 1 or 0)
  local mag=math.sqrt(mx*mx+my*my)
  if mag<.18 then mx,my,mag=0,0,0 end
  local ax=s.rx+(keys.l and 1 or 0)-(keys.j and 1 or 0)
  local ay=s.ry+(keys.k and 1 or 0)-(keys.i and 1 or 0)
  if ax*ax+ay*ay>.18^2 then
    s.ax,s.ay=Sim.normalize(ax,ay)
  elseif mag>0 then
    s.ax,s.ay=Sim.normalize(mx,my)
  end
  local a=s.world.actors[1]
  a.manualAim=ax*ax+ay*ay>.18^2
  a.speed=s.walkSpeed*math.min(1,mag)
  -- Retry a new held-channel request through cooldown/recovery. Consume it
  -- on acceptance so an exhausted or interrupted stream never auto-restarts.
  if s.pendingChannel then
    if Channel.held(s,a,s.pendingChannel) then s.attack=s.attack or s.pendingChannel
    else s.pendingChannel=nil end
  end
  local input={mx=mx,my=my,aimx=a.x+a.emitterX+s.ax*100,aimy=a.y+a.emitterY+s.ay*100,
    attack=s.attack,dodge=s.dodge}
  if s.safari and s.safari.pilot then input.cursorX,input.cursorY=ax,ay end
  s.attack,s.dodge=nil,nil
  return input
end

local function resetCooldowns(actor)
  actor.cooldowns={}
  for _,key in pairs(actor.moves)do actor.cooldowns[key]=Sim.config(library.moves[key]).cooldown or 0 end
end

local unownKey=module("unown_key.lua")
local function enemyMoves(s,mon)
  if s.dojoRosterMoves and s.dojoRosterMoves[mon] then return s.dojoRosterMoves[mon] end
  if not mon.kantoTrainerKit and not mon.kantoOriginalStarter then
    local moves=Leaders.moves(library,s.trainerId,Pokemon.national(mon.species),mon.fieldTrainerSlot or s.enemySlot)
    if moves then return moves end
  end
  return Loadout.enemy(mon,s.trainerId,s.trainerTower)
end

local function bind(s,actor,mon)
  Misty.Celadon.leave(actor)
  local dex=Pokemon.national(mon.species)
  Sim.setSpecies(s.world,actor,dex)
  actor.unownForm=dex==201 and unownKey(mon.personality) or nil
  actor.moves=s.unionSeat and mon.unionMoves or actor.id~=1 and enemyMoves(s,mon) or s.dojoRosterMoves and s.dojoRosterMoves[mon]
    or Loadout.equipped(s.game.session,mon)
  actor.stamina=100
  Misty.Log.event("combat.bind",{actor=actor.id,species=dex,level=mon.level})
  resetCooldowns(actor)
  Misty.Vermilion.enter(s.world,actor)
  if actor.id==1 then
    if not s.fieldBadges then
      local flags=require("src.core.game3.scripting.flags")
      -- Badge scripts update the live flag store before its next save snapshot.
      local store=Space.active and Space.store or s.game.session
      local badges={}
      for _,n in ipairs({1,3,5,7}) do badges[n]=flags.hasBadge(store,n) end
      s.fieldBadges={badges=badges}
    end
    actor.fieldBadges=s.fieldBadges
  end
  FieldDamage.bind(actor,mon)
  FieldDamage.refreshWalkSpeed(s,actor)
  Conditions.bind(actor,mon)
  actor.onMoveStaminaSpent=function(a,amount)
    if s.world.moveStaminaSpent then s.world.moveStaminaSpent(a,amount) end
  end
  actor.hasWallShelter=function(a) return s.world.wallShelter and s.world.wallShelter(a) end
  actor.onFieldStatChange=function(target)
    if s.world.checkHeldItems then s.world.checkHeldItems(target) end
  end
  actor.onHealthChange=function(target,amount,attack)
    Misty.Log.event("combat.hp",{actor=target.id,species=target.species,delta=amount,hp=target.hp})
    Impact.healthChange(s,target,amount,attack)
    if amount<0 and target.hp<=0 and s.world.onLethalDamage then s.world.onLethalDamage(target) end
  end
  if s.aiItems then s.aiItems.bind(actor)end
  return library.bodies[tostring(dex)].name
end

local function notice(s,msg)
  Misty.Log.event("combat.notice",{text=msg})
  s.notice,s.noticeUntil=msg,s.age+1.5
end

local function nextMember(s,from,delta)
  for step=1,#s.team do
    local slot=(from-1+step*delta)%#s.team+1
    if slot~=s.slot and s.team[slot].hp>0 then return slot end
  end
end

-- Temporary terrain can seal every available footprint after a knockout.
-- The native bridge accepts "run" only for wild battles. Cancel a trainer
-- script without awarding a victory or leaving the field controls locked.
local function noLanding(s)
  s.introPrompt,s.cut=nil,nil
  s.outcome,s.resultText=s.trainerId and "cancel" or "run","No room to send out a Pokémon!"
end

local function activate(s,slot,remoteFaint)
  local w=s.world
  local old=w.actors[1]
  local lastX,lastY=old.x,old.y
  old.choiceMove,old.heldClawCharges=nil,nil
  Misty.Roster.leave(w,old)
  Misty.Stats.leave(old)
  Misty.Flow.leave(s,old)
  Misty.Ground.leave(s.world,old)
  ComplexMoves.leave(old)
  Misty.Status.leave(w,old)
  Misty.Shots.leave(w,old)
  s.mon.hp=old.hp
  old.lockTarget,old.suspendedLock,old.phaseLock=nil,nil,nil
  old.insightTarget,old.insightBattler,old.insightTime=nil,nil,nil
  old.statuses.exposed=nil
  old.statuses.defense_up=nil
  old.statuses.haste=nil
  for _,key in ipairs({"dire_hit","sure_shot","mist"}) do
    if old.statuses[key] and old.statuses[key].fromBag then old.statuses[key]=nil end
  end
  if not old.nativeCondition or old.nativeCondition.kind~='numb' then old.statuses.numb=nil end
  old.statuses.regenerate=nil
  old.statuses.seed=nil
  old.statuses.root=nil
  old.statuses.withdraw=nil
  old.statuses.growth=nil
  old.statuses.focus=nil
  old.statuses.rage=nil
  old.statuses.light_screen=nil
  old.statuses.nightmare=nil
  old.statuses.barrier=nil
  old.substitute=nil
  old.statuses.mud_blind=nil
  Misty.Celadon.leave(old)
  Misty.Erika.leave(old)
  old.statuses.scented=nil
  old.statuses.skull_guard=nil
  old.statuses.disabled=nil;old.statuses.encore=nil;old.statuses.special_exposed=nil;old.statuses.charged=nil
  old.lastReleasedMove=nil;old.splashHop=nil;old.encorePulseDiscount=nil
  old.statuses.decoy=nil;old.statuses.swagger=nil;old.decoyHistory=nil;old.chargingHydro=nil
  old.weaken=0;old.weakenStages=nil
  old.slashReadyUntil=nil
  old.statuses.mud_guard=nil
  SetupMoves.clearBind(w,old)
  local a=s.fighters[slot]
  s.slot,s.mon=slot,s.team[slot]
  s.participants=s.participants or {};s.participants[slot]=true
  if s.groupParticipants then
    for id=2,#w.actors do local foe=w.actors[id]
      if foe.hp>0 and not foe.withdrawn then s.groupParticipants[id][slot]=true end
    end
  end
  if not a then
    a=Sim.new(library).actors[1]
    bind(s,a,s.mon)
    a.moves=s.keepLoadouts[slot] or a.moves
    s.fighters[slot]=a
  end
  w.actors[1]=a
  s.walkSpeed=a.walkSpeed
  if Misty.Held.item(a)==Misty.Held.ids.AMULET_COIN then s.amuletCoin=true end
  if s.amuletCoin and s.prize and s.prizePage then
    s.pages[s.prizePage]="You won $"..math.min(2*s.prize,Prize.MAX_MONEY-s.game.session.money).."!"
  end
  local target=Misty.Groups.selected(s)
  a.team=1;a.selectedTarget=target.id
  local placed
  if remoteFaint then
    a.x,a.y=lastX,lastY
    placed=ground.placeReplacement(s.ground,w,a,target,Sim,nil,target)
  else placed=ground.placeSendOut(s.ground,w,a,s.ground.trainer,target,Sim) end
  if not placed then return noLanding(s) end
  a.facing=Sim.facing(target.x-a.x,target.y-a.y)
  resetCooldowns(a)
  Misty.Vermilion.enter(w,a)
  a.withdrawn=nil
  local guardTime=(s.guardSpecUntil or 0)-w.time
  if guardTime>0 then a.statuses.mist={fromBag=true,remaining=guardTime,duration=10} end
  Misty.Groups.lockOnSendOut(s)
  s.playerName=library.bodies[tostring(a.species)].name
  s.selectedSlot=nextMember(s,slot,1)
  s.attack,s.dodge,s.pendingChannel=nil,nil,nil
  s.swapRemaining=3
  return true
end

local function switchPokemon(s,slot,arrived)
  Transfer.start(s,s.world.actors[1],s.ground.trainer,"recall",function()
    if not activate(s,slot) then return end
    if arrived then arrived(s.world.actors[1]) end
    Transfer.start(s,s.world.actors[1],s.ground.trainer,"send")
    notice(s,"Go, "..s.playerName.."!")
  end)
end

local function sendOut(s,slot)
  local w=s.world
  -- A knockout ends the exchange. Voluntary switches preserve live projectiles
  -- and decisions, holding them still during the transfer.
  w.winner=nil
  w.projectiles,w.effects,w.trails,w.beams,w.bursts={},{},{},{},{}
  w.groundMarks={}
  if slot then
    if not activate(s,slot,Misty.Flow.outOfTrainerRange(s,w.actors[1])) then return end
    s.introText="Go, "..s.playerName.."!"
    s.introPrompt=true
  else
    -- Retain the outgoing battler's final health before replacing its actor;
    -- the portrait's party strip reads these inactive roster entries.
    Misty.Celadon.leave(w.actors[2])
    Misty.Erika.leave(w.actors[2])
    Misty.Roster.leave(w,w.actors[2])
    Misty.Stats.leave(w.actors[2])
    Misty.Flow.leave(s,w.actors[2])
    Misty.Ground.leave(w,w.actors[2])
    s.foe.hp=w.actors[2].hp
    repeat s.enemySlot=s.enemySlot+1 until not s.opponents[s.enemySlot]or s.opponents[s.enemySlot].hp>0
    s.participants={[s.slot]=true}
    s.foe=s.opponents[s.enemySlot]
    local b=Sim.new(library).actors[2]
    local trainer=s.dojoReserveAnchor or s.ground.rival
    Misty.Status.leave(w,w.actors[2])
    Misty.Shots.leave(w,w.actors[2])
    w.actors[2]=b
    s.enemyName=bind(s,b,s.foe)
    if not ground.placeSendOut(s.ground,w,b,trainer,w.actors[1],Sim) then return noLanding(s) end
    b.facing=Sim.facing(w.actors[1].x-b.x,w.actors[1].y-b.y)
    Dex.registerEncounter(s.game.session.dex,s.foe.species,s.game.session)
    s.enemyLevel=s.foe.level
    s.introText=s.trainerName.." sent out "..s.enemyName.."!"
  end
  local a,b=w.actors[1],w.actors[2]
  if not slot then Misty.Groups.lockOnSendOut(s) end
  b.speed=b.walkSpeed
  if not s.group then s.brain=wild.new(b,w.time,nil,s.leaderTuning)end
  s.intro,s.endAge,s.accumulator=0,0,0
  s.lossRead,s.lossRecalled=nil,nil
  s.attack,s.dodge,s.pendingChannel=nil,nil,nil
  Transfer.start(s,slot and a or b,slot and s.ground.trainer or s.dojoReserveAnchor or s.ground.rival,"send")
end

local function chooseReplacement(s)
  s.mon.hp=s.world.actors[1].hp
  s.choosingReplacement=true
  s.attack,s.dodge,s.pendingChannel=nil,nil,nil
  s.keys,s.held={},{};s.lx,s.ly,s.rx,s.ry=0,0,0,0
  s.game.input:reset()
  local order,activeSlot={},1
  for i,mon in ipairs(s.partyRoster)do order[i]=i;if mon==s.mon then activeSlot=i end end
  Screens.get("party",s.game.session).show(s.partyRoster,s.game.session.move_overlay,{
    session=s.game.session,battle=true,mode="battle_faint",fieldMoves="view",activeSlot=activeSlot,battleOrder=order,
    validate=function(partySlot)
      local slot=s.teamSlots[partySlot]
      if not slot or s.team[slot].hp<=0 then return "That Pokemon can't battle!" end
    end,
    onSelect=function(partySlot)
      local slot=s.teamSlots[partySlot]
      if not slot or s.team[slot].hp<=0 then return end
      s.choosingReplacement=nil
      s.game.input:reset()
      if s.battleFlowLifecycle then s.battleFlowLifecycle.selected()end
      sendOut(s,slot)
    end,
  })
end

local function recover(s,dt)
  s.swapRemaining=math.max(0,s.swapRemaining-dt)
  for i=2,#s.world.actors do local foe=s.world.actors[i]
    if foe.hp>0 then Stamina.recover(foe,dt,14*(s.leaderTuning and s.leaderTuning.stamina or 1)*(foe.statuses.numb and .5 or 1))end
  end
  for slot,a in pairs(s.fighters) do
    if a.hp>0 then
      local benched=slot~=s.slot
      Stamina.recover(a,dt,(benched and 8 or 14)*(a.statuses.numb and .5 or 1))
      if benched then
        for key,t in pairs(a.cooldowns) do a.cooldowns[key]=math.max(0,t-dt) end
        a.dodgeCooldown=math.max(0,a.dodgeCooldown-dt)
      end
    end
  end
end

local function finish(s,result)
  if s.evolving then return end
  if (result=='catch' or result=='run' or result=='cancel' or result=='no_safari_balls' or s.captureCompleted) and not s.returnedToField then
    if not s.returnPan then Misty.Exit.returnToField(s,function()finish(s,result)end)end
    return
  end
  s.mon.hp=s.world.actors[1].hp
  if s.roamer then
    local enemy=s.world.actors[2]
    s.foe.hp=enemy.hp
    s.foe.status=Conditions.fieldStatus(enemy)
    s.foe.sleep=s.foe.status=="SLP" and math.max(1,math.ceil(enemy.sleep)) or 0
  end
  for _,actor in pairs(s.fighters)do Conditions.sync(actor)end
  local red,rival=s.ground.trainer,s.ground.rival
  if result=="win" and rival then
    local dx,dy=rival.startX-red.startX,rival.startY-red.startY
    Player.scriptFace(ground.facing(dx,dy,Player.facing))
    Objects.scriptFace(rival.npc,ground.facing(-dx,-dy,rival.npc.facing))
  end
  local function commit()
    Misty.Log.event("combat.result",{result=result})
    close(s)
    if result=="cancel" then s.cancel();return end
    if s.complete(result,s.roamer and s.foe or nil) then
      if s.amuletCoin and s.prize and result=="win" and not s.dojo and not s.practice then
        Prize.apply(s.game.session,s.prize) -- The bridge already awarded the base prize.
      end
      Misty.Vermilion.settle(s,result)
      for slot,moves in pairs(s.keepLoadouts) do Loadout.save(s.game.session,s.team[slot],moves) end
    end
  end
  if result=='win' and s.leveledSlots then s.rewardFlow.afterRewards(commit,true)
  else commit()end
end

local function dialoguePages(speech)
  local ir=type(speech)=="table" and speech or TextIR.fromAscii(speech or "")
  return TextIR.splitPages(TextIR.toTextBox(ir,{maxWidth=208}))
end
Misty.Tutorial=module("rival_tutorial.lua")(library,dialoguePages)

local function throwBall(s,ballId,contactChance,confirmed)
  if s.trainerId then notice(s,"You can only catch wild Pokemon.");return end
  if s.towerGhost then notice(s,"This spirit cannot be caught.");return end
  local b=Misty.Groups.selected(s)
  if not b or b.hp<=0 or b.withdrawn then notice(s,"Choose a living opponent.");return end
  local session=s.game.session
  if #session.party>=6 and not Storage.findOpenSlot(Storage.ensure(session)) then
    notice(s,"The party and PC are full.")
    return
  end
  if s.safari then
    if not contactChance then
      if not Misty.Safari.spendBall(s) then Misty.Safari.react(s);return end
      if s.safari.pilot then return true end -- The aimed throw resolves on landing.
      s.safari.ready=s.age+Misty.Safari.throwCooldown
    end
  elseif ballId==Items.masterBall and not confirmed then
    Misty.Capture.confirmMasterBall(s,function()throwBall(s,ballId,nil,true)end)
    return
  else
    if not Bag.remove(session.bag,ballId,1) then
      Items.select(s,0);notice(s,"That ball is no longer in the Bag.");return
    end
    Items.remember(s,ballId)
  end
  Items.select(s,0)
  s.itemReady=s.world.time+Items.cooldown
  s.notice=nil
  s.foe.hp=b.hp
  local status=Conditions.fieldStatus(b)
  local target={species=s.foe.species,mon=s.foe,status=status,type1=b.battler.type1,type2=b.battler.type2}
  local st={wild=true,singleWild=s.singleWild,session=session,safari=s.safari~=nil,safariState=s.safari,terrain=ground.inWater(s.ground,b.x,b.y) and "water" or "land",
    turn=1+math.floor(s.world.time/5)}
  local caught,shakes
  if contactChance then
    caught,shakes=Misty.Safari.pilot.roll(contactChance,Rng.Random)
  else
    caught,shakes=Catching.tryCatch(ballId,target,st,session,Rng.Random)
  end
  Misty.Log.event("combat.ball",{item=ballId,species=s.foe.species,caught=caught,shakes=shakes,safariChance=contactChance})
  local id=CatchSeq.resultTextId(st,caught,shakes)
  s.pages=dialoguePages(BattleText.get(id,{opponentMon1=s.enemyName}))
  Misty.Capture.begin(s,caught,shakes,target,ballId,contactChance~=nil)
  s.ball.actor=b
  s.attack,s.dodge,s.pendingChannel=nil,nil,nil
end

local function update(s,dt)
  if s.lab and active~=s then return end
  if s.returnPan then Misty.Exit.stepReturn(s,dt);return end
  if s.evolving or s.rewardUI or s.choosingReplacement or s.itemPartyOpen or s.catchingUI then return end
  if s.cut or s.transfer or s.ball or s.world.winner then Misty.Exit.cancelRun(s)end
  Impact.updateClock(s)
  dt=s.clock:step(dt)
  if dt==0 then return end
  if s.ground.region then s.ground.region:approach(s.ground,s.world) end
  s.age=s.age+dt
  ShinyAppearance.update(s,dt)
  if s.hitLag>0 then
    dt=Impact.consume(s,dt)
    if dt==0 then return end
  end
  Misty.Vfx.update(s,dt)
  -- Clock-scaled, post-hitlag cosmetic time also runs while waiting on KO UI.
  Misty.Flow.advanceBlastVisuals(s,dt)
  if s.transfer then
    if not s.cut and s.intro==0 then Cinematic.follow(s,dt)end
    Transfer.update(s,dt)
    return
  end
  if s.lossSpeech then return end
  Impact.updateNumbers(s,dt)
  if s.dojo and (s.world.winner or s.lab and s.world.actors[1].hp<=0) then
    s.audio:sync()
    s.endAge=s.endAge+dt
    local hold=.8
    for _,actor in ipairs(s.world.actors) do
      if actor.hp<=0 and not actor.withdrawn then
        actor.age=s.endAge
        hold=math.max(hold,view.faintDuration(actor))
      end
    end
    if s.endAge>=hold and not s.audio:cryPlaying() and not Misty.Flow.blastVisualsPlaying(s) then
      if s.lab then s.game.kantoCombatLab.reset()
      elseif not (s.aiTeam and s.aiTeam.advance()) then s.game.kantoDojo.menu() end
    end
    return
  end
  if s.cut then Cinematic.update(s,dt,finish,Transfer); return end
  if s.unveiling then Misty.TowerGhost.reveal(s,dt) end
  if s.wildIntro then
    if s.wildIntro.phase~='fishing' then s.wildIntro.waitCries=Misty.Groups.intro(s) or s.shinyEntries~=nil end
    Cinematic.updateWild(s,dt,Misty.Vfx)
    return
  end
  if s.intro>0 then s.intro=math.max(0,s.intro-dt); return end
  local w=s.world
  Misty.Tutorial.update(s)
  if s.introPrompt or s.tutorial or s.outcome then return end
  if s.ball then
    Misty.Capture.step(s)
    return
  end
  Misty.Exit.stepRun(s,dt)
  if s.outcome then return end
  if s.safari then
    if s.safari.pilot then
      Misty.Safari.pilot.update(s,control(s),dt,Sim,ground,throwBall,Misty.Safari.react)
    else Misty.Safari.walk(s,control(s),dt,Sim) end
    Cinematic.follow(s,dt)
    return
  end
  if s.towerGhost=='hidden' then
    Misty.TowerGhost.walk(s,control(s),dt,Sim)
    Cinematic.follow(s,dt)
    return
  end
  if s.roamer and w.time>=8 and not w.winner then
    local b=w.actors[2]
    if b.hp>0 and not b.attack and not b.dodge and b.hurt<=0 and b.sleep<=0
        and not (b.statuses.freeze or b.statuses.stun or b.statuses.root)
        and Misty.Flow.canVoluntary(s,b,"escape") then
      s.outcome,s.resultText="run","The wild "..s.enemyName.." fled!"
      return
    end
  end
  if Misty.Groups.poll(s,Cinematic,function()return awardExperience(s,library,Loadout)end,finish,Transfer)then return end
  if s.battleFlowLifecycle then s.battleFlowLifecycle.poll()end
  if w.winner then
    local lost=w.winner~=1
    if lost and not s.lossRead then return end
    if lost and not s.lossRecalled then
      s.lossRecalled=true
      Transfer.start(s,w.actors[1],s.ground.trainer,"recall")
      return
    end
    s.endAge=s.endAge+dt
    local replacement=lost and nextMember(s,s.slot,1)
    if replacement then
      chooseReplacement(s)
      return
    end
    if lost and s.victoryPages and not s.victoryRead then
      s.victoryRead=true;s.lossSpeech=true;s.pages=s.victoryPages;s.page=1
      s.endAge=0
      return
    end
    if not lost then
      if s.aiTeam then s.aiTeam.orderReplacement(w.actors[2])end
      local nextSlot=s.enemySlot+1
      while s.opponents[nextSlot]and s.opponents[nextSlot].hp<=0 do nextSlot=nextSlot+1 end
      local nextFoe=s.opponents[nextSlot]
      local nextName=nextFoe and library.bodies[tostring(Pokemon.national(nextFoe.species))].name
      s.mon.hp=w.actors[1].hp
      local rewards=s.battleFlowLifecycle and s.battleFlowLifecycle.award(function()return awardExperience(s,library,Loadout)end)or awardExperience(s,library,Loadout)
      Cinematic.start(s,nextName,rewards)
      return
    end
    s.blackout=math.max(0,math.min(1,(s.endAge-lossHold)/lossFade))
    Sim.step(w,dt,{})
    if s.endAge>=lossHold+lossFade+blackHold then finish(s,"lose") end
    return
  end
  -- The desktop pilot uses 120 Hz for hurt windows and swept projectiles.
  s.accumulator=s.accumulator+dt
  while s.accumulator>=1/120 and not w.winner and not s.transfer do
    s.accumulator=s.accumulator-1/120
    recover(s,1/120)
    local asleep={};for i,a in ipairs(w.actors)do asleep[i]=a.sleep>0 end
    if not s.focusX then s.focusX,s.focusY=w.actors[1].x,w.actors[1].y end
    if s.aiItems then s.aiItems.step()end
    local inputs=Misty.Surfaces.steerAI(s,Misty.Groups.inputs(s,control(s)))
    if s.aiTeam and s.aiTeam.apply(inputs) then break end
    Sim.step(w,1/120,inputs)
    Cinematic.follow(s,1/120)
    s.audio:sync()
    for i,actor in ipairs(w.actors) do
      Conditions.sync(actor)
      if asleep[i] and actor.sleep==0 and actor.hp>0 then actor.wokeAt=s.age-s.accumulator end
    end
    if not w.winner then RockTerrain.step(w,Sim) end
    s.mon.hp=w.actors[1].hp
    if s.group then Misty.Groups.sync(s)else s.foe.hp=w.actors[2].hp end
    if s.hitLag>0 then s.accumulator=Impact.consume(s,s.accumulator) end
  end
  if w.winner then s.clock:set("selector",nil);s.pendingChannel=nil end
  local a,red=w.actors[1],s.ground.trainer
  local dx,dy=a.x-red.x,a.y-red.y
  Player.facing=ground.facing(dx,dy,Player.facing)
end

Misty.Groups=module("wild_groups.lua")(Sim,ground,wild,EncounterPolicy,library)
Misty.Rocket=module("rocket_reinforcements.lua")(Sim,ground,wild,library,Misty.Groups)

local function switchEnemy(state,reserve,arrived)
  local w=state.world;local actor=w.actors[2]
  local trainer=state.dojoReserveAnchor or state.ground.rival
    local position
    for i,mon in ipairs(state.opponents) do if mon==reserve then position=i;break end end
    if not position or position<=state.enemySlot or reserve.hp<=0 or state.transfer then return false end
    state.enemyPassReady=w.time+7
    Transfer.start(state,actor,trainer,'recall',function()
      local slot=state.enemySlot
      state.foe.hp=actor.hp
      -- Keep the withdrawn Pokémon in the waiting roster for a later send-out.
      state.opponents[slot],state.opponents[position]=reserve,state.foe
      state.foe=reserve
      Misty.Celadon.leave(actor);Misty.Erika.leave(actor);ComplexMoves.leave(actor)
      Misty.Roster.leave(w,actor);Misty.Stats.leave(actor);Misty.Flow.leave(state,actor)
      Misty.Ground.leave(w,actor);Misty.Status.leave(w,actor);Misty.Shots.leave(w,actor)
      local b=Sim.new(library).actors[2]
      w.actors[2]=b;b.team=2
      state.enemyName=bind(state,b,reserve)
      state.enemyLevel=reserve.level
      if not ground.placeSendOut(state.ground,w,b,trainer,w.actors[1],Sim) then return noLanding(state) end
      b.facing=Sim.facing(w.actors[1].x-b.x,w.actors[1].y-b.y)
      state.brain=wild.new(b,w.time,nil,state.leaderTuning)
      Dex.registerEncounter(state.game.session.dex,reserve.species,state.game.session)
      if arrived then arrived(b) end
      Transfer.start(state,b,trainer,'send')
    end)
  return true
end

local TeamRuntime=module("ai_team_runtime.lua")(kernel,Misty.Flow,Misty.AITrial)

function Misty.attachAIItems(s,enc)
  ItemRuntime.attach(s,Misty.AITrial.items(s,enc),{
    supported=function(actor)return tacticalAI.supported(s.world,actor)end,
    notice=function(message)notice(s,message)end,
  })
end

function Misty.baseActionCost(key)
  if key=="dodge" then return Stamina.dodgeCost end
  local tune=Sim.config(library.moves[key])
  if tune.revision=="hydro" or tune.revision=="solar" then return 0,tune end
  return tune.channel and tune.pulse_cost or Loadout.cost(key),tune
end
function Misty.attachMoves(s)
  Misty.Log.attach(s)
  local w=s.world
  if s.trainerId==416 then w.moveMatchup=FieldDamage.surgeMatchup end
  w.emission=Emitters.capture
  w.stepChannel=function(actor,cast,recipe)
    if Sim.config(recipe).revision=="hydro" then Revision.hydro(s,actor,cast,recipe) else Channel.step(s,actor,cast,recipe) end
  end
  Revision.attach(s)
  Vines.attach(w)
  Electric.attach(w)
  w.beamAim=function(owner,beam,target)
    if s.unionSeat and (owner.manualAim or not owner.lockTarget) then
      local side=s.sides[owner.id]
      return side.ax,side.ay
    end
    if owner.id~=1 and owner.manualAim then
      if owner.aiAim then return owner.aiAim.x-beam.x,owner.aiAim.y-beam.y end
      return nil
    end
    if owner.id==1 and (owner.manualAim or not owner.lockTarget) then return s.ax,s.ay end
    if not Sim.trackable(target) then return nil end
    return target.x+target.hurtX-beam.x,target.y+target.hurtY-beam.y
  end
  w.contactDamage,w.residualDamage=FieldDamage.contact,FieldDamage.residual
  w.scaleDamage=Balance.damage
  EarlyMoves.attach(s)
  SetupMoves.attach(s)
  TacticsMoves.attach(s)
  ZoneMoves.attach(s)
  TrickMoves.attach(s)
  FinisherMoves.attach(s)
  MoonMoves.attach(s)
  ComplexMoves.attach(s,ground)
  Misty.Stats.attach(s)
  Misty.Status.attach(s) -- R mistyStats must already be attached before Q Flatter runs.
  if s.unionSeat then
    Misty.Flow.attach(s,{identity=function(a)return a.battler.mon end,
      healthy=function(mon)return mon.hp>0 end,reserve=s.unionReserve})
  else
    Misty.Lifecycle.attach(s,{nextMember=nextMember,chooseReplacement=chooseReplacement,
      sendOut=sendOut,switchPokemon=switchPokemon,activate=activate,finish=finish})
  end
  Misty.Momentum.attach(s) -- after R/Q/T prerequisites and before indicators
  Misty.Erika.attach(s)
  Misty.Celadon.attach(s)
  Misty.Scope.attach(s)
  Misty.Vermilion.attach(s)
  Misty.Finale.attach(s,function(state,actor,arrived)
    if state.unionPass then return state.unionPass(actor,arrived) end
    if actor.id==1 then return switchPokemon(state,state.selectedSlot,arrived) end
    return switchEnemy(state,state.tFlow.adapters.reserve(actor),arrived)
  end)
  TeamRuntime.attach(s,{
    switch=function(mon)return switchEnemy(s,mon)end,
    sendOut=function()sendOut(s)end,
    replacement=function(actor)
      local o=s.brain and s.brain.tactics and s.brain.tactics.lastVisible
      if o then
        local row=tacticalModel.team.context(s,actor,o).team.best
        if row then return row.token end
      end
      local list=s.aiTeam.list(actor);return list[1] and list[1].token
    end,
    inspect=function(mon)
      local battler=require('src.core.game3.battle.state').makeBattler(mon,'enemy')
      local moves=enemyMoves(s,mon)
      return {hp=mon.hp,maxHP=mon.maxHp,type1=battler.type1,type2=battler.type2,moves=moves}
    end,
  })
  Misty.Shots.attach(s)
  Misty.Ground.attach(s)
  Water.attach(s,ground)
  Water.Ledges.attach(s)
  AttackIndicator.attach(s)
  w.onNoEffect=function(owner,target) Impact.noEffect(s,target) end
  w.onAccuracyMiss=function(owner,target) Impact.missed(s,target) end
  w.onDamageHit=function(target,attack,damage,recipe,armored)
    Impact.hit(s,target,attack,damage,Sim.config(recipe).damage,Sim.config(recipe).channel,armored)
    if recipe.move_type=="ELECTRIC" and not armored then target.hurt=target.hurt+.15 end
  end
  w.payAction=function(actor,key)
    local cost,tune=Misty.baseActionCost(key)
    if actor.stamina<w.actionCost(actor,key,cost) then
      if actor.id==1 and Impact.tooTired(s,actor) then
        Misty.Log.event("combat.notice",{text="Too tired!"})
      end
      return false
    end
    if actor.id==1 then s.pendingChannel=nil end
    return MoonMoves.pay(actor,key,cost,tune and tune.channel,library,w.passiveCostScale and w.passiveCostScale(actor,key))
  end
  Misty.Surfaces.attach(s) -- terrain states; before vfx so effects see final state
  Misty.Clashes.attach(s)
  Misty.Passives.attach(s,kernel,Misty.FireFlyingPassives,Misty.GrassPoisonPassives,Misty.GroundRockPassives,Misty.IcePsychicPassives,Misty.BugGhostPassives,Misty.DragonDarkPassives,Misty.SteelPassives,Misty.Status.damaging)
  Misty.Roster.attach(s)
  Misty.Held.attach(s,kernel,nativeMove,Conditions)
  Misty.Vfx.attach(s) -- wraps onDamageHit/onProjectileEnded after the rules above
  tacticalAI.attach(w)
  Misty.attachFeed(s)
end
do
  local battle=module("union_battle.lua")({
    library=library,kernel=kernel,clock=BattleClock,flow=Misty.Flow,stamina=Stamina,bind=bind,consumeLag=Impact.consume,
    items=Items,cost=Misty.baseActionCost,
    initialize=function(s)
      RockTerrain.bind(s.world,Sim)
      s.hud=HudVisibility.new(s,mod)
      Misty.attachMoves(s)
      if not s.shadow then s.audio=CombatAudio.new(s) end
    end,
    leave=function(s,a)
      local w=s.world
      Misty.Roster.leave(w,a)
      Misty.Stats.leave(a)
      Misty.Flow.leave(s,a)
      Misty.Ground.leave(w,a)
      ComplexMoves.leave(a)
      Misty.Status.leave(w,a)
      Misty.Shots.leave(w,a)
      Misty.Celadon.leave(a)
      Misty.Erika.leave(a)
      SetupMoves.clearBind(w,a)
    end,
    afterStep=function(s,dt)
      for _,a in ipairs(s.world.actors) do Conditions.sync(a) end
      if s.hitLag>0 then Impact.consume(s,dt) end
      RockTerrain.step(s.world,Sim)
      Misty.Vfx.update(s,dt)
      Impact.updateNumbers(s,dt)
      if s.audio then s.audio:sync() end
    end,
  })
  local check=module("union_validation.lua")(library)
  local match=module("union_match.lua")(module("union_team.lua")(check,Loadout),
    module("union_controls.lua"),battle,module("union_rollback.lua"),module("union_battle_view.lua")(view,Cinematic,CombatMeters,PortraitHUD,FinisherMoves.memory,CombatControls))
  module("union_private.lua")(mod,module("union_motion.lua"),
    module("union_trade.lua")(module("union_offer.lua")(library,Loadout,check),module("union_trade_view.lua"),match))
end

local function openEncounter(nextHook,game,enc)
  if active then return nextHook() end
  local tid=enc.trainerId
  local function decline(reason)
    Misty.Log.event("encounter.fallback",{map=game.session.map,trainer=tid,npc=enc.npcId,reason=reason})
    return nextHook()
  end
  local ghost=Misty.TowerGhost.classify(game.session,enc)
  Misty.Log.event("encounter.begin",{map=game.session.map,trainer=tid,species=ghost=="hidden" and "ghost" or enc.foe.species,level=ghost~="hidden" and enc.foe.level or nil})
  local ownerId=enc.baseTrainerId or tid
  local pairOwners=enc.fieldPair and (enc.towerOwners or EncounterPolicy.pairOwners(game.session.map,ownerId,Objects,Sight))
  local npc,partner
  if tid then
    local objectId=EncounterPolicy.objectId(game.session.map,ownerId,enc.npcId,Objects,Sight)
    if pairOwners then
      if enc.npcId~=pairOwners[1] and enc.npcId~=pairOwners[2] then return decline("pair initiator") end
      objectId=enc.npcId
      partner=Objects.find(objectId==pairOwners[1] and pairOwners[2] or pairOwners[1])
      if not partner or partner.hidden or partner.visible==false then return decline("missing partner") end
    end
    npc=objectId and Objects.find(objectId)
    if not npc or npc.hidden or npc.visible==false then return decline("missing trainer object") end
  elseif not enc.dojo and not ghost and (not EncounterPolicy.wildAllowed(game.session.map,Pokemon.national(enc.foe.species),game.session)) then return decline("wild body") end
  local team,teamSlots={},{}
  for partyIndex,mon in ipairs(enc.party) do
    if not Pokemon.isEgg(mon) and (mon.hp or 0)>0 then
      if not library.bodies[tostring(Pokemon.national(mon.species))] or (mon.maxHp or 0)<=0
          or not Conditions.supports(mon.status) then return decline("unsupported party member") end
      team[#team+1]=mon
      teamSlots[partyIndex]=#team
    end
  end
  if #team==0 then return decline("empty party") end
  local rows
  if tid then
    rows=enc.foe.party
    if rows and rows[1] and not rows[1].kantoTrainerKit then rows=Leaders.party(tid,rows) end
  elseif enc.lab then rows=enc.lab.enemies
  elseif ghost=='hidden' then
    -- A fixed body supplies a footprint. The unidentified roll never enters
    -- the field actor, its loadout, status effects or presentation.
    rows={{species=92,level=1,personality=0,item=0}}
  elseif ghost=='mother' then rows={enc.foe}
  else rows=Misty.Groups.rows(game,enc,team[1]) end
  if not rows or #rows==0 or pairOwners and #rows~=#pairOwners then return decline("invalid foe roster") end
  for _,row in ipairs(rows) do
    local dex=Pokemon.national(row.species)
    if not library.bodies[tostring(dex)] then return decline("missing foe body") end
  end
  local w=Sim.new(library)
  local a,b=w.actors[1],w.actors[2]
  local trainerClass=tid and (enc.foe.trainerClass or (Trainers.get(tid)or{}).class)
  local staticNpc=not tid and (enc.foe.wildScripted or enc.foe.legendary) and
    EncounterPolicy.wildObject(game.session.map,Pokemon.national(enc.foe.species),Objects,Player.cellX,Player.cellY)
  local hook=not tid and ground.fishingCast(enc.foe.wildPool)
  local safariPilot=enc.safari and Misty.Safari.pilot.new(Pokemon.national(rows[1].species))
  local region=not (enc.dojo or enc.safari) and Misty.BattleRegion.new(game) or nil
  local stage=ground.stage(game,w,npc,Sim,pairOwners or tid and EncounterPolicy.holdsPosition(trainerClass),staticNpc,hook,region)
  if not stage then return decline("no staging space") end
  RockTerrain.bind(w,Sim)
  local opponents={}
  for slot,row in ipairs(rows) do
    local foe=enc.lab and row or Battle.makeFieldFoe(row,not tid and not enc.dojo and game.session)
    if not tid and not enc.dojo and not ghost and not row.item and not row.heldItem
        and foe.species==25 and (foe.item or 0)==0 and Rng.Random()%100<5 then
      foe.item,foe.heldItem=Misty.Held.ids.LIGHT_BALL,Misty.Held.ids.LIGHT_BALL
    end
    -- Follow the individual through Baton Pass reordering and Rocket reinforcements.
    if tid then
      foe.fieldTrainerSlot=slot
      foe.kantoTrainerKit=row.kantoTrainerKit
      foe.kantoOriginalStarter=row.kantoOriginalStarter
    end
    -- The engine builds a fresh battle record from a roster row. Preserve an
    -- existing individual roll, or roll once using the finalized identity.
    foe.kantoPassiveSpecies,foe.kantoPassiveId=foe.species,row.kantoPassiveId
    if tid and not foe.kantoPassiveId then
      local member={species=foe.species,otId=tid,personality=row.personality or slot}
      local passive=Misty.Passives.resolve(member)
      foe.kantoPassiveId=passive and passive.id
    end
    Pokemon.customPassive(foe)
    foe.isShiny=row.isShiny
    opponents[#opponents+1]=foe
  end
  local s={lab=enc.lab,dojoGroup=enc.lab and #rows>1,dojoRosterMoves=enc.lab and enc.lab.moves,staticNpc=staticNpc,trainerTower=enc.trainerTower,trainerPic=enc.foe.trainerPicId,roamer=enc.foe.roamer,towerGhost=ghost,dojo=enc.dojo,world=w,game=game,mon=team[1],team=team,teamSlots=teamSlots,slot=1,opponents=opponents,enemySlot=1,
    foe=opponents[1],partyRoster=enc.party,complete=enc.complete,cancel=enc.cancel,ground=stage,
    trainerId=tid,trainerClass=trainerClass,trainerName=enc.foe.trainerName,aiSkill=Leaders.aiSkill(tid,trainerClass,enc.trainerTower),leaderTuning=Leaders.tuning(tid,trainerClass),prize=tid and not enc.trainerTower and math.min(Prize.calc(tid,{double=enc.fieldPair}),Prize.MAX_MONEY-game.session.money),
    firstBattle=enc.firstBattle,earlyRival=enc.earlyRival,singleWild=enc.singleWild,
    canConcede=enc.firstBattle and game.session.modData.kantoStarters~=nil,
    clock=BattleClock.new(),intro=1.15,introPrompt=true,age=0,endAge=0,blackout=0,accumulator=0,hitLag=0,
    healthNumbers={},held={},keys={},lx=0,ly=0,rx=0,ry=0,walkSpeed=a.speed}
  if pairOwners then
    local other={x=partner.cellX*16+8-stage.ox,y=partner.cellY*16+8-stage.oy,r=6,npc=partner}
    s.pairTrainers=enc.npcId==pairOwners[1] and {stage.rival,other} or {other,stage.rival}
    b.fieldTrainer=s.pairTrainers[1]
  end
  s.playerName,s.enemyName=bind(s,a,s.mon),bind(s,b,s.foe)
  s.amuletCoin=Misty.Held.item(a)==Misty.Held.ids.AMULET_COIN
  Misty.Tutorial.prepare(s)
  s.tutorialMessage=function()return Misty.Tutorial.message(s)end
  s.meters=CombatMeters.new(s)
  s.hud=HudVisibility.new(s,mod)
  s.portraits=PortraitHUD.new(s,FinisherMoves.memory)
  -- Staging starts before species are bound. Recheck both actual footprints,
  -- especially when an evolved lead is wider than Charmander.
  if enc.safari then
    s.safari=Misty.Safari.start(game.session,s.foe)
    s.safari.pilot=safariPilot
    if s.safari.pilot then
      a.x,a.y,a.r=stage.trainer.x,stage.trainer.y,5
      s.walkSpeed=53
      if not Player.surfing then Misty.Safari.pilot.dryGround(stage,w) end
    end
  end
  if tid then
    if not ground.placeSendOut(stage,w,a,stage.trainer,stage.rival,Sim) then return decline("no reachable lead spawn") end
    if not ground.placeSendOut(stage,w,b,b.fieldTrainer or stage.rival,a,Sim) then return decline("no reachable foe spawn") end
  else
    if not (s.safari and s.safari.pilot) and not ground.placeReplacement(stage,w,a,b,Sim) then return decline("no clear lead footprint") end
    if s.dojo then
      if not ground.placeReplacement(stage,w,b,a,Sim) then return decline("no clear foe footprint") end
    elseif not ground.placeWild(stage,w,b,Sim,hook,s.safari and s.safari.pilot and Misty.Safari.pilot.landing(s,Sim)) then return decline("no reachable wild spawn") end
  end
  if Misty.Groups.attach(s,bind)==false then return decline("no partner spawn") end
  if enc.lab then
    for i,f in ipairs(enc.lab.fighters) do
      w.actors[i].x,w.actors[i].y=f.x,f.y
      w.actors[i].labSkill=f.skill
    end
    if #enc.lab.fighters==1 then
      w.practice=true
      b.withdrawn,b.hp,b.moves,b.x,b.y=true,0,{},-w.w,-w.h
    end
  end
  if enc.foe.wildPool then
    local seen={}
    if ghost~='hidden' then
      for _,mon in ipairs(s.opponents) do seen[#seen+1]=mon.species end
    end
    enc.foe.fieldSeenSpecies=seen
  end
  if s.safari then a.x,a.y=stage.trainer.x,stage.trainer.y end
  Misty.Rocket.attach(s,bind)
  Misty.AITrial.attach(s,enc)
  -- Opening combat starts ready. Later switches/send-outs retain their normal
  -- entry cooldowns; this only removes the initial encounter lockout.
  for _,actor in ipairs(w.actors)do actor.cooldowns={}end
  s.fighters,s.swapRemaining={[1]=a},0
  s.participants,s.keepLoadouts={[1]=true},{}
  Misty.Rewards.attach(s)
  s.selectedSlot=nextMember(s,1,1)
  s.item=not s.lab and game.session.modData.kantoLastBattleItem
  Items.select(s,0)
  Misty.attachMoves(s)
  Misty.attachAIItems(s,enc)
  if not ghost then Dex.registerEncounter(game.session.dex,s.foe.species,game.session) end
  s.enemyLevel=s.foe.level
  s.introText=tid and (s.trainerName.." sent out "..s.enemyName.."!") or ("A wild "..s.enemyName.." attacks!")
  if s.safari and s.safari.pilot then s.introText="You spotted a wild "..s.enemyName.."!" end
  if ghost then Misty.TowerGhost.intro(s) end
  if pairOwners then
    local partnerName=library.bodies[tostring(w.actors[3].species)].name
    s.introText=s.trainerName.." sent out "..s.enemyName.." and "..partnerName.."!"
  end
  if tid then
    if enc.trainerTower then
      s.pages={s.trainerName.." was defeated!"}
    else
      s.pages=dialoguePages(enc.defeatText or Trainers.dialogs(tid).defeat)
      s.prizePage=#s.pages+1
      s.pages[s.prizePage]="You won $"..math.min(s.prize*(s.amuletCoin and 2 or 1),Prize.MAX_MONEY-game.session.money).."!"
    end
    if enc.earlyRival and enc.victoryText then s.victoryPages=dialoguePages(enc.victoryText)end
  end
  s.brain=s.brains and s.brains[2]or wild.new(b,nil,nil,s.leaderTuning)
  if s.group and not tid then s.introText="A group of "..#s.opponents.." wild Pokemon attacks!"end
  if safariPilot then
    s.safari.facing=Player.facing
    a.facing=({down=0,right=2,up=4,left=6})[Player.facing] or 0
    local dir=Sim.dirs[a.facing+1]
    s.ax,s.ay=dir[1],dir[2]
    a.lockTarget=nil
    b.facing=Rng.Random()%8
  else
    s.ax,s.ay=Sim.normalize(b.x-a.x,b.y-a.y)
    b.facing=Sim.facing(-s.ax,-s.ay)
    Sim.toggleLock(w,a)
  end
  if tid then
    -- The lead is already following Red. The opposing trainer sends out
    -- their first Pokemon after stepping back into battle position.
    local function ready() s.intro=0 end
    local function firstSent()
      if not pairOwners then return ready() end
      local second=w.actors[3]
      Transfer.start(s,second,second.fieldTrainer,"send",ready)
    end
    if pairOwners then w.actors[3].withdrawn=true end
    Transfer.start(s,b,b.fieldTrainer or stage.rival,"send",firstSent,stage.retreatDuration or .82)
  end
  if stage.follower then s.followerHidden=stage.follower.hidden; stage.follower.hidden=true end
  game.input:reset()
  s.handleInput=function() end
  s.update=function(dt) update(s,dt) end
  s.resumeCapture=function(done)Misty.Exit.resumeCapture(s,done)end
  s.fieldViewOptions=function(width,height) return view.field(s,width,height) end
  s.audio=CombatAudio.new(s)
  s.shinyAppearance=ShinyAppearance
  for _,actor in ipairs(w.actors) do
    -- A trainer's team appears through Transfer; the following lead and wild
    -- opponents are already on the field. Let the intro camera settle first.
    if (not tid and not ghost) or actor==a then ShinyAppearance.start(s,actor,1) end
  end
  if not tid and not enc.dojo then
    Cinematic.startWild(s,hook)
    if not ghost and not hook then s.audio:cry(b,'encounter') end
  end
  active=s
  Stack.push(layerId,s,{isMenu=true})
  -- Claiming a field encounter bypasses the stock battle transition's BGM.
  -- Trainer scripts start encounter-intro music earlier; now select their
  -- actual battle theme. The bridge restores map music on completion.
  if not enc.dojo then
    local role,fallback="battleWild",Song.MUS_VS_WILD
    if enc.trainerTower then role,fallback="battleTrainer",Song.MUS_VS_TRAINER
    elseif tid then role,fallback=Trainers.getBattleMusicRole(tid) end
    Audio.playSong(not tid and Audio.legendaryBattleSong(enc.foe.species) or Audio.role(role) or fallback)
  end
  return true
end
mod.events:on("game.ready",function(ev)
  local game=ev.game
  local function makeRoster()
    return module("combat_lab_roster.lua")(library,module,Misty.Passives,Misty.Held.ids,nativeMove)
  end
  local function battle(config,roster)
    local lab={fighters=config.fighters,moves={},enemies={}}
    local player
    for i,f in ipairs(config.fighters) do
      local mon,moves=roster.individual(f,i)
      lab.moves[mon]=moves
      if i==1 then player=mon else lab.enemies[#lab.enemies+1]=mon end
    end
    if #lab.enemies==0 then
      -- Several moves expect a stable target even when fired into empty space.
      local empty=roster.individual(config.fighters[1],2)
      lab.enemies[1],lab.moves[empty]=empty,{}
    end
    game.session.party={player}
    local ai={ai=true,aiMode="tactical",aiStyle="auto",aiSkill="trainer"}
    openEncounter(function() error("Combat Lab staging failed") end,game,
      {lab=lab,dojo=ai,party={player},foe=lab.enemies[1],cancel=function() end})
    active.intro,active.introPrompt=0,nil
    active.focusX,active.focusY=config.fighters[1].x,config.fighters[1].y
  end
  game.kantoCombatLab=module("combat_lab.lua")(game,makeRoster,module("combat_lab_maps.lua"),
    kernel,library,ground,view,battle,function() if active then close(active) end end)
end)
if library.dojo then
  mod.events:on("game.ready",function(ev)
    local game=ev.game
    game.kantoDojo=module("dojo.lua")(library,function(config)
      if active then close(active) end
      local State=require("src.core.game3.battle.state")
      local function mon(dex)
        -- 25 retains the old neutral nature (PID % 25 == 0) without making
        -- every default dojo specimen shiny when its trainer IDs are zero.
        return State.makeBattler({species=Pokemon.speciesFromNational(dex),level=config.level,personality=25,
          ivs={hp=15,atk=15,def=15,spa=15,spd=15,spe=15}},"player").mon
      end
      local player,foe=mon(config.species[1]),mon(config.species[2])
      for side,individual in ipairs({player,foe}) do
        local override = config.passives[side]
        if override then
          individual.kantoPassiveSpecies = Pokemon.speciesOf(individual)
          individual.kantoPassiveId = override
          Pokemon.customPassive(individual)
        end
      end
      game.session.modData.kantoDojo=true
      game.session.party={player}
      for _,key in pairs(config.slots[1]) do
        if key:match(':MOVE_BATON_PASS$') then
          local reserve=mon(16)
          reserve.personality=50
          game.session.party[2]=reserve
          break
        end
      end
      for _,row in ipairs({{13,6},{22,2}}) do
        local missing=row[2]-Bag.get(game.session.bag,row[1])
        if missing>0 then Bag.add(game.session.bag,row[1],missing) end
      end
      Loadout.save(game.session,player,config.slots[1])
      assert(openEncounter(function() error("Dojo encounter rejected") end,game,
        {dojo=config,party=game.session.party,foe=foe,complete=function() return true end,cancel=function() end}))
      local s=active
      -- Explicit dojo rosters exercise the real native team lifecycle without
      -- changing trainer/wild encounter construction or saved party choices.
      if config.enemyReserves or config.enemyGroup then
        s.dojoTeam=config.enemyReserves~=nil;s.dojoGroup=config.enemyGroup~=nil
        s.dojoRosterMoves={[s.foe]=config.slots[2]};s.dojoStyles={[s.foe]=config.aiStyle}
        for _,spec in ipairs(config.enemyReserves or config.enemyGroup)do
          local reserve=mon(spec[1]);local moves={}
          for i,name in ipairs(spec[2])do
            local key=string.format('%03d:MOVE_%s',spec[1],name)
            assert(library.moves[key],'Missing dojo reserve '..key);moves[i]=key
          end
          s.opponents[#s.opponents+1]=reserve;s.dojoRosterMoves[reserve]=moves
          s.dojoStyles[reserve]=spec[3]
          if spec[4]then reserve.kantoPassiveSpecies=Pokemon.speciesOf(reserve);reserve.kantoPassiveId=spec[4];Pokemon.customPassive(reserve)end
        end
      end
      for side=1,2 do
        local slots,used={},{}
        for i=1,4 do local key=config.slots[side][i];if key and not used[key]then slots[i]=key;used[key]=true end end
        s.world.actors[side].moves=slots
      end
      s.world.actors[1].cooldowns={};s.world.actors[2].cooldowns={}
      assert(ground.placeDojo(s.ground,s.world,Sim),"No clear dojo spawn pair in this layout")
      local a,b=s.world.actors[1],s.world.actors[2]
      if s.dojoGroup then assert(Misty.Groups.attach(s,bind)~=false,'No clear dojo group footprints')end
      if s.dojoTeam then
        local nx,ny=Sim.normalize(b.x-a.x,b.y-a.y)
        s.dojoReserveAnchor={x=b.x+nx*24,y=b.y+ny*24,r=6}
        s.trainerName='Dojo team'
      end
      ItemRuntime.attach(s,config.enemyItems,{
        supported=function(actor)return tacticalAI.supported(s.world,actor)end,
        notice=function(message)notice(s,message)end,
      })
      s.ax,s.ay=Sim.normalize(b.x-a.x,b.y-a.y)
      a.facing,b.facing=Sim.facing(s.ax,s.ay),Sim.facing(-s.ax,-s.ay)
      if not ghost then s.audio:cry(b,'encounter') end
      s.intro,s.introPrompt=0,nil
      s.keyboard=true
    end,function()
      if active then active.clock:set("dojo",0);active.keys={};active.lx,active.ly,active.rx,active.ry=0,0,0,0 end
    end,Misty.Passives)
  end)
end
mod.hooks:wrap("battle.field_wild",openEncounter)
mod.hooks:wrap("battle.field_trainer",openEncounter)
mod.hooks:wrap("trainer.field_pair",function(nextHook,session,tid,baseTrainerId)
  local tower=tid==0 and session.map and session.map:match("^FR_TRAINER_TOWER_")
  local owners=not tower and EncounterPolicy.pairOwners(session.map,baseTrainerId or tid,Objects,Sight)
  if owners or tower then
    local trainer=Trainers.get(tid)
    local roster=trainer and trainer.party
    if not tower and (not roster or #roster~=#owners) then return false end
    for _,row in ipairs(not tower and roster or {}) do
      if not library.bodies[tostring(Pokemon.national(row.species))] then return false end
    end
    local ready=false
    for _,mon in ipairs(session.party or {}) do
      if not Pokemon.isEgg(mon) and (mon.hp or 0)>0 then
        if not library.bodies[tostring(Pokemon.national(mon.species))] or not Conditions.supports(mon.status) then return false end
        ready=true
      end
    end
    return ready
  end
  return nextHook(session,tid,baseTrainerId)
end)
mod.hooks:wrap("core.update",function(nextHook,game,dt)
  -- Native scripts and title resets can re-enable L/R Help. Leave the input
  -- available to the current menu by disabling only the Help listener.
  Help.enabled=false
  Loadout.session=game.session
  Misty.Log.update(game,dt)
  local result
  if active and active.game==game and game.fixedUpdate then
    result=Impact.nativeFrame(active,game,dt,nextHook)
  else result=nextHook(game,dt)end
  Misty.Wildlife.update(game,dt,active~=nil)
  if active and active.game==game then
    if active.vfx then active.vfx:present(dt) end
    active.audio:update(dt)
    if active.meters then active.meters:update() end
    if active.portraits then active.portraits:update(dt) end
  end
  return result
end)
mod.hooks:wrap("render.hud",function(nextHook,game,viewport)
  nextHook(game,viewport)
  local top = Stack.top()
  if top and top.id=="kanto_field_flight" then top.mod.drawMinimap(viewport) end
  if not active then Misty.Wildlife.hud(game,viewport) end
  if active and Stack.top() and Stack.top().mod==active then view.hud(active,viewport) end
end)
local menuKeyboard=false
local moveSummaries=module("move_summaries.lua")
module("machines.lua")(mod,library,Loadout,nativeMove,function()return menuKeyboard end,Misty.Rewards,
  module("item_text.lua"),moveSummaries)
local briefById={}
for action,brief in pairs(moveSummaries) do
  if action~="VACUUM_CUT" and action~="WIDE_SLASH" then briefById[nativeMove({id=":MOVE_"..action})]=brief end
end
mod.hooks:wrap("ui.move_description",function(nextHook,id,name)
  local num=tonumber(id)
  local category=library.moveCategories[num]
  if not category then return nextHook(id,name) end
  local brief=briefById[num]
  if not brief then
    brief=nextHook(id,name):gsub("\\[nlp]"," "):gsub("%s+"," ")
  end
  return category:gsub("^%l",string.upper)..". "..brief
end)
local movePageFor=module("summary_moves.lua")(library,Loadout,function() return menuKeyboard end,moveSummaries,nativeMove,kernel.behaviors.pushDistance)
mod.hooks:wrap("ui.summary.moves",function(nextHook,session,mon,access)
  return movePageFor(session,mon,access) or nextHook(session,mon,access)
end)

local function openPartyShortcut(game,moves)
  local session=game.session
  if not session or #session.party==0 or game.phase~="field" or Help.isOpen() or Space._pendingOnFrame
      or Hud.busy() or not Hud.startButtonAllowed() or not StartMenu.entryOffered(session,game,"pokemon") then return false end
  game.input:reset()
  if moves then
    Summary.openMenu(session.party,1,{session=session,fieldParty=true,page=Summary.PAGE_MOVES})
  else
    Screens.get("party",session).show(session.party,session.move_overlay,{session=session})
  end
  return true
end

local function fieldShortcutReady(game)
  return not active and game.session and game.phase=="field" and not Stack.top() and not Help.isOpen()
    and not Hud.busy() and Hud.startButtonAllowed() and not Space._pendingOnFrame and not game.input.captureArmed
end

local function useFlyShortcut(game)
  local top=Stack.top()
  if top and top.id=="kanto_field_flight" and not game.input.captureArmed then
    top.mod.attemptLanding()
    return true
  end
  if not fieldShortcutReady(game) then return false end
  local moves=require("src.core.game3.field_moves")
  local ctx={game=game,session=game.session,party=game.session.party,store=Space.store}
  ctx.mon=moves.partyMoveUser(ctx.party,"FLY",ctx)
  if not ctx.mon then return false end
  ctx.mapType=require("src.core.game3.map").currentDef().mapType
  local result=moves.fromMenu("FLY",ctx)
  if result.ok then
    require("src.core.game3.field").executeFieldMove(result)
  else
    require("src.ui.game3.message").show(result.text)
  end
  return true
end

Misty.Practice=module("field_practice.lua")(Sim,ground)
local function startPractice(game,keyboard,pad)
  if not fieldShortcutReady(game) then return false end
  local s=Misty.Practice.create(game,library)
  if not s then return false end
  local w,a=s.world,s.world.actors[1]
  s.clock=BattleClock.new()
  s.keyboard=keyboard
  if pad and pad.getGamepadAxis then
    s.lx,s.ly=pad:getGamepadAxis("leftx"),pad:getGamepadAxis("lefty")
    s.rx,s.ry=pad:getGamepadAxis("rightx"),pad:getGamepadAxis("righty")
  end
  s.playerName=bind(s,a,s.mon)
  a.cooldowns={}
  if not ground.placeReplacement(s.ground,w,a,nil,Sim)then return false end
  s.hud=HudVisibility.new(s,mod)
  s.fighters={[1]=a}
  RockTerrain.bind(w,Sim)
  Misty.attachMoves(s)
  Misty.Practice.attachCut(s)
  s.audio=CombatAudio.new(s)
  s.handleInput=function()end
  s.update=function(dt)
    if s.returnPan then
      Misty.Practice.stepReturn(s,dt)
      Misty.Exit.stepReturn(s,dt)
      return
    end
    s.age=s.age+dt
    if s.hitLag>0 then dt=Impact.consume(s,dt) end
    if dt<=0 then return end
    Misty.Vfx.update(s,dt)
    Impact.updateNumbers(s,dt)
    s.accumulator=s.accumulator+dt
    while s.accumulator>=1/120 do
      s.accumulator=s.accumulator-1/120
      recover(s,1/120)
      Sim.step(w,1/120,{control(s)})
      if a.hp<=0 then close(s);return end
      RockTerrain.step(w,Sim)
      s.audio:sync()
    end
    Player.facing=ground.facing(a.x-s.ground.trainer.x,a.y-s.ground.trainer.y,Player.facing)
  end
  s.fieldViewOptions=function(width,height)return view.field(s,width,height)end
  s.followerHidden=s.ground.follower.hidden
  s.ground.follower.hidden=true
  game.input:reset()
  active=s
  Stack.push(layerId,s,{isMenu=true})
  return true
end

local function editingMoves()
  local top=Stack.top()
  if top and top.mod==Summary and Summary._page==Summary.PAGE_MOVES and not Summary._slide.active then
    local page=Summary._movePage
    if page and page.assign then return page end
  end
end

local moveSlot={leftshoulder=1,rightshoulder=2,triggerleft=3,triggerright=4}
local function advanceMessage(s)
  if s.introPrompt then
    if s.towerGhost and Misty.TowerGhost.advance(s) then return end
    s.introPrompt=nil
  elseif s.tutorial and s.tutorial.index>0 then
    Misty.Tutorial.advance(s)
  elseif s.page then
    if s.page<#s.pages then
      s.page=s.page+1
    elseif s.ball then
      if not Misty.Capture.canConfirm(s)then return end
      if s.ball.target then
        s.captureTransition=true
        Misty.Exit.returnToField(s,function()
          Misty.Capture.post(s,function(state,result)
            state.captureCompleted=true
            if state.group then Misty.Groups.caught(state,finish)else finish(state,result)end
          end)
        end)
      else
        s.ball,s.page,s.pages=nil,nil,nil
        if s.safari then Misty.Safari.react(s) end
      end
    elseif s.cut then
      Cinematic.endDialogue(s)
    elseif s.lossSpeech then
      s.page,s.lossSpeech=nil,nil
    else
      finish(s,"win")
    end
  elseif s.cut then
    Cinematic.advance(s,sendOut)
  elseif s.outcome then
    finish(s,s.outcome)
  else
    s.lossRead=true
  end
end

local function press(s,button)
  Misty.Log.event("combat.input",{button=button,slot=s.selectedSlot,item=s.item,target=s.targetId})
  if s.returnPan then return end
  if s.practice then
    if button=="x" then
      Misty.Exit.returnToField(s,function()close(s)end)
      Misty.Practice.beginReturn(s)
      return
    end
    if not moveSlot[button] then return end
  end
  if button~='back' then Misty.Exit.cancelRun(s)end
  if s.lab and button=="back" then s.game.kantoCombatLab.reset();return end
  if s.lab and (s.world.winner or s.world.actors[1].hp<=0) then return end
  if s.dojo and button=="back" then s.game.kantoDojo.menu(); return end
  if s.transfer then return end
  if Cinematic.message(s) then
    if button=="a" then advanceMessage(s) end
    return
  end
  if s.cut or s.intro>0 or s.tutorial or s.world.winner or s.outcome or s.ball then return end
  if s.towerGhost=='hidden' and button~='back' and button~='start' and button~='dpup' and button~='dpdown'
      and not (button=='x' and Items.isEscape(s.item)) then
    if moveSlot[button] or button=='x' then notice(s,"Too scared to fight! Hold Back / R to run.") end
    return
  end
  if s.safari and button~="start" and button~="back" then
    if not s.clock.rates.pause then
      if s.safari.pilot then
        local input=control(s)
        s.safari.pilot.moveX,s.safari.pilot.moveY=input.mx,input.my
        if moveSlot[button] then CombatControls.pressed(s,moveSlot[button]) end
        Misty.Safari.pilot.press(s,button,Sim)
      else Misty.Safari.press(s,button,throwBall) end
    end
    return
  end
  if moveSlot[button] then CombatControls.pressed(s,moveSlot[button])end
  local clock=s.clock
  if button=="start" then
    clock:set("selector",nil)
    if clock.rates.pause then clock:set("pause",nil) else clock:set("pause",0) end
    s.attack,s.dodge,s.pendingChannel=nil,nil,nil
    return
  end
  if button=="dpleft" or button=="dpright" or button=="dpup" or button=="dpdown" then
    if button=="dpleft" or button=="dpright" then
      s.selectedSlot=nextMember(s,s.selectedSlot or s.slot,button=="dpleft" and -1 or 1)
    else Items.select(s,button=="dpup" and -1 or 1) end
    if not clock.rates.pause then
      clock:set("selector",0)
      s.attack,s.dodge,s.pendingChannel=nil,nil,nil
      s.selectionAxes={lx=s.lx,ly=s.ly,rx=s.rx,ry=s.ry}
    end
    return
  end
  if clock.rates.pause then return end
  clock:set("selector",nil)
  local a=s.world.actors[1]
  if (button=="x" or button=="y") and Misty.Flow.outOfTrainerRange(s,a) then
    Impact.rangePopup(s,a,Misty.Flow.rangeMessage)
    return
  end
  if moveSlot[button] then
    s.attack=a.moves[moveSlot[button]]
    s.pendingChannel=s.attack and Sim.config(library.moves[s.attack]).channel and Sim.config(library.moves[s.attack]).revision~="hydro" and s.attack or nil
    if a.attack and a.attack.key==s.attack and not a.attack.channelStopped then s.pendingChannel=nil end
  elseif button=="a" then s.dodge=true;s.pendingChannel=nil
  elseif s.hitLag>0 then return
  elseif button=="y" then
    local allowed,reason=Misty.Flow.canVoluntary(s,a,"switch")
    if not allowed then notice(s,reason)
    elseif not s.selectedSlot then notice(s,"No ready teammate.")
    elseif s.swapRemaining>0 then notice(s,"Switch cooling down.")
    elseif a.attack or a.dodge or a.hurt>0 or a.sleep>0 or a.dodgeRecovery>0 then notice(s,"Finish this action first.")
    else switchPokemon(s,s.selectedSlot) end
  elseif button=="x" then Items.use(s,throwBall,notice)
  elseif button=="back" and (not s.trainerId or s.canConcede) then
    Misty.Exit.beginRun(s,notice)
  elseif button=="b" then Misty.Groups.cycle(s)
  elseif button=="rightstick" then
    if s.reacquireTarget then s.reacquireTarget=nil else Sim.toggleLock(s.world,a) end
  end
end
local axes={leftx="lx",lefty="ly",rightx="rx",righty="ry"}
local function releaseSafariItem(s,button)
  if s.safari and s.safari.pilot then Misty.Safari.pilot.release(s,button,throwBall) end
end
mod.hooks:wrap("input.gamepad",function(nextHook,game,event)
  if game.kantoCombatLab and game.kantoCombatLab.editing then return game.kantoCombatLab.event(event,false) end
  if not active and Misty.Wildlife.pad(game,event) then return true end
  local page=editingMoves()
  if page then
    if event.phase=="pressed" then menuKeyboard=false end
    local slot=moveSlot[event.button]
    if event.phase=='pressed' and slot then page.assign(slot);return true end
    if event.phase=='axis' and game.input.triggerAxis then
      local button,phase=game.input:triggerAxis(event.axis,event.value)
      if button then
        if phase=='pressed'then menuKeyboard=false;page.assign(moveSlot[button])end
        return true
      end
    end
  end
  if active and (active.evolving or active.rewardUI or active.choosingReplacement or active.itemPartyOpen or active.catchingUI) then return nextHook()end
  if library.dojo and game.kantoDojo then
    local d=game.kantoDojo
    if d.opened then
      if event.phase=="pressed" then
        local key=({dpup="up",dpdown="down",dpleft="left",dpright="right",leftshoulder="pageup",rightshoulder="pagedown",a="return",start="start"})[event.button]
        if key then d.input(key) end
      end
      return true
    elseif event.phase=="pressed" and event.button=="back" then d.menu();return true end
  end
  if not active then
    if event.phase=="pressed" then
      menuKeyboard=false
      if event.button=="leftstick" and useFlyShortcut(game) then return true end
      if event.button=="x" and startPractice(game,false,event.joystick) then return true end
      if event.button=="y" and openPartyShortcut(game,true) then return true end
      if (event.button=="leftshoulder" or event.button=="rightshoulder") and game.phase=="field" and not Stack.top() and not Help.isOpen()
          and not Battle.isActive() and not game.input.captureArmed then
        openPartyShortcut(game,event.button=="leftshoulder")
        return true
      end
    end
    return nextHook()
  end
  if event.button=='dpup' or event.button=='dpdown' then
    if event.phase=='pressed' and active.held[event.button] then return true end
    active.held[event.button]=event.phase=='pressed'
  end
  if moveSlot[event.button] or event.button=='back' then active.held[event.button]=event.phase=="pressed" end
  if event.phase=="released" then releaseSafariItem(active,event.button) end
  if event.phase=="pressed" then active.keyboard=false end
  if event.phase=="axis" and game.input.triggerAxis then
    local button,phase=game.input:triggerAxis(event.axis,event.value)
    if button then
      -- triggerAxis returns the button with no phase when an analog report
      -- stays inside its current pressed/released state. Keep the hold until
      -- a real release edge; squeeze ramps and jitter are not button-up.
      if phase then active.held[button]=phase=="pressed" end
      if phase=="pressed" then active.keyboard=false; press(active,button) end
      if phase=="released" then releaseSafariItem(active,button) end
      return true
    end
  end
  if event.phase=="axis" and axes[event.axis] then
    local s=active
    local axis=axes[event.axis]
    s[axis]=event.value
    if s.clock.rates.selector then
      local base=s.selectionAxes
      local stick=axis:sub(1,1)
      local x,y=stick.."x",stick.."y"
      if s[x]^2+s[y]^2<.18^2 then
        base[x],base[y]=0,0
      else
        -- Ignore drift and a held stick returning toward center. Measure
        -- only movement away from that original line of release.
        local length2=base[x]^2+base[y]^2
        local t=length2>0 and math.max(0,math.min(1,(s[x]*base[x]+s[y]*base[y])/length2)) or 0
        if (s[x]-base[x]*t)^2+(s[y]-base[y]*t)^2>.30^2 then
          s.clock:set("selector",nil)
          s.keyboard=false
        end
      end
    end
  elseif event.phase=="pressed" then press(active,event.button) end
  return true
end)
local buttons={["1"]="leftshoulder",["2"]="rightshoulder",["3"]="triggerleft",["4"]="triggerright",
  ["["]="dpleft",["]"]="dpright",z="dpup",c="dpdown",tab="y",space="a",q="rightstick",x="x",r="back",
  escape="start",p="start",e="b"}
mod.hooks:wrap("input.pointer",function(nextHook,game,event)
  local page=editingMoves()
  if page and event.phase=='pressed' and event.insideGame and (event.button==1 or event.source=='touch')then
    local viewport=require("src.render.GameViewport")
    local scale,x,y,_,_,scaleY=require("src.core.game3.display").fit(viewport.dimensions())
    if page.click((event.gameX-x)/scale,(event.gameY-y)/scaleY)then return true end
  end
  if active and (active.evolving or active.rewardUI or active.choosingReplacement or active.itemPartyOpen or active.catchingUI) then return nextHook()end
  if active and event.phase=="pressed" and event.insideGame and (event.button==1 or event.source=="touch") then
    if Cinematic.message(active) then advanceMessage(active)
    else active.clock:set("selector",nil) end
    return true
  end
  return nextHook()
end)
mod.hooks:wrap("input.key",function(nextHook,game,event)
  if game.kantoCombatLab and game.kantoCombatLab.editing then return game.kantoCombatLab.event(event,true) end
  if not active and Misty.Wildlife.key(game,event) then return true end
  local page=editingMoves()
  if page and event.phase=='pressed' then
    menuKeyboard=true
    local slot=tonumber(event.key)
    if slot and slot>=1 and slot<=4 then page.assign(slot);return true end
    if page.mode=='list' and (event.key=='[' or event.key==']')then
      Summary.changeMon(event.key=='['and -1 or 1);return true
    end
  end
  if active and (active.evolving or active.rewardUI or active.choosingReplacement or active.itemPartyOpen or active.catchingUI) then return nextHook()end
  local key=event.key
  if active and not active.practice and not active.ghostOpacity and key=="f5" then
    if event.phase=="pressed" then active.clock:set("selector",nil);active.aiDebug=not active.aiDebug end
    return true
  end
  if library.dojo and game.kantoDojo then
    local d=game.kantoDojo
    if d.opened then if event.phase=="pressed" then d.input(key) end; return true end
    if key=="f3" or key=="f4" then
      if event.phase=="pressed" then if key=="f3" then d.menu() else d.start() end end
      return true
    end
  end
  if key=="f11" or (active and (key=="-" or key=="=" or key=="kp-" or key=="kp+")) then
    if event.phase=="pressed" and not (active and active.keys[key]) then
      if active then active.clock:set("selector",nil) end
      if key=="f11" then
        game.options.videoMode=love.window.getFullscreen() and "windowed" or "borderless"
        VideoMode.applyOptions(game.options)
      else
        game.options.zoom=Zoom.step((key=="-" or key=="kp-") and -1 or 1,Renderer:fitScale())
      end
      game:writeOptions()
    end
    if active then active.keys[key]=event.phase=="pressed" end
    return true
  end
  if not active then
    if event.phase=="pressed" then
      menuKeyboard=true
      if key=="x" and startPractice(game,true) then active.keys.x=true;return true end
      if key=="m" and openPartyShortcut(game,true) then return true end
    end
    return nextHook()
  end
  local down=event.phase=="pressed"
  local s=active
  if moveSlot[buttons[key]] or buttons[key]=='back' then s.held[buttons[key]]=down end
  if not down then releaseSafariItem(s,buttons[key]) end
  if down then s.keyboard=true end
  if down and not s.keys[key] then
    if key=="return" and Cinematic.message(s) then advanceMessage(s)
    else press(s,buttons[key]) end
  end
  s.keys[event.key]=down
  return true
end)
