import AppKit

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
        let plate = NSBezierPath(
            roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 188, yRadius: 188)
        NSGradient(
            starting: NSColor(srgbRed: 0.19, green: 0.24, blue: 0.27, alpha: 1),
            ending: NSColor(srgbRed: 0.035, green: 0.045, blue: 0.06, alpha: 1))!.draw(in: plate, angle: -60)
        NSColor(white: 1, alpha: 0.2).setStroke()
        plate.lineWidth = 6
        plate.stroke()
        let mint = NSColor(srgbRed: 0.61, green: 0.94, blue: 0.81, alpha: 1)
        let back = NSBezierPath(
            roundedRect: NSRect(x: 231, y: 407, width: 428, height: 310), xRadius: 56, yRadius: 56)
        NSColor(white: 0.95, alpha: 0.91).setStroke()
        back.lineWidth = 46
        back.stroke()
        let front = NSBezierPath(
            roundedRect: NSRect(x: 365, y: 279, width: 428, height: 310), xRadius: 56, yRadius: 56)
        NSColor(srgbRed: 0.08, green: 0.13, blue: 0.15, alpha: 1).setFill()
        front.fill()
        front.lineWidth = 46
        mint.setStroke()
        front.stroke()
        let arrow = NSBezierPath()
        arrow.move(to: NSPoint(x: 504, y: 366))
        arrow.line(to: NSPoint(x: 644, y: 506))
        arrow.move(to: NSPoint(x: 527, y: 506))
        arrow.line(to: NSPoint(x: 644, y: 506))
        arrow.line(to: NSPoint(x: 644, y: 389))
        arrow.lineCapStyle = .round
        arrow.lineJoinStyle = .round
        arrow.lineWidth = 45
        arrow.stroke()
        NSGraphicsContext.restoreGraphicsState()
        let file = "icon_\(size)x\(size)" + (scale == 1 ? "" : "@2x") + ".png"
        try rep.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(file))
    }
}
