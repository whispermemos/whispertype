#!/bin/bash

# Puts a test build of the current checkout into /Applications, replacing the installed WhisperType.
# Exports a Developer ID-signed app (export-app.sh), so the Accessibility permission and auto-paste
# keep working. Skips notarization, which only matters for apps downloaded from the internet.
# Quits the running app, swaps it in and opens it.

set -euo pipefail

cd "$(dirname "$0")/.."

OUT="build/local"
APP="$OUT/WhisperType.app"

scripts/export-app.sh "$OUT"

echo "==> Installing"
osascript -e 'tell application id "com.whispermemos.WhisperType" to quit' || true
while pgrep -f "/Applications/WhisperType.app/Contents/MacOS/WhisperType" >/dev/null; do sleep 0.5; done
rm -rf /Applications/WhisperType.app
ditto "$APP" /Applications/WhisperType.app
open /Applications/WhisperType.app

echo "==> Done: /Applications/WhisperType.app"
