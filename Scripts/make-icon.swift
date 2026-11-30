import AppKit

// Draws CardDock's original mark (a fanned card stack with a check) at every size macOS needs,
// into an .iconset folder that `iconutil` turns into Resources/CardDock.icns.
let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
func icon(_ size: Int) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let scale = CGFloat(size) / 1024
    let transform = NSAffineTransform(); transform.scale(by: scale); transform.concat()
    let ink = NSColor(red: 0.12, green: 0.20, blue: 0.23, alpha: 1)
    // Rounded tile, like other Mac icons.
    ink.setFill()
    NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185).fill()
    let center = NSPoint(x: 512, y: 470)
    for (angle, alpha) in [(-14.0, 0.35), (-5.0, 0.65), (5.0, 1.0)] {
        NSGraphicsContext.saveGraphicsState()
        let turn = NSAffineTransform()
        turn.translateX(by: center.x, yBy: center.y); turn.rotate(byDegrees: angle); turn.translateX(by: -center.x, yBy: -center.y)
        turn.concat()
        NSColor(red: 0.83, green: 0.91, blue: 0.77, alpha: alpha).setFill()
        NSBezierPath(roundedRect: NSRect(x: 262, y: 300, width: 500, height: 360), xRadius: 44, yRadius: 44).fill()
        NSGraphicsContext.restoreGraphicsState()
    }
    let turn = NSAffineTransform()
    turn.translateX(by: center.x, yBy: center.y); turn.rotate(byDegrees: 5); turn.translateX(by: -center.x, yBy: -center.y)
    turn.concat()
    ink.setStroke()
    let tick = NSBezierPath(); tick.lineWidth = 34; tick.lineCapStyle = .round; tick.lineJoinStyle = .round
    tick.move(to: NSPoint(x: 420, y: 480)); tick.line(to: NSPoint(x: 490, y: 410)); tick.line(to: NSPoint(x: 620, y: 560)); tick.stroke()
    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])!
}
for size in [16, 32, 128, 256, 512] {
    try icon(size).write(to: root.appendingPathComponent("icon_\(size)x\(size).png"))
    try icon(size * 2).write(to: root.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
