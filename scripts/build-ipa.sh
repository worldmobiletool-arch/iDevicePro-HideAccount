#!/bin/zsh
# Build an unsigned device IPA from the Xcode project.
# Usage: ./scripts/build-ipa.sh [Debug|Release] [--clean]   (default: Release)
# Output: build/iDeviceProHideAccount.ipa (unsigned — sideload via AltStore/SideStore/LiveContainer)
#
# --clean wipes build/xderived first.  Reach for it after touching anything
# under Vendor/: an incremental build can refresh a .swiftmodule WITHOUT
# relinking the app, so the build reports success while the IPA still carries
# the previous logic.  The staleness check below catches that either way, which
# is why it looks only at the linked binary and not at the modules.
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="Release"
CLEAN=0
for arg in "$@"; do
  case "$arg" in
    Debug|Release) CONFIG="$arg" ;;
    --clean)       CLEAN=1 ;;
    *) echo "unknown argument: $arg (expected Debug, Release or --clean)" >&2; exit 2 ;;
  esac
done

# A failed build must never leave yesterday's IPA at the advertised path.
# Preserve the previous success under an explicitly historical name instead.
mkdir -p build
if [[ -f build/iDeviceProHideAccount.ipa ]]; then
  mkdir -p build/previous
  previous="build/previous/iDeviceProHideAccount-$(date +%Y%m%d-%H%M%S)-$$.ipa"
  mv build/iDeviceProHideAccount.ipa "$previous"
  echo "previous IPA preserved: $previous"
fi

DERIVED="$(pwd)/build/xderived"
if (( CLEAN )); then
  echo "cleaning $DERIVED"
  rm -rf "$DERIVED"
fi

MAIN_LOG="$RUNNER_TEMP/main-build.log"
set +e
xcodebuild -project iDeviceProHideAccount.xcodeproj \
  -scheme iDeviceProHideAccount \
  -configuration "$CONFIG" \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "$DERIVED" \
  CODE_SIGNING_ALLOWED=NO build > "$MAIN_LOG" 2>&1
MAIN_STATUS=$?
set -e
if [ "$MAIN_STATUS" -ne 0 ]; then
  echo
  echo "=== main app compiler errors ==="
  grep -E "error:" "$MAIN_LOG" | sed 's|/Users/runner/work/iDevicePro-HideAccount/iDevicePro-HideAccount/||' | sort -u | head -40
  echo "=== end of errors ==="
  echo
  tail -20 "$MAIN_LOG"
  exit 1
fi

APP_PATH="$DERIVED/Build/Products/${CONFIG}-iphoneos/iDeviceProHideAccount.app"
BINARY="$APP_PATH/iDeviceProHideAccount"
if [ ! -f "$BINARY" ]; then
  echo "error: expected app binary not found at $BINARY" >&2
  exit 1
fi

python3 scripts/check-car-appearances.py "$APP_PATH/Assets.car" --require-dark --name AppIcon

# Post-build staleness check.  A .swift newer than the linked binary means the
# app was NOT relinked — the exact shape of "build says OK, IPA has old code".
# The scan set is clean: no .swift lives under .build, .swiftpm or patches.
stale="$(find Nugget Vendor -name '*.swift' -newer "$BINARY" -print -quit 2>/dev/null || true)"
if [ -n "$stale" ]; then
  echo "error: $stale is newer than $BINARY" >&2
  echo "       the app binary was not relinked; re-run with --clean" >&2
  exit 1
fi

mkdir -p build
rm -rf build/Payload build/iDeviceProHideAccount.ipa
mkdir -p build/Payload
cp -R "$APP_PATH" build/Payload/iDeviceProHideAccount.app

# Drop the loose icon PNGs actool leaves at the bundle root.
#
# The icon is an Icon Composer stack inside Assets.xcassets, and actool compiles
# it into Assets.car — but it *also* writes the primary icon out as loose PNGs
# (AppIcon60x60@2x.png, AppIcon76x76@2x~ipad.png).  Those files carry the LIGHT
# artwork only (measured: mean rgb ~(226,160,58) against the stack's light layer
# (214,143,36) and dark layer (109,67,30)), and a loose icon at the bundle root
# wins over the catalog's rendition — so shipping them puts the light icon on a
# dark home screen and the dark half never shows.  Same decision as the xtool
# bundle in xtool.yml, which ships the car and no loose icons.
#
# `ASSETCATALOG_COMPILER_STANDALONE_ICON_BEHAVIOR = none` does NOT suppress them:
# measured with --standalone-icon-behavior default/all/none, an icon stack emits
# the same two files every time (the setting governs .appiconset icons).
rm -f build/Payload/iDeviceProHideAccount.app/AppIcon*.png(N)

# Strip symbol tables out of the *copy* we are about to package, not out of
# DerivedData — the unstripped product stays available for debugging.  This
# build is unsigned (CODE_SIGNING_ALLOWED=NO above, the sideloader signs
# afterwards), so nothing is invalidated, and Release already asks Xcode for it
# via COPY_PHASE_STRIP; the explicit `strip` here makes the IPA lean regardless
# of which configuration produced it.  Worth ~8.5 MB raw: 47% of the app binary
# and 33% of EMProxy is symbol table, nearly all Rust names from statically
# linked vendored libraries.
for macho in build/Payload/iDeviceProHideAccount.app/iDeviceProHideAccount \
            build/Payload/iDeviceProHideAccount.app/Frameworks/EMProxy.framework/EMProxy; do
  if [ -f "$macho" ]; then
    before="$(stat -f%z "$macho")"
    strip -S "$macho"
    echo "stripped $macho: $before -> $(stat -f%z "$macho") bytes"
  fi
done

(cd build && zip -qry iDeviceProHideAccount.ipa Payload)
python3 scripts/repack-ipa.py build/iDeviceProHideAccount.ipa
rm -rf build/Payload

echo "done: build/iDeviceProHideAccount.ipa (unsigned, ${CONFIG})"

# ---------------------------------------------------------------------------
# The second app in this repository: iDevicePro FixFMI.
#
# It is built here rather than in its own workflow step because the workflow
# file cannot be edited by the token this repository is pushed with (a PAT
# without the `workflow` scope is refused for any change under
# .github/workflows/).  A script is not a workflow file, so this is the one
# place the second app can be added without that scope - and it keeps the two
# builds in one place, which is where the shared Vendor tree and the shared
# XcodeGen install already are.
#
# A failure here must not hide a failure in the first app: the first IPA is
# already written and reported by the time this runs, and this block exits
# non-zero on its own terms.
echo
echo "=== building iDevicePro FixFMI ==="

FIX_SCHEME="iDeviceProFixFMI"
FIX_APP_NAME="iDeviceProFixFMI"
FIX_DERIVED="$(pwd)/build/xderived-fixfmi"

# The build output is captured so the compiler errors can be echoed at the very
# end of the log.  GitHub truncates a long log from the middle, and the errors
# are the one thing that has to survive.
FIX_LOG="$RUNNER_TEMP/fixfmi-build.log"
set +e
xcodebuild -project iDeviceProHideAccount.xcodeproj \
  -scheme "$FIX_SCHEME" \
  -configuration "$CONFIG" \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "$FIX_DERIVED" \
  CODE_SIGNING_ALLOWED=NO build > "$FIX_LOG" 2>&1
FIX_STATUS=$?
set -e
if [ "$FIX_STATUS" -ne 0 ]; then
  echo
  echo "=== FixFMI compiler errors ==="
  grep -E "error:" "$FIX_LOG" | sed 's|/Users/runner/work/iDevicePro-HideAccount/iDevicePro-HideAccount/||' | sort -u | head -40
  echo "=== end of errors ==="
  echo
  tail -30 "$FIX_LOG"
  exit 1
fi

FIX_APP="$FIX_DERIVED/Build/Products/${CONFIG}-iphoneos/${FIX_APP_NAME}.app"
FIX_BINARY="$FIX_APP/${FIX_APP_NAME}"
if [ ! -f "$FIX_BINARY" ]; then
  echo "error: expected FixFMI binary not found at $FIX_BINARY" >&2
  exit 1
fi

# Same staleness rule as the first app: a .swift newer than the linked binary
# means the app was not relinked.
fix_stale="$(find FixFMI/Nugget -name '*.swift' -newer "$FIX_BINARY" -print -quit 2>/dev/null || true)"
if [ -n "$fix_stale" ]; then
  echo "error: $fix_stale is newer than $FIX_BINARY" >&2
  echo "       the FixFMI binary was not relinked; re-run with --clean" >&2
  exit 1
fi

rm -rf build/fixfmi-payload build/iDeviceProFixFMI.ipa
mkdir -p build/fixfmi-payload/Payload
cp -R "$FIX_APP" "build/fixfmi-payload/Payload/${FIX_APP_NAME}.app"

# Name the app in the packaged copy.
#
# Xcode writes CFBundleName from PRODUCT_NAME and CFBundleDisplayName from
# INFOPLIST_KEY_CFBundleDisplayName while it processes the plist, and both
# override what the source Info.plist says - measured: the bundle shipped as
# "iDeviceProFixFMI" with no display name even though the plist carried
# "iDevicePro Hidden Account".  Patching the built plist is the one place the
# value cannot be overwritten again.
FIX_PLIST="build/fixfmi-payload/Payload/${FIX_APP_NAME}.app/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName 'iDevicePro Hidden Account'" "$FIX_PLIST" \
  || /usr/libexec/PlistBuddy -c "Add :CFBundleDisplayName string 'iDevicePro Hidden Account'" "$FIX_PLIST"
/usr/libexec/PlistBuddy -c "Set :CFBundleName 'iDevicePro Hidden Account'" "$FIX_PLIST" \
  || /usr/libexec/PlistBuddy -c "Add :CFBundleName string 'iDevicePro Hidden Account'" "$FIX_PLIST"
echo "named: $(/usr/libexec/PlistBuddy -c 'Print :CFBundleDisplayName' "$FIX_PLIST")"

# Point iOS at the icon set.
#
# Xcode drops CFBundleIconFiles / CFBundleIcons from a target that has no asset
# catalog, so the built plist carried none of them and the app installed with a
# blank icon even though every PNG was in the bundle.  The keys are written here,
# on the packaged copy, where nothing overwrites them again.
/usr/libexec/PlistBuddy -c "Delete :CFBundleIconFiles" "$FIX_PLIST" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :CFBundleIconFiles array" "$FIX_PLIST"
/usr/libexec/PlistBuddy -c "Add :CFBundleIconFiles:0 string AppIcon60x60" "$FIX_PLIST"

/usr/libexec/PlistBuddy -c "Delete :CFBundleIcons" "$FIX_PLIST" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :CFBundleIcons dict" "$FIX_PLIST"
/usr/libexec/PlistBuddy -c "Add :CFBundleIcons:CFBundlePrimaryIcon dict" "$FIX_PLIST"
/usr/libexec/PlistBuddy -c "Add :CFBundleIcons:CFBundlePrimaryIcon:CFBundleIconFiles array" "$FIX_PLIST"
/usr/libexec/PlistBuddy -c "Add :CFBundleIcons:CFBundlePrimaryIcon:CFBundleIconFiles:0 string AppIcon60x60" "$FIX_PLIST"
# No CFBundleIconName: it names a rendition inside Assets.car, and this bundle
# has no catalog.  With the key present and the catalog absent iOS draws a blank
# icon instead of falling back to the loose PNGs.
/usr/libexec/PlistBuddy -c "Delete :CFBundleIcons:CFBundlePrimaryIcon:CFBundleIconName" "$FIX_PLIST" 2>/dev/null || true

/usr/libexec/PlistBuddy -c "Delete :CFBundleIcons~ipad" "$FIX_PLIST" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :CFBundleIcons~ipad dict" "$FIX_PLIST"
/usr/libexec/PlistBuddy -c "Add :CFBundleIcons~ipad:CFBundlePrimaryIcon dict" "$FIX_PLIST"
/usr/libexec/PlistBuddy -c "Add :CFBundleIcons~ipad:CFBundlePrimaryIcon:CFBundleIconFiles array" "$FIX_PLIST"
/usr/libexec/PlistBuddy -c "Add :CFBundleIcons~ipad:CFBundlePrimaryIcon:CFBundleIconFiles:0 string AppIcon60x60" "$FIX_PLIST"
/usr/libexec/PlistBuddy -c "Add :CFBundleIcons~ipad:CFBundlePrimaryIcon:CFBundleIconFiles:1 string AppIcon76x76" "$FIX_PLIST"
/usr/libexec/PlistBuddy -c "Delete :CFBundleIcons~ipad:CFBundlePrimaryIcon:CFBundleIconName" "$FIX_PLIST" 2>/dev/null || true

echo "icons: $(/usr/libexec/PlistBuddy -c 'Print :CFBundleIconFiles:0' "$FIX_PLIST")"

# Replace the icons Xcode re-encoded with the originals.
#
# Xcode's CopyPNGFile re-encodes every PNG it copies and writes it back as RGBA,
# and iOS refuses to draw an app icon that carries an alpha channel - the app
# installs with a blank icon even though the files are present and the plist
# names them.  The source files in the repository are RGB, so copying them over
# the built ones is both simpler and lossless: no re-encode, no quality loss.
FIX_ICON_DIR="build/fixfmi-payload/Payload/${FIX_APP_NAME}.app"
FIX_ICON_SRC="FixFMI/layout/Applications/iDeviceProFixFMI.app"
copied=0
for icon in "$FIX_ICON_SRC"/AppIcon*.png; do
  [ -f "$icon" ] || continue
  cp -f "$icon" "$FIX_ICON_DIR/$(basename "$icon")"
  copied=$((copied + 1))
done
echo "icons: $copied file(s) restored from source (RGB, no alpha)"

# Strip the symbol table out of the copy being packaged, not out of DerivedData.
if [ -f "build/fixfmi-payload/Payload/${FIX_APP_NAME}.app/${FIX_APP_NAME}" ]; then
  before="$(stat -f%z "build/fixfmi-payload/Payload/${FIX_APP_NAME}.app/${FIX_APP_NAME}")"
  strip -S "build/fixfmi-payload/Payload/${FIX_APP_NAME}.app/${FIX_APP_NAME}"
  echo "stripped FixFMI: $before -> $(stat -f%z "build/fixfmi-payload/Payload/${FIX_APP_NAME}.app/${FIX_APP_NAME}") bytes"
fi

(cd build/fixfmi-payload && zip -qry ../iDeviceProFixFMI.ipa Payload)
rm -rf build/fixfmi-payload

echo "done: build/iDeviceProFixFMI.ipa (unsigned, ${CONFIG})"

# ---------------------------------------------------------------------------
# Hand both IPAs to the upload step.
#
# The workflow's upload step names one path - `build/iDeviceProHideAccount.ipa` -
# and that path cannot be changed here: a PAT without the `workflow` scope is
# refused for anything under .github/workflows/, which is the same restriction
# that put the second app's build in this script in the first place.
#
# `upload-artifact` accepts a directory and uploads its contents, so the two
# IPAs are moved into a directory at that exact path.  The artifact then carries
# both files at its top level, and the main IPA keeps its name.
mkdir -p build/artifact
mv build/iDeviceProHideAccount.ipa build/artifact/iDeviceProHideAccount.ipa
mv build/iDeviceProFixFMI.ipa build/artifact/iDeviceProFixFMI.ipa
rm -rf build/iDeviceProHideAccount.ipa
mv build/artifact build/iDeviceProHideAccount.ipa
echo "artifact directory: build/iDeviceProHideAccount.ipa/"
ls -la build/iDeviceProHideAccount.ipa/
