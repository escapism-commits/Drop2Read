import AppKit

enum KindleTheme: String, CaseIterable {
    case black = "Black"
    case graphite = "Graphite"
    case ube = "Ube"
    case fig = "Fig"
    case raspberry = "Raspberry"
    case matcha = "Matcha"
    case jade = "Jade"
    case seaglass = "Seaglass Green"
    case alpine = "Alpine Sky"

    // One switch for the palette and stored preference. Keep the saved choice intact.
    static let selectionEnabled = false
    static var current: KindleTheme = .matcha

    static func load(from defaults: UserDefaults) -> KindleTheme {
        guard selectionEnabled else { return .matcha }
        return defaults.string(forKey: "KindleTheme").flatMap(Self.init(rawValue:)) ?? .matcha
    }

    func save(to defaults: UserDefaults) {
        guard Self.selectionEnabled else { return }
        defaults.set(rawValue, forKey: "KindleTheme")
    }

    private static func color(_ rgb: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
                blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }

    // Swatches approximate the cases. The darker tone keeps controls legible on white.
    private var colors: (swatch: Int, accent: Int, top: Int) {
        switch self {
        case .black: (0x222326, 0x242529, 0x54555B)
        case .graphite: (0x686B72, 0x515762, 0x929AA5)
        case .ube: (0xB9AAE4, 0x7355A4, 0xB8A0DD)
        case .fig: (0x71394D, 0x6E324B, 0xAC6980)
        case .raspberry: (0xC93D70, 0xA72A5F, 0xE66E99)
        case .matcha: (0xB6C7A0, 0x6E8A57, 0x9EB075)
        case .jade: (0x368C79, 0x246C5C, 0x65AD92)
        case .seaglass: (0xA3CEBF, 0x37786E, 0x8ACABC)
        case .alpine: (0xA5CDE8, 0x406F9D, 0x93C5E7)
        }
    }

    var swatch: NSColor { Self.color(colors.swatch) }
    var checkmarkColor: NSColor {
        switch self {
        case .black: Self.color(0xFFFFFF)
        case .graphite: Self.color(0xE4E6EB)
        case .ube: Self.color(0x534078)
        case .fig: Self.color(0xF7DBE6)
        case .raspberry: Self.color(0xFFE2ED)
        case .matcha: Self.color(0x425C36)
        case .jade: Self.color(0xD7FFF4)
        case .seaglass: Self.color(0x245C52)
        case .alpine: Self.color(0x305878)
        }
    }

    var languageForeground: NSColor {
        switch self {
        case .black: Self.color(0xFFFFFF)
        case .graphite: Self.color(0xF5F7FF)
        case .ube: Self.color(0x422D67)
        case .fig: Self.color(0xFFEAF2)
        case .raspberry: Self.color(0xFFFAFD)
        case .matcha: Self.color(0x304724)
        case .jade: Self.color(0x00110D)
        case .seaglass: Self.color(0x164D43)
        case .alpine: Self.color(0x23496A)
        }
    }
    var accent: NSColor {
        self == .matcha ? NSColor(srgbRed: 0.43, green: 0.54, blue: 0.34, alpha: 1) : Self.color(colors.accent)
    }
    var actionFill: NSColor {
        NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? strong : accent
    }

    var strong: NSColor {
        self == .matcha ? NSColor(srgbRed: 0.26, green: 0.36, blue: 0.21, alpha: 1)
                        : accent.blended(withFraction: 0.22, of: .black) ?? accent
    }
    var background: NSColor {
        self == .matcha ? NSColor(srgbRed: 0.937, green: 0.955, blue: 0.9, alpha: 1)
                        : .white.blended(withFraction: 0.12, of: accent) ?? .white
    }
    var selection: NSColor {
        self == .matcha ? NSColor(srgbRed: 0.86, green: 0.90, blue: 0.80, alpha: 1)
                        : .white.blended(withFraction: 0.23, of: accent) ?? background
    }
    var gradientTop: NSColor {
        self == .matcha ? NSColor(srgbRed: 0.62, green: 0.69, blue: 0.46, alpha: 1) : Self.color(colors.top)
    }

    func status(_ color: NSColor) -> NSColor {
        self == .matcha ? color : color.blended(withFraction: 0.14, of: strong) ?? color
    }

    @MainActor private static var cachedIcon: (theme: KindleTheme, image: NSImage)?
    @MainActor var icon: NSImage {
        if let cached = Self.cachedIcon, cached.theme == self { return cached.image }
        let image = NSImage(cgImage: KindleIcon.render(self), size: NSSize(width: 512, height: 512))
        Self.cachedIcon = (self, image)
        return image
    }
}

enum KindleIcon {
    static func render(_ theme: KindleTheme) -> CGImage {
        let size = 1024
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let canvas = CGContext(
            data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!

        func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> CGColor {
            CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
        }

        func rounded(_ rect: CGRect, radius: CGFloat) -> CGPath {
            CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        }

        let tile = rounded(CGRect(x: 86, y: 92, width: 852, height: 852), radius: 197)
        canvas.saveGState()
        canvas.setShadow(offset: CGSize(width: 0, height: -19), blur: 39, color: theme == .matcha ? color(0.13, 0.19, 0.10, 0.30) : theme.strong.withAlphaComponent(0.30).cgColor)
        canvas.setFillColor(theme == .matcha ? color(0.43, 0.53, 0.34) : theme.accent.cgColor)
        canvas.addPath(tile)
        canvas.fillPath()
        canvas.restoreGState()

        canvas.saveGState()
        canvas.addPath(tile)
        canvas.clip()
        let gradient = CGGradient(
            colorsSpace: space,
            colors: [theme.gradientTop.cgColor, theme.accent.cgColor] as CFArray,
            locations: nil
        )!
        canvas.drawLinearGradient(gradient, start: CGPoint(x: 338, y: 944), end: CGPoint(x: 712, y: 92), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        canvas.restoreGState()

        canvas.setFillColor(color(1, 1, 1))
        KindleGlyph.draw(in: canvas)

        return canvas.makeImage()!
    }
}
