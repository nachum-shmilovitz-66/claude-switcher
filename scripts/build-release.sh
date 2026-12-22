#!/usr/bin/env bash
# Test, then build every release file into dist/release-<version>, with SHA256SUMS. Needs NOTARY_PROFILE (build-pkg.sh).
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
version="$(cat "$root/VERSION")"
swift test --package-path "$root" 2>&1 | tail -1
dotnet run --project "$root/windows/Tests"
"$root/scripts/build-windows-setup.sh"
"$root/scripts/build-pkg.sh"
out="$root/dist/release-$version"
rm -rf "$out"; mkdir -p "$out"
cp "$root/dist/ClaudeSwitcher-$version-macOS.pkg" "$root/dist/ClaudeSwitcher-$version-Windows-Setup.exe" "$out/"
(cd "$out" && shasum -a 256 -- * > SHA256SUMS && cat SHA256SUMS)
