#!/bin/bash
set -eu
cd "$(dirname "$0")"
./script/build_and_run.sh --package
open build/Studio-Roam.dmg
