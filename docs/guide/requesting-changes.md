# Describing and testing a gameplay change

[Player guide](README.md) · [Setup and verification](../development.md#verify-a-change) · [Contributor instructions](../../AGENTS.md)

You can describe an implementable change in game terms. Give the starting situation, the action you take, and what a player should see afterward. A map, a roster slot, a distance or an exact HP threshold often tells the developer more than a guess about which file caused the behavior.

## A worked example

The current [held Leppa Berry](items.md#berries-and-berry-juice) triggers **below 20 stamina** and restores 50. Suppose you want it to work at exactly 20 as well. Here is a request you could hand to an agent.

> In the story demo, change the automatic Leppa Berry trigger to **20 stamina or below**. Test an active holder with no stamina-changing passive. At 19 stamina it should reach 69, at 20 it should reach 70, and at 21 it should keep the berry. Read the meter before the next regeneration tick. After a successful trigger, spend stamina again and confirm the consumed berry grants no second refill. Selecting Leppa from the battle Bag should still restore 25. Update the item guide after the behavior passes.

That example is a proposal. The guide’s item page describes the shipped rule. Exact values on both sides of the boundary let a tester distinguish a changed threshold from a larger refill or a faster regeneration rate.

## What to put in a request

| Include | An example that identifies the situation |
|---|---|
| Build and starting point | Story demo 0.33.0, macOS, controller, Fuchsia Gym, first visit, before speaking to Koga. For a rival, include your own starter and the encounter location. |
| The individual and its state | Koga’s second Koffing, roster slot 3, healthy, facing the player. For a player-controlled Pokémon, include the passive, held item and relevant equipped move. |
| Steps in order | Name the doorway, tile, target, direction, move, button or menu option. Include the state that existed before the action, such as a wet floor. |
| Current and desired outcomes | Describe what you can see or measure. If you have only played once, give that observation separately from a guess about the underlying chance. |
| Cases for testing | Describe one case that should trigger, one nearby case that should behave differently, and what should happen when the action is repeated or the map re-entered. |
| The relevant guide entry | Link the named move, boss, item or map. Mention which entry needs an update once the rule changes. |

For a probability change, specify what counts as **one attempt**. A pellet, a whole move, an accepted wild encounter and a step in grass have different denominators. For a route change, name the trainer or flag that opens passage and try both directions. For a move that makes terrain, test the attack itself and then a second fighter walking over what it left behind.

## Finding the right reference

| Design question | Read as a player | Where an agent can check the rule |
|---|---|---|
| What should this move cost and what happens when it lands? | [Moves](moves.md) and [terrain](terrain.md) | [Combat rules](../../combat/rules/), [loadouts](../../runtime/mod/loadout.lua), [move summaries](../../runtime/mod/move_summaries.lua) and [surface effects](../../runtime/mod/surfaces.lua) |
| Which Pokémon can roll an ability and when does it fire? | [Passive abilities](passives.md) | [Type pools and shared triggers](../../runtime/mod/type_passives.lua) and the type-specific passive files beside it |
| Which boss, roster slot or encounter tier changes? | [Boss rosters](bosses.md) and [opponent AI](opponents.md) | [Early bosses](../../runtime/mod/gym_movesets.lua), [late bosses](../../runtime/mod/late_boss_parties.lua), [planner](../../runtime/mod/tactical_ai.lua) |
| Where does a Pokémon appear? | [Encounter atlas](encounters.md) and [Safari Zone](safari.md) | [Habitat changes](../../runtime/mod/encounters.lua), [wild frequency](../../runtime/mod/wild_frequency.lua), [Safari wildlife](../../runtime/mod/safari_wildlife.lua) |
| Does this change the layout, a story event, or access from the air? | [Maps](maps.md), [quests](quests.md), [travel](travel.md) | [Saved layouts](../../runtime/mod/map-defaults.json), [story triggers](../../runtime/mod/map_story.lua), [flight access](../../runtime/mod/flight_access.lua) |
| What does the player equip, select or press? | [Items](items.md) and [controls](controls.md) | [Battle Bag](../../runtime/mod/items.lua), [held items](../../runtime/mod/held_items.lua), [input](../../runtime/mod/main.lua), [Known Moves screen](../../runtime/mod/summary_moves.lua) |

## Playing a test on a separate save

Run the [OS Setup script](../development.md#set-up-a-development-profile) with `--identity kanto-rush-test` to create a separate profile. Open `Play-Kanto-Rush-test` to use that profile. Use the regular Play launcher for your usual game. For the command-line launcher, the identity option goes **before** the action, as in `python play.py --identity kanto-rush-test play`.

Setup’s automated check starts a new game and plays the first rival fight. For a change to Koga, a Safari throw or a late ferry quest, also test the named encounter and record the outcome. An agent can report which cases it exercised and give a player the starting conditions for the ones that need a controller or a later save. [Verification route](../../runtime/verify.lua)
