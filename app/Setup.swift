import Foundation

// Only aggregate levels are retained. Input is signed 16-bit little-endian mono.
struct SoundCheck {
  private(set) var frames = 0
  private(set) var audible = 0
  private(set) var level = 0.0
  private(set) var deadline: Double?
  var running: Bool { deadline != nil }
  var detected: Bool { audible >= 3 }

  mutating func start(now: Double) {
    self = SoundCheck()
    deadline = now + 10
  }
  mutating func inspect(_ data: Data, now: Double) {
    guard let deadline, now < deadline, data.count >= 2, data.count.isMultiple(of: 2) else {
      return
    }
    let power = data.withUnsafeBytes { bytes -> Double in
      var sum = 0.0
      for offset in stride(from: 0, to: bytes.count, by: 2) {
        let amplitude =
          Double(Int16(littleEndian: bytes.loadUnaligned(fromByteOffset: offset, as: Int16.self)))
          / 32768
        sum += amplitude * amplitude
      }
      return sum / Double(bytes.count / 2)
    }
    frames += 1
    let db = 10 * log10(max(power, 1e-12))
    if db > -52 { audible += 1 }
    level = max(level * 0.88, min(1, max(0, (db + 60) / 60)))
  }
  mutating func stop() {
    deadline = nil
    level = 0
  }
}

enum MicStep: Equatable {
  case driver, input, receiver, invite, accept, permission, arm, waiting, ready, checking, live
  static func next(
    desktop: Bool, driver: Bool, selected: Bool, active: Bool, paired: Bool, allowed: Bool,
    connected: Bool, live: Bool, checking: Bool
  ) -> Self {
    if checking { return .checking }
    if live { return .live }
    if desktop {
      if !driver { return .driver }
      if !selected { return .input }
      if !active { return .receiver }
      if !allowed { return .permission }
      if !connected { return .invite }
    } else {
      if !paired { return .accept }
      if !allowed { return .permission }
      if !active { return .arm }
      if !connected { return .waiting }
    }
    return .ready
  }
}
