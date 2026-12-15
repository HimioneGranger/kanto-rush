# Controls and settings

[Player guide](README.md) · [Field moves](moves.md) · [Battlefield and terrain](terrain.md)

In Oak’s lab, walk toward the exit after choosing your starter. When the rival challenges you, the left stick begins moving your **Pokémon**. Red stays on the field as your point of return. Close the gap, face the rival’s Pokémon, and use the move named beside your first shoulder button. Watch the blue stamina bar as well as HP.

## Story save profiles

Choose **New Game**, adjust the options, then choose **Start Game** to start another trainer. When you finish Oak’s introduction, the game creates a separate profile and saves in the bedroom. If you quit during the introduction, you can start again from **New Game**.

Choose **Continue**, highlight a profile, and select **Load**. Each row shows the save number, trainer name, badge count and play time. The field save menu, F1 and F2 all use the loaded profile. An existing story save appears in this list after updating. Older profiles with Hoenn Pokémon or a previous wild shuffle show a conversion preview. Confirm to play on a separate copy. Converted Pokémon retain their level, nickname and held item and receive moves for their new species. The updated habitat layout uses the original seed.

To erase a playthrough, choose **Continue**, select the profile, then choose **Delete**. Check the trainer and save number on the confirmation screen. **Cancel** is selected first. Choosing **Delete** again permanently removes that profile and its backup. A profile marked **Unavailable** can also be deleted here.

## Private Union Room

**Experimental multiplayer for trusted friends.** Keep your room code private. Anyone with it can join first or read room traffic. The game checks incoming Pokémon, but a modified game can still send invented stats or moves that pass those checks.

Once both trainers have the Pokédex and at least two Pokémon in their parties, go upstairs in a Pokémon Center and talk to the Union Room clerk. In Viridian City, use the left counter. Both computers need the same Kanto Rush build and an internet connection.

1. One player chooses **Host a room** and selects a connection preference. Privately share the three groups of four characters. The invitation expires after ten minutes or when the host cancels.
2. The other player chooses **Join with a code**. Type the 12 characters and press Enter. Backspace deletes a character. On a controller, move with the D-pad, press A to add a character, X to delete and Start to join. Esc or B goes back.
3. After entering the code, choose a connection preference. **Use relay only** is selected first. Both players must choose **Allow direct P2P** for the clerk to try a direct connection. If either player requests relay or the direct check fails, **Cancel connection** is selected. Choose **Use slower relay** if you’re willing to play with extra delay. Both trainers must agree before the clerk lets you in.
4. Once paired, both players follow the clerk’s save prompts. Face your friend and press A or Enter. Choose **Say hello**, **Trade Pokémon** or **Battle**.
5. Leave through the south door. If your friend disconnects, use the same door and host a new room to meet again.

The game encrypts trainer names, avatar details, movement, trade offers and battle data before sending them through a public relay. Trading shares only the offered Pokémon. Accepting a battle shares the eligible party, including original trainer details, stats, held items and equipped moves. Your save file stays on your computer.

Direct play shares your local and public IP addresses with your partner and may contact a Google STUN server to find your public address. Relay only skips both steps for both players. The public relay can still see your IP address and connection timing. The choice resets every time you connect. The room uses the relay for invitations, walking and trades even with a direct battle connection.

If a direct connection drops briefly, the games give it a chance to recover. If it stays down, the relay prompt appears again. A battle waits for both players to agree. Cancelling disconnects you and ends the battle without a result. Use the south door to leave.

If a room cannot be found, check the code and make sure the host is still waiting. If the game cannot connect, rerun Setup online and check whether your network allows outbound connections to the relay on TCP port 8883.

### Battling a friend

Face the other trainer, press Enter or A and choose **Battle**. Use the arrows or D-pad to pick a rule. Press Enter or A to toggle it, then select **Send challenge**. Your friend sees all three settings before choosing **Accept** or **Decline**. Decline is selected first. Each new challenge starts with the defaults below.

| Rule | Default | When enabled |
| --- | --- | --- |
| Trainer items | Off | Each trainer gets one Potion, one Full Heal and one Ether for the whole battle. Use **Z** and **C** or D-pad up and down to choose, then **X** to use the item on your active Pokémon. An item with no effect stays in the kit. |
| Held items | On | Pokémon keep the effects of their held items during the match. Turn this off to set them aside temporarily. |
| Equalize strength | Off | Each eligible Pokémon starts at Level 50 with full HP. Each stat keeps half its earned EVs, rounded down. Species, evolution, IVs, nature, passives and equipped moves stay the same. |

For example, a Pokémon with 252 Special Attack EVs fights with 126. That adds 15 or 16 points to Special Attack at Level 50 with a neutral nature. The rest of the EVs stay where you trained them, each at half value. A Squirtle still uses Squirtle’s base stats, and a Blastoise uses Blastoise’s.

After acceptance, both games share the eligible teams and equipped moves. The trainers step aside and the battle starts on the Union Room floor after a three-second countdown. Each player sees the regular field battle display with their own moves and party.

- Each trainer starts with the first conscious, hatched Pokémon in their party. With the default rules, levels, current HP, held items and equipped field moves carry into the match. A gold marker identifies your fighter.
- Use the usual [battle controls](#in-a-field-battle) to move, aim, attack and dodge. Use **[** or **]** to select a reserve and **Tab** to switch, or D-pad left/right and **Y**. Selecting a teammate keeps the fight running. Switching has a three-second cooldown.
- A fainted fighter is replaced automatically by the selected healthy teammate. Defeat the opposing team to win, or hold **R** or controller **Back** for one second to concede. A simultaneous final knockout is a draw.
- Friendly battles have no pause, Bag, catches, badge boosts, EXP or prize money. After the fight, both trainers resume where they were standing with their original parties intact. A connection loss or disagreement between games ends the match without a result.

The battle display shows **P2P** for a direct connection or **Relay** for the fallback. Both show recent round-trip time in milliseconds and the percentage of incoming messages missed or too late to use. The relay can deliver delayed messages in order, so 0% loss can still feel choppy. Both games adjust prediction and add up to three frames of input delay to absorb uneven arrivals. The room owner can start on either side of the arena.

Your game predicts the next few moments while it waits for your friend’s inputs. A late dodge can undo an apparent hit. Both games must agree on the result. If either party has Mimic equipped, movement and attack windups still respond locally, but hits and switches wait for confirmation.

### Trading Pokémon

1. Talk to your friend and select **Trade Pokémon**. The other trainer chooses **Accept**. Either trainer can start a trade.
2. Each player chooses one party Pokémon. Keep another healthy Pokémon in your party. Eggs, Mail, key items and HMs cannot be sent. A regular held item goes with its Pokémon.
3. Check **You give** and **You receive**. The cards show species, nickname, level, original trainer and held item. **Cancel** is selected first. Both trainers must select **Trade and save** for this pair.
4. Keep both games open until **Trade complete!** appears. Your new Pokémon takes the offered Pokémon’s slot and keeps its original trainer, learned field moves and controls. Trade evolutions happen immediately when eligible. An item used for evolution is consumed. [Solo evolution options](quests.md#evolving-without-a-trade) still work.

Before either game gives up its Pokémon, it saves and verifies a local backup. **Save backup failed** cancels the exchange. Check disk space and try again. Both games save automatically after the swap. Continuing after a trade puts you safely back in the Pokémon Center. If a save fails, check free space and retry before closing the game.

**Trade pending** means the exchange was interrupted between saves. The game holds the offered Pokémon separately so it cannot be used twice. Leave room in your party, then use the same two trainer saves and a fresh code at the upstairs counter. The clerk checks the original decision before admitting you. If the trade went through, you receive the new Pokémon. Otherwise your original Pokémon returns. The original partner’s save is required for this check.

**Emergency backups.** Try the desk recovery first. If a save becomes unusable, close both games and copy both save folders somewhere safe. Look beside the affected slot’s `.lua` file for `.lua.pretrade` and, after another attempt, `.lua.pretrade.prev`. Check the dates together. To undo an exchange, both players should copy the corresponding pre-trade snapshots over their own matching `.lua` files. This rolls back all progress since those snapshots. Restoring only one side can duplicate or lose a Pokémon. Deleting a save slot also deletes its snapshots.

## New Game options

The **Randomizer** screen shows example Pokémon for starters, wild encounters and trainer teams. Your actual choices are revealed during play. All settings start at **No** for each new trainer. Highlight a setting and press left or right to change it. Choose **Start Game** when you’re ready.

- **Skip Intro?** takes you straight to the boy or girl choice, your name and your rival’s name. You’ll see your trainer shrink into the overworld sprite and start in your bedroom.
- **Randomize Starters?** changes the three Poké Balls in Oak’s lab. **No** gives you Bulbasaur, Charmander and Squirtle. **Yes (3-stage)** draws three different base species that can evolve at least twice in FireRed. Pichu qualifies through Pikachu and Raichu. **Yes (all)** draws from non-fossil base species in Kanto and Johto, including Eevee, whose evolutions are all one step away, and Ditto, which never evolves.
- **Shuffle wild encounters?** shuffles the Kanto and Johto populations. Both settings track all 251 Pokédex entries from the start. The Pokédex Area page and the Cerulean scientist follow your trainer’s shuffle. [How the shuffle works](encounters.md#wild-encounter-shuffle)
- **Randomize trainer teams?** changes the Pokémon that other trainers send into battle. Each Gym and Elite Four member gets a different specialty. Your rival keeps the starter he picked and raises his own returning partners. [Trainer team rules](bosses.md#randomized-trainer-teams)

Inspect each ball to see its Pokémon before choosing. The three choices are saved with your trainer. Your rival takes one of the other two and keeps that Pokémon in later battles.

A randomized starter begins at level 5 with its usual field moves. If it needs an attack, it gets its earliest damaging level-up field move immediately. For example, Magikarp gets Tackle. Abra gets Confusion and Smeargle gets Quick Attack because neither has a damaging level-up field move. Ditto keeps Transform and can copy the opponent’s equipped moves. The same rule applies to your rival’s starter.

If the opening matchup stalls, hold **Back** on the controller or **R** on the keyboard to concede the practice battle and continue the story.

## On foot

Use the left stick or D-pad to navigate the title menu, the Start menu and the Combat Lab editor.

| Action | Controller (Xbox labels) | Keyboard |
|---|---|---|
| Walk Red | Left stick or D-pad | WASD or arrow keys |
| Talk, inspect or confirm / back out of a menu | A / B | Enter, Z or Space / Backspace |
| Open the Start menu | Start (Menu) | Esc or keypad Enter |
| Open party | RB | Esc → Pokémon |
| Open the lead Pokémon’s Known Moves | LB or Y | M |
| Take control of your follower to practice, or return to Red | X | X |
| Take off with an eligible party member / try to land | Click left stick | Use Fly from the party menu / Confirm to land |
| Save or reload in the field | In-game save menu / Continue from title | F1 saves, F2 reloads |

LT and RT leave game speed alone on foot by default. You can assign speed controls to the triggers in the bindings menu.

Practice requires a healthy, visible lead follower and room to deploy. While you control your Pokémon, its species and [Speed stat](battle.md#does-speed-matter) set the same walking pace as in battle. Try your four moves against the ground or cover, then press X again. The camera pans back to Red while your Pokémon runs to its follower position. If the path is blocked, it fades back into place.

Practice uses a copy of the lead. Red handles doors, dialogue and item use. With the Cascade Badge, a follower using Cut can actually clear a nearby Cut tree. [Practice](../../runtime/mod/field_practice.lua) · [Flight guide](travel.md)

## In a field battle

| Action | Controller | Keyboard |
|---|---|---|
| Move / aim independently | Left stick / right stick | WASD or arrows / IJKL |
| Steer knockback (directional influence) | Hold left stick across the hit | Hold WASD or arrows across the hit |
| Toggle target lock / cycle to another target | Click right stick / B | Q / E |
| Use move slots 1, 2, 3, 4 | LB, RB, LT, RT | 1, 2, 3, 4 |
| Dodge, or backstep with movement centered | A | Space |
| Select teammate / send it out | D-pad left or right / Y | [ or ] / Tab |
| Select Bag item / use it | D-pad up or down / X | Z or C / X |
| Pause / resume | Start (Menu) | P or Esc |
| Flee a wild encounter | Hold Back (View) for 1 s | Hold R for 1 s |
| Advance a battle message | A | Space, Enter or left click |

**Running away.** Hold Back (View or Select) or R for one second to leave a wild encounter. Ordinary trainer battles require you to finish the fight.

**Aiming.** You start locked to a target. Manual aim temporarily overrides that direction. The gold bracket at your Pokémon’s feet shows where you are aiming. A locked target can still move away before a committed attack lands. Cycle targets before throwing a ball in a group.

**Reading the HUD.** The four quadrants show which moves are equipped and which are ready. A dim move can be cooling down, disabled or too expensive. The underline shows cooldown or charge. The badge by each nameplate identifies its [passive](passives.md). A yellow trainer arrow helps you find Red. Beyond 25 tiles from him, you must come closer before using a Bag item or voluntarily switching.

**Pausing to choose.** Browsing the item or teammate selector freezes the fight. Another action or deliberate stick movement resumes it. An explicit Start pause stays in effect until you unpause. Switching requires a healthy teammate, a finished action and a ready switch timer. The shared switch cooldown is three seconds.

**Spending stamina.** Fighters have 100 stamina. An ordinary dodge costs 10. Spending stamina on a move starts a one-second recovery delay. A dodge leaves that delay alone. The base recovery rates are 14 per combat second on the field and 8 on the bench. A short sidestep can be a better answer to a wide, slow shot than spending your last dodge. [Stamina](../../runtime/mod/stamina.lua) · [Battle input](../../runtime/mod/main.lua) · [Trainer distance](../../runtime/mod/battle_flow.lua)

## Known Moves

Open the lead’s moves with LB or M, or select **Summary → Known Moves** for another Pokémon. The first four rows are your equipped slots. Red arrows show when more rows are available above or below. Press or hold Up or Down to scroll, or click an arrow to reveal the next row. Highlight any known move and press the bumper, trigger, or number for its destination. The confirm menu also offers **Assign to Slot** and **View Details**. Moving an equipped move frees its previous slot. Back leaves the menu one level at a time.

When a Pokémon learns a move, you can decline immediate assignment and equip it later. Taught moves and input assignments follow the individual into PC storage. Replacing a native PP move is a separate decision. During a forced replacement you can inspect the list before choosing the next fighter. [Move list and detail screen](../../runtime/mod/summary_moves.lua) · [Learning and loadouts](../../runtime/mod/loadout.lua)

## Options and display

| Setting | Where to change it | What changes |
|---|---|---|
| Party EXP Share | Start → Option → Battle Options → Party EXP Share | Off by default. Participants and Exp. Share holders earn EXP. Turn it on to split the base award among all eligible party members. Lucky Egg boosts its holder’s award either way. |
| Zoom | Option → Extras → Zoom, or − / = | Changes how many tiles fit in view. A wider view helps track Red or a second opponent. |
| Windowed / borderless | Option → Video → Video Mode, or F11 | Toggles the display mode. Some Mac keyboards require Fn–F11. |
| Text speed | Option → Speed → Text Speed | The mod initializes the normal default to fast. You can change it afterward. |
| Tactical readout | F5 in a normal field battle | Toggles the opponent diagnostic. Useful when checking why an opponent held position or chose a move. |

Under **Option**, **Controls** lets you rebind the engine’s navigation buttons. Combat has the dedicated move and aiming inputs above. **Speed** groups text and game-speed settings. **Audio** includes separate music and sound-effect volume. **Video** holds window mode, layout, frame-rate and sync options. **Graphics** holds frame and shader choices, and **Extras** includes zoom.

For a separate test save, pass `--identity kanto-rush-test` to the OS Setup script. Open `Play-Kanto-Rush-test` for that save, or the regular Play launcher for your story save. [Test profiles](../development.md#set-up-a-development-profile) · [Party sharing](../../runtime/mod/party_share.lua)
