"""Prepare the checkout's dependencies and run the story installer."""

import argparse
import os
import re
import subprocess
import sys
from pathlib import Path

import play
from installer.launch import prepare_zip_updates
from installer.love import install_love
from installer.shortcuts import desktop_shortcut, wants_shortcut, write_launcher

ROOT = Path(__file__).resolve().parents[1]


def prepare_python():
    env = ROOT / ".venv"
    python = env / ("Scripts/python.exe" if os.name == "nt" else "bin/python")
    probe = "import sys, pip; sys.exit(sys.version_info < (3, 10) or sys.prefix == sys.base_prefix)"
    if (
        not python.is_file()
        or subprocess.run([python, "-c", probe], check=False).returncode
    ):
        print("Preparing Python in .venv…", flush=True)
        subprocess.run([sys.executable, "-m", "venv", env], check=True)
    requirements = ROOT / "requirements.txt"
    pillow = requirements.read_text(encoding="utf-8").strip().removeprefix("Pillow==")
    probe = "import PIL, sys; from PIL import Image; sys.exit(PIL.__version__ != sys.argv[1])"
    if subprocess.run(
        [python, "-c", probe, pillow], check=False, stderr=subprocess.DEVNULL
    ).returncode:
        subprocess.run(
            [
                python,
                "-m",
                "pip",
                "install",
                "--disable-pip-version-check",
                "--only-binary=:all:",
                "-r",
                requirements,
            ],
            check=True,
        )
    return python


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--identity",
        default="kanto-rush",
        help="Install and launch this separate save profile",
    )
    parser.add_argument(
        "--engine-source", type=Path, help="Local Git repository with the pinned engine"
    )
    parser.add_argument(
        "--force", action="store_true", help="Rebuild an already verified installation"
    )
    parser.add_argument(
        "--desktop-shortcut", action=argparse.BooleanOptionalAction,
        help="Create a desktop shortcut or skip it (default: ask during interactive setup)",
    )
    args = parser.parse_args()
    if not re.fullmatch(r"kanto-rush(?:-[a-z0-9-]+)?", args.identity):
        parser.error(
            "Use kanto-rush or kanto-rush- followed by a lowercase profile name."
        )
    try:
        fr, pmd = play.rom_paths()
        print(f"Recognized both ROMs: {fr.name} and {pmd.name}", flush=True)
        with play.locked(ROOT / "build"):
            python = prepare_python()
            love = install_love()
            command = [
                python,
                ROOT / "play.py",
                "--love",
                love,
                "--identity",
                args.identity,
                "setup",
                "--firered",
                fr,
                "--rescue-team",
                pmd,
            ]
            if args.engine_source:
                command.extend(["--engine-source", args.engine_source.resolve()])
            if args.force:
                command.append("--force")
            subprocess.run(command, check=True)
            profile = play.profile_root() / args.identity
            launcher = write_launcher(ROOT, profile)
            prepare_zip_updates(offline=args.engine_source is not None)
        print(f"To play, open {launcher.name} in {launcher.parent}.", flush=True)
        if launcher.suffix != ".cmd" and wants_shortcut(args.desktop_shortcut, launcher.stem):
            try:
                shortcut = desktop_shortcut(launcher, profile)
                print(f"Desktop shortcut ready: {shortcut}", flush=True)
            except (OSError, ValueError, subprocess.SubprocessError) as error:
                print(f"Couldn't create the desktop shortcut. {error} You can still play from the game folder.",
                      file=sys.stderr)
    except subprocess.CalledProcessError as error:
        parser.exit(
            1,
            f"Setup stopped (exit {error.returncode}). See the message above, then rerun Setup.\n",
        )
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        parser.exit(1, f"{error}\n")


if __name__ == "__main__":
    main()
