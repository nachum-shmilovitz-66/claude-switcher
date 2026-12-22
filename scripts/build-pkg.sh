#!/usr/bin/env bash
# Build dist/ClaudeSwitcher-<version>-macOS.pkg: signed, notarized and stapled, for Apple silicon and Intel.
#   NOTARY_PROFILE   Keychain profile made with `xcrun notarytool store-credentials` (required)
# To build only for yourself, use scripts/build-app.sh --install instead.
set -euo pipefail
umask 022
root="$(cd "$(dirname "$0")/.." && pwd)"
version="$(cat "$root/VERSION")"
out="$root/dist/ClaudeSwitcher-$version-macOS.pkg"
profile="${NOTARY_PROFILE:?set NOTARY_PROFILE to your notarytool Keychain profile}"
xcrun notarytool history --keychain-profile "$profile" >/dev/null || { echo "the notarization login does not work" >&2; exit 1; }
installer_id="$(security find-identity -v | sed -n 's/.*"\(Developer ID Installer: .*\)"/\1/p' | head -1)"
[[ -n "$installer_id" ]] || { echo "no Developer ID Installer identity in the Keychain" >&2; exit 1; }

"$root/scripts/build-app.sh"
stage="$(mktemp -d)"; done=
# A package that Apple has not accepted must not stay in dist.
trap 'rm -rf "$stage"; [[ -n "$done" ]] || rm -f "$out"' EXIT
mkdir -p "$stage/root"
ditto "$root/dist/Claude Switcher.app" "$stage/root/Claude Switcher.app"
pkgbuild --analyze --root "$stage/root" "$stage/components.plist" >/dev/null
# Always install to /Applications, even if an older copy was moved elsewhere.
/usr/libexec/PlistBuddy -c "Delete :0:BundleIsRelocatable" "$stage/components.plist" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :0:BundleIsRelocatable bool false" "$stage/components.plist"
pkgbuild --root "$stage/root" --component-plist "$stage/components.plist" --identifier com.shmilovitz.claudeswitcher \
  --version "$version" --install-location /Applications --sign "$installer_id" --timestamp "$out" >/dev/null
xcrun notarytool submit "$out" --keychain-profile "$profile" --wait | grep -E "status|id:" | tail -2
xcrun stapler staple -q "$out"
xcrun stapler validate -q "$out"
spctl -a -t install "$out"
done=1
echo "built $out"
