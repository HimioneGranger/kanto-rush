-- Exercise the shipped match loop offline. Both peers get the previous
-- input window at 60 Hz. Only one at a time reports degraded route quality.
local function verify()
  local links,checks,packets={},{},{}
  local client={}
  local sender=1
  function client.sendRaw(msg) packets[sender]=msg.inputs end
  package.loaded['src.online.Client']=client
  local root=love.filesystem.getSourceBaseDirectory().."/../runtime/mod/"
  local function mod(name) return dofile(root.."union_"..name..".lua") end
  -- No replay or combat needed to test sample pacing and negotiation.
  local function team()
    return {{hp=20,unionMoves={"001:MOVE_MIMIC"}}}
  end
  local function battle()
    local state={sides={},world={actors={},rngState=9,nextAttack=0,projectiles={}},audio={update=function()end}}
    for i=1,2 do
      state.sides[i]={team=team(),slot=1}
      state.world.actors[i]={hp=20,x=1,y=2,species=1,stamina=0}
    end
    function state.tick() end
    function state.predict() end
    return state
  end
  local function render() return function()end end
  local Match=mod('match')({read=team},mod('controls'),battle,nil,render)
  for i=1,2 do
    local function send(op,id,msg)
      assert(op=="check")
      checks[#checks+1]={3-i,op,msg}
    end
    links[i]=Match.new({session={name="T"}},i,"hi","x","x","T",send,"010")
    links[i].link={direct=true,rtt=5,loss=0}
  end
  local function advance(n)
    for _=1,n do
      local old={packets[1],packets[2]}
      for i,link in ipairs(links) do
        sender=i
        assert(not link.update(1/60,old[3-i]))
      end
      for _,check in ipairs(checks) do links[check[1]].receive(check[2],check[3]) end
      checks={}
      assert(links[1].tick==links[2].tick)
      assert(links[1].buffer==links[2].buffer and links[1].window==links[2].window)
    end
  end
  -- No extra delay on a clean link. Raise the buffer when the host sees
  -- gaps, drain only after sustained recovery, then test the guest's RTT.
  advance(240)
  assert(links[2].buffer==0 and links[2].window==4)
  links[1].link.loss=12
  advance(330)
  assert(links[2].buffer==3 and links[2].window==8)
  links[1].link.loss=0
  advance(120)
  assert(links[2].buffer==3)
  advance(570)
  assert(links[2].buffer==0 and links[2].window==4)
  links[2].link.rtt=120
  advance(270)
  assert(links[1].buffer==2 and links[1].window==8)
  links[2].link.direct=false
  advance(240)
  assert(links[1].buffer==2 and links[1].window==12)
  links[2].link.rtt=350
  advance(180)
  assert(links[1].buffer==3 and links[1].window==16)
  print("PASS symmetric buffer increase, recovery, asymmetric latency and relay pacing")
end
function love.load()
  local ok,why=xpcall(verify,debug.traceback)
  if not ok then print(why) end
  love.event.quit(ok and 0 or 1)
end
