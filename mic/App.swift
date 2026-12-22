import AVFoundation
import AppKit
import CoreAudio
import ServiceManagement
import SwiftUI

var studio: Bool { prefs.string(forKey: "role") == "studio" }
@main final class Bridge: NSObject, NSApplicationDelegate, NSWindowDelegate, ObservableObject {
  @Published var role = prefs.string(forKey: "role") ?? ""
  @Published var micState = "Off"
  @Published var micDetail = "Select a role"
  @Published var padState = "Choose your iPad"
  @Published var nearby: [String] = []
  @Published var pads: [String] = []
  @Published var fetchingDriver = false
  @Published var driverNote = ""
  @Published var previousMic: URL?
  @Published var installed = false
  @Published var selected = false
  @Published var busy = false
  @Published var hint = ""
  @Published var autoLogin = false
  var window: NSWindow?
  let discovery = Nearby()
  var legacyDisplay: Bool {
    NSWorkspace.shared.runningApplications.contains {
      $0.executableURL?.lastPathComponent == "iPadScreen"
        || $0.bundleIdentifier == "local.studioroam.display"
    }
  }
  var legacyMic: Bool {
    NSWorkspace.shared.runningApplications.contains {
      $0.executableURL?.lastPathComponent == "FridayMic"
        || ["local.studioroam.sender", "local.studioroam.receiver"].contains(
          $0.bundleIdentifier ?? "")
    }
  }
  var check = SoundCheck()
  @Published var seconds = 0
  @Published var signal = 0.0
  @Published var result = ""
  @Published var connected = false
  @Published var authorized = false
  @Published var denied = false
  @Published var copied = false
  var checkTick = 0.0
  var step: MicStep {
    .next(
      desktop: studio, driver: installed, selected: selected, active: active, paired: key != nil,
      allowed: studio ? authorized : !denied, connected: connected, live: streaming,
      checking: seconds > 0)
  }
  func startCheck() {
    guard studio, authorized, active, link.ready, !streaming, !check.running, selected, !legacyMic
    else {
      return
    }
    check.start(now: link.now)
    seconds = 10
    signal = 0
    result = ""
    hint = ""
    tick()
  }
  func finishCheck(_ reason: String? = nil) {
    guard check.running else { return }
    check.stop()
    seconds = 0
    signal = 0
    result =
      reason
      ?? (check.detected
        ? "Sound received. Try dictating in your favorite app."
        : check.frames == 0
          ? "No audio arrived. Check the companion’s microphone permission."
          : "Audio arrived, but it was quiet. Move closer and try again.")
    link.send(Data([0]))
    show("Paired · Waiting for a microphone request")
  }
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
  @Published var active = false
  @Published var streaming = false
  @Published var asked = false
  var remoteLive = false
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
    mainMenu.addItem(NSMenuItem())
    edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
    let bridge = Bridge()
    app.delegate = bridge
    withExtendedLifetime(bridge) { app.run() }
  }
  func button(_ title: String, _ action: Selector, _ entry: NSMenuItem = NSMenuItem()) {
    entry.title = title
    entry.target = self
    entry.action = action
    entry.isEnabled = true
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
    menu.autoenablesItems = false
    button("Studio Roam…", #selector(openWindow))
    status.isEnabled = false
    menu.addItem(status)
    menu.addItem(.separator())
    button("Microphone", #selector(toggle), arm)
    button("Allow Apple Dictation for 60 seconds", #selector(toggleDictation), dictate)
    button("Refresh shared pointer", #selector(refreshPointer))
    button("Open at login", #selector(atLogin), login)
    login.state = SMAppService.mainApp.status == .enabled ? .on : .off
    autoLogin = login.state == .on
    menu.addItem(.separator())
    button("Quit Studio Roam", #selector(quit))
    item.button?.image = NSImage(
      systemSymbolName: "display.2", accessibilityDescription: "Studio Roam")
    item.button?.imagePosition = .imageLeading
    arm.isEnabled = false
    link.onData = { [weak self] data in self?.receive(data) }
    link.onClose = { [weak self] in
      self?.dictationUntil = 0
      self?.stopAudio()
      self?.retry = ProcessInfo.processInfo.systemUptime + 2
    }
    loadRole()
    if !role.isEmpty { discovery.start() }
    refresh()
    let housekeeping = Timer(timeInterval: 3, repeats: true) { [weak self] _ in self?.refresh() }
    RunLoop.main.add(housekeeping, forMode: .common)
    let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in self?.tick() }
    RunLoop.main.add(timer, forMode: .common)
    if role.isEmpty || (!CommandLine.arguments.contains("--background") && !autoLogin) {
      openWindow()
    }
  }
  func show(_ text: String) {
    if connected != link.ready { connected = link.ready }
    if link.ready && copied {
      copied = false
      hint = ""
    }
    let label =
      check.running
      ? "Testing"
      : streaming
        ? (studio && !remoteLive ? "Connecting…" : "🔴 Live")
        : (active ? (link.ready ? "Ready" : "Waiting") : "Off")
    if micState != label { micState = label }
    if micDetail != text { micDetail = text }
    let title = streaming || check.running ? " 🔴 Live" : ""
    if item.button?.title != title { item.button?.title = title }
    if status.title != text {
      status.title = text
      item.button?.toolTip = text
    }
    arm.isEnabled = key != nil && !asked
    arm.title =
      active ? "Disarm and disconnect" : (studio ? "Enable receiver" : "Arm automatic mic")
  }
  func stopAudio() {
    finishCheck("Mic check interrupted. Reconnect and try again.")
    if streaming { streaming = false }
    remoteLive = false
    capture.stop()
    player.stop()
  }
  func tick() {
    if role.isEmpty { return }
    link.poll()
    if studio {
      if !active || !link.ready { dictationUntil = 0 }
      dictate.isEnabled = active && link.ready && !check.running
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
      show("No network address for this route")
      return
    }
    if link.now >= retry && (studio ? link.server == nil : link.peer == nil) {
      retry = link.now + 3
      do { try link.open(key) } catch {
        show("Check your network and invite")
        return
      }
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
      guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
        if streaming || check.running { stopAudio() }
        link.send(Data([0]))
        show("Allow access to the virtual microphone")
        return
      }
      let wanted = demand(id, includeDictation: dictationUntil > link.now)
      if check.running {
        if wanted {
          finishCheck("Another app is using the microphone.")
        } else if let end = check.deadline, link.now < end {
          let remaining = Int(ceil(end - link.now))
          if seconds != remaining { seconds = remaining }
          link.send(Data([1]))
          show("Mic check in progress")
          return
        } else {
          finishCheck()
        }
      }
      if wanted && !streaming {
        streaming = true
        player.start(id) { [weak self] in
          self?.stopAudio()
          self?.link.send(Data([0]))
          self?.show("Audio output error — check BlackHole")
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
      if check.running {
        guard data.count > 1 else { return }
        check.inspect(data, now: link.now)
        if link.now - checkTick > 0.045 {
          signal = check.level
          checkTick = link.now
        }
        return
      }
      guard streaming, data.count > 1 else { return }
      player.play(data) { [weak self] ok in
        if ok { self?.remoteLive = true } else { self?.link.drop() }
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
    dictationUntil = 0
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
    if legacyMic {
      alert(
        "Another microphone helper is running",
        "Disarm and quit your previous sender before arming Studio Roam.")
      return
    }
    guard !asked else { return }
    if AVCaptureDevice.authorizationStatus(for: .audio) == .denied {
      alert(
        "Microphone access is off",
        "Allow Studio Roam in System Settings → Privacy & Security → Microphone.")
      return
    }
    let a = NSAlert()
    a.messageText = "Enable the companion microphone?"
    a.informativeText =
      "Any app using BlackHole 2ch on your paired Studio can activate this microphone, even while muted. A red Live indicator appears during transmission. Disarm here to stop. Arming is remembered on relaunch."
    a.addButton(withTitle: "Enable")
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
  @objc func pair() { openWindow() }
  @objc func reset() {
    let a = NSAlert()
    a.messageText = "Disconnect the MacBook and change the code?"
    a.addButton(withTitle: "Reset")
    a.addButton(withTitle: "Cancel")
    if a.runModal() == .alertFirstButtonReturn {
      copied = false
      result = ""
      hint = ""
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
    refresh()
  }
  @objc func atLogin() {
    do {
      if SMAppService.mainApp.status == .enabled {
        try SMAppService.mainApp.unregister()
      } else {
        try SMAppService.mainApp.register()
      }
      login.state = SMAppService.mainApp.status == .enabled ? .on : .off
      autoLogin = login.state == .on
      if SMAppService.mainApp.status == .requiresApproval {
        SMAppService.openSystemSettingsLoginItems()
      }
    } catch { alert("Login item", error.localizedDescription) }
  }
  func windowWillClose(_ notification: Notification) { finishCheck("Mic check stopped.") }
  @objc func quit() {
    if roamCompanion() {
      let a = NSAlert()
      a.messageText = "Quit and release the companion display?"
      a.informativeText =
        "Your iPad may disconnect. Make sure you have another way to control this Mac."
      a.addButton(withTitle: "Cancel")
      a.addButton(withTitle: "Quit")
      guard a.runModal() == .alertSecondButtonReturn else { return }
    }
    link.close()
    NSApp.terminate(nil)
  }
}
