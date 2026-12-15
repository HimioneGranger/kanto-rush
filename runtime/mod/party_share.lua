local Options=require('src.core.game3.options')
return function(mod)
 mod.hooks:wrap('ui.options.rows',function(nextHook,game,rows)
  rows=nextHook(game,rows)
  for i=#rows,1,-1 do
   local row=rows[i]
   if row.id=='battleScene' or row.id=='battleStyle' or row.id=='voidFill' then
    table.remove(rows,i)
   elseif row.id=='buttonMode' then
    local native=row.value
    row.value=function(g)
     return Options.block(g.options).buttonMode==0 and 'STANDARD' or native(g)
    end
   end
  end
  rows[#rows+1]={id='kantoExpShare',label='PARTY EXP SHARE',
   value=function(g)return Options.block(g.options).kantoExpShare==true and 'ON' or 'OFF'end,
   step=function(g)
    local options=Options.block(g.options)
    options.kantoExpShare=options.kantoExpShare~=true
    return true
   end}
  return rows
 end)
end
