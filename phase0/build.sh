#!/bin/zsh
# Builds and signs the Phase 0 test app with Command Line Tools only (no Xcode).
set -euo pipefail
cd "${0:A:h}"
APP="build/Palmwave Phase 0.app"
IDENTITY="${PALMWAVE_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')}"
[[ -n "$IDENTITY" ]] || { echo "No Apple Development certificate found."; exit 1; }
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp Info.plist "$APP/Contents/Info.plist"
swiftc -O -swift-version 5 -target arm64-apple-macosx14.0 main.swift -o "$APP/Contents/MacOS/PalmwavePhase0"
codesign --force --sign "$IDENTITY" "$APP"
codesign --verify --strict "$APP"
echo "Built: $PWD/$APP"
