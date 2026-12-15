"""Build and play the Kanto Rush story demo using two local GBA files."""

import argparse
import errno
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import uuid
from contextlib import contextmanager
from pathlib import Path

from combat.rom import FIRERED_SHA1, RESCUE_SHA1
from installer.assets import combat_pack, generate, native_import
from installer.generators import output_group
from installer.engine import BASE, TREES, UPSTREAM, engine_checkout
from installer.love import love_executable
from installer.receipt import (
    COMPONENTS, ENGINE, KERNEL, MOD, RECEIPT, checked_receipt, digest_file,
    direct_sources, file_record, input_stamps, inventory, write_receipt,
)
from installer.transaction import publish, recover

ROOT = Path(__file__).resolve().parent
RUNTIME = ROOT / "runtime"
CREDIT = "Based on the Pokemon Gen 1 Recompilation Project by BOIS CLUB GAMES, LLC (https://github.com/bryanthaboi/gen1recomp)"


def rom_paths(firered=None, rescue_team=None):
    folder = ROOT / "ROMs"
    requested = (
        ("Pokémon FireRed", FIRERED_SHA1, firered),
        ("Pokémon Mystery Dungeon: Red Rescue Team", RESCUE_SHA1, rescue_team),
    )
    found, rejected = {}, []
    if any(path is None for _, _, path in requested) and folder.is_dir():
        for file in sorted(folder.iterdir()):
            if file.suffix.lower() != ".gba" or not file.is_file():
                continue
            sha = digest_file(file, "sha1")
            if sha in (FIRERED_SHA1, RESCUE_SHA1):
                found.setdefault(sha, file)
            else:
                rejected.append(f"  {file.name}  {sha}")
    missing = []
    for name, sha, path in requested:
        if path is not None:
            if digest_file(path, "sha1") != sha:
                raise ValueError(
                    f"Unsupported {name} ROM at {path}. Expected SHA-1 {sha}."
                )
            found[sha] = path
        if sha not in found:
            missing.append(f"  {name}  {sha}")
    if missing:
        message = [
            f"Place these unzipped .gba files in {folder}, then run Setup again:",
            *missing,
        ]
        if rejected:
            message.extend(
                ["Unrecognized .gba files (name and actual SHA-1):", *rejected]
            )
        raise ValueError("\n".join(message))
    return found[FIRERED_SHA1].resolve(), found[RESCUE_SHA1].resolve()


def profile_root():
    if sys.platform == "darwin":
        return Path.home() / "Library/Application Support/LOVE"
    if os.name == "nt":
        return Path(os.environ["APPDATA"]) / "LOVE"
    return (
        Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share") / "love"
    )


def run_love(executable, engine, identity, mode, timeout=None, **extra):
    env = {
        k: v for k, v in os.environ.items() if not k.startswith(("POKEPORT_", "KANTO_"))
    }
    env.update(
        POKEPORT_IDENTITY=identity,
        POKEPORT_VERSION="firered",
        POKEPORT_SPEED="1",
        KANTO_RUSH_MODE=mode,
        **extra,
    )
    subprocess.run(
        [executable, str(engine)], cwd=engine, env=env, check=True, timeout=timeout
    )


@contextmanager
def locked(profile):
    profile.mkdir(parents=True, exist_ok=True)
    with (profile / ".kanto-rush.lock").open("a+b") as lock:
        try:
            if os.name == "nt":
                import msvcrt

                if not lock.tell():
                    lock.write(b"0")
                    lock.flush()
                lock.seek(0)
                msvcrt.locking(lock.fileno(), msvcrt.LK_NBLCK, 1)
            else:
                import fcntl

                fcntl.flock(lock.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError as error:
            raise ValueError("This Kanto Rush profile is already in use.") from error
        yield


def stage_tree(source, dest):
    dest.parent.mkdir(parents=True, exist_ok=True)
    if sys.platform == "darwin":
        # APFS can clone a whole directory in one operation, including its children.
        import ctypes
        clone = ctypes.CDLL(None, use_errno=True).clonefile
        clone.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_uint32]
        if clone(os.fsencode(source), os.fsencode(dest), 0) == 0:
            return
        error = ctypes.get_errno()
        if error not in (errno.ENOTSUP, errno.EXDEV, errno.EINVAL, errno.ENOSYS):
            raise OSError(error, os.strerror(error), str(source))
    shutil.copytree(source, dest)


def gameplay_update(profile, executable, receipt, sources, gameplay, changed, *,
                    groups=(), damaged=(), roms=None, engine_source=None):
    changed = set(changed)
    groups = set(groups)
    # This staging directory is also LÖVE's disposable save identity. The
    # engine may write caches while running, so copies must be independent.
    with tempfile.TemporaryDirectory(prefix="kanto-rush-verify-", dir=profile.parent) as folder:
        stage = Path(folder)
        engine = profile / ENGINE
        parts = COMPONENTS[:-1]
        if "engine" in groups or any(name.startswith(ENGINE + "/") for name in changed):
            engine = stage / ENGINE
            parts = COMPONENTS
        for name in parts:
            dest = stage / name
            if not (profile / name).exists():
                dest.mkdir(parents=True)
                continue
            stage_tree(profile / name, dest)

        for name in changed:
            path = stage / name
            if name not in gameplay:
                path.unlink(missing_ok=True)
            elif name == KERNEL:
                from assemble import build_kernel
                if groups:
                    groups.add("kernel")
                else:
                    build_kernel(stage / MOD)
            else:
                path.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(sources[name], path)
                if digest_file(path) != gameplay[name]:
                    raise ValueError("A gameplay source changed during Setup. Rerun Setup to install it.")
                if name.endswith(".json"):
                    json.loads(path.read_text(encoding="utf-8"))

        if groups:
            generate(stage, receipt, groups, changed, damaged=damaged, root=ROOT, roms=roms,
                     engine=engine, executable=executable, engine_source=engine_source, run_love=run_love)
        story_files = {ENGINE + "/" + name for name in ("kanto_profiles.lua", "kanto_roster.lua", "kanto_starters.lua")}
        if story_files.intersection(changed) or MOD + "/starter_balls.lua" in changed:
            print("Checking the story and save flows in a disposable profile…", flush=True)
            run_checks(engine, stage, executable, story_checks())
        elif changed:
            scripts = [name.removeprefix(ENGINE + "/") for name in changed if name in gameplay and name.endswith(".lua")]
            (stage / "setup-scripts.txt").write_text("\n".join(scripts), encoding="utf-8")
            run_checks(engine, stage, executable, [(ROOT / "tests/setup_smoke.lua", "setup-smoke-ok")])

        for name in changed:
            if (stage / name).is_file():
                receipt["files"][name] = file_record(stage / name)
            else:
                del receipt["files"][name]
        check_inputs(build=receipt["build"], gameplay=gameplay)
        receipt["gameplay"] = gameplay
        write_receipt(stage, receipt)
        publish(stage, profile, (*sorted(changed), RECEIPT))
        print(f"Installed {len(changed)} changed game file(s).", flush=True)


def check_inputs(build, gameplay):
    if input_stamps(ROOT, direct_sources(RUNTIME)) != (build, gameplay):
        raise ValueError("Build inputs changed while Setup was running. Rerun Setup to install them.")


def setup(args, profile, executable):
    fr, pmd = rom_paths(args.firered, args.rescue_team)
    sources = direct_sources(RUNTIME)
    build, gameplay = input_stamps(ROOT, sources)
    sys.path[:0] = [str(RUNTIME), str(ROOT / "combat")]
    source = str(Path(args.engine_source).resolve()) if args.engine_source else UPSTREAM
    if not args.force:
        damaged = set()
        receipt, refreshed = checked_receipt(profile, build, damaged)
        if receipt:
            previous = receipt["gameplay"]
            changed = {name for name in gameplay.keys() | previous.keys()
                       if gameplay.get(name) != previous.get(name) or name in damaged}
            groups = {name for name in build if build[name] != receipt["build"].get(name)}
            groups.update(output_group(name) for name in damaged if name not in previous)
            receipt["build"] = build
            if "engine" in groups:
                receipt.update(base=BASE, engine_tree=TREES["ability-capsule"])
            if not changed and not groups:
                if refreshed:
                    write_receipt(profile, receipt)
                print(f"Already verified. Installed files match this checkout. Ready to play in {profile}")
                return
            # A new source file overlapping an existing installed file needs a
            # full assembly to resolve ownership and generator precedence.
            if all(name in previous or not (profile / name).exists() for name in changed):
                if groups:
                    print("Updating generated assets: " + ", ".join(sorted(groups)), flush=True)
                if changed:
                    print(f"Checking {len(changed)} changed gameplay file(s) against the installed assets…", flush=True)
                gameplay_update(profile, executable, receipt, sources, gameplay, changed,
                                groups=groups, damaged=damaged, roms=(fr, pmd), engine_source=source)
                print(f"Update verified. Ready to play in {profile}")
                return
    from assemble import assemble
    identity = "kanto-rush-import-" + uuid.uuid4().hex
    stage = profile.parent / identity
    stage.mkdir()
    try:
        with tempfile.TemporaryDirectory(dir=stage) as temp:
            work = Path(temp)
            engine = stage / "kanto-engine"
            print("Preparing the pinned engine", flush=True)
            engine_checkout(source, work / "git", engine)
            print("Importing FireRed and Red Rescue Team", flush=True)
            native_import(run_love, executable, engine, stage, "all", fr, pmd)
            mod = stage / MOD
            combat_pack(ROOT, mod, fr, pmd, shinies=True, cache=not args.force)
            print(
                "Building the combat kernel, audio, maps and field graphics", flush=True
            )
            assemble(stage, mod, pmd)
            print(
                "Verifying New Game, starter selection and field combat in a temporary profile…",
                flush=True,
            )
            verify(stage, executable)
            check_inputs(build, gameplay)
            write_receipt(stage, {
                "format": 2, "base": BASE, "engine_tree": TREES["ability-capsule"],
                "build": build, "gameplay": gameplay, "files": inventory(stage),
            })
        publish(stage, profile)
    finally:
        shutil.rmtree(stage)
    print(f"Ready to play. Installed in {profile}")


def story_checks():
    return [(RUNTIME / "verify.lua", marker) for marker in
            ("story-verified.txt", "profiles-verified.txt", "starters-verified.txt")]


def run_checks(engine, scratch, executable, checks):
    for driver, marker in checks:
        run_love(executable, engine, scratch.name, "story", timeout=300,
                 POKEPORT_DRIVER=str(driver), POKEPORT_BACKGROUND="1")
        if not (scratch / marker).is_file():
            raise ValueError(f"Verification ended before writing {marker}.")


def verify(profile, executable, *, encounters=False):
    identity = "kanto-rush-verify-" + uuid.uuid4().hex
    scratch = profile.parent / identity
    scratch.mkdir()
    try:
        for name in ("firered", "asset_packs/pmd_red", "mods/kanto_field"):
            stage_tree(profile / name, scratch / name)
        if encounters:
            checks = [(ROOT / "tests" / f"{name}.lua", f"{name}-verified.txt")
                      for name in ("wild_shuffle", "habitat_reports", "trainer_teams", "field_actions", "battle_rules")]
        else:
            checks = story_checks()
        run_checks(profile / ENGINE, scratch, executable, checks)
    finally:
        shutil.rmtree(scratch)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--love", help="LÖVE 11.5 executable")
    parser.add_argument(
        "--identity", default="kanto-rush", help="Separate Kanto Rush save profile"
    )
    actions = parser.add_subparsers(dest="action", required=True)
    install = actions.add_parser("setup")
    install.add_argument(
        "--firered", type=Path, help="FireRed .gba (otherwise detected in ROMs/)"
    )
    install.add_argument(
        "--rescue-team",
        type=Path,
        help="Red Rescue Team .gba (otherwise detected in ROMs/)",
    )
    install.add_argument(
        "--force", action="store_true", help="Rebuild even a verified installation"
    )
    install.add_argument(
        "--engine-source",
        help="Local Git repository containing the pinned upstream commit",
    )
    actions.add_parser("play")
    check = actions.add_parser(
        "verify",
        help="Test New Game and the first rival battle in a disposable profile",
    )
    check.add_argument(
        "--encounters", action="store_true",
        help="Check encounters, field controls, habitat reports, Pokédex maps, postgame fieldwork and trainer teams",
    )
    args = parser.parse_args()
    if not re.fullmatch(r"kanto-rush(?:-[a-z0-9-]+)?", args.identity):
        parser.error(
            "Use kanto-rush or kanto-rush- followed by a lowercase profile name."
        )
    profile = profile_root() / args.identity
    print(CREDIT, flush=True)
    try:
        executable = love_executable(args.love)
        with locked(profile):
            recover(profile)
            if args.action == "setup":
                setup(args, profile, executable)
            elif not (profile / RECEIPT).is_file():
                parser.error("Run setup for this profile first.")
            elif args.action == "verify":
                verify(profile, executable, encounters=args.encounters)
            else:
                from installer.union import private_bridge
                with private_bridge() as env:
                    run_love(executable, profile / ENGINE, args.identity, "story", **env)
    except (OSError, ValueError, ImportError, subprocess.SubprocessError) as error:
        parser.exit(1, f"{error}\n")


if __name__ == "__main__":
    main()
