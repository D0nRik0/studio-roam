import AVFoundation
import AppKit
import AudioToolbox
import CoreAudio

let system = AudioObjectID(kAudioObjectSystemObject)
let input = kAudioDevicePropertyScopeInput
let global = kAudioObjectPropertyScopeGlobal
func ids(_ id: UInt32, _ selector: UInt32, _ scope: UInt32 = global) -> [UInt32] {
  var addr = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: 0)
  var size: UInt32 = 0
  guard AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &size) == 0, size > 0, size % 4 == 0
  else { return [] }
  var a = [UInt32](repeating: 0, count: Int(size / 4))
  guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &a) == 0 else { return [] }
  return Array(a.prefix(Int(size / 4)))
}
func prop(_ id: UInt32, _ selector: UInt32) -> String {
  var addr = AudioObjectPropertyAddress(mSelector: selector, mScope: global, mElement: 0)
  var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
  var value: Unmanaged<CFString>?
  guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &value) == 0 else { return "" }
  return value?.takeRetainedValue() as String? ?? ""
}
func device(_ name: String) -> UInt32? {
  ids(system, kAudioHardwarePropertyDevices).first { id in
    guard !ids(id, kAudioDevicePropertyStreams, input).isEmpty else { return false }
    if name == "builtin" {
      return ids(id, kAudioDevicePropertyTransportType).first == kAudioDeviceTransportTypeBuiltIn
    }
    return prop(id, kAudioObjectPropertyName) == name
  }
}
func defaultMic(_ id: UInt32) -> Bool {
  var a = AudioObjectPropertyAddress(
    mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: global, mElement: 0)
  var v = id
  return AudioObjectSetPropertyData(system, &a, 0, nil, 4, &v) == 0
}
func demand(_ id: UInt32, includeDictation: Bool = false) -> Bool {
  for p in ids(system, kAudioHardwarePropertyProcessObjectList) {
    if ids(p, kAudioProcessPropertyIsRunningInput).first == 1
      && ids(p, kAudioProcessPropertyDevices, input).contains(id)
    {
      // These two clients keep the input open when no dictation is in progress.
      let client = prop(p, kAudioProcessPropertyBundleID)
      if !includeDictation
        && ["com.apple.inputmethod.ironwood", "com.apple.SpeechRecognitionCore.speechrecognitiond"]
          .contains(client)
      {
        continue
      }
      return true
    }
  }
  return false
}
func pcm(_ rate: Double) -> AudioStreamBasicDescription {
  AudioStreamBasicDescription(
    mSampleRate: rate, mFormatID: kAudioFormatLinearPCM,
    mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
    mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1,
    mBitsPerChannel: 16, mReserved: 0)
}
func check(_ code: OSStatus) throws {
  if code != noErr { throw NSError(domain: NSOSStatusErrorDomain, code: Int(code)) }
}
func route(_ q: AudioQueueRef, _ id: UInt32) throws {
  let name = prop(id, kAudioDevicePropertyDeviceUID)
  guard !name.isEmpty else { throw BridgeError.noDevice }
  var uid = name as CFString
  try withUnsafePointer(to: &uid) {
    try check(
      AudioQueueSetProperty(
        q, kAudioQueueProperty_CurrentDevice, $0, UInt32(MemoryLayout<CFString>.size)))
  }
}
enum BridgeError: Error { case noDevice }
private struct QueueHandle: @unchecked Sendable {
  let value: AudioQueueRef
  func dispose() { AudioQueueDispose(value, true) }
}
final class Capture {
  var queue: AudioQueueRef?
  func start(_ id: UInt32, send: @escaping (Data) -> Void) throws {
    stop()
    var fmt = pcm(48000)
    try check(
      AudioQueueNewInputWithDispatchQueue(&queue, &fmt, 0, .main) { [weak self] q, b, _, _, _ in
        guard self?.queue == q else { return }
        send(Data(bytes: b.pointee.mAudioData, count: Int(b.pointee.mAudioDataByteSize)))
        AudioQueueEnqueueBuffer(q, b, 0, nil)
      })
    guard let q = queue else { throw BridgeError.noDevice }
    try route(q, id)
    for _ in 0..<4 {
      var b: AudioQueueBufferRef?
      try check(AudioQueueAllocateBuffer(q, 1920, &b))
      try check(AudioQueueEnqueueBuffer(q, b!, 0, nil))
    }
    try check(AudioQueueStart(q, nil))
  }
  func stop() {
    if let q = queue {
      queue = nil
      let handle = QueueHandle(value: q)
      DispatchQueue.global(qos: .userInitiated).async { handle.dispose() }
    }
  }
  deinit { stop() }
}
// Core Audio can block during device startup or teardown. Keep network heartbeats
// responsive and bound pending audio to eight frames, even if the driver stalls.
final class Player {
  private let worker = DispatchQueue(label: "StudioRoam.output", qos: .userInitiated)
  private let slots = DispatchSemaphore(value: 8)
  private var output: AudioOutput?
  private var session: UUID?

  func start(_ id: UInt32, onError: @escaping () -> Void) {
    stop()
    let token = UUID()
    session = token
    let out = AudioOutput()
    output = out
    worker.async {
      do { try out.start(id) } catch {
        DispatchQueue.main.async { if self.session == token { onError() } }
      }
    }
  }
  func play(_ data: Data, completion: @escaping (Bool) -> Void) {
    guard let out = output, let token = session, slots.wait(timeout: .now()) == .success else {
      return
    }
    worker.async {
      defer { self.slots.signal() }
      let ok = (try? out.play(data)) != nil
      DispatchQueue.main.async { if self.session == token { completion(ok) } }
    }
  }
  func stop() {
    session = nil
    if let out = output {
      output = nil
      worker.async { out.stop() }
    }
  }
}

private final class AudioOutput {
  private let callbacks = DispatchQueue(label: "StudioRoam.buffers")
  private let lock = NSLock()

  var queue: AudioQueueRef?
  var free = [AudioQueueBufferRef]()
  var playing = false
  func start(_ id: UInt32) throws {
    stop()
    var fmt = pcm(48000)
    try check(
      AudioQueueNewOutputWithDispatchQueue(&queue, &fmt, 0, callbacks) { [weak self] _, b in
        guard let self else { return }
        self.lock.withLock { self.free.append(b) }
      })
    guard let q = queue else { throw BridgeError.noDevice }
    try route(q, id)
    for _ in 0..<8 {
      var b: AudioQueueBufferRef?
      try check(AudioQueueAllocateBuffer(q, 8192, &b))
      free.append(b!)
    }
  }
  func play(_ data: Data) throws {
    guard let q = queue, !data.isEmpty, data.count <= 8192, data.count % 2 == 0,
      let b = lock.withLock({ free.popLast() })
    else { return }
    data.copyBytes(to: b.pointee.mAudioData.assumingMemoryBound(to: UInt8.self), count: data.count)
    b.pointee.mAudioDataByteSize = UInt32(data.count)
    try check(AudioQueueEnqueueBuffer(q, b, 0, nil))
    if !playing && lock.withLock({ free.count <= 5 }) {
      try check(AudioQueueStart(q, nil))
      playing = true
    }
  }
  func stop() {
    if let q = queue {
      queue = nil
      AudioQueueDispose(q, true)
    }
    lock.withLock { free = [] }
    playing = false
  }
  deinit { stop() }
}
