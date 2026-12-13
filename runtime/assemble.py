"""Finish the story mod in a private staging area containing the two fresh imports."""

import json
from pathlib import Path
import shutil
import sys

from PIL import Image

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "combat"))
from arena_sizes import measure_idle, size_catalog
from audio_profiles import generate
from compare import read_table
from lab_assets import build_catalog, build_portraits
from installer.receipt import KERNEL_MODULES


def flight_shadow(mod):
    # Two native Pidgey wing poses per facing. Map the body palette to the mod's four shadows.
    colors = {
        65: (0, 0, 0),
        **dict.fromkeys((72, 75), (23, 23, 48)),
        **dict.fromkeys((67, 73, 76, 77), (43, 43, 91)),
        **dict.fromkeys((66, 68, 74, 79), (58, 58, 123)),
    }
    sheet = Image.new("RGBA", (256, 64))
    with Image.open(mod / "assets/body/016.png") as bird:
        for direction in range(8):
            for wing in range(2):
                pose = 26 + direction * 4 + wing
                x, y = pose % 8 * 42 + 5, pose // 8 * 39 + 2
                frame = bird.crop((x, y, x + 32, y + 32))
                frame.putpalette(bytes(v for i in range(256) for v in colors.get(i, (0, 0, 0))))
                frame.info["transparency"] = 0
                sheet.paste(frame.convert("RGBA"), (direction * 32, wing * 32))
    sheet.save(mod / "assets/pidgey-shadow-flight.png")


def build_kernel(mod):
    modules = {"data.species_scales": (mod / "field-species-scales.lua").read_text(encoding="utf-8")}
    for name in KERNEL_MODULES:
        modules[name] = (HERE / "kernel" / (name + ".lua")).read_text(encoding="utf-8")
    lines = ["local modules = {}", "local function require(id) return assert(modules[id], id) end"]
    for name, source in modules.items():
        lines.extend([f'modules["{name}"] = (function()', source, "end)()"])
    (mod / "kernel.lua").write_text("\n".join(lines) + "\nreturn modules\n", encoding="utf-8")


def build_scales(mod):
    sizes = []
    for part in read_table(mod / "library.lua")["parts"]:
        if part.startswith("field-bodies-"):
            for body in read_table(mod / part)["bodies"].values():
                if body["species_id"] <= 151:
                    sizes.append(measure_idle(body, mod))
    assert len(sizes) == 151
    scales = size_catalog(sorted(sizes, key=lambda row: row["dex"]))["species"]
    scale_lua = (
        "return {\n"
        + "".join(
            f" [{row['dex']}] = {{size = {row['scale']}, reach = {row['range_scale']}}},\n" for row in scales
        )
        + "}\n"
    )
    (mod / "field-species-scales.lua").write_text(scale_lua, encoding="utf-8")


def build_audio(profile, mod):
    recipes = {}
    for part in read_table(mod / "library.lua")["parts"]:
        if part.startswith("field-moves-"):
            for key, row in read_table(mod / part)["moves"].items():
                move = key.split(":")[1]
                if move not in recipes or key < recipes[move]["id"]:
                    recipes[move] = {k: row[k] for k in ("id", "move_type", "adaptation")}
    assert recipes
    generate(
        json.loads((profile / "kanto-audio-input.json").read_text(encoding="utf-8")),
        recipes,
        mod / "combat_audio_profiles.lua",
    )


def build_backdrop(mod):
    backdrop = json.loads((HERE / "backdrop.json").read_text(encoding="utf-8"))
    tiles = backdrop.pop("tiles")
    backdrop["rows"] = ["".join(f"{tiles[cell]:04x}" for cell in row) for row in backdrop["rows"]]
    assert len(backdrop["rows"]) == backdrop["height"] and all(
        len(row) == backdrop["width"] * 4 for row in backdrop["rows"]
    )
    (mod / "kanto-backdrop.json").write_text(json.dumps(backdrop, separators=(",", ":")), encoding="utf-8")


def shiny_stars(profile, mod):
    shutil.copyfile(
        profile / "firered/data/generated/gba/pokemon/battle_anims/tags/GOLD_STARS.png",
        mod / "assets/shiny-stars.png",
    )


def assemble(profile, mod, rescue_rom):
    from menu_art import build_menu_art

    shutil.copytree(HERE / "mod", mod, dirs_exist_ok=True)
    build_scales(mod)
    build_kernel(mod)
    build_catalog(mod, rescue_rom.read_bytes())
    build_portraits(mod)
    build_menu_art(profile, mod)
    build_audio(profile, mod)
    build_backdrop(mod)
    shiny_stars(profile, mod)
    flight_shadow(mod)
