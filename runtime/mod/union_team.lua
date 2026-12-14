-- Create both teams from the same wire representation. Neither fighter can
-- reach the story's party, item records or learned-move tables.
local Protocol=require("src.link.Protocol")
local Json=require("src.link.Json")
local Pokemon=require("src.core.game3.pokemon")

local function copy(t)
  if type(t)~="table" then return t end
  local out={}
  for k,v in pairs(t) do out[k]=copy(v) end
  return out
end

return function(Check,Loadout)
  local Team={}
  function Team.pack(session)
    local rows={}
    local data=session.modData
    local scratch={bag=session.bag,modData={kantoTrainingMachines=data.kantoTrainingMachines,
      kantoLearnedMoves={},kantoLoadouts={},kantoExplicitLoadouts={}}}
    for _,mon in ipairs(session.party) do
      if mon.hp>0 and not Pokemon.isEgg(mon) and not mon.isBadEgg and not mon.badEgg then
        local id=Loadout.identity(mon)
        for _,field in ipairs({"kantoLearnedMoves","kantoLoadouts","kantoExplicitLoadouts"}) do
          scratch.modData[field][id]=copy((data[field] or {})[id])
        end
        local slots=Loadout.equipped(scratch,mon)
        local moves={}
        for i=1,4 do moves[i]=slots[i] or false end
        local passive=Pokemon.customPassive(copy(mon))
        rows[#rows+1]={mon=Protocol.packMon3(mon),moves=moves,passive=passive and passive.id}
      end
    end
    assert(#rows>0 and #rows<=6,"No eligible party")
    local text=Protocol.canonical(rows)
    assert(#text<=20000)
    return text
  end

  function Team.read(text,rules)
    local rows=assert(Json.decode(text,20000))
    assert(type(rows)=="table" and #rows>=1 and #rows<=6)
    assert(Protocol.canonical(rows)==text)
    local team,seen={},{}
    for i,row in ipairs(rows) do
      local mon=Check.mon(row.mon)
      local id=Loadout.identity(mon)
      assert(mon.hp>0 and not seen[id])
      seen[id]=true
      if row.passive~=nil then
        assert(type(row.passive)=="string")
        mon.kantoPassiveId,mon.kantoPassiveSpecies=row.passive,mon.species
      end
      local passive=Pokemon.customPassive(mon)
      assert((passive and passive.id)==row.passive)
      local moves=Check.moves(mon,row.moves)
      for k in pairs(row) do assert(k=="mon" or k=="moves" or k=="passive") end
      if not rules.held then mon.item,mon.heldItem=0,nil end
      if rules.equalize then
        mon.level=50
        for stat,ev in pairs(mon.evs) do mon.evs[stat]=math.floor(ev/2) end
        Pokemon.applyStats(mon)
        mon.hp=mon.maxHp
      end
      mon.unionMoves=moves
      team[i]=mon
    end
    return team
  end
  return Team
end
