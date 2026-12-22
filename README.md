# Studio Roam

**One menu bar app for a desktop Mac, a MacBook and an iPad.**

Use a nearby MacBook as an on-demand microphone, reconnect a trusted iPad as your desktop display, and open the other Mac’s screen. Install the same app on both Macs. No app goes on the iPad.

[Download the macOS preview](https://github.com/D0nRik0/studio-roam/releases/download/v0.4.2/Studio-Roam.dmg) · [Release notes and checksum](https://github.com/D0nRik0/studio-roam/releases/tag/v0.4.2)

## Start here

1. **Install** on each Mac you’ll use. Open the disk image, open Studio Roam and click **Install on this Mac**. The app copies itself into your home Applications folder and reopens. Eject the disk image. You can also drag the app to Applications in Finder. Requires macOS 14.2 or later on Apple silicon or Intel.
2. **Choose your Mac.** Pick **Desktop Mac** where you work and **Companion Mac** on the laptop. Allow local network access when prompted.
3. **Choose a feature.** Follow **Microphone** for audio, **iPad display** for Sidecar, or **Remote control** for Screen Sharing. For just an iPad screen, you only need the desktop Mac. Skip the audio driver and pairing.

Reopen setup from the two-display icon in the menu bar. Enable **Open at login** after testing.

**Preview security** · This build is ad hoc signed and has not been notarized by Apple. Gatekeeper may block the download. See [Apple’s safety guidance](https://support.apple.com/en-us/102445) or build from reviewed source. Keep system protections enabled.

**Upgrading from separate helpers?** Your previous mic pairing does not transfer. For a temporary test with the original helpers, choose **Pause previous mic for a test** on the companion and then the desktop when prompted. Use **Restore previous mic** on each to return to them. Disarm and quit both old mic helpers before arming the new one. Remove their login items. Keep a recovery screen or Screen Sharing session ready before retiring an old iPad helper. Studio Roam defers display control while it detects the previous helper.

## Speak into the MacBook

1. On the desktop, click **Install BlackHole 2ch** if prompted. Studio Roam fetches the official [BlackHole 2ch](https://existential.audio/blackhole/) installer from Existential Audio over HTTPS and checks its SHA-256 and macOS installer assessment. Finish in Apple Installer with an administrator password, restart with a backup screen available, then reopen Studio Roam. Click **Use BlackHole 2ch** if prompted. Keep speakers or headphones as output. Choose **Allow microphone access** on the desktop for the virtual audio device.
2. Click **Copy invite** on the desktop, then **Paste invite** on the companion using Universal Clipboard or another trusted private clipboard transfer. Check the desktop name. Choose **Enable microphone** and allow access.
3. On the desktop, click **Test mic · 10 seconds** and speak near the laptop. The meter checks incoming sound without saving it. Then try your preferred desktop app to verify its input.

Only desktop microphone setup needs the driver. The disk image does not redistribute it. The download needs internet access. If verification fails, check for an app update before retrying.

If Universal Clipboard fails during a trusted Screen Sharing session, enable **Edit → Use Shared Clipboard**, copy the invite again, then select **Edit → Send Clipboard**. Paste in Studio Roam and restore your previous clipboard setting.

Keep the invite private. The desktop tries to clear its unchanged clipboard after two minutes. That does not invalidate a copied invite. If it was exposed, choose **Reset pairing** under **Connection options**.

| Menu status | What to expect |
| --- | --- |
| Off | The receiver or sender is disabled, or the companion needs an invite. |
| Waiting | Check both Macs are awake and on the same route. Check BlackHole on the desktop. |
| Ready | Paired and idle. Start recording in a desktop app. |
| Live | The mic is streaming. Stop recording and verify that Ready returns. |

Any desktop app opening BlackHole for input can trigger an armed sender. Some apps keep the input open while muted. **Turn off mic** on the companion stops capture. Arming persists across launches. The two Apple speech services that held input open in testing are ignored by default. Choose **Allow Apple Dictation for 60 seconds** on the desktop for Apple keyboard dictation. It can start transmission immediately. You can end this exception early.

## Use the iPad and pointer

First verify [Sidecar](https://support.apple.com/en-us/102597) manually. Unlock the iPad, connect over USB, trust the desktop, then select its name in **iPad display**. Selection starts a connection and enables automatic retry. You can also click **Connect** for a wireless attempt. Turning off **Auto** stops retries and leaves the current display in place.

The experimental helper uses private Apple APIs. It can change display mirroring and creates a 1366 × 1024 HiDPI companion for monitor-free use. USB detection does not establish the transport Sidecar chose. Keep a backup screen for your first test and before quitting. OS updates may affect compatibility. Sidecar starts after desktop login.

Configure [Universal Control](https://support.apple.com/en-us/102459) on both Macs. If the pointer stutters, **Refresh pointer** restarts the local Universal Control process, briefly interrupting shared keyboard and pointer input. Push the pointer across the screen edge to reconnect.

## Reach your desktop

- **Remote control** lists nearby Macs advertising Screen Sharing. Choose a Mac, or use **Enter an address** and click **Connect**. Enable [Screen Sharing](https://support.apple.com/guide/mac-help/mh11848/mac) only on Macs you intend to control, restricted to your account.
- **Open desktop** on the companion uses the invitation. On the local route, if Screen Sharing is unavailable and the invite includes the desktop’s SSH public host key, Studio Roam attempts a pinned SSH login before opening Screen Sharing. Enable Remote Login before copying the invite if you need this option. Authentication stays in local prompts. Screen Sharing may ask again.
- **FileVault** remains enabled. [Remote unlock](https://support.apple.com/guide/security/managing-filevault-sec8447f5049/web) requires Apple silicon, macOS 26 or later and a supported startup network. Verify the full restart on your own hardware before relying on it. Do not accept an unexpected password prompt.
- **Tailscale** is optional. Connect both Macs to your own tailnet, copy a new invite with Tailscale running, then choose Tailscale under **Microphone → Connection options** on both Macs. The preview looks for a tunnel interface with a 100.64.0.0/10 IPv4 address. Other VPNs with similar addresses can interfere. This route supports mic audio and Screen Sharing after startup. It does not run during FileVault preboot or extend the range of Sidecar or Universal Control.

## Privacy and testing

The private invite contains a reusable audio pairing secret, local hostname, short account name, optional tunnel IP and optional SSH public key. Never include it in chat, screenshots or bug reports. Audio is 48 kHz mono PCM over paired TLS on TCP 49874. The app handles one peer at a time. It stores a pairing key in a user-only file under `~/Library/Application Support/StudioRoam/` and connection preferences in user defaults. It does not record audio to disk. Receiving apps control their own recordings. No router port forwarding is needed.

The separate prototypes were used for real dictation, iPad display and remote desktop sessions. The unified preview was built and checked on Apple silicon. Automated checks cover guided setup, signal and silence detection, pairing validation, synthetic audio frames, timeout handling and packaging. A two-Mac test confirmed pairing and incoming audio levels. A desktop app test stalled while macOS waited for microphone permission. The updated permission step and background playback changes need a complete retest before deployment. Fresh driver installation, Intel execution, Tailscale away from home, cable handoff and a full FileVault restart with the unified app need further testing.

## Build and verify

With Xcode or recent macOS command line tools, double-click **Setup.command** to build a local disk image or run the commands below. Quit the unified app first if it is running. The optional route checks open a temporary listener and exchange synthetic data on one Mac. They never open the mic.

```sh
./test.sh --package
./test.sh --driver  # online package verification only, no installation
./script/check_routes.sh --tailscale  # omit --tailscale for LAN only
./script/build_and_run.sh --verify
```

To remove, disarm the companion, disable Open at login, select a different input, connect a recovery display, quit both copies and remove the apps. Delete pairing files separately. BlackHole and Tailscale are independent installations.

## Related projects

[auto-ipad-sidecar](https://github.com/koonweee/auto-ipad-sidecar) and [Maccar](https://github.com/vidokun/Maccar) explore monitor-free Sidecar. [MicBridge](https://github.com/iecht/micbridge) shares a MacBook microphone on demand. [fv-ssh-unlock](https://github.com/shoon/fv-ssh-unlock) handles remote FileVault unlocking.
