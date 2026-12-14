#!/bin/bash
set -eu
cd "$(dirname "$0")"

shopt -s nullglob nocaseglob dotglob
roms=(ROMs/*.gba)
if [ "${#roms[@]}" -eq 0 ]; then
    echo "Copy your unzipped FireRed and Red Rescue Team .gba files into $PWD/ROMs, then run Setup again." >&2
    exit 1
fi

export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
has_git() {
    command -v git >/dev/null && { [ "$(command -v git)" != /usr/bin/git ] || xcode-select -p >/dev/null 2>&1; } && git --version >/dev/null
}
if ! has_git; then
    echo "Requesting Apple's Command Line Tools for Git."
    xcode-select --install || true
    if [ -t 0 ]; then
        read -r -p "After Apple's installation finishes, press Return here. "
    fi
    has_git || { echo "Finish the Command Line Tools installation and rerun Setup." >&2; exit 1; }
fi

has_python() {
    "$1" -c 'import sys, venv, ensurepip; sys.exit(sys.version_info < (3, 11))' >/dev/null 2>&1
}
for python in python3 /Library/Frameworks/Python.framework/Versions/Current/bin/python3; do
    if has_python "$python"; then
        exec "$python" -m installer.bootstrap "$@"
    fi
done

if command -v brew >/dev/null; then
    brew install python@3.14
    python="$(brew --prefix python@3.14)/bin/python3.14"
else
    echo "Downloading the Python 3.14.10 installer from python.org. macOS will ask for an administrator password."
    temp="$(mktemp -d)"
    trap 'rm -rf "$temp"' EXIT
    pkg="$temp/python.pkg"
    curl --fail --location --retry 2 --output "$pkg" https://www.python.org/ftp/python/3.14.10/python-3.14.10-macos11.pkg
    echo "286c7018aa2730f6747ca433dccdc2b31be45f078a9ea0ffa44d5f06368fd2d7  $pkg" | shasum -a 256 -c -
    sudo /usr/sbin/installer -pkg "$pkg" -target /
    python=/Library/Frameworks/Python.framework/Versions/3.14/bin/python3
fi
"$python" -m installer.bootstrap "$@"
