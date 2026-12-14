-- Four signed axes, four held buttons and one-shot actions. Both players
-- consume the quantized values, including on the machine that sampled them.
local buttons={leftshoulder=1,rightshoulder=2,triggerleft=3,triggerright=4}
local keys={["1"]="leftshoulder",["2"]="rightshoulder",["3"]="triggerleft",["4"]="triggerright",
  x="x",z="dpup",c="dpdown",space="a",tab="y",["["]="dpleft",["]"]="dpright",q="rightstick",r="back"}
local function axis(v)
  return math.floor(math.min(1,math.max(-1,v))*127+127.5)
end
local C={}
function C.new(game)
  local held,edges,axes={},{},{}
  local function input(event,pad)
    local k,phase=event.key or event.button,event.phase
    if phase=="axis" then
      axes[event.axis]=event.value
      if not game.input.triggerAxis then return end
      k,phase=game.input:triggerAxis(event.axis,event.value)
      if not k or not phase then return end
    end
    if not pad then k=keys[k] or "key_"..k end
    if not k then return end
    local pressed=phase=="pressed"
    if pressed and not held[k] then edges[k]=true end
    held[k]=pressed
  end
  local function down(k)return held["key_"..k] and 1 or 0 end
  local function sample()
    -- High two bits carry one kit action. Use takes priority over cycling.
    local item=edges.x and 3 or edges.dpup and 1 or edges.dpdown and 2 or 0
    local flags=item*64+(edges.a and 1 or 0)+(edges.rightstick and 2 or 0)+(edges.y and 4 or 0)
      +(edges.dpleft and 8 or 0)+(edges.dpright and 16 or 0)+(held.back and 32 or 0)
    local moves=0
    for button,i in pairs(buttons) do
      if held[button] then moves=moves+2^(i-1) end
      if edges[button] then moves=moves+2^(i+3) end
    end
    edges={}
    return ("%02x%02x%02x%02x%02x%02x"):format(
      axis((axes.leftx or 0)+down("d")-down("a")+down("right")-down("left")),
      axis((axes.lefty or 0)+down("s")-down("w")+down("down")-down("up")),
      axis((axes.rightx or 0)+down("l")-down("j")),axis((axes.righty or 0)+down("k")-down("i")),
      moves,flags)
  end
  return input,sample
end
function C.decode(text)
  local function byte(n)return tonumber(text:sub(2*n-1,2*n),16)end
  local function stick(n)
    local x,y=(byte(n)-127)/127,(byte(n+1)-127)/127
    if x*x+y*y<.18^2 then return 0,0 end
    return x,y
  end
  local mx,my=stick(1)
  local ax,ay=stick(3)
  local moves,f=byte(5),byte(6)
  local function bit(v,n)return math.floor(v/2^n)%2==1 end
  local c={mx=mx,my=my,ax=ax,ay=ay,dodge=bit(f,0),lock=bit(f,1),swap=bit(f,2),
    cycle=(bit(f,4) and 1 or 0)-(bit(f,3) and 1 or 0),forfeit=bit(f,5),item=math.floor(f/64),held={}}
  for name,i in pairs(buttons) do
    c.held[name]=bit(moves,i-1)
    if bit(moves,i+3) then c.slot=math.min(c.slot or 4,i) end
  end
  return c
end
return C
