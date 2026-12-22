#!/bin/bash
set -eu
cd "$(dirname "$0")"
if [[ ${1:-} == --driver ]]; then
  mkdir -p build
  swiftc app/Driver.swift script/DriverTest.swift -o build/DriverTest
  exec build/DriverTest
fi
bash -n Setup.command
/bin/zsh -n login/connect.zsh.in
mkdir -p build
swiftc -swift-version 5 app/Network.swift app/Setup.swift mic/Link.swift mic/Test.swift -o build/LinkTest
build/LinkTest
./script/build_and_run.sh "${1:---build}"
app="build/Studio Roam.app"
codesign --verify --strict "$app"
lipo "$app/Contents/MacOS/StudioRoam" -verify_arch arm64 x86_64
plutil -lint "$app/Contents/Info.plist"
