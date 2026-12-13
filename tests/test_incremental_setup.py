import json
import os
import shutil
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

import play
from installer import receipt, transaction


class IncrementalSetupTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.profile = self.root / "profile"
        self.stage = self.root / "stage"
        self.stage.mkdir()
        self.script = receipt.MOD + "/trainer.lua"
        for name in {*receipt.REQUIRED, self.script}:
            path = self.profile / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(b"original")
        self.data = {"format": 2, "build": "build", "gameplay": {self.script: "before"},
                     "files": receipt.inventory(self.profile)}
        receipt.write_receipt(self.profile, self.data)

    def test_only_metadata_misses_read_file_contents(self):
        with patch.object(receipt, "digest_file", wraps=receipt.digest_file) as digest:
            checked, refreshed = receipt.checked_receipt(self.profile, "build")
            self.assertEqual(checked, self.data)
            self.assertFalse(refreshed)
            digest.assert_not_called()
            file = self.profile / self.script
            stamp = file.stat().st_mtime_ns + 2_000_000_000
            os.utime(file, ns=(stamp, stamp))
            checked, refreshed = receipt.checked_receipt(self.profile, "build")
            self.assertTrue(refreshed)
            digest.assert_called_once_with(file)
            receipt.write_receipt(self.profile, checked)
            digest.reset_mock()
            self.assertFalse(receipt.checked_receipt(self.profile, "build")[1])
            digest.assert_not_called()
            file.write_bytes(b"tampered")
            self.assertEqual(receipt.checked_receipt(self.profile, "build"), (None, False))

    def test_old_malformed_missing_and_different_builds_require_full_setup(self):
        self.assertEqual(receipt.checked_receipt(self.profile, "different"), (None, False))
        (self.profile / self.script).unlink()
        self.assertEqual(receipt.checked_receipt(self.profile, "build"), (None, False))
        for old in ('{"verified_source":"old","files":{}}', '{', '[]'):
            (self.profile / receipt.RECEIPT).write_text(old)
            self.assertEqual(receipt.checked_receipt(self.profile, "build"), (None, False))

    def test_gameplay_and_generation_inputs_invalidate_separately(self):
        runtime = self.root / "runtime"
        rule = self.root / "combat/rules/test.json"
        mod = runtime / "mod/field_dialogue.lua"
        # Use the real generator dependency graph, with isolated source edits.
        for folder in ("combat", "installer", "runtime"):
            shutil.copytree(play.ROOT / folder, self.root / folder, ignore=shutil.ignore_patterns("__pycache__"))
        shutil.copyfile(play.ROOT / "requirements.txt", self.root / "requirements.txt")
        driver = runtime / "verify.lua"
        for file in (mod, rule, driver):
            file.parent.mkdir(exist_ok=True, parents=True)
            file.touch()

        def inputs():
            return receipt.input_stamps(self.root, receipt.direct_sources(runtime))

        build, original = inputs()
        driver.write_text("-- exercise a new Combat Lab option")
        self.assertEqual(inputs(), (build, original))
        mod.write_text("return 2")
        (runtime / "kernel/sim.lua").write_text("return 3")
        (runtime / "kanto_new_game.lua").write_text("return 4")
        added = mod.with_name("new.lua")
        added.touch()
        mod.unlink()
        new_build, changed = inputs()
        self.assertEqual(new_build, build)
        self.assertEqual({name for name in changed.keys() | original.keys()
                          if changed.get(name) != original.get(name)},
                         {receipt.MOD + "/field_dialogue.lua", receipt.MOD + "/new.lua",
                          receipt.ENGINE + "/kanto_new_game.lua", receipt.KERNEL})
        rule.write_text("{}")
        def invalidated():
            current, _ = inputs()
            return {group for group in build if build[group] != current[group]}
        self.assertEqual(invalidated(), {"combat"})
        rule.write_text("")
        for path, groups in (
            (runtime / "menu_art.py", {"menu"}),
            (runtime / "backdrop.json", {"backdrop"}),
            (runtime / "audio_profiles.py", {"audio"}),
            (runtime / "kanto_import_firered.lua", {"firered"}),
            (runtime / "kanto_import_rescue.lua", {"rescue"}),
            (self.root / "combat/shiny.py", {"shiny"}),
            (runtime / "engine/story-start.patch", {"engine"}),
        ):
            with self.subTest(path=path):
                original = path.read_bytes()
                path.write_bytes(original + b"\n")
                self.assertEqual(invalidated(), groups)
                path.write_bytes(original)

        order = self.root / "combat/rules/story-loadouts.json"
        overrides = json.loads(order.read_text())
        overrides["1"].reverse()
        order.write_text(json.dumps(overrides))
        self.assertEqual(invalidated(), {"loadouts"})
        del overrides["1"]
        order.write_text(json.dumps(overrides))
        self.assertEqual(invalidated(), {"loadouts", "combat"})

    def test_legacy_lab_receipts_reuse_only_matching_intact_assets(self):
        equivalent = receipt.recorded_build(receipt.LEGACY_LAB_BUILDS[0])
        for legacy in receipt.LEGACY_LAB_BUILDS:
            receipt.write_receipt(self.profile, {**self.data, "build": legacy})
            updated, refreshed = receipt.checked_receipt(self.profile, equivalent)
            self.assertTrue(refreshed)
            self.assertEqual(updated, {**self.data, "build": equivalent})
            self.assertEqual(receipt.checked_receipt(self.profile, "changed assets"), (None, False))
        for legacy in receipt.LEGACY_INTRO_BUILDS:
            earlier = receipt.recorded_build(legacy)
            self.assertEqual({k for k in earlier if earlier[k] != equivalent[k]}, {"engine"})
        (self.profile / receipt.MOD / "library.lua").unlink()
        self.assertEqual(receipt.checked_receipt(self.profile, equivalent), (None, False))

    def test_staged_check_failure_preserves_installation_and_save(self):
        source = self.root / "new.lua"
        source.write_text("return 1")
        save = self.profile / "saves/firered/slot1.lua"
        save.parent.mkdir(parents=True)
        save.write_text("player")
        with patch.object(play, "run_checks", side_effect=ValueError("bad smoke")):
            with self.assertRaisesRegex(ValueError, "bad smoke"):
                play.gameplay_update(self.profile, "love", self.data, {self.script: source},
                                     {self.script: receipt.digest_file(source)}, [self.script])
        self.assertEqual((self.profile / self.script).read_bytes(), b"original")
        self.assertEqual(json.loads((self.profile / receipt.RECEIPT).read_text()), self.data)
        self.assertEqual(save.read_text(), "player")

    def test_profile_change_selects_full_story_verification(self):
        name = receipt.ENGINE + "/kanto_profiles.lua"
        source = self.root / "kanto_profiles.lua"
        source.write_text("return {}")
        with (patch.object(play.sys, "platform", "linux"),
              patch.object(play, "run_checks", side_effect=ValueError("stop before publish")) as check):
            with self.assertRaisesRegex(ValueError, "stop before publish"):
                play.gameplay_update(self.profile, "love", self.data, {name: source},
                                     {name: receipt.digest_file(source)}, [name])
        engine, scratch, _, checks = check.call_args.args
        self.assertEqual(engine, scratch / receipt.ENGINE)
        self.assertEqual(checks, play.story_checks())
        self.assertFalse((self.profile / name).exists())

    def test_process_death_recovers_replaces_additions_deletions_and_receipt(self):
        new = receipt.MOD + "/new.lua"
        removed = receipt.MOD + "/retired.lua"
        (self.profile / removed).write_text("retired")
        for name in (self.script, new, receipt.RECEIPT):
            file = self.stage / name
            file.parent.mkdir(exist_ok=True, parents=True)
            file.write_text("replacement")
        code = """
import os, sys
from pathlib import Path
from installer import transaction
stage, profile = map(Path, sys.argv[1:3])
rename = Path.rename
def interrupt(path, dest):
    rename(path, dest)
    if path == stage / transaction.RECEIPT:
        os._exit(37)
Path.rename = interrupt
transaction.publish(stage, profile, sys.argv[3:])
"""
        result = subprocess.run([sys.executable, "-c", code, self.stage, self.profile,
                                 self.script, new, removed, receipt.RECEIPT], cwd=play.ROOT)
        self.assertEqual(result.returncode, 37)
        transaction.recover(self.profile)
        transaction.recover(self.profile)
        self.assertEqual((self.profile / self.script).read_bytes(), b"original")
        self.assertEqual((self.profile / removed).read_text(), "retired")
        self.assertFalse((self.profile / new).exists())
        self.assertEqual(json.loads((self.profile / receipt.RECEIPT).read_text()), self.data)
