-- Opt-in Union Room transport for a private pair. The local game owns
-- its walk. The remote game animates only steps that the sender has started.
local Link = require("src.core.game3.link")
local Net = require("src.link.Net")
local Client = require("src.online.Client")
local Union = require("src.core.game3.link.union_room")
local Player = require("src.core.game3.player")
local Virtual = require("src.core.game3.virtual_objects")

local function pose()
  local moving = Player.moving
  return {
    x=Player.cellX, y=Player.cellY, face=Player.facing,
    tx=moving and Player.targetX or Player.cellX,
    ty=moving and Player.targetY or Player.cellY,
    frames=moving and Player.stepFrames or 0,
  }
end

local function changed(a, b)
  return not b or a.x~=b.x or a.y~=b.y or a.tx~=b.tx or a.ty~=b.ty
    or a.face~=b.face or a.frames~=b.frames
end

local function approach(value, target, step)
  if value < target then return math.min(target,value+step) end
  return math.max(target,value-step)
end

-- Keep the last few pixels of a step when the next packet comes early.
-- Finish the old axis first at corners. A long gap snaps to the new step.
local function advance(w, p)
  local dx, dy = p.tx*16, p.ty*16
  local px, py = w.px, w.py
  if not px or math.abs(px-dx)+math.abs(py-dy)>32 then
    px, py = p.x*16, p.y*16
  end
  if p.frames>0 then w.frames=p.frames end
  local distance = math.abs(px-dx)+math.abs(py-dy)
  local step = math.max(1, math.ceil(16/(w.frames or 16)))
  if distance>16 then step=step+1 end
  if py~=dy and (px==dx or p.tx~=p.x) then
    py=approach(py,dy,step)
  else
    px=approach(px,dx,step)
  end
  if p.tx~=w.x or p.ty~=w.y then w.stepFlip=not w.stepFlip end
  w.prevX,w.prevY=p.x,p.y
  w.x,w.y,w.facing=p.tx,p.ty,p.face
  w.px,w.py=px,py
  w.moving=px~=dx or py~=dy
  w.animClock=w.moving and (w.animClock or 0)+1 or 0
end

return function(game,seat,code,allowDirect)
  local relay,slot=game.kantoUnionAddress,12-seat
  local motion={serial=0,status="connecting",events={}}
  local Version=require("src.core.Version")
  local mods=require("src.link.Handshake").mods(game)
  local fp=require("src.link.Fingerprint").compute(game.data,mods,3)
  local profile={engine=3,version="firered",engineVersion=Version.engine,
    apiVersion=Version.modApi,fingerprint=fp,rulesetId="kanto_presence",kind="kanto"}
  local live,wander,talk,board=Link.liveProfile,Union.tickWander,Union.talkTo,Union.checkTradingBoard
  local tags=require("src.ui.game3.link_tags")
  local Plaza=require("src.core.game3.link.union_plaza_map")
  local near,entry=tags.NEAR_CELLS,Plaza.entry
  tags.NEAR_CELLS=Plaza.WIDTH+Plaza.HEIGHT
  -- The native door is shared. Arrive on either side, one tile inside.
  function Plaza.entry()
    return Plaza.EXIT_X+(seat==1 and -1 or 1),Plaza.EXIT_Y-1,"up"
  end
  function Link.liveProfile() return profile end
  function Union.talkTo(index)
    local peer=Union.playerAt(index)
    if peer and motion.trade then return motion.trade.talk(peer.name,index) end
    return Union.toMain()
  end
  function Union.checkTradingBoard()
    return Union.printAndExit("Talk to your friend to trade or battle.",slot)
  end
  function motion.close()
    Client.disconnect()
    Client.reset()
    tags.NEAR_CELLS,Plaza.entry=near,entry
    Link.liveProfile,Union.tickWander,Union.talkTo,Union.checkTradingBoard=live,wander,talk,board
  end
  local last, remote
  -- Consume private messages before the engine's vanilla lobby decoder.
  -- All other packets use the normal TCP transport and session validators.
  local function connect(address)
    assert(address==relay and address:match("^127%.0%.0%.1:%d+$"))
    local net=Net.new()
    if not net:connectTCP(address) then return nil,net.error end
    net.mode="onlineLobby"
    net.tcpSocket:setoption("tcp-nodelay",true)
    function net:send(msg)
      local ok,err=Net.send(self,msg)
      if msg.type=="kanto_inputs" or msg.type=="kanto_relay" then self:flushTCP(0) end
      return ok,err
    end
    local pending=game.session.modData.kantoPendingTrade
    net:send({type="kanto_open",p2p=allowDirect,seat=seat,code=code,token=game.kantoUnionToken,fp=fp,
      pending=pending and pending.id})
    function net:poll()
      local normal={}
      for _,msg in ipairs(Net.poll(self)) do
        if msg.type=="kanto_status" then
          motion.status,motion.code=msg.state,msg.code
          if msg.seed then motion.seed=msg.seed end
          if msg.pending and msg.pending~="" then motion.peerPending=msg.pending end
        elseif msg.type=="kanto_route" then
          motion.relayOnly=msg.relayOnly
          motion.path,motion.direct,motion.rtt,motion.loss=msg.mode,msg.direct,msg.rtt,msg.loss
        elseif msg.type=="kanto_inputs" then
          motion.inputs=msg.inputs
        elseif msg.type=="kanto_trade" then
          if #motion.events>=16 then motion.status="failed"
          else motion.events[#motion.events+1]=msg.trade end
        elseif msg.type=="kanto_motion" then
          remote=msg.pose
          motion.receivedAt=love.timer.getTime()
          motion.standing=remote.frames==0
        else
          normal[#normal+1]=msg
        end
      end
      return normal
    end
    return net
  end
  Client.configure({relayAddress=relay, connect=connect})

  -- The native avatar, collision, nameplate and talk code all read this same
  -- record. Replace only its autonomous walk in this two-seat session.
  function Union.tickWander()
    local v=Union.vobj(slot)
    if not (v and v.visible and remote) then return false end
    local w=v.wander or {}
    if w.serial==remote.serial and not w.moving then return false end
    advance(w,remote)
    v.wander=w
    w.serial=remote.serial
    return true
  end

  function motion.update()
    local p=pose()
    if changed(p,last) then
      motion.serial=motion.serial+1
      p.serial=motion.serial
      Client.sendRaw({type="kanto_motion",pose=p})
      last=p
    end
    local v=Union.vobj(slot)
    local rec=Virtual.get(Union.vobjId(slot))
    if v and v.wander and rec and v.visible and not v.anim then
      return rec,v.wander.serial
    end
  end
  if not Client.connect({name="TRAINER",profiles={profile}}) then motion.status="failed" end
  return motion
end
