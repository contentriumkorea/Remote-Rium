import AppKit

// Two overlapping displays and a direction arrow. Render every icon size from
// paths to keep the silhouette legible in Finder and the Windows notification area.
func rgb(_ value: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(value >> 16) / 255, green: CGFloat((value >> 8) & 255) / 255,
            blue: CGFloat(value & 255) / 255, alpha: alpha)
}

func drawIcon(small: Bool) {
    // Smooth corners meet the four straight edges tangentially.
    let plate = NSBezierPath()
    plate.move(to: NSPoint(x: 512, y: 100))
    for _ in 0..<4 {
        plate.line(to: NSPoint(x: 626, y: 100))
        plate.curve(to: NSPoint(x: 867, y: 157), controlPoint1: NSPoint(x: 765, y: 100),
                    controlPoint2: NSPoint(x: 822, y: 112))
        plate.curve(to: NSPoint(x: 924, y: 398), controlPoint1: NSPoint(x: 912, y: 202),
                    controlPoint2: NSPoint(x: 924, y: 259))
        plate.line(to: NSPoint(x: 924, y: 512))
        var rotate = AffineTransform()
        rotate.translate(x: 512, y: 512)
        rotate.rotate(byDegrees: -90)
        rotate.translate(x: -512, y: -512)
        plate.transform(using: rotate)
    }
    plate.close()
    NSGradient(colors: [rgb(0x56c8ff), rgb(0x158afd), rgb(0x045bea), rgb(0x0746be)])!
        .draw(in: plate, angle: -74)
    NSGraphicsContext.saveGraphicsState()
    plate.addClip()
    rgb(0xffffff, 0.28).setStroke()
    plate.lineWidth = 12
    plate.stroke()

    let rear = NSBezierPath(roundedRect: NSRect(x: 218, y: 409, width: 460, height: 337),
                            xRadius: 57, yRadius: 57)
    NSGradient(starting: rgb(0xb4f4ff, 0.58), ending: rgb(0x1c8ef6, 0.3))!.draw(in: rear, angle: -75)
    rear.lineWidth = small ? 54 : 37
    rgb(0xffffff, 0.93).setStroke()
    rear.stroke()

    let front = NSBezierPath(roundedRect: NSRect(x: 354, y: 256, width: 474, height: 364),
                             xRadius: 68, yRadius: 68)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = rgb(0x00276e, 0.35)
    shadow.shadowBlurRadius = small ? 7 : 28
    shadow.shadowOffset = NSSize(width: 0, height: -10)
    shadow.set()
    NSColor.white.setFill()
    front.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: rgb(0xffffff), ending: rgb(0xd3ebff))!.draw(in: front, angle: -84)
    rgb(0xffffff, 0.92).setStroke()
    front.lineWidth = 6
    front.stroke()

    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 505, y: 352))
    arrow.line(to: NSPoint(x: 677, y: 524))
    arrow.move(to: NSPoint(x: 520, y: 524))
    arrow.line(to: NSPoint(x: 677, y: 524))
    arrow.line(to: NSPoint(x: 677, y: 367))
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    arrow.lineWidth = small ? 60 : 48
    rgb(0x076ae5).setStroke()
    arrow.stroke()
    NSGraphicsContext.restoreGraphicsState()
}

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let ctx = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        let ratio = CGFloat(pixels) / 1024
        ctx.cgContext.scaleBy(x: ratio, y: ratio)
        drawIcon(small: pixels <= 32)
        NSGraphicsContext.restoreGraphicsState()
        let file = "icon_\(size)x\(size)" + (scale == 1 ? "" : "@2x") + ".png"
        try rep.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(file))
    }
}
