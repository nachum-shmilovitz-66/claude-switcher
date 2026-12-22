#!/usr/bin/env bash
# Build and sign "dist/Claude Switcher.app". With --install, also put it in /Applications and start it.
#   scripts/build-app.sh [--install]
# Signs with the first "Developer ID Application" identity in the Keychain, or ad hoc when there is none (macOS then
# asks for permissions again after every build). SIGN_ID overrides it.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
version="$(cat "$root/VERSION")"
app="$root/dist/Claude Switcher.app"
found="$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)"
sign_id="${SIGN_ID:-${found:--}}"
stamp=(--timestamp); [[ "$sign_id" == "-" ]] && stamp=()

build=(swift build -c release --package-path "$root" --arch arm64 --arch x86_64)
"${build[@]}"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$("${build[@]}" --show-bin-path)/ClaudeSwitcher" "$app/Contents/MacOS/"
cp "$root/Packaging/AppIcon.icns" "$app/Contents/Resources/"
sed "s/__VERSION__/$version/g" "$root/Packaging/Info.plist" > "$app/Contents/Info.plist"
plutil -lint -s "$app/Contents/Info.plist"
codesign --force --options runtime ${stamp[@]+"${stamp[@]}"} --sign "$sign_id" \
  --entitlements "$root/Packaging/ClaudeSwitcher.entitlements" "$app"
codesign --verify --strict "$app"
echo "built $app ($version)"

if [[ "${1:-}" == "--install" ]]; then
  target="/Applications/Claude Switcher.app"
  if [[ -e "$target" && ! -w "$target" ]]; then
    echo "$target belongs to the installer package. Move it to the Trash first, then run this again." >&2; exit 1
  fi
  pkill -x ClaudeSwitcher 2>/dev/null && sleep 1 || true
  rm -rf "$target"
  ditto "$app" "$target"
  open "$target"
  echo "installed $target"
fi
