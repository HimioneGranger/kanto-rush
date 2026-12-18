# Developing Kanto Rush

[Player setup](../README.MD#set-up-and-play) · [Agent instructions](../AGENTS.md) · [Gameplay change examples](guide/requesting-changes.md) · [Release inventory](release-inventory.md)

Use this guide to build and test the story demo from source. Run commands from the repository root. Start with the [player guide](guide/README.md) for the current rules and names.

To test a single encounter with the same simulation and no game data, see the [standalone battle example](../standalone/README.md).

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

First setup needs an internet connection and a graphical desktop. It checks for Git, Python 3.11+ and LÖVE 11.5. Windows uses WinGet (Microsoft App Installer) for missing Git or Python. macOS uses Apple’s Command Line Tools for Git, and Homebrew or the signed Python.org installer for Python. Linux uses APT, DNF or pacman for missing system dependencies. On other distributions, install the listed packages with your package manager and rerun Setup. Run Setup as your own user. It requests administrator access only when a system package needs it.

Setup updates pip in the local environment and installs Pillow and the [Union Room dependencies](../installer/online-requirements.txt) in the checkout’s `.venv`. If online dependencies are unavailable, the story remains playable. The pinned cryptography release currently has no Intel Mac wheel, so automatic Union Room setup on macOS requires Apple silicon. Setup preserves an older incompatible Python environment under `build/` before creating its replacement. If LÖVE 11.5 is missing on macOS, Windows or x86-64 Linux, setup downloads the official release into `build/` and checks its SHA-256. Other Linux CPUs need a distribution build of LÖVE 11.5. The installer fetches the pinned engine, extracts both ROMs locally, builds the mod and plays through the first rival battle in a temporary profile. When verification passes it installs the game in the selected LÖVE profile and prints its location.

## Manual setup

Install Git, Python 3.11+, Pillow from [requirements.txt](../requirements.txt) and LÖVE 11.5. For the commands below, use `.venv/bin/python` on macOS or Linux, or `.\.venv\Scripts\python.exe` on Windows. You can also activate the virtual environment and use `python` as shown.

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

**Encounters.** The separate `--encounters` run checks the 251-species roster, 256 wild shuffles, habitat report purchases, Pokédex Area maps, Oak’s postgame review, randomized trainer teams, Known Moves scrolling, follower recall and control after a Sweet Scent encounter. The [battle checks](../tests/battle_rules.lua) exercise Route 6 trainer placement, Speed scaling, melee recovery and refunds, and projectile collisions with other shots and cover.

**Combat data.** [Build a separate combat library](#build-the-combat-library) and [compare its records and pixels](#modify-and-verify-combat) against the installation. See the [original comparison](#verified-against-demo-0330) for the historical baseline.

**Platform coverage.** A clean install on macOS reached the first rival battle. A manual check also confirmed that **Continue** loaded a save after rerunning Setup. Native Windows and Linux testing is pending.

### Test private Union Rooms

Normal Play starts a loopback listener. The [private desk](../runtime/mod/union_private.lua) opens an internet connection only after the player selects a connection preference for hosting or joining. Relay only is the default. Both users must opt in to direct play for that room. See [Private Union Room](guide/controls.md#private-union-room) for player instructions. For manual setup, install the optional dependencies with `python -m pip install -r installer/online-requirements.txt`.

After [development setup](#set-up-a-development-profile), use the virtual environment’s Python. Automated runs create disposable profiles. Interactive runs keep RIVER and SKY in separate test profiles named `kanto-rush-union-river` and `kanto-rush-union-sky`. They resume at the Viridian desk on the next launch. Neither mode loads your regular story.

| Command | Test |
| --- | --- |
| `love tests/union_timing` | Check buffer growth and recovery offline with asymmetric loss and latency. Use the LÖVE executable from Setup if needed. |
| `python union_room.py` | Run two games through the clerk, movement, greeting, privacy choices, decline, refused backup, confirmed trade, failed-save retry, battles and exit. Restart both and check Continue and the original pre-trade snapshots. |
| `python union_room.py --jitter` | Run the same battles with delayed, reordered and skipped input windows. Check that corrections stay within the 16-frame maximum. |
| `python union_room.py --drop-direct` | Start with direct play, interrupt UDP during the first battle countdown, then confirm the prompt on both sides and finish over relay. |
| `python union_room.py --decline` | Have the host allow direct and the guest select relay only. Accept on one side and decline on the other. Check both trainers remain at the desk. |
| `python union_room.py --relay-only` | Skip direct negotiation. Combine with `--jitter`, `--host` or `--guest` to exercise the fallback. |
| `python union_room.py --interrupt` | Drop the decision after the host saves. Restart both games, resolve the trade at the desk with a new invite, and restart again to verify both parties. |
| `python union_room.py --abort` | Disconnect after the guest sets its offer aside, before the host swaps. Check both original Pokémon return. |
| `python union_room.py --interactive` | Pair the two test trainers. Accept the save prompts in each window, then use the regular controls. Close the windows to end the test. |
| `python union_room.py --host` | Choose a connection preference as RIVER to host for a second computer. Share the displayed code privately. |
| `python union_room.py --guest` | Start SKY at the Viridian desk. Talk to the clerk and enter the invite by hand. A normal Play user can also join. |

For a first trade across two computers, open the host and guest **game windows** and confirm the clerk’s save prompts on both. Follow [Trading Pokémon](guide/controls.md#trading-pokémon) to exchange the second party members. After both games report **Trade complete!**, close and relaunch each with its original command. On fresh test profiles, RIVER should now have SKY’s Lv. 12 Pidgey GUST holding an Oran Berry. SKY should have RIVER’s Lv. 30 SPOON, which evolves from Kadabra into Alakazam during the trade. Both trainers keep their own Pikachu. Later runs use the saved parties.

The [driver](../tests/union_room.lua) uses the installed menu and checks the remote animation, facing, nameplate and greeting. The two-game test shares the temporary invite locally to simulate typing. Movement travels over the internet. It compares each displayed destination and direction with the sender’s log and requires the final positions to match. Bridge transit times use one computer’s monotonic clock. Captures and movement logs stay in `build/union-room/`.

The [bridge](../installer/union.py) uses TLS to the public MQTT test broker `broker.emqx.io` on port 8883. Both test commands can select a different TLS broker with `--broker HOST`. The random 12-character invitation derives a key for AES-GCM and a separate hashed topic. Each game binds the opposite seat to a fresh session ID. The relay carries avatar details, the game fingerprint, session metadata, [poses](../runtime/mod/union_motion.lua), selected trade offers and trade messages. Accepted battles exchange both eligible parties, their equipped moves, controller inputs and synchronization checks. The broker can observe connection metadata, timing and encrypted packet sizes. It does not provide accounts or guaranteed availability. Possession of the code grants access. Local collision decisions can still put two players on the same tile.

Both clients use the v8 protocol. The local bridge accepts four concurrent connections with a burst of six, replenishing two per second. It limits incoming relay messages to 24 per second, new reliable control events to six per second and direct packets to 160 per second, with short burst allowances. Excess datagrams are dropped. A control overload closes the room to preserve message order. [Record validation](../runtime/mod/union_validation.lua) checks decoded Pokémon against a fresh encoding and checks equipped field moves against the species library. These checks cannot prove how a Pokémon was obtained.

Each side saves its active slot and verifies a separate `.lua.pretrade` copy before committing to a trade. The prior readable snapshot rotates to `.lua.pretrade.prev`. Both follow the slot through deletion. A failed backup cancels before the host sends a prepare message or the guest removes its Pokémon. [Trading Pokémon](guide/controls.md#trading-pokémon) covers interrupted trades and recovery.

### Friendly battle synchronization

Choose **Battle** at the other trainer. The v8 challenge carries three binary flags for trainer items, held items and equalization (default `010`). Acceptance echoes the flags, and both games include them in the match digest. Level 50 and half EVs are applied to decoded copies using native stat recalculation. The trainer kit uses the existing item effects and cooldown, with its own inventory per side. Both players keep their original parties. On acceptance the [team codec](../runtime/mod/union_team.lua) packs each conscious, hatched party member with its four equipped slots. Both clients use strict Gen III decoding for both teams. The match uses the Union Room floor, a shared seed, agreed combat sides and the [field combat rules](../runtime/mod/union_battle.lua). The [battle view](../runtime/mod/union_battle_view.lua) stages both trainers for drawing and gives each player the regular field HUD with their own team first. The trainers keep their conversation tiles throughout the match. Story rewards, saving and AI controllers are outside the match.

The [direct transport](../installer/union_direct.py) uses aioice for UDP connectivity checks at the counter after pairing and mutual consent. It gathers local addresses and tries STUN through `stun.l.google.com:19302`. The bridge exchanges ICE credentials and candidates inside encrypted room messages. Directional AES-GCM keys bind battle packets to this pair of sessions. Both desks must report fresh authenticated round trips before direct admission. The initial check has a 14-second deadline. After the direct ping expires (400 ms), a further second allows brief outages to recover. If direct play fails, each bridge requires both trainers’ affirmative choices for this session before carrying battle inputs over MQTT. Waiting at the prompt suspends battle playback. Resolving a pending trade at the desk bypasses the battle check. The relay always carries room state, team exchange, result checks and trades. Set `KANTO_UNION_RELAY_ONLY=1` before Play to skip ICE and address sharing on that machine. Both sides need the same protocol version.

The [match loop](../runtime/mod/union_match.lua) assigns sides using the challenge ID and the two team hashes. Room ownership gives no command priority. Each peer samples at 60 Hz and steps combat twice per paired input. Input packets repeat up to 48 samples and acknowledge the last contiguous remote frame. Both peers use this feedback to adjust pacing by up to 4%. Direct input windows go out every sample. If sampling stalls, the bridge repeats the last window over UDP every 125 ms so both simulations can recover. During a relay battle the bridge combines the latest overlapping input window, checks, acknowledgements and probes in a single publication on a 125 ms cadence. A changed control can use up to 80 ms of spare time from earlier slots. The sustained battle rate stays at or below eight messages per second. A rolling limit of nine publications in 1.1 seconds includes the invitations and team handshake leading into battle. This preserves taps while avoiding queues of stale updates. In a short paired test on the public broker, sending 14 messages per second in each direction lost 38 of 140 QoS 0 publications and 36 of 140 at QoS 1. All 80 messages arrived at eight per second. The observed ceiling can vary. The two-game driver counts sent and accepted relay battle messages by sequence number and reports median and p95 transit using the shared monotonic clock.

The HUD reports the median of up to five recent round trips and the percentage of gaps in the last 100 incoming sequence numbers for the active route. A relay probe requests an echo once per second. Round-trip estimates subtract the time the echo waited for its outgoing slot. Sequence gaps include late packets discarded by the bridge. TCP retransmissions are invisible to this measurement.

Starting in the countdown, each one-second state check carries a proposed input buffer of zero to three samples based on route, latency, sequence gaps and late input windows. Each side takes the larger proposal for the same tick after a one-second delivery allowance. During combat the timing tier can increase one step per report and drops one step after three consecutive lower proposals. These settings affect playback only.

A [silent second simulation](../runtime/mod/union_rollback.lua) predicts up to four, six or eight input frames ahead on direct connections. The usual relay tier uses a two-frame buffer and 12 frames of prediction. High latency (260 ms or more), 5% message loss or frequent input gaps beyond 14 frames raise that to three and 16 frames respectively. It predicts held controls, saves mutable state before each predicted frame and rewinds on a mismatch. Only the confirmed simulation plays sound, sends checks or declares a result. A discrepancy in selected local state disables replay for that match. Parties with Mimic also use local pose prediction because temporary move recipes share a library. Beyond the active prediction window, local movement and windup previews can continue to the 22-sample limit on direct routes or 30 samples on relay. Longer stalls pause the fight. The automatic driver reports the route, round-trip estimate, message loss, buffer, prediction window, correction depth and local versus confirmed response times. Its separate bridge transit measurement covers walking in the plaza.

Each second both games compare a digest of selected state including party HP, actor positions and stamina. They check the final result before declaring a winner. This is a test relay for trusted friends, with no server-side referee.

The two-game run trades first and uses the resulting parties for a declined challenge, a battle with three dropped input sends per trainer, a six-member rematch ending in concession and an intentional synchronization failure. Check both capture files in `build/union-room/` and both cold Continue results. For a manual test, run the host and guest commands on different computers and follow [Battling a friend](guide/controls.md#battling-a-friend).

### Trade persistence

The [offer codec](../runtime/mod/union_offer.lua) uses the engine’s strict Gen III Pokémon decoder, plus the offered individual’s Kanto Rush move history and assignments. The [trade flow](../runtime/mod/union_trade.lua) binds both confirmations to the exact offers and a fresh transaction ID. The bridge retransmits each trade message until acknowledged, independently of disposable movement updates.

After confirmation, the host saves an abort receipt. The guest saves its offered Pokémon separately in the active slot before reporting readiness. The host then saves the swap and commit receipt together. The guest checks the decision against a hash it saved earlier, settles once and acknowledges only after saving. A failed write pauses for retry. If the connection drops between writes, pair the same saves at the clerk. Recovery runs before the two-member party check. There is no central account database or recovery service. Losing the partner’s save or restoring old backups can prevent recovery. Trade only with trusted players.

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

Use Python 3.11 or newer and your own local copies of these two GBA ROMs. The builder checks both files before it writes any output.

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
