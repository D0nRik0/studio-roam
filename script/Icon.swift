import AppKit

let folder = "build/Studio.iconset"
try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
for n in [16, 32, 128, 256, 512] {
  for s in [1, 2] {
    let size = CGFloat(n * s)
    let rep = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
      bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let tr = NSAffineTransform()
    tr.scale(by: size / 1024)
    tr.concat()
    let bg = NSBezierPath(
      roundedRect: NSRect(x: 75, y: 75, width: 874, height: 874), xRadius: 196, yRadius: 196)
    NSGradient(
      starting: NSColor(srgbRed: 0.13, green: 0.64, blue: 0.85, alpha: 1),
      ending: NSColor(srgbRed: 0.06, green: 0.12, blue: 0.37, alpha: 1))!.draw(in: bg, angle: 65)
    NSColor.white.setStroke()
    let screen = NSBezierPath(
      roundedRect: NSRect(x: 218, y: 366, width: 588, height: 384), xRadius: 48, yRadius: 48)
    screen.lineWidth = 45
    screen.stroke()
    let base = NSBezierPath()
    base.lineWidth = 43
    base.lineCapStyle = .round
    base.move(to: NSPoint(x: 512, y: 360))
    base.line(to: NSPoint(x: 512, y: 270))
    base.move(to: NSPoint(x: 385, y: 264))
    base.line(to: NSPoint(x: 639, y: 264))
    base.stroke()
    let check = NSBezierPath()
    check.lineCapStyle = .round
    check.lineJoinStyle = .round
    check.lineWidth = 50
    check.move(to: NSPoint(x: 405, y: 551))
    check.line(to: NSPoint(x: 480, y: 478))
    check.line(to: NSPoint(x: 625, y: 626))
    NSColor(srgbRed: 0.38, green: 1, blue: 0.86, alpha: 1).setStroke()
    check.stroke()
    NSGraphicsContext.current = nil
    try rep.representation(using: .png, properties: [:])!.write(
      to: URL(fileURLWithPath: folder + "/icon_\(n)x\(n)" + (s == 2 ? "@2x" : "") + ".png"))
  }
}
