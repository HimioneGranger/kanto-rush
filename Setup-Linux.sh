#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")"

shopt -s nullglob nocaseglob dotglob
roms=(ROMs/*.gba)
if (( ${#roms[@]} == 0 )); then
    echo "Copy your unzipped FireRed and Red Rescue Team .gba files into $PWD/ROMs, then run Setup again." >&2
    exit 1
fi

has_python() {
    python3 -c 'import sys, venv, ensurepip; sys.exit(sys.version_info < (3, 11))' >/dev/null 2>&1
}
packages=()
manager=
for candidate in apt-get dnf pacman; do
    if command -v "$candidate" >/dev/null; then manager="$candidate"; break; fi
done
if ! command -v git >/dev/null; then packages+=(git); fi
if ! has_python; then
    case "$manager" in
        apt-get) packages+=(python3 python3-venv) ;;
        pacman) packages+=(python) ;;
        *) packages+=(python3) ;;
    esac
fi
# The portable Linux release is x86-64. Other CPUs use their distribution's LÖVE.
if [[ "$(uname -m)" != x86_64 ]] && ! love --version 2>/dev/null | grep -Eq '11\.5([[:space:]]|$)'; then
    packages+=(love)
fi
if (( ${#packages[@]} )); then
    echo "Installing missing system dependencies: ${packages[*]}"
    if [[ -z "$manager" ]]; then
        echo "Install ${packages[*]} using your distribution's package manager, then rerun Setup." >&2
        exit 1
    fi
    elevate=()
    if (( EUID != 0 )); then
        command -v sudo >/dev/null || { echo "Have an administrator install ${packages[*]}, then rerun Setup as your user." >&2; exit 1; }
        elevate=(sudo)
    fi
    case "$manager" in
        apt-get) "${elevate[@]}" apt-get update && "${elevate[@]}" apt-get install -y "${packages[@]}" ;;
        dnf) "${elevate[@]}" dnf install -y "${packages[@]}" ;;
        pacman) "${elevate[@]}" pacman -S --needed --noconfirm "${packages[@]}" ;;
    esac
fi
has_python || { echo "Python 3.11+ with the venv and ensurepip modules is required. Check your distribution's Python packages and rerun Setup." >&2; exit 1; }
exec python3 -m installer.bootstrap "$@"
