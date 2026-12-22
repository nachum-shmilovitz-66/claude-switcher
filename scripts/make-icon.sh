#!/usr/bin/env bash
# Draw Packaging/AppIcon.icns from scripts/icon.swift.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
swift "$root/scripts/icon.swift" "$work/1024.png"
set_dir="$work/AppIcon.iconset"; mkdir "$set_dir"
for size in 16 32 128 256 512; do
  sips -z $size $size "$work/1024.png" --out "$set_dir/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) "$work/1024.png" --out "$set_dir/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$set_dir" -o "$root/Packaging/AppIcon.icns"
echo "Packaging/AppIcon.icns"
