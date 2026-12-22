import Foundation

@main struct Test {
  static func main() throws {
    var check = SoundCheck()
    let silence = Data(count: 1920)
    let sound = Data(repeating: 32, count: 1920)
    check.start(now: 0)
    check.inspect(Data([1]), now: 0.01)
    check.inspect(Data([1, 2, 3]), now: 0.02)
    precondition(check.frames == 0)
    for _ in 0..<10 { check.inspect(silence, now: 1) }
    precondition(check.frames == 10 && !check.detected && check.level == 0)
    for _ in 0..<4 { check.inspect(sound, now: 2) }
    precondition(check.detected && check.level > 0)
    check.inspect(sound, now: 10)
    precondition(check.frames == 14)
    check.stop()
    precondition(check.level == 0 && !check.running && check.detected)
    check.start(now: 11)
    precondition(check.frames == 0 && !check.detected)
    func step(
      _ desktop: Bool, _ driver: Bool = true, _ selected: Bool = true, _ active: Bool = true,
      _ paired: Bool = true, _ allowed: Bool = true, _ connected: Bool = true, _ live: Bool = false,
      _ checking: Bool = false
    ) -> MicStep {
      .next(
        desktop: desktop, driver: driver, selected: selected, active: active, paired: paired,
        allowed: allowed, connected: connected, live: live, checking: checking)
    }
    precondition(step(true, false) == .driver && step(true, true, false) == .input)
    precondition(step(true, true, true, true, true, false) == .permission)
    precondition(step(true, true, true, false) == .receiver)
    precondition(step(true, true, true, true, true, true, false) == .invite)
    precondition(step(false, false, false, false, false) == .accept)
    precondition(step(false, false, false, false, true, false) == .permission)
    precondition(step(false, false, false, false) == .arm)
    precondition(step(false, false, false, true, true, true, false) == .waiting)
    precondition(step(false) == .ready && step(true) == .ready)
    precondition(step(true, true, true, true, true, true, true, true) == .live)
    precondition(step(true, true, true, true, true, true, true, false, true) == .checking)
    print("Guided setup, signal, silence and timer checks passed")
    let example = Invite(
      host: "desk.local", user: "example", publicKey: "", tail: "100.65.0.1",
      secret: Data(repeating: 7, count: 24))
    precondition(Invite.parse(example.text)?.secret == example.secret)
    precondition(Invite.parse("roam1.invalid") == nil)
    precondition(
      Invite.parse(
        Invite(
          host: "bad.local; echo", user: "example", publicKey: "", tail: "", secret: example.secret
        ).text) == nil)
    precondition(
      Invite.parse(
        Invite(
          host: "desk.local", user: "bad;echo", publicKey: "", tail: "", secret: example.secret
        ).text) == nil)
    precondition(addressKind("100.64.0.1") == "tail" && addressKind("100.128.0.1") == nil)
    precondition(
      addressKind("10.1.2.3") == "lan" && !validHost("example.org") && !validHost("127.0.0.1"))
    print("Invitation and route validation OK")
    let r = Link(true, test: true)
    let s = Link(false, test: true)
    let key = Data((0..<32).map { _ in UInt8.random(in: 0...255) })
    let tone = Data((0..<1920).map { UInt8($0 % 255) })
    var mode = 0
    r.onError = { print("receiver", $0) }
    s.onError = { print("sender", $0) }
    let begin = s.now
    try r.open(key)
    s.onData = { d in
      precondition(mode == 1 && d == Data([1]))
      s.send(tone)
    }
    r.onData = { d in
      precondition(mode == 1 && d == tone)
      mode = 2
      check.inspect(d, now: 11.01)
      precondition(check.frames == 1 && check.level > 0)
      print("Verified demand, audio frame and meter")
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
      try! s.open(Data(repeating: 3, count: 32))
    }
    Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
      if mode == 0 && s.now - begin > 1.6 {
        print(
          "state", s.ready, r.ready, String(describing: s.peer?.state),
          String(describing: r.peer?.state))
        if s.ready || r.ready { exit(2) }
        s.drop()
        r.drop()
        print("Wrong key rejected")
        mode = 1
        try! s.open(key)
      }
      if mode == 1 && r.ready { r.send(Data([1])) }
      if mode == 2 {
        s.poll()
        if !s.ready {
          print("Heartbeat timeout OK")
          exit(0)
        }
      }
      if s.now - begin > 10 {
        print("FAIL", mode)
        exit(1)
      }
    }
    RunLoop.main.run()
  }
}
