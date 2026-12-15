local Font=require("src.ui.game3.frlg_font")
local Chrome=require("src.ui.game3.summary_chrome")
local BagChrome=require("src.ui.game3.bag_chrome")
local Audio=require("src.core.game3.audio")
local Pokemon=require("src.core.game3.pokemon")
local g=love.graphics
local categoryLabel={physical="Physical",special="Special",status="Status"}
local labels={"LB","RB","LT","RT"}
local function text(value,x,y,small,colors)
  Font.draw(value,x,y,{small=small,colors=colors or Font.COLOR.NORMAL})
end

local function chip(label,x,y)
  g.setColor(.21,.33,.42,1)
  g.rectangle("fill",x,y,16,11,2)
  text(label,x+math.floor((16-Font.measure(label,{small=true}))/2),y-2,true,Font.COLOR.WHITE)
end

local function categoryTag(category,x,y,rightAligned)
  local label=categoryLabel[category]
  local width=Font.measure(label,{small=true})+8
  if rightAligned then x=x-width end
  g.setColor(.85,.86,.87,1)
  g.rectangle("fill",x,y,width,12,3,3)
  text(label,x+4,y-2,true)
end

local function panel(x,y,w,h)
  g.setColor(.51,.39,.60,1)
  g.rectangle("fill",x,y,w,h,2)
  g.setColor(.98,.97,1,1)
  g.rectangle("fill",x+2,y+2,w-4,h-4,1)
end

local function wrap(value,width)
  local lines,line={},""
  for word in value:gmatch("%S+") do
    local nextLine=line=="" and word or line.." "..word
    if line~="" and Font.measure(nextLine,{small=true})>width then
      lines[#lines+1]=line
      line=word
    else line=nextLine end
  end
  lines[#lines+1]=line
  return lines
end

local function number(value)
  return string.format("%.2f",value):gsub("0+$",""):gsub("%.$","")
end

-- Exceptions where field combat overrides native power or uses HP directly.
local fieldPower={
  TRIPLE_KICK="10 / 20 / 30", BEAT_UP="15 per hit", FACADE="70, or 140 with burn, poison or numbness",
  RETURN="Up to 102, by friendship", REVERSAL="20 to 200, by remaining HP",
  SPIT_UP="45 / 80 / 115 per charge level", MAGNITUDE="45 to 95, by charge",
  FISSURE=110, HORN_DRILL=105, ICICLE_SPEAR=10, ROCK_BLAST=25, SAND_TOMB=15,
  FUTURE_SIGHT=80, THRASH=35, OUTRAGE=40, PETAL_DANCE=30, FURY_CUTTER="10 to 80, by chain",
  ROLLOUT="12 / 24 / 48 / 96 / 192", HIDDEN_POWER="30 to 70, by IVs",
  FLAIL="20 to 200, by remaining HP", LOW_KICK="20 to 120, by foe's weight",
}
local fieldDamage={
  GUILLOTINE="45% of max HP before battle scaling", SHEER_COLD="45% of max HP before battle scaling",
  PSYWAVE="50% to 150% of user level",
  DRAGON_RAGE="40 HP, capped at 40% of foe's max HP", SONICBOOM="20 HP, capped at 40% of foe's max HP",
  SUPER_FANG="Half current HP, capped at 35% of max HP", ENDEAVOR="HP difference, capped at 35% of foe's max HP",
  COUNTER="Twice HP lost, capped at 30% of foe's max HP", SEISMIC_TOSS="User's level", MIRROR_COAT="Reflected hit, capped at 30% of foe's max HP",
}

return function(lib,loadout,usingKeys,summaries,nativeMove,pushDistance)
  return function(session,mon,access)
    if not mon.personality then return end
    local moves,options=loadout.equipped(session,mon)
    local editable=access~="view"
    local page={moves=moves,options=options,cursor=1,first=1,mode="list",choice=1}
    local function rebuild()
      local assigned,rows={},{}
      for i=1,4 do
        rows[i]=moves[i] or false
        if moves[i] then assigned[moves[i]]=true end
      end
      for _,key in ipairs(options)do
        if not assigned[key] then rows[#rows+1]=key end
      end
      page.rows=rows
    end
    rebuild()
    local function selectRow(index)
      page.cursor=math.max(1,math.min(#page.rows,index))
      page.first=math.max(page.cursor-3,math.min(page.first,page.cursor,math.max(1,#page.rows-3)))
    end
    function page.selectMove(key)
      for i,row in ipairs(page.rows) do
        if row==key then selectRow(i);return end
      end
    end
    function page.assign(slot)
      if not editable or (page.mode~="list" and page.mode~="assign") then return end
      local selected=page.rows[page.cursor]
      if not selected then return end
      for old=1,4 do if moves[old]==selected then moves[old]=nil end end
      moves[slot]=selected
      loadout.save(session,mon,moves,true)
      rebuild()
      page.mode="list"
      selectRow(slot)
      Audio.playSe(5)
    end
    local function short(recipe)
      return summaries[recipe.id:match(":MOVE_(.+)$")] or recipe.field_description
    end
    local function details(recipe)
      local t=recipe.adaptation
      local lines=wrap(recipe.field_description or short(recipe),212)
      local function stat(label,value)
        for i,line in ipairs(wrap(tostring(value),128)) do
          lines[#lines+1]=(i==1 and label or "").."   "..line
        end
      end
      local action=recipe.id:match(":MOVE_(.+)$")
      local native=Pokemon.battleMove(nativeMove(recipe))
      if t.vine_sweet_power then stat("Power",t.vine_early_power.." / "..t.vine_sweet_power.." at the tips")
      elseif fieldDamage[action] then stat("Base damage",fieldDamage[action])
        if not fieldDamage[action]:find("before battle scaling",1,true) then
          lines[#lines+1]="Before battle damage scaling."
        end
      elseif fieldPower[action] then stat("Base power",fieldPower[action])
      elseif not t.no_damage and native and native.power and native.power>1 and t.kind~="self" then
        stat("Base power",native.power)
      end
      if t.channel and t.pulse_cost and t.pulse_interval then
        stat("Stamina",number(t.pulse_cost).." per "..number(t.pulse_interval).." s")
      elseif t.revision=="hydro" or t.revision=="solar" then stat("Charging","20 stamina/s, up to 2 s")
      else stat("Stamina",tostring(loadout.cost(recipe.id))) end
      stat("Cooldown",number(t.cooldown).." s")
      if t.revision=="mega_punch" or t.revision=="mega_kick" then
        stat("Full charge","1.25 s");stat("Damage","25% to 125%")
      end
      if t.revision=="mega_punch" then stat("Stun","0.2 to 1.5 s") end
      if t.revision=="mega_kick" then stat("Kick reach",number(t.range*.75).." to "..number(t.range*2).." px")
      elseif t.range and t.range>0 and t.kind~="self" then stat("Base reach",number(t.range).." px") end
      if t.speed and t.speed>0 and t.kind=="projectile" then stat("Shot speed",number(t.speed).." px/s") end
      if t.knockback and t.knockback>0 then
        local distance=t.pull and t.knockback or pushDistance(t.knockback,t.fixed_knockback)
        stat(t.pull and "Pull" or "Push",number(distance).." px")
      end
      if t.channel and t.damage_fraction then stat("Damage per pulse",number(t.damage_fraction*100).."% of move damage") end
      if t.hit_count and t.hit_count>1 then stat("Hits",t.hit_count) end
      if t.startup_armor then stat("Startup","Armored") end
      if t.end_stun then stat("Stun after push",number(t.end_stun).." s") end
      if t.suction_radius then stat("Draw radius",number(t.suction_radius).." px") end
      if t.contact_half_angle then stat("Attack arc",number(t.contact_half_angle*2).." degrees") end
      if t.status_duration and t.status_duration>0 then stat("Effect duration",number(t.status_duration).." s") end
      return lines
    end
    local function leaveDetails()
      page.mode=editable and "options" or "list"
    end
    local function confirm()
      if not page.rows[page.cursor] then return end
      if page.mode=="list" and editable then page.mode,page.choice="options",1
      elseif page.mode=="options" and page.choice==1 then page.mode="assign"
      elseif page.mode=="list" or page.mode=="options" then
        page.mode,page.detailFirst="details",1
        page.details=details(lib.moves[page.rows[page.cursor]])
      elseif page.mode=="details" then leaveDetails() end
      Audio.playSe(5)
    end
    -- Input is polled on the same 60 Hz ticks as the native Bag menu.
    local heldKey,heldMode,heldFrames
    local function scrollDirection(input)
      local key=input:wasPressed("down") and "down" or input:wasPressed("up") and "up"
      if key then
        heldKey,heldMode,heldFrames=key,page.mode,0
      elseif heldKey and heldMode==page.mode and input:isDown(heldKey)
          and (page.mode=="list" or page.mode=="details") then
        heldFrames=heldFrames+1
        local interval=heldFrames<54 and 6 or 3
        if heldFrames>=18 and (heldFrames-18)%interval==0 then key=heldKey end
      else
        heldKey=nil
      end
      if key then return key=="down" and 1 or -1 end
    end
    function page.handleInput(input)
      local delta=scrollDirection(input)
      if input:wasPressed("b") or input:wasPressed("start") then
        if page.mode=="list" then return false end
        if page.mode=="details" then leaveDetails()
        else page.mode=page.mode=="options" and "list" or "options" end
        Audio.playSe(5)
      elseif input:wasPressed("a") then confirm()
      elseif delta then
        if page.mode=="list" then selectRow(page.cursor+delta)
        elseif page.mode=="options" then page.choice=3-page.choice
        elseif page.mode=="details" then
          page.detailFirst=math.max(1,math.min(math.max(1,#page.details-7),page.detailFirst+delta))
        end
      elseif page.mode=="list" and input:wasPressed("left") then return false end
      return true
    end
    local arrowX,upY,downY=223,19,103
    local function canScrollUp() return page.first>1 end
    local function canScrollDown() return page.first+3<#page.rows end
    function page.click(x,y)
      if page.mode=="options" and x>=121 and x<=237 and y>=86 and y<128 then
        page.choice=y<107 and 1 or 2;confirm();return true
      elseif page.mode=="list" and x>=120 and x<240 and y>=18 and y<130 then
        if x>=arrowX and y>=upY and y<upY+16 and canScrollUp() then selectRow(page.first-1)
        elseif x>=arrowX and y>=downY and y<downY+16 and canScrollDown() then selectRow(page.first+4)
        else selectRow(page.first+math.floor((y-18)/28));confirm() end
        return true
      end
      return false
    end
    function page.controls()
      if page.mode=="assign" then return usingKeys() and "1-4 Set   X Back" or "Press slot   {B_BUTTON} Back" end
      if page.mode=="details" then return (#page.details>8 and "{DPAD_UPDOWN} Scroll   " or "")..(usingKeys() and "X Back" or "{B_BUTTON} Back") end
      if page.mode=="list" and not page.rows[page.cursor] then return usingKeys() and "X Back" or "{B_BUTTON} Back" end
      if not editable then return usingKeys() and "Enter Details   X Back" or "{A_BUTTON} Details   {B_BUTTON} Back" end
      return usingKeys() and "Enter Select   X Back" or "{A_BUTTON} Select   {B_BUTTON} Back"
    end
    function page.draw()
      for row=1,4 do
        local i=page.first+row-1
        local key=page.rows[i];local y=19+(row-1)*28
        if i<=#page.rows then
          if i<=4 then chip(usingKeys() and tostring(i) or labels[i],128,y+6) end
          local x=i<=4 and 148 or 129
          text(key and lib.moves[key].name or "Empty",x,y,true)
          if key then
            Chrome.drawTypeBadge(lib.moves[key].move_type,x,y+13)
            categoryTag(lib.moves[key].category,x+34,y+13)
          end
        end
      end
      Chrome.drawMoveSelectionCursor(120,18+(page.cursor-page.first)*28,false)
      if page.mode=="list" then
        if canScrollUp() then BagChrome.drawArrow("up",arrowX,upY) end
        if canScrollDown() then BagChrome.drawArrow("down",arrowX,downY) end
      end
      panel(3,101,114,57)
      local key=page.rows[page.cursor]
      local recipe=key and lib.moves[key]
      local desc=recipe and short(recipe) or (#options==0 and "No known field moves." or "No move assigned to this slot.")
      local brief=wrap(desc,104)
      local spacing=#brief>4 and 10 or 12
      for i,line in ipairs(brief)do text(line,8,103+(i-1)*spacing,true) end
      if editable and recipe then text(usingKeys() and "1-4 to set" or "LB/RB/LT/RT Set",125,136,true) end
      local count=page.cursor.."/"..#page.rows
      text(count,236-Font.measure(count,{small=true}),136,true)
      if page.mode=="options" then
        panel(121,84,116,47)
        text((page.choice==1 and "> " or "   ").."Assign to Slot",126,89,true)
        text((page.choice==2 and "> " or "   ").."View Details",126,110,true)
      elseif page.mode=="assign" then
        panel(121,82,116,49)
        text(usingKeys() and "Press 1, 2, 3 or 4" or "Press LB, RB, LT or RT",126,88,true)
        text(usingKeys() and "X Back" or "{B_BUTTON} Back",126,106,true)
      elseif page.mode=="details" then
        panel(5,17,230,140)
        text(recipe.name,13,19)
        categoryTag(recipe.category,186,22,true)
        Chrome.drawTypeBadge(recipe.move_type,189,22)
        for row=0,7 do
          local line=page.details[page.detailFirst+row]
          if line then
            local label,value=line:match("^(.-)   (.+)$")
            if value then
              text(label,13,40+row*13,true)
              text(value,98,40+row*13,true)
            else text(line,13,40+row*13,true) end
          end
        end
      end
    end
    return page
  end
end
