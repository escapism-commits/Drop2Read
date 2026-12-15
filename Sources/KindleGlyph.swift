import CoreGraphics

// Original icon coordinates. The bezel and spark are the only filled areas.
enum KindleGlyph {
    static let bounds = CGRect(x: 285, y: 219, width: 454, height: 598)

    static func draw(in canvas: CGContext) {
        func rounded(_ rect: CGRect, radius: CGFloat) -> CGPath {
            CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        }

        canvas.addPath(rounded(bounds, radius: 49))
        canvas.addPath(rounded(CGRect(x: 320, y: 296, width: 384, height: 482), radius: 12))
        canvas.fillPath(using: .evenOdd)

        // Centre of the display, slightly above the centre of the bezel.
        drawSpark(in: canvas, center: CGPoint(x: 512, y: 537), diameter: 224)
    }

    static func drawSpark(in canvas: CGContext, center: CGPoint, diameter: CGFloat) {
        canvas.saveGState()
        canvas.translateBy(x: center.x, y: center.y)
        canvas.scaleBy(x: diameter / 224, y: diameter / 224)
        canvas.move(to: CGPoint(x: -112, y: 0))
        for _ in 0..<4 {
            canvas.addCurve(to: CGPoint(x: 0, y: 112),
                            control1: CGPoint(x: -29, y: 16),
                            control2: CGPoint(x: -16, y: 29))
            canvas.rotate(by: -.pi / 2)
        }
        canvas.closePath()
        canvas.fillPath()
        canvas.restoreGState()
    }
}
