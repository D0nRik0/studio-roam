import Foundation

@main struct Test {
  static func main() throws {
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
      print("Verified demand and audio frame")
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
