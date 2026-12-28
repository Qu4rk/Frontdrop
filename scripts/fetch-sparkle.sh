#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
version=2.11.1
digest=d1ab0b72bb04127d1bc3c530a65521a69399149c772d18937e4b5a18a73ade98
root="$PWD/.build/updater"
mkdir -p "$root"
archive="$root/Sparkle-$version.tar.xz"
check() { printf '%s  %s\n' "$digest" "$1" | shasum -a 256 -c - >&2; }
if [ ! -f "$archive" ]; then
    temporary=$(mktemp "$root/archive.XXXXXX")
    trap 'rm -f "$temporary"' EXIT
    curl --disable --proto '=https' --proto-redir '=https' --fail --location --silent --show-error --max-time 90 \
        "https://github.com/sparkle-project/Sparkle/releases/download/$version/Sparkle-$version.tar.xz" -o "$temporary"
    check "$temporary"
    mv "$temporary" "$archive"
else
    check "$archive"
fi
# Use a fresh directory so previously extracted helpers cannot silently drift.
extracted=$(mktemp -d "$root/Sparkle-$version.XXXXXX")
tar -xf "$archive" -C "$extracted"
/usr/bin/codesign --verify --deep --strict "$extracted/Sparkle.framework"
printf '%s\n' "$extracted"
