-- Lockstep over the private room. Neither trainer can send a position, hit,
-- damage amount or winner. Progress waits for both input samples.
local Client=require("src.online.Client")
local function hash(str)
  return love.data.encode("string","hex",love.data.hash("sha256",str))
end
local function checkpoint(s,tick)
  local w=s.world
  local fields={tick,w.rngState,w.nextAttack,#w.projectiles}
  for i,a in ipairs(w.actors) do
    local side=s.sides[i]
    fields[#fields+1]=("%d %d %d %d %d %d %d %s"):format(side.slot,side.selected or 0,
      a.species,a.hp,a.x*8,a.y*8,a.stamina*10,a.attack and a.attack.key or "-")
    if side.kit then
      fields[#fields+1]=table.concat(side.kit,",").."/"..side.index.."/"..side.itemReady
    end
    for _,mon in ipairs(side.team) do fields[#fields+1]=mon.hp end
  end
  return hash(table.concat(fields,":"))
end

return function(Team,Controls,newBattle,rollback,render)
  local Match={pack=Team.pack}
  function Match.new(game,roomSeat,id,mine,theirs,name,send,flags)
    assert(flags:match("^[01][01][01]$"))
    local rules={trainer=flags:sub(1,1)=="1",held=flags:sub(2,2)=="1",equalize=flags:sub(3)=="1"}
    -- Host and guest are lobby roles only. Both peers draw combat sides
    -- from the same challenge and parties, independent of who opened the room.
    local a,b=hash(mine),hash(theirs)
    local first=a<b or a==b and roomSeat==1
    local key=hash(id..flags..(first and a..b or b..a))
    if tonumber(key:sub(-1),16)%2==1 then first=not first end
    local seat=first and 1 or 2
    local ordered=first and {mine,theirs} or {theirs,mine}
    local function readTeams()
      return {Team.read(ordered[1],rules),Team.read(ordered[2],rules)}
    end
    local teams=readTeams()
    local seed=tonumber(key:sub(1,7),16)+1
    local s=newBattle(teams,seat,seed,false,rules)
    local input,sample=Controls.new(game)
    local m={state=s,roomSeat=roomSeat,seat=seat,names={},tick=0,digest=key,delay=0}
    m.names[seat],m.names[3-seat]=game.session.name,name
    -- Mimic adds recipes to the shared library. Keep that match on local
    -- pose prediction until borrowed recipes are scoped per simulation.
    local canReplay=true
    for _,team in ipairs(teams) do
      for _,mon in ipairs(team) do
        for _,move in pairs(mon.unionMoves) do
          if move:match(":MOVE_MIMIC$") then canReplay=false end
        end
      end
    end
    if canReplay then
      m.display=newBattle(readTeams(),seat,seed,true,rules)
      m.rollback=rollback(m,m.display,Controls,checkpoint)
    end
    local present=render(m,game)
    local function useConfirmed(reason)
      print("Union prediction reset",reason)
      m.display.hud:close()
      m.display,m.rollback=nil,nil
      present=render(m,game)
    end
    function m.resetInput()
      input,sample=Controls.new(game)
    end
    function m.input(event,pad)
      if event.phase=="pressed" or event.phase=="axis" and math.abs(event.value)>.3 then m.pad=pad end
      input(event,pad)
    end
    local sent,played,received=0,0,0
    local maxLead,history=22,48
    local localKeys,remoteKeys,pending={},{},{}
    local checks,peerChecks={},{}
    local elapsed,playTime=0,0
    -- Compare proposals at the same tick, even when the peer is ahead.
    -- Allow a second for delivery. Late reports never stall simulation.
    local agreed,nextReport,clean={},120,0
    local late,total,stalls,tuning=0,0,0,0
    m.buffer,m.window=0,4
    local function proposal()
      local link=m.link or {}
      local rtt,loss=link.rtt or -1,link.loss or 0
      local delay=rtt>=170 and 3 or rtt>=100 and 2 or rtt>=50 and 1 or 0
      -- A paced relay slot can add nearly eight frames to a one-way trip.
      -- Extend the silent replay horizon without adding more input delay.
      if not link.direct then
        delay=(rtt>=260 or stalls>total*.2 or loss>=5) and 5 or 4
      end
      -- Count actual missing inputs, including bursts and relay batching.
      local ratio=late/math.max(1,total)
      late,total,stalls=0,0,0
      local gaps=ratio>.5 and 3 or ratio>.2 and 2 or ratio>.05 and 1 or 0
      return math.max(delay,gaps,loss>=8 and 3 or loss>=3 and 2 or 0)
    end
    local function verify(n,digest,tier,own,peer)
      if peer[n] then
        if digest~=peer[n].digest then m.failed=true end
        agreed[n]=math.max(tier,peer[n].tier)
        peer[n]=nil
      else own[n]={digest=digest,tier=tier} end
    end
    local function tune()
      while nextReport+120<=m.tick and agreed[nextReport] do
        local tier=agreed[nextReport]
        agreed[nextReport]=nil
        nextReport=nextReport+120
        clean=tier<tuning and clean+1 or 0
        if m.tick<=360 then tuning=tier
        elseif tier>tuning then tuning=tuning+1
        elseif clean>=3 then tuning=tuning-1;clean=0 end
        m.buffer=tuning==4 and 2 or math.min(3,tuning)
        m.window=({4,6,8,8,12,16})[tuning+1]
        maxLead=tuning>=4 and 30 or 22
      end
    end
    function m.receive(op,data)
      if op=="check" then
        local n=tonumber(data:sub(1,8),16)
        if n%120~=0 or math.abs(n-m.tick)>600 then m.failed=true;return end
        verify(n,data:sub(9,72),tonumber(data:sub(73)),peerChecks,checks)
      elseif op=="result" then m.peerResult=data end
    end
    local skew=0
    local function receive(p)
      if not p or p.id~=id then return end
      local previous=received
      for offset=1,#p.keys,12 do
        local n=p.first+(offset-1)/12
        if n==received+1 and n<=played+64 then
          remoteKeys[n]=p.keys:sub(offset,offset+11)
          received=n
        end
      end
      -- Estimate frame advantage from the gap at both ends. No wall clock
      -- comparison or host clock. Only fresh input windows update the filter.
      if p.ack and received>previous and p.ack<=sent and p.ack>0 then
        local delta=(sent-received-(received-p.ack))*.5
        skew=skew*.9+math.max(-12,math.min(12,delta))*.1
        m.skew=skew
      end
    end
    local published=0
    local function publish()
      published=sent
      local first=math.max(1,sent-history+1)
      Client.sendRaw({type="kanto_inputs",inputs={id=id,ack=received,first=first,keys=table.concat(localKeys,"",first,sent)}})
    end
    function m.update(dt,p)
      receive(p)
      dt=math.min(.1,dt)
      m.delay=m.delay+dt
      if not m.result then
        local rate=math.abs(skew)<1 and 1 or 1-math.max(-.04,math.min(.04,skew*.01))
        elapsed=math.min(.1,elapsed+dt*rate)
        if sent>0 and received==0 then elapsed=0 end
        -- The loopback bridge takes the newest overlapping window at
        -- each network send. Never queue obsolete snapshots behind taps.
        while elapsed>=1/60 and sent<played+maxLead and (sent==0 or received>0) do
          elapsed=elapsed-1/60
          sent=sent+1
          total=total+1
          if sent-received>5 then late=late+1 end
          if sent-received>14 then stalls=stalls+1 end
          localKeys[sent-history]=nil
          localKeys[sent]=sample()
          pending[sent]=Controls.decode(localKeys[sent])
          if localKeys[sent]~=localKeys[sent-1] then
            local slot=pending[sent].slot
            if slot and sent>180 then m.pressed(slot) end
          end
        end
        if sent>published then publish() end
        -- Pace batches across frames. Catch up after jitter without
        -- spending an entire quarter-second of combat in one frame.
        playTime=math.min(.1,playTime+dt)
        local budget=math.floor(playTime*60)
        tune()
        local target=math.max(played,sent-m.buffer)
        local backlog=math.min(target,received)-played
        if backlog>4 then budget=math.max(budget,math.min(6,backlog-3)) end
        for _=1,budget do
          local n=played+1
          if n>target or not (remoteKeys[n] and localKeys[n]) then break end
          local commands={}
          commands[seat]=pending[n]
          pending[n]=nil
          local peer=remoteKeys[n]
          commands[3-seat]=Controls.decode(peer)
          remoteKeys[n]=nil
          played=n
          playTime=math.max(0,playTime-1/60)
          for substep=1,2 do
            m.tick=m.tick+1
            m.delay=0
            if m.tick>360 then m.winner,m.reason=s.tick(commands,substep==1) end
            if m.tick%120==0 then
              local digest,tier=checkpoint(s,m.tick),proposal()
              verify(m.tick,digest,tier,checks,peerChecks)
              send("check",id,("%08x"):format(m.tick)..digest..tier)
            end
            if m.winner then
              if published<played then publish() end
              m.result=hash(key..checkpoint(s,m.tick)..m.winner..m.reason)
              send("result",id,m.result)
              break
            end
          end
          if m.rollback and n>180 then
            local ok,match=pcall(m.rollback.confirm,n,peer,commands)
            if not ok or not match then useConfirmed(ok and "state divergence" or match) end
          end
          if m.result then break end
        end
      end
      m.preview=nil
      if not m.result and m.tick>=360 then
        local target=sent-m.buffer
        if m.rollback then
          local ok,why=pcall(m.rollback.predict,played,target,pending,remoteKeys)
          if not ok then useConfirmed(why) end
        end
        local through=m.rollback and m.rollback.through or played
        if through<target then m.preview=(m.display or s).predict(pending,through+1,target) end
      end
      present(dt)
      local shown=m.display or s
      if shown.vfx then shown.vfx:present(dt) end
      s.audio:update(dt)
      if m.result and m.peerResult and m.result~=m.peerResult then m.failed=true end
      if m.failed then return "Battle out of sync.","No result. Your party is unchanged." end
      if m.delay>8 then return "Battle timed out.","No result. Your party is unchanged." end
      if m.result and m.peerResult then
        return m.winner==0 and "Draw!" or m.winner==seat and "You won!" or name.." won!",
          m.reason=="forfeit" and "Match conceded. Party unchanged." or "Battle over. Party unchanged."
      end
    end
    function m.close()
      if m.display then m.display.hud:close() end
      s.audio:close()
      s.hud:close()
      Client.sendRaw({type="kanto_inputs"})
    end
    return m
  end
  return Match
end
