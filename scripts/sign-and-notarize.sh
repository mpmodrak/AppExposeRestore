#!/bin/zsh
set -euo pipefail

# Build, Developer ID sign, notarize, staple, and verify App Exposé Restore.
# Secrets stay in the environment or the login keychain. Nothing in this
# script writes credentials into the repository.

root_dir="${0:A:h:h}"
entitlements="$root_dir/AppExposeRestore.entitlements"
info_plist="$root_dir/Info.plist"
output_dir="${OUTPUT_DIR:-$root_dir/dist}"
signing_identity="${DEVELOPER_ID_APPLICATION:-}"
team_id="${APPLE_TEAM_ID:-}"
notary_profile="${NOTARYTOOL_PROFILE:-}"
api_key_path="${APPLE_API_KEY_PATH:-}"
api_key_id="${APPLE_API_KEY_ID:-}"
api_issuer="${APPLE_API_ISSUER:-}"
skip_notarize="${SKIP_NOTARIZE:-0}"
skip_tests="${SKIP_TESTS:-0}"
allow_adhoc="${ALLOW_ADHOC_FOR_TESTING:-0}"

usage() {
  cat <<'EOF'
Usage:
  DEVELOPER_ID_APPLICATION="Developer ID Application: Your Name (TEAMID)" \
  APPLE_TEAM_ID="TEAMID" \
  NOTARYTOOL_PROFILE="notary-profile" \
  ./scripts/sign-and-notarize.sh

Required:
  DEVELOPER_ID_APPLICATION   Full codesign identity name
  APPLE_TEAM_ID              10-character Apple Developer Team ID

Notarization credentials (one of):
  NOTARYTOOL_PROFILE         Keychain profile from `xcrun notarytool store-credentials`
  APPLE_API_KEY_PATH         Path to an App Store Connect API .p8 key
  APPLE_API_KEY_ID           Key ID for that .p8
  APPLE_API_ISSUER           Issuer UUID for that .p8

Optional:
  OUTPUT_DIR                 Directory for the DMG and zip (default: ./dist)
  SKIP_TESTS=1               Skip ./test.sh
  SKIP_NOTARIZE=1            Sign and package only; do not submit to Apple
  ALLOW_ADHOC_FOR_TESTING=1  Allow identity "-" for local dry runs
EOF
}

fail() {
  echo "error: $*" >&2
  exit 1
}

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || fail "missing command: $1"
}

plist_value() {
  /usr/libexec/PlistBuddy -c "Print :$2" "$1"
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
  exit 0
fi

need_cmd xcrun
need_cmd codesign
need_cmd ditto
need_cmd hdiutil
need_cmd spctl
need_cmd stapler
need_cmd /usr/libexec/PlistBuddy

[[ -n "$signing_identity" ]] || { usage; fail "DEVELOPER_ID_APPLICATION is required"; }
[[ -n "$team_id" ]] || { usage; fail "APPLE_TEAM_ID is required"; }
[[ "$team_id" =~ ^[A-Z0-9]{10}$ ]] || fail "APPLE_TEAM_ID must be a 10-character Team ID"

if [[ "$signing_identity" == "-" ]]; then
  [[ "$allow_adhoc" == "1" ]] || fail "ad hoc identity '-' is only allowed with ALLOW_ADHOC_FOR_TESTING=1"
else
  [[ "$signing_identity" == *"Developer ID Application:"* ]] || fail "DEVELOPER_ID_APPLICATION must be a Developer ID Application identity"
  if ! security find-identity -v -p codesigning | grep -F "$signing_identity" >/dev/null; then
    fail "codesigning identity not found in the keychain: $signing_identity"
  fi
fi

if [[ "$skip_notarize" != "1" ]]; then
  if [[ -n "$notary_profile" ]]; then
    :
  elif [[ -n "$api_key_path" && -n "$api_key_id" && -n "$api_issuer" ]]; then
    [[ -f "$api_key_path" ]] || fail "APPLE_API_KEY_PATH does not exist: $api_key_path"
  else
    usage
    fail "set NOTARYTOOL_PROFILE, or APPLE_API_KEY_PATH + APPLE_API_KEY_ID + APPLE_API_ISSUER"
  fi
fi

bundle_id="$(plist_value "$info_plist" CFBundleIdentifier)"
short_version="$(plist_value "$info_plist" CFBundleShortVersionString)"
build_version="$(plist_value "$info_plist" CFBundleVersion)"
[[ "$bundle_id" == "io.builtanyway.AppExposeRestore" ]] || fail "unexpected bundle identifier: $bundle_id"
[[ "$short_version" == "0.6.5" ]] || fail "CFBundleShortVersionString must stay 0.6.5 for this release, found $short_version"

developer_dir="/Applications/Xcode.app/Contents/Developer"
if [[ ! -d "$developer_dir" ]]; then
  developer_dir="$(xcode-select -p)"
fi

if [[ "$skip_tests" != "1" ]]; then
  "$root_dir/test.sh"
fi

work_dir="$(mktemp -d /private/tmp/app-expose-restore-release.XXXXXXXX)"
trap 'rm -rf "$work_dir"' EXIT
app_dir="$work_dir/AppExposeRestore.app"
dmg_root="$work_dir/dmg"
mkdir -p "$work_dir/modulecache" "$app_dir/Contents/MacOS" "$app_dir/Contents/Resources" "$dmg_root" "$output_dir"

cp "$info_plist" "$app_dir/Contents/Info.plist"
ditto "$root_dir/Resources" "$app_dir/Contents/Resources"

echo "Building App Exposé Restore $short_version ($build_version)…"
DEVELOPER_DIR="$developer_dir" \
CLANG_MODULE_CACHE_PATH="$work_dir/modulecache" \
SWIFT_MODULE_CACHE_PATH="$work_dir/modulecache" \
xcrun swiftc -O -module-cache-path "$work_dir/modulecache" \
  "$root_dir"/Sources/*.swift -o "$app_dir/Contents/MacOS/AppExposeRestore"

built_id="$(plist_value "$app_dir/Contents/Info.plist" CFBundleIdentifier)"
built_short="$(plist_value "$app_dir/Contents/Info.plist" CFBundleShortVersionString)"
built_build="$(plist_value "$app_dir/Contents/Info.plist" CFBundleVersion)"
[[ "$built_id" == "$bundle_id" ]] || fail "built Info.plist bundle identifier mismatch"
[[ "$built_short" == "$short_version" ]] || fail "built Info.plist short version mismatch"
[[ "$built_build" == "$build_version" ]] || fail "built Info.plist build version mismatch"

sign_args=(--force --options runtime --entitlements "$entitlements" --sign "$signing_identity")
if [[ "$signing_identity" != "-" ]]; then
  sign_args+=(--timestamp)
fi

echo "Signing with hardened runtime…"
codesign "${sign_args[@]}" "$app_dir/Contents/MacOS/AppExposeRestore"
codesign "${sign_args[@]}" "$app_dir"
codesign --verify --deep --strict --verbose=2 "$app_dir"

if [[ "$signing_identity" != "-" ]]; then
  team_from_sig="$(codesign -dv --verbose=4 "$app_dir" 2>&1 | awk -F= '/^TeamIdentifier=/{print $2}')"
  [[ "$team_from_sig" == "$team_id" ]] || fail "signed TeamIdentifier '$team_from_sig' does not match APPLE_TEAM_ID '$team_id'"
  runtime_flag="$(codesign -dv --verbose=4 "$app_dir" 2>&1 | awk -F= '/^Runtime Version=/{print $2}')"
  [[ -n "$runtime_flag" ]] || fail "hardened runtime is not enabled on the signed app"
fi

zip_name="AppExposeRestore-${short_version}.zip"
dmg_name="AppExposeRestore-${short_version}.dmg"
zip_path="$output_dir/$zip_name"
dmg_path="$output_dir/$dmg_name"
exported_app="$output_dir/AppExposeRestore.app"
rm -rf "$exported_app"
rm -f "$zip_path" "$dmg_path"

notarize() {
  local artifact="$1"
  echo "Submitting $(basename "$artifact") to Apple notary service…"
  if [[ -n "$notary_profile" ]]; then
    xcrun notarytool submit "$artifact" --keychain-profile "$notary_profile" --wait
  else
    xcrun notarytool submit "$artifact" \
      --key "$api_key_path" \
      --key-id "$api_key_id" \
      --issuer "$api_issuer" \
      --wait
  fi
}

# Notarize a zip of the signed app first so the ticket can be stapled to the
# bundle before the public DMG and zip are built.
if [[ "$skip_notarize" == "1" ]]; then
  echo "SKIP_NOTARIZE=1: signed artifacts written without notarization."
else
  ditto -c -k --keepParent --norsrc --noextattr --noacl "$app_dir" "$work_dir/notary-upload.zip"
  notarize "$work_dir/notary-upload.zip"
  xcrun stapler staple "$app_dir"
  xcrun stapler validate "$app_dir"
fi

ditto "$app_dir" "$exported_app"
ditto -c -k --keepParent --norsrc --noextattr --noacl "$exported_app" "$zip_path"

ditto "$exported_app" "$dmg_root/AppExposeRestore.app"
ln -s /Applications "$dmg_root/Applications"
hdiutil create -volname "App Exposé Restore" -srcfolder "$dmg_root" -ov -format UDZO "$dmg_path" >/dev/null

if [[ "$signing_identity" != "-" ]]; then
  codesign --force --timestamp --sign "$signing_identity" "$dmg_path"
  codesign --verify --verbose=2 "$dmg_path"
fi

if [[ "$skip_notarize" != "1" ]]; then
  notarize "$dmg_path"
  xcrun stapler staple "$dmg_path"
  xcrun stapler validate "$dmg_path"
fi

echo "Verifying signatures…"
codesign --verify --deep --strict --verbose=2 "$exported_app"
if [[ "$skip_notarize" != "1" && "$signing_identity" != "-" ]]; then
  spctl -a -vv -t exec "$exported_app"
  spctl -a -vv -t open --context context:primary-signature "$dmg_path"
  xcrun stapler validate "$exported_app"
  xcrun stapler validate "$dmg_path"
elif [[ "$signing_identity" != "-" ]]; then
  echo "Skipping Gatekeeper assessment until the build is notarized."
  spctl -a -vv -t exec "$exported_app" || true
fi

echo
echo "Bundle ID:     $bundle_id"
echo "Version:       $short_version ($build_version)"
echo "App:           $exported_app"
echo "DMG:           $dmg_path"
echo "Zip:           $zip_path"
echo "$dmg_path"
echo "$zip_path"
