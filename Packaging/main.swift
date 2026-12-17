import AppKit

// Finder supplies both draggable icons and their localized captions.
func background(scale: Int) -> NSBitmapImageRep {
    let size = NSSize(width: 640, height: 384)
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 640 * scale, pixelsHigh: 384 * scale,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)!
    bitmap.size = size
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let green = NSColor(srgbRed: 0.32, green: 0.44, blue: 0.22, alpha: 1)
    let ink = NSColor(srgbRed: 0.14, green: 0.21, blue: 0.12, alpha: 1)
    let paper = NSColor(srgbRed: 0.99, green: 0.99, blue: 0.965, alpha: 1)
    let mint = NSColor(srgbRed: 0.90, green: 0.945, blue: 0.83, alpha: 1)
    NSGradient(starting: paper, ending: mint)!.draw(in: NSRect(origin: .zero, size: size), angle: 90)
    func label(_ text: String, y: CGFloat, size: CGFloat, weight: NSFont.Weight, color: NSColor) {
        let style: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: weight),
                                                    .foregroundColor: color]
        let width = (text as NSString).size(withAttributes: style).width
        (text as NSString).draw(at: NSPoint(x: round(320 - width / 2), y: y), withAttributes: style)
    }
    label("Перетащи приложение в «Программы»", y: 306, size: 24, weight: .semibold, color: ink)
    label("Drag the app to Applications", y: 278, size: 16, weight: .regular, color: green)
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 274, y: 176))
    arrow.line(to: NSPoint(x: 366, y: 176))
    arrow.move(to: NSPoint(x: 350, y: 192))
    arrow.line(to: NSPoint(x: 366, y: 176))
    arrow.line(to: NSPoint(x: 350, y: 160))
    arrow.lineWidth = 4
    arrow.lineJoinStyle = .round
    arrow.lineCapStyle = .round
    green.setStroke()
    arrow.stroke()
    if let context = NSGraphicsContext.current?.cgContext {
        context.setFillColor(green.withAlphaComponent(0.35).cgColor)
        for (x,y,w) in [(50,343,31),(74,323,12),(590,288,26),(568,303,10)] {
            KindleGlyph.drawSpark(in: context, center: CGPoint(x: x, y: y), diameter: CGFloat(w))
        }
    }
    return bitmap
}

let reps = [background(scale: 1), background(scale: 2)]
try NSBitmapImageRep.tiffRepresentationOfImageReps(in: reps)!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
