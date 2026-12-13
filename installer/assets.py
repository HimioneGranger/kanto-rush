"""Regenerate invalidated outputs in the disposable profile before publication."""

from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

from installer.generators import import_dependencies, output_group, pack_overrides
from installer.receipt import ENGINE, KERNEL, MOD, digest_file


def combat_pack(root, output, fr, pmd, *, shinies, cache=True):
    args = [sys.executable, root / "combat/build.py", "--all-species", "--firered", fr,
            "--rescue-team", pmd, "--output", output]
    if cache:
        args.extend(["--native-cache", root / "build/native-combat"])
    if not shinies:
        args.append("--skip-shinies")
    subprocess.run(args, check=True)


def native_import(run_love, executable, engine, stage, part, fr, pmd):
    marker = stage / "import.path"
    marker.unlink(missing_ok=True)
    run_love(executable, engine, stage.name, "import", KANTO_IMPORT_PART=part,
             KANTO_IMPORT_RECEIPT=str(marker), KANTO_FIRERED=str(fr),
             KANTO_RESCUE_TEAM=str(pmd), POKEPORT_BACKGROUND="1")
    if Path(marker.read_text(encoding="utf-8")).resolve() != stage.resolve():
        raise ValueError("LÖVE used an unexpected import directory.")


def generate(stage, receipt, groups, changed, *, damaged, root, roms, engine, executable,
             engine_source, run_love):
    from installer.engine import engine_checkout
    from installer.generators import MENU_ART
    from assemble import build_audio, build_backdrop, build_kernel, build_scales, flight_shadow, shiny_stars
    from lab_assets import build_catalog, build_portraits
    from menu_art import build_menu_art
    from loadouts import update_loadouts
    from shiny import build_shinies

    fr, pmd = roms
    mod = stage / MOD
    files = receipt["files"]
    # The caller already staged new and removed source files, including files
    # absent from an older receipt. An engine rebuild must leave those alone.
    direct = receipt["gameplay"].keys() | changed
    outputs = set()

    def result(name, path=None):
        if path is None:
            path = stage / name
        if not path.exists() or name not in files or digest_file(path) != files[name][0]:
            outputs.add(name)
            changed.add(name)
        elif name in damaged:
            changed.add(name)

    def tree(group, source, prefix):
        # A generator owns its complete output set, including retired pack chunks.
        # Direct gameplay files are installed by the caller.
        previous = {n for n in files if n not in direct and output_group(n) == group}
        produced = set()
        for path in source.rglob("*"):
            if path.is_file():
                name = prefix + "/" + path.relative_to(source).as_posix()
                if name in direct or output_group(name) != group:
                    continue
                produced.add(name)
                result(name, path)
                if name not in changed:
                    continue
                dest = stage / name
                if dest != path:
                    dest.parent.mkdir(parents=True, exist_ok=True)
                    shutil.copyfile(path, dest)
        for name in previous - produced:
            (stage / name).unlink(missing_ok=True)
            result(name)

    with tempfile.TemporaryDirectory(dir=stage) as temp:
        work = Path(temp)
        if "engine" in groups:
            print("Updating the patched engine", flush=True)
            engine_checkout(engine_source, work / "git", work / ENGINE)
            tree("engine", work / ENGINE, ENGINE)
            groups.update(import_dependencies(outputs))

        native = groups & {"firered", "rescue"}
        if native:
            for group in native:
                dest = stage / ("firered" if group == "firered" else "asset_packs/pmd_red")
                if dest.exists():
                    shutil.rmtree(dest)
            print("Importing " + " and ".join(sorted(native)), flush=True)
            native_import(run_love, executable, engine, stage,
                          "all" if len(native) == 2 else next(iter(native)), fr, pmd)
            for group in native:
                prefix = "firered" if group == "firered" else "asset_packs/pmd_red"
                tree(group, stage / prefix, prefix)

        # The clean pack builds its palettes before authored files overlay the
        # generated pack. Use that same order for a checkout with custom sheets.
        overlays = [*pack_overrides(root / "runtime", "combat"), *pack_overrides(root / "runtime", "shiny")]
        combined = bool(overlays and groups & {"combat", "shiny"})
        if "combat" in groups or combined:
            print("Compiling the combat library", flush=True)
            pack = work / "combat"
            from compare import read_table
            old_index = mod / "library.lua"
            old_parts = (read_table(old_index)["parts"] if old_index.exists()
                         and MOD + "/library.lua" not in damaged else [])
            combat_pack(root, pack, fr, pmd, shinies=combined)
            for name, path in overlays:
                dest = pack / name
                dest.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(path, dest)
            tree("combat", pack, MOD)
            if MOD + "/library.lua" in outputs:
                new_parts = read_table(old_index)["parts"]
                for prefix, consumer in (("field-moves-", "audio"), ("field-bodies-", "scales")):
                    if [p for p in old_parts if p.startswith(prefix)] != [p for p in new_parts if p.startswith(prefix)]:
                        groups.add(consumer)
            if combined:
                tree("shiny", pack / "assets/shiny", MOD + "/assets/shiny")

        elif "loadouts" in groups and not (root / "runtime/mod/library.lua").exists():
            update_loadouts(mod, root / "combat/rules/story-loadouts.json")
            result(MOD + "/library.lua")

        bodies = {n for n in outputs if n.startswith(MOD + "/assets/body/")}
        if not combined and "shiny" in groups:
            print("Updating shiny palettes", flush=True)
            build_shinies(fr.read_bytes(), mod, work)
            tree("shiny", work / "assets/shiny", MOD + "/assets/shiny")
        elif not combined and bodies:
            rom = fr.read_bytes()
            for name in bodies:
                dest = name.replace("/body/", "/shiny/")
                if (stage / name).exists():
                    build_shinies(rom, mod, mod, names=[Path(name).name])
                else:
                    (stage / dest).unlink(missing_ok=True)
                result(dest)

        if "scales" in groups or bodies or any(n.startswith(MOD + "/field-bodies-") for n in outputs):
            build_scales(mod)
            result(MOD + "/field-species-scales.lua")
        if "kernel" in groups or MOD + "/field-species-scales.lua" in outputs:
            build_kernel(mod)
            result(KERNEL)

        gba = "firered/data/generated/gba/pokemon/"
        if "menu" in groups or "firered/data/generated/gba/intro/title_logo.png" in outputs:
            build_menu_art(stage, mod)
            for name in MENU_ART:
                result(MOD + "/" + name)
        if "catalog" in groups:
            build_catalog(mod, pmd.read_bytes())
            result(MOD + "/lab/catalog.lua")
        if "portraits" in groups or any(n == gba + "national.lua" or n.startswith(gba + "front/") for n in outputs):
            build_portraits(mod)
            result(MOD + "/lab/species.png")

        if ("audio" in groups or any(n.startswith(MOD + "/field-moves-") for n in outputs)
                or gba + "battle_anims/pack.lua" in outputs
                or ENGINE + "/src/core/game3/constants/firered/moves.lua" in outputs):
            if not (stage / "kanto-audio-input.json").exists():
                native_import(run_love, executable, engine, stage, "audio", fr, pmd)
            build_audio(stage, mod)
            result(MOD + "/combat_audio_profiles.lua")
        if "backdrop" in groups:
            build_backdrop(mod)
            result(MOD + "/kanto-backdrop.json")
        if "shadow" in groups or MOD + "/assets/body/016.png" in bodies:
            flight_shadow(mod)
            result(MOD + "/assets/pidgey-shadow-flight.png")
        if "stars" in groups or gba + "battle_anims/tags/GOLD_STARS.png" in outputs:
            shiny_stars(stage, mod)
            result(MOD + "/assets/shiny-stars.png")
