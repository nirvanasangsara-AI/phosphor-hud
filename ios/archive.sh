#!/bin/bash
set -euo pipefail

if [[ $# -ne 1 || ( "$1" != "export" && "$1" != "testflight" ) ]]; then
    echo "Usage: bash ios/archive.sh {export|testflight}" >&2
    exit 2
fi

: "${APPLE_TEAM_ID:?Set APPLE_TEAM_ID to your Apple Developer team ID}"
: "${PHOSPHOR_BUNDLE_ID:?Set PHOSPHOR_BUNDLE_ID to your registered app bundle ID}"

root="$(cd "$(dirname "$0")" && pwd)"
out="$root/DerivedData/distribution"
mkdir -p "$out"

auth=()
if [[ -n "${APPLE_API_KEY_PATH:-}" ]]; then
    : "${APPLE_API_KEY_ID:?Set APPLE_API_KEY_ID for the App Store Connect key}"
    : "${APPLE_API_ISSUER_ID:?Set APPLE_API_ISSUER_ID for the App Store Connect key}"
    auth=(-authenticationKeyPath "$APPLE_API_KEY_PATH"
          -authenticationKeyID "$APPLE_API_KEY_ID" -authenticationKeyIssuerID "$APPLE_API_ISSUER_ID")
fi

xcodegen generate --spec "$root/project.yml"
signing=(-allowProvisioningUpdates ${auth[@]+"${auth[@]}"})
xcodebuild -project "$root/Phosphor.xcodeproj" -scheme Phosphor -configuration Release \
    -destination 'generic/platform=iOS' -archivePath "$out/Phosphor.xcarchive" \
    "${signing[@]}" DEVELOPMENT_TEAM="$APPLE_TEAM_ID" PHOSPHOR_BUNDLE_ID="$PHOSPHOR_BUNDLE_ID" archive

destination=export
if [[ "$1" == "testflight" ]]; then destination=upload; fi
options="$out/ExportOptions.plist"
plutil -create xml1 "$options"
plutil -insert method -string app-store-connect "$options"
plutil -insert teamID -string "$APPLE_TEAM_ID" "$options"
plutil -insert signingStyle -string automatic "$options"
plutil -insert destination -string "$destination" "$options"
plutil -insert manageAppVersionAndBuildNumber -bool NO "$options"

xcodebuild -exportArchive -archivePath "$out/Phosphor.xcarchive" -exportOptionsPlist "$options" \
    -exportPath "$out/export" "${signing[@]}"
