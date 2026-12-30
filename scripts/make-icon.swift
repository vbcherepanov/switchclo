// Draws the app icon and writes Resources/AppIcon.icns. Run: swift scripts/make-icon.swift
import AppKit

let sizes: [(points: Int, scale: Int)] = [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)]
let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent()
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("SwitchCLO-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconset) }

func draw(pixels: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let side = CGFloat(pixels)
    // The macOS icon grid: a rounded square inset by about 10 percent.
    let inset = side * 0.1
    let square = NSRect(x: inset, y: inset, width: side - 2 * inset, height: side - 2 * inset)
    let shape = NSBezierPath(roundedRect: square, xRadius: square.width * 0.225, yRadius: square.width * 0.225)
    let gradient = NSGradient(
        starting: NSColor(calibratedRed: 0.93, green: 0.58, blue: 0.42, alpha: 1),
        ending: NSColor(calibratedRed: 0.74, green: 0.36, blue: 0.26, alpha: 1)
    )!
    gradient.draw(in: shape, angle: -90)

    // Two overlapping account circles: the one in front is in use.
    let radius = square.width * 0.2
    let centerY = square.midY
    let back = NSRect(x: square.midX - radius * 1.75, y: centerY - radius, width: radius * 2, height: radius * 2)
    let front = NSRect(x: square.midX - radius * 0.25, y: centerY - radius, width: radius * 2, height: radius * 2)
    NSColor.white.withAlphaComponent(0.45).setFill()
    NSBezierPath(ovalIn: back).fill()
    NSColor(calibratedRed: 0.74, green: 0.36, blue: 0.26, alpha: 1).setFill()
    NSBezierPath(ovalIn: front.insetBy(dx: -radius * 0.14, dy: -radius * 0.14)).fill()
    NSColor.white.setFill()
    NSBezierPath(ovalIn: front).fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

for (points, scale) in sizes {
    let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
    let data = draw(pixels: points * scale).representation(using: .png, properties: [:])!
    try data.write(to: iconset.appendingPathComponent(name))
}
try draw(pixels: 512).representation(using: .png, properties: [:])!.write(to: root.appendingPathComponent("docs/icon.png"))

let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", iconset.path, "-o", root.appendingPathComponent("Resources/AppIcon.icns").path]
try tool.run()
tool.waitUntilExit()
exit(tool.terminationStatus)
