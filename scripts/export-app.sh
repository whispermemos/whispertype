#!/bin/bash

# Archives the Release scheme and exports WhisperType.app signed with Developer ID.
# Shared by build-dmg.sh (GitHub releases) and install-local.sh (test builds in /Applications).
# Developer ID signing matters even for local installs: macOS ties the Accessibility
# permission to the signature, so a differently signed app silently loses auto-paste.
#
# Usage: scripts/export-app.sh <output folder>   → <output folder>/WhisperType.app

set -euo pipefail

cd "$(dirname "$0")/.."

OUT="$1"

rm -rf "$OUT"
mkdir -p "$OUT"

echo "==> Archiving"
xcodebuild archive \
    -project WhisperType.xcodeproj \
    -scheme Release \
    -configuration Release \
    -destination "generic/platform=macOS" \
    -derivedDataPath build/DerivedData \
    -archivePath "$OUT/WhisperType.xcarchive" \
    -allowProvisioningUpdates \
    -quiet

echo "==> Exporting for Developer ID"
cat > "$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key>
    <string>developer-id</string>
    <key>signingStyle</key>
    <string>automatic</string>
</dict>
</plist>
PLIST
xcodebuild -exportArchive \
    -archivePath "$OUT/WhisperType.xcarchive" \
    -exportPath "$OUT" \
    -exportOptionsPlist "$OUT/ExportOptions.plist" \
    -allowProvisioningUpdates \
    -quiet
