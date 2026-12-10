"""Compile the story combat libraries from the ROM-backed intermediate tables."""

import json
import shutil
from copy import deepcopy
from pathlib import Path

from move_batches import (
    load_batches,
    patch_recipe,
    apply_field_pose,
    apply_assistance,
    eligible,
    validate_recipe,
)
from sprite_fitting import Fitter
from inheritance import Inheritance, add_field_teaching, add_rock_slide
from pilot_rules import ARENA_RULES
from serialize import lua
from loadouts import equipped
from sprites import POSTGAME, TICK
import rescue_bodies

HERE = Path(__file__).resolve().parent


def read(path):
    return json.loads(path.read_text(encoding="utf-8"))


def write_library_parts(target, group, prefix, rows):
    # Keep individual Lua chunks small enough for LuaJIT, but avoid opening a
    # file for each individual recipe when the game's virtual filesystem boots.
    parts, entries, size = [], [], 0

    def flush():
        name = f"{prefix}-{group}-pack-{len(parts)}.lua"
        (target / name).write_text(
            'return {["' + group + '"]={' + ",".join(entries) + "}}\n", encoding="utf-8", newline="\n"
        )
        parts.append(name)
        entries.clear()

    for key, value in rows.items():
        entry = "[" + lua(str(key)) + "]=" + lua(value)
        if entries and size + len(entry) > 384 * 1024:
            flush()
            size = 0
        entries.append(entry)
        size += len(entry) + 1
    if entries:
        flush()
    return parts


def build_field(target, library, inputs):
    batches = load_batches()
    story_loadouts = read(HERE / "rules/story-loadouts.json")
    pack = {"arena_rules": deepcopy(ARENA_RULES), "timebase": TICK}
    pack["arena_rules"]["dodge"].update(
        distance=40, through_opponents=True, invulnerable_start=0, invulnerable_end=0.19
    )
    pack["arena_rules"]["combat"].update(freeze_duration=3, freeze_break_on_hit=True)
    pack.update(
        bodies={},
        effects={},
        moves={},
        fieldMoves={},
        defaultFieldMoves={},
        dojo=False,
        tacticalFieldTrial=False,
        tacticalAI=True,
        moveCosts={key: move["cost"] for key, move in batches.items()},
    )
    # FireRed and Platinum share the same numeric IDs for the first 354 moves.
    by_name = inputs["categories"]
    pack["moveCategories"] = list(by_name.values())
    effects = {187}  # Clinging Growth uses the Frenzy Plant roots with any move set.
    move_info = inputs["moves"]
    sizes = read(library / "data/arena-sizes.json")["species"]
    idle_width = {row["dex"]: max(w for w, h in row["visible_wh_by_facing"]) for row in sizes}
    idle_height = {row["dex"]: max(h for w, h in row["visible_wh_by_facing"]) for row in sizes}
    fitter = Fitter(
        pack["arena_rules"],
        pack["timebase"]["seconds_per_tick"],
        {row["dex"]: row["range_scale"] for row in sizes},
        HERE / "rules",
        library,
    )

    def image(path):
        destination = target / path
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(library / path, destination)

    # These overrides belong to the FireRed playtest. The arena reviewer keeps
    # its own tuning, and the packed runtime, HUD and Summary all see the same values.
    field_tuning = {
        "QUICK_ATTACK": dict(lunge_return_seconds=0.12),
        "MEGA_KICK": dict(lunge_return_seconds=0.14, melee_active_seconds=0.18),
        "CUT": dict(center_on_feet=True, radial_push=True, range=24, radius=0, cooldown=1.2, recovery=0.25),
        "STEEL_WING": dict(startup_armor=True),
        "FIRE_PUNCH": dict(
            cooldown=1.6,
            recovery=0.22,
            status_duration=6,
            status_chance=0.5,
            knockback=6,
            knockback_seconds=0.10,
        ),
        "ICE_PUNCH": dict(
            cooldown=1.6,
            recovery=0.22,
            status_duration=5,
            status_chance=1,
            status_multiplier=0.75,
            freeze_slowed_seconds=3,
            knockback=6,
            knockback_seconds=0.10,
        ),
        "THUNDERPUNCH": dict(
            cooldown=1.6,
            recovery=0.22,
            status_duration=3,
            status_chance=1,
            knockback=8,
            knockback_seconds=0.11,
        ),
        "ICE_BEAM": dict(
            range=150,
            radius=5,
            cooldown=5,
            charge_seconds=0.55,
            ice_charge=True,
            recovery=0.3,
            status_duration=2,
            status_chance=1,
            freeze_override=True,
            no_damage=True,
        ),
        "THUNDERSHOCK": dict(
            range=110,
            radius=5,
            speed=100,
            turn_degrees=55,
            body_speed=1.25,
            precast_speed=1.25,
            cooldown=1,
            recovery=0.176,
            status_duration=3,
            status_chance=0.25,
            status_multiplier=0.7,
            projectile_art="electric_orb",
        ),
        "THUNDER": dict(
            range=80,
            min_range=40,
            radius=24,
            fixed_range=True,
            strict_range=True,
            track_target_on_release=True,
            body_speed=1.5,
            precast_speed=1.25,
            impact_speed=1.25,
            cooldown=3,
            recovery=0.25,
            status_duration=3,
            status_chance=1,
            status_multiplier=0.7,
        ),
        "THUNDERBOLT": dict(
            range=100,
            radius=5,
            cooldown=1.8,
            recovery=0.25,
            charge_seconds=0.15,
            electric_kind="bolt",
            status_duration=None,
            status_chance=None,
        ),
        "THUNDER_WAVE": dict(
            range=60,
            radius=3,
            cooldown=4,
            recovery=0.22,
            electric_kind="wave",
            wave_speed=110,
            cone_degrees=35,
            status_duration=1,
            status_chance=1,
            status_multiplier=1,
            additional_status=dict(status="slow", status_duration=4, status_multiplier=0.65),
        ),
        "BITE": dict(
            cooldown=1.2,
            recovery=0.22,
            status_duration=None,
            status_chance=None,
            status_multiplier=None,
            interrupt_stun=0.3,
            knockback=4,
            knockback_seconds=0.08,
        ),
        "ABSORB": dict(cooldown=1.6, recovery=0.22, drain_fraction=0.5),
        "DOUBLE_KICK": dict(
            range=28,
            cooldown=1.25,
            recovery=0.22,
            hit_interval=0.28,
            chain_stun=True,
            finisher_push=6,
            knockback_seconds=0.10,
        ),
        "WATER_GUN": dict(
            range=104,
            radius=3.5,
            speed=187.5,
            cooldown=1,
            recovery=0.25,
            knockback=6,
            knockback_seconds=0.10,
            recoil_distance=8,
            recoil_seconds=0.08,
        ),
        "EMBER": dict(
            range=44,
            projectile_min_range=20,
            spread_degrees=28,
            hit_count=6,
            hit_interval=0.065,
            shared_volley_damage=True,
            status_chance=0.135,
        ),
        "BUBBLE": dict(
            range=100,
            projectile_min_range=44,
            spread_degrees=26,
            hit_count=7,
            hit_interval=0.055,
            shared_volley_damage=True,
            radius=2.5,
            projectile_scale=0.55,
            projectile_fade_fraction=0.18,
            speed=75,
            cooldown=1,
            recovery=0.25,
            status_chance=1,
            status_duration=5,
            status_multiplier=0.75,
            projectile_fit_lifetime=True,
            expire_impact=False,
        ),
        "RAZOR_LEAF": dict(
            range=160,
            radius=3,
            speed=145,
            cooldown=1.35,
            recovery=0.28,
            knockback=4,
            knockback_seconds=0.08,
            projectile_power_threshold=0.5,
            projectile_far_power=63,
        ),
        "VINE_WHIP": dict(
            startup_armor=True,
            body_speed=1.75,
            range=40,
            radius=4,
            vine_sweet_padding=6,
            cooldown=1.3,
            recovery=0.24,
            knockback=None,
            knockback_seconds=None,
            pull=None,
            body_stationary=True,
            vine_extend=0.18,
            vine_retract=0.18,
            vine_closing=0.84,
            vine_extension_power=3,
            vine_snap_start=0.76,
            vine_snap_end=0.92,
            vine_early_power=25,
            vine_sweet_power=55,
            vine_stun=0.5,
        ),
        "SCRATCH": {"knockback": 2, "knockback_seconds": 0.08},
        "TACKLE": {"knockback": 8, "knockback_seconds": 0.11},
        "STRENGTH": {
            "startup_armor": True,
            "range": 32,
            "knockback": 50,
            "fixed_knockback": True,
            "knockback_seconds": 0.18,
            "wall_stun": 0.25,
            "cooldown": 2,
        },
        "WHIRLWIND": dict(
            contact_half_angle=60, knockback=100, fixed_knockback=True, knockback_seconds=0.32, end_stun=0.5, spin_target=True
        ),
        "GUST": dict(
            radius=14,
            suction_radius=32,
            suction_speed=40,
            projectile_variant="gust-centered",
            projectile_scale=0.65,
        ),
        "IRON_TAIL": dict(range=25),
        "ROCK_THROW": dict(
            range=100, speed=105, radius=5, cooldown=1.2, knockback=10, knockback_seconds=0.12
        ),
        "ROCK_TOMB": dict(
            range=72,
            radius=17,
            cooldown=6,
            warning_seconds=0.45,
            obstacle_radius=9,
            status_duration=None,
            status_multiplier=None,
        ),
        "ROCK_SMASH": dict(
            range=24,
            radius=7,
            damage=12,
            cooldown=1.3,
            knockback=8,
            knockback_seconds=0.11,
            status_duration=6,
            preview_only=None,
        ),
        "DIG": dict(
            emerge_attack=True, phase_speed=1.15, knockback=6, knockback_seconds=0.10, radial_push=True
        ),
        "REST": dict(cooldown=10),
        "FLAMETHROWER": dict(
            cooldown=0.3,
            channel=True,
            channel_windup=0.12,
            pulse_interval=0.06,
            pulse_cost=1.4,
            projectile_scale=0.7,
            projectile_variant="flamethrower-centered",
            projectile_fit_lifetime=True,
            damage_fraction=0.08,
            speed=135,
            range=150,
            projectile_min_range=90,
            radius=4,
            stream_seconds=None,
            stream_turn=None,
            status_chance=0.05,
            status_duration=6,
            knockback=5,
            fixed_knockback=True,
            knockback_seconds=0.06,
        ),
        "SWIFT": dict(cooldown=2, knockback=4, knockback_seconds=0.08),
        "AGILITY": dict(status_duration=7, status_multiplier=1.35),
        "HARDEN": dict(cooldown=4.5, status_duration=6, status_multiplier=None),
        "DEFENSE_CURL": dict(cooldown=4, status_duration=7, status_multiplier=None),
        "AERIAL_ACE": dict(cooldown=1.2, knockback=6, knockback_seconds=0.10),
    }
    field_behavior = {
        "CUT": dict(kind="area"),
        "THUNDERSHOCK": dict(kind="projectile", status="numb"),
        "THUNDER": dict(kind="strike", status="numb"),
        "THUNDERBOLT": dict(kind="electric", status=None),
        "THUNDER_WAVE": dict(kind="electric", status="stun"),
        "BITE": dict(status=None),
        "VINE_WHIP": dict(kind="vines"),
        "FLAMETHROWER": dict(kind="projectile"),
        "ROCK_THROW": dict(kind="projectile"),
        "ROCK_TOMB": dict(kind="ground", status=None),
        "ROCK_SMASH": dict(status="exposed"),
        "DEFENSE_CURL": dict(status="defense_up"),
        "HARDEN": dict(status="defense_up"),
    }
    field_behavior.update(ICE_PUNCH=dict(status="slow"), THUNDERPUNCH=dict(status="recovery_lock"))
    descriptions = {
        "WHIRLWIND": "Sweep a wide arc, blowing foes back up to 100 px. They spin during the slide and stay stunned for half a second when they stop.",
        "GUST": "Send a moving vortex that draws nearby foes toward its core and hits the first foe it catches.",
        "QUICK_ATTACK": "Dash forward to strike, then spring back to where you started.",
        "CUT": "Sweep in a full circle, striking foes and clearing cultivated cover.",
        "SAND_ATTACK": "Throw sand that spoils a foe’s aim and deposits loose sand at impact.",
        "ROCK_SMASH": "Smash ice in front of you and leave a struck foe’s defenses exposed.",
        "FIRE_PUNCH": "Strike with a fiery fist that may leave a lasting burn.",
        "ICE_PUNCH": "Slow a foe with an icy punch; freeze one already slowed.",
        "THUNDERPUNCH": "Land a charged punch that staggers and stops stamina recovery.",
        "ICE_BEAM": "Freeze a foe for two seconds with an ice beam; it deals no damage.",
        "THUNDERSHOCK": "Send a small homing spark that staggers and may numb foes.",
        "THUNDER": "Call down powerful lightning that numbs movement and stamina recovery.",
        "THUNDERBOLT": "Charge briefly, then fire an instant lightning bolt that staggers foes.",
        "THUNDER_WAVE": "Send a widening electric wave that stuns, then slows foes.",
        "BITE": "Snap at a nearby foe; interrupting a windup staggers it longer.",
        "ABSORB": "Drain a nearby foe, healing half the HP you take.",
        "DOUBLE_KICK": "Kick twice, holding the foe briefly between hits.",
        "WATER_GUN": "Fire a fast water jet that nudges you backward.",
        "BUBBLE": "Scatter small bubbles that slow foes and leave puddles where they burst.",
        "EMBER": "Fan out six embers that settle at different distances and can ignite grass.",
        "RAZOR_LEAF": "Throw a leaf that grows stronger in the outer half of its flight.",
        "VINE_WHIP": "Snap two vines without flinching during startup; their meeting point hits harder and stuns.",
        "FLAMETHROWER": "Hold to spray flames. Each shot spends stamina and rolls its own range from 90 to 150 px. Hits push the target 5 px.",
        "SWIFT": "Send a guided star that ignores accuracy penalties.",
        "AGILITY": "Accelerate briefly to open or close a gap.",
        "HARDEN": "Harden your body against physical hits while you keep moving.",
        "DIG": "Burrow beneath attacks and erupt where you steer.",
        "REST": "Fall asleep to cleanse ailments and recover half your HP.",
        "DEFENSE_CURL": "Curl up to raise your physical Defense for seven seconds.",
        "AERIAL_ACE": "Make a precise crossing cut that ignores accuracy loss.",
    }
    # Native Rock Throw FX 53 is a screen-height rockfall. The extracted Rock Blast
    # stone and fragments are the right size to follow an individually aimed shot.
    field_fx = {
        "THUNDERSHOCK": dict(impact=None),
        "THUNDER": dict(impact=236),
        "THUNDERBOLT": dict(impact=None),
        "THUNDER_WAVE": dict(impact=None),
        "VINE_WHIP": dict(impact=None),
        "FLAMETHROWER": dict(projectile=74, beam=None, release=None),
        "ROCK_THROW": dict(projectile=353, impact=352, arc_height=10),
        "ROCK_TOMB": dict(impact=None, stone_fx=353, debris_fx=352),
        "ROCK_SMASH": dict(impact=352),
        "DIG": dict(ground_fx=True),
    }
    roster = [
        (4, ["SCRATCH", "EMBER", "GROWL", "METAL_CLAW", "PROTECT", "BRICK_BREAK", "SMOKESCREEN"]),
        (16, ["TACKLE", "GUST", "SAND_ATTACK", "QUICK_ATTACK", "STEEL_WING", "PROTECT", "WHIRLWIND"]),
        (19, ["TACKLE"]),
        (27, ["SCRATCH"]),
        (50, ["SCRATCH"]),
        (74, ["TACKLE"]),
        (95, ["TACKLE"]),
    ]
    implemented = (
        {action for _, actions in roster for action in actions}
        | set(field_tuning)
        | set(descriptions)
        | {key.removeprefix("MOVE_") for key in batches}
    )
    inheritance = Inheritance(implemented, inputs, library / "data")
    pack["evolutionParents"] = inheritance.parents
    pack["learnsetHistory"] = inheritance.learnsets
    rescue = rescue_bodies.RescueRoster(inheritance, inputs, library / "data")
    existing = {dex for dex, _ in roster}
    species = range(1, 152)  # All learnable field moves and their users are playable in story.
    roster.extend((dex, []) for dex in sorted(species) if dex not in existing)
    roster.extend((dex, []) for dex in sorted(rescue.species))
    import math
    from arena_sizes import measure_idle, REACH_STRENGTH

    median = read(library / "data/arena-sizes.json")["median_side_px"]
    extra_scales = {}
    for dex, actions in roster:
        legacy_defaults = bool(actions)
        if dex in rescue.species:
            body = rescue_bodies.body(dex, rescue.species[dex], pack["timebase"], inputs["sprites"][dex])
            size = measure_idle(body, library)
            scale = math.sqrt(size["mean_side_px"] / median)
            reach = 1 + REACH_STRENGTH * (scale - 1)
            fitter.sizes[dex] = reach
            extra_scales[dex] = dict(size=scale, reach=reach)
            idle_width[dex] = max(w for w, h in size["visible_wh_by_facing"])
            idle_height[dex] = max(h for w, h in size["visible_wh_by_facing"])
        else:
            body = read(library / f"data/body-{dex:03}.json")
        body["idle_width"] = idle_width[dex]
        body["idle_height"] = idle_height[dex]
        fitter.prepare_body(body)
        # Idle silhouette bounds relative to the real sprite anchor. A few
        # pixels may lie below it; immersion must not count those twice.
        idle = next(c for c in body["clips"] if c["id"].endswith(".07"))
        body["water_idle"] = []
        for track in idle["directions"]:
            frame = track["frames"][0]
            ys = [y for _, y in fitter.pixels(frame)]
            body["water_idle"].append(
                {
                    "height": max(ys) - min(ys) + 1,
                    "bottom": max(ys) + 0.5 + frame["offset"][1] - frame["origin"][1],
                }
            )
        moves = rescue.recipes(dex, body) if dex in rescue.species else inheritance.recipes(dex, body)
        add_field_teaching(
            dex,
            body,
            moves,
            inheritance.sources,
            inheritance.evidence,
            rescue.species.get(dex, {}).get("selectors"),
            inputs["teaching"],
        )
        if dex in inputs["rock_slide"]:
            add_rock_slide(dex, body, moves, inheritance.evidence["move:MOVE_ROCK_SLIDE"])
        if f"{dex:03}:MOVE_STRENGTH" in moves:
            actions.append("STRENGTH")
        actions.extend(
            move for move in ("ROCK_THROW", "ROCK_TOMB", "ROCK_SMASH") if f"{dex:03}:MOVE_{move}" in moves
        )
        actions.extend(move for move in descriptions if f"{dex:03}:MOVE_{move}" in moves)
        default_actions = list(actions)
        available_actions = implemented
        if dex in rescue_bodies.SIGNATURES:
            available_actions = implemented | {rescue_bodies.SIGNATURES[dex].removeprefix("MOVE_")}
        actions.extend(
            action
            for action in sorted(available_actions)
            if f"{dex:03}:MOVE_{action}" in moves and eligible(moves[f"{dex:03}:MOVE_{action}"])
        )
        actions.extend(
            key.removeprefix("MOVE_")
            for key in batches
            if f"{dex:03}:{key}" in moves and eligible(moves[f"{dex:03}:{key}"])
        )
        actions = list(dict.fromkeys(actions))
        actions.extend(
            key.split(":MOVE_")[1]
            for key, recipe in moves.items()
            if (recipe.get("inherited_only") or recipe.get("trainer_sketch"))
            and key.split(":MOVE_")[1] not in actions
        )
        clips = {f"body.{dex:03}.{role:02}" for role in (0, 5, 6, 7)}
        # Story-only Wake tracks are species-specific; never assume animation 14.
        wake = next((clip for clip in body["clips"] if clip.get("label", {}).get("name") == "Wake"), None)
        if wake:
            body["wake_clip"] = wake["id"]
            clips.add(wake["id"])
        pool = []
        for action in actions:
            key = f"{dex:03}:MOVE_{action}"
            recipe = moves[key]
            definition = batches.get("MOVE_" + action)
            if definition:
                recipe = patch_recipe(recipe, definition)
                apply_field_pose(recipe, moves)
                validate_recipe(recipe)
            fx_patch = field_fx.get(action, {})
            required = set(recipe["required_effects"])
            fx_roles = ("projectile", "impact", "stone_fx", "debris_fx", "beam", "release")
            for role in fx_roles:
                if role in fx_patch:
                    required.discard(recipe["presentation"].get(role))
            for section, overrides in (
                ("tuning", field_tuning),
                ("behavior", field_behavior),
                ("presentation", field_fx),
            ):
                patch = overrides.get(action, {})
                recipe[section].update(patch)
                recipe["adaptation"].update(patch)
            # Field-wide ranged pacing. Preserve native windup/release timing;
            # only stretch the body frames after the last release event.
            tune = recipe["adaptation"]
            ranged = (
                tune["kind"] in {"projectile", "beam", "strike", "ground", "electric"}
                or (tune["kind"] == "area" and tune["range"] >= 40)
                or action == "WHIRLWIND"
            )
            if ranged and tune.get("revision") != "fissure":
                pacing = dict(
                    cooldown=round(max(1.5, tune["cooldown"] * 1.5), 3),
                    recovery=max(0.45, tune["recovery"]),
                    post_release_speed=0.6,
                    finish_body=True,
                )
                recipe["tuning"].update(pacing)
                recipe["adaptation"].update(pacing)
            if tune.get("revision") in {"poison", "fast"}:
                for section in ("tuning", "adaptation"):
                    recipe[section].update(recovery=0.1, post_release_speed=1.8, finish_body=False)
            if (tune["kind"] == "melee" and not ranged) or tune["kind"] == "vines":
                assistance = dict(
                    tracking_commit=0.06,
                    tracking_turn=540,
                    approach_step=0 if tune.get("lunge_distance") else 6,
                    approach_seconds=0.1,
                )
                if tune["kind"] == "melee":
                    assistance.update(contact_half_angle=20, melee_active_seconds=0.15)
                recipe["tuning"].update(assistance)
                recipe["adaptation"].update(assistance)
            if definition:
                apply_assistance(recipe, definition)
            fitter.apply(recipe)
            required.update(
                recipe["presentation"][role]
                for role in fx_roles
                if recipe["presentation"].get(role) is not None
            )
            recipe["required_effects"] = sorted(required)
            learned = recipe["source"]["selection"]["learned_by"]
            assert (
                learned["levels"]
                or learned["tm_hm"]
                or learned.get("tutor")
                or learned.get("starter")
                or recipe.get("inherited_only")
                or recipe.get("trainer_sketch")
            ), key
            pool.append(
                dict(
                    key=key,
                    level=min(learned["levels"]) if learned["levels"] else 0,
                    machine=learned["tm_hm"],
                    **({"sketch": recipe["trainer_sketch"]} if recipe.get("trainer_sketch") else {}),
                    **({"tutor": True} if learned.get("tutor") else {}),
                    **({"inherited": True} if recipe.get("inherited_only") else {}),
                )
            )
            if action in descriptions:
                recipe["field_description"] = descriptions[action]
            pack["moves"][key] = recipe
            recipe["category"] = by_name[
                {"VACUUM_CUT": "AIRCUTTER", "WIDE_SLASH": "SLASH"}.get(action, action.replace("_", ""))
            ]
            recipe["move_type"] = move_info["MOVE_" + action]["properties"]["type"].removeprefix("TYPE_")
            if action in ("VACUUM_CUT", "WIDE_SLASH"):
                recipe.update(
                    rescueTechnique=True, move_type="FLYING" if action == "VACUUM_CUT" else "NORMAL"
                )
            clips.add(recipe["body_clip"])
            if recipe.get("charge_body_clip"):
                clips.add(recipe["charge_body_clip"])
            effects.update(recipe["required_effects"])
        # The Combat Lab can assign additional moves to the former Lab-only
        # species. Keep their native clips available for those move previews.
        if dex <= 151 or dex in POSTGAME:
            body["clips"] = [clip for clip in body["clips"] if clip["id"] in clips]
        pack["fieldMoves"][str(dex)] = pool
        if not legacy_defaults:
            default_actions = [
                row["key"].split(":MOVE_")[1]
                for row in sorted(
                    pool,
                    key=lambda row: (
                        (pack["moves"][row["key"]]["adaptation"].get("damage") or 0) <= 0,
                        row["level"] or 999,
                        row["key"],
                    ),
                )
            ]
        preferred = story_loadouts.get(str(dex), list(dict.fromkeys(default_actions + actions)))
        pack["defaultFieldMoves"][str(dex)] = equipped(dex, preferred, pool)
        pack["bodies"][str(dex)] = body
        image(body["image"])
    pack["rescueScales"] = extra_scales
    pack["unownLayouts"] = {}
    for variant, raw in inputs["forms"].items():
        pack["unownLayouts"][variant] = raw["sprite"]
        image(raw["image"])
    if fitter.sheet:
        fitter.sheet.close()
    pack["inheritanceMappings"] = inheritance.mappings
    for effect in sorted(effects):
        clip = read(library / f"data/fx-{effect:03}.json")
        if effect == 210:
            from PIL import Image

            sheet = Image.open(library / clip["image"]).convert("RGBA")
            clip["hold_ticks"] = []
            for track in clip["directions"]:
                rows, at = [], 0
                for frame in track["frames"]:
                    x, y, width, height = frame["rect"]
                    alpha = sheet.crop((x, y, x + width, y + height)).getchannel("A")
                    count = sum(alpha.histogram()[1:])
                    rows.append((count, at + frame["duration_ticks"] * 0.5, at, at + frame["duration_ticks"]))
                    at += frame["duration_ticks"]
                selected = sorted(sorted(rows, reverse=True)[:3], key=lambda row: row[1])
                clip["hold_ticks"].append(
                    dict(ages=[row[1] for row in selected], start=selected[0][2], end=selected[-1][3])
                )
        pack["effects"][str(effect)] = clip
        image(clip["image"])
    if 83 in effects:
        from PIL import Image

        wind = read(library / "data/fx-083.json")
        wind["id"] = "gust-centered"
        with Image.open(library / wind["image"]) as sheet:
            alpha = sheet.convert("RGBA").getchannel("A")
            for track in wind["directions"]:
                for frame in track["frames"]:
                    x, y, w, h = frame["rect"]
                    bounds = alpha.crop((x, y, x + w, y + h)).getbbox()
                    if bounds:
                        left, top, right, bottom = bounds
                        frame.update(origin=[(left + right) // 2, (top + bottom) // 2], offset=[0, 0])
        pack["effects"]["gust-centered"] = wind
    for variant in ("single-seed", "single-pin"):
        clip = read(library / f"assets/{variant}.json")
        pack["effects"][variant] = clip
        shutil.copy2(library / f"assets/{variant}.png", target / clip["image"])
    if 74 in effects:
        clip = read(library / "assets/flamethrower-centered.json")
        pack["effects"]["flamethrower-centered"] = clip
        destination = target / clip["image"]
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(library / clip["image"], destination)
    pack["parts"] = []
    for group in ("bodies", "effects", "moves", "fieldMoves"):
        pack["parts"].extend(write_library_parts(target, group, "field", pack[group]))
        pack[group] = {}
    (target / "library.lua").write_text("return " + lua(pack) + "\n", encoding="utf-8", newline="\n")
