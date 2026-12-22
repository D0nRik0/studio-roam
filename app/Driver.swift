import CryptoKit
import Foundation

enum DriverPackage {
  static let source = URL(string: "https://existential.audio/downloads/BlackHole2ch-0.7.1.pkg")!
  static let digest = "57b540f27a3e29c37e310e01bee0fdfab76733087e47f997ef9dccf851400dcf"
  enum Failure: Error { case invalid, untrusted }

  static func matches(_ data: Data) -> Bool {
    data.count == 103021
      && SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() == digest
  }

  static func fetch() async throws -> URL {
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForResource = 60
    let session = URLSession(configuration: config)
    defer { session.invalidateAndCancel() }
    let (download, response) = try await session.download(from: source)
    defer { try? FileManager.default.removeItem(at: download) }
    guard (response as? HTTPURLResponse)?.statusCode == 200, response.url == source,
      try download.resourceValues(forKeys: [.fileSizeKey]).fileSize == 103021,
      matches(try Data(contentsOf: download))
    else { throw Failure.invalid }

    let fm = FileManager.default
    let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(
      at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    let file = folder.appendingPathComponent(source.lastPathComponent)
    do {
      try fm.moveItem(at: download, to: file)
      let assessment = Process()
      assessment.executableURL = URL(fileURLWithPath: "/usr/sbin/spctl")
      assessment.arguments = ["--assess", "--type", "install", file.path]
      try assessment.run()
      assessment.waitUntilExit()
      guard assessment.terminationStatus == 0, matches(try Data(contentsOf: file)) else {
        throw Failure.untrusted
      }
      return file
    } catch {
      try? fm.removeItem(at: folder)
      throw error
    }
  }
}
