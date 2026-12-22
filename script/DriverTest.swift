import Foundation

@main struct DriverTest {
  static func main() async throws {
    let file = try await DriverPackage.fetch()
    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    var bytes = try Data(contentsOf: file)
    precondition(DriverPackage.matches(bytes))
    bytes[0] ^= 1
    precondition(!DriverPackage.matches(bytes))
    precondition(!DriverPackage.matches(Data()))
    print("Vendor download and macOS assessment passed. Altered and empty packages rejected.")
  }
}
