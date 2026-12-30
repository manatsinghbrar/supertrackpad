// Draws the app icon. After a change, run from the project folder: swift Icon/draw.swift
import AppKit

let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("SuperTrackpad.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

/// Two fingers marking the corners of a window, on a 1024-point canvas with Apple's standard margins.
/// `scale` is for the shadow, which ignores the canvas scale.
func draw(scale: CGFloat) {
    let plate = NSBezierPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGradient(starting: NSColor(white: 0.24, alpha: 1), ending: NSColor(white: 0.09, alpha: 1))!.draw(in: plate, angle: -90)

    let window = CGRect(x: 290, y: 330, width: 444, height: 364)
    let shape = NSBezierPath(roundedRect: window, xRadius: 56, yRadius: 56)
    NSGradient(starting: NSColor(red: 0.25, green: 0.62, blue: 1, alpha: 1),
               ending: NSColor(red: 0.04, green: 0.40, blue: 0.86, alpha: 1))!.draw(in: shape, angle: -90)

    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.45)
    shadow.shadowBlurRadius = 40 * scale
    shadow.shadowOffset = CGSize(width: 0, height: -12 * scale)
    shadow.set()
    NSColor.white.setFill()
    for corner in [CGPoint(x: window.minX, y: window.maxY), CGPoint(x: window.maxX, y: window.minY)] {
        NSBezierPath(ovalIn: CGRect(x: corner.x - 82, y: corner.y - 82, width: 164, height: 164)).fill()
    }
}

for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                      samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let canvasScale = CGFloat(pixels) / 1024
        NSGraphicsContext.current!.cgContext.scaleBy(x: canvasScale, y: canvasScale)
        draw(scale: canvasScale)
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: iconset.appendingPathComponent(name))
    }
}

let iconutil = try Process.run(URL(fileURLWithPath: "/usr/bin/iconutil"),
                               arguments: ["-c", "icns", iconset.path, "-o", "Icon/AppIcon.icns"])
iconutil.waitUntilExit()
exit(iconutil.terminationStatus)
