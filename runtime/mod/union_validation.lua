-- The native decoder intentionally repairs some older records. For online
-- play, require a lossless round trip before using any of the decoded data.
local Protocol=require("src.link.Protocol")
local Pokemon=require("src.core.game3.pokemon")
local Items=require("src.core.game3.items_data")
local Mail=require("src.core.game3.mail")

return function(library)
  local Check={}
  function Check.mon(record)
    local mon=assert(Protocol.unpackMon3(nil,record,{strict=true}))
    local dex=Pokemon.national(mon.species)
    assert(dex and dex>=1 and dex<=251 and library.bodies[tostring(dex)] and not Pokemon.isEgg(mon))
    assert(record.hp>=0 and record.hp<=mon.maxHp and record.hp==math.floor(record.hp))
    assert(Protocol.canonical(Protocol.packMon3(mon))==Protocol.canonical(record))
    local item=mon.item
    assert(item==0 or (Items.info(item) and Items.pocketOf(item)~="KEY_ITEMS"
      and not Items.isHm(item) and not Mail.isMailItem(item)))
    return mon
  end

  function Check.moves(mon,slots)
    assert(type(slots)=="table" and #slots==4)
    local allowed,used={},{}
    for _,row in ipairs(library.fieldMoves[tostring(Pokemon.national(mon.species))] or {}) do
      allowed[row.key]=true
    end
    local moves={}
    for i=1,4 do
      local key=slots[i]
      if key~=false then
        assert(type(key)=="string" and allowed[key] and library.moves[key] and not used[key])
        used[key],moves[i]=true,key
      end
    end
    return moves
  end
  return Check
end
