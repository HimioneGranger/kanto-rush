# Run one Kanto Rush encounter outside the story

[Kanto Rush](https://github.com/imp-tea/kanto-rush) was created by [imp-tea](https://github.com/imp-tea). This example uses the existing [simulation](../runtime/kernel/sim.lua) with two geometric practice pieces, synthetic moves and a minimal LÖVE host. It needs no ROM, installation profile or engine checkout.

## Try it

From the repository root, with Python 3 and LÖVE 11.5 on your path, run

```sh
python standalone/export.py
love build/standalone
```

The first command copies the example, license and selected kernel modules to the disposable `build/standalone` directory. Edit the sources in this checkout and rerun the export after changes. To run the headless checks after export, use `luajit tests/standalone.lua`.

| Action | Keyboard and mouse | First connected gamepad |
| --- | --- | --- |
| Move and aim | WASD and mouse | Left and right sticks |
| Use a move | 1–4 or left click for Pulse | RT, RB, LT, LB |
| Dodge | Space | A |
| Try a capture | C | X |
| Hand off | B | B |
| Restart | R | Start |

The gamepad takes priority while connected. Hold Pulse to repeat, tap the other moves to cast once. Try dodging through a shot, then close the gap for Jab. The practice host accepts a capture at one-third HP or below. Handing off ends the demo and returns the remaining HP. The example never changes a party, bag or save.

## Bring your own host

Use [battle.lua](battle.lua) with the same `sim` module and a prepared two-actor library. The exported example uses [demo.lua](demo.lua). A host with an assembled Kanto Rush kernel can pass `kernel.sim` instead. Supply the corresponding species scales, move recipes and any move-specific field hooks your loadout needs. The example does not load the story's generated assets or install its special move handlers.

```lua
local Battle = require("battle")
local fight = Battle.new(require("sim"), require("demo"), {
  hp = 80, maxHP = 100, foeHP = 50, foeMaxHP = 100,
  repeatPrimary = true,
  onFinish = function(result) print(result.reason, result.hp, result.foeHP) end,
})
fight:update(1/60, {mx=1, my=0, aimx=245, aimy=95, moves={true}})
```

- Call `update(dt, input)` once per host update with seconds, a movement vector, an optional aim point in arena pixels, up to four button values and a `dodge` button. Buttons may be booleans or normalized pressures. The adapter samples edges and steps the simulator at 120 Hz with at most 100 ms of catch-up per update.
- Draw from `fight.world`, `fight.player` and `fight.foe`. The kernel exposes actor facing, attack state, cooldowns, projectiles and effects. Use its `poses` module with your own clips for animation. Rendering never advances the encounter.
- Optional callbacks follow the kernel conventions. Use `opponent(world, id)` to replace the default AI, `canAttack(actor, key)` for eligibility, `payAction(actor, key)` for costs including dodge, and `onEvent(event)` for feedback. Return true from the cost hook to accept the action. Queue transitions until after the simulation step.
- Start a throw with `local request = fight:beginCapture()`. A non-nil request pauses combat and contains the target species, HP and maximum HP. Keep that exact table and pass it to `fight:resolveCapture(request, caught)` with a boolean. Stale or duplicate results return false. A miss or cancellation resumes combat after releasing held action buttons. The host decides capture odds, inventory costs and storage.
- Call `fight:handoff()` outside a pending throw to return control. `onFinish(result)` runs once for win, loss, draw, capture (`caught`) or handoff. The result includes both remaining HP values. The host owns persistent state and any transition into another battle mode.

## Attribution

Original Kanto Rush by imp-tea, based on [Gen1Recomp](https://github.com/bryanthaboi/gen1recomp) by BOIS CLUB GAMES, LLC. The standalone adapter, example and tests were contributed by HimioneGranger on December 17, 2026. The original kernel is used unchanged. See [LICENSE.MD](../LICENSE.MD) for GPLv3 and the additional Section 7 terms.
