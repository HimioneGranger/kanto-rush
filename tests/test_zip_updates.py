"""Turn real exported ZIPs into updateable checkouts without contacting GitHub."""

from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
from zipfile import ZipFile

from installer import bootstrap, launch


class ZipUpdateTest(unittest.TestCase):
    def git(self, *args):
        return subprocess.check_output(["git", *args], cwd=self.publisher, text=True).strip()

    def publish(self, text):
        (self.publisher / "game.txt").write_text(text, encoding="utf-8")
        self.git("add", ".")
        self.git("update-index", "--chmod=+x", "Setup-Linux.sh")
        self.git("commit", "-qm", text)
        return self.git("rev-parse", "HEAD")

    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        folder = Path(temp.name).resolve()
        self.publisher = folder / "publisher"
        self.publisher.mkdir()
        self.git("init", "-qb", "main")
        self.git("config", "user.email", "test@example.com")
        self.git("config", "user.name", "Test")
        self.git("config", "core.autocrlf", "false")
        for name in (".gitattributes", ".gitignore"):
            (self.publisher / name).write_bytes((launch.ROOT / name).read_bytes())
        (self.publisher / "Setup-Windows.cmd").write_bytes(b"@echo off\r\n")
        (self.publisher / "Setup-Linux.sh").write_bytes(b"#!/bin/bash\n")
        (self.publisher / "old.txt").write_text("retired")
        self.base = self.publish("old")
        archive = folder / "main.zip"
        self.git("archive", "--format=zip", "-o", str(archive), "main")
        self.player = folder / "Kanto Rush (download)"
        with ZipFile(archive) as bundle:
            bundle.extractall(self.player)
        self.personal = ["ROMs/player.gba", ".venv/python", "build/cache", "Play-Kanto-Rush.command",
                         "Play-Kanto-Rush.lnk", "Play-Kanto-Rush.desktop", ".DS_Store", "desktop.ini", "Thumbs.db"]
        for name in self.personal:
            path = self.player / name
            path.parent.mkdir(exist_ok=True)
            path.write_text("keep")
        self.pending = self.player / "build" / launch.ZIP_PENDING
        self.metadata = self.player / ".git"

        # Keep clone and fetch local. Present the public URL to the existing updater.
        original = launch.git

        def git(*args, **kwargs):
            if args == ("remote", "get-url", "origin"):
                return "https://github.com/imp-tea/kanto-rush.git"
            return original(*args, **kwargs)

        for ctx in (patch.object(launch, "ROOT", self.player),
                    patch.object(launch, "PUBLISHED_REPO", str(self.publisher)),
                    patch.object(launch, "git", side_effect=git)):
            ctx.start()
            self.addCleanup(ctx.stop)

    def test_older_zip_advances_on_first_play_without_replacing_personal_files(self):
        (self.publisher / "old.txt").unlink()
        (self.publisher / "new.txt").write_text("new")
        tip = self.publish("updated")
        launch.prepare_zip_updates()
        self.assertFalse(self.pending.exists())
        self.assertEqual(launch.checkout(), ("main", "origin", "imp-tea/kanto-rush", self.base))
        self.assertEqual(launch.git("rev-parse", "@{u}"), tip)
        self.assertEqual((self.player / "game.txt").read_text(), "old")
        for name in self.personal:
            self.assertEqual(launch.git("ls-files", "--", name), "")

        with (
            patch.object(launch, "github", side_effect=[{"commit": {"sha": tip}}, {"status": "ahead"}]),
            patch.object(launch, "setup") as setup,
            patch.object(launch, "confirm", side_effect=AssertionError("Unexpected prompt")),
        ):
            launch.check_update("kanto-rush")
            setup.assert_called_once_with("kanto-rush")
        self.assertEqual(launch.git("rev-parse", "HEAD"), tip)
        self.assertEqual((self.player / "game.txt").read_text(), "updated")
        self.assertFalse((self.player / "old.txt").exists())
        self.assertEqual((self.player / "new.txt").read_text(), "new")
        for name in self.personal:
            self.assertEqual((self.player / name).read_text(), "keep")

    def test_setup_enrolls_current_zip_and_leaves_existing_git_metadata_alone(self):
        run = subprocess.run

        def skip_game_build(args, **kwargs):
            if args[0] == "git":
                return run(args, **kwargs)
            self.assertEqual(args[1], self.player / "play.py")

        with (
            patch.object(sys, "argv", ["Setup", "--no-desktop-shortcut"]),
            patch.object(bootstrap, "ROOT", self.player),
            patch.object(bootstrap.play, "rom_paths", return_value=(Path("a"), Path("b"))),
            patch.object(bootstrap, "prepare_python", return_value=sys.executable),
            patch.object(bootstrap, "install_love", return_value="love"),
            patch.object(bootstrap, "write_launcher", return_value=self.player / self.personal[3]),
            patch.object(subprocess, "run", side_effect=skip_game_build),
        ):
            bootstrap.main()
        self.assertEqual(launch.checkout()[-1], self.base)
        with patch.object(launch, "attach_zip") as attach:
            launch.prepare_zip_updates()
            attach.assert_not_called()

    def test_existing_worktree_link_is_never_replaced(self):
        self.metadata.write_text("gitdir: elsewhere")
        launch.prepare_zip_updates()
        launch.git.assert_not_called()
        self.assertEqual(self.metadata.read_text(), "gitdir: elsewhere")

    def test_changed_source_and_untracked_files_are_not_adopted_or_overwritten(self):
        for name in ("game.txt", "local.lua"):
            with self.subTest(name=name):
                path = self.player / name
                path.write_text("personal edit")
                launch.prepare_zip_updates()
                self.assertFalse(self.metadata.exists())
                self.assertFalse(self.pending.exists())
                self.assertEqual(path.read_text(), "personal edit")
                self.assertFalse(list(self.player.glob("build/zip-*")))
                (self.player / "game.txt").write_text("old")

    def test_offline_setup_and_failed_retry_still_allow_play_then_recover(self):
        launch.prepare_zip_updates(offline=True)
        launch.git.assert_not_called()
        self.assertTrue(self.pending.exists())
        with (
            patch.object(launch, "git", side_effect=subprocess.TimeoutExpired("git", 10)),
            patch.object(sys, "argv", ["Play", "kanto-rush"]),
            patch.object(subprocess, "call", return_value=0) as play,
        ):
            self.assertEqual(launch.main(), 0)
            self.assertEqual(play.call_args.args[0][-3:], ["--identity", "kanto-rush", "play"])
        self.assertTrue(self.pending.exists())
        self.assertFalse(self.metadata.exists())
        with (
            patch.object(launch, "github", return_value={"commit": {"sha": self.base}}),
            patch.object(launch, "needs_setup", return_value=False),
            patch.object(launch, "setup") as setup,
        ):
            launch.check_update("kanto-rush")
            setup.assert_not_called()
        self.assertFalse(self.pending.exists())
        self.assertEqual(launch.checkout()[-1], self.base)
