local Stack=require("src.ui.game3.stack")
local UI=require("kanto_menu_layout")
local Map=require("src.core.game3.map")
local Schema=require("src.core.game3.save_schema_firered")
local g=love.graphics
local editorId="kanto_combat_lab"
local skills={"passive","wild","trainer","gym"}
local skillName={passive="Passive",wild="Wild",trainer="Trainer",gym="Boss"}
local function clamp(v,lo,hi) return math.max(lo,math.min(hi,v)) end

return function(game,makeRoster,maps,kernel,library,ground,view,startBattle,stopBattle)
  local L={}
  local sim,sizeScale=kernel.sim,kernel.combat_shapes.sizeScale
  local config,roster
  local page,at,side,slot,choices,choiceTitle
  local cursorX,cursorY,carry,camX,camY
  local axisX,axisY,held
  local repeatKey,repeatSource,repeatAfter
  local clock=0
  local stage,world
  local function go(dest,index)
    page,at=dest,index or 1
    repeatKey=nil
  end
  local function fit(f,x,y)
    local radius=world.rules.actor_defaults.ground_radius
    radius=radius*sizeScale(f.dex)
    if x<radius or y<radius or x>world.w-radius or y>world.h-radius then return false end
    if not stage.passable[math.floor(y/16)*stage.columns+math.floor(x/16)] or sim.wallTime(world,x,y,0,0,radius) then return false end
    for _,body in ipairs(world.solidBodies) do
      if (x-body.x)^2+(y-body.y)^2<(radius+body.r)^2 then return false end
    end
    for _,other in ipairs(config.fighters) do
      if f~=other and other.x and (x-other.x)^2+(y-other.y)^2<(radius+world.rules.actor_defaults.ground_radius*sizeScale(other.dex)+2)^2 then return false end
    end
    return true
  end
  local function place(f,x,y)
    roster.body(f.dex)
    if fit(f,x,y) then f.x,f.y=x,y;return end
    local best=math.huge
    for id in pairs(stage.passable) do
      local px,py=(id%stage.columns+.5)*16,(math.floor(id/stage.columns)+.5)*16
      local distance=(x-px)^2+(y-py)^2
      if distance<best and fit(f,px,py) then best,f.x,f.y=distance,px,py end
    end
    assert(best<math.huge,"Combat Lab has no clear starting position")
  end
  local function stageArena()
    world=sim.new(library)
    stage=assert(ground.stage(game,world,nil,sim))
    for _,f in ipairs(config.fighters) do f.x,f.y=nil,nil end
    local spawns={{9,12},{15,12},{17,9},{17,15}}
    for i,f in ipairs(config.fighters) do
      place(f,spawns[i][1]*16+8,spawns[i][2]*16+8)
    end
    cursorX,cursorY=config.fighters[1].x,config.fighters[1].y
    camX,camY=cursorX-120,cursorY-80
  end
  local function loadArena(delta)
    config.layout=(config.layout-1+delta)%#maps+1
    local start=maps.install(game,config.layout)
    if game.session then
      Map.load(nil,game,start.map,start)
    else
      local session=Schema.newGame({name="Red",rivalName="Blue",start=start})
      session.modData.kantoDojo=true
      session.combatLab=true
      game:_enterField(session,"combat_lab")
    end
  end
  local function editor()
    stopBattle()
    game.session.party={}
    L.editing=true
    held,axisX,axisY,carry={},0,0,nil
    go("setup")
    game.input:reset()
    Stack.push(editorId,L,{isMenu=true,fullscreen=function() return page~="place" end})
  end
  function L.open()
    config={layout=1,fighters={}}
    loadArena(0)
    roster=makeRoster()
    config.fighters={roster.new(4),roster.new()}
    stageArena()
    editor()
  end
  function L.reset() editor() end
  local function discard()
    L.editing=false
    if not roster then return end
    roster.close()
    config,roster,stage,world=nil,nil,nil,nil
  end
  Stack.onClear(discard)
  local function leave()
    Stack.pop(editorId)
    game:returnToTitle({skipIntro=true})
    game.input:reset()
  end
  local function begin()
    Stack.pop(editorId)
    L.editing=false
    startBattle(config,roster)
  end
  local function choose(title,options,current)
    choices,choiceTitle=options,title
    local index=1
    for i,v in ipairs(options) do if v.id==current then index=i end end
    L.parentRow=at
    go("choice",index)
  end
  local function rows()
    local result={}
    local function add(name,action,value)
      result[#result+1]={name=name,action=action,value=value}
    end
    if page=="setup" then
      add("Begin live combat",begin)
      add("Position fighters",function() go("place") end)
      add("Arena",function(delta) loadArena(delta or 1);stageArena() end,maps[config.layout].name)
      for i,f in ipairs(config.fighters) do
        local label=i==1 and "Player" or "Enemy "..(i-1)
        add(label,function() side=i;go("fighter") end,roster.species[tostring(f.dex)].name.."  Lv"..f.level)
      end
      if #config.fighters<4 then
        add("Add enemy",function()
          local f=roster.new()
          config.fighters[#config.fighters+1]=f
          place(f,config.fighters[1].x+80,config.fighters[1].y)
          side=#config.fighters;go("fighter")
        end)
      end
      add("Return to title",leave)
    elseif page=="fighter" then
      local f=config.fighters[side]
      add("Species",function() go("species",f.dex) end,roster.species[tostring(f.dex)].name)
      add("Level",function(delta) f.level=clamp(f.level+(delta or 1),1,100) end,tostring(f.level))
      add("Passive",function() choose("Passive",roster.abilities(f.dex),f.passive) end,roster.abilityName(f.passive))
      if side==1 then
        add("Held item",function() choose("Held item",roster.gear,f.item) end,roster.itemName(f.item))
      else
        add("AI",function(delta)
          for i,skill in ipairs(skills) do
            if f.skill==skill then
              f.skill=skills[(i-1+(delta or 1))%#skills+1]
              break
            end
          end
          if f.skill=="gym" then roster.fill(f,8)
          else for j=5,8 do f.moves[j]=nil end end
        end,skillName[f.skill])
      end
      for i=1,(side~=1 and f.skill=="gym" and 8 or 4) do
        add("Move "..i,function()
          slot=i;choose("Move "..i,roster.moveOptions(f.dex),f.moves[i] or false)
        end,roster.moveName(f.moves[i]))
      end
      if side~=1 then add("Remove enemy",function() table.remove(config.fighters,side);go("setup") end) end
      add("Done",function() go("setup",side+3) end)
    end
    return result
  end
  local function gridPage(delta)
    local p=(math.floor((at-1)/36)+delta)%math.ceil(251/36)
    at=math.min(251,p*36+(at-1)%36+1)
  end
  local function handle(key)
    if key=="begin" then begin();return end
    if page=="species" then
      if key=="cancel" then go("fighter");return end
      if key=="ok" then
        local f=config.fighters[side]
        if at~=f.dex then roster.changeSpecies(f,at);place(f,f.x,f.y) end
        go("fighter");return
      end
      if key=="prev" or key=="next" then gridPage(key=="prev" and -1 or 1);return end
      local steps={up=-9,down=9,left=-1,right=1}
      if steps[key] then at=clamp(at+steps[key],1,251) end
    elseif page=="choice" then
      if key=="cancel" then go("fighter",L.parentRow);return end
      if key=="ok" then
        local f=config.fighters[side]
        local id=choices[at].id
        if choiceTitle=="Passive" then f.passive=id
        elseif choiceTitle=="Held item" then f.item=id
        else
          for i,old in pairs(f.moves) do if old==id then f.moves[i]=f.moves[slot];break end end
          f.moves[slot]=id or nil
        end
        go("fighter",L.parentRow);return
      end
      local steps={up=-1,down=1,prev=-9,next=9,left=-9,right=9}
      if steps[key] then at=clamp(at+steps[key],1,#choices) end
    elseif page=="place" then
      if key=="cancel" or key=="menu" then carry=nil;go("setup",2)
      elseif key=="ok" then
        if carry then carry=nil
        else
          local distance=20^2
          for _,f in ipairs(config.fighters) do
            local d=(cursorX-f.x)^2+(cursorY-f.y)^2
            if d<distance then carry,distance=f,d end
          end
        end
      end
    else
      local list=rows()
      if key=="cancel" and page=="setup" then go("setup")
      elseif key=="cancel" and page=="fighter" then go("setup",side+3)
      elseif key=="up" or key=="down" then at=(at-1+(key=="up" and -1 or 1))%#list+1
      elseif key=="ok" then list[at].action()
      elseif page=="setup" and at==3 or page=="fighter" and (at==2 or at==4 and side~=1) then
        local delta=({left=-1,right=1,prev=-10,next=10})[key]
        if delta then list[at].action(delta) end
      end
    end
  end
  function L.input(key)
    local oldPage,oldAt,oldCarry=page,at,carry
    local f=page=="fighter" and config.fighters[side]
    local oldArena,oldLevel,oldSkill=config.layout,f and f.level,f and f.skill
    handle(key)
    if not L.editing then return end
    if key=="cancel" or key=="menu" then
      if oldPage~=page or at~=oldAt then UI.sound("back") end
    elseif page~=oldPage or carry~=oldCarry then
      UI.sound("confirm")
      if oldPage=="species" and key=="ok" then
        UI.cry(oldAt)
      end
    elseif at~=oldAt then UI.sound("move",at)
    elseif config.layout~=oldArena then UI.sound("change",config.layout)
    elseif f and f.level~=oldLevel then UI.sound("change",f.level)
    elseif f and f.skill~=oldSkill then
      for i,skill in ipairs(skills) do if skill==f.skill then UI.sound("change",i) end end
    end
  end
  local pad={dpup="up",dpdown="down",dpleft="left",dpright="right",a="ok",b="cancel",back="begin",
    start="menu",leftshoulder="prev",rightshoulder="next"}
  local keys={up="up",down="down",left="left",right="right",w="up",s="down",a="left",d="right",
    ["return"]="ok",space="ok",escape="cancel",backspace="cancel",r="begin",pageup="prev",pagedown="next"}
  local function button(key,phase,source)
    if phase=="pressed" then
      L.input(key)
      if page~="place" and (key=="up" or key=="down" or key=="left" or key=="right") then
        repeatKey,repeatSource,repeatAfter=key,source,.32
      end
    elseif repeatKey==key and repeatSource==source then repeatKey=nil end
  end
  function L.event(e,keyboard)
    if e.phase=="axis" then
      if e.axis=="leftx" then axisX=e.value elseif e.axis=="lefty" then axisY=e.value else return true end
      local events=game.input:stickAxisEvents(e.axis,e.value)
      if events and page~="place" then
        for _,event in ipairs(events) do
          button(event.button:match("^leftstick_(%a+)$"),event.phase,"stick")
        end
      end
    else
      local key=keyboard and keys[e.key] or pad[e.button]
      if key then
        held[key]=e.phase=="pressed"
        button(key,e.phase,e.key or e.button)
      end
    end
    return true
  end
  function L.update(dt)
    clock=clock+dt*60
    if repeatSource=="stick" and repeatKey~=game.input.stickDir then repeatKey=nil end
    if repeatKey then
      repeatAfter=repeatAfter-dt
      if repeatAfter<=0 then L.input(repeatKey);repeatAfter=.09 end
    end
    if page=="place" then
      local dx,dy=axisX,axisY
      if dx*dx+dy*dy<.18^2 then dx,dy=0,0 end
      dx=dx+(held.right and 1 or 0)-(held.left and 1 or 0)
      dy=dy+(held.down and 1 or 0)-(held.up and 1 or 0)
      local speed=140/math.max(1,math.sqrt(dx*dx+dy*dy))
      cursorX=clamp(cursorX+dx*speed*dt,1,world.w-1)
      cursorY=clamp(cursorY+dy*speed*dt,1,world.h-1)
      if carry and fit(carry,cursorX,cursorY) then carry.x,carry.y=cursorX,cursorY end
    end
  end
  function L.fieldViewOptions(w,h)
    local function pan(origin,pos,size,extent)
      if size>=extent then return (extent-size)/2 end
      local margin=math.min(32,size/4)
      return clamp(clamp(origin,pos-size+margin,pos-margin),0,extent-size)
    end
    camX,camY=pan(camX,cursorX,w,world.w),pan(camY,cursorY,h,world.h)
    return {cameraX=math.floor(camX),cameraY=math.floor(camY),cameraBlend=1,collectActors=function(list)
      local function add(x,y,draw)
        list[#list+1]={kind="fighter",i=#list+1,x=x-8,y=y-8,elevation=3,
          draw=function(_,cx,cy) g.push("all");draw(x-cx,y-cy);g.pop() end}
      end
      for i,f in ipairs(config.fighters) do
        roster.body(f.dex)
        add(f.x,f.y,function(x,y)
          g.setColor(i==1 and .25 or .95,i==1 and .85 or .43,.40,.9)
          g.ellipse("line",x,y,9,4)
          view.fieldBody(("body.%03d.07"):format(f.dex),i==1 and 2 or 6,0,x,y)
        end)
      end
      if page=="place" then
        add(cursorX,cursorY,function(x,y)
          g.setColor(1,.9,.35,1);g.circle("line",x,y,6)
          g.line(x-9,y,x-4,y);g.line(x+4,y,x+9,y);g.line(x,y-9,x,y-4);g.line(x,y+4,x,y+9)
        end)
      end
    end}
  end
  function L.handleInput() end

  local function drawGrid()
    local p=math.floor((at-1)/36)
    UI.panel(8,21,224,103)
    UI.text("Species",12,10,UI.white,nil,true)
    UI.text(("Page %d / %d"):format(p+1,math.ceil(251/36)),228,10,UI.gold,"right")
    for cell=0,35 do
      local dex=p*36+cell+1
      local x,y=12+cell%9*24,24+math.floor(cell/9)*24
      UI.rect(x,y,24,24,dex==at and UI.gold or UI.blue)
      UI.rect(x+1,y+1,22,22,dex==at and UI.red or UI.navy)
      if dex<=251 then UI.portrait(dex,x+12,y+12) end
    end
    UI.slash(49,127,136,16,UI.ink)
    UI.text(("%03d  %s"):format(at,roster.species[tostring(at)].name),120,135,UI.gold,"center")
    UI.footer("LB/RB","Page","A","Choose","B","Back")
  end

  local function drawMatchup()
    UI.art("combat",44,16)
    UI.art("labEnd",43,34)
    local fighters=config.fighters
    local function bob(i) return math.sin(clock*.073+i)*1.5 end
    if page~="setup" or #fighters==1 then
      local i=page=="setup" and 1 or side
      UI.sprite(fighters[i].dex,43,91+bob(i),1,i==1)
    elseif #fighters==2 then
      UI.sprite(fighters[1].dex,25,70+bob(1),.75,true)
      UI.sprite(fighters[2].dex,59,116+bob(2),.75)
      UI.art("vs",42,93,.75)
    else
      UI.sprite(fighters[1].dex,20,93+bob(1),.58,true)
      for i=2,#fighters do
        local y=94+(i-(#fighters+2)/2)*32
        UI.portrait(fighters[i].dex,70,y+bob(i))
      end
      UI.art("vs",46,93,.68)
    end
    UI.star(14,41,4-math.abs(clock%100-22))
  end

  local function drawOptions()
    local choosing=page=="choice"
    local list=choosing and choices or rows()
    local title=page=="setup" and "Combat Lab" or choosing and choiceTitle or side==1 and "Player" or "Enemy "..(side-1)
    drawMatchup()
    UI.panel(85,5,151,135)
    UI.rect(87,7,147,16,UI.ink)
    UI.text(title,93,15,UI.cyan)
    if #list>9 then UI.text(at.." / "..#list,229,15,UI.gold,"right") end
    local first=clamp(at-4,1,math.max(1,#list-8))
    for i=first,math.min(first+8,#list) do
      local y=31+(i-first)*12
      local selected=i==at
      if selected then UI.highlight(88,y-6,145,12) end
      local row=list[i]
      UI.text(row.name,95,y,selected and UI.gold or UI.white,nil,false,133)
      if row.value then
        UI.text(row.value,229,y,selected and UI.gold or UI.cyan,"right",false,96)
      end
    end
    if page=="setup" then UI.footer("A","Choose","B","Top","Select","Fight")
    elseif choosing then UI.footer("LB/RB","Page","A","Choose","B","Back")
    else UI.footer("A","Choose","B","Back","Select","Fight") end
  end

  function L.draw()
    g.push("all")
    if page=="place" then
      UI.footer("Stick","Move","A",carry and "Release" or "Grab","B","Done")
    else
      UI.background(clock,true)
      if page=="species" then drawGrid() else drawOptions() end
    end
    g.pop()
  end
  return L
end
