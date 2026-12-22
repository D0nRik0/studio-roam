#!/usr/bin/env python3
"""Build locally configured macOS apps. All device-specific values stay in build/."""
import argparse
import base64
import ipaddress
import os
from pathlib import Path
import plistlib
import re
import subprocess
import uuid

ROOT = Path(__file__).resolve().parent
OUT = ROOT / "build"


def run(*args):
    subprocess.run(args, check=True, cwd=ROOT)


def bundle(name, role, **values):
    app = OUT / (name + ".app")
    binary = app / "Contents/MacOS" / role
    binary.parent.mkdir(parents=True, exist_ok=True)
    info = dict(CFBundleName=name, CFBundleExecutable=role,
                CFBundleIdentifier="local.studioroam." + role.lower(),
                CFBundleVersion="1", CFBundleShortVersionString="0.1.0",
                LSMinimumSystemVersion="14.2", LSUIElement=True,
                CFBundlePackageType="APPL", **values)
    (app / "Contents/Info.plist").write_bytes(plistlib.dumps(info))
    return app, binary


def sign(app):
    run("codesign", "--force", "-s", "-", app)
    run("codesign", "--verify", "--strict", app)


def microphone(host, network):
    net = ipaddress.IPv4Network(network)
    if net.prefixlen != 24 or not any(net.subnet_of(ipaddress.IPv4Network(n)) for n in
                                      ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")):
        raise ValueError("Use a private IPv4 /24 LAN")
    for role in ("Receiver", "Sender"):
        info = dict(StudioHost=host, LANPrefix=str(net.network_address)[:-1],
                    NSLocalNetworkUsageDescription="Connect the paired Macs for microphone audio.")
        flags = []
        if role == "Sender":
            info["NSMicrophoneUsageDescription"] = "Send audio when armed and requested by your paired Mac."
        else:
            flags = ["-D", "STUDIO"]
        app, binary = bundle("Roam Mic " + role, role, **info)
        slices = []
        for cpu in ("arm64", "x86_64"):
            target = OUT / (role + "-" + cpu)
            run("swiftc", "-swift-version", "5", "-O", "-target", cpu + "-apple-macosx14.2",
                *flags, "mic/Audio.swift", "mic/Link.swift", "mic/App.swift", "-o", target)
            slices.append(target)
        run("lipo", "-create", *slices, "-output", binary)
        sign(app)


def display(tablet):
    app, binary = bundle("Roam Display", "Display", TabletName=tablet)
    run("clang", "-fobjc-arc", "-framework", "IOKit", "-framework", "Cocoa",
        "display/main.m", "-o", binary)
    sign(app)


def login(host, user, key):
    if not re.fullmatch(r"[a-zA-Z_][a-zA-Z0-9_.-]{0,63}", user):
        raise ValueError("Use the Mac account short name")
    parts = key.read_text().split()
    if len(parts) < 2 or parts[0] != "ssh-ed25519" or len(base64.b64decode(parts[1], validate=True)) != 51:
        raise ValueError("Expected the Studio's public Ed25519 SSH host key")
    script = (ROOT / "login/connect.zsh.in").read_text()
    script = script.replace("__HOST__", host).replace("__USER__", user)
    script = script.replace("__KNOWN_HOST__", host.lower() + " ssh-ed25519 " + parts[1])
    params = dict(Script=script, Shell="/bin/zsh", InputMode=0, UUID=str(uuid.uuid4()).upper())
    action = dict(WFWorkflowActionIdentifier="is.workflow.actions.runshellscript",
                  WFWorkflowActionParameters=params)
    workflow = dict(WFWorkflowName="Studio Login", WFWorkflowActions=[action],
                    WFWorkflowIcon=dict(WFWorkflowIconStartColor=463140863, WFWorkflowIconGlyphNumber=59511),
                    WFWorkflowTypes=["MenuBar"], WFWorkflowInputContentItemClasses=[],
                    WFWorkflowOutputContentItemClasses=[], WFWorkflowMinimumClientVersion=900,
                    WFWorkflowClientVersion="2600")
    (OUT / "Studio Screen.inetloc").write_bytes(plistlib.dumps(dict(URL="vnc://" + host)))
    unsigned = OUT / "unsigned.shortcut"
    unsigned.write_bytes(plistlib.dumps(workflow, fmt=plistlib.FMT_BINARY))
    run("shortcuts", "sign", "-m", "anyone", "-i", unsigned, "-o", OUT / "Studio Login.shortcut")


if __name__ == "__main__":
    os.umask(0o077)
    parser = argparse.ArgumentParser()
    parser.add_argument("--host", help="Studio Bonjour name ending in .local")
    parser.add_argument("--lan", help="Build mic apps for this private /24")
    parser.add_argument("--ipad", help="Build display app for this iPad name")
    parser.add_argument("--login", help="Build optional shortcut for this account")
    parser.add_argument("--public-key", type=Path, default=Path("/etc/ssh/ssh_host_ed25519_key.pub"))
    args = parser.parse_args()
    if not (args.lan or args.ipad or args.login):
        parser.error("Choose --lan, --ipad or --login")
    if (args.lan or args.login) and not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9-]{0,62}\.local", args.host or ""):
        parser.error("Specify --host with the Studio's .local name")
    OUT.mkdir(exist_ok=True)
    if args.lan:
        microphone(args.host, args.lan)
    if args.ipad:
        display(args.ipad)
    if args.login:
        login(args.host, args.login, args.public_key)
