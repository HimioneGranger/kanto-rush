-- Two practice pieces and four synthetic moves. No game data required.
local function move(name, species, kind, range, speed, damage, cooldown, windup)
  local events = {}
  for i = 1, 8 do events[i] = {ticks = windup} end
  return {name = name, release_events = events, adaptation = {
    species = species, kind = kind, range = range, speed = speed, damage = damage,
    cooldown = cooldown, radius = 5, recovery = .2, sure_hit = true,
  }}
end

return {
  timebase = {seconds_per_tick = 1 / 60},
  arena_rules = {
    world = {width = 320, height = 190, walls = {}},
    actor_defaults = {
      ground_radius = 7, hurt_radius = 8, hurt_offset = {0, 0},
      emitter_offset = {0, 0}, emitter_forward = 9, speed = 64, max_hp = 100,
    },
    combat = {melee_active_seconds = .1, hurt_seconds = .16, invulnerability_seconds = .12},
    dodge = {distance = 36, duration = .22, cooldown = .8, recovery = .08,
      invulnerable_start = .035, invulnerable_end = .16, trail_interval = .035,
      trail_lifetime = .16, animation_speed = 2.8},
    actors = {
      {species = 1, position = {75, 95}, facing = 2, moves = {"pulse", "jab", "bolt", "blast"}},
      {species = 2, position = {245, 95}, facing = 6, moves = {"bump", "spark"}},
    },
  },
  moves = {
    pulse = move("Pulse", 1, "projectile", 200, 160, 14, .65, 6),
    jab = move("Jab", 1, "melee", 24, 0, 24, .5, 4),
    bolt = move("Bolt", 1, "projectile", 320, 300, 18, 1.4, 8),
    blast = move("Blast", 1, "projectile", 120, 120, 36, 2, 18),
    bump = move("Bump", 2, "melee", 22, 0, 12, .8, 10),
    spark = move("Spark", 2, "projectile", 160, 110, 10, 1.3, 17),
  },
}
