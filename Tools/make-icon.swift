// Draws the HeywoodVNC app icon into an .iconset folder (then turned into .icns by iconutil).
// Usage: swift make-icon.swift <output.iconset>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func draw(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    // Rounded-square background, deep teal gradient.
    let inset = s * 0.1
    let bg = NSBezierPath(roundedRect: NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset),
                          xRadius: s * 0.18, yRadius: s * 0.18)
    NSGradient(starting: NSColor(red: 0.10, green: 0.55, blue: 0.62, alpha: 1),
               ending: NSColor(red: 0.05, green: 0.25, blue: 0.40, alpha: 1))!.draw(in: bg, angle: -90)

    // Monitor.
    let screen = NSRect(x: s * 0.24, y: s * 0.38, width: s * 0.52, height: s * 0.34)
    NSColor.white.setFill()
    NSBezierPath(roundedRect: screen, xRadius: s * 0.03, yRadius: s * 0.03).fill()
    NSColor(red: 0.08, green: 0.40, blue: 0.50, alpha: 1).setFill()
    NSBezierPath(roundedRect: screen.insetBy(dx: s * 0.025, dy: s * 0.025), xRadius: s * 0.015, yRadius: s * 0.015).fill()
    NSColor.white.setFill()
    NSBezierPath(rect: NSRect(x: s * 0.46, y: s * 0.30, width: s * 0.08, height: s * 0.08)).fill()
    NSBezierPath(roundedRect: NSRect(x: s * 0.36, y: s * 0.27, width: s * 0.28, height: s * 0.04),
                 xRadius: s * 0.02, yRadius: s * 0.02).fill()

    // "H" on the screen.
    let font = NSFont.systemFont(ofSize: s * 0.22, weight: .heavy)
    let h = NSAttributedString(string: "H", attributes: [.font: font, .foregroundColor: NSColor.white])
    let size = h.size()
    h.draw(at: NSPoint(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2))

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    try draw(base).write(to: out.appendingPathComponent("icon_\(base)x\(base).png"))
    try draw(base * 2).write(to: out.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
