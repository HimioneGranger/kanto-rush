"""Source fingerprints and output ownership for the installed asset generators."""

import ast
import hashlib
import json
from pathlib import Path

from combat.rom import FIRERED_SHA1, RESCUE_SHA1

MENU_ART = ("assets/menu.png", "assets/launcher.png", "assets/launcher.ico")


def hash_parts(parts):
    digest = hashlib.sha256()
    for name, contents in sorted(parts):
        digest.update(name.encode() + b"\0" + hashlib.sha256(contents).digest())
    return digest.hexdigest()


def python_parts(file):
    # Shared entry points contain several independent generators. Keep module
    # settings/imports as dependencies of every generator in that module.
    source = file.read_text(encoding="utf-8")
    functions, shared = {}, []
    for node in ast.parse(source).body:
        if isinstance(node, ast.FunctionDef):
            functions[node.name] = node
        elif not isinstance(node, ast.Expr):
            shared.append(ast.get_source_segment(source, node))
    parts = {"module": "\n".join(shared).encode()}
    for name in functions:
        required, pending = set(), [name]
        while pending:
            item = pending.pop()
            if item in required:
                continue
            required.add(item)
            pending.extend(node.id for node in ast.walk(functions[item])
                           if isinstance(node, ast.Name) and node.id in functions)
        parts[name] = hash_parts((key, ast.get_source_segment(source, functions[key]).encode())
                                 for key in required).encode()
    return parts


def mod_source(name):
    # Setup copies authored files verbatim. Only generated paths have a different owner.
    if any(part.startswith(".") or part == "__pycache__" for part in Path(name).parts):
        return False
    return not (name.startswith(("field-", "assets/body/", "assets/effects/", "assets/shiny/"))
                or name in {"library.lua", "kernel.lua", "combat_audio_profiles.lua", "kanto-backdrop.json",
                            "lab/catalog.lua", "lab/species.png", *MENU_ART, "assets/shiny-stars.png",
                            "assets/pidgey-shadow-flight.png", "assets/single-pin.png", "assets/single-seed.png"})


def pack_overrides(runtime, group):
    base = runtime / "mod"
    for path in base.rglob("*"):
        name = path.relative_to(base).as_posix()
        if (path.is_file() and not any(part.startswith(".") for part in path.relative_to(base).parts)
                and not mod_source(name) and output_group("mods/kanto_field/" + name) == group):
            yield name, path


def asset_stamps(root):
    runtime = root / "runtime"
    combat = root / "combat"
    hashes = {}

    def files(*paths):
        for path in paths:
            if path not in hashes:
                hashes[path] = path.read_bytes()
            yield path.relative_to(root).as_posix(), hashes[path]

    def function(module, *names):
        return [(name, module[name]) for name in ("module", *names)]

    runners = python_parts(root / "installer/assets.py")
    assembly = python_parts(runtime / "assemble.py")
    lab = python_parts(runtime / "lab_assets.py")
    image_deps = root / "requirements.txt"
    loadouts = combat / "rules/story-loadouts.json"
    combat_files = [p for p in combat.rglob("*") if p.is_file() and p != loadouts
                    and p.suffix in (".py", ".json") and p.name not in ("compare.py", "shiny.py")]
    combat_files.extend(path for _, path in pack_overrides(runtime, "combat"))
    shiny_files = [path for _, path in pack_overrides(runtime, "shiny")]
    engine = root / "installer/engine.py"
    driver = runtime / "kanto_setup.lua"
    importer = [*files(driver, root / "installer/love.py"), *function(runners, "native_import")]
    override_species = sorted(json.loads(loadouts.read_text(encoding="utf-8")))
    return {
        "engine": hash_parts(files(engine, *(runtime / "engine").glob("*.patch"))),
        "firered": hash_parts([*importer, *files(runtime / "kanto_import_firered.lua"), ("rom", FIRERED_SHA1.encode())]),
        "rescue": hash_parts([*importer, *files(runtime / "kanto_import_rescue.lua"), ("rom", RESCUE_SHA1.encode())]),
        "combat": hash_parts([*files(*combat_files, image_deps), *function(runners, "combat_pack"),
                              ("overridden species", json.dumps(override_species).encode())]),
        "loadouts": hash_parts(files(loadouts, combat / "loadouts.py", combat / "compare.py", combat / "serialize.py")),
        "shiny": hash_parts(files(combat / "shiny.py", combat / "rom.py", image_deps, *shiny_files)),
        "catalog": hash_parts([*files(combat / "rom.py", combat / "serialize.py"),
                               *function(lab, "build_catalog")]),
        "menu": hash_parts(files(runtime / "menu_art.py", image_deps)),
        "portraits": hash_parts([*files(image_deps), *function(lab, "build_portraits")]),
        "audio": hash_parts([*files(runtime / "audio_profiles.py", runtime / "kanto_import_audio.lua", combat / "move_batches.py",
                                    combat / "compare.py", combat / "serialize.py"),
                             *function(assembly, "build_audio")]),
        "scales": hash_parts([*files(combat / "arena_sizes.py", combat / "compare.py", image_deps),
                              *function(assembly, "build_scales")]),
        "kernel": hash_parts(function(assembly, "build_kernel")),
        "backdrop": hash_parts([*files(runtime / "backdrop.json"), *function(assembly, "build_backdrop")]),
        "shadow": hash_parts([*files(image_deps), *function(assembly, "flight_shadow")]),
        "stars": hash_parts(function(assembly, "shiny_stars")),
    }


def output_group(name):
    if name.startswith("kanto-engine/"):
        return "engine"
    if name.startswith("firered/"):
        return "firered"
    if name.startswith("asset_packs/pmd_red/"):
        return "rescue"
    file = name.removeprefix("mods/kanto_field/")
    if file.startswith("assets/shiny/"):
        return "shiny"
    if file in MENU_ART:
        return "menu"
    return {
        "lab/catalog.lua": "catalog", "lab/species.png": "portraits",
        "combat_audio_profiles.lua": "audio", "field-species-scales.lua": "scales",
        "kernel.lua": "kernel", "kanto-backdrop.json": "backdrop",
        "assets/pidgey-shadow-flight.png": "shadow", "assets/shiny-stars.png": "stars",
    }.get(file, "combat")


def import_dependencies(engine_files):
    """Classify actual changed engine outputs, after applying verified patches."""
    parts = set()
    for name in engine_files:
        path = name.removeprefix("kanto-engine/")
        if path.startswith(("src/ui/", "src/field/", "src/core/game3/battle/")):
            continue
        if path in ("src/core/Game3.lua", "LICENSE.MD"):
            continue
        if path.startswith("src/import/pmd/"):
            parts.add("rescue")
        elif (path.startswith(("src/import/gba/", "src/core/game3/constants/firered/"))
              or path == "src/import/RomExtractorGen3.lua"):
            parts.add("firered")
        else:
            # A changed shared module or entry point can affect both extractors.
            parts.update(("firered", "rescue"))
    return parts
