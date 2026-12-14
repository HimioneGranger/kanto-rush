-- The host records the decision. The guest saves the outgoing Pokemon in
-- escrow before acknowledging readiness. A later room can finish the exchange
-- using the original save's receipt, even with the seats reversed.
local Client=require("src.online.Client")
local Union=require("src.core.game3.link.union_room")
local Player=require("src.core.game3.player")
local Hud=require("src.ui.game3.hud")
local Stack=require("src.ui.game3.stack")
local layer="kanto_private_trade"
local function hash(text)
  return love.data.encode("string","hex",love.data.hash("sha256",text))
end

return function(Offer,draw,Match)
  return function(game,s)
    local session=game.session
    local md,party=session.modData,session.party
    local host,motion=s.choice==1,s.motion
    local count,seen,recent=0,{},{}
    local t={party=party}
    local tx
    local function send(op,id,data)
      if not s.lost then
        Client.sendRaw({type="kanto_trade",trade={op=op,id=id,data=data or ""}})
      end
    end
    local function show(stage,cursor)
      game.input:reset()
      if not Stack.has(layer) then Stack.push(layer,t,{isMenu=true}) end
      t.stage,t.cursor,t.error=stage,cursor or 1,nil
      t.since=love.timer.getTime()
    end
    local function endMatch()
      t.fieldViewOptions=nil
      if t.match then t.match.close();t.match=nil end
      t.challenge=nil
    end
    function t.close()
      endMatch()
      Stack.pop(layer)
      game.input:reset()
      t.stage,t.mine,t.theirs,tx=nil,nil,nil,nil
      Union.partnerId=nil
    end
    local function notice(message,detail)
      endMatch()
      t.message,t.detail=message,detail
      tx=nil
      show("notice")
    end
    local function cancel(why)
      if tx then send("cancel",tx.id) end
      if t.challenge then notice(why or "Battle cancelled.","Your party is unchanged.")
      else notice(why or "Trade cancelled.","No Pokemon were exchanged.") end
    end

    -- Retry only the disk write, never the swap. Never publish a decision
    -- or acknowledge a trade until the active story slot has been written.
    local function persist(after)
      local ok,written=pcall(game.saveGame,game)
      if ok and written==true then
        t.retry=nil
        after()
      else
        t.retry=after
        show("retry")
      end
    end
    local function finish()
      notice("Trade complete!","Received "..t.received..". Game saved.")
    end
    local function lost()
      if t.retry then return end
      if t.challenge or t.stage=="rules" then
        notice("Your friend disconnected.","Battle cancelled. Party unchanged.")
      elseif md.kantoPendingTrade then
        notice("Trade pending.","Rejoin the same trainer to finish.")
      elseif t.stage=="recover" then
        notice("Your friend disconnected.","Rejoin to check the trade.")
      elseif t.stage=="receipt" then
        notice("Your trade was saved.","Rejoin if your friend needs to finish.")
      elseif tx or t.stage=="talk" then
        notice("Your friend disconnected.","No Pokemon were exchanged.")
      end
    end

    function t.talk(name,index)
      if t.stage then return end
      Union.toMain()
      Union.partnerId=index
      t.name,t.index=name,index
      show("talk")
    end
    local function invite(challenge)
      if md.kantoPendingTrade then return notice("Trade pending.","Rejoin your original trading partner.") end
      count=count+1
      tx={id=hash(motion.seed..":"..count)}
      t.challenge=challenge
      tx.rules=challenge and t.rules or nil
      send(challenge and "challenge" or "invite",tx.id,tx.rules)
      show("invite")
    end
    local function shareTeam()
      local ok,text=pcall(Match.pack,session)
      if not ok then return cancel("Check your party.") end
      tx.team=text
      send("team",tx.id,text)
      show("sync")
    end
    local function battleEvent(op,data)
      if op=="join" and t.stage=="invite" then
        if data~=tx.rules then return cancel("Battle rules did not match.") end
        shareTeam()
      elseif op=="team" and t.stage=="sync" and not t.match then
        local ok,match=pcall(Match.new,game,s.choice,tx.id,tx.team,data,t.name,send,tx.rules)
        if not ok then
          print("Union battle setup failed",match)
          return cancel("Could not load teams.")
        end
        t.match=match
        match.link=motion
        send("start",tx.id,match.digest)
      elseif op=="start" and t.stage=="sync" and t.match then
        if data~=t.match.digest then return cancel("Teams did not match.") end
        t.fieldViewOptions=function(w,h)return t.match.fieldViewOptions(w,h)end
        show("battle")
      elseif t.stage=="battle" then t.match.receive(op,data) end
    end
    local function review()
      if not (tx.mine and tx.theirs) then return show("waiting") end
      local a,b=hash(tx.mine),hash(tx.theirs)
      tx.digest=hash(tx.id..(host and a..b or b..a))
      show("review",2)
    end
    local function choose()
      local text,why=Offer.pack(session,t.cursor)
      if not text then t.error=why;return end
      tx.mine,tx.slot=text,t.cursor
      t.mine=party[t.cursor]
      send("offer",tx.id,text)
      review()
    end
    local function unchanged()
      return party[tx.slot]==t.mine and Offer.pack(session,tx.slot)==tx.mine
    end

    local function backup()
      local ok,written=pcall(game.backupUnionTrade,game)
      if ok and written==true then return true end
      cancel("Save backup failed.")
      return false
    end
    local function prepare()
      if not host or not tx.yes or not tx.peerYes or t.stage~="confirmed" then return end
      if not unchanged() then return cancel("Your party changed.") end
      if not backup() then return end
      -- Save an abort receipt first. A crash before the replacement save
      -- then has an unambiguous outcome. Only the hashes go to the guest.
      tx.abort=hash(motion.seed.."abort"..tx.digest)
      tx.commit=hash(motion.seed.."commit"..tx.digest)
      md.kantoTradeReceipts=md.kantoTradeReceipts or {}
      md.kantoTradeReceipts[tx.id]={op="abort",proof=tx.abort}
      persist(function()
        show("preparing")
        if s.lost then return lost() end
        send("prepare",tx.id,hash(tx.abort)..hash(tx.commit))
      end)
    end
    local function escrow(data)
      if not unchanged() then return cancel("Your party changed.") end
      if not backup() then return end
      md.kantoPendingTrade={id=tx.id,abort=data:sub(1,64),commit=data:sub(65),
        slot=tx.slot,sent=table.remove(party,tx.slot),incoming=tx.theirs}
      persist(function()
        show("pending")
        if s.lost then return lost() end
        send("ready",tx.id,tx.digest)
      end)
    end
    local function commit()
      if not unchanged() then
        send("abort",tx.id,tx.abort)
        return notice("Your party changed.","Trade cancelled.")
      end
      local mon=Offer.swap(session,tx.slot,tx.bundle)
      t.received=mon.name
      md.kantoTradeReceipts[tx.id]={op="commit",proof=tx.commit}
      persist(function()
        show("receipt")
        if s.lost then return lost() end
        send("commit",tx.id,tx.commit)
      end)
    end
    local function settle(p,op,proof)
      if hash(proof)~=p[op] then return end
      if #party>=6 then return notice("Trade pending.","Make party space, then rejoin.") end
      local bundle,why
      if op=="commit" then
        bundle,why=Offer.read(p.incoming,session)
        if not bundle then return notice("Trade pending.",why) end
      end
      local slot=math.min(p.slot,#party+1)
      table.insert(party,slot,p.sent)
      if bundle then t.received=Offer.swap(session,slot,bundle).name end
      md.kantoPendingTrade=nil
      persist(function()
        send("saved",p.id,hash(proof))
        if bundle then finish() else notice("Trade cancelled.","Your Pokemon is back. Game saved.") end
      end)
    end

    local function receive(e)
      local id,op,data=e.id,e.op,e.data
      local receipt=(md.kantoTradeReceipts or {})[id]
      local pending=md.kantoPendingTrade
      if op=="saved" then
        if receipt and hash(receipt.proof)==data then
          md.kantoTradeReceipts[id]=nil
          if tx and tx.id==id and t.stage=="receipt" then finish()
          elseif t.stage=="recover" and id==motion.peerPending then
            notice("Trade resolved.","Your friend has saved the result.")
          end
        end
        return
      elseif op=="commit" or op=="abort" then
        if pending and pending.id==id then settle(pending,op,data) end
        return
      elseif s.stage=="recovery" then return
      elseif op=="invite" or op=="challenge" then
        if seen[id] or receipt then return end
        if #recent>=128 then seen[table.remove(recent,1)]=nil end
        recent[#recent+1]=id
        seen[id]=true
        -- Crossed invitations always use the host's request.
        local crossed=t.stage=="invite" and not host
        if pending or (not crossed and (t.stage or Hud.busy() or Player.moving or Union.state~="main")) then
          return send("cancel",id)
        end
        local peer=Union.playerAt(12-s.choice)
        if not peer then return send("cancel",id) end
        t.name=peer.name
        t.challenge=op=="challenge"
        t.rules=t.challenge and data or nil
        tx={id=id,rules=t.rules}
        show("request",2)
        return
      end
      if not tx or id~=tx.id then return end
      if op=="cancel" and not pending and t.stage~="receipt" then
        if t.challenge then notice("Battle cancelled.","Your party is unchanged.")
        else notice("Trade cancelled.","No Pokemon were exchanged.") end
      elseif t.challenge then battleEvent(op,data)
      elseif op=="accept" and t.stage=="invite" then
        show("party")
      elseif op=="offer" and not tx.theirs and (t.stage=="party" or t.stage=="waiting") then
        local bundle,why=Offer.read(data,session)
        if not bundle then return cancel(why) end
        tx.theirs,tx.bundle,t.theirs=data,bundle,bundle.mon
        if tx.mine then review() end
      elseif op=="confirm" and (t.stage=="review" or t.stage=="confirmed") then
        if data~=tx.digest then return cancel("Offers do not match.") end
        tx.peerYes=true
        prepare()
      elseif op=="prepare" and not host and t.stage=="confirmed" and tx.peerYes then
        escrow(data)
      elseif op=="ready" and host and t.stage=="preparing" and data==tx.digest then
        commit()
      end
    end

    -- Escrow may leave the guest with only one usable Pokemon. Recover at
    -- the desk, before the native two-member requirement for plaza entry.
    function t.recover()
      show("recover")
      if md.kantoPendingTrade and not motion.peerPending then return end
      local receipt=(md.kantoTradeReceipts or {})[motion.peerPending]
      if receipt and not md.kantoPendingTrade then
        send(receipt.op,motion.peerPending,receipt.proof)
      else
        notice("No matching receipt.","Rejoin the original trading partner.")
      end
    end

    -- The HUD also calls update on its top layer. Only the room pumps this clock.
    function t.pump(dt)
      if s.lost then
        if not t.disconnected then t.disconnected=true;lost() end
        return
      end
      if t.retry then return end
      while #motion.events>0 and not t.retry do receive(table.remove(motion.events,1)) end
      if not t.stage then return end
      if t.stage=="battle" then
        local title,detail=t.match.update(dt,motion.inputs)
        if title then
          if not t.match.result or t.match.failed then send("cancel",tx.id) end
          notice(title,detail)
        end
        return
      end
      local elapsed=love.timer.getTime()-t.since
      if t.stage=="recover" and elapsed>15 then
        notice("Trade pending.","Rejoin the original trading partner.")
      elseif tx and elapsed>90 then
        if t.stage=="receipt" or t.stage=="pending" then lost()
        else cancel(t.challenge and "Battle timed out." or "Trade timed out.") end
      end
    end

    function t.press(k,pad)
      t.pad=pad
      local back=k=="escape" or k=="backspace" or (pad and k=="b")
      local ok=k=="return" or k=="kpenter" or k=="space" or k=="z" or (pad and k=="a")
      local stage=t.stage
      if stage=="retry" then
        if ok then persist(t.retry) end
        return
      end
      if stage=="notice" then if ok or back then t.close() end;return end
      if stage=="preparing" or stage=="pending" or stage=="receipt" or stage=="recover" then return end
      if back then
        if stage=="rules" then show("talk",3)
        elseif stage=="talk" then t.close() else cancel() end
        return
      end
      local n=({talk=4,rules=4,request=2,party=#party,review=2})[stage]
      if not n then return end
      local delta=({up=-1,down=1,left=-1,right=1,dpup=-1,dpdown=1,dpleft=-1,dpright=1,
        w=-1,s=1,a=-1,d=1})[k]
      if stage=="rules" then
        local i=t.cursor
        local horizontal=k=="left" or k=="right" or k=="dpleft" or k=="dpright" or k=="a" or k=="d"
        if i<=3 and (horizontal or ok) then
          local value=t.rules:sub(i,i)=="1" and "0" or "1"
          t.rules=t.rules:sub(1,i-1)..value..t.rules:sub(i+1)
          return
        elseif ok then return invite(true)
        elseif horizontal then return end
      end
      if delta and not ok then t.cursor=(t.cursor-1+delta)%n+1;t.error=nil;return end
      if not ok then return end
      if stage=="talk" then
        if t.cursor==1 then
          t.close()
          Union.partnerId=t.index
          Union.printAndExit(t.name.." is here!",t.index)
        elseif t.cursor==2 then invite(false)
        elseif t.cursor==3 then
          t.rules="010" -- Trainer kit, held items, level equalization.
          show("rules")
        else t.close() end
      elseif stage=="party" then choose()
      elseif t.cursor==2 then cancel()
      elseif stage=="request" then
        if t.challenge then send("join",tx.id,tx.rules);shareTeam()
        else send("accept",tx.id);show("party") end
      elseif stage=="review" then
        tx.yes=true
        send("confirm",tx.id,tx.digest)
        show("confirmed")
        prepare()
      end
    end
    function t.render(...) return draw(t,...) end
    return t
  end
end
