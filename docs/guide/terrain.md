# The battlefield and its terrain

[Player guide](README.md) · [Field moves](moves.md) · [Passive abilities](passives.md) · [Map atlas](maps.md)

Try this on Route 1 with a Fire move. Aim **Ember** into dry, tall grass and watch where the fire spreads. Now wet a patch of the same grass with **Water Gun** before firing Ember into it. The first heat on wet grass makes steam and dries the patch. A subsequent flame can ignite the grass. The order of two attacks can change whether a fighter takes damage just by standing still.

## Reading the ground

| What you see | What it does | How to use or counter it |
|---|---|---|
| Dry tall grass or newly grown grass | Can catch fire. A missed Bullet Seed can sprout allied cover. A grounded ally in its own grown grass gains 20% evasion. | Plant cover across a firing lane. An opponent can burn it away. |
| Burning or scorched grass | Flames can spread to nearby grass, hurt exposed fighters and inflict a four-second burn. Fire types ignore the ground-fire damage. Burned-out native grass stays scorched for the battle. | Step off the burning patch. Water douses it. Gust and Air Cutter can fan flames and push certain clouds. |
| A puddle or liquid Surf water | Electric contact can shock other eligible fighters on the same connected patch, up to 40 pixels from the strike. Ice, sand and insulating mud interrupt the path. | Wet ground before an Electric attack, or break the connection with ice. A [Water Skin](passives.md#passive-water-skin) user can recover on wet ground. |
| Ice | Provides temporary footing over Surf water. A grounded non-Ice fighter accelerates into a slide and glides after releasing movement. | Fire melts ice into wet ground or liquid water. Factor the glide into your stopping distance. |
| Exposed sludge | An eligible grounded fighter takes periodic damage every half second of exposure, with a chance of poison. Poison and Steel types can stand on it safely. | Rinse exposed sludge with water or clear it with heat. Ice seals it in place. Melting the ice can expose it again. |
| Dry sand / wet sand | On opposing dry sand, a grounded fighter’s accuracy is multiplied by 0.80. Wet sand becomes mud and slows grounded walking by 25%, with Ground types exempt from that walking penalty. | Mud Shot and Mud-Slap leave wet sand. A water hit can turn an existing sand patch to mud. |
| Web | String Shot, Pin Missile and Twineedle can leave patches that slow grounded walking by 35%. Bug types cross freely. | Clear a path with Fire or Flying moves. Aim along the path you need to use. |
| A boulder dropped by Rock Tomb | Creates a solid obstacle that interrupts shots and movement. Physical hits chip the boulder and Fighting-type physical hits deal twice the obstacle damage. | Use the boulder as cover, circle it, or break it with a multi-hit physical move. Watch for the warning marker before it lands. |

[Surface interactions](../../runtime/mod/surfaces.lua) · [Breakable rock](../../runtime/mod/rock_terrain.lua) · [Water and shoreline movement](../../runtime/mod/water.lua)

## What another hit will do

The diagram follows one patch of wet ground and one patch of sludge. It explains why freezing sludge offers brief safe footing and why a second rinse after melting it matters.

```mermaid
flowchart LR
    A[Wet ground] -->|Ice| B[Ice over ground]
    B -->|Fire| A
    A -->|Fire| C[Dry ground]
    D[Exposed sludge] -->|Ice| E[Sludge under ice]
    E -->|Fire| D
    D -->|Water or heat| F[Sludge cleared]
```

## Projectiles, cover and switching

Opposing shots can [clash](battle.md#move-clashes) before either hits a Pokémon. Some elemental pairs have their own rules. Fire meeting Water or Ice cancels both shots in a puff of steam. An Ice shot can freeze a Water shot and leave ice at their crossing. Fire can burn through a Grass or Bug shot. The positions of both attacks matter. For a repeatable test, fire across the same lane and vary only the time of the second shot. [Projectile interactions](../../runtime/mod/surfaces.lua)

Trainers look for a spot with a clear walking path to the opposing Pokémon when sending out a fighter. A patch of open grass behind a sealed fence cannot serve as a landing spot. Moving to another member of your party changes which passives, typings and movement rules apply to that fighter. Existing puddles, rocks and hazards belong to the encounter and can affect the incoming Pokémon. Ending the battle clears the battle surfaces. For a doorway, wall or NPC that remains different during exploration, look up the location in the [map atlas](maps.md).

To describe a terrain problem, name the surface **before** the first move, which actor created it, the order of attacks, and the type or passive of the Pokémon that crossed it. “Ice disappeared” can mean the fire melted it, a physical move shattered it, or the fight ended. Those produce different follow-up states. [Requesting and testing changes](requesting-changes.md)
