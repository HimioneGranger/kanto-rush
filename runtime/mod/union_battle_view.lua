-- Keep field coordinates and simulation IDs identical on both machines.
-- Only the HUD puts the local team first, as in a story battle.
local Client=require("src.online.Client")
local Items=require("src.core.game3.items_data")
local Union=require("src.core.game3.link.union_room")
local Pics=require("src.core.game3.constants.firered.trainer_classes").byName
return function(view,Cinematic,Meters,Portraits,memory,Controls)
  return function(m,game)
    local s,seat=m.display or m.state,m.seat
    local own,peer=s.sides[seat],s.sides[3-seat]
    local actors=s.world.actors
    local field=setmetatable({focusX=184,focusY=120,blackout=0},{__index=s})
    local hud=setmetatable({world=setmetatable({actors={},winner=false},{__index=s.world}),
      team=own.team,opponents=peer.team,fighters={},blackout=0,trainerId=true,
      game={session={gender=game.session.gender}},canConcede=true,unionOpponent=m.names[3-seat]},
      {__index=s})
    for _,member in ipairs(Client.plaza().members) do
      if member.slot==12-m.roomSeat then
        hud.trainerPic=member.avatar.gender==1 and Pics.TRAINER_PIC_LEAF or Pics.TRAINER_PIC_RED
      end
    end
    local function sync()
      local a,b=actors[seat],actors[3-seat]
      hud.world.actors[1],hud.world.actors[2]=a,b
      hud.mon,hud.foe=own.team[own.slot],peer.team[peer.slot]
      hud.slot,hud.enemySlot=own.slot,peer.slot
      hud.playerName=seat==1 and s.playerName or s.enemyName
      hud.enemyName=seat==1 and s.enemyName or s.playerName
      hud.fighters[own.slot]=a
      hud.selectedSlot,hud.swapRemaining=m.preview and m.preview.previewAim.selected or own.selected,own.wait
      hud.held,hud.keyboard=(m.preview or a).unionHeld or {},not m.pad
      hud.running,hud.runElapsed=own.concede>0,own.concede/120
      if own.kit then
        hud.item,hud.itemReady=own.kit[own.index],own.itemReady
        hud.kitLabel=hud.item and Items.displayName(hud.item) or "Empty"
      end
      local link=m.link
      local ping=link and link.rtt and link.rtt>=0 and link.rtt.."ms" or "--"
      hud.route=link and link.direct and "P2P" or "Relay"
      hud.quality=ping.."  "..(link and link.loss or 0).."% loss"
      hud.notice=m.tick<360 and ("Battle starts in "..math.ceil((360-m.tick)/120)) or nil
      hud.noticeUntil=1
    end
    sync()
    hud.meters=Meters.new(hud)
    hud.portraits=Portraits.new(hud,memory)
    m.hud=hud
    function m.pressed(slot) Controls.pressed(hud,slot) end
    function m.draw(v) view.hud(hud,v) end
    local remote=Union.vobjId(12-m.roomSeat)
    function m.fieldViewOptions(width,height)
      local options=view.field(field,width,height)
      local t=math.min(1,m.tick/108)
      options.cameraBlend=t*t*(3-2*t)
      local function clamp(pos,size)
        if size>=400 then return math.floor((400-size)/2) end
        return math.max(0,math.min(400-size,pos))
      end
      options.cameraX=clamp(options.cameraX,width)
      options.cameraY=clamp(options.cameraY,height)
      local collect=options.collectActors
      -- Move just the two draw records. The real trainers stay at their
      -- conversation tiles, even if the connection drops during the match.
      function options.collectActors(list)
        for i=#list,1,-1 do
          local native=list[i]
          local side=native.kind=="player" and seat or
            (native.eventObject and native.eventObject.virtualId==remote and 3-seat)
          if native.kind=="follower" then table.remove(list,i)
          elseif side then
            local sprite={}
            for k,v in pairs(native) do sprite[k]=v end
            local x=s.ground.ox+(side==1 and 128 or 240)-8
            local y=s.ground.oy+176-8
            sprite.x=math.floor(native.x+(x-native.x)*t+.5)
            sprite.y=math.floor(native.y+(y-native.y)*t+.5)
            sprite.sortY=sprite.y
            sprite.facing=t<1 and "up" or (side==1 and "right" or "left")
            sprite.walkPhase=t<1 and math.floor(m.tick/10)%2 or 0
            sprite.stepFlip=math.floor(m.tick/20)%2==1
            list[i]=sprite
          end
        end
        collect(list)
      end
      return options
    end
    return function(dt)
      sync()
      field.preview=m.preview
      Cinematic.follow(field,dt)
      hud.meters:update(dt)
      hud.portraits:update(dt)
    end
  end
end
