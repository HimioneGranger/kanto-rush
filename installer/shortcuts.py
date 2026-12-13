"""Create the host's Play launcher and, on request, a link on the user's desktop."""

import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

from installer.receipt import MOD, digest_file


def launcher_name(identity):
    return "Play-Kanto-Rush" + identity.removeprefix("kanto-rush")


def write_script(path, identity):
    if path.suffix == ".cmd":
        # The Windows and Linux command files live in build/launchers/.
        script = (
            '@echo off\r\nsetlocal\r\npushd "%~dp0..\\.." || exit /b 1\r\n'
            f'".venv\\Scripts\\python.exe" -m installer.launch {identity}\r\n'
            'set "result=%errorlevel%"\r\npopd\r\nif not "%result%"=="0" pause\r\nexit /b %result%\r\n'
        )
    else:
        # Finder may open the desktop link using its own path as $0.
        parent = "/../.." if path.suffix == ".sh" else ""
        script = (
            '#!/bin/sh\nlauncher="$0"\n'
            'if [ -L "$launcher" ]; then launcher=$(readlink "$launcher") || exit 1; fi\n'
            f'cd "$(dirname "$launcher"){parent}" || exit 1\n'
            f'exec .venv/bin/python -m installer.launch {identity}\n'
        )
    path.write_bytes(script.encode("ascii"))
    path.chmod(0o755)


def mac_icon(launcher, icon):
    # Use AppKit directly so Terminal doesn't need permission to control Finder.
    script = """
    ObjC.import('AppKit')
    function run(argv) {
        const icon = $.NSImage.alloc.initWithContentsOfFile(argv[0])
        if (!icon || !$.NSWorkspace.sharedWorkspace.setIconForFileOptions(icon, argv[1], 0))
            throw Error('Could not set the Play icon')
    }
    """
    subprocess.run(["/usr/bin/osascript", "-l", "JavaScript", "-e", script,
                    str(icon), str(launcher)], check=True)


def windows_link(link, script, icon, root):
    # Pass paths as data, including quotes, spaces and PowerShell metacharacters.
    command = """
    $ErrorActionPreference = 'Stop'
    $shell = New-Object -ComObject WScript.Shell
    $link = $shell.CreateShortcut($env:KR_LINK)
    $link.TargetPath = $env:KR_COMMAND
    $link.WorkingDirectory = $env:KR_ROOT
    $link.IconLocation = $env:KR_ICON + ',0'
    $link.Description = 'Play Kanto Rush'
    $link.Save()
    """
    env = {**os.environ, "KR_LINK": str(link), "KR_COMMAND": str(script),
           "KR_ROOT": str(root), "KR_ICON": str(icon)}
    subprocess.run(["powershell.exe", "-NoProfile", "-NonInteractive", "-Command", command],
                   check=True, env=env)
    if not link.is_file():
        raise OSError("Windows did not save the shortcut.")


def linux_link(link, script, icon, root):
    def value(path):
        return str(path).replace("\\", "\\\\").replace("\n", "\\n").replace("\r", "\\r").replace("\t", "\\t")

    # Exec has its own quoting and field codes inside the desktop entry format.
    command = "".join("\\" + c if c in '\\"$`' else c for c in str(script)).replace("%", "%%")
    link.write_text(
        f"[Desktop Entry]\nType=Application\nName={link.stem}\n"
        f'Exec=/bin/sh "{value(command)}"\nPath={value(root)}\n'
        f"Icon={value(icon)}\nTerminal=true\nCategories=Game;\n",
        encoding="utf-8",
    )
    link.chmod(0o755)


def write_launcher(root, profile):
    name = launcher_name(profile.name)
    assets = profile / MOD / "assets"
    with tempfile.TemporaryDirectory(dir=root) as temp:
        stage = Path(temp)
        if sys.platform == "darwin":
            launcher = stage / (name + ".command")
            write_script(launcher, profile.name)
            try:
                mac_icon(launcher, assets / "launcher.png")
            except (OSError, subprocess.SubprocessError) as error:
                print(f"Could not set the custom icon. Play still works. {error}")
        else:
            windows = sys.platform == "win32"
            commands = root / "build/launchers"
            commands.mkdir(parents=True, exist_ok=True)
            script = commands / (name + (".cmd" if windows else ".sh"))
            staged = stage / script.name
            write_script(staged, profile.name)
            # Play may be running this very batch file during an automatic update.
            if not (windows and script.is_file() and script.read_bytes() == staged.read_bytes()):
                staged.replace(script)
            launcher = stage / (name + (".lnk" if windows else ".desktop"))
            if windows:
                try:
                    windows_link(launcher, script, assets / "launcher.ico", root)
                except (OSError, subprocess.SubprocessError) as error:
                    print(f"Could not create a Windows link. Use the command file instead. {error}")
                    return script
            else:
                linux_link(launcher, script, assets / "launcher.png", root)
        return launcher.replace(root / launcher.name)


def desktop_directory():
    if sys.platform == "win32":
        # CSIDL_DESKTOPDIRECTORY follows localized and redirected desktops.
        import ctypes
        directory = ctypes.create_unicode_buffer(260)
        if ctypes.windll.shell32.SHGetFolderPathW(None, 0x10, None, 0, directory) != 0:
            raise OSError("Windows couldn't find your Desktop folder.")
        return Path(directory.value)
    if sys.platform != "darwin" and shutil.which("xdg-user-dir"):
        path = subprocess.check_output(["xdg-user-dir", "DESKTOP"], text=True).strip()
        if not Path(path).is_absolute() or Path(path) == Path.home():
            raise OSError("Your desktop folder is disabled.")
        return Path(path)
    return Path.home() / "Desktop"


def wants_shortcut(option, name):
    if option is not None:
        return option
    if not sys.stdin or not sys.stdin.isatty():
        return False
    try:
        answer = input(f"Create a desktop shortcut for {name}? "
                       "Type Y and press Enter, or press Enter to skip. [y/N] ")
    except (EOFError, OSError):
        return False
    return answer.strip().lower() in ("y", "yes")


def desktop_shortcut(launcher, profile):
    """Refresh a previous ZIP's shortcut only if it still matches the one we made."""

    def fingerprint(path):
        if path.is_symlink():
            return "symlink:" + os.readlink(path)
        if path.is_file():
            return "file:" + digest_file(path)
        return None

    desktop = desktop_directory()
    dest = desktop / launcher.name
    receipt = profile / "desktop-shortcut.txt"
    if dest == launcher:
        return dest
    with tempfile.TemporaryDirectory(dir=desktop) as temp:
        link = Path(temp) / launcher.name
        if launcher.suffix == ".command":
            link.symlink_to(launcher)
        else:
            shutil.copyfile(launcher, link)
            link.chmod(0o755)
        signature = fingerprint(link)
        if dest.is_symlink() or dest.exists():
            if not receipt.is_file() or fingerprint(dest) != receipt.read_text(encoding="utf-8"):
                raise FileExistsError(f"{dest} already exists. Move it aside and rerun Setup to create a new shortcut.")
        link.replace(dest)
        receipt.write_text(signature, encoding="utf-8")
    return dest
