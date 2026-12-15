import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

@main
enum RenderAppIcon {
    static func main() {
        let destination = URL(fileURLWithPath: CommandLine.arguments[1])
        let writer = CGImageDestinationCreateWithURL(destination as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(writer, KindleIcon.render(.matcha), nil)
        precondition(CGImageDestinationFinalize(writer))
    }
}
