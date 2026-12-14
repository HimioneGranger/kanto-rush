-- A single Gen III link record plus this individual's Kanto Rush move history.
-- Never pass a network table directly to the party, storage or save writer.
local Protocol=require("src.link.Protocol")
local Json=require("src.link.Json")
local Pokemon=require("src.core.game3.pokemon")
local Native=require("src.core.game3.scripting.natives_trade")
local Evolution=require("src.core.game3.evolution")
local Schema=require("src.core.game3.save_schema_firered")
local Items=require("src.core.game3.items_data")
local Mail=require("src.core.game3.mail")

return function(library,Loadout,Check)
  local Offer={}
  local function allowed(mon)
    local dex=Pokemon.national(mon.species)
    if not dex or dex<1 or dex>251 or Pokemon.isEgg(mon) or mon.isBadEgg or mon.badEgg then
      return false,"Choose a hatched Kanto or Johto Pokemon."
    end
    local item=Items.toNumericId(mon.item or mon.heldItem) or 0
    if Mail.isMailItem(item) or (mon.mail and mon.mail~=Mail.MAIL_NONE) then
      return false,"Remove Mail before trading."
    end
    if item~=0 and (not Items.info(item) or Items.pocketOf(item)=="KEY_ITEMS" or Items.isHm(item)) then
      return false,"Remove this held item first."
    end
    return true
  end

  local function history(mon,h)
    local dex=Pokemon.national(mon.species)
    local known,stages,machines={},{},{}
    local stage=dex
    while stage do
      local key=tostring(stage)
      local lv=h.stages and h.stages[key]
      if type(lv)=="number" and lv>=1 and lv<=mon.level and lv==math.floor(lv) then stages[key]=lv end
      stage=(library.evolutionParents or {})[key]
    end
    for _,move in ipairs(library.fieldMoves[tostring(dex)] or {}) do
      local name=move.key:match(":(MOVE_.+)$")
      if name and h.known and h.known[name]==true then
        known[name]=true
        if move.machine and h.machines and h.machines[name]==true then machines[name]=true end
      end
    end
    return {known=known,stages=stages,machines=machines,version=1}
  end

  local function unpackOffer(text)
    local data=Json.decode(text,12288)
    if type(data)~="table" or type(data.mon)~="table" or type(data.slots)~="table" then return end
    local mon=Check.mon(data.mon)
    assert(allowed(mon) and type(data.explicit)=="boolean")
    local h=history(mon,data.history)
    local record={mon=data.mon,history=h,slots=data.slots,explicit=data.explicit}
    assert(Protocol.canonical(record)==text)
    -- Older pending exchanges could carry an empty default loadout.
    local slots=data.slots
    if not next(slots) then slots={false,false,false,false} end
    local equipped=Check.moves(mon,slots)
    local scratch={modData={kantoLearnedMoves={[Loadout.identity(mon)]=h}}}
    local known={}
    for _,key in ipairs(Loadout.available(scratch,mon)) do known[key]=true end
    for _,key in pairs(equipped) do assert(known[key]) end
    return {mon=mon,history=h,slots=slots,explicit=data.explicit}
  end

  function Offer.read(text,session)
    local ok,bundle=pcall(unpackOffer,text)
    if not ok or not bundle then return nil,"This offer is invalid." end
    local id=Loadout.identity(bundle.mon)
    local duplicate=false
    Schema.eachHeldMon(session,function(mon)
      if mon.personality and Loadout.identity(mon)==id then duplicate=true end
    end)
    if duplicate then return nil,"You already have this Pokemon." end
    return bundle
  end

  function Offer.pack(session,index)
    local mon=session.party[index]
    if not mon or not mon.personality then return nil,"Choose another Pokemon." end
    local ok,why=allowed(mon)
    if not ok then return nil,why end
    local spare=false
    for i,m in ipairs(session.party) do
      if i~=index and not Pokemon.isEgg(m) and (m.hp or 0)>0 then spare=true end
    end
    if not spare then return nil,"Keep another healthy Pokemon." end
    if Native.canTradeSelectedMon(session.party,index-1,{nationalDex=true})~=Native.CAN_TRADE_MON then
      return nil,"This Pokemon cannot be traded."
    end
    local id=Loadout.identity(mon)
    local md=session.modData
    Loadout.equipped(session,mon)
    local data={mon=Protocol.packMon3(mon),history=history(mon,Loadout.remember(session,mon)),
      slots=md.kantoLoadouts[id],explicit=(md.kantoExplicitLoadouts or {})[id]==true}
    local text=Protocol.canonical(data)
    if #text>12288 or not unpackOffer(text) then
      return nil,"This Pokemon cannot be sent."
    end
    return text
  end

  function Offer.swap(session,slot,bundle)
    local mon,md=bundle.mon,session.modData
    local sent=assert(Native.tradeMons(session,slot-1,mon))
    local old,id=Loadout.identity(sent),Loadout.identity(mon)
    for _,key in ipairs({"kantoLearnedMoves","kantoLoadouts","kantoExplicitLoadouts"}) do
      md[key]=md[key] or {}
      md[key][old]=nil
    end
    md.kantoLearnedMoves[id]=bundle.history
    Loadout.save(session,mon,bundle.slots,bundle.explicit)
    local target=Evolution.tradeTarget(mon,session)
    if target then Evolution.apply(mon,target,session,session.bag,"trade") end
    return mon
  end
  return Offer
end
