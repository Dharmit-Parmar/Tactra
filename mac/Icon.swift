import AppKit

let out = "target/Tactra.iconset"
try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
  for factor in [1, 2] {
    let n = size * factor
    let image = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
    let scale = CGFloat(n) / 100
    NSGraphicsContext.current!.cgContext.scaleBy(x: scale, y: scale)
    let base = NSBezierPath(
      roundedRect: NSRect(x: 8, y: 8, width: 84, height: 84), xRadius: 20, yRadius: 20)
    NSGradient(colors: [.systemCyan, .systemBlue, .systemIndigo])!.draw(in: base, angle: -60)
    NSColor.white.withAlphaComponent(0.4).setStroke()
    base.lineWidth = 1
    base.stroke()
    let path = NSBezierPath()
    path.move(to: .init(x: 26, y: 61))
    path.curve(
      to: .init(x: 74, y: 70), controlPoint1: .init(x: 32, y: 78),
      controlPoint2: .init(x: 53, y: 62))
    path.move(to: .init(x: 54, y: 67))
    path.curve(
      to: .init(x: 42, y: 29), controlPoint1: .init(x: 48, y: 61),
      controlPoint2: .init(x: 53, y: 33))
    path.lineWidth = 7
    path.lineCapStyle = .round
    path.lineJoinStyle = .round
    NSColor.white.setStroke()
    path.stroke()
    NSColor.systemMint.setFill()
    NSBezierPath(ovalIn: NSRect(x: 34, y: 21, width: 16, height: 16)).fill()
    NSGraphicsContext.current = nil
    try image.representation(using: .png, properties: [:])!.write(
      to: URL(fileURLWithPath: "\(out)/icon_\(size)x\(size)\(factor==2 ? "@2x":"").png"))
  }
}
