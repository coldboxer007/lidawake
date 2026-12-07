// Draws the app icon: a sun rising over a closed laptop lid on a night gradient. Run: swift tools/make-icon.swift
import AppKit
let size = 1024.0
let img = NSImage(size: NSSize(width: size, height: size), flipped: false) { r in
    let tile = NSBezierPath(roundedRect: r.insetBy(dx: 100, dy: 100), xRadius: 185, yRadius: 185)
    NSGradient(colors: [NSColor(red: 0.16, green: 0.13, blue: 0.42, alpha: 1), NSColor(red: 0.05, green: 0.05, blue: 0.16, alpha: 1)])!.draw(in: tile, angle: -90)
    NSGraphicsContext.current!.saveGraphicsState(); tile.addClip()
    let sun = NSBezierPath(ovalIn: NSRect(x: 312, y: 330, width: 400, height: 400))
    NSGradient(colors: [NSColor(red: 1, green: 0.8, blue: 0.3, alpha: 1), NSColor(red: 1, green: 0.42, blue: 0.1, alpha: 1)])!.draw(in: sun, angle: -90)
    NSGradient(colors: [NSColor(red: 1, green: 0.6, blue: 0.2, alpha: 0.35), .clear])!.draw(in: NSBezierPath(ovalIn: NSRect(x: 160, y: 180, width: 704, height: 704)), relativeCenterPosition: .zero)
    // the closed lid: a flat slab across the lower third, hiding the bottom of the sun
    NSColor(red: 0.78, green: 0.8, blue: 0.86, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 150, y: 300, width: 724, height: 70), xRadius: 22, yRadius: 22).fill()
    NSColor(red: 0.08, green: 0.07, blue: 0.2, alpha: 1).setFill()
    NSBezierPath(rect: NSRect(x: 100, y: 100, width: 824, height: 200)).fill()
    NSColor(red: 0.55, green: 0.57, blue: 0.65, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 430, y: 300, width: 164, height: 18), xRadius: 9, yRadius: 9).fill()
    NSGraphicsContext.current!.restoreGraphicsState()
    return true
}
let dir = "build/AppIcon.iconset"
try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
for s in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = s * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        img.draw(in: NSRect(x: 0, y: 0, width: px, height: px)); NSGraphicsContext.restoreGraphicsState()
        try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(dir)/icon_\(s)x\(s)\(scale == 2 ? "@2x" : "").png"))
    }
}
let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", dir, "-o", "app/AppIcon.icns"]; try! p.run(); p.waitUntilExit()
print("wrote app/AppIcon.icns")
