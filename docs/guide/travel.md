# Flight, badges and getting around

[Player guide](README.md) · [Controls](controls.md) · [Edited map atlas](maps.md) · [People and quests](quests.md)

Fly lets you steer over the region and choose a landing tile. If you can see Celadon from the air but cannot reach it yet, check three things on the ground first. **Visit the town**, **clear the trainers on the approach**, and **pass the local story gate**. The minimap darkens closed areas, including individual sections of a route.

## Your first flight

1. Earn the **Thunder Badge** from Lt. Surge. In a normal story run, use Cut to reach the **HM02 house on the northern path of Route 16**. Teach Fly to a compatible party member.
2. On eligible outdoor ground, click the left stick to use the first eligible flier, or choose **Fly** from its party menu. Use the stick, D-pad or direction keys to steer. Release movement to hover.
3. Follow the moving player marker on the minimap. Violet squares mark towns. Steer over walkable, unoccupied ground on a real map and press Confirm (A) or click the left stick to land. The scenery joining distant maps has no landing tiles.
4. If you meet a locked boundary, fly back along the approach or land and finish it on foot. You can fly over ordinary obstacles inside an open area. A paid Safari visit has its own travel restrictions.

[Flight controls and landing](../../runtime/mod/field_flight.lua) · [Minimap](../../runtime/mod/flight_minimap.lua)

## When a route opens

A section generally opens to flight with **at most one eligible first-battle trainer still undefeated**. Two remaining keeps it closed. A double battle sharing one victory flag counts once. Rematches are optional. A later section can include the earlier section’s trainers in its count. A required story encounter can still block passage even when the count is low enough. Towns also require a recorded ground, Surf or ferry visit. [Trainer clearance](../../runtime/mod/flight_trainers.lua) · [Story and visit gates](../../runtime/mod/flight_access.lua)

| If the map is dark here | What to check on the ground |
|---|---|
| Cerulean and Route 24 | Fight the rival, each bridge trainer and the Rocket recruiter. Their positions open successive segments toward Bill on Route 25. |
| Lavender, Celadon, Routes 7–8 | Emerge from Rock Tunnel on the Lavender side. The northern Pokémon Center and the Surf approach to the Power Plant have separate clearance. The Plant’s isolated rear exit opens after emerging there or resolving Zapdos. |
| Saffron | Give Tea to a gate guard. Rescue Mr. Fuji for the Silph Co. approach. Clear the Rockets for guarded buildings including Sabrina’s Gym. |
| Route 16, Cycling Road, Fuchsia | The northern HM house is accessible while Snorlax sleeps. For Cycling Road, bring the Bicycle and open an entrance. Route 12’s Snorlax or an accessible sea approach also leads to the southern roads. |
| Routes 19–21 | Route 19’s beach has its own roster. Offshore approaches need Surf. On Route 20 the first Seafoam coast reached counts its own trainers, then the far coast uses both rosters. Route 21’s two halves share a count. |
| Viridian and Cinnabar Gyms | Viridian checks badges two through seven. Find the Secret Key in Pokémon Mansion to open Blaine’s doorway. |
| League and Indigo Plateau | Defeat the late Route 22 rival when present. Pass each Route 23 badge guard, Surf the water crossing, come out of Victory Road’s northern exit, then visit the Plateau. |
| Sevii Islands | Use the ferry between separate island groups. Kindle Road’s shore opens before its Surf section. Mt. Ember’s upper trail follows Strength and its summit passage. Beat the Three Island bikers to open Bond Bridge. The Rocket Warehouse and Dotted Hole keep their doorway events. |

An older save may need to walk out of a cave again to record which side it reached. A previously visited Indigo Plateau or an already resolved Zapdos or Moltres encounter can also establish the corresponding exit.

## Badges and field moves

| Badge | Access or battle bonus |
|---|---|
| Boulder · Brock | Flash outside battle. Player Pokémon gain 10% Attack in battle. |
| Cascade · Misty | Cut trees. A controlled follower can also cut a nearby tree with its equipped Cut move. |
| Thunder · Lt. Surge | Fly. Your Pokémon walk 10% faster in battle and while you [control your follower](controls.md#on-foot). |
| Rainbow · Erika | Strength to push boulders. |
| Soul · Koga | Surf. Player Pokémon gain 10% Defense in battle. |
| Marsh · Sabrina | Rock Smash to break cracked rocks. |
| Volcano · Blaine | Waterfall. Player Pokémon gain 10% Special Attack and Special Defense in battle. |
| Earth · Giovanni | Completes the eight badges for the Pokémon League. |

HM field use and combat buttons are separate. Once the badge and HM are acquired, the flight route checks for Surf or Strength also recognize the saved HM gift or the HM in your Bag. [Badge explanations](../../runtime/mod/field_dialogue.lua) · [Field access checks](../../runtime/mod/flight_access.lua) · [Known Moves](controls.md#known-moves)
