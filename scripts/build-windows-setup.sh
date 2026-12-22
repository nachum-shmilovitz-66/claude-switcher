#!/usr/bin/env bash
# Build dist/ClaudeSwitcher-<version>-Windows-Setup.exe on macOS or Linux (needs the .NET SDK and makensis).
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
version="$(cat "$root/VERSION")"
out="$root/dist/ClaudeSwitcher-$version-Windows-Setup.exe"
mkdir -p "$root/dist"
dotnet build "$root/windows/App" -c Release -v quiet --nologo
# NSIS aborts on macOS without a UTF-8 locale.
cd "$root/windows/installer"
env LC_ALL=en_US.UTF-8 makensis -V2 -DVERSION="$version" -DEXE_DIR=../App/bin/Release/net48 -DOUT="$out" setup.nsi
echo "built $out"
