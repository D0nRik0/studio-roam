import AVFoundation
import AppKit
import ServiceManagement

#if STUDIO
  let studio = true
#else
  let studio = false
#endif

@main final class Bridge: NSObject, NSApplicationDelegate {
  let link = Link(studio)
  let capture = Capture(), player = Player()
  let menu = NSMenu()
  let status = NSMenuItem()
  let arm = NSMenuItem()
  let login = NSMenuItem()
  let dictate = NSMenuItem()
  var dictationUntil = 0.0
  @objc func toggleDictation() {
    guard studio, active, link.ready else { return }
    dictationUntil = dictationUntil > link.now ? 0 : link.now + 60
    tick()
  }
  var item: NSStatusItem!
  var key: Data?
  var active = false, streaming = false, asked = false, remoteLive = false
  var deviceID: UInt32?
  var retry = 0.0
  var currentIP: String?
  var lastRequest = 0.0
  var keyPath: URL {
    FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
      "Library/Application Support/StudioRoam/" + (studio ? "studio" : "sender") + ".key")
  }
  static func main() {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let mainMenu = NSMenu()
    let menuItem = NSMenuItem()
    mainMenu.addItem(menuItem)
    let edit = NSMenu(title: "Edit")
    edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    edit.addItem(
      withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
    menuItem.submenu = edit
    app.mainMenu = mainMenu
    let bridge = Bridge()
    app.delegate = bridge
    withExtendedLifetime(bridge) { app.run() }
  }
  func button(_ title: String, _ action: Selector, _ entry: NSMenuItem = NSMenuItem()) {
    entry.title = title
    entry.target = self
    entry.action = action
    menu.addItem(entry)
  }
  func save(_ k: Data) throws {
    let dir = keyPath.deletingLastPathComponent()
    try FileManager.default.createDirectory(
      at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    try k.write(to: keyPath, options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: keyPath.path)
    key = k
  }
  func applicationDidFinishLaunching(_ note: Notification) {
    item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    item.menu = menu
    menu.addItem(status)
    menu.addItem(.separator())
    button("", #selector(toggle), arm)
    if studio {
      button("Allow Apple Dictation for 60 seconds", #selector(toggleDictation), dictate)
      menu.autoenablesItems = false
      status.isEnabled = false
    }
    if studio { button("Use BlackHole 2ch as default input", #selector(selectMic)) }
    button(studio ? "Show pairing code…" : "Pair with Studio…", #selector(pair))
    if studio { button("Reset pairing…", #selector(reset)) }
    button("Open at login", #selector(atLogin), login)
    login.state = SMAppService.mainApp.status == .enabled ? .on : .off
    menu.addItem(.separator())
    button("Quit", #selector(quit))
    link.onData = { [weak self] data in self?.receive(data) }
    link.onClose = { [weak self] in
      self?.dictationUntil = 0
      self?.stopAudio()
      self?.retry = ProcessInfo.processInfo.systemUptime + 2
    }
    key = try? Data(contentsOf: keyPath)
    if key?.count != 24 { key = nil }
    if studio && key == nil { try? save(Data((0..<24).map { _ in UInt8.random(in: 0...255) })) }
    active =
      key != nil
      && ((studio && !UserDefaults.standard.bool(forKey: "ReceiverOff"))
        || (UserDefaults.standard.bool(forKey: "Armed")
          && AVCaptureDevice.authorizationStatus(for: .audio) == .authorized))
    tick()
    let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in self?.tick() }
    RunLoop.main.add(timer, forMode: .common)
    if !studio && key == nil { DispatchQueue.main.async { self.pair() } }
  }
  func show(_ text: String) {
    let name = studio ? "Studio" : "Book"
    let label =
      streaming
      ? (studio && !remoteLive ? "Connecting…" : "🔴 Live")
      : (active ? (link.ready ? "Ready" : "Waiting") : "Off")
    let title = "\(name) Mic · \(label)"
    if item.button?.title != title { item.button?.title = title }
    if status.title != text {
      status.title = text
      item.button?.toolTip = text
    }
    arm.title =
      active ? "Disarm and disconnect" : (studio ? "Enable receiver" : "Arm automatic mic")
  }
  func stopAudio() {
    streaming = false
    remoteLive = false
    capture.stop()
    player.stop()
  }
  func tick() {
    link.poll()
    if studio {
      if !active || !link.ready { dictationUntil = 0 }
      dictate.isEnabled = active && link.ready
      dictate.title =
        dictationUntil > link.now
        ? "Stop Apple Dictation access" : "Allow Apple Dictation for 60 seconds"
    }
    guard let key else {
      show("Pair the two Macs first")
      return
    }
    guard active else {
      show("Automatic mic disabled")
      return
    }
    if !studio && AVCaptureDevice.authorizationStatus(for: .audio) != .authorized {
      disarm()
      show("Microphone permission required")
      return
    }
    let ip = homeIP()
    if ip != currentIP {
      currentIP = ip
      link.close()
      retry = 0
    }
    guard ip != nil else {
      show("Waiting for home Wi-Fi")
      return
    }
    if link.now >= retry && (studio ? link.server == nil : link.peer == nil) {
      retry = link.now + 3
      try? link.open(key)
    }
    if studio {
      guard let id = device("BlackHole 2ch") else {
        stopAudio()
        link.send(Data([0]))
        show("Install BlackHole 2ch on the Studio")
        return
      }
      if deviceID != id {
        stopAudio()
        deviceID = id
      }
      guard link.ready else {
        show("Waiting for paired MacBook")
        return
      }
      let wanted = demand(id, includeDictation: dictationUntil > link.now)
      if wanted && !streaming {
        do {
          try player.start(id)
          streaming = true
        } catch {
          stopAudio()
          link.send(Data([0]))
          show("Audio output error — check BlackHole")
          return
        }
      } else if !wanted && streaming {
        stopAudio()
      }
      link.send(Data([streaming ? 1 : 0]))
      if streaming {
        show(remoteLive ? "Receiving MacBook audio" : "Waiting for MacBook audio")
      } else {
        show("Paired · Waiting for a microphone request")
      }
    } else {
      if streaming && (link.now - lastRequest > 1.25 || device("builtin") != deviceID) {
        stopAudio()
      }
      if link.ready { link.send(Data([2])) }
      show(
        streaming
          ? "Built-in microphone is transmitting"
          : (link.ready ? "Armed · Microphone off" : "Waiting for Studio · Microphone off"))
    }
  }
  func receive(_ data: Data) {
    if studio {
      guard streaming, data.count > 1 else { return }
      do {
        try player.play(data)
        remoteLive = true
      } catch {
        stopAudio()
        link.drop()
      }
    } else {
      guard active, data == Data([1]) else {
        stopAudio()
        return
      }
      lastRequest = link.now
      guard !streaming else { return }
      guard let mic = device("builtin"),
        AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
      else { return }
      deviceID = mic
      do {
        try capture.start(mic) { [weak self] samples in
          guard let self, self.active, self.streaming, self.link.ready,
            self.link.now - self.lastRequest < 1.25
          else { return }
          self.link.send(samples)
        }
        streaming = true
        show("Built-in microphone is transmitting")
      } catch {
        disarm()
        alert("Microphone unavailable", error.localizedDescription)
      }
    }
  }
  func disarm() {
    if studio { UserDefaults.standard.set(true, forKey: "ReceiverOff") }
    active = false
    stopAudio()
    link.close()
    UserDefaults.standard.set(false, forKey: "Armed")
    tick()
  }
  @objc func toggle() {
    if active {
      disarm()
      return
    }
    guard key != nil else {
      pair()
      return
    }
    if studio {
      UserDefaults.standard.set(false, forKey: "ReceiverOff")
      active = true
      tick()
      return
    }
    guard !asked else { return }
    if AVCaptureDevice.authorizationStatus(for: .audio) == .denied {
      alert(
        "Microphone access is off",
        "Allow Roam Mic Sender in System Settings → Privacy & Security → Microphone.")
      return
    }
    let a = NSAlert()
    a.messageText = "Arm the MacBook microphone?"
    a.informativeText =
      "Any app using BlackHole 2ch on your paired Studio can activate this microphone, even while muted. A red Live indicator appears during transmission. Disarm here to stop. Arming is remembered on relaunch."
    a.addButton(withTitle: "Arm")
    a.addButton(withTitle: "Cancel")
    guard a.runModal() == .alertFirstButtonReturn else { return }
    asked = true
    AVCaptureDevice.requestAccess(for: .audio) { allowed in
      DispatchQueue.main.async {
        self.asked = false
        self.active = allowed
        UserDefaults.standard.set(allowed, forKey: "Armed")
        self.tick()
      }
    }
  }
  func alert(_ title: String, _ message: String) {
    NSApp.activate(ignoringOtherApps: true)
    let a = NSAlert()
    a.messageText = title
    a.informativeText = message
    a.runModal()
  }
  @objc func pair() {
    NSApp.activate(ignoringOtherApps: true)
    if studio {
      guard let key else { return }
      let a = NSAlert()
      a.messageText = "Pair your MacBook"
      a.informativeText =
        "Paste this private code into Roam Mic Sender on your MacBook. Keep it private.\n\n"
        + key.base64EncodedString()
      a.addButton(withTitle: "Copy code")
      a.addButton(withTitle: "Close")
      if a.runModal() == .alertFirstButtonReturn {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(key.base64EncodedString(), forType: .string)
      }
    } else {
      disarm()
      let a = NSAlert()
      a.messageText = "Pair with your Mac Studio"
      a.informativeText =
        "Paste the private code from Studio Mic → Show pairing code. Then choose Arm automatic mic from the Book Mic menu."
      let t = NSTextField(frame: NSRect(x: 0, y: 0, width: 350, height: 28))
      t.placeholderString = "Pairing code"
      a.accessoryView = t
      a.window.initialFirstResponder = t
      a.addButton(withTitle: "Pair")
      a.addButton(withTitle: "Cancel")
      guard a.runModal() == .alertFirstButtonReturn else { return }
      guard
        let k = Data(base64Encoded: t.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)),
        k.count == 24
      else {
        alert("Check the pairing code", "Use the entire code from the Studio menu.")
        return
      }
      do {
        try save(k)
        tick()
      } catch { alert("Cannot save pairing", error.localizedDescription) }
    }
  }
  @objc func reset() {
    let a = NSAlert()
    a.messageText = "Disconnect the MacBook and change the code?"
    a.addButton(withTitle: "Reset")
    a.addButton(withTitle: "Cancel")
    if a.runModal() == .alertFirstButtonReturn {
      disarm()
      do {
        try save(Data((0..<24).map { _ in UInt8.random(in: 0...255) }))
        UserDefaults.standard.set(false, forKey: "ReceiverOff")
        active = true
        tick()
      } catch { alert("Reset failed", error.localizedDescription) }
    }
  }
  @objc func selectMic() {
    guard let id = device("BlackHole 2ch"), defaultMic(id) else {
      alert("Input unavailable", "Install BlackHole 2ch on the Studio and reopen the receiver.")
      return
    }
    alert(
      "Default input changed",
      "Apps using the system microphone can now request MacBook audio. Keep your speakers as the output."
    )
  }
  @objc func atLogin() {
    do {
      if SMAppService.mainApp.status == .enabled {
        try SMAppService.mainApp.unregister()
      } else {
        try SMAppService.mainApp.register()
      }
      login.state = SMAppService.mainApp.status == .enabled ? .on : .off
      if SMAppService.mainApp.status == .requiresApproval {
        SMAppService.openSystemSettingsLoginItems()
      }
    } catch { alert("Login item", error.localizedDescription) }
  }
  @objc func quit() {
    link.close()
    NSApp.terminate(nil)
  }
}
