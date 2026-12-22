#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode=${1:-run}
app="build/Studio Roam.app"
if [[ $mode != --build && $mode != --package ]] && pgrep -x StudioRoam >/dev/null; then
 echo "Quit Studio Roam before rebuilding. Check for a backup display first."; exit 1
fi
mkdir -p "$app/Contents/"{MacOS,Resources}
cp login/connect.zsh.in "$app/Contents/Resources/"
cp app/Info.plist "$app/Contents/"
swift script/Icon.swift
iconutil -c icns build/Studio.iconset -o "$app/Contents/Resources/Studio.icns"
for arch in arm64 x86_64; do
  target="$arch-apple-macosx14.2"
  clang -target "$target" -fobjc-arc -c display/Display.m -o "build/display-$arch.o"
  swiftc -swift-version 5 -O -target "$target" -import-objc-header display/Display.h app/{Dashboard,Control,Network,Setup,Driver}.swift mic/{App,Audio,Link}.swift "build/display-$arch.o" -framework IOKit -o "build/roam-$arch"
done
lipo -create build/roam-{arm64,x86_64} -output "$app/Contents/MacOS/StudioRoam"
codesign --force --sign "${SIGN_IDENTITY:--}" --options runtime --entitlements app/Roam.entitlements "$app"
codesign --verify --strict "$app"
if [[ $mode == --build ]]; then exit; fi
if [[ $mode == --package ]]; then
 stage=$(mktemp -d "$PWD/build/stage.XXXXXX")
 ditto "$app" "$stage/Studio Roam.app"
 ln -s /Applications "$stage/Applications"
 hdiutil create -ov -volname 'Studio Roam' -srcfolder "$stage" -format UDZO 'build/Studio-Roam.dmg'
 hdiutil verify 'build/Studio-Roam.dmg'
 exit
fi
open "$app"
if [[ $mode == --verify ]]; then sleep 2; pgrep -x StudioRoam; fi
