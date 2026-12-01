#!/usr/bin/env bash
# ============================================================
# iDevicePro TEAM
# DEVELOPER: SHERZOD99
# ============================================================
#
# Stamp the build seal into the app before packaging.
#
# The seal is a SHA-256 over the executable, the bundle identity and the
# provisioning profile. It is written into Nugget/Core/IntegrityGuard.swift as
# SealValue.expected, so the shipped binary carries the value it will check
# itself against.
#
# Usage:
#   scripts/stamp-seal.sh <path-to-.app>
#
# The script prints the seal so it can be registered on the panel:
#   UPDATE apiorders SET build_seal = '<seal>' WHERE serial = '<serial>';

set -euo pipefail

APP="${1:-}"
if [[ -z "$APP" || ! -d "$APP" ]]; then
    echo "usage: $0 <path-to-.app>" >&2
    exit 2
fi

EXE_NAME=$(/usr/libexec/PlistBuddy -c "Print :CFBundleExecutable" "$APP/Info.plist" 2>/dev/null || echo "")
BUNDLE_ID=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$APP/Info.plist" 2>/dev/null || echo "")
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Info.plist" 2>/dev/null || echo "")
BUILD=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$APP/Info.plist" 2>/dev/null || echo "")

if [[ -z "$EXE_NAME" ]]; then
    echo "error: could not read CFBundleExecutable from $APP/Info.plist" >&2
    exit 1
fi

EXE="$APP/$EXE_NAME"
PROFILE="$APP/embedded.mobileprovision"

# Hash in the same order IntegrityGuard.currentSeal() does:
#   executable, then "id|version|build", then the profile when present.
{
    cat "$EXE"
    printf '%s|%s|%s' "$BUNDLE_ID" "$VERSION" "$BUILD"
    if [[ -f "$PROFILE" ]]; then
        cat "$PROFILE"
    fi
} | shasum -a 256 | awk '{print $1}' > /tmp/idevicepro_seal.txt

SEAL=$(cat /tmp/idevicepro_seal.txt)

echo "bundle:  $BUNDLE_ID $VERSION ($BUILD)"
echo "seal:    $SEAL"
echo
echo "Register it on the panel with:"
echo "  UPDATE apiorders SET build_seal = '$SEAL' WHERE serial = '<device-serial>';"
echo

# Write it into the Swift source so the next build carries it.
GUARD="Nugget/Core/IntegrityGuard.swift"
if [[ -f "$GUARD" ]]; then
    /usr/bin/sed -i '' -E "s|static let expected = \"[^\"]*\"|static let expected = \"$SEAL\"|" "$GUARD" 2>/dev/null \
        || sed -i -E "s|static let expected = \"[^\"]*\"|static let expected = \"$SEAL\"|" "$GUARD"
    echo "stamped $GUARD"
else
    echo "warning: $GUARD not found; seal printed only" >&2
fi

# ============================================================
# iDevicePro TEAM DEVELOPER (SHERZOD99)
# ============================================================
