import Foundation

@main struct Check {
  static func main() throws {
    guard let ip = homeIP() else { exit(2) }
    prefs.setVolatileDomain(
      [tailMode ? "peerTail" : "peerHost": ip, "tailMode": tailMode],
      forName: UserDefaults.argumentDomain)
    let r = Link(true)
    let s = Link(false)
    let key = Data((0..<24).map { _ in UInt8.random(in: 0...255) })
    r.onError = { print("receiver", $0) }
    s.onError = { print("sender", $0) }
    r.onData = { d in
      print("synthetic frame size", d.count)
      exit(d.count == 1920 ? 0 : 1)
    }
    s.onData = { d in if d == Data([1]) { s.send(Data(count: 1920)) } }
    RunLoop.main.run(until: Date().addingTimeInterval(0.4))
    try r.open(key)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { try? s.open(key) }
    Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
      if r.ready { r.send(Data([1])) }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
      print("timed out", r.ready, s.ready)
      exit(1)
    }
    RunLoop.main.run()
  }
}
