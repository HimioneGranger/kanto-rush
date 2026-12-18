"""Stage a source-only LÖVE example without an installation or game data."""

from pathlib import Path
from shutil import copyfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
OUT = ROOT / "build" / "standalone"


def export():
    kernel = ("sim", "combat_shapes", "behaviors", "poses")
    example = ("battle.lua", "demo.lua", "main.lua")
    expected = {*example, "LICENSE.MD", "data/species_scales.lua"}
    expected.update(f"{name}.lua" for name in kernel)
    for path in OUT.rglob("*"):
        if path.is_dir() and path == OUT / "data" and not path.is_symlink():
            continue
        if path.is_symlink() or path.relative_to(OUT).as_posix() not in expected:
            raise SystemExit(f"Unexpected file in example output: {path}")
    (OUT / "data").mkdir(parents=True, exist_ok=True)
    for name in kernel:
        copyfile(ROOT / "runtime" / "kernel" / f"{name}.lua", OUT / f"{name}.lua")
    for name in example:
        copyfile(HERE / name, OUT / name)
    # The practice pieces use the default radii and reach.
    (OUT / "data" / "species_scales.lua").write_text("return {}\n", encoding="utf-8")
    copyfile(ROOT / "LICENSE.MD", OUT / "LICENSE.MD")


if __name__ == "__main__":
    export()
    print(f'Run love "{OUT}"')
