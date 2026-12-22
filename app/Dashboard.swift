import AppKit
import SwiftUI

let ocean = Color(red: 0.04, green: 0.43, blue: 0.66)
struct Dashboard: View {
  @ObservedObject var model: Bridge
  @AppStorage("peerHost") var host = ""
  @AppStorage("tablet") var tablet = ""
  @AppStorage("padAuto") var auto = false
  @AppStorage("tailMode") var vpn = false
  @State var target = ""
  var desktop: Bool { model.role == "studio" }
  @State private var section = 0
  @State private var advanced = false
  @State private var manual = false
  private var prompt: (String, String, String) {
    switch model.step {
    case .driver:
      return (
        "waveform", "Add the audio driver",
        "We’ll download and verify the driver from Existential Audio. You’ll need an administrator password and a restart. Save your work first."
      )
    case .input:
      return (
        "mic", "Choose your input",
        "Set BlackHole 2ch as the default microphone so your apps can hear the companion Mac."
      )
    case .receiver:
      return ("power", "Start receiving audio", "Enable the receiver on this Mac before pairing.")
    case .invite:
      if model.copied {
        return (
          "laptopcomputer", "Continue on your MacBook",
          "Open Studio Roam there. Choose Companion Mac, paste the invite and enable the mic. This screen updates when you connect."
        )
      }
      return (
        "link", "Connect your MacBook",
        "Copy a private invite, then open Studio Roam on the companion Mac. Only share the invite with your own Mac."
      )
    case .accept:
      return (
        "doc.on.clipboard", "Bring your Macs together",
        "On the desktop Mac, click Copy invite. Come back here and paste it using Universal Clipboard."
      )
    case .permission:
      if desktop && !model.denied {
        return (
          "mic", "Allow the virtual microphone",
          "macOS needs microphone permission for BlackHole on this Mac. The companion sends sound only when requested."
        )
      }
      return (
        "lock", "Allow microphone access",
        "Turn on Studio Roam in Privacy & Security → Microphone. Reopen the app if macOS asks."
      )
    case .arm:
      return (
        "mic", "Enable your microphone",
        "Your mic will activate when an app on the desktop opens its input. Some apps keep it open even while muted."
      )
    case .waiting:
      return (
        "antenna.radiowaves.left.and.right", "Looking for your desktop",
        "Keep both Macs awake on the same network. Check that the desktop receiver is enabled."
      )
    case .ready:
      return desktop
        ? (
          "checkmark.circle.fill", "Your mic is ready",
          "Start a quick check and speak near your MacBook. The check measures incoming sound without saving a recording."
        )
        : (
          "checkmark.circle.fill", "Ready when you are",
          "Try the mic check on your desktop. Your microphone is off until the desktop requests it."
        )
    case .checking:
      return (
        "waveform", "Speak near your MacBook",
        "Watch the meter move. The check stops automatically."
      )
    case .live:
      return (
        "mic.fill", desktop ? "Receiving live audio" : "Your microphone is live",
        "Close the recording app on the desktop or turn off sharing here."
      )
    }
  }
  @ViewBuilder private var micAction: some View {
    switch model.step {
    case .driver:
      Button(model.fetchingDriver ? "Downloading and verifying…" : "Install BlackHole 2ch") {
        model.installDriver()
      }.disabled(model.fetchingDriver)
      if !model.driverNote.isEmpty {
        Text(model.driverNote).font(.callout).multilineTextAlignment(.center).fixedSize(
          horizontal: false, vertical: true)
      }
    case .input: Button("Use BlackHole 2ch") { model.selectMic() }
    case .receiver, .arm:
      Button(desktop ? "Enable receiver" : "Enable microphone") { model.toggle() }.disabled(
        model.asked)
    case .invite:
      Button(model.copied ? "Copy again" : "Copy invite") { model.copyInvite() }.disabled(
        model.key == nil)
    case .accept: Button("Paste invite") { model.pasteInvite() }
    case .permission:
      if desktop && !model.denied {
        Button(model.asked ? "Waiting for permission…" : "Allow microphone access") {
          model.authorizeDesktopAudio()
        }.disabled(model.asked)
      } else {
        Button("Open microphone settings") {
          open("x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
        }
      }
    case .ready:
      if desktop {
        Button("Test mic · 10 seconds") { model.startCheck() }.disabled(model.legacyMic)
      } else {
        Button("Turn off mic") { model.disarm() }
      }
    case .checking: Button("Stop check · \(model.seconds)s") { model.finishCheck() }
    case .live, .waiting: Button(desktop ? "Disable receiver" : "Turn off mic") { model.disarm() }
    }
  }
  private var microphone: some View {
    VStack(spacing: 14) {
      VStack(spacing: 12) {
        Image(systemName: prompt.0).font(.system(size: 30, weight: .medium)).foregroundStyle(
          model.step == .live ? Color.red : Color.cyan
        ).frame(width: 62, height: 62).background(.cyan.opacity(0.1), in: Circle())
        Text(prompt.1).font(.system(size: 21, weight: .semibold, design: .rounded))
        Text(prompt.2).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(
          horizontal: false, vertical: true
        ).frame(maxWidth: 380)
        if model.seconds > 0 {
          HStack(spacing: 3) {
            ForEach(0..<32, id: \.self) { i in
              Capsule().fill(
                Double(i) < model.signal * 32 ? Color.mint : Color.secondary.opacity(0.2)
              ).frame(width: 6, height: 18)
            }
          }.accessibilityElement(children: .ignore).accessibilityLabel("Incoming audio")
            .accessibilityValue("\(Int(model.signal*100)) percent")
        }
        if model.legacyMic {
          Label(
            "Quit the older mic helpers on both Macs before switching audio.",
            systemImage: "info.circle"
          ).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        if model.earlierMic != nil && model.previousMic == nil
          && [.ready, .arm].contains(model.step)
        {
          Button("Pause previous mic for a test") { model.pauseOldMic() }.buttonStyle(
            .borderedProminent)
        } else {
          micAction.buttonStyle(.borderedProminent).controlSize(.large)
        }
        if model.previousMic != nil {
          Button("Restore previous mic") { model.restoreOldMic() }.disabled(model.asked)
        }
        if desktop && model.step == .driver {
          Button("Just using an iPad? Set up your display") { section = 1 }.buttonStyle(.link)
        }
        if model.step == .ready && !model.result.isEmpty {
          Text(model.result).font(.callout).multilineTextAlignment(.center).fixedSize(
            horizontal: false, vertical: true)
        }
        if model.step == .ready && desktop {
          Button(
            model.dictationUntil > model.link.now
              ? "Stop Apple Dictation" : "Allow Apple Dictation for 60 seconds"
          ) {
            model.toggleDictation()
            model.objectWillChange.send()
          }.buttonStyle(.link)
        }
      }.padding(20).frame(maxWidth: .infinity).background(
        Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 18))
      DisclosureGroup("Connection options", isExpanded: $advanced) {
        VStack(alignment: .leading, spacing: 10) {
          Text(model.micDetail).foregroundStyle(.secondary)
          Picker("Network", selection: Binding(get: { vpn }, set: { model.setRoute($0) })) {
            Text("Local").tag(false)
            Text("Tailscale").tag(true)
          }.pickerStyle(.segmented).disabled(model.seconds > 0)
          if vpn {
            Text("Select Tailscale on both Macs. For FileVault unlock, use Local.").font(.caption)
          }
          HStack {
            if desktop {
              Button("Copy invite") { model.copyInvite() }
              Button("Reset pairing…") { model.reset() }
            } else {
              Button("Paste invite") { model.pasteInvite() }.disabled(model.asked)
            }
            if model.active {
              Button(desktop ? "Disable receiver" : "Turn off mic") { model.disarm() }
            }
          }
          if model.step == .invite || model.step == .accept {
            Text(
              "Minimize the shared desktop first. Use each Mac’s own Studio Roam window. Only transfer the invite privately."
            ).font(.callout).foregroundStyle(.secondary)
          }
        }.padding(.top, 10)
      }.padding(.horizontal, 8)
    }
  }
  private var tabletControls: some View {
    panel("ipad.landscape", "Use your iPad as a display") {
      Text(
        "Unlock your iPad, connect it by USB and tap Trust if asked. Select its name to connect after login."
      ).foregroundStyle(.secondary)
      Label(model.padState, systemImage: "cable.connector").font(.callout)
      HStack {
        Menu(tablet.isEmpty ? "Select iPad" : tablet) {
          if model.pads.isEmpty { Text("No iPads found") }
          ForEach(model.pads, id: \.self) { name in Button(name) { model.usePad(name) } }
        }.frame(maxWidth: 180).disabled(model.legacyDisplay)
        Button("Connect") { model.usePad(tablet) }.disabled(tablet.isEmpty || model.legacyDisplay)
        Spacer()
        Toggle("Auto", isOn: $auto).toggleStyle(.switch).disabled(
          tablet.isEmpty || model.legacyDisplay)
      }
      Divider()
      Text(
        "Keep another way to see your desktop during the first test. This feature changes display mirroring."
      ).font(.callout).foregroundStyle(.secondary)
      Button("Open Displays") {
        open("x-apple.systempreferences:com.apple.Displays-Settings.extension")
      }
    }
  }
  private var remoteControls: some View {
    VStack(spacing: 14) {
      panel("rectangle.connected.to.line.below", "Control another Mac") {
        if !desktop && !host.isEmpty {
          Text(host).foregroundStyle(.secondary)
          Button(model.busy ? "Connecting…" : "Open desktop") { model.connect() }.disabled(
            model.busy
          ).controlSize(.large).buttonStyle(.borderedProminent)
        }
        Text("Turn on Screen Sharing on the Mac you want to control. Then select it below.")
          .foregroundStyle(.secondary)
        ForEach(model.nearby, id: \.self) { name in
          Button {
            model.share(name)
          } label: {
            HStack {
              Image(systemName: "desktopcomputer")
              Text(name)
              Spacer()
              Image(systemName: "chevron.right")
            }
          }.buttonStyle(.bordered)
        }
        if model.nearby.isEmpty { Text("Looking for nearby Macs…").font(.callout) }
        DisclosureGroup("Enter an address", isExpanded: $manual) {
          HStack {
            TextField("Mac name.local or private IP", text: $target).textFieldStyle(.roundedBorder)
            Button("Connect") { model.share(target) }.disabled(!validHost(target))
          }
        }
        Button("Sharing settings on this Mac") {
          open("x-apple.systempreferences:com.apple.Sharing-Settings.extension")
        }
      }
      panel("cursorarrow", "Choppy pointer?") {
        Text("Restart Universal Control. The shared keyboard and pointer will pause briefly.")
          .foregroundStyle(.secondary)
        Button("Refresh pointer") { model.refreshPointer() }
      }
    }
  }
  var body: some View {
    VStack(spacing: 0) {
      ZStack(alignment: .leading) {
        LinearGradient(
          colors: [
            Color(red: 0.035, green: 0.12, blue: 0.25), Color(red: 0.035, green: 0.32, blue: 0.44),
          ], startPoint: .leading, endPoint: .trailing)
        Canvas { ctx, size in
          for i in 0..<7 {
            var path = Path()
            let offset = CGFloat(i) * 13
            path.move(to: CGPoint(x: 260 + offset, y: 160))
            path.addCurve(
              to: CGPoint(x: 560, y: 10 + offset), control1: CGPoint(x: 330, y: 8 + offset),
              control2: CGPoint(x: 435 + offset, y: 150))
            ctx.stroke(path, with: .color(.mint.opacity(0.34)), lineWidth: 1.5)
          }
        }
        HStack(spacing: 14) {
          Image(nsImage: NSApplication.shared.applicationIconImage).resizable().frame(
            width: 62, height: 62)
          VStack(alignment: .leading, spacing: 5) {
            Text("Studio Roam").font(.system(size: 25, weight: .bold, design: .rounded))
            Text(
              model.role.isEmpty
                ? "One workspace across your Macs" : desktop ? "Desktop Mac" : "Companion Mac"
            ).foregroundStyle(.white.opacity(0.8))
          }
          Spacer()
          if !model.role.isEmpty && (section == 0 || model.streaming || model.seconds > 0) {
            Text(model.micState).fontWeight(.semibold).padding(.horizontal, 12).padding(
              .vertical, 7
            ).background(.white.opacity(0.16), in: Capsule())
          }
        }.foregroundStyle(.white).padding(.horizontal, 22).padding(.top, 16)
      }.frame(height: 112)
      if model.fromImage && !model.streaming && model.seconds == 0 {
        Button("Install on this Mac") { model.installCopy() }
          .buttonStyle(.borderedProminent).controlSize(.large).padding(.top, 12).disabled(
            model.busy)
      }
      if model.role.isEmpty {
        VStack(alignment: .leading, spacing: 16) {
          Text("Which Mac is this?").font(.title.bold())
          Text(
            "Start on the Mac you want to work on. For an iPad display alone, choose Desktop Mac."
          ).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          choice(
            "desktopcomputer", "Desktop Mac",
            "Use an iPad as your screen and receive audio from a nearby Mac.", "studio")
          choice(
            "laptopcomputer", "Companion Mac",
            "Share this Mac’s built-in microphone and open the desktop remotely.", "book")
          Label("You choose when to enable microphone access.", systemImage: "lock.shield")
            .foregroundStyle(.secondary).padding(.top, 8)
        }.padding(30).frame(maxHeight: .infinity, alignment: .center)
      } else {
        Picker("Feature", selection: $section) {
          Text("Microphone").tag(0)
          if desktop { Text("iPad display").tag(1) }
          Text("Remote control").tag(2)
        }.labelsHidden().pickerStyle(.segmented).controlSize(.large).padding(.horizontal, 20)
          .padding(.top, 16)
        ScrollView {
          VStack(spacing: 12) {
            if !model.hint.isEmpty {
              HStack {
                Text(model.hint).font(.callout).fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button {
                  model.hint = ""
                } label: {
                  Image(systemName: "xmark.circle.fill")
                }.buttonStyle(.plain).accessibilityLabel("Dismiss")
              }
              .padding(10).background(ocean.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
            }
            if section == 1 && desktop {
              tabletControls
            } else if section == 2 {
              remoteControls
            } else {
              microphone
            }
          }.padding(18)
        }.onChange(of: section) { _, _ in
          if model.check.running { model.finishCheck("Mic check stopped.") }
          model.hint = ""
        }
      }
      Divider()
      HStack {
        if model.role.isEmpty {
          Text("Version 0.4.2 · Preview").foregroundStyle(.secondary)
        } else {
          Toggle(
            "Open at login", isOn: Binding(get: { model.autoLogin }, set: { _ in model.atLogin() }))
          Button("Change role") { model.choose("") }.disabled(
            model.busy || model.asked || model.fetchingDriver || model.previousMic != nil)
        }
        Spacer()
        Button("Guide") { open("https://github.com/D0nRik0/studio-roam#readme") }
        Button("Quit") { model.quit() }
      }.padding(.horizontal, 20).frame(height: 52)
    }.frame(width: 530, height: 650).background(Color(nsColor: .windowBackgroundColor)).tint(ocean)
  }
  func open(_ value: String) { if let u = URL(string: value) { NSWorkspace.shared.open(u) } }
  func choice(_ icon: String, _ name: String, _ detail: String, _ role: String) -> some View {
    Button {
      section = 0
      advanced = false
      manual = false
      model.choose(role)
    } label: {
      HStack(spacing: 16) {
        Image(systemName: icon).font(.system(size: 26)).foregroundStyle(Color.cyan).frame(
          width: 54, height: 54
        ).background(Color.cyan.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
        VStack(alignment: .leading, spacing: 5) {
          Text(name).font(.headline)
          Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        Spacer()
        Image(systemName: "chevron.right").foregroundStyle(.secondary)
      }.padding(18).background(
        Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16)
      ).contentShape(Rectangle())
    }.buttonStyle(.plain)
  }
  func panel<Content: View>(_ icon: String, _ title: String, @ViewBuilder _ content: () -> Content)
    -> some View
  {
    VStack(alignment: .leading, spacing: 10) {
      Label {
        Text(title).font(.headline)
      } icon: {
        Image(systemName: icon).foregroundStyle(.cyan)
      }
      content()
    }.frame(maxWidth: .infinity, alignment: .leading).padding(16).background(
      Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 15))
  }
}
