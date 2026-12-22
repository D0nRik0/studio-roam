import Foundation
import Network
import Security

enum LocalError: Error { case outsideHome }

func secure(_ key: Data, loopback: Bool) -> NWParameters {
  let tls = NWProtocolTLS.Options()
  let opt = tls.securityProtocolOptions
  let secret = key.withUnsafeBytes { DispatchData(bytes: $0) }
  let label = Data("StudioVoice1".utf8).withUnsafeBytes { DispatchData(bytes: $0) }
  sec_protocol_options_add_pre_shared_key(opt, secret as dispatch_data_t, label as dispatch_data_t)
  sec_protocol_options_set_min_tls_protocol_version(opt, .TLSv12)
  sec_protocol_options_set_max_tls_protocol_version(opt, .TLSv12)
  sec_protocol_options_append_tls_ciphersuite(opt, tls_ciphersuite_t(rawValue: 0x00A8)!)
  let tcp = NWProtocolTCP.Options()
  tcp.noDelay = true
  let p = NWParameters(tls: tls, tcp: tcp)
  if loopback {
    p.requiredInterfaceType = .loopback
  } else if !tailMode {
    p.prohibitedInterfaceTypes = [.cellular, .other]
  }
  (p.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options)?.version = .v4
  p.allowLocalEndpointReuse = true
  return p
}
final class Link {
  var studio: Bool, local: Bool
  let port: NWEndpoint.Port
  let monitor = NWPathMonitor()
  private var interfaces: [NWInterface] = []
  deinit { monitor.cancel() }
  var server: NWListener?
  var peer: NWConnection?
  var ready = false
  var last = 0.0
  var pending = 0
  var stream = Data()
  var onData: (Data) -> Void = { _ in }
  var onClose: () -> Void = {}
  var onError: (String) -> Void = { _ in }
  var now: Double { ProcessInfo.processInfo.systemUptime }
  init(_ receiver: Bool, test: Bool = false) {
    studio = receiver
    local = test
    port = test ? 49873 : 49874
    if !test {
      monitor.pathUpdateHandler = { [weak self] path in self?.interfaces = path.availableInterfaces
      }
      monitor.start(queue: .main)
    }
  }
  func open(_ key: Data) throws {
    let p = secure(key, loopback: local)
    if !local && tailMode {
      guard let route = routeAddress(true),
        let vpn = interfaces.first(where: { $0.type == .other && $0.name == route.interface })
      else { throw LocalError.outsideHome }
      p.requiredInterface = vpn
    }
    if studio {
      guard server == nil else { return }
      if !local && !tailMode {
        guard let ip = homeIP() else { throw LocalError.outsideHome }
        p.requiredLocalEndpoint = .hostPort(host: NWEndpoint.Host(ip), port: port)
      }
      let s = try NWListener(using: p, on: local || tailMode ? port : .any)
      server = s
      s.stateUpdateHandler = { [weak self, weak s] state in
        if case .failed(let e) = state, self?.server === s {
          self?.onError(e.localizedDescription)
          self?.close()
        }
      }
      s.newConnectionHandler = { [weak self, weak s] c in
        guard let self, let s, self.server === s, self.peer == nil else {
          c.cancel()
          return
        }
        if !self.local {
          guard case .hostPort(let host, _) = c.endpoint,
            addressKind(String(host.debugDescription.split(separator: "%")[0]))
              == (tailMode ? "tail" : "lan")
          else {
            c.cancel()
            return
          }
        }
        self.accept(c)
      }
      s.start(queue: .main)
    } else if peer == nil {
      let host: NWEndpoint.Host
      if local {
        host = "127.0.0.1"
      } else {
        guard let name = prefs.string(forKey: tailMode ? "peerTail" : "peerHost"),
          tailMode ? addressKind(name) == "tail" : validHost(name)
        else {
          throw LocalError.outsideHome
        }
        host = NWEndpoint.Host(name)
      }
      accept(NWConnection(host: host, port: port, using: p))
    }
  }
  func accept(_ c: NWConnection) {
    last = now
    peer = c
    c.stateUpdateHandler = { [weak self, weak c] state in
      guard let self, let c, self.peer === c else { return }
      switch state {
      case .ready:
        self.last = self.now
        self.ready = true
        self.read(c)
      case .failed(let e):
        self.onError(e.localizedDescription)
        self.drop()
      case .cancelled: self.drop()
      default: break
      }
    }
    c.start(queue: .main)
  }
  func read(_ c: NWConnection) {
    c.receive(minimumIncompleteLength: 1, maximumLength: 16384) {
      [weak self, weak c] data, _, end, error in
      guard let self, let c, self.peer === c else { return }
      if let data {
        self.stream.append(data)
        while self.stream.count >= 2 {
          let i = self.stream.startIndex
          let count = Int(self.stream[i]) * 256 + Int(self.stream[i + 1])
          guard count > 0, count <= 8192 else {
            self.drop()
            return
          }
          if self.stream.count < 2 + count { break }
          let body = Data(self.stream.dropFirst(2).prefix(count))
          self.stream.removeFirst(2 + count)
          self.last = self.now
          self.onData(body)
          if self.peer !== c { return }
        }
      }
      if end || error != nil { self.drop() } else { self.read(c) }
    }
  }
  func send(_ data: Data) {
    guard let c = peer, ready, pending < 8, data.count <= 8192 else { return }
    pending += 1
    var frame = Data([UInt8(data.count >> 8), UInt8(data.count & 255)])
    frame.append(data)
    c.send(
      content: frame,
      completion: .contentProcessed { [weak self, weak c] e in
        guard let self, let c, self.peer === c else { return }
        self.pending -= 1
        if e != nil { self.drop() }
      })
  }
  func poll() {
    if peer != nil && now - last > (ready ? 1.5 : 7.0) { drop() }
  }
  func drop() {
    let c = peer
    peer = nil
    ready = false
    pending = 0
    stream = Data()
    c?.cancel()
    onClose()
  }
  func close() {
    server?.cancel()
    server = nil
    drop()
  }
}
