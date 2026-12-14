local Pokemon=require("src.core.game3.pokemon")
local Items=require("src.core.game3.items_data")
local g=love.graphics

local function icon(mon,x,y)
  local sprite=Pokemon.monIcon(mon)
  if not sprite then return end
  g.setColor(1,1,1,1)
  g.draw(sprite.image,sprite.quads[math.floor(love.timer.getTime()*3)%sprite.frames],x,y)
end

return function(t,box,text)
  local stage=t.stage
  local function option(label,i,x,y,w)
    local selected=t.cursor==i
    if selected then box(x,y,w,21,.72,.88,.88) end
    text(label,x+10,y+2,selected and "BLUE" or "NORMAL")
  end
  local function card(mon,x,title)
    box(x,32,121,96,.86,.92,.90)
    text(title,x+7,34,"BLUE",true)
    icon(mon,x+3,47)
    text(Pokemon.name(mon.species),x+35,48,nil,true)
    text("Lv. "..mon.level,x+35,63,nil,true)
    text(Pokemon.displayMonName(mon),x+7,80)
    text("OT  "..(mon.otName or mon.ot or ""),x+7,96,nil,true)
    local item=Items.toNumericId(mon.item or mon.heldItem) or 0
    text(item~=0 and Items.displayName(item) or "No item",x+7,111,nil,true)
  end
  local hint=t.pad and "D-pad  Choose     A  Select     B  Back" or "Arrows  Choose    Enter  Select    Esc  Back"
  if stage=="talk" then
    text(t.name,18,41,"BLUE")
    for i,label in ipairs({"Say hello","Trade Pokemon","Battle","Cancel"}) do option(label,i,13,39+i*23,246) end
  elseif stage=="rules" or t.challenge and (stage=="request" or stage=="invite") then
    local edit=stage=="rules"
    text(edit and "Battle rules" or stage=="request" and t.name.." wants to battle!" or "Waiting for "..t.name,16,30,"BLUE")
    for i,label in ipairs({"Trainer items","Held items","Equalize strength"}) do
      local y=30+i*20
      local selected=edit and t.cursor==i
      if selected then box(13,y,246,20,.72,.88,.88) end
      text(label,20,y+1,selected and "BLUE" or "NORMAL")
      local on=t.rules:sub(i,i)=="1"
      text(on and "On" or "Off",216,y+1,on and "BLUE" or "NORMAL")
    end
    local detail="Share party and moves. Saves stay unchanged."
    if edit and t.cursor==1 then detail="One Potion, Full Heal and Ether per trainer."
    elseif edit and t.cursor==2 then detail="Off removes held items for this match only."
    elseif edit and t.cursor==3 or not edit and t.rules:sub(3)=="1" then detail="Lv. 50, full HP and half of each stat's EVs." end
    text(detail,16,112,nil,true)
    if edit then
      option("Send challenge",4,13,133,246)
      hint=t.pad and "D-pad  Choose / toggle    A  Select    B  Back" or "Arrows  Toggle    Enter  Select    Esc  Back"
    elseif stage=="request" then
      option("Accept",1,14,133,118)
      option("Decline",2,140,133,118)
      hint="Accept to share your party and equipped moves."
    else
      hint=t.pad and "B  Cancel" or "Esc  Cancel"
    end
  elseif stage=="request" then
    text(t.name.." wants to trade.",16,46,"BLUE")
    text("Choose a Pokemon, then review both offers.",16,72,nil,true)
    option("Accept",1,14,111,118)
    option("Decline",2,140,111,118)
  elseif stage=="party" then
    text("Choose your offer",14,30,"BLUE")
    for i,mon in ipairs(t.party) do
      local y=48+18*(i-1)
      if t.cursor==i then box(12,y,248,18,.72,.88,.88) end
      text(Pokemon.displayMonName(mon),18,y+1,t.cursor==i and "BLUE" or "NORMAL",true)
      text("Lv. "..mon.level,111,y+1,nil,true)
      text(Pokemon.name(mon.species),165,y+1,nil,true)
    end
    if t.error then text(t.error,12,161,"RED",true);return end
  elseif stage=="review" then
    card(t.mine,12,"YOU GIVE")
    card(t.theirs,139,"YOU RECEIVE")
    option("Trade and save",1,13,134,146)
    option("Cancel",2,163,134,96)
    hint="Both players must confirm. Saves automatically."
  elseif stage=="notice" or stage=="retry" then
    text(t.message and stage=="notice" and t.message or "Could not save.",14,54,stage=="retry" and "RED" or "BLUE")
    text(stage=="retry" and "Check disk space and retry before quitting." or t.detail,14,82,nil,true)
    hint=(t.pad and "A" or "Enter")..(stage=="retry" and "  Retry save" or "  Continue")
  else
    local label=({sync="Connecting both teams...",invite="Waiting for a reply...",waiting="Waiting for an offer...",
      confirmed="Waiting for confirmation...",preparing="Preparing the exchange...",
      pending="Completing your trade...",receipt="Waiting for the other save...",
      recover="Checking an unfinished trade..."})[stage]
    if t.mine then icon(t.mine,120,46) end
    text(label,22,86,"BLUE")
    local canCancel=stage=="invite" or stage=="waiting" or stage=="confirmed"
    hint=canCancel and (t.pad and "B  Cancel" or "Esc  Cancel") or "Please keep the game open."
  end
  text(hint,12,161,nil,true)
end
