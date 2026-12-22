#!/bin/bash
set -eu
cd "$(dirname "$0")"
bash -n Setup.command
/bin/zsh -n login/connect.zsh.in
mkdir -p build
swiftc -swift-version 5 mic/Link.swift mic/Test.swift -o build/LinkTest
build/LinkTest
python3 build.py --host example-studio.local --lan 192.168.1.0/24 --ipad 'Example Tablet'
build/'Roam Display.app'/Contents/MacOS/Display --probe
