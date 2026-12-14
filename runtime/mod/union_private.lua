-- Suspend only the upstairs Union Room clerk, after the native story checks.
local Natives=require("src.core.game3.scripting.natives")
local Link=require("src.core.game3.link")
local Client=require("src.online.Client")
local Union=require("src.core.game3.link.union_room")
local Warp=require("src.core.game3.warp")
local Font=require("src.ui.game3.frlg_font")
local g=love.graphics
local alphabet="ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
local errors={
  failed="Could not connect. Check your internet.",
  expired="Room not found or expired. Check the code.",
  left="Your friend disconnected.",
  version="Both players need the same game version.",
  missing="Run Setup online, then open Play again.",
}

local function draw(s,v)
  if not s.fallback and s.motion and s.motion.trade and s.motion.trade.stage=="battle" then
    return s.motion.trade.match.draw(v)
  end
  local fit=math.min(v.width/284,v.height/194)
  local scale=fit>=1 and math.floor(fit) or fit
  g.push("all")
  g.origin()
  g.setColor(.04,.09,.17,.42)
  g.rectangle("fill",0,0,v.width,v.height)
  g.translate(math.floor(v.width/2-136*scale),math.floor(v.height/2-91*scale))
  g.scale(scale)
  local function box(x,y,w,h,red,green,blue)
    g.setColor(red,green,blue,1)
    g.rectangle("fill",x,y,w,h,3,3)
  end
  local function text(str,x,y,color,small)
    Font.draw(str,x,y,{colors=Font.COLOR[color or "NORMAL"],small=small})
  end
  box(0,0,272,182,.12,.22,.31)
  box(2,2,268,178,.96,.97,.89)
  box(4,4,264,23,.13,.42,.53)
  text("UNION ROOM",13,7,"WHITE")
  text("PRIVATE   /   2 PLAYERS",148,8,"WHITE",true)
  if not s.fallback and (s.stage=="inside" or s.stage=="recovery") then
    s.motion.trade.render(box,text)
    g.pop()
    return
  end
  local back=s.pad and "B  Back" or "Esc  Back"
  local hint=back
  if s.fallback then
    text(s.motion.relayOnly and "Relay requested" or
      s.stage=="inside" and "Direct P2P connection lost" or "Direct P2P unavailable",16,33,"BLUE")
    text("The relay is slower. Battles may lag.",16,57,nil,true)
    local rtt=s.motion.rtt
    text(rtt and rtt>=0 and ("Relay round trip: "..rtt.." ms") or "Both trainers must agree to use it.",16,76,nil,true)
    if s.fallback=="waiting" then
      text("Waiting for your friend...",16,111,"BLUE")
      hint=s.pad and "B  Cancel connection" or "Esc  Cancel connection"
    else
      for i,label in ipairs({"Use slower relay","Cancel connection"}) do
        local y=74+26*i
        if s.pick==i then box(13,y,246,23,.72,.88,.88) end
        text(label,24,y+3,s.pick==i and "BLUE" or "NORMAL")
      end
      hint=s.pad and "D-pad  Choose     A  Select     B  Cancel" or "Arrows  Choose    Enter  Select    Esc  Cancel"
    end
  elseif s.stage=="privacy" then
    text("All rooms use a public relay.",16,30,"BLUE",true)
    text("Direct P2P shares your local and public IP",16,46,nil,true)
    text("with your friend. Google may see your IP.",16,61,nil,true)
    text("Relay only skips this but may lag.",16,76,nil,true)
    for i,label in ipairs({"Use relay only","Allow direct P2P"}) do
      local y=72+28*i
      if s.privacy==i then box(13,y,246,23,.72,.88,.88) end
      text(label,24,y+3,s.privacy==i and "BLUE" or "NORMAL")
    end
    hint=s.pad and "D-pad  Choose     A  Select     B  Back" or "Arrows  Choose     Enter  Select     Esc  Back"
  elseif s.stage=="checking" then
    text("Checking direct P2P...",16,60,"BLUE")
    text("Both trainers are connected to the desk.",16,91,nil,true)
  elseif s.stage=="menu" then
    text("Experimental - trusted friends only",16,35,"RED")
    text("Walk, trade and battle with your party.",16,53,nil,true)
    for i,label in ipairs({"Host a room","Join with a code","Cancel"}) do
      local y=75+(i-1)*25
      if s.choice==i then box(13,y,246,23,.72,.88,.88) end
      text(label,26,y+3,s.choice==i and "BLUE" or "NORMAL")
    end
    hint=s.pad and "D-pad  Choose      A  Select      B  Cancel" or "Arrows  Choose     Enter  Select     Esc  Cancel"
  elseif s.stage=="error" then
    text("Connection ended",16,46,"RED")
    text(s.error,16,77)
    hint=s.pad and "A  Try again       B  Cancel" or "Enter  Try again       Esc  Cancel"
  elseif s.stage=="connecting" then
    text("Connecting...",16,65)
  else
    local typing=s.stage=="code"
    text(typing and "Enter your friend's code" or (s.choice==1 and "Your room code" or "Looking for your friend..."),16,32)
    local code=s.code..string.rep("-",12-#s.code)
    for i=0,2 do
      box(16+i*82,53,76,23,.82,.90,.92)
      for j=1,4 do
        local k=i*4+j
        text(code:sub(k,k),15+i*82+14*j,56,"BLUE")
      end
    end
    if typing then
      for i=0,31 do
        local x,y=20+(i%8)*30,80+math.floor(i/8)*19
        if s.pad and s.cursor==i then box(x,y,22,18,.61,.84,.86) end
        text(alphabet:sub(i+1,i+1),x+7,y+1)
      end
      hint=s.pad and "A  Add     X  Delete     Start  Join     B  Back" or "Backspace  Delete    Enter  Join    Esc  Back"
    elseif s.choice==1 then
      text("Share only with your friend.",16,90)
      local remaining=math.max(0,600-math.floor(love.timer.getTime()-s.started))
      text(("Waiting for a guest...  %d:%02d"):format(math.floor(remaining/60),remaining%60),16,114,"BLUE")
    else
      text("Check that your friend is still hosting.",16,96)
    end
  end
  text(hint,12,161,"NORMAL",true)
  g.pop()
end

return function(mod,connect,trade)
  local game,s
  mod.events:on("game.ready",function(ev) game=ev.game end)

  local function close()
    s.fallback=nil
    if s.motion then
      if s.motion.trade and s.motion.trade.stage then s.motion.trade.close() end
      s.motion.close()
      s.motion=nil
    end
  end
  local function clear()
    close()
    s=nil
    game.kantoUnion=nil
  end
  local function resume(admit)
    s.vm:setPc(admit and "g3:081bba94" or "g3:081bb82f")
    s.done()
    game.input:reset()
    if admit then s.stage="enter";s.code="" else clear() end
  end
  local function fail(message)
    close()
    s.stage,s.error="error",message
  end
  local function start()
    if not game.kantoUnionAddress then return fail(errors.missing) end
    s.privacy,s.stage=1,"privacy"
  end
  local function openRoom()
    s.motion=connect(game,s.choice,s.code,s.privacy==2)
    s.stage,s.started,s.error="connecting",love.timer.getTime(),nil
  end
  local function modal()
    return s and s.stage~="enter" and s.stage~="inside"
  end
  mod.hooks:wrap("script.command",function(next,ctx,op,row)
    local vm=ctx.runner
    if op=="specialvar" and row[2]==362 and vm.ctx.pc.listKey=="g3:081bba04" and game and not s then
      return Natives.yieldHost(vm.ctx,vm.adapters,function(done)
        game.input:reset()
        s={stage="menu",choice=1,cursor=0,code="",session=game.session,vm=vm,done=done}
        game.kantoUnion=s
      end)
    end
    return next(ctx,op,row)
  end,1000)

  local function drop()
    s.lost,s.fallback=true,nil
    Client.disconnect()
    Union.despawnAll()
    Union.players,Union.memberIds={},{}
  end
  -- The bridge withholds admission and relay inputs until both players opt in.
  -- A dropped direct link can also interrupt a running battle.
  local function fallback(m)
    if m.path~="ask" and m.path~="waiting" then
      s.fallback=nil
      return false
    end
    if not s.fallback then
      game.input:reset()
      if m.trade and m.trade.match then m.trade.match.resetInput() end
      s.fallback,s.pick=m.path,2
    end
    return true
  end
  local function press(k,pad)
    s.pad=pad
    local back=k=="escape" or (pad and k=="b")
    local ok=k=="return" or k=="kpenter" or (pad and k=="a")
    if s.fallback then
      if back or k=="backspace" or ok and s.fallback=="ask" and s.pick==2 then
        Client.sendRaw({type="kanto_relay",accept=false})
        if s.stage=="inside" then drop() else close();s.stage="menu" end
      elseif s.fallback=="ask" then
        if k=="up" or k=="down" or k=="w" or k=="s" or k=="dpup" or k=="dpdown" then
          s.pick=3-s.pick
        elseif ok and s.pick==1 then
          Client.sendRaw({type="kanto_relay",accept=true})
          s.fallback="waiting"
        end
      end
      return
    elseif s.stage=="privacy" then
      if back or k=="backspace" then s.stage=s.choice==2 and "code" or "menu"
      elseif k=="up" or k=="down" or k=="dpup" or k=="dpdown" or k=="w" or k=="s" then
        s.privacy=3-s.privacy
      elseif ok or k=="z" or k=="space" then openRoom() end
    elseif s.stage=="code" then
      if back then s.stage="menu";return end
      if k=="backspace" or (pad and k=="x") then s.code=s.code:sub(1,-2);return end
      if k=="return" or k=="kpenter" or k=="start" then
        if #s.code==12 then start() end
        return
      end
      local delta=({dpup=-8,dpdown=8,dpleft=-1,dpright=1})[k]
      if delta then s.cursor=(s.cursor+delta)%32;return end
      local ch=pad and (ok and alphabet:sub(s.cursor+1,s.cursor+1) or "") or k:upper()
      if #ch==1 and #s.code<12 and alphabet:find(ch,1,true) then s.code=s.code..ch end
    elseif back or k=="backspace" then
      if s.stage=="connecting" or s.stage=="waiting" or s.stage=="checking" then close();s.stage="menu"
      else resume(false) end
    elseif s.stage=="menu" then
      if k=="up" or k=="dpup" or k=="w" then s.choice=(s.choice+1)%3+1
      elseif k=="down" or k=="dpdown" or k=="s" then s.choice=s.choice%3+1
      elseif ok or k=="z" or k=="space" then
        if s.choice==1 then start()
        elseif s.choice==2 then s.code="";s.stage="code"
        else resume(false) end
      end
    elseif s.stage=="error" and (ok or k=="z" or k=="space") then
      s.stage=s.choice==2 and "code" or "menu"
    end
  end
  for _,device in ipairs({"key","gamepad"}) do
    mod.hooks:wrap("input."..device,function(next,gam,event)
      if s and s.fallback then
        if event.phase=="pressed" then press(event.key or event.button,device=="gamepad") end
        return true
      end
      local t=s and s.motion and s.motion.trade
      if t and t.stage then
        if t.stage=="battle" then
          t.match.input(event,device=="gamepad")
        elseif event.phase=="pressed" then t.press(event.key or event.button,device=="gamepad") end
        return true
      end
      if not modal() then return next(gam,event) end
      if event.phase=="pressed" then press(event.key or event.button,device=="gamepad") end
      return true
    end,2000)
  end
  mod.hooks:wrap("core.update",function(next,gam,dt)
    local result=next(gam,dt)
    if not s then return result end
    local m=s.motion
    if gam.session~=s.session then clear()
    elseif s.stage=="recovery" then
      s.lost=errors[m.status] or not Link.online()
      m.trade.pump(dt)
      if not m.trade.stage then resume(false) end
    elseif modal() and m then
      if errors[m.status] then fail(errors[m.status])
      elseif Client.state()=="error" or Client.state()=="reconnecting" then fail(errors.failed)
      elseif fallback(m) or m.path=="checking" then s.stage="checking"
      elseif m.status=="matched" and Link.adapterConnected() then
        if m.peerPending or s.session.modData.kantoPendingTrade then
          s.stage="recovery"
          m.trade=trade(game,s)
          m.trade.recover()
        else resume(true) end
      elseif s.stage=="connecting" and love.timer.getTime()-s.started>15 then fail(errors.failed)
      elseif m.status=="waiting" then s.stage="waiting";s.code=m.code end
    elseif not modal() then
      if Union.onUnionRoomMap() and Union.isActive() then
        s.stage="inside"
        if not m.trade then m.trade=trade(game,s) end
        if not s.lost then
          if errors[m.status] or not Link.online() then
            drop()
          elseif (not m.trade.stage or m.trade.challenge) and fallback(m) then
            return result
          elseif Union.state=="main" or m.serial>0 then
            m.record,m.display=m.update()
          end
        end
        m.trade.pump(dt)
      elseif not Warp.isBusy() and (s.stage=="inside" or not s.vm:isRunning()) then clear() end
    end
    return result
  end,1000)
  mod.hooks:wrap("render.hud",function(next,gam,v)
    next(gam,v)
    if not s and gam.session and gam.session.modData and gam.session.modData.kantoPendingTrade and
        gam.phase=="field" then
      g.push("all");g.origin();g.setColor(.08,.16,.24,.9);g.rectangle("fill",0,0,v.width,20)
      Font.draw("Trade pending. Rejoin your friend in the Union Room.",6,2,{colors=Font.COLOR.WHITE,small=true})
      g.pop()
    end
    if modal() or (s and s.fallback) or (s and s.motion and s.motion.trade and s.motion.trade.stage) then draw(s,v)
    elseif s and s.stage=="inside" and (s.lost or not s.motion.receivedAt) then
      local label=s.lost and "Disconnected. Leave by the south door." or "Waiting for your friend to enter..."
      g.push("all");g.origin();g.setColor(.08,.16,.24,.9);g.rectangle("fill",0,0,v.width,20)
      Font.draw(label,6,2,{colors=Font.COLOR.WHITE,small=true})
      g.pop()
    end
  end,2000)
end
