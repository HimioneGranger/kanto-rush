import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

from installer import bootstrap, launch, shortcuts


class ProfileLauncherTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.base = Path(temp.name).resolve()
        self.root = self.base / "Kanto Rush & Friends"
        self.profile = self.base / "kanto-rush"
        self.desktop = self.base / "Desktop"
        for folder in (self.root, self.profile, self.desktop):
            folder.mkdir()
        self.desktop_directory = patch.object(shortcuts, "desktop_directory", return_value=self.desktop)
        self.desktop_directory.start()
        self.addCleanup(self.desktop_directory.stop)

    def test_installing_another_profile_preserves_existing_launchers(self):
        def powershell(*args, env, **kwargs):
            self.assertEqual(env["KR_ROOT"], str(root))
            self.assertTrue(env["KR_ICON"].endswith("launcher.ico"))
            Path(env["KR_LINK"]).write_text(env["KR_COMMAND"])

        for platform, extension in (("darwin", ".command"), ("linux", ".desktop"), ("win32", ".lnk")):
            if os.name == "nt" and platform != "win32":
                continue  # POSIX links and paths need a POSIX host.
            root = self.root / platform
            root.mkdir()
            with (
                self.subTest(platform=platform),
                patch.object(sys, "platform", platform),
                patch.object(shortcuts, "mac_icon") as icon,
                patch.object(subprocess, "run", side_effect=powershell),
            ):
                dev = shortcuts.write_launcher(root, self.base / "kanto-rush-dev")
                self.assertEqual(dev.name, "Play-Kanto-Rush-dev" + extension)
                self.assertEqual(list(root.glob("Play-*")), [dev])
                default = shortcuts.write_launcher(root, self.profile)
                self.assertEqual(default.name, "Play-Kanto-Rush" + extension)
                expected = {file: file.read_bytes() for file in (dev, default)}
                test = shortcuts.write_launcher(root, self.base / "kanto-rush-test")
                self.assertEqual(expected, {file: file.read_bytes() for file in expected})
                for file, profile in ((default, "kanto-rush"), (dev, "kanto-rush-dev"),
                                      (test, "kanto-rush-test")):
                    if platform == "darwin":
                        script = file
                        self.assertEqual(icon.call_args.args[1].name, "launcher.png")
                    elif platform == "win32":
                        script = Path(file.read_text())
                        self.assertEqual(script.suffix, ".cmd")
                        self.assertIn(b"\r\n", script.read_bytes())
                    else:
                        script = root / "build/launchers" / (file.stem + ".sh")
                        self.assertIn(f'Exec=/bin/sh "{script}"', file.read_text())
                        self.assertIn(f'Icon={self.base / profile / shortcuts.MOD}/assets/launcher.png',
                                      file.read_text())
                    self.assertIn("installer.launch " + profile + "\n", script.read_text())
                shortcut = shortcuts.desktop_shortcut(default, self.profile)
                self.assertEqual(shortcut.read_bytes(), default.read_bytes())
                self.assertEqual(shortcut.is_symlink(), platform == "darwin")
                self.assertEqual(shortcuts.desktop_shortcut(default, self.profile), shortcut)
                shortcut.unlink()

    @unittest.skipIf(os.name == "nt", "Requires a POSIX shell")
    def test_play_from_another_directory_uses_the_correct_checkout_and_identity(self):
        for platform in ("darwin", "linux"):
            with (
                self.subTest(platform=platform),
                patch.object(sys, "platform", platform),
                patch.object(shortcuts, "mac_icon"),
            ):
                root = self.root / '100% "$é"'
                python = root / ".venv/bin/python"
                python.parent.mkdir(parents=True, exist_ok=True)
                python.write_text('#!/bin/sh\npwd -P\necho "$@"\n')
                python.chmod(0o755)
                launcher = shortcuts.write_launcher(root, self.profile)
                shortcut = shortcuts.desktop_shortcut(launcher, self.profile)
                if platform == "linux":
                    self.assertIn(r'100%% \\"\\$é\\"', shortcut.read_text(encoding="utf-8"))
                    shortcut = root / "build/launchers/Play-Kanto-Rush.sh"
                output = subprocess.check_output([shortcut], cwd=self.desktop, text=True)
                self.assertEqual(output.splitlines(), [str(root), "-m installer.launch kanto-rush"])

    @unittest.skipIf(os.name == "nt", "Tests a macOS symbolic link")
    def test_reinstall_from_new_zip_retargets_only_an_owned_shortcut(self):
        with patch.object(sys, "platform", "darwin"), patch.object(shortcuts, "mac_icon"):
            old = shortcuts.write_launcher(self.root, self.profile)
            link = shortcuts.desktop_shortcut(old, self.profile)
            old.unlink()
            new = shortcuts.write_launcher(self.base, self.profile)
            self.assertEqual(shortcuts.desktop_shortcut(new, self.profile).resolve(), new)
            link.unlink()
            link.symlink_to(self.base / "someone-elses-file")
            with self.assertRaises(FileExistsError):
                shortcuts.desktop_shortcut(new, self.profile)
            self.assertEqual(link.readlink().name, "someone-elses-file")

    def test_preserve_existing_desktop_file(self):
        with patch.object(sys, "platform", "linux"):
            launcher = shortcuts.write_launcher(self.root, self.profile)
            target = self.desktop / launcher.name
            target.write_text("personal file")
            with self.assertRaises(FileExistsError):
                shortcuts.desktop_shortcut(launcher, self.profile)
            self.assertEqual(target.read_text(), "personal file")

    def test_unavailable_windows_links_leave_a_working_command(self):
        with (
            patch.object(sys, "platform", "win32"),
            patch.object(subprocess, "run", side_effect=OSError("No Windows Script Host")),
            patch("builtins.print"),
        ):
            command = shortcuts.write_launcher(self.root, self.profile)
            self.assertEqual(command, self.root / "build/launchers/Play-Kanto-Rush.cmd")
            self.assertIn("installer.launch kanto-rush\n", command.read_text())

    def test_linux_resolves_a_relocated_desktop_and_respects_disabled_desktops(self):
        self.desktop_directory.stop()
        with (
            patch.object(sys, "platform", "linux"),
            patch("shutil.which", return_value="/usr/bin/xdg-user-dir"),
            patch("subprocess.check_output") as xdg,
        ):
            xdg.return_value = str(self.base / "Écran principal") + "\n"
            self.assertEqual(shortcuts.desktop_directory(), self.base / "Écran principal")
            xdg.return_value = str(Path.home()) + "\n"
            with self.assertRaises(OSError):
                shortcuts.desktop_directory()

    def test_prompt_is_opt_in_and_skipped_for_unattended_runs(self):
        with patch("builtins.input") as ask, patch("sys.stdin.isatty", return_value=False) as tty:
            self.assertFalse(shortcuts.wants_shortcut(None, "Play"))
            self.assertTrue(shortcuts.wants_shortcut(True, "Play"))
            tty.return_value = True
            self.assertFalse(shortcuts.wants_shortcut(False, "Play"))
            ask.assert_not_called()
            ask.side_effect = ["Y", " yes ", "", "no", EOFError()]
            self.assertEqual([shortcuts.wants_shortcut(None, "Play") for _ in range(5)],
                             [True, True, False, False, False])

    def test_auto_update_suppresses_desktop_prompt(self):
        with patch.object(subprocess, "run") as run:
            launch.setup("kanto-rush")
            self.assertIn("--no-desktop-shortcut", run.call_args.args[0])

    def test_missing_desktop_does_not_fail_setup(self):
        with (
            patch.object(sys, "argv", ["Setup", "--desktop-shortcut"]),
            patch.object(sys, "platform", "linux"),
            patch.object(bootstrap, "ROOT", self.root),
            patch.object(bootstrap.play, "rom_paths", return_value=(Path("a"), Path("b"))),
            patch.object(bootstrap.play, "profile_root", return_value=self.base),
            patch.object(bootstrap, "prepare_python"),
            patch.object(bootstrap, "install_love"),
            patch.object(bootstrap, "prepare_zip_updates"),
            patch.object(subprocess, "run"),
            patch("builtins.print") as output,
        ):
            self.desktop.rmdir()
            bootstrap.main()
            self.assertTrue((self.root / "Play-Kanto-Rush.desktop").is_file())
            self.assertIn("still play", output.call_args.args[0])
