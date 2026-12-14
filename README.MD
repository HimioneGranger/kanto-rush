<h1 align="center">
  <img src="docs/images/kanto-rush.png" alt="Pokémon Kanto Rush" width="100%">
</h1>

<p align="center">
  <strong>Remember your first battle in Oak’s lab? This time, you can dodge.</strong>
</p>

<p align="center">
  Take direct control of your Pokémon in this real-time battle mod for <strong>Pokémon FireRed</strong>. Set the tall grass ablaze, soar over Kanto and catch all <strong>251 Pokémon</strong> from Generations I and II.
</p>

<p align="center">
  <strong>🎮 Gamepad highly recommended</strong><br>
  Keyboard play is possible, but we don’t recommend it. Twin sticks make it much easier to move and aim at once.
</p>

<p align="center">
  <strong><a href="https://github.com/imp-tea/kanto-rush/archive/refs/heads/main.zip">Download ZIP</a></strong>
  · <a href="#set-up-and-play">How to install</a>
  · <a href="https://imp-tea.github.io/kanto-rush/">Player guide</a>
</p>

<p align="center">
  Based on the Pokemon Gen 1 Recompilation Project by BOIS CLUB GAMES, LLC (<a href="https://github.com/bryanthaboi/gen1recomp">https://github.com/bryanthaboi/gen1recomp</a>)<br>
  Thank you to the Gen1Recomp team for making this independent mod possible.
</p>

<p align="center">
  <picture>
    <source media="(prefers-reduced-motion: reduce)" srcset="docs/images/oaks-lab.png">
    <img src="docs/images/oaks-lab.gif" width="49%" alt="Charmander dodges Squirtle’s Tackle and counters with Scratch in Oak’s lab.">
  </picture>
  <picture>
    <source media="(prefers-reduced-motion: reduce)" srcset="docs/images/fire-spin.png">
    <img src="docs/images/fire-spin.gif" width="49%" alt="At the Pokémon League, Charizard sidesteps a water attack and surrounds Blastoise with Fire Spin.">
  </picture>
</p>

## Set up and play

You’ll need a **Windows, Mac or Linux computer**, internet for setup and your own copies of two Game Boy Advance games. No emulator is needed. Neither game is included. Use **US English version 1.0** of each.

- **Pokémon FireRed** supplies the world and story.
- **Pokémon Mystery Dungeon: Red Rescue Team** supplies the Pokémon animations.

1. **[Download Kanto Rush](https://github.com/imp-tea/kanto-rush/archive/refs/heads/main.zip)** and unzip it. On Windows, right-click the ZIP and choose **Extract All**. Open the folder that contains **ROMs** and the three **Setup** files.
2. **Copy both games into the [ROMs](ROMs/README.md) folder.** Unzip each game first. You should have two files ending in `.gba`. You don’t need to rename them.
3. **Run Setup once.** Follow any installation prompts. Setup downloads the Gen1Recomp engine, applies the mod and tests the first battle for you. This takes a few minutes.
   - **Windows** — Double-click `Setup-Windows.cmd`.
   - **Mac** — Double-click `Setup-macOS.command`.
   - **Linux** — Open a terminal in the game folder and run `bash Setup-Linux.sh`.

**Want a desktop shortcut?** At the end of Setup, type **Y** and press **Enter** (Return on Mac) to create one. Press **Enter** on its own to skip.

**Open Play-Kanto-Rush** on your desktop or in the game folder. Look for the red and blue **KR** icon. It checks for updates automatically when you’re online. You can also play offline. Keep the game folder and both game files in place.

*Story demo 0.33.0 has been tested on macOS. Windows and Linux testing is still pending.*

## Pick your first fight

**Start the story.** Select **New Game**. Leave all four options on **No** for the classic opening, or randomize starters, wild encounters or trainer teams.

**Jump straight into battle.** Choose **[Combat Lab](docs/guide/combat-lab.md) → Begin live combat**. Try any of the 251 Pokémon against up to three opponents in four arenas.

<p align="center">
  <img src="docs/images/randomizer.png" width="49%" alt="New Game options with randomized starters, wild encounters and trainer teams enabled.">
  <img src="docs/images/combat-lab.png" width="49%" alt="Combat Lab set up for Nidoking versus Vaporeon, Jolteon and Flareon.">
</p>

| Action | Gamepad (Xbox) | Keyboard |
| --- | --- | --- |
| OK / Back | A / B | Enter / Backspace |
| Move | Left stick | WASD or arrow keys |
| Aim in battle | Right stick | IJKL |
| Use a move | LB, RB, LT, RT | 1, 2, 3, 4 |
| Dodge | A | Space |

You start locked on to your opponent. Try moving sideways when they charge, then close in and strike. [First battle and first catch](docs/guide/battle.md) · [All controls](docs/guide/controls.md)

## Out in Kanto

<p align="center">
  <img src="docs/images/route-22.png" width="49%" alt="Arcanine and Blastoise fight in burning grass on Route 22, with moves, HP and party controls visible.">
  <img src="docs/images/safari-zone.png" width="49%" alt="Red sneaks up on Rhyhorn and Scyther beside the water in the Safari Zone.">
</p>

- **[Use the terrain.](docs/guide/terrain.md)** Set tall grass on fire, douse it with Water Gun or send an electric attack through a puddle.
- **[Fly over Kanto.](docs/guide/travel.md)** Take off, steer over the routes you’ve opened and pick your landing spot.
- **[Sneak through the Safari Zone.](docs/guide/safari.md)** Approach from behind, aim your Safari Ball and throw before your target bolts.
- **[Finish the Pokédex.](docs/guide/quests.md#evolving-without-a-trade)** Find the [wild Pokémon you’re missing](docs/guide/encounters.md) and evolve Pokémon like Haunter without trading.

## Need a hand?

<details>
<summary><strong>Setup can’t find my games</strong></summary>

Open the ROMs folder on your computer. Both files should be directly inside it, each ending in `.gba`. Unzip each game first. If Setup says a file is unrecognized, check the [supported game versions](ROMs/README.md). Renaming a file won’t change its version.

</details>

<details>
<summary><strong>I can’t find or open Play-Kanto-Rush</strong></summary>

Look beside the Setup files. On Mac the name may end in `.command`. On Linux it may end in `.desktop`. If your Linux desktop asks, right-click the icon and choose **Allow Launching**. You can also run `./build/launchers/Play-Kanto-Rush.sh` from the game folder.

If the launcher is missing, make sure you extracted the whole ZIP. Run Setup again and check the last message in the window. On a Mac, if asked to install Command Line Tools, let the installation finish and press Return in the Setup window.

</details>

<details>
<summary><strong>How do I save or update?</strong></summary>

Your first story save appears when you reach your bedroom after the introduction. Use the in-game **Save** menu as you play. To return, choose **Continue**, select your trainer and choose **Load**.

**Updates are automatic, even if you downloaded the ZIP.** Open **Play-Kanto-Rush** as usual. If there’s a new version, let Setup finish and the game will open. Your [story saves](docs/guide/controls.md#story-save-profiles), settings and shortcut stay in place. If you’re offline, Play checks again the next time you start the game.

If your copy predates automatic updates for ZIP downloads, [download the current ZIP](https://github.com/imp-tea/kanto-rush/archive/refs/heads/main.zip) once. Unzip it in a new folder, copy in both game files and run Setup. Choose **Y** to refresh your desktop shortcut.

</details>

[Search the player guide](https://imp-tea.github.io/kanto-rush/) · [Read it offline](docs/guide/README.md) · [Report a problem](https://github.com/imp-tea/kanto-rush/issues)

## Help shape Kanto Rush

Kanto Rush is still a work in progress, and **pull requests are welcome!** Here are a few ways you can help.

- ⚔️ Balance moves, abilities and combat mechanics
- ✨ Improve animations and visual effects
- 🗺️ Edit maps and make the world more interactive
- 🎮 Add new features and gameplay mechanics
- 🐛 Fix bugs and make the game easier to play

Have an idea we haven’t thought of? Go for it! Small tweaks and ambitious new features are equally welcome. Check out the [developer guide](docs/development.md) to get started.

OpenAI and Anthropic models were used in the creation of this mod. **AI-coded contributions are welcome.**

Don’t code? You can still help by reporting bugs, suggesting features and sharing feedback through [GitHub Issues](https://github.com/imp-tea/kanto-rush/issues).

## License and modifications

Kanto Rush is released under the [GNU General Public License, version 3](LICENSE.MD), including Gen1Recomp’s [additional terms under Section 7](LICENSE.MD#additional-terms-gplv3-section-7).

**Modification notice — December 13, 2026.** Kanto Rush contributors modified the [Gen1Recomp engine](https://github.com/bryanthaboi/gen1recomp) to support real-time battles, player-controlled flight and the Combat Lab. Kanto Rush uses its own launcher. You can review the [engine patches](runtime/engine/) and [how Setup applies them](docs/development.md#engine-patches).

---

[Developer guide](docs/development.md) · [Agent instructions](AGENTS.md)
