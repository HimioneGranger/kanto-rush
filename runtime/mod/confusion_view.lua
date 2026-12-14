-- Bend the completed field in native pixels, before dialogue and the combat HUD.
local g = love.graphics
local shader
local copies = {}
local source = [[
extern vec2 imageSize;
extern vec2 viewSize;
extern number age;
extern number strength;
vec4 effect(vec4 color, Image field, vec2 uv, vec2 screen) {
    vec2 pixel = uv * imageSize;
    // Tilt gives upright actors an overscan margin. Align the waves on both planes.
    vec2 p = pixel - (imageSize - viewSize) * 0.5;
    float phase = age * 2.65;
    vec2 bend = vec2(3.8 * sin(p.y * 0.053 + phase)
                   + 1.4 * sin(p.x * 0.025 + p.y * 0.031 - phase),
                     2.4 * sin(p.x * 0.043 - phase * 0.82));
    vec2 margin = min(p, viewSize - p);
    vec2 offset = strength * bend * smoothstep(vec2(0.0), vec2(8.0), margin);
    return Texel(field, clamp(pixel + offset, vec2(0.5), imageSize - 0.5) / imageSize) * color;
}
]]

local function distort(viewWidth, viewHeight, upright, status)
  local original = g.getCanvas()
  if not original then return end
  local width, height = original:getDimensions()
  local slot = upright and 2 or 1
  local copy = copies[slot]
  if not copy or copy:getWidth() ~= width or copy:getHeight() ~= height then
    if copy then copy:release() end
    copy = g.newCanvas(width, height, {dpiscale = 1})
    copy:setFilter('nearest', 'nearest')
    copies[slot] = copy
  end
  shader = shader or g.newShader(source)
  shader:send('imageSize', {width, height})
  shader:send('viewSize', {viewWidth, viewHeight})
  shader:send('age', status.elapsed)
  shader:send('strength', .6 * math.min(1, status.elapsed / .22, status.remaining / .30))

  g.push('all')
  g.origin()
  g.setScissor()
  g.setShader()
  g.setColor(1, 1, 1, 1)
  g.setBlendMode('replace', 'premultiplied')
  g.setCanvas(copy)
  g.draw(original)
  g.setCanvas(original)
  g.setShader(shader)
  g.draw(copy)
  g.pop()
end

return function(s, options)
  local player = s.world.actors[s.unionSeat or 1]
  if player.hp <= 0 or s.transfer or s.cut or s.captureTransition or s.rewardUI or s.evolving or s.world.winner then return options end
  local status = player.statuses.confuse
  if not status then
    for _, actor in ipairs(s.world.actors) do
      local cast = actor.attack
      if actor.hp > 0 and not actor.withdrawn and cast and s.world.library.moves[cast.key].tuning.revision == 's_psychic' then
        status = {elapsed = cast.age, remaining = math.huge}
        break
      end
    end
  end
  if status then
    options.fieldEffect, options.fieldEffectState = distort, status
  end
  return options
end
