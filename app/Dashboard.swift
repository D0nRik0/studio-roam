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
          if !model.role.isEmpty {
            Text(model.micState).fontWeight(.semibold).padding(.horizontal, 12).padding(
              .vertical, 7
            ).background(.white.opacity(0.16), in: Capsule())
          }
        }.foregroundStyle(.white).padding(.horizontal, 22).padding(.top, 16)
      }.frame(height: 112)
      if model.role.isEmpty {
        VStack(alignment: .leading, spacing: 16) {
          Text("Which Mac is this?").font(.title.bold())
          Text(
            "Open Studio Roam on both Macs. Start with the desktop, then bring your MacBook beside it."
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
        ScrollView {
          VStack(spacing: 12) {
            if !model.hint.isEmpty {
              Text(model.hint).font(.callout).frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true).padding(10).background(
                  ocean.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
            }
            panel("link", "Pair your Macs") {
              Text(
                desktop
                  ? "Copy a private invite here, then paste it on your companion Mac. Keep the invite secret."
                  : host.isEmpty
                    ? "On your desktop Mac, click Copy invite. Paste it here using Universal Clipboard."
                    : host
              ).foregroundStyle(.secondary)
              HStack {
                Button(desktop ? "Copy invite" : "Paste invite") {
                  if desktop { model.copyInvite() } else { model.pasteInvite() }
                }.buttonStyle(.borderedProminent)
                if desktop { Button("Reset pairing…") { model.reset() } }
                Spacer()
                Picker("Route", selection: Binding(get: { vpn }, set: { model.setRoute($0) })) {
                  Text("Local").tag(false)
                  Text("Tailscale").tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 156)
              }
              if vpn {
                Text("Use Tailscale on both Macs. FileVault unlock requires the local network.")
                  .font(.caption).foregroundStyle(.secondary)
              }
            }
            panel("mic", "Microphone") {
              Text(model.micDetail).foregroundStyle(.secondary)
              if model.legacyMic {
                Text(
                  "Previous mic helper detected. Quit both older mic helpers before switching audio."
                ).font(.caption).foregroundStyle(.orange)
              }
              HStack {
                if desktop && !model.installed {
                  Button("Get BlackHole 2ch") { open("https://existential.audio/blackhole/") }
                } else if desktop && !model.selected {
                  Button("Set default input") {
                    model.selectMic()
                    model.refresh()
                  }
                }
                Button(
                  model.active
                    ? (desktop ? "Disable receiver" : "Disarm mic")
                    : (desktop ? "Enable receiver" : "Arm automatic mic")
                ) {
                  model.toggle()
                  model.objectWillChange.send()
                }.disabled(model.key == nil || model.asked)
                if desktop && model.link.ready {
                  Button(
                    model.dictationUntil > model.link.now ? "Stop dictation" : "Dictation · 60s"
                  ) {
                    model.toggleDictation()
                    model.objectWillChange.send()
                  }
                }
              }
              if !desktop {
                Text(
                  "While armed, any app holding the desktop input open can activate this mic, even when muted."
                ).font(.caption).foregroundStyle(.secondary)
              }
            }
            if desktop {
              panel("ipad.landscape", "iPad display") {
                Text(model.padState).foregroundStyle(.secondary)
                HStack {
                  Menu(tablet.isEmpty ? "Select iPad" : tablet) {
                    if model.pads.isEmpty { Text("Unlock your iPad and connect USB") }
                    ForEach(model.pads, id: \.self) { name in Button(name) { model.usePad(name) } }
                  }.frame(maxWidth: 180).disabled(model.legacyDisplay)
                  Button("Connect") { model.usePad(tablet) }.disabled(
                    tablet.isEmpty || model.legacyDisplay)
                  Spacer()
                  Toggle("Auto", isOn: $auto).toggleStyle(.switch).disabled(
                    tablet.isEmpty || model.legacyDisplay)
                }
                Text(
                  "Connect can change display mirroring. Keep a backup display available during setup."
                ).font(.caption).foregroundStyle(.secondary)
              }
            }
            panel("rectangle.connected.to.line.below", "Remote control") {
              if !desktop && !host.isEmpty {
                Button(model.busy ? "Connecting…" : "Open desktop") { model.connect() }.disabled(
                  model.busy
                ).buttonStyle(.borderedProminent)
              }
              HStack {
                TextField("Mac name.local or private IP", text: $target).textFieldStyle(
                  .roundedBorder)
                Menu("Nearby") {
                  if model.nearby.isEmpty { Text("No shared Macs found") }
                  ForEach(model.nearby, id: \.self) { name in Button(name) { target = name } }
                }.frame(width: 95)
                Button("Connect") { model.share(target) }.disabled(!validHost(target))
              }
              HStack {
                Button("Sharing settings") {
                  open("x-apple.systempreferences:com.apple.Sharing-Settings.extension")
                }
                Button("Refresh pointer") { model.refreshPointer() }.help(
                  "Briefly restarts Universal Control. Shared input will pause.")
              }
            }
          }.padding(18)
        }
      }
      Divider()
      HStack {
        if model.role.isEmpty {
          Text("Version 0.2 · Preview").foregroundStyle(.secondary)
        } else {
          Toggle(
            "Open at login", isOn: Binding(get: { model.autoLogin }, set: { _ in model.atLogin() }))
          Button("Change role") { model.choose("") }.disabled(model.busy || model.asked)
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
