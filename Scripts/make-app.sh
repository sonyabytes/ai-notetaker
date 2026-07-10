#!/bin/bash
# Builds a release binary and assembles "AI Notetaker.app" so macOS treats it
# as a first-class app (its own TCC permission entries, Dock icon, etc.).
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release

APP="build/AI Notetaker.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp Support/Info.plist "$APP/Contents/Info.plist"
cp .build/release/AINotetaker "$APP/Contents/MacOS/AINotetaker"

# Ad-hoc sign so the system grants stable TCC permissions across rebuilds.
codesign --force --sign - "$APP"

echo "Built: $APP"
echo "Open with: open \"$APP\""
