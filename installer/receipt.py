"""Inputs and installed-file inventory used to choose a Setup path."""

import hashlib
import json
import os
from pathlib import Path
import stat
import tempfile

from installer.generators import asset_stamps, hash_parts, mod_source

MOD = "mods/kanto_field"
ENGINE = "kanto-engine"
COMPONENTS = ("firered", "asset_packs/pmd_red", MOD, ENGINE)
RECEIPT = "kanto-rush-install.json"
MENU_FILES = ("kanto_credit.lua", "kanto_title.lua", "kanto_profiles.lua", "kanto_menu_layout.lua",
              "kanto_new_game.lua", "kanto_starters.lua", "kanto_roster.lua")
IMPORT_FILES = ("kanto_setup.lua", "kanto_import_firered.lua", "kanto_import_rescue.lua", "kanto_import_audio.lua")
KERNEL_MODULES = ("combat_shapes", "behaviors", "sim", "poses", "combat_feedback")
KERNEL = MOD + "/kernel.lua"
REQUIRED = {"firered/rom-cache.complete", "asset_packs/pmd_red/sprites/pack.lua",
            MOD + "/library.lua", ENGINE + "/main.lua", MOD + "/field-species-scales.lua", KERNEL}

# Both releases used identical engine and asset inputs. Their old receipts
# also hashed verify.lua and installer bookkeeping, in OS-specific path order.
LEGACY_LAB_BUILDS = (
    "7697784c85764a4da9d2455feecb979e6cd4d7742723109144ef2e4f783cb5bf",  # 678c8ba, POSIX
    "5b37446d241bff0ca7093ddd1bd1c6a1c75a8aaef9479933ab40f8aa2efb5ed7",  # 678c8ba, Windows
    "a8e1a98c4cceaf9110393f3b7a23f759324aa5a76359e162506c85828f913482",  # cc8c391, POSIX
    "bce84fc1eb08f85d83b934f433ad096f031acb143c4cf7e694821e47855bd85c",  # cc8c391, Windows
)

# The first component-less v2 release predates a UI-only engine patch.
LEGACY_INTRO_BUILDS = (
    "da66f8f290710673fec6b1c1fb5654d26561396b404a5e507354b5c2e9b15e39",  # a675522, POSIX
    "3ae163df2e8cb22332dc27c674a13d29a2124f9b3a36163b2c49a1ab57cf7907",  # a675522, Windows
)


def digest_file(path, algorithm="sha256"):
    digest = hashlib.new(algorithm)
    with path.open("rb") as source:
        for block in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def direct_sources(runtime):
    sources = {ENGINE + "/" + name: runtime / name for name in (*MENU_FILES, *IMPORT_FILES)}
    mod = runtime / "mod"
    for path in mod.rglob("*"):
        name = path.relative_to(mod).as_posix()
        if path.is_file() and mod_source(name):
            sources[MOD + "/" + name] = path
    return sources


def input_stamps(root, sources):
    runtime = root / "runtime"
    kernel = [runtime / "kernel" / (name + ".lua") for name in KERNEL_MODULES]
    # The verification driver runs from the checkout. It produces no installed output.
    build = asset_stamps(root)
    build["kernel"] = hash_parts([("generator", build["kernel"].encode()),
                                  ("order", "\0".join(KERNEL_MODULES).encode())])
    gameplay = {name: digest_file(path) for name, path in sources.items()}
    # Preserve the gameplay fingerprints from pre-component receipts.
    gameplay[KERNEL] = hash_parts((p.relative_to(root).as_posix(), p.read_bytes()) for p in kernel)
    return build, gameplay


def recorded_build(stored):
    if stored not in LEGACY_LAB_BUILDS and stored not in LEGACY_INTRO_BUILDS:
        return stored
    legacy = Path(__file__).with_name("legacy-assets.json")
    parts = json.loads(legacy.read_text(encoding="utf-8"))
    if stored in LEGACY_INTRO_BUILDS:
        parts["engine"] = "58178f641fc9023ba972dd8d171c2a50d691f83c83ef74618da1be4eb3c006f3"
    return parts


def matches_build(stored, current):
    return recorded_build(stored) == current


def metadata(path):
    info = path.lstat()
    if not stat.S_ISREG(info.st_mode):
        raise ValueError(f"Expected an installed file at {path}")
    return [info.st_size, info.st_mtime_ns, info.st_ctime_ns]


def file_record(path):
    return [digest_file(path), *metadata(path)]


def inventory(profile):
    return {p.relative_to(profile).as_posix(): file_record(p)
            for part in COMPONENTS for p in (profile / part).rglob("*") if p.is_file()}


def managed_name(name):
    path = Path(name)
    return (not path.drive and not path.is_absolute() and path.as_posix() == name
            and ".." not in path.parts and "\\" not in name
            and any(name.startswith(part + "/") for part in COMPONENTS))


def checked_receipt(profile, build, damaged=None):
    """Return a reusable receipt and refresh flags. Rehash only metadata misses."""
    try:
        data = json.loads((profile / RECEIPT).read_text(encoding="utf-8"))
        previous = recorded_build(data.get("build"))
        if data.get("format") != 2:
            return None, False
        if previous != build and not (isinstance(previous, dict) and isinstance(build, dict)
                and previous.keys() <= build.keys()
                and all(isinstance(v, str) and len(v) == 64 for v in previous.values())):
            return None, False
        files = data["files"]
        if not REQUIRED.issubset(files) or not data["gameplay"].keys() <= files.keys():
            return None, False
        for name in data["gameplay"]:
            folder, _, filename = name.rpartition("/")
            if not (name == KERNEL or name.startswith(MOD + "/") and mod_source(name.removeprefix(MOD + "/"))
                    or folder == ENGINE and filename in (*MENU_FILES, *IMPORT_FILES)):
                return None, False
        refreshed = data["build"] != previous
        if refreshed:
            # This copied engine helper became an individually managed script.
            driver = ENGINE + "/kanto_setup.lua"
            if driver in files:
                data["gameplay"].setdefault(driver, files[driver][0])
        data["build"] = previous
        for name, record in files.items():
            if not managed_name(name) or not isinstance(record, list) or len(record) != 4:
                return None, False
            path = profile / name
            try:
                now = metadata(path)
            except FileNotFoundError:
                if damaged is None:
                    return None, False
                damaged.add(name)
                continue
            if now != record[1:]:
                if now[0] != record[1] or digest_file(path) != record[0]:
                    if damaged is None:
                        return None, False
                    damaged.add(name)
                    continue
                record[1:] = now
                refreshed = True
        return data, refreshed
    except (OSError, ValueError, KeyError, TypeError, AttributeError):
        return None, False


def write_receipt(profile, data):
    with tempfile.TemporaryDirectory(dir=profile) as folder:
        tmp = Path(folder) / RECEIPT
        tmp.write_text(json.dumps(data, separators=(",", ":")) + "\n", encoding="utf-8")
        os.replace(tmp, profile / RECEIPT)
