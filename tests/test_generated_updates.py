import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

import play
from installer import assets, receipt
from installer.generators import import_dependencies, mod_source, output_group


class GeneratedUpdateTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.stage = self.root / "stage"
        self.mod = self.stage / receipt.MOD
        self.mod.mkdir(parents=True)
        ctx = patch.object(sys, "path", [str(play.RUNTIME), str(play.ROOT / "combat"), *sys.path])
        ctx.start()
        self.addCleanup(ctx.stop)

    def test_menu_art_follows_title_import_and_has_its_own_output(self):
        from PIL import Image
        name = receipt.MOD + "/assets/menu.png"
        generated = {name, receipt.MOD + "/assets/launcher.png", receipt.MOD + "/assets/launcher.ico"}
        for path in generated:
            self.assertFalse(mod_source(path.removeprefix(receipt.MOD + "/")))
            self.assertEqual(output_group(path), "menu")
        logo = "firered/data/generated/gba/intro/title_logo.png"

        def fake_import(*args):
            path = self.stage / logo
            path.parent.mkdir(parents=True)
            # The version badge below the wordmark must never reach the atlas.
            image = Image.new("RGBA", (240, 160), "red")
            image.paste("lime", (0, 0, 240, 59))
            image.save(path)

        def generate(group):
            changes = set()
            assets.generate(self.stage, {"gameplay": {}, "files": receipt.inventory(self.stage)},
                            {group}, changes, damaged=set(), root=self.root, roms=(None, None),
                            engine=None, executable=None, engine_source=None, run_love=None)
            return changes

        with patch.object(assets, "native_import", side_effect=fake_import):
            self.assertEqual(generate("firered"), {logo, *generated})
        with Image.open(self.stage / name) as atlas:
            self.assertEqual(atlas.size, (480, 416))
            logo_pixels = atlas.crop((0, 160, 240, 224))
            self.assertEqual(logo_pixels.getpixel((120, 32)), (0, 255, 0, 255))
            self.assertEqual(logo_pixels.getchannel("R").getextrema(), (0, 0))
        self.assertEqual(generate("menu"), set())
        with Image.open(self.mod / "assets/launcher.png") as image:
            self.assertEqual(image.size, (512, 512))
            self.assertEqual(image.getchannel("A").getextrema(), (0, 255))
        with Image.open(self.mod / "assets/launcher.ico") as image:
            self.assertTrue({(16, 16), (32, 32), (256, 256)} <= image.ico.sizes())
        (self.mod / "assets/launcher.png").unlink()
        self.assertEqual(generate("menu"), {receipt.MOD + "/assets/launcher.png"})

    def test_compiler_changes_publish_only_new_changed_and_retired_outputs(self):
        names = ["library.lua", "field-effects-pack-0.lua", "field-effects-pack-1.lua",
                 "field-effects-pack-2.lua", "field-effects-pack-3.lua"]
        index, same, edit, retired, added = names
        for name in names[:-1]:
            (self.mod / name).write_text('return {["parts"]={}}' if name == index else "before")
        files = receipt.inventory(self.stage)

        def compiler(root, output, fr, pmd, *, shinies):
            self.assertFalse(shinies)
            output.mkdir()
            for name in (index, same):
                (output / name).write_bytes((self.mod / name).read_bytes())
            for name in (edit, added):
                (output / name).write_text("after")

        changes = set()
        before = (self.mod / same).stat().st_mtime_ns
        with patch.object(assets, "combat_pack", side_effect=compiler):
            assets.generate(self.stage, {"gameplay": {}, "files": files}, {"combat"}, changes,
                            damaged=set(), root=self.root, roms=(None, None), engine=None,
                            executable=None, engine_source=None, run_love=None)
        self.assertEqual(changes, {receipt.MOD + "/" + name for name in (edit, retired, added)})
        self.assertFalse((self.mod / retired).exists())
        self.assertEqual((self.mod / same).stat().st_mtime_ns, before)

    def test_loadout_update_preserves_the_rest_of_the_library(self):
        from loadouts import update_loadouts
        chunk = "field-fieldMoves-pack-0.lua"
        (self.mod / chunk).write_text('return {["fieldMoves"]={["1"]={{["key"]="001:MOVE_A"},{["key"]="001:MOVE_B"}}}}')
        text = 'return {["parts"]={"' + chunk + '"},["defaultFieldMoves"]={["1"]={"001:MOVE_A"}},["unused"]=nil}'
        (self.mod / "library.lua").write_text(text)
        order = self.root / "loadouts.json"
        order.write_text(json.dumps({"1": ["B", "UNAVAILABLE", "A"]}))
        update_loadouts(self.mod, order)
        self.assertEqual((self.mod / "library.lua").read_text(),
                         text.replace('{"001:MOVE_A"}', '{"001:MOVE_B","001:MOVE_A"}'))

    def test_engine_output_routes_native_extractors_independently(self):
        def affected(*names):
            return import_dependencies(receipt.ENGINE + "/" + name for name in names)
        self.assertEqual(affected("src/ui/game3/boot.lua"), set())
        self.assertEqual(affected("src/import/gba/pokemon_extract.lua"), {"firered"})
        self.assertEqual(affected("src/import/pmd/PmdImport.lua"), {"rescue"})
        self.assertEqual(affected("src/core/SaveData.lua"), {"firered", "rescue"})

    def test_cached_decode_reuses_bytes_and_recovers_from_a_truncated_archive(self):
        from native_cache import decode
        calls = []
        def build(folder):
            calls.append(True)
            (folder / "assets/body/001.png").write_bytes(b"sprite")
            return {"id": 1}

        archive = self.root / "cache/decoded.zip"
        (self.mod / "assets/body").mkdir(parents=True)
        for corrupt in (False, False, True):
            if corrupt:
                archive.write_bytes(b"truncated")
            self.assertEqual(decode(archive, self.mod, build), {"id": 1})
            self.assertEqual((self.mod / "assets/body/001.png").read_bytes(), b"sprite")
            (self.mod / "assets/body/001.png").unlink()
        self.assertEqual(len(calls), 2)
