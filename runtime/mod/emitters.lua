-- Native-pixel mouth anchors relative to the feet at the release pose.
-- S, SE, E, NE, N, NW, W, SW. Occluded mouths use the head's forward edge.
-- Extend by species + body clip: not every move fires from the mouth.
local E={}
E.anchors={
 ['body.095.03']={{0,-24},{8,-28},{13,-33},{10,-32},{0,-33},{-10,-32},{-13,-33},{-8,-28}},
 ['body.130.03']={{0,-28},{11,-31},{14,-36},{12,-41},{0,-42},{-12,-41},{-14,-36},{-11,-31}},
 ['body.130.11']={{0,-3},{25,-11},{38,-30},{23,-35},{0,-37},{-23,-35},{-38,-30},{-25,-11}},
}
function E.capture(world,a,cast,recipe)
 if recipe.adaptation.species~=a.species then return end -- Mirror uses the copying actor's own emitter.
 local anchors=E.anchors[recipe.body_clip]
 local kind=recipe.adaptation.kind
 if not anchors or (kind~='beam' and kind~='projectile') then return end
 local native=anchors[cast.facing+1];local size=a.mistyScale or 1
 local mouth={native[1]*size,native[2]*size}
 local ox,oy=a.emitterX+cast.dx*a.emitterForward,a.emitterY+cast.dy*a.emitterForward
 local converge=recipe.adaptation.range
 -- Elevation is presentation, separate from the ground-plane combat ray.
 -- Artwork meets the ray at intended contact: no extra range or wall bypass.
 local target=world.target and world.target(a)or world.actors[a.id==1 and 2 or 1]
 if target and target.hp>0 then
  local tx,ty=target.x+target.hurtX-a.x-ox,target.y+target.hurtY-a.y-oy
  local along=tx*cast.dx+ty*cast.dy
  if along>0 then converge=math.min(converge,along) end
 end
 return {x=mouth[1]-ox,y=mouth[2]-oy,distance=math.max(1,converge),groundOffset=-a.emitterY}
end
function E.offset(emission,distance)
 if not emission then return 0,0 end
 local amount=math.max(0,1-math.max(0,distance)/emission.distance)
 return emission.x*amount,emission.y*amount
end
-- Visual origin of the projectile, including the mouth anchor and landing arc.
function E.projectilePosition(w,p,t,sim)
  local progress=(p.distance or 0)/math.max(1,p.range or t.range or 1)
  local ex,ey=E.offset(p.emission,p.distance)
  local height=t.ground_seconds and math.max(0,2*progress-1)^2*sim.projectileGroundLift(w,p) or 0
  local arc=t.arc_height and t.arc_height*math.sin(math.pi*progress) or 0
  return p.x+ex,p.y+ey+height-arc,progress,arc
end
return E
