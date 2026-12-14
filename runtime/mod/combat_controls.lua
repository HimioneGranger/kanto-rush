-- Native menu art and four fixed input quadrants; presentation only.
return function(K,Loadout,Items,Style)
 local Font=require('src.ui.game3.frlg_font')
 local Pokemon=require('src.core.game3.pokemon')
 local BagChrome=require('src.ui.game3.bag_chrome')
 local g=love.graphics
 local C={width=159,height=30,footer=34}
 local labels={'LB','RB','LT','RT'}
 local buttons={'leftshoulder','rightshoulder','triggerleft','triggerright'}
 local function text(value,x,y,w,ink)
  if w and Font.measure(value,{small=true})>w then
   while #value>0 and Font.measure(value..'...',{small=true})>w do value=value:sub(1,-2)end
   value=value..'...'
  end
  Font.draw(value,x,y,{small=true,colors=ink or Font.COLOR.NORMAL})
 end
 function C.pressed(s,slot)
  s.movePress=s.movePress or {};s.movePress[slot]=love.timer.getTime()+.14
 end
 function C.state(s,a,i)
  local key=a.moves[i];local recipe=key and s.world.library.moves[key]
  if not recipe then return {name='--',empty=true,cooldown=0,charge=0}end
  local t=K.sim.config(recipe)
  local chargeKey=t.revision=='solar' and 'solarCharge' or t.revision=='hydro'and 'hydroCharge'
  local charge=chargeKey and (a[chargeKey]or 0)or 0
  if a.attack and a.attack.key==key and a.attack.sMagnitude and not a.attack.released then charge=a.attack.sChargeFraction or 0 end
  if a.attack and a.attack.key==key and a.attack.megaCharge and not a.attack.released then charge=a.attack.megaCharge end
  local cost=chargeKey and (charge>=1 and 0 or 1) or t.channel and t.pulse_cost or Loadout.cost(key)
  if s.world.actionCost then cost=s.world.actionCost(a,key,cost)end
  local disabled=a.statuses.disabled
  local sealed=disabled and (s.world.sameMove and s.world.sameMove(disabled.markedMove,key)or disabled.markedMove==key) and disabled.remaining or 0
  local cooldown=math.max(0,a.cooldowns[key]or 0,sealed)
  local unavailable=s.world.moveUnavailable and s.world.moveUnavailable(a,key)
  local active=(a.attack and a.attack.key==key)or(a.chargingHydro and a.chargingHydro.key==key)
  local name=recipe.name
  if t.revision=='o_roll' and s.world.rolloutNext then
   local stage=(active and a.attack and a.attack.rolloutUse) or s.world.rolloutNext(a)
   if active or stage>1 then name=name..' '..stage..'/'..s.world.oContactMoves.roll.uses end
  end
  return {name=name,cooldown=cooldown,fraction=math.min(1,cooldown/math.max(.001,t.cooldown)),
   tired=a.stamina<cost or unavailable~=nil,usable=cooldown<=0 and a.stamina>=cost and not unavailable and a.hp>0 and not a.dodge and not K.behaviors.blocked(a,'attack',key) and not a.attack and not a.chargingHydro,active=active,held=s.held[buttons[i]],charge=charge,ready=charge>=1-1e-7}
 end
 -- Rasterized quarter discs: a one-pixel cross separates them, and a
 -- three-pixel rounded inner corner softens each tip. No shared backing.
 local spans,mask={},{}
 for y=0,13 do
  for x=0,15 do
   local u,v=16-x-.5,14-y-.5
   if u*u+v*v<=18*18 and not(u<3 and v<3 and (u-3)^2+(v-3)^2>9)then
    spans[#spans+1]={x,y};mask[x..','..y]=true
   end
  end
 end
 -- Keep the outline inside each rasterized quadrant so the one-pixel gaps
 -- and rounded inner corners stay intact.
 for _,p in ipairs(spans)do
  local x,y=p[1],p[2]
  p.edge=not(mask[(x-1)..','..y]and mask[(x+1)..','..y]and mask[x..','..(y-1)]and mask[x..','..(y+1)])
 end
 local function fit(value,limit)
  if Font.measure(value,{small=true})<=limit then return value end
  while #value>0 and Font.measure(value..'...',{small=true})>limit do value=value:sub(1,-2)end
  return value..'...'
 end
 local function outlined(value,x,y,dim,alpha)
  alpha=alpha or (dim and .55 or 1)
  local dark={fg={.06,.08,.10,alpha},shadow={0,0,0,0},bg={0,0,0,0}}
  for _,d in ipairs({{-1,0},{1,0},{0,-1},{0,1}})do Font.draw(value,x+d[1],y+d[2],{small=true,colors=dark})end
  local c=dim and {.78,.79,.65,alpha}or{1,1,.87,alpha}
  Font.draw(value,x,y,{small=true,colors={fg=c,shadow={0,0,0,0},bg={0,0,0,0}}})
 end
 function C.drawFeed(s,width,height)
  local lines=s.moveMessages
  if not lines then return end
  while #lines>0 and s.age-lines[#lines].at>=2 do table.remove(lines) end
  local y=height-16
  -- On narrow screens lift the stack above the selectors if a centered line
  -- would run into either box. All three lines share the same baseline.
  local boxes=s.selectorHud and s.selectorHud.boxes
  if boxes then
   local space=s.unionSeat and 0 or 2*math.min(width/2-boxes[1].x-boxes[1].w,boxes[2].x-width/2)-4
   for _,line in ipairs(lines)do
    if Font.measure(line.text,{small=true})>space then y=height-C.footer-15;break end
   end
   if s.notice and s.age<(s.noticeUntil or 0) then y=height-C.footer-30 end
  end
  for i,line in ipairs(lines)do
   local x=math.floor((width-Font.measure(line.text,{small=true}))/2)
   outlined(line.text,x,y-(i-1)*13,false,math.min(1,2-(s.age-line.at)))
  end
 end
 function C.drawMoves(s,a,width,safariSlots)
  local count=safariSlots and #safariSlots or 4
  local states,names={},{};local lengths={0,0}
  for i=1,count do
   states[i]=safariSlots and safariSlots[i] or C.state(s,a,i);names[i]=fit(states[i].name,60)
   local side=i%2==0 and 2 or 1
   lengths[side]=math.max(lengths[side],Font.measure(names[i],{small=true}))
  end
  local wheelX=width-3-lengths[2]-3-33;local top=3
  s.moveHud={x=wheelX-3-lengths[1],y=top,w=lengths[1]+lengths[2]+39,h=count<=2 and 14 or 29,slots=states}
  for i=1,count do
   local right=i%2==0;local lower=i>2;local st=states[i]
   local qx,qy=wheelX+(right and 17 or 0),top+(lower and 15 or 0)
   s.hud:mark(qx,qy,16,14)
   local pressed=(s.movePress and (s.movePress[i]or 0)>love.timer.getTime())or st.held
   local alpha=(st.usable or st.active)and .96 or .36
   local fill=pressed and Style.edge or Style.cream
   g.setColor(fill[1],fill[2],fill[3],pressed and .96 or alpha)
   for _,p in ipairs(spans)do
    g.rectangle('fill',qx+(right and 15-p[1]or p[1]),qy+(lower and 13-p[2]or p[2]),1,1)
   end
   g.setColor(Style.ink[1],Style.ink[2],Style.ink[3],pressed and 1 or math.max(.6,alpha))
   for _,p in ipairs(spans)do if p.edge then
    g.rectangle('fill',qx+(right and 15-p[1]or p[1]),qy+(lower and 13-p[2]or p[2]),1,1)
   end end
   -- Thin warm rim keeps all four pieces legible against dark scenery.
   g.setColor(Style.rim[1],Style.rim[2],Style.rim[3],alpha)
   for _,p in ipairs(spans)do if not p.edge and not mask[p[1]..','..(p[2]-2)]then
    g.rectangle('fill',qx+(right and 15-p[1]or p[1]),qy+(lower and 13-p[2]or p[2]),1,1)
   end end
   local input=s.keyboard and tostring(i)or labels[i]
   local ix=qx+math.floor((16-Font.measure(input,{small=true}))/2)+(right and -1 or 1)
   local ink=pressed and Style.gold or Style.ink
   text(input,ix,qy-1+(pressed and 1 or 0),nil,{fg={ink[1],ink[2],ink[3],pressed and 1 or alpha},shadow={0,0,0,0},bg={0,0,0,0}})
   if st.active then
    g.setColor(Style.gold);g.rectangle('fill',ix,qy+12,Font.measure(input,{small=true}),1)
   end
   st.pressed=not not pressed;st.opacity=alpha
   local tw=Font.measure(names[i],{small=true})
   local x=right and wheelX+36 or wheelX-3-tw
   s.hud:mark(x-1,qy-1,tw+2,15)
   outlined(names[i],x,qy-1,not st.usable and not st.active)
   if st.cooldown>0 or st.charge>0 then
    local amount=st.charge>0 and st.charge or st.fraction
    if st.charge>0 then g.setColor(.4,.8,1,1)else g.setColor(.95,.72,.35,1)end
    local w=math.max(1,math.floor(tw*amount))
    g.rectangle('fill',right and x or x+tw-w,qy+12,w,1)
   end
  end
 end
 function C.drawTrainerArrow(s,a,width,height)
  -- Use the fighter's bearing even when target lock pulls the camera toward a foe.
  local red=s.ground.trainer
  local dx,dy=K.sim.normalize(red.x-a.x,red.y-a.y)
  local cx,cy=width/2,height/2
  local margin=9
  local distance=1/math.max(math.abs(dx)/(cx-margin),math.abs(dy)/(cy-margin))
  -- Start at the screen edge and move inward on the same bearing until the
  -- arrow clears the party cards, selectors and other visible HUD panels.
  while distance>0 do
   local x,y=math.floor(cx+dx*distance+.5),math.floor(cy+dy*distance+.5)
   local clear=true
   for _,box in ipairs(s.hud.widgets) do
    if x+margin>box.x and x-margin<box.x+box.w and y+margin>box.y and y-margin<box.y+box.h then
     clear=false
     break
    end
   end
   if clear then
    s.hud:mark(x-margin,y-margin,2*margin,2*margin)
    g.push('all')
    g.translate(x,y)
    g.rotate(math.atan2(dy,dx))
    g.setColor(.12,.13,.15,1)
    g.rectangle('fill',-7,-3,7,6)
    g.polygon('fill',-2,-6,8,0,-2,6)
    g.setColor(1,.80,.29,1)
    g.rectangle('fill',-6,-1.5,6,3)
    g.polygon('fill',-1,-4,6,0,-1,4)
    g.pop()
    return
   end
   distance=distance-4
  end
 end

 local unavailableShader
 function C.drawSelectors(s,width,height,outOfRange)
  local y=height-C.footer
  local mon=s.team[s.selectedSlot]or s.mon
  local name=mon and s.world.library.bodies[tostring(Pokemon.national(mon.species))].name or '--'
  local item=s.kitLabel or s.unionSeat and (s.keyboard and 'Hold R to concede' or 'Hold Back to concede') or Items.label(s)
  -- Keep connection details between the selectors, clear of the HP plate.
  local center=s.unionSeat and math.min(98,math.floor(width*.30))
  local maxWidth=math.floor((width-(center and center+16 or 14))/2)
  local pw=math.min(maxWidth,math.max(96,Font.measure(name,{small=true})+40))
  local iw=math.min(maxWidth,math.max(100,Font.measure(item,{small=true})+36))
  local boxes={{x=4,y=y,w=pw,h=30},{x=width-iw-4,y=y,w=iw,h=30}}
  if center then boxes[3]={x=math.floor((width-center)/2),y=y,w=center,h=30} end
  s.selectorHud={partyIcon=false,itemIcon=false,boxes=boxes}
  if outOfRange then
   unavailableShader=unavailableShader or g.newShader([[
    vec4 effect(vec4 color, Image image, vec2 uv, vec2 pixel) {
     vec4 source=Texel(image,uv)*color;
     float gray=dot(source.rgb,vec3(0.299,0.587,0.114));
     return vec4(vec3(gray*0.72),source.a);
    }
   ]])
   g.push('all')
   g.setShader(unavailableShader)
  end
  for _,r in ipairs(boxes)do s.hud:mark(r.x,r.y,r.w,r.h+2);Style.panel(r.x,r.y,r.w,r.h)end
  local icon=mon and Pokemon.monIcon(mon)
  if icon then
   local frame=math.floor(s.age*4)%icon.frames
   local r=boxes[1];Style.clip({x=r.x+3,y=y+3,w=30,h=24})
   g.setColor(1,1,1,1);g.draw(icon.image,icon.quads[frame],r.x+1,y-1);g.setStencilTest()
   s.selectorHud.partyIcon=true
  end
  local px,ix=boxes[1].x+34,boxes[2].x+30
  text(s.keyboard and '[ / ]  Tab' or '{DPAD_LEFTRIGHT}  Y',px,y+1,pw-40)
  text(name,px,y+13,pw-40)
  if center then
   local label=s.unionOpponent..' / '..s.route
   if Font.measure(label,{small=true})>center-10 then label=s.route end
   for i,line in ipairs({label,s.quality}) do
    local offset=math.max(5,math.floor((center-Font.measure(line,{small=true}))/2))
    text(line,boxes[3].x+offset,y+1+(i-1)*12,center-10)
   end
  end
  if s.unionSeat and not s.kitLabel then
   ix=boxes[2].x+6
   text('Trainer items off',ix,y+1,iw-12)
   text(item,ix,y+13,iw-12)
  else
   if s.item then s.selectorHud.itemIcon=BagChrome.drawItemIcon(s.item,boxes[2].x+5,y+4)end
   text(s.keyboard and 'Z / C  X' or '{DPAD_UPDOWN}  X',ix,y+1,iw-36)
   text(item,ix,y+13,iw-36)
  end
  for _,bar in ipairs({{x=px,w=pw-40,left=s.swapRemaining or 0,total=3},
   {x=ix,w=iw-36,left=math.max(0,(s.itemReady or 0)-s.world.time),total=Items.cooldown}})do
   if bar.left>0 then g.setColor(Style.gold);g.rectangle('fill',bar.x,y+27,math.floor(bar.w*math.min(1,bar.left/bar.total)),1)end
  end
  if outOfRange then g.pop() end
 end

 return C
end
