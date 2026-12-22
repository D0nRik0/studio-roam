import AVFoundation
import AppKit
import CoreAudio
import ServiceManagement
import SwiftUI

extension Bridge {
  @objc func openWindow() {
    if window == nil {
      let w = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 530, height: 650),
        styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered,
        defer: false)
      w.delegate = self
      w.title = "Studio Roam"
      w.titlebarAppearsTransparent = true
      w.titleVisibility = .hidden
      w.isMovableByWindowBackground = true
      w.isReleasedWhenClosed = false
      w.contentView = NSHostingView(rootView: Dashboard(model: self))
      w.center()
      window = w
    }
    NSApp.activate(ignoringOtherApps: true)
    window?.makeKeyAndOrderFront(nil)
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    openWindow()
    return true
  }
  func loadRole() {
    copied = false
    result = ""
    link.studio = studio
    active = false
    key = nil
    retry = 0
    hint = ""
    arm.isHidden = role.isEmpty
    dictate.isHidden = !studio
    if role.isEmpty {
      status.title = "Choose a role to begin"
      return
    }
    key = try? Data(contentsOf: keyPath)
    if key?.count != 24 { key = nil }
    if studio && key == nil {
      do { try save(Data((0..<24).map { _ in UInt8.random(in: 0...255) })) } catch {
        hint = "Could not save pairing key"
      }
    }
    active =
      key != nil
      && (studio
        ? !prefs.bool(forKey: "ReceiverOff")
        : !legacyMic && prefs.bool(forKey: "Armed")
          && AVCaptureDevice.authorizationStatus(for: .audio) == .authorized)
    tick()
  }
  func choose(_ value: String) {
    if busy || asked { return }
    if roamCompanion() {
      alert(
        "Display in use",
        "Attach a backup screen and restart Studio Roam with iPad reconnection off before changing roles."
      )
      return
    }
    if !role.isEmpty {
      let wasOff = prefs.bool(forKey: "ReceiverOff")
      disarm()
      prefs.set(wasOff, forKey: "ReceiverOff")
      prefs.set(false, forKey: "tailMode")
      discovery.stop()
    } else {
      discovery.start()
    }
    prefs.set(value, forKey: "role")
    role = value
    loadRole()
    refresh()
  }
  @MainActor func installDriver() {
    guard studio, !fetchingDriver, device("BlackHole 2ch") == nil else { return }
    fetchingDriver = true
    driverNote = ""
    Task {
      defer { fetchingDriver = false }
      do {
        let file = try await DriverPackage.fetch()
        guard studio, device("BlackHole 2ch") == nil, window?.isVisible == true else {
          try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
          return
        }
        let installer = URL(fileURLWithPath: "/System/Library/CoreServices/Installer.app")
        _ = try await NSWorkspace.shared.open(
          [file], withApplicationAt: installer, configuration: .init())
        driverNote = "Finish in Installer. After restarting, reopen Studio Roam to continue."
      } catch is DriverPackage.Failure {
        driverNote =
          "The package failed verification. Nothing was installed. Check for a Studio Roam update."
      } catch {
        driverNote = "Couldn’t open the installer. Check your internet connection and try again."
      }
    }
  }
  func authorizeDesktopAudio() {
    guard studio, installed, !asked else { return }
    asked = true
    AVCaptureDevice.requestAccess(for: .audio) { [weak self] _ in
      DispatchQueue.main.async {
        self?.asked = false
        self?.refresh()
      }
    }
  }
  func refresh() {
    guard !role.isEmpty else { return }
    let permission = AVCaptureDevice.authorizationStatus(for: .audio)
    if authorized != (permission == .authorized) { authorized = permission == .authorized }
    let blocked = permission == .denied || permission == .restricted
    if denied != blocked { denied = blocked }
    let found = discovery.hosts
    if nearby != found { nearby = found }
    if studio {
      let id = device("BlackHole 2ch")
      let chosen = id != nil && ids(system, kAudioHardwarePropertyDefaultInputDevice).first == id
      if installed != (id != nil) { installed = id != nil }
      if selected != chosen { selected = chosen }
      let tablets = roamTablets()
      if tablets != pads { pads = tablets }
      let tablet = prefs.string(forKey: "tablet") ?? ""
      if legacyDisplay {
        padState = "Existing display helper is running"
      } else if !tablet.isEmpty && prefs.bool(forKey: "padAuto") {
        padState = roamTick(tablet, false)
      } else {
        padState = roamUSB() ? "USB connected" : "Waiting for iPad"
      }
    }
  }
  func usePad(_ name: String) {
    guard !legacyDisplay, !name.isEmpty else { return }
    prefs.set(name, forKey: "tablet")
    prefs.set(true, forKey: "padAuto")
    padState = roamTick(name, true)
  }
  func copyInvite() {
    guard let key else { return }
    let invite = Invite.make(key)
    guard Invite.parse(invite.text) != nil else {
      hint = "Check your Mac’s local hostname in Sharing."
      return
    }
    let pb = NSPasteboard.general
    pb.clearContents()
    pb.setString(invite.text, forType: .string)
    let n = pb.changeCount
    DispatchQueue.main.asyncAfter(deadline: .now() + 120) {
      if pb.changeCount == n {
        pb.clearContents()
        self.copied = false
      }
    }
    copied = true
    hint = ""
  }
  func pasteInvite() {
    guard let t = NSPasteboard.general.string(forType: .string),
      let i = Invite.parse(t.trimmingCharacters(in: .whitespacesAndNewlines))
    else {
      hint = "Copy an invite from the desktop Mac first."
      return
    }
    let a = NSAlert()
    a.messageText = "Pair with " + i.host + "?"
    a.informativeText =
      "Only accept an invite you copied yourself from the desktop Mac. This saves its address and pairing key. Microphone access stays off until you enable it."
    a.addButton(withTitle: "Pair")
    a.addButton(withTitle: "Cancel")
    guard a.runModal() == .alertFirstButtonReturn else { return }
    disarm()
    do { try save(i.secret) } catch {
      hint = "Could not save invite"
      return
    }
    prefs.set(i.host, forKey: "peerHost")
    prefs.set(i.user, forKey: "peerUser")
    prefs.set(i.publicKey, forKey: "peerKey")
    prefs.set(i.tail, forKey: "peerTail")
    prefs.set(false, forKey: "tailMode")
    hint = ""
    tick()
  }
  func setRoute(_ tail: Bool) {
    if tail
      && (homeIP(true) == nil || (!studio && (prefs.string(forKey: "peerTail") ?? "").isEmpty))
    {
      hint = "Connect Tailscale on both Macs, then copy a fresh invite."
      return
    }
    stopAudio()
    link.close()
    prefs.set(tail, forKey: "tailMode")
    retry = 0
    hint = ""
    tick()
  }
  @objc func refreshPointer() {
    let id = "com.apple.universalcontrol"
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else {
      alert(
        "Universal Control unavailable", "Open Displays → Advanced to check your configuration.")
      return
    }
    let running = NSRunningApplication.runningApplications(withBundleIdentifier: id)
    for instance in running { instance.terminate() }
    hint = "Refreshing Universal Control…"
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
      for instance in running where !instance.isTerminated { instance.forceTerminate() }
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
        if NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty {
          let config = NSWorkspace.OpenConfiguration()
          config.activates = false
          NSWorkspace.shared.openApplication(at: url, configuration: config) { _, error in
            self.hint =
              error?.localizedDescription ?? "Move the pointer across the edge to reconnect."
          }
        } else {
          self.hint = "Move the pointer across the edge to reconnect."
        }
      }
    }
  }
  func share(_ host: String) {
    guard validHost(host), let url = URL(string: "vnc://" + host) else {
      hint = "Choose a valid Mac address."
      return
    }
    NSWorkspace.shared.open(url)
  }
  func connect() {
    let host = prefs.string(forKey: tailMode ? "peerTail" : "peerHost") ?? ""
    guard validHost(host), !busy else { return }
    let pub = prefs.string(forKey: "peerKey") ?? ""
    let user = prefs.string(forKey: "peerUser") ?? ""
    guard !tailMode, !pub.isEmpty else {
      share(host)
      return
    }
    guard
      Invite.parse(
        Invite(host: host, user: user, publicKey: pub, tail: "", secret: Data(count: 24)).text)
        != nil,
      let url = Bundle.main.url(forResource: "connect.zsh", withExtension: "in"),
      let body = try? String(contentsOf: url, encoding: .utf8)
    else {
      hint = "Copy a new invite to enable login."
      return
    }
    let script = body.replacingOccurrences(of: "__HOST__", with: host).replacingOccurrences(
      of: "__USER__", with: user
    ).replacingOccurrences(of: "__KNOWN_HOST__", with: host.lowercased() + " ssh-ed25519 " + pub)
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/zsh")
    p.arguments = ["-f", "-c", script]
    p.standardInput = FileHandle.nullDevice
    p.terminationHandler = { proc in
      DispatchQueue.main.async {
        self.busy = false
        self.hint =
          proc.terminationStatus == 0
          ? "Login helper finished." : "Couldn’t reach the desktop. Check Sharing and your network."
      }
    }
    do {
      try p.run()
      busy = true
      hint = "Waiting for the desktop. Allow up to two minutes."
    } catch { hint = error.localizedDescription }
  }
}

extension Bridge {
  var fromImage: Bool {
    let url = Bundle.main.bundleURL
    return url.path.hasPrefix("/Volumes/") || url.path.contains("/AppTranslocation/")
  }
  @MainActor func installCopy() {
    let fm = FileManager.default
    let folder = fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
    let target = folder.appendingPathComponent("Studio Roam.app")
    guard fromImage, !busy, !streaming, !check.running, !roamCompanion() else { return }
    guard !fm.fileExists(atPath: target.path) else {
      alert(
        "Studio Roam is already installed",
        "Quit and open the copy in your Applications folder. To upgrade, replace it in Finder first."
      )
      return
    }
    do {
      try fm.createDirectory(at: folder, withIntermediateDirectories: true)
      try fm.copyItem(at: Bundle.main.bundleURL, to: target)
      let config = NSWorkspace.OpenConfiguration()
      config.createsNewApplicationInstance = true
      busy = true
      Task { @MainActor in
        defer { busy = false }
        if let app = try? await NSWorkspace.shared.openApplication(
          at: target, configuration: config),
          app.processIdentifier != ProcessInfo.processInfo.processIdentifier
        {
          quit()
        } else {
          alert(
            "Copied to Applications", "Quit and open Studio Roam in your home Applications folder.")
        }
      }
    } catch { alert("Couldn’t install Studio Roam", error.localizedDescription) }
  }

  var earlierMic: NSRunningApplication? {
    let roleID = studio ? "receiver" : "sender"
    return NSWorkspace.shared.runningApplications.first {
      $0.bundleIdentifier == "local.friday.voice." + roleID
        && $0.executableURL?.lastPathComponent == "FridayMic"
    }
  }
  func pauseOldMic() {
    guard !streaming, !check.running, let app = earlierMic, let url = app.bundleURL else { return }
    if app.terminate() {
      previousMic = url
      hint = "Previous mic paused. Restore it here or quit Studio Roam when finished."
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.objectWillChange.send() }
    } else {
      hint = "Quit the previous mic app before continuing."
    }
  }
  func restoreOldMic() {
    guard let url = previousMic else { return }
    disarm()
    if NSWorkspace.shared.open(url) {
      previousMic = nil
      hint = "Previous mic reopened. Studio Roam audio is off."
    } else {
      hint = "Reopen the previous mic app in Applications."
    }
  }
  func applicationWillTerminate(_ notification: Notification) { restoreOldMic() }
}
