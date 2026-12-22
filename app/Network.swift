import Foundation
import SystemConfiguration

let prefs = UserDefaults.standard
var tailMode: Bool { prefs.bool(forKey: "tailMode") }
func addressKind(_ s: String) -> String? {
  let bytes = s.split(separator: ".", omittingEmptySubsequences: false).compactMap { UInt8($0) }
  guard bytes.count == 4, bytes.map({ String($0) }).joined(separator: ".") == s else { return nil }
  if bytes[0] == 100 && (64...127).contains(bytes[1]) { return "tail" }
  if bytes[0] == 10 || (bytes[0] == 172 && (16...31).contains(bytes[1]))
    || (bytes[0] == 192 && bytes[1] == 168)
  {
    return "lan"
  }
  return nil
}
func homeIP(_ tail: Bool = tailMode) -> String? { routeAddress(tail)?.ip }
func routeAddress(_ tail: Bool) -> (ip: String, interface: String)? {
  var head: UnsafeMutablePointer<ifaddrs>?
  guard getifaddrs(&head) == 0 else { return nil }
  defer { freeifaddrs(head) }
  var cursor = head
  while let i = cursor?.pointee {
    cursor = i.ifa_next
    guard let a = i.ifa_addr, a.pointee.sa_family == AF_INET, i.ifa_flags & UInt32(IFF_UP) != 0
    else { continue }
    let name = String(cString: i.ifa_name)
    guard tail ? name.hasPrefix("utun") : name.hasPrefix("en") else { continue }
    var buf = [CChar](repeating: 0, count: Int(NI_MAXHOST))
    if getnameinfo(
      a, socklen_t(a.pointee.sa_len), &buf, socklen_t(buf.count), nil, 0, NI_NUMERICHOST) == 0
    {
      let ip = String(cString: buf)
      if addressKind(ip) == (tail ? "tail" : "lan") { return (ip, name) }
    }
  }
  return nil
}
var localName: String { ((SCDynamicStoreCopyLocalHostName(nil) as String?) ?? "Mac") + ".local" }
func validHost(_ s: String) -> Bool {
  addressKind(s) != nil
    || s.range(of: #"^[A-Za-z0-9][A-Za-z0-9-]{0,62}\.local$"#, options: .regularExpression) != nil
}
struct Invite: Codable {
  let host: String
  let user: String
  let publicKey: String
  let tail: String
  let secret: Data
  static func make(_ key: Data) -> Invite {
    let tokens =
      (try? String(contentsOfFile: "/etc/ssh/ssh_host_ed25519_key.pub", encoding: .utf8))?.split(
        separator: " ") ?? []
    let pub = tokens.count >= 2 && tokens[0] == "ssh-ed25519" ? String(tokens[1]) : ""
    return Invite(
      host: localName, user: NSUserName(), publicKey: pub, tail: homeIP(true) ?? "", secret: key)
  }
  var text: String {
    "roam1." + ((try? JSONEncoder().encode(self)) ?? Data()).base64EncodedString()
  }
  static func parse(_ text: String) -> Invite? {
    guard text.count < 4096, text.hasPrefix("roam1."),
      let data = Data(base64Encoded: String(text.dropFirst(6))),
      let i = try? JSONDecoder().decode(Self.self, from: data), i.secret.count == 24,
      validHost(i.host), i.host.hasSuffix(".local"),
      i.tail.isEmpty || addressKind(i.tail) == "tail",
      i.user.range(of: #"^[a-zA-Z_][a-zA-Z0-9_.-]{0,63}$"#, options: .regularExpression) != nil,
      i.publicKey.isEmpty
        || (i.publicKey.count == 68 && Data(base64Encoded: i.publicKey)?.count == 51)
    else { return nil }
    return i
  }
}
final class Nearby: NSObject, NetServiceBrowserDelegate, NetServiceDelegate {
  let browser = NetServiceBrowser()
  var services: [NetService] = []
  var hosts: [String] {
    Array(
      Set(
        services.compactMap { $0.hostName?.trimmingCharacters(in: CharacterSet(charactersIn: ".")) }
          .filter { validHost($0) && $0.lowercased() != localName.lowercased() })
    ).sorted()
  }
  func stop() {
    browser.stop()
    services.removeAll()
  }
  func start() {
    browser.delegate = self
    browser.searchForServices(ofType: "_rfb._tcp.", inDomain: "local.")
  }
  func netServiceBrowser(
    _ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool
  ) {
    services.append(service)
    service.delegate = self
    service.resolve(withTimeout: 6)
  }
  func netServiceBrowser(
    _ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool
  ) { services.removeAll { $0 == service } }
}
