// Draws the app icon: a block with one tile lifted out. Usage: swift scripts/icon.swift <output.iconset>
import AppKit

let folder = URL(filePath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

func draw(_ pixels: Int) throws {
  let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
  let unit = CGFloat(pixels) / 1024
  func box(_ x: CGFloat, _ y: CGFloat, _ side: CGFloat, _ color: NSColor, radius: CGFloat = 0) {
    color.setFill()
    let rect = NSRect(x: x * unit, y: y * unit, width: side * unit, height: side * unit)
    NSBezierPath(roundedRect: rect, xRadius: radius * unit, yRadius: radius * unit).fill()
  }
  box(100, 100, 824, NSColor(srgbRed: 0.106, green: 0.114, blue: 0.118, alpha: 1), radius: 185)
  let light = NSColor(srgbRed: 0.925, green: 0.933, blue: 0.933, alpha: 1)
  box(290, 290, 206, light)
  box(514, 290, 206, light)
  box(290, 514, 206, light)
  box(560, 560, 206, NSColor(srgbRed: 0.437, green: 0.637, blue: 1.000, alpha: 1))
  let name = { (points: Int, scale: String) in folder.appending(path: "icon_\(points)x\(points)\(scale).png") }
  let png = bitmap.representation(using: .png, properties: [:])!
  if pixels <= 512 { try png.write(to: name(pixels, "")) }
  if pixels >= 32 { try png.write(to: name(pixels / 2, "@2x")) }
}
for pixels in [16, 32, 64, 128, 256, 512, 1024] { try draw(pixels) }
for stray in ["icon_64x64.png", "icon_64x64@2x.png"] {
  try? FileManager.default.removeItem(at: folder.appending(path: stray))
}
