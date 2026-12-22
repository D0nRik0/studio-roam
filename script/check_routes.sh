#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p build
swiftc app/Network.swift mic/Link.swift mic/RouteTest.swift -o build/RouteTest
build/RouteTest
if [[ ${1:-} == --tailscale ]]; then build/RouteTest -tailMode YES; fi
