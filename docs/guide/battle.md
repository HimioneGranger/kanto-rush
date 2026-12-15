# Your first field battles

[Player guide](README.md) · [Control reference](controls.md) · [Move index](moves.md) · [Opponent AI](opponents.md)

## From Oak’s lab to Route 1

1. Choose **New Game**, choose your [New Game options](controls.md#new-game-options) and finish creating your trainer. Leave your house and head north from Pallet Town. Follow him back to the lab, pick a starter, then walk toward the exit. The rival challenges you.
2. When the combat tutorial finishes, move **your Pokémon** with the left stick or WASD. Red stays behind. Face the other starter, move into range and try one of the attacks on your four shoulder buttons or number keys 1–4.
3. Watch the opponent begin an attack. Step to the side of its path or dodge with A / Space. Leave **10 stamina** for a dodge. While a move is cooling down you can reposition or use another ready move.
4. After the battle, open the lead’s **Known Moves** with LB or M. Highlight a move to read it or put it on an input. Press X on an open stretch of the overworld to try your follower’s moves. Press X again to return to Red. [Controls and settings](controls.md)

## Does Speed matter?

**Speed sets your Pokémon’s walking pace in battle and when you [control your follower with X](controls.md#on-foot).** Each species has a natural pace determined by its base Speed. The Speed on your Pokémon’s summary determines where it falls between 75% and 150% of that pace. Early Speed gains make the biggest difference. At level 25, Rapidash covers about three tiles for every two Slowpoke walks.

Opponents use the same rule. If a Pokémon levels up or evolves between opponents, its pace updates before fighting resumes. Speed leaves attack startup, shot speed, cooldowns, dodges, stamina recovery and escape time unchanged.

Here’s how many tiles each Pokémon walks in one second at full stick tilt on clear ground. These examples use a neutral nature, 15 Speed IVs, no EVs and no bonuses. You can try these levels in the [Combat Lab](combat-lab.md), even below the usual evolution level.

| Pokémon | Lv. 1 | Lv. 10 | Lv. 25 | Lv. 50 | Lv. 100 |
| --- | ---: | ---: | ---: | ---: | ---: |
| Slowpoke | 1.50 | 1.99 | 2.43 | 2.74 | 3.00 |
| Wartortle | 2.04 | 2.73 | 3.29 | 3.73 | 4.08 |
| Charmander | 2.10 | 2.80 | 3.39 | 3.84 | 4.20 |
| Pikachu | 2.27 | 3.04 | 3.67 | 4.16 | 4.54 |
| Rapidash | 2.35 | 3.13 | 3.80 | 4.30 | 4.71 |
| Electrode | 2.50 | 3.34 | 4.04 | 4.58 | 5.00 |

The [walking formula](../../runtime/mod/damage.lua) compares your Pokémon’s Speed with the level 1 and level 100 Speed stats for its species using the example settings above. A Speed-boosting nature or training can help it reach the ceiling early. Terrain, [Fleet](passives.md#passive-fleet) and other movement effects apply afterward.

The [Thunder Badge](travel.md#badges-and-field-moves) adds 10% to your Pokémon’s walking pace in story battles and follower practice. In battle, [X Speed](items.md#using-the-battle-bag) gives a 50% walking boost for 10 seconds. For faster attack startup, try [Quick Claw](items.md) for the holder’s first four move uses. [Field controls](../../runtime/mod/main.lua) · [Movement and timing](../../runtime/kernel/sim.lua)

## Move clashes

Meet a single-hit strike head-on with another single-hit strike, or intercept an airborne shot with a shot of your own. Time it so the attacks touch before either lands. A swing cannot block a shot.

**Melee timing.** Once one strike is active, the other can tie in the last **50 ms of its windup** (about three frames at 60 FPS). Both strikes must already be aimed and positioned to touch. Two windups cannot clash, and the grace window never lets a move deal damage early.

**Check base power in Known Moves.** If the weaker attack has at least half the stronger attack’s power, both cancel. Scratch (40) can stop Drill Peck (80) exactly at the limit. Tackle (35) loses to Drill Peck, which continues and can still hit. Speed gives no tie-break.

- **Melee.** Each Pokémon must aim within 60° of the direction toward its opponent. On a tie, both Pokémon flash and the camera shakes during a 220 ms freeze. Each slides back up to eight pixels (half a tile) during the 0.15-second recovery and gets back **half the stamina it spent**. Cooldowns and the delay before stamina regenerates continue normally. A breakthrough requires two active strikes and gives no refund.
- **Shots.** Only the colliding shots are consumed on a tie. The rest of a volley keeps flying. Shots give no stamina refund. [Elemental reactions](terrain.md#projectiles-cover-and-switching) take priority over power.
- **Exceptions.** Beams, held streams, grabs, multi-hit melee moves, status moves and ground hazards keep their usual behavior. Attacks without a defined base power skip the ordinary power comparison.

## Why an attack can miss

**Range and direction.** Lock-on points attacks toward a target. A shot takes time to arrive, a rush needs a clear lane, and a short swipe connects only within reach. You can use the right stick or IJKL to aim ahead of a moving target. Cover, movement, a dodge or an evasion effect can defeat an otherwise well-timed attack.

**Melee knockback.** When a strike like Scratch lands, your Pokémon stops its automatic step toward the foe. A lunging move like Frustration carries you forward after impact and adds the remaining forward travel to its shove. An early hit pushes the foe farther than a hit at the end of the lunge. Walls can still cut the shove short.

**Directional influence (DI).** Hold the movement stick, WASD or arrows sideways to steer a shove, even while flinching. Against a Flamethrower coming from your left, hold up or down to slide out of the stream. Full sideways input turns the shove by 45°. A lighter tilt turns it less. You can change direction during the slide. Grabs, pulls and recoil follow their own paths.

**Startup, contact and recovery.** Startup runs from pressing the button until the move begins to threaten its target. During recovery the fighter is finishing the action. Cooldown determines when that particular move can be used again. If a foe interrupts startup, the move has at most one second of cooldown left. For a held stream, startup ends with the first shot. For a move that holds or charges, press and release are separate decisions. Check its individual entry before judging its timing. [Field move index](moves.md) · [Terrain and projectile interactions](terrain.md)

**Damage and status.** Physical moves use Attack against Defense. Special moves use Special Attack against Special Defense. The type matchup still matters. A status move can create an opening, patch the ground or protect the user. Watch the condition icon and the fighter’s movement to see which effect actually landed.

| Condition | What you can observe |
|---|---|
| Sleep or freeze | The target is briefly unable to act. A hit can wake a sleeping target or crack the ice. |
| Burn or poison | HP drops over time. Burn also weakens physical attacks. Toxic is a distinct poison effect. |
| Numbness | Walking slows and stamina is harder to recover. The paralysis remedies treat this field condition. |
| Confusion | Movement or aim can sway. A Persim Berry or the appropriate remedy clears it. |
| Stagger, root or slow | A hit briefly interrupts an action, holds the fighter in place, or reduces its movement. Individual moves specify the effect and duration. |

[Conditions and capture status](../../runtime/mod/conditions.lua) · [Status remedies](items.md#using-the-battle-bag)

## Your first catch and your first group

On Route 1, walk through grass once you have Poké Balls. Weaken a wild opponent, then select a ball with D-pad up/down or Z/C and use it with X while in range of Red. Regular wild fights throw at the **selected living opponent**. A Dive Ball also checks whether that opponent is in water. The Safari Zone gives Red a separate aimed throw. [Battle items](items.md) · [Safari Zone](safari.md)

If you enabled **Shuffle wild encounters**, some hard-to-catch species are [easier to catch at low levels](encounters.md#catching-low-level-pokémon).

If two or three wild Pokémon appear, press B or E to change targets. A successful catch can leave opponents still fighting. After the catch screens, check your target again. A catch can join your party or go to an available PC slot when the party is full. To leave an escapable wild battle, hold Back / R for one second. [Wild group encounters](encounters.md) · [Capture sequence](../../runtime/mod/capture.lua)

## Switching, rewards and evolution

Browse teammates with D-pad left/right or the bracket keys and send one out with Y / Tab. During a voluntary switch you need a healthy replacement, a ready switch timer and enough proximity to Red. The bench recovers stamina more slowly. A good reason to switch is a terrain advantage, such as bringing a [Water Skin](passives.md#passive-water-skin) user onto a wet patch. [Stamina and distance](controls.md#in-a-field-battle) · [Water passives](passives.md#water)

**Party EXP Share is off by default.** Pokémon that fought the defeated opponent earn EXP. A benched Pokémon can also earn EXP by holding an [Exp. Share](items.md). To split the base award among all eligible teammates, turn on [Party EXP Share](controls.md#options-and-display) in Battle Options.

In a multi-opponent battle the game can award experience, offer a new move and run an evolution before the next opponent enters or the surviving opponents resume. A final knockout resolves its closing dialogue before evolution. Reopen Known Moves afterward to check the evolved Pokémon’s options. [Experience and move learning](../../runtime/mod/experience.lua) · [Reward sequence](../../runtime/mod/reward_flow.lua) · [Solo evolutions](quests.md#evolving-without-a-trade)
