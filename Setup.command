#!/bin/bash
set -eu
cd "$(dirname "$0")"
echo "Studio Roam • Run on the desktop Mac. Press Return to accept each default."
echo "This builds local apps only. No settings will be changed."
host=$(scutil --get LocalHostName).local
iface=$(route -n get default 2>/dev/null | awk '/interface:/{print $2}') || true
ip=$(ipconfig getifaddr "${iface:-en0}" 2>/dev/null || true)
lan=""
if [[ -n "$ip" ]]; then lan="${ip%.*}.0/24"; fi
args=(--host "$host")
read -rp "Build microphone apps? [Y/n] " mic
if [[ "$mic" != [nN] ]]; then
  read -rp "Private IPv4 network (only /24 supported) [$lan]: " choice
  args+=(--lan "${choice:-$lan}")
fi
read -rp "Exact iPad device name (blank skips display): " tablet
if [[ -n "$tablet" ]]; then args+=(--ipad "$tablet"); fi
read -rp "Generate experimental remote login shortcut for $(id -un)? [y/N] " login
if [[ "$login" == [yY] ]]; then args+=(--login "$(id -un)"); fi
if [[ ${#args[@]} -eq 2 ]]; then echo "No components selected."; exit; fi
python3 build.py "${args[@]}"
echo "Built in $PWD/build. See README.md for installation and pairing."
open build
