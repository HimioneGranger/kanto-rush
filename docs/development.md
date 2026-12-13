# Developing Kanto Rush

[Player setup](../README.MD#set-up-and-play) · [Agent instructions](../AGENTS.md) · [Gameplay change examples](guide/requesting-changes.md) · [Release inventory](release-inventory.md)

Use this guide to build and test the story demo from source. Run commands from the repository root. Start with the [player guide](guide/README.md) for the current rules and names.

## Set up a development profile

Copy both unzipped [.gba files](../ROMs/README.md) into `ROMs/`. Use the command for your OS. The `kanto-rush-dev` identity keeps development installs and saves separate from the regular `kanto-rush` profile.

| System | Run after checkout and after editing source | Open to test |
| --- | --- | --- |
| macOS | `./Setup-macOS.command --identity kanto-rush-dev` | `Play-Kanto-Rush-dev.command` |
| Linux | `./Setup-Linux.sh --identity kanto-rush-dev` | `Play-Kanto-Rush-dev.desktop` |
| Windows (PowerShell) | `.\Setup-Windows.cmd --identity kanto-rush-dev` | `Play-Kanto-Rush-dev.lnk` |

For another isolated installation, use a name such as `kanto-rush-test`. Each identity gets its own launcher and installation receipt. To restore the regular launcher after an older test setup redirected it, rerun Setup without `--identity`. Your usual story saves should reappear under **Continue**.

### Play launchers and shortcuts

The OS scripts run [bootstrap.py](../installer/bootstrap.py). After successful setup, [shortcuts.py](../installer/shortcuts.py) creates the current platform’s launcher. Each launcher runs `python -m installer.launch` with its profile name. The regular launcher is `Play-Kanto-Rush`. Custom profiles append their suffix, such as `-dev` or `-test`. Older OS-named launchers remain usable.

- macOS uses a `.command` file with a custom Finder icon. Its desktop shortcut is a symbolic link.
- Windows and Linux use a `.lnk` or `.desktop` entry pointing to a command file under `build/launchers/`. To run from a Linux terminal, use `./build/launchers/Play-Kanto-Rush-dev.sh`. If Windows shortcut creation fails, open the corresponding `.cmd` there.
- The [menu art generator](../runtime/menu_art.py) produces `assets/launcher.png` and the multi-size `assets/launcher.ico` alongside the title graphics in the installed profile.

Interactive Setup offers a desktop shortcut. Use `--desktop-shortcut` or `--no-desktop-shortcut` on the OS script to choose in advance. Noninteractive runs skip the prompt and Play passes `--no-desktop-shortcut` on automatic updates. Accepting again after moving to a new folder refreshes a matching shortcut. Setup checks `desktop-shortcut.txt` in the installed profile before replacing one. Declining leaves existing shortcuts in place.

### What Setup installs

First setup needs an internet connection and a graphical desktop. It checks for Git, Python 3.10+ and LÖVE 11.5. Windows uses WinGet (Microsoft App Installer) for missing Git or Python. macOS uses Apple’s Command Line Tools for Git, and Homebrew or the signed Python.org installer for Python. Linux uses APT, DNF or pacman for missing system dependencies. On other distributions, install the listed packages with your package manager and rerun Setup. Run Setup as your own user. It requests administrator access only when a system package needs it.

Setup installs Pillow in the checkout’s `.venv`. If LÖVE 11.5 is missing on macOS, Windows or x86-64 Linux, setup downloads the official release into `build/` and checks its SHA-256. Other Linux CPUs need a distribution build of LÖVE 11.5. The installer fetches the pinned engine, extracts both ROMs locally, builds the mod and plays through the first rival battle in a temporary profile. When verification passes it installs the game in the selected LÖVE profile and prints its location.

## Manual setup

Install Git, Python 3.10+, Pillow from [requirements.txt](../requirements.txt) and LÖVE 11.5. For the commands below, use `.venv/bin/python` on macOS or Linux, or `.\.venv\Scripts\python.exe` on Windows. You can also activate the virtual environment and use `python` as shown.

```sh
python play.py --identity kanto-rush-dev setup
python play.py --identity kanto-rush-dev play
```

- Put `--identity` and an optional `--love "path/to/love"` **before** the action. Omitting `--identity` selects the regular profile.
- To read ROMs outside the checkout, append `--firered "path/to/FireRed.gba" --rescue-team "path/to/Red Rescue Team.gba"` **after** `setup`.
- For offline setup with dependencies installed, pass `--engine-source "path/to/gen1recomp"` to the OS Setup script or after `play.py setup`. The path must point to a local Git repository containing the [pinned commit](../installer/engine.py).
- Pass `--force` to the Setup script or after `play.py setup` for a full rebuild and verification.

## Verify a change

Run the Python tests from the checkout. Rerun the [Setup command for your development profile](#set-up-a-development-profile) before checking installed gameplay. Each `verify` command creates and removes a disposable profile using files from the selected installation.

```sh
python -m unittest discover -s tests
python play.py --identity kanto-rush-dev verify
python play.py --identity kanto-rush-dev verify --encounters
```

**Story.** The [verification driver](../runtime/verify.lua) starts without a save, selects New Game, answers Oak, walks from the bedroom to Pallet Town, follows Oak to the lab and chooses Charmander. It plays the rival battle with controller inputs, checks that exploration resumes and restarts to verify save selection, quick saves, deletion, the shortened intro, randomized starters and saved wild encounter shuffles.

**Encounters.** The separate `--encounters` run checks the 251-species roster, 256 wild shuffles, habitat report purchases, Pokédex Area maps, Oak’s postgame review and randomized trainer teams.

**Combat data.** [Build a separate combat library](#build-the-combat-library) and [compare its records and pixels](#modify-and-verify-combat) against the installation. See the [original comparison](#verified-against-demo-0330) for the historical baseline.

**Platform coverage.** A clean install on macOS reached the first rival battle. A manual check also confirmed that **Continue** loaded a save after rerunning Setup. Native Windows and Linux testing is pending.

## Source map

Edit the source in this checkout. Setup replaces edits made directly in an installed profile.

| Area | Where to work |
| --- | --- |
| Field gameplay and combat | [Field scripts](../runtime/mod/), [simulation kernel](../runtime/kernel/) and [move definitions](../combat/rules/) |
| Menus and saves | [Title](../runtime/kanto_title.lua), [layout](../runtime/kanto_menu_layout.lua), [art generator](../runtime/menu_art.py), [New Game](../runtime/kanto_new_game.lua) and [profiles](../runtime/kanto_profiles.lua) |
| Assembly and maps | The [runtime assembler](../runtime/assemble.py) builds the kernel, size table, maps and graphics. Original map cells and event positions come from the player’s FireRed import when the 47 story map edits load. [Backdrop rows](../runtime/backdrop.json) reference imported tiles. |
| Audio | The [audio generator](../runtime/audio_profiles.py) binds imported FireRed sounds to the generated story moves. |
| New generated assets | Register source dependencies and output ownership in [generators.py](../installer/generators.py) and downstream consumers in [assets.py](../installer/assets.py). Keep the legacy fingerprints fixed for published installations. |
| Player documentation | Update the relevant [guide entry](guide/README.md) when a shipped rule changes. [Preview the site locally](../AGENTS.md#preview-the-player-guide). |

### Engine patches

The [story engine patches](../runtime/engine/) apply to upstream commit `d85a61768fd554c9fe7faa05a8fadab3ab783a63`. Setup checks the field engine tree and then the Ability Capsule tree (`500f520d65a63e502fbe41f0b94bf61ab773428a`) before applying the direct story startup changes. The three Ability Capsule edits accept the icon override in the item schema, retain it during item lookup and draw the selected icon in the bag. The upstream license is preserved with the patches. The command-line launcher and in-game title credit the original project. Keep direct-start changes in [story-start.patch](../runtime/engine/story-start.patch).

## Updates and incremental builds

ZIP installations and clones use the same [Play updater](../installer/launch.py). After a successful ZIP install, Setup clones the history of [the official main branch](https://github.com/imp-tea/kanto-rush/tree/main) into a temporary directory without checking out files. It compares the extracted files against published revisions, newest first, using a temporary Git index. It installs only the matching Git metadata. Local files are never staged. Existing Git checkouts keep their own branches and remotes.

If the download is unavailable, or Setup was given `--engine-source` for offline use, `build/zip-update-pending` tells Play to retry the connection. An unmatched folder stays untouched. Restore the original source files and rerun Setup to retry. Older ZIPs without this code need a [one-time upgrade](../README.MD#need-a-hand). Run `python -m unittest discover -s tests -p "test_zip_updates.py"` to exercise ZIP installs and updates against a local publisher.

The regular Play launcher checks the current branch’s public GitHub upstream on startup. If your clean checkout is behind, Play fast-forwards it and runs Setup automatically before starting the game. If you already pulled or pushed the latest commit, Play compares the regular profile’s installation receipt with the game files in the checkout. It runs Setup when those inputs differ. Each profile has its own installation and receipt. Your regular story saves stay in place.

Local edits, untracked source files, unpublished commits, detached HEADs and branches without a same-name GitHub upstream skip the update. Ignored files such as ROMs and saves can stay in place. If the update check is offline or Setup fails, Play tries to start the installed game. Named profiles such as `kanto-rush-dev` still offer published updates in a terminal and skip the check on noninteractive launches. If your launcher predates the update check, pull the changes and run Setup once to replace it. To install local development edits, run Setup for the intended profile.

Setup records which inputs produced each set of installed files. A gameplay or menu edit stages the changed files and runs a short boot, save and Continue check. Edits to save profiles, starter selection or lab Poké Balls also run the story verification. Changes to the verification driver alone leave the installed game current.

Generated assets update independently. For example, a backdrop edit rebuilds the backdrop, and a shiny palette edit runs the shiny generator against the installed body sheets. Reordering an existing story loadout updates the library index from the installed move pools. A change to shared combat rules recompiles the combat pack. Its native sprite and effect decodes are cached locally in `build/native-combat/`. Setup checks the resulting files and updates dependent assets when their inputs change. Engine patches rebuild the patched engine. Changes affecting a native extractor also rerun the corresponding ROM import. Setup publishes changed files after verification and keeps story saves in place.

A first install or an installation without a usable receipt gets a full build.

## README artwork

The [banner and gameplay captures](images/) are for the GitHub page only. The opening loops show staged battles with the interface hidden. The Route 22 screenshot shows the normal battle interface. Keep the matching stills for readers who prefer reduced motion. Leave raw footage, ROMs, extracted assets, caches and saves out of the repository.

## Build the combat library

Use Python 3.10 or newer and your own local copies of these two GBA ROMs. The builder checks both files before it writes any output.

| Input | Supported SHA-1 |
|---|---|
| Pokémon FireRed | `41cb23d8dccc8ebd7c649cd8fbb58eeace6e2fdc` |
| Pokémon Mystery Dungeon: Red Rescue Team | `9f4cfc5b5f4859d17169a485462e977c7aac2b89` |

Run these commands from the repository root. Replace the two ROM paths with the paths on your machine. Choose a new output directory for each build.

**macOS and Linux**

```sh
python3 -m venv .venv
.venv/bin/python -m pip install -r requirements.txt
.venv/bin/python combat/build.py --firered "/path/to/FireRed.gba" --rescue-team "/path/to/Red Rescue Team.gba" --output build/story-combat
```

**Windows (PowerShell)**

```powershell
py -3 -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
.\.venv\Scripts\python.exe combat/build.py --firered "C:\ROMs\FireRed.gba" --rescue-team "C:\ROMs\Red Rescue Team.gba" --output build/story-combat
```

Setup passes `--all-species` to include field combat data for all 251 Kanto and Johto species. Add that flag to the standalone command to match the installed game.

The finished directory contains `library.lua`, the Lua files it lists, and the body, shiny and effect images they use. Keep this generated directory local. The builder leaves existing installations and saves alone. After Pillow is installed, the build runs offline.

## Modify and verify combat

| Change | Edit |
|---|---|
| Move behavior, balance and eligibility | The [move batches](../combat/rules/batches/), [arena templates](../combat/arena_templates.py), and [field compiler](../combat/field.py) |
| Sprite fitting and reviewed visual choices | The [fit policy](../combat/rules/policy.json), [fit overrides](../combat/rules/overrides.json), and [arena review](../combat/arena_review.py) |
| Story loadouts | [Ordered move choices](../combat/rules/story-loadouts.json). These preserve the installed demo's defaults for 238 species. The compiler derives the other defaults from the move pools. |
| Body clips, effect frames or palettes | The [body decoder](../combat/sprites.py), [effect decoder](../combat/effects.py), [shiny palette generator](../combat/shiny.py), and [reviewed clip labels](../combat/rules/animation-labels.json) |

The ROM readers supply the native frames, palettes, learnsets and move selectors. The field rules also retain 54 move-category exceptions for the later physical/special split used by the demo. Research recordings, emulator states, decompilation checkouts and prior builds are unnecessary.

To compare with an installed demo, pass the directory containing its `library.lua` as the first argument and your new output as the second. Use the same virtual environment as the build. On Windows the interpreter is `.\.venv\Scripts\python.exe`.

```sh
.venv/bin/python combat/compare.py "/path/to/mods/kanto_field" build/story-combat
```

The comparator checks records by ID, including move timings, release events, body clips and loadout order. It compares image dimensions and decoded RGBA pixels. Missing, extra or changed gameplay records or images produce a nonzero exit code. It reports research annotations and PNG encoding differences separately.

### Verified against demo 0.33.0

On macOS with Python 3.14.6 and Pillow 12.3.0, all 243 body records, 243 effect records, 9,376 species/move records, 243 species move pools and 17 top-level library entries matched. All 774 images matched pixel-for-pixel, including 270 body sheets and 270 shiny sheets. Those 540 sheets use a different PNG encoding from the installed demo.

The capture-free build omits historical clip evidence on 151 bodies, effect verification on 242 effects and capture flags on 2,712 move records. A second build with reads from the development workspace and installed profiles blocked, apart from the two ROMs, reproduced all 989 output files byte-for-byte.

With the generated pack in a disposable copy of the demo runtime, gamepad inputs made Charmander release Scratch against Rattata and Ember against Pidgey on Route 1. Both encounters returned to exploration after scripted wins.

Based on the Pokemon Gen 1 Recompilation Project by BOIS CLUB GAMES, LLC ([github.com/bryanthaboi/gen1recomp](https://github.com/bryanthaboi/gen1recomp)).
