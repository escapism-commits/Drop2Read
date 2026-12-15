import AppKit

// The two icon positions are shared with Layout.py. Finder draws the real icons.
let canvas = NSImage(size: NSSize(width: 640, height: 384))
canvas.lockFocus()
let green = NSColor(srgbRed: 0.35, green: 0.46, blue: 0.26, alpha: 1)
let ink = NSColor(srgbRed: 0.15, green: 0.20, blue: 0.12, alpha: 1)
let background = NSRect(origin: .zero, size: canvas.size)
NSColor(srgbRed: 0.98, green: 0.985, blue: 0.963, alpha: 1).setFill()
background.fill()
NSColor(srgbRed: 0.917, green: 0.944, blue: 0.86, alpha: 1).setFill()
NSRect(x: 0, y: 272, width: 640, height: 112).fill()
func label(_ text: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat, weight: NSFont.Weight, color: NSColor) {
    (text as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color])
}
label("Отправить в Kindle", 36, 308, size: 31, weight: .bold, color: ink)
if let context = NSGraphicsContext.current?.cgContext {
    context.setFillColor(green.withAlphaComponent(0.35).cgColor)
    for (x,y,w) in [(539,325,57),(586,352,23),(486,313,20),(573,298,12)] {
        KindleGlyph.drawSpark(in: context, center: CGPoint(x: x, y: y), diameter: CGFloat(w))
    }
}
let arrow = NSBezierPath()
arrow.move(to: NSPoint(x: 280, y: 188))
arrow.line(to: NSPoint(x: 360, y: 188))
arrow.move(to: NSPoint(x: 346, y: 202))
arrow.line(to: NSPoint(x: 360, y: 188))
arrow.line(to: NSPoint(x: 346, y: 174))
arrow.lineWidth = 3
arrow.lineJoinStyle = .round
arrow.lineCapStyle = .round
green.setStroke()
arrow.stroke()
label("Перетащи приложение в папку «Программы»", 36, 44, size: 16, weight: .semibold, color: ink)
label("Drag the app to Applications", 36, 22, size: 14, weight: .regular, color: green)
canvas.unlockFocus()
try canvas.tiffRepresentation!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
