#!/bin/zsh
# Builds and signs build/Palmwave.app with Command Line Tools only (no Xcode).
set -euo pipefail
cd "${0:A:h}"
APP="build/Palmwave.app"
IDENTITY="${PALMWAVE_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')}"
[[ -n "$IDENTITY" ]] || { echo "No Apple Development certificate found."; exit 1; }
swift build -c release --product Palmwave
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp App/Info.plist "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(date +%Y%m%d%H%M%S)" "$APP/Contents/Info.plist"
cp "$(swift build -c release --show-bin-path)/Palmwave" "$APP/Contents/MacOS/Palmwave"
codesign --force --sign "$IDENTITY" "$APP"
codesign --verify --strict "$APP"
echo "Built: $PWD/$APP"
