-- The display runs a second, silent battle. Save mutable tables by identity:
-- actors, attacks and abilities refer to each other, including through closures.
-- Never rewind the independent simulation used to check results and play audio.
local function snapshot(s)
  local w=s.world
  local seen={[w.library]=true,[w.rules]=true,[w.metronomePool]=true,
    [s.hud]=true,[s.ground.passable]=true,[w.mistyStats]=true,[w.oContactMoves]=true}
  local rows={}
  local function visit(t)
    if type(t)~="table" or seen[t] then return end
    seen[t]=true
    local old={}
    rows[#rows+1]={t,old}
    for k,v in pairs(t) do
      old[k]=v
      visit(k)
      visit(v)
    end
  end
  visit(s)
  local terrain=s.surfaces.rng:getState()
  local visuals=s.vfx.rng and s.vfx.rng:getState()
  return function()
    for _,row in ipairs(rows) do
      local t,old=row[1],row[2]
      for k in pairs(t) do if old[k]==nil then t[k]=nil end end
      for k,v in pairs(old) do t[k]=v end
    end
    s.surfaces.rng:setState(terrain)
    if visuals then s.vfx.rng:setState(visuals) end
  end
end

local function step(s,commands)
  local winner,reason=s.tick(commands,true)
  if not winner then winner,reason=s.tick(commands,false) end
  return winner,reason
end

-- Continue held controls, including a sustained concede button. Even a
-- predicted forfeit cannot end a match until the received samples agree.
local function hold(keys)
  local held=math.floor(tonumber(keys:sub(11),16)/32)%2==1
  return keys:sub(1,8).."0"..keys:sub(10,10)..(held and "20" or "00")
end

return function(m,shadow,Controls,checkpoint)
  local seat=m.seat
  local frames={}
  local last="7f7f7f7f0000"
  local r={through=180,count=0,deepest=0,peak=0}
  function r.confirm(n,keys,commands)
    last=keys
    local frame=frames[n]
    if frame and frame.keys~=keys then
      r.count=r.count+1
      r.deepest=math.max(r.deepest,r.through-n+1)
      frame.restore()
      for i=n,r.through do frames[i]=nil end
      r.through=n-1
      frame=nil
    end
    if not frame then
      local winner,reason=step(shadow,commands)
      r.through=n
      frame={winner=winner,reason=reason,digest=checkpoint(shadow,n*2)}
    end
    frames[n]=nil
    return frame.winner==m.winner and frame.reason==m.reason and
      frame.digest==checkpoint(m.state,n*2)
  end
  function r.predict(played,sent,pending,remote)
    for n=r.through+1,math.min(sent,played+m.window) do
      local prev=frames[n-1]
      if prev and prev.winner then break end
      local keys=remote[n] or hold(prev and prev.keys or last)
      local commands={}
      commands[seat],commands[3-seat]=pending[n],Controls.decode(keys)
      local frame={keys=keys,restore=snapshot(shadow)}
      frame.winner,frame.reason=step(shadow,commands)
      frame.digest=checkpoint(shadow,n*2)
      frames[n]=frame
      r.through=n
    end
    r.peak=math.max(r.peak,r.through-played)
  end
  return r
end
