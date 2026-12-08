-- The quad has no texture. Sample its silhouette and palette once per arena
-- pixel so a curling flame keeps square edges at any display scale.
local g = love.graphics
local shader, quad
local source = [[
  extern vec4 shape; // radius, tongue length, half-extent in pixels, phase
  extern vec2 tail;
  extern number style;
  vec4 effect(vec4 color, Image unused, vec2 uv, vec2 screen) {
    vec2 pixel = floor(uv * (2.0 * shape.z)) + 0.5 - shape.z;
    float radius = shape.x, reach = shape.y, phase = shape.w;
    float along = dot(pixel, tail);
    float across = dot(pixel, vec2(-tail.y, tail.x));
    float rise = clamp(along / reach, 0.0, 1.0);
    float curl = sin(rise * 6.0 - phase) * radius * rise * 0.82;
    float width = radius * (1.0 - 0.94 * rise);
    float tongue = (1.0 - abs(across - curl) / width) * (1.0 - rise);
    float heat = 1.0 - length(vec2(across, along * 1.12)) / radius;
    if (along > 0.0) {
      heat = max(heat, tongue);
      // A shorter tongue splits from the first as the fuel rises.
      float fork = across + radius * (0.35 + rise * 1.35);
      float split = 1.0 - abs(fork + 0.3 * curl) / (0.55 * width);
      heat = max(heat, max(0.0, split) * (0.75 - rise));
      // Hot pockets drift down the stream, breaking up the bands of color.
      heat += 0.15 * sin(phase - rise * 8.0 + across / radius) * clamp(heat * 5.0, 0.0, 1.0);
    }
    if (style == 1.0) {
      // Five tapering arms keep Fire Blast legible while the edges flicker.
      float angle = atan(pixel.y, pixel.x) + 1.5708;
      float twist = 0.15 * sin(phase + length(pixel) * 0.35);
      float spoke = pow(0.5 + 0.5 * cos(5.0 * (angle + twist)), 3.0);
      float rim = radius * (0.45 + 0.55 * spoke + 0.035 * sin(3.0 * angle + phase));
      heat = 1.0 - length(pixel) / rim;
    }
    if (heat <= 0.0) discard;
    vec3 edge = vec3(0.68, 0.19, 0.13), mid = vec3(0.98, 0.37, 0.10);
    vec3 gold = vec3(1.00, 0.72, 0.18), core = vec3(1.00, 0.95, 0.62);
    if (style == 2.0) {
      edge = vec3(0.29, 0.18, 0.53); mid = vec3(0.53, 0.39, 0.88);
      gold = vec3(0.60, 0.78, 1.00); core = vec3(0.91, 0.97, 1.00);
    } else if (style == 3.0) {
      mid = vec3(1.00, 0.59, 0.12); gold = vec3(1.00, 0.85, 0.35);
      core = vec3(1.00, 1.00, 0.85);
    }
    vec3 ink = heat < 0.14 ? edge : heat < 0.39 ? mid : heat < 0.68 ? gold : core;
    return vec4(ink, color.a);
  }
]]

-- Dimensions are in arena pixels. The root sits on the projectile position.
local profiles = {
  EMBER = {radius=3, reach=7},
  FLAMETHROWER = {radius=4, reach=13},
  FIRE_BLAST = {radius=16, reach=12, style=1},
  WILL_O_WISP = {radius=4, reach=10, style=2},
  SACRED_FIRE = {radius=5, reach=15, style=3},
}

return function(p, x, y, progress, tune)
  local name = p.key:match(":MOVE_(.+)$")
  local profile = profiles[name]
  if not profile then return false end
  if not shader then
    shader = g.newShader(source)
    quad = g.newMesh({{-1,-1,0,0},{1,-1,1,0},{1,1,1,1},{-1,1,0,1}}, "fan", "static")
  end

  local radius, reach = profile.radius, profile.reach
  local dx, dy = -p.dx, -p.dy
  if p.grounded then
    dx, dy = 0, -1
    reach = reach * (1 - 0.5 * math.min(1, p.grounded / tune.ground_seconds))
  elseif name == "FLAMETHROWER" then
    radius = radius + 2 * progress
    reach = reach + 9 * progress
  end
  if not p.grounded and name ~= "FIRE_BLAST" then
    -- Buoyancy bends the tips upward while the root follows the shot.
    if name == "WILL_O_WISP" then
      dx, dy = dx * 0.3, dy * 0.3 - 1
    else
      dy = dy - 0.43
    end
    local length = math.sqrt(dx * dx + dy * dy)
    dx, dy = dx / length, dy / length
  end

  -- Animate on the combat clock. Stagger successive shots in the same cast.
  local phase = math.floor(p.age * 18) * 0.81 + (p.shot or 1) * 2.4 + (p.attack and p.attack.id or 0) % 31
  local extent = math.ceil(math.max(radius, reach) * 1.2 + 1)
  local alpha = tune.projectile_fade_fraction and math.min(1, (1-progress) / tune.projectile_fade_fraction) or 1
  g.setColor(1, 1, 1, alpha)
  g.setShader(shader)
  shader:send("shape", {radius, reach, extent, phase})
  shader:send("tail", {dx, dy})
  shader:send("style", profile.style or 0)
  g.draw(quad, math.floor(x+0.5), math.floor(y+0.5), 0, extent, extent)
  return true
end
