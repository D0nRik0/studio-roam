# Studio Roam

**Use an iPad as your Mac desktop and a nearby MacBook as its microphone.**

Press the mic button in a desktop app. The paired MacBook starts sending its built-in mic when the app opens the virtual input. When the last app releases that input, the mic goes idle. The Mac Studio stays at the desk.

Studio Roam is a collection of small macOS tools. Build just the parts you want.

| Component | Runs on | What it does |
| --- | --- | --- |
| Roam Mic Receiver | Desktop Mac | Watches BlackHole 2ch for recording requests and routes incoming audio to it |
| Roam Mic Sender | MacBook | Sends live audio when armed and requested by the paired receiver |
| Roam Display | Desktop Mac | Reconnects a named iPad after login and creates a companion display for monitor-free Sidecar |
| Studio Login | Second Mac | Experimental Apple Shortcut for FileVault unlock followed by Screen Sharing |

### What has worked so far

The original two-Mac setup supported spoken dictation in a desktop chat, a USB-connected iPad as the primary display after login, and remote access from the MacBook. The public build uses configurable names and separate app identities. Its build and local transport tests have passed. A complete reboot using the shortcut alone and seamless cable-to-wireless handoff still need verification. Keep a recovery display available for your first test.

## Build on the desktop Mac

Use macOS 14.2 or later for the audio tools, Xcode or its command line tools with a recent macOS SDK, and Python 3.9+. For the display tool, first verify [Apple Sidecar](https://support.apple.com/en-us/102597) works manually. The optional FileVault feature needs [Apple silicon and macOS 26 or later](https://support.apple.com/guide/security/managing-filevault-sec8447f5049/web).

1. Clone this repository or download its source ZIP and extract it.
2. Review and double-click **Setup.command** in Finder. It asks which components to build. If you prefer Terminal, run `bash Setup.command` from this directory.
3. Check the suggested network. Both Macs must be on the same trusted private IPv4 /24 network. A VPN may prevent automatic detection. Enter the exact iPad name from Settings → General → About if you want the display helper.
4. Copy the apps you want from **build** into Applications on the appropriate Mac. The MacBook only needs the sender and any desired login files. The apps are locally ad hoc signed and not notarized. Keep macOS security checks enabled.

For a reproducible build, substitute your own Bonjour hostname, network and iPad name. The build never changes sharing permissions or restarts a Mac.

```sh
python3 build.py --host studio.local --lan 192.168.1.0/24 --ipad "My iPad"
```

## Pair the microphone

1. On the desktop, install [BlackHole 2ch](https://github.com/ExistentialAudio/BlackHole) separately. Open **Roam Mic Receiver**. Choose **Studio Mic → Use BlackHole 2ch as default input**. Keep speakers or headphones as your output.
2. Open **Roam Mic Sender** on the MacBook. Allow local networking. Choose **Studio Mic → Show pairing code** on the desktop and enter that private code directly in the sender. Keep it out of chats, screenshots and issue reports.
3. Choose **Book Mic → Arm automatic mic** and grant microphone access on the MacBook. Optionally enable **Open at login** on both Macs. The sender remembers whether you armed it.
4. Check for **Ready**. Open your chat mic on the desktop, wait for **Live**, speak a sentence and verify the transcription. Close the input and check that the mic returns to **Ready**.

**Privacy matters.** Any app that opens BlackHole for input can request the armed mic. In-app mute, audio settings meters and background processes can keep the input open. Use **Book Mic → Disarm and disconnect** to stop transmission. Two Apple speech services are ignored by default because they can keep the input open. For keyboard dictation, choose **Studio Mic → Allow Apple Dictation for 60 seconds**. This can start audio immediately. End the exception early from the same menu.

The helpers send 48 kHz mono PCM over a paired TLS connection on TCP 49872. They do not save audio. The receiving app may record it. Pairing secrets are stored as user-only files under `~/Library/Application Support/StudioRoam/`. Reset pairing on the receiver if the code is exposed. Avoid sharing the generated build directory. Do not forward ports on your router. This version does not route audio over Tailscale.

## Use the iPad

Open **Roam Display** after signing into macOS. Connect a trusted iPad over USB. The menu lets you retry wirelessly or pause reconnection. To start automatically, add Roam Display to **System Settings → General → Login Items**. For shared input, configure [Universal Control](https://support.apple.com/en-us/102459) on both Macs.

The display helper uses private macOS APIs that can change with system updates. It creates a virtual 1366 × 1024 HiDPI companion and can change display mirroring for the session. Any attached iPad triggers discovery, but the Sidecar target is selected by name. USB detection alone cannot tell you which transport Sidecar chose. Keep the helper running while the iPad is your only display. Reattach a monitor before quitting it.

## Optional remote login

Sidecar starts in a signed-in desktop session. A connected USB cable cannot display the FileVault unlock screen. For a planned test, first verify that you can sign in from the second Mac with [Screen Sharing](https://support.apple.com/guide/mac-help/mh11848/mac). Limit access to your account. Remote Login is also needed for the SSH unlock step.

Build on the desktop Mac with `python3 build.py --host studio.local --login shortname`. This reads the local Ed25519 **public** host key and uses Apple's Shortcuts signing service. Review [the shell action](login/connect.zsh.in) before signing. Copy the generated files privately to the second Mac.

- **Studio Screen.inetloc** opens Screen Sharing directly when the disk is unlocked.
- **Studio Login.shortcut** checks Screen Sharing first. If unavailable, it attempts SSH with a pinned host key and a hidden password prompt, then waits for Screen Sharing. Shortcuts may require permission to run scripts. A separate desktop login may be necessary. Cancel if the destination is unexpected.

This workflow needs a reachable local network during startup. A different preboot host key or unavailable Bonjour name can prevent connection. Verify identity independently and never disable host checking. Keep FileVault enabled. This is an experimental recovery aid, not a guaranteed way into an unattended machine.

## Test and remove

Run `./test.sh` in a **fresh checkout** on macOS. It builds sample apps in build/, checks shell syntax, exercises the loopback link with synthetic data, and runs a read-only USB probe. A rejected test pairing is expected. The test uses TCP 49873 and does not open the microphone. Rebuild with your actual settings before installing.

To remove, disarm the sender, disable login items, select a different input, reconnect a physical display, quit the helpers and remove the apps. Remove the imported shortcut and any pairing files separately. BlackHole is managed independently.

## Related projects

[auto-ipad-sidecar](https://github.com/koonweee/auto-ipad-sidecar) and [Maccar](https://github.com/vidokun/Maccar) explore monitor-free Sidecar. [MicBridge](https://github.com/iecht/micbridge) shares a MacBook microphone on demand. [fv-ssh-unlock](https://github.com/shoon/fv-ssh-unlock) handles remote FileVault unlock. Studio Roam combines these use cases in one setup.
