-- Rasterize a curved bracket directly on the native world-pixel grid.
local A={}
local function round(n) return math.floor(n+.5) end
function A.visible(s,a)
 return a.id==(s.unionSeat or 1) and a.hp>0 and not a.withdrawn and (not a.lockTarget or a.manualAim or a.statuses.confuse)
  and not s.cut and not s.transfer and not s.page and not s.ball and not s.outcome
  and not s.introPrompt and (s.intro or 0)<=0 and not s.world.winner
end
function A.geometry(radius,dx,dy)
 local length=math.sqrt(dx*dx+dy*dy)
 if length==0 then dx,dy,length=1,0,1 end
 dx,dy=dx/length,dy/length
 local pixels,tip={},{}
 local seen,tipSeen={},{}
 local function pixel(x,y,isTip)
  x,y=round(x),round(y)
  local key=x..':'..y
  if not seen[key] then seen[key]=true;pixels[#pixels+1]={x,y} end
  if isTip and not tipSeen[key] then tipSeen[key]=true;tip[#tip+1]={x,y} end
 end
 local previous
 local function point(forward,side,isTip)
  local x,y=forward*dx-side*dy,forward*dy+side*dx
  if previous then
   local steps=math.max(1,math.ceil(math.max(math.abs(x-previous[1]),math.abs(y-previous[2]))*2))
   for i=0,steps do
    local t=i/steps;pixel(previous[1]+(x-previous[1])*t,previous[2]+(y-previous[2])*t,isTip)
   end
  else pixel(x,y,isTip) end
  previous={x,y}
 end
 point(-3,-radius+2,false)
 local steps=math.ceil(math.pi*radius*2)
 -- An even count places a vertex exactly on the unsnapped aim vector.
 steps=steps+steps%2
 for i=0,steps do
  local angle=-math.pi/2+math.pi*i/steps
  local r=radius+5*math.max(0,1-math.abs(angle)/.24)
  point(r*math.cos(angle),r*math.sin(angle),math.abs(angle)<.28)
 end
 point(-3,radius-2,false)
 return pixels,tip
end
local cached
function A.heading(s,a,sim)
 local dir=a.previewAim or s.unionSeat and s.sides[s.unionSeat] or s
 if not a.statuses.confuse then return dir.ax,dir.ay end
 local cast=a.attack
 if cast then
  local kind=sim.config(s.world.library.moves[cast.key]).kind
  if kind~='self' and kind~='area' then return cast.dx,cast.dy end
 end
 local b=s.world.actors[a.lockTarget]
 if not a.manualAim and b and sim.trackable(b) then
  local aim=b.substitute or b
  return sim.aimDirection(a,aim.x+aim.hurtX-a.x-a.emitterX,aim.y+aim.hurtY-a.y-a.emitterY)
 end
 return sim.aimDirection(a,dir.ax,dir.ay)
end
function A.draw(s,a,body,x,y,sim)
 if not A.visible(s,a) then return end
 local radius=math.ceil(math.max(10,a.r+4,math.min(24,body.idle_width*.45)))
 local dx,dy=A.heading(s,a,sim)
 if not cached or cached.radius~=radius or cached.dx~=dx or cached.dy~=dy then
  local pixels=A.geometry(radius,dx,dy)
  cached={radius=radius,dx=dx,dy=dy,pixels=pixels}
 end
 local pixels=cached.pixels
 local g=love.graphics
 x,y=round(x),round(y)
 g.setColor(1,.88,.45,1)
 for _,p in ipairs(pixels) do g.rectangle('fill',x+p[1],y+p[2],1,1) end
end
return A
