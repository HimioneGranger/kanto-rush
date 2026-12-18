# Kanto Rush VR

A Quest 3 adaptation of [Kanto Rush](https://github.com/imp-tea/kanto-rush), originally created by [imp-tea](https://github.com/imp-tea). VR integration by [HimioneGranger](https://github.com/HimioneGranger) for G1R FireRed.

Control your lead Pokémon in a wild encounter while you watch from the trainer’s viewpoint. Aim an attack, dodge a counter, or grab a Poké Ball from your pouch. Each Pokémon has a floating FireRed health bar. The move indicators show PP and cooldowns.

**Availability**

This fork documents the experimental VR integration. You need a compatible G1R FireRed Quest build and the separate `KANTO_RUSH` mod. The repository ZIP contains the upstream desktop sources. It does not install the Quest mod. No Quest APK, ROMs, or extracted game assets are distributed here.

## Start a wild battle

1. In FireRed, open **Options → VR Controls → Wild Battle** and select **Kanto Rush**.
2. In first person outdoors, approach a visible wild Pokémon on land. Start with a healthy lead that knows a damaging move with PP left.
3. Aim with the right controller. Use the buttons below in the order of your lead’s move slots.

| Quest control | Action |
| --- | --- |
| Left stick | Move your Pokémon |
| Right controller | Aim |
| Right trigger / right grip | Move 1 / move 2 |
| Left trigger / left grip | Move 3 / move 4 |
| A away from the pouch | Dodge |
| B | Continue the encounter in a regular battle |

## Catch a Pokémon

Hover over the pouch and tap **A** to cycle balls. Grip one with your right hand, tap **A** or **X** to expand it, then throw and release the grip. Throws use your bag. Successful catches go to your party or PC. Save in FireRed to keep them.

## When regular battles take over

Regular is the default. Trainer, scripted, group, Safari and unsupported encounters use the regular battle system. Choose **Regular** to switch back for future encounters. If the mod is missing, FireRed uses regular battles automatically.

## Credits and license

- **Original Kanto Rush** by [imp-tea](https://github.com/imp-tea/kanto-rush).
- **Gen1Recomp** by BOIS CLUB GAMES, LLC — [original project](https://github.com/bryanthaboi/gen1recomp).
- **VR adaptation** by [HimioneGranger](https://github.com/HimioneGranger).

**Modification notice — December 17, 2026.** This fork replaces the desktop introduction with a guide to the VR adaptation. The [GPLv3 license, Section 7 terms and original modification notices](LICENSE.MD) remain in place.
