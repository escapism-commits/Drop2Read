import AppKit
import QuartzCore

enum KindleInterface {
    static func mailSetupAlert() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = localized("Добавь адрес в «Почту»", "Add your address in Mail")
        alert.informativeText = localized(
            "Выбери почтовый сервис и войди в свою учётную запись. Если окно выбора не появилось, нажми Почта → Добавить учётную запись…\n\nЗатем вернись в Drop2Read.",
            "Choose your email provider and sign in. If the list of providers doesn’t appear, choose Mail → Add Account…\n\nThen return to Drop2Read.")
        alert.addButton(withTitle: localized("Открыть «Почту»", "Open Mail"))
        alert.addButton(withTitle: localized("Отмена", "Cancel"))
        return alert
    }

    static func guideArrowColor(for theme: KindleTheme) -> NSColor {
        let light = theme.lightAccent
        let tint = theme.accent.blended(withFraction: 0.10, of: .white) ?? theme.accent
        return tint.inDarkMode(light)
    }

    static func badge(symbol: String, frame: NSRect) -> NSBox {
        let badge = NSBox(frame: frame)
        badge.boxType = .custom
        badge.borderWidth = 0
        badge.cornerRadius = frame.width * 0.26
        badge.contentViewMargins = .zero
        badge.fillColor = KindleTheme.current.panelBackground

        let icon = NSImageView(frame: NSRect(
            x: frame.width * 0.24, y: frame.height * 0.24,
            width: frame.width * 0.52, height: frame.height * 0.52
        ))
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.contentTintColor = KindleTheme.current.emphasis
        badge.contentView?.addSubview(icon)
        return badge
    }

    static func status(_ message: String, symbol: String, helpTarget: AnyObject? = nil, helpAction: Selector? = nil, helpTitle: String? = nil) -> NSPanel {
        let label = NSTextField(labelWithString: message)
        label.font = .systemFont(ofSize: 14, weight: .semibold)
        label.sizeToFit()

        let link = PointingHandButton(title: helpTitle ?? localized("Книга не появилась на Kindle?", "Book missing on Kindle?"), target: helpTarget, action: helpAction)
        link.isBordered = false
        link.setAccessibilityRole(.link)
        link.attributedTitle = settingsLink(link.title)
        link.sizeToFit()
        let size = NSSize(width: max(ceil(label.frame.width), helpAction == nil ? 0 : link.frame.width) + 71, height: 62)
        let bounds = NSRect(origin: .zero, size: size)
        let panel = NSPanel(contentRect: bounds, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.ignoresMouseEvents = helpAction == nil

        let card = NSBox(frame: bounds)
        card.boxType = .custom
        card.cornerRadius = 16
        card.contentViewMargins = .zero
        card.fillColor = .canvas
        card.borderColor = .separatorColor
        card.borderWidth = 1
        panel.contentView = card

        card.contentView?.addSubview(badge(symbol: symbol, frame: NSRect(x: 14, y: 14, width: 34, height: 34)))
        label.frame.origin = NSPoint(x: 58, y: (size.height - label.frame.height) / 2)
        card.contentView?.addSubview(label)
        if helpAction != nil {
            label.frame.origin.y += 10
            link.frame.origin = NSPoint(x: 58, y: 7)
            card.contentView?.addSubview(link)
        }

        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let frame = screen?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: frame.maxX - size.width - 18, y: frame.maxY - size.height - 18))
        }
        return panel
    }
}

extension NSColor {
    func inDarkMode(_ dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : self
        }
    }

    static let graphiteAction = NSColor(srgbRed: 0.39, green: 0.39, blue: 0.42, alpha: 1)
    static let graphitePanel = NSColor(srgbRed: 0.18, green: 0.18, blue: 0.195, alpha: 1)
    static let canvas = NSColor.white.inDarkMode(NSColor(srgbRed: 0.125, green: 0.125, blue: 0.135, alpha: 1))
    static let fieldSurface = NSColor.white.inDarkMode(NSColor(white: 0.21, alpha: 1))
}

extension KindleTheme {
    var controlOutline: NSColor {
        // Keep the stroke opaque over both selected and unselected backgrounds.
        (strong.blended(withFraction: 0.45, of: .white) ?? strong).inDarkMode(NSColor(white: 0.58, alpha: 1))
    }

    var lightAccent: NSColor { NSColor(white: 0.88, alpha: 1) }
    var emphasis: NSColor { strong.inDarkMode(lightAccent) }
    var panelBackground: NSColor {
        background.inDarkMode(.graphitePanel)
    }
    var textSelection: NSColor { selection.inDarkMode(.graphiteAction) }
}

var accent: NSColor {
    let theme = KindleTheme.current
    return theme.accent.inDarkMode(theme.lightAccent)
}

func settingsLink(_ title: String, underlined: Bool = true, font: NSFont = .systemFont(ofSize: 14), color: NSColor = accent) -> NSAttributedString {
    let result = NSMutableAttributedString(string: title, attributes: [.font: font, .foregroundColor: color])
    if underlined {
        let label = title.drop(while: { $0 == "‹" || $0.isWhitespace })
        let text = label.prefix(while: { $0 != "↗" }).trimmingCharacters(in: .whitespaces)
        if !text.isEmpty {
            result.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue,
                                range: (title as NSString).range(of: text))
        }
    }
    return result
}

private final class SaveAddressButton: PointingHandButton {
    private var hovered = false { didSet { needsDisplay = true } }

    func configure() {
        isBordered = false
        font = .systemFont(ofSize: 12, weight: .semibold)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.inVisibleRect, .mouseEnteredAndExited, .activeInKeyWindow],
                                      owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
    override var isHidden: Bool { didSet { if isHidden { hovered = false } } }

    override func draw(_ dirtyRect: NSRect) {
        let theme = KindleTheme.current
        let tint = theme.strong.inDarkMode(.graphiteAction)
        let fill = isHighlighted ? tint.shadow(withLevel: 0.2) : hovered ? tint.highlight(withLevel: 0.1) : tint
        (fill ?? tint).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 4, yRadius: 4).fill()
        let ink = NSColor.white
        let text = NSAttributedString(string: title, attributes: [.font: font ?? NSFont.systemFont(ofSize: 12), .foregroundColor: ink])
        let start = round(bounds.midX - (text.size().width + 15) / 2)
        let check = NSBezierPath()
        check.move(to: NSPoint(x: start, y: bounds.midY))
        check.line(to: NSPoint(x: start + 3, y: bounds.midY + 3))
        check.line(to: NSPoint(x: start + 9, y: bounds.midY - 3.5))
        check.lineWidth = 1.6
        check.lineCapStyle = .round
        check.lineJoinStyle = .round
        ink.setStroke()
        check.stroke()
        text.draw(at: NSPoint(x: start + 15, y: round(bounds.midY - text.size().height / 2)))
    }
}

class DonationButton: PointingHandButton {}

class PointingHandButton: NSButton {
    override func resetCursorRects() {
        // AppKit restores the previous cursor when the pointer leaves this rectangle.
        addCursorRect(bounds, cursor: .pointingHand)
    }
}

// AppKit handles selection, keyboard navigation and VoiceOver. Draw a persistent
// divider because the standard style hides it beside the selected segment.
final class LanguagePicker: NSSegmentedControl {
    func titleFont(forSegment index: Int) -> NSFont {
        .systemFont(ofSize: font?.pointSize ?? 12, weight: isSelected(forSegment: index) ? .medium : .regular)
    }

    override func draw(_ dirtyRect: NSRect) {
        let theme = KindleTheme.current
        let border = theme.controlOutline
        let thickness: CGFloat = 1
        let inset = thickness / 2
        let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: inset, dy: inset + 0.5), xRadius: 6, yRadius: 6)
        outline.lineWidth = thickness
        NSGraphicsContext.saveGraphicsState()
        outline.addClip()
        NSColor.fieldSurface.setFill()
        bounds.fill()
        let scale = NSGraphicsContext.current?.cgContext.convertToDeviceSpace(CGSize(width: 1, height: 0)).width ?? 1
        let divider = { (offset: CGFloat) in ((offset - inset) * scale).rounded() / scale }
        let width = bounds.width / CGFloat(segmentCount)
        for index in 0..<segmentCount {
            let frame = NSRect(x: CGFloat(index) * width, y: 0, width: width, height: bounds.height)
            let selected = isSelected(forSegment: index)
            if selected {
                theme.swatch.inDarkMode(.graphiteAction).setFill()
                frame.fill()
            }
            let title = NSAttributedString(string: label(forSegment: index) ?? "", attributes: [
                .font: titleFont(forSegment: index),
                .foregroundColor: selected ? theme.languageForeground.inDarkMode(.white) : NSColor.labelColor
            ])
            let size = title.size()
            // Center visible glyphs between the inner edges of the stroke and divider.
            let ink = CTLineGetBoundsWithOptions(CTLineCreateWithAttributedString(title), .useGlyphPathBounds)
            let left = index == 0 ? thickness : divider(frame.minX) + thickness
            let right = index == segmentCount - 1 ? bounds.maxX - thickness : divider(frame.maxX)
            let center = (left + right) / 2
            title.draw(at: NSPoint(x: center - ink.midX, y: frame.midY - size.height / 2))
        }
        border.setFill()
        for index in 1..<segmentCount {
            NSRect(x: divider(CGFloat(index) * width), y: 0, width: thickness, height: bounds.height).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        border.setStroke()
        outline.stroke()
    }
}

private final class AppearanceRows: NSView {
    static let spacing: CGFloat = KindleTheme.selectionEnabled ? 43 : 0
    let languages = LanguagePicker(frame: NSRect(x: 0, y: 4, width: 88, height: 24))
    var swatches: [NSButton] = []

    override func layout() {
        super.layout()
        let available = bounds.width
        let count = CGFloat(swatches.count)
        let labelWidth = (subviews.compactMap { ($0 as? NSTextField)?.frame.maxX }.max() ?? 0) + 10
        guard count > 0 else {
            languages.frame.origin.x = labelWidth + 4
            return
        }
        let step = min(28, floor((available - labelWidth) / count))
        // Each swatch is inset 4 pt inside a 28 pt image.
        languages.frame.origin.x = labelWidth + round(4 * step / 28)
        for (index, button) in swatches.enumerated() {
            button.frame = NSRect(x: labelWidth + CGFloat(index) * step, y: Self.spacing + 2, width: step, height: 28)
        }
    }
}

private final class DonationQRButton: DonationButton {
    override func draw(_ dirtyRect: NSRect) {
        guard let image else { return }
        // 33 modules plus two white modules on each side. The light footer
        // supplies the margin. Keep the PNG's white border against a dark footer.
        let source = NSRect(origin: .zero, size: image.size)
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let inset = dark ? 0 : source.width * 2 / 37
        image.draw(in: bounds, from: source.insetBy(dx: inset, dy: inset), operation: .copy,
                   fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
    }
}

final class DonationFooter: NSView {
    private static let codeSize: CGFloat = 96
    static let height: CGFloat = codeSize + 2 * 28
    private var code: NSView?

    func installCode(_ view: NSView) {
        code = view
        addSubview(view)
        arrangeText()
    }

    private let title = NSTextField(wrappingLabelWithString: localized("Поддержите автора приложения", "Support the developer"))
    private let message = NSTextField(wrappingLabelWithString: "")
    let link = DonationButton(title: localized("Сказать спасибо на Boosty ↗", "Say thanks on Boosty ↗"), target: nil, action: nil)

    override init(frame: NSRect) {
        super.init(frame: frame)
        message.textColor = NSColor(srgbRed: 0.33, green: 0.33, blue: 0.33, alpha: 1).inDarkMode(.secondaryLabelColor)
        addSubview(title)
        addSubview(message)
        link.isBordered = false
        link.contentTintColor = accent
        link.setAccessibilityRole(.link)
        link.setAccessibilityLabel("Boosty")
        link.toolTip = localized("Открыть страницу доната на Boosty", "Open the donation page on Boosty")
        link.setAccessibilityHelp(link.toolTip)
        addSubview(link)
        arrangeText()
    }

    required init?(coder: NSCoder) { nil }

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        super.resizeSubviews(withOldSize: oldSize)
        arrangeText()
    }

    private func arrangeText() {
        let side = Self.codeSize
        let width = bounds.width - side - 16
        let compact = width < 280
        let font = NSFont.systemFont(ofSize: compact ? 13 : 14)
        title.font = .systemFont(ofSize: 16, weight: .semibold)
        message.font = font
        message.stringValue = localized("Если отправлять книги стало проще,\nбуду рада твоей поддержке.",
                                        "If sending books is easier now,\nI’d love your support")
        if compact { message.stringValue = message.stringValue.replacingOccurrences(of: "\n", with: " ") }
        link.attributedTitle = settingsLink(link.title, font: font)
        for label in [title, message] {
            label.preferredMaxLayoutWidth = width - 4
            label.frame.size = NSSize(width: width, height: ceil(label.intrinsicContentSize.height))
        }
        let caption = link.attributedTitle.size()
        let linkHeight = ceil(caption.height) + 4
        let textHeight = title.frame.height + message.frame.height + linkHeight
        let gap: CGFloat = 12
        let bottom = floor((bounds.height - textHeight) / 2) - gap
        link.frame = NSRect(x: 0, y: bottom, width: ceil(caption.width) + 4, height: linkHeight)
        message.frame.origin = NSPoint(x: 0, y: link.frame.maxY + gap)
        title.frame.origin = NSPoint(x: 0, y: message.frame.maxY + gap)
        code?.frame = NSRect(x: bounds.width - side, y: bounds.midY - side / 2, width: side, height: side)
    }
}

// Static labels pass clicks through to the draggable header beneath them.
final class HeaderLabel: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class HeaderBackground: NSView {
    static let brandFont: NSFont = {
        let base = NSFont.systemFont(ofSize: 36, weight: .medium)
        return base.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: 36) }
            ?? NSFont(name: "Georgia", size: 36) ?? base
    }()
    static let brandColor = NSColor(srgbRed: 34/255, green: 58/255, blue: 42/255, alpha: 1).inDarkMode(.labelColor)
    var languageFrame: NSRect = .zero

    func placePrivacyLink(_ link: NSButton, in content: NSView, rightEdge: CGFloat, centerY: CGFloat) {
        link.alignment = .right
        link.setFrameOrigin(NSPoint(x: rightEdge - link.frame.width, y: centerY - link.frame.height / 2))
        link.autoresizingMask = .minXMargin
        content.addSubview(link)
    }

    var textEnd: CGFloat = 0

    // Top-left coordinates in the 488 × 121 header.
    static let sparks: [(x: CGFloat, y: CGFloat, diameter: CGFloat, alpha: CGFloat)] = [
        (253, 72, 21, 0.169 * 0.85), (327, 47, 50, 0.2275 * 0.85), (411, 54, 24, 0.1885 * 0.85),
        (450, 28, 13, 0.286 * 0.85), (277, 28, 11, 0.195 * 0.85)
    ]

    override func draw(_ dirtyRect: NSRect) {
        let theme = KindleTheme.current
        theme.panelBackground.setFill()
        bounds.fill()
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let artworkWidth = Self.sparks.map { 488 - $0.x + $0.diameter / 2 }.max() ?? 1
        let scale = min(1, (bounds.width - textEnd - 8) / artworkWidth, bounds.height / 121)
        guard scale > 0 else { return }
        let ink = theme.accent.inDarkMode(NSColor(white: 0.76, alpha: 1))
        context.saveGState()
        for (x, y, diameter, alpha) in Self.sparks {
            // Scale from the top right so the lower spark clears the privacy link in narrow windows.
            let center = CGPoint(x: bounds.maxX - (488 - x) * scale, y: bounds.maxY - y * scale)
            // The wizard uses the space of the right-hand spark for its language picker.
            if languageFrame.contains(center) { continue }
            context.setFillColor(ink.withAlphaComponent(alpha).cgColor)
            KindleGlyph.drawSpark(in: context, center: center, diameter: diameter * scale)
        }
        context.restoreGState()
    }

    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }
}

private final class AddressPicker: NSButton {
    override func mouseDown(with event: NSEvent) {
        // NSButton only tracks releases within the chevron's own bounds.
        if bounds.contains(convert(event.locationInWindow, from: nil)) {
            super.mouseDown(with: event)
        } else if isEnabled {
            performClick(nil)
        }
    }
}

private final class AddressForm: NSView {
    var pickerAt: ((NSPoint) -> NSButton?)?

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        return pickerAt?(convert(point, from: superview)) ?? hit
    }
}

enum SetupChecks {
    static func pair(sender: String, recipient: String) -> [String] {
        [sender.lowercased(), recipient.lowercased()]
    }

    static func amazonAlert(sender: String, recipient: String) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = localized("Amazon разрешает письма с этого адреса?", "Is this sender approved by Amazon?")
        alert.informativeText = localized(
            "Отправитель: \(sender)\nKindle: \(recipient)\n\nВ аккаунте этой читалки открой Preferences → Personal Document Settings → Approved Personal Document Email List. Если отправителя нет в списке, добавь его. Иначе письмо может уйти, а книга не появится.\n\nПриложение запомнит твой ответ для этой пары адресов.",
            "Sender: \(sender)\nKindle: \(recipient)\n\nIn this Kindle’s Amazon account, open Preferences → Personal Document Settings → Approved Personal Document Email List. Add the sender if missing. Otherwise the email may be sent without the book arriving.\n\nThe app will remember your confirmation for this pair.")
        alert.accessoryView = AmazonActions(sender: sender)
        alert.addButton(withTitle: localized("Отмена", "Cancel"))
        alert.addButton(withTitle: localized("Адрес разрешён, отправить", "Sender approved, send"))
        alert.buttons[0].keyEquivalent = "\u{1b}"
        return alert
    }
}

// Keep the incoming form at its final size, pinned to the window top.
// Both screens, including their footers, stay fixed relative to the title bar.
final class SettingsReveal: NSView {
    private let startHeight: CGFloat
    private let endHeight: CGFloat

    init(from previous: SetupScreen, to settings: NSView) {
        startHeight = previous.bounds.height
        endHeight = settings.bounds.height
        super.init(frame: previous.bounds)
        autoresizingMask = [.width, .height]
        clipsToBounds = true
        wantsLayer = true
        alphaValue = 0
        settings.setFrameOrigin(NSPoint(x: 0, y: bounds.height - settings.frame.height))
        addSubview(settings)
    }

    required init?(coder: NSCoder) { nil }

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        guard let settings = subviews.first else { return }
        settings.setFrameOrigin(NSPoint(x: 0, y: bounds.height - settings.frame.height))
        let progress = (bounds.height - startHeight) / (endHeight - startHeight)
        alphaValue = min(1, max(0, progress))
        (superview as? SetupScreen)?.primary.alphaValue = max(0, 1 - 2 * progress)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.canvas.setFill()
        dirtyRect.fill()
    }
}

private final class SettingsWindow: NSWindow {
    override func animationResizeTime(_ newFrame: NSRect) -> TimeInterval { 0.2 }

    var onFocusChange: (() -> Void)?
    var onContentClick: ((NSPoint) -> Void)?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown { onContentClick?(event.locationInWindow) }
        super.sendEvent(event)
    }

    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        let changed = super.makeFirstResponder(responder)
        if changed { onFocusChange?() }
        return changed
    }
}

private final class AddressFieldCell: NSTextFieldCell {
    override func setUpFieldEditorAttributes(_ textObj: NSText) -> NSText {
        let editor = super.setUpFieldEditorAttributes(textObj)
        if let textView = editor as? NSTextView {
            textView.insertionPointColor = accent
            textView.selectedTextAttributes[.backgroundColor] = KindleTheme.current.textSelection
            textView.selectedTextAttributes[.foregroundColor] = NSColor.labelColor
        }
        return editor
    }
}

final class KindleSettingsWindow: NSWindowController, NSWindowDelegate, NSTextFieldDelegate {
    private static var closeMailTitle: String { localized("Закрывать Почту после отправки", "Quit Mail after sending") }
    private static var closeMailHelp: String {
        localized("При отправке книг через «Почту» она автоматически закроется, даже если была открыта заранее.",
                  "When you send books through Mail, it quits automatically afterward, even if it was already open.")
    }
    // Keep each Russian Kindle menu label together in the narrow popover and guide.
    private static let kindleEmailSectionRU = "Адрес электронной почты Kindle"
    private static let kindlePathRU = "«Все настройки» → «Ваша учётная запись» → «\(kindleEmailSectionRU)»"
    private static var recipientHelp: String { localized("На читалке открой \(kindlePathRU). Введи указанный там адрес, который заканчивается на @kindle.com.", "On your Kindle, open All Settings → Your Account → Send to Kindle Email. Enter the address ending in @kindle.com.") }
    private static var senderHelp: String { localized("Выбери адрес Gmail или «Почты» на Mac. Если его нет в списке, нажми «\(AddressMenu.addSenderTitle)». Лучше использовать адрес, на который зарегистрирован твой аккаунт Amazon.", "Choose a Gmail address or an address from Mail on this Mac. If it’s missing, select “\(AddressMenu.addSenderTitle)”. We recommend the address you use for your Amazon account.") }

    // Only the guide uses these breaks. Keep each separator one UTF-16 unit
    // so the original formatting ranges and navigation indices remain valid.
    private static func guideSpacing(_ value: String) -> String {
        let words = localized(
            "в|на|из|с|к|до|и|или|если|чтобы|не|to",
            "in|on|of|to|from|for|with|over|across|and|or|if|a|an|the|&"
        )
        let pattern = #"(?i)(?<![\p{L}\p{N}@.-])("# + words + #") (?=[\p{L}\p{N}«“@])"#
        return value.replacingOccurrences(of: pattern, with: "$1\u{00A0}", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\b(up|next) (?=to\b)"#, with: "$1\u{00A0}", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\bрядом (?=с\b)"#, with: "рядом\u{00A0}", options: .regularExpression)
            .replacingOccurrences(of: #"(\d+) (?=МБ|MB|файлов|files)"#, with: "$1\u{00A0}", options: .regularExpression)
    }

    static var setupWizardCommand: String { localized("Открыть мастер настройки…", "Open Setup Wizard…") }

    private static let stepIndent: CGFloat = 22

    private struct GuideHeading {
        let title: String
        let index: Int
        let section: Bool
    }

    // Measure the visible line edges after wrapping. The previous paragraph's
    // trailing space and any descenders are already included in the measured gap.
    private static func spaceGuideHeadings(_ headings: [GuideHeading], in view: NSTextView, previousBottoms: [Int: CGFloat]) -> CGFloat {
        guard let layout = view.layoutManager, let container = view.textContainer,
              let storage = view.textStorage else { return 24 }
        func edges(_ index: Int) -> (top: CGFloat, bottom: CGFloat) {
            let glyph = layout.glyphIndexForCharacter(at: index)
            var range = NSRange()
            let line = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &range)
            let chars = layout.characterRange(forGlyphRange: range, actualGlyphRange: nil)
            let run = CTLineCreateWithAttributedString(storage.attributedSubstring(from: chars))
            let ink = CTLineGetBoundsWithOptions(run, .useGlyphPathBounds)
            let baseline = line.minY + layout.location(forGlyphAt: glyph).y
            return (baseline - ink.maxY, baseline - ink.minY)
        }
        let sectionGap: CGFloat = 28
        let firstGap = (sectionGap - edges(0).top).rounded()
        let changes = headings.dropFirst().map { heading in
            let bottom = previousBottoms[heading.index] ?? edges(heading.index - 2).bottom
            let gap = edges(heading.index).top - bottom
            let extra = (heading.section ? sectionGap : 20) - gap
            return (heading.index, max(0, extra.rounded()))
        }
        storage.beginEditing()
        for (index, extra) in changes {
            let current = storage.attribute(.paragraphStyle, at: index, effectiveRange: nil)
            guard let style = (current as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle else { continue }
            style.paragraphSpacingBefore = extra
            let paragraph = (storage.string as NSString).paragraphRange(for: NSRange(location: index, length: 0))
            storage.addAttribute(.paragraphStyle, value: style, range: paragraph)
        }
        storage.endEditing()
        layout.ensureLayout(for: container)
        view.frame.size.height = ceil(layout.usedRect(for: container).maxY)
        return firstGap
    }

    private static func guideText(extensionHeight: CGFloat, gmailAvailable: Bool, width: CGFloat) -> (text: NSAttributedString, headings: [GuideHeading], hints: [(range: NSRange, indent: CGFloat)], examples: [Int], icons: [(index: Int, provider: SenderProvider)]) {
        var headings: [GuideHeading] = []
        var hints: [(range: NSRange, indent: CGFloat)] = []
        var examples: [Int] = []
        var icons: [(Int, SenderProvider)] = []
        let text = NSMutableAttributedString()
        let size = KindleSelection.maxMegabytes
        let count = KindleSelection.maxAttachments

        func heading(_ rawTitle: String, section: Bool = false) {
            let title = guideSpacing(rawTitle)
            headings.append(GuideHeading(title: title, index: text.length, section: section))
            let style = NSMutableParagraphStyle()
            style.paragraphSpacing = 10
            text.append(NSAttributedString(string: title + "\n", attributes: [
                .font: NSFont.systemFont(ofSize: section ? 17 : 14, weight: .bold),
                .foregroundColor: NSColor.labelColor, .paragraphStyle: style
            ]))
        }

        func paragraph(_ body: String, step: Int? = nil, hintIndent: CGFloat? = nil, emphasis: [String] = []) {
            let style = NSMutableParagraphStyle()
            style.lineSpacing = 3
            style.paragraphSpacing = hintIndent == nil ? 10 : 20
            let exampleHeight = step == 3 ? extensionHeight : (step == 1 || (step == 2 && !gmailAvailable) ? GuideFieldSnapshot.height : 0)
            if exampleHeight > 0 { style.paragraphSpacing += exampleHeight + 10 }
            if let hintIndent {
                style.paragraphSpacingBefore = 10
                style.firstLineHeadIndent = hintIndent + 12
                style.headIndent = hintIndent + 12
                style.tailIndent = -12
            }
            if step != nil {
                style.headIndent = stepIndent
                style.tabStops = [NSTextTab(textAlignment: .left, location: stepIndent)]
            }
            let prefix = step.map { "\($0).\t" } ?? ""
            let line = NSMutableAttributedString(string: prefix + guideSpacing(body) + "\n", attributes: [
                .font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor, .paragraphStyle: style
            ])
            for phrase in emphasis {
                let range = (line.string as NSString).range(of: guideSpacing(phrase))
                if range.location != NSNotFound {
                    line.addAttribute(.font, value: NSFont.systemFont(ofSize: 13, weight: .semibold), range: range)
                }
            }
            if let hintIndent {
                hints.append((NSRange(location: text.length, length: line.length - 1), hintIndent))
            }
            text.append(line)
            if exampleHeight > 0 { examples.append(text.length - 2) }
        }

        let command = AppLanguage.current.finderCommand
        heading(localized("О приложении", "About the app"), section: true)
        let methods = gmailAvailable ? localized("Gmail или «Почту» на Mac", "Gmail or Mail on your Mac")
                                     : localized("«Почту» на Mac", "Mail on your Mac")
        paragraph(localized(
            "По команде «\(command)» в контекстном меню Finder Drop2Read прикрепляет выбранные книги к письму и отправляет их на твой адрес Kindle через \(methods).",
            "When you choose “\(command)” from the Finder shortcut menu, Drop2Read attaches the selected books to an email and sends them to your Kindle address using \(methods)."),
            emphasis: [command])

        heading(localized("Мастер настройки", "Setup Wizard"), section: true)
        let wizardPath = "Drop2Read → \(setupWizardCommand)".replacingOccurrences(of: " ", with: "\u{00A0}")
        paragraph(localized(
            "Мастер поможет настроить Drop2Read за несколько простых шагов. Чтобы повторить настройку, в строке меню выбери \(wizardPath) Сохранённые адреса останутся на месте.",
            "The wizard guides you through setup in a few simple steps. To run it again, choose \(wizardPath) in the menu bar. Your saved addresses will stay in place."),
            emphasis: [wizardPath])

        heading(localized("Настройка вручную", "Manual setup"), section: true)
        heading(localized("Адрес Kindle и почта отправителя", "Kindle address and sender email"))
        paragraph(localized(
            "Чтобы получать книги на Kindle, введи его адрес в соответствующее поле. В это же поле можно добавить адреса других Kindle и при необходимости переключаться между ними.",
            "To receive books on your Kindle, enter its email address in the Kindle address field. You can add addresses for other Kindles in the same field and switch between them as needed."),
            step: 1, emphasis: [localized("адреса других Kindle", "addresses for other Kindles")])

        paragraph(localized(
            "Чтобы найти адрес Kindle, открой \(kindlePathRU). Там указан адрес, который заканчивается на @kindle.com.",
            "To find your Kindle address, go to All Settings → Your Account → Send to Kindle Email. The address shown there ends in @kindle.com."),
            hintIndent: stepIndent, emphasis: [localized(kindleEmailSectionRU, "Send to Kindle Email")])

        let addSender = AddressMenu.addSenderTitle
        let sender = localized(
            "В поле «Адрес отправителя» выбери свой почтовый адрес. Если его нет в списке, нажми «\(addSender)»",
            "In the Sender address field, choose your email address. If it’s missing, click “\(addSender)”")
        let senderEmphasis = [localized("Адрес отправителя", "Sender address"), addSender]
        let mailPermission = localized(
            "Разреши Drop2Read управлять «Почтой», чтобы загрузить адреса и отправлять книги.",
            "Allow Drop2Read to control Mail so it can list your addresses and send books.")
        if gmailAvailable {
            paragraph(sender + localized(" и выбери один из двух способов.", " and choose one of the two options."),
                      step: 2, emphasis: senderEmphasis)

            func option(_ provider: SenderProvider, title: String, caption: String, body: String) {
                let style = NSMutableParagraphStyle()
                style.firstLineHeadIndent = stepIndent + 27
                style.headIndent = style.firstLineHeadIndent
                style.paragraphSpacingBefore = 6
                style.lineSpacing = 3
                style.paragraphSpacing = provider == .mail ? GuideFieldSnapshot.height + 20 : 10
                icons.append((text.length, provider))
                let line = NSMutableAttributedString(string: guideSpacing(title), attributes: [
                    .font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.labelColor
                ])
                let detail = NSAttributedString(string: guideSpacing(caption), attributes: [
                    .font: NSFont.systemFont(ofSize: 12),
                    .foregroundColor: NSColor(white: 0.37, alpha: 1).inDarkMode(NSColor(white: 0.78, alpha: 1))
                ])
                // Keep the entire caption together when it needs a line of its own.
                let fits = line.size().width + 10 + detail.size().width <= width - style.headIndent
                line.append(NSAttributedString(string: fits ? "\u{2002}\u{2009}" : "\u{2028}",
                                               attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor]))
                line.append(detail)
                line.append(NSAttributedString(string: "\u{2028}" + guideSpacing(body) + "\n", attributes: [
                    .font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor
                ]))
                line.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: line.length))
                text.append(line)
            }

            let permission = GmailPermissionOverlay.permissionTitle
            option(.gmail, title: "Gmail", caption: localized("Напрямую, без запуска «Почты»", "Directly, without opening Mail"),
                   body: localized(
                    "Войди в Google. Если появится пункт «\(permission)», проверь, что рядом стоит галочка. Затем нажми «Продолжить».",
                    "Sign in to Google. If you see “\(permission)”, make sure the box next to it is checked. Then click “Continue”."))
            option(.mail, title: localized("Другая почта", "Other email"),
                   caption: localized("Через приложение «Почта» на Mac", "Using Mail on your Mac"), body: mailPermission)
            examples.append(text.length - 2)
        } else {
            paragraph(sender + ".\u{2028}" + mailPermission, step: 2, emphasis: senderEmphasis)
        }
        paragraph(localized(
            "Перед первой отправкой проверь адрес отправителя на сайте Amazon в разделе Manage Your Content and Devices → Preferences → Personal Document Settings. Если адреса нет в списке разрешённых, нажми Add a new e-mail address, введи адрес отправителя и нажми Add Address.",
            "Before sending, check the sender in Manage Your Content and Devices → Preferences → Personal Document Settings on Amazon. If the sender is missing from the approved list, click Add a new e-mail address, enter the sender’s address, then click Add Address."),
            hintIndent: stepIndent, emphasis: ["Add a new e-mail address", "Add Address"])

        heading(localized("Настройка Finder", "Finder setup"))
        paragraph(localized(
            "Чтобы команда «\(command)» появилась в контекстном меню Finder, открой «Системные настройки» → «Основные» → «Объекты входа и расширения». Нажми ⓘ рядом с «Источники файлов» и включи «Drop2Read». Если команда не появилась, выключи расширение и включи его ещё раз.",
            "To add “\(command)” to the Finder shortcut menu, go to System Settings → General → Login Items & Extensions. Click ⓘ next to File Providers and enable Drop2Read. If the command is missing, turn the extension off and back on."),
            step: 3, emphasis: [command])

        heading(localized("Отправка", "Sending"), section: true)
        heading(localized("Отправка книг на Kindle", "Sending books to Kindle"))
        paragraph(localized(
            "Выдели одну или несколько книг в Finder. Нажми на выделение правой кнопкой мыши и выбери «\(command)».",
            "Select one or more books in Finder. Right-click your selection and choose “\(command)”."), emphasis: [command])
        paragraph(localized(
            "Если macOS запросит доступ к папке с выбранными книгами, разреши его.",
            "If macOS asks for access to the folder containing your books, allow it."),
            hintIndent: 0, emphasis: [localized("доступ к папке", "access to the folder")])

        heading(localized("Ограничения", "Limits"))
        let formats = KindleSelection.supportedFormats.joined(separator: ", ")
        paragraph(localized("Выбирай файлы поддерживаемых форматов (\(formats)), иначе отправка будет недоступна.",
                            "Select only files in supported formats (\(formats)), or the “\(command)” command will be unavailable."))
        let files = localized("\(count) файлов", "\(count) files")
        let total = localized("\(size) МБ", "\(size) MB")
        paragraph(localized(
            "Обрати внимание: в одном письме можно отправить до \(files) общим размером до \(total). Если книги не поместятся в одно письмо, приложение распределит их по нескольким письмам. Finder покажет число писем рядом с командой. Файл больше \(total) отправить нельзя.",
            "You can send up to \(files) per email with a combined size of up to \(total). If the books don’t fit in one email, the app splits them across several emails. Finder shows the number of emails next to the command. Individual files over \(total) can’t be sent."), emphasis: [files, total])

        #if DROP2READ_SPARKLE
        heading(localized("Обновления", "Updates"), section: true)
        let check = AppLanguage.current.checkUpdatesCommand
        let automatic = AppLanguage.current.automaticUpdatesCommand
        paragraph(localized(
            "Через 5 секунд после появления экрана «Настройка завершена» Drop2Read предложит проверять обновления автоматически. Если закрыть приложение раньше, вопрос появится при следующем открытии настроек или после первой успешной отправки через Finder.",
            "Five seconds after the Setup complete screen appears, Drop2Read asks whether to check for updates automatically. If you quit sooner, it asks the next time you open settings or after your first successful send from Finder."))
        paragraph(localized(
            "Для ручной проверки выбери в меню Drop2Read пункт «\(check)». Чтобы изменить свой выбор, включи или отключи «\(automatic)» в том же меню.",
            "In the Drop2Read menu, choose “\(check)” to check now. To change your preference, turn “\(automatic)” on or off in the same menu."),
            emphasis: [check, automatic])
        paragraph(localized(
            "При включённой автопроверке Drop2Read ищет обновления примерно раз в сутки во время работы. Ты решаешь, когда их установить.",
            "With automatic checks on, Drop2Read looks for updates about once a day while in use. You decide when to install them."))
        #endif

        text.deleteCharacters(in: NSRange(location: text.length - 1, length: 1))
        return (text, headings, hints, examples, icons)
    }

    private let donationImage: NSImage?
    private static let donationURL = URL(string: "https://boosty.to/its_too_much/donate?qr=true")!
    private static let inputBorder = NSColor(srgbRed: 0.82, green: 0.82, blue: 0.84, alpha: 1).inDarkMode(NSColor(white: 0.51, alpha: 1))

    private let recipient = NSTextField()
    private let recipientOutline = NSBox()
    private(set) var hasKindleAddressDraft = false
    private enum AddressError { case format, save }
    private var addressError: AddressError?

    func matchesSavedReader(_ reader: KindleReader) -> Bool {
        !hasKindleAddressDraft && readers.defaultReader?.id == reader.id &&
            recipient.stringValue.caseInsensitiveCompare(reader.address) == .orderedSame
    }

    private func showAddressError(_ error: AddressError) {
        addressError = error
        recipientFeedback.textColor = .systemRed
        recipientFeedback.stringValue = error == .format
            ? localized("Введи адрес вида name@kindle.com.", "Enter an address like name@kindle.com.")
            : SettingsFailure.inlineMessage
        updateFieldOutlines()
    }
    private weak var recipientPicker: NSButton?
    private let saveButton = SaveAddressButton()
    private let saved = NSTextField(labelWithString: "")
    private var hideSaved: DispatchWorkItem?
    var manageFinder: (() -> Void)?
    var explainMailSetup: (() -> Bool)?
    private let sender = NSTextField()
    private let senderOutline = NSBox()
    private weak var senderPicker: NSButton?
    private var accountsBeforeSettings: Set<String>?
    private let senderLoading = NSTextField(labelWithString: localized("Загружаем адреса…", "Loading addresses…"))
    private let senderProgress = NSProgressIndicator()
    private let recipientFeedback = NSTextField(labelWithString: "")
    private let senderFeedback = NSTextField(labelWithString: "")
    private static let contentGap: CGFloat = 28
    enum Layout {
        // Reserve only the visible rows above the donation divider.
        static let optionSpacing: CGFloat = 36
        static let donationFooterHeight: CGFloat = optionSpacing + 9 + KindleSettingsWindow.contentGap + 40 + AppearanceRows.spacing
        // Preserve the localized title-to-link spacing. English sits 2 pt lower
        // inside its text block, so reserve 2 pt less above it.
        static var inset: CGFloat { AppLanguage.current == .english ? 2 : 0 }
        static let fullHeaderHeight: CGFloat = 121
        static var headerHeight: CGFloat { fullHeaderHeight - inset }
        // The visible top of the Kindle label sits 4 pt below the form's top edge.
        static let formGap = KindleSettingsWindow.contentGap - 4
        static let footerHeight = DonationFooter.height
        static let actionY: CGFloat = 28
        static let formFrame = NSRect(x: 28, y: DonationFooter.height - 3, width: AddressMenu.fieldWidth, height: 161)
        static let headerY = formFrame.maxY + formGap
        static var bounds: NSRect { NSRect(x: 0, y: 0, width: 488, height: headerY + headerHeight + donationFooterHeight) }
    }
    private weak var provider: ProviderPanel?
    private let googleClient: GmailClient?
    var connectedGmailAccounts: () -> [String] = { GmailAccounts.connected }
    private let senderIcon = NSImageView()
    var loadAuthorizedAccounts: (() async throws -> [String])?

    private func refreshProviderIcon() {
        guard googleClient != nil else { return }
        senderIcon.image = senderProvider.icon
        senderIcon.toolTip = senderProvider.name
        senderIcon.setAccessibilityLabel(senderProvider.name)
        senderIcon.isHidden = sender.stringValue.isEmpty || sender.isHidden
    }
    private let closeMailRow = NSView()
    private var senderControls: [NSView] = []
    private weak var appearanceRows: AppearanceRows?
    private let closeMail = NSButton()
    private let soundRow = NSView()
    private let sound = NSButton()
    var onSaveSound: ((Bool) -> Void)?

    func configureSenderOption(google: Bool) {
        for (toggle, enabled) in [(sound, google), (closeMail, !google)] {
            toggle.isEnabled = enabled
            toggle.alphaValue = enabled ? 1 : 0.48
        }
        help.close()
    }
    private let help = NSPopover()
    private var readers: KindleReaders
    private var savedSenderAddress: String
    private(set) var senderProvider: SenderProvider
    private var accountTask: Task<Void, Never>?
    var onClose: (() -> Void)?
    var onReadyForUpdates: (() -> Void)?
    private var updateDeadline: ContinuousClock.Instant?
    private var updateTask: Task<Void, Never>?
    var onLanguageChange: ((AppLanguage) -> Void)?
    var onThemeChange: ((KindleTheme) -> Void)?
    var onSaveReaders: ((KindleReaders) throws -> Void)?
    var onSaveSender: ((String, SenderProvider) -> Void)?
    var onSaveCloseMail: ((Bool) -> Void)?
    var loadAccounts: (() async throws -> [String])?
    var openExternalURL: (URL) -> Bool = { NSWorkspace.shared.open($0) }
    var bringMailForward: (() -> Void)?

    init(readers: KindleReaders, senderAddress: String, closesMail: Bool, playsSound: Bool = true,
         replacing previous: KindleSettingsWindow? = nil,
         initialProvider: SenderProvider? = nil,
         googleClient: GmailClient? = GmailClient.installed,
         donationImage: NSImage? = Bundle.main.url(forResource: "DonationQR", withExtension: "png")
             .flatMap { NSImage(contentsOf: $0) }) {
        self.googleClient = googleClient
        self.donationImage = donationImage
        self.readers = readers
        self.savedSenderAddress = senderAddress
        if let previous, previous.savedSenderAddress == senderAddress {
            self.savedSenderUnavailable = previous.savedSenderUnavailable
        }
        self.senderProvider = previous?.senderProvider ?? initialProvider ?? SenderProvider.selected(for:senderAddress)
        let donationFooterHeight = Layout.donationFooterHeight
        let inset = Layout.inset
        let headerHeight = Layout.headerHeight
        let formFrame = Layout.formFrame
        let headerY = Layout.headerY
        let bounds = Layout.bounds
        // Keep the key window in its current Space and stacking order across appearance changes.
        let existing = previous?.window as? SettingsWindow
        let replacingSetup = existing != nil && previous?.setupScreen != nil
        if let previous {
            previous.updateTask?.cancel()
            previous.stopFinderMonitor()
            updateDeadline = previous.updateDeadline
            previous.setupTask?.cancel()
            previous.provider?.stop()
            previous.refreshTimeout?.cancel()
            previous.accountTask?.cancel()
            previous.help.close()
            _ = existing?.makeFirstResponder(nil)
            existing?.delegate = nil
            previous.window = nil
        }
        let window = existing ?? SettingsWindow(contentRect: bounds, styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        super.init(window: window)

        window.collectionBehavior = [.primary, .managed, .participatesInCycle, .fullScreenNone]
        window.title = "Drop2Read"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.backgroundColor = .canvas
        window.isReleasedWhenClosed = false
        window.delegate = self
        if existing == nil {
            window.center()
        } else if !replacingSetup && window.contentView?.bounds.size != bounds.size {
            window.setContentSize(bounds.size)
        }

        let content = NSView(frame: bounds)
        // Keep the current step on screen while rebuilding localized settings.
        if replacingSetup { normalContent = content }
        else { window.contentView = content }
        let header = HeaderBackground(frame: NSRect(x: 0, y: headerY, width: bounds.width, height: headerHeight))
        header.identifier = NSUserInterfaceItemIdentifier("HeaderBackground")
        header.autoresizingMask = [.width]
        content.addSubview(header)

        // Compensate for the text's visual inset so it lines up with the link and address fields.
        let headerTextX: CGFloat = 25
        // The English link starts one Retina pixel higher in its line box.
        let guideY = headerY + 18 - inset - (AppLanguage.current == .english ? 0.5 : 0)
        let brand = HeaderLabel(labelWithString: window.title)
        brand.frame = NSRect(x: headerTextX, y: headerY + 40 - inset, width: 435, height: 46)
        brand.font = HeaderBackground.brandFont
        brand.textColor = HeaderBackground.brandColor
        content.addSubview(brand)
        let guide = PointingHandButton(title: localized("Инструкция", "Guide"),
                                       target: self, action: #selector(showGuide(_:)))
        guide.isBordered = false
        guide.alignment = .left
        guide.setAccessibilityRole(.link)
        guide.attributedTitle = settingsLink(guide.title, underlined: true)
        guide.frame = NSRect(x: 28, y: guideY, width: ceil(guide.attributedTitle.size().width) + 4, height: 22)
        content.addSubview(guide)

        let headerViews = content.subviews
        header.textEnd = headerViews.compactMap { view -> CGFloat? in
            guard let control = view as? NSControl else { return nil }
            return control.frame.minX + control.intrinsicContentSize.width
        }.max() ?? 0
        let privacy = makePrivacyLink()
        header.placePrivacyLink(privacy, in: content, rightEdge: formFrame.maxX, centerY: guide.frame.midY)
        let fields = AddressForm(frame: formFrame)
        fields.autoresizingMask = .width
        fields.identifier = NSUserInterfaceItemIdentifier("AddressForm")
        content.addSubview(fields)
        let recipientLabel = addField(recipient, outline: recipientOutline, label: localized("Адрес Kindle", "Kindle address"),
                                      placeholder: "name@kindle.com", value: readers.defaultReader?.address ?? "", y: 108, in: fields)
        let recipientInfo = addHelpButton(after: recipientLabel, label: localized("Где найти адрес Kindle", "Where to find your Kindle address"), explanation: Self.recipientHelp, in: fields)
        let chooseReader = addAddressPicker(for: recipient, label: localized("Выбрать адрес Kindle", "Choose a Kindle address"), action: #selector(chooseKindleAddress), in: fields)
        recipientPicker = chooseReader
        let senderLabel = addField(sender, outline: senderOutline, label: localized("Адрес отправителя", "Sender address"),
                                   placeholder: localized("Выбери адрес отправителя", "Choose a sender address"), value: senderAddress, y: 40, in: fields)
        let senderInfo = addHelpButton(after: senderLabel, label: localized("Как настроить адрес отправителя", "How to set up your sender address"), explanation: Self.senderHelp, in: fields)
        let chooseSender = addAddressPicker(for: sender, label: localized("Выбрать адрес отправителя", "Choose a sender address"), action: #selector(chooseAccount(_:)), in: fields)
        fields.pickerAt = { [weak self, weak chooseSender, weak chooseReader] point in
            guard let self else { return nil }
            if self.senderOutline.frame.contains(point), !self.sender.isHidden { return chooseSender }
            if self.recipientOutline.frame.contains(point), !self.hasKindleAddressDraft,
               self.recipient.currentEditor() == nil, !self.recipient.stringValue.isEmpty { return chooseReader }
            return nil
        }
        saveButton.title = localized("Сохранить", "Save")
        saveButton.target = self
        saveButton.action = #selector(commitAddress)
        saveButton.configure()
        let saveWidth = ceil(saveButton.intrinsicContentSize.width) + 31
        let slot = recipientOutline.frame.insetBy(dx: 3, dy: 3)
        saveButton.frame = NSRect(x: slot.maxX - saveWidth, y: slot.minY, width: saveWidth, height: slot.height)
        saveButton.autoresizingMask = .minXMargin
        saveButton.isHidden = true
        fields.addSubview(saveButton)
        saved.font = .systemFont(ofSize: 12, weight: .medium)
        saved.textColor = KindleTheme.current.emphasis
        saved.alignment = .right
        saved.autoresizingMask = .minXMargin
        saved.isHidden = true
        senderPicker = chooseSender
        senderLoading.autoresizingMask = .width
        senderProgress.autoresizingMask = .minXMargin
        senderLoading.frame = sender.frame
        senderLoading.font = sender.font
        senderLoading.textColor = .secondaryLabelColor
        senderLoading.isHidden = true
        fields.addSubview(senderLoading)
        senderProgress.style = .spinning
        senderProgress.controlSize = .small
        senderProgress.isIndeterminate = true
        senderProgress.frame = NSRect(x: chooseSender.frame.midX - 8, y: chooseSender.frame.midY - 8, width: 16, height: 16)
        senderProgress.isHidden = true
        fields.addSubview(senderProgress)
        recipient.delegate = self
        if googleClient != nil {
            senderIcon.frame = NSRect(x:sender.frame.minX,y:sender.frame.midY-9,width:18,height:18)
            sender.frame.origin.x += 23
            sender.frame.size.width -= 23
            fields.addSubview(senderIcon)
            refreshProviderIcon()
        }
        sender.isEditable = false
        sender.isSelectable = false
        let feedbackHeight: CGFloat = 15
        let feedbackGap: CGFloat = 2
        for (message, title, outline) in [(recipientFeedback, recipientLabel, recipientOutline),
                                          (senderFeedback, senderLabel, senderOutline)] {
            message.frame = NSRect(x: title.frame.minX, y: outline.frame.minY - feedbackGap - feedbackHeight,
                                   width: outline.frame.width, height: feedbackHeight)
            message.autoresizingMask = .width
            message.font = .systemFont(ofSize: 12)
            message.textColor = .systemRed
            fields.addSubview(message)
        }

        senderControls = [senderOutline, sender, senderInfo, senderLabel, senderFeedback, chooseSender,
                          senderProgress, senderLoading]
        if googleClient != nil { senderControls.append(senderIcon) }
        func option(_ row:NSView, _ toggle:NSButton, _ id:String, _ title:String, _ initial:Bool,
                    _ hint:String, _ explanation:String) -> NSButton {
            row.frame = NSRect(x:fields.frame.minX,y:0,width:fields.frame.width,height:29)
            row.autoresizingMask = .width
            row.identifier = NSUserInterfaceItemIdentifier(id)
            content.addSubview(row)
            toggle.frame = NSRect(x:0,y:0,width:43,height:29)
            toggle.setButtonType(.pushOnPushOff)
            toggle.isBordered = false
            toggle.imagePosition = .imageOnly
            toggle.image = Self.switchImage(isOn:false)
            toggle.alternateImage = Self.switchImage(isOn:true)
            if let cell = toggle.cell as? NSButtonCell {
                cell.showsStateBy = .contentsCellMask
            }
            toggle.setAccessibilityRole(.checkBox)
            toggle.setAccessibilityLabel(title)
            toggle.target = self
            toggle.action = #selector(optionChanged(_:))
            toggle.state = initial ? .on : .off
            row.addSubview(toggle)
            let label = NSTextField(labelWithString:title)
            label.font = .systemFont(ofSize:14)
            label.sizeToFit()
            label.frame.origin = NSPoint(x:52,y:6)
            row.addSubview(label)
            return addHelpButton(after:label,label:hint,explanation:explanation,in:row)
        }
        let info = option(closeMailRow,closeMail,"CloseMailRow",Self.closeMailTitle,closesMail,
                          localized("Как работает автозакрытие Почты","How quitting Mail works"),Self.closeMailHelp)
        let soundInfo = option(soundRow,sound,"SoundRow",localized("Звук отправки Drop2Read","Drop2Read sending sound"),playsSound,
            localized("Когда звучит сигнал","When the sound plays"),
            localized("При отправке через Gmail короткий сигнал подскажет, что книги уже в пути.",
                      "When you send books through Gmail, a short sound lets you know they’re on their way."))

        for view in content.subviews {
            view.frame.origin.y += donationFooterHeight
        }
        closeMailRow.addSubview(saved)
        configureSenderOption(google: selectedGmail)
        positionCloseMailRow()
        let appearanceButtons = addAppearanceRows(to: content)
        let donationLinks = addDonationFooter(to: content, image: donationImage)

        recipient.nextKeyView = recipientInfo
        recipientInfo.nextKeyView = chooseReader
        chooseReader.nextKeyView = saveButton
        saveButton.nextKeyView = senderInfo
        senderInfo.nextKeyView = chooseSender
        chooseSender.nextKeyView = closeMail
        closeMail.nextKeyView = info
        let controls = appearanceButtons + donationLinks
        info.nextKeyView = sound
        sound.nextKeyView = soundInfo
        soundInfo.nextKeyView = controls.first ?? guide
        for (current, next) in zip(controls, Array(controls.dropFirst()) + [guide]) {
            current.nextKeyView = next
        }
        guide.nextKeyView = privacy
        privacy.nextKeyView = recipient
        window.onContentClick = { [weak self] location in self?.saveKindleDraft(at: location) }
        window.onFocusChange = { [weak self] in
            self?.updateFieldOutlines()
        }
        if let previous { restoreViewState(from: previous) }
    }

    required init?(coder: NSCoder) { nil }

    @objc private func changeLanguage(_ sender: NSSegmentedControl) {
        let index = sender.selectedSegment
        if AppLanguage.allCases.indices.contains(index) {
            let choice = AppLanguage.allCases[index]
            if choice != AppLanguage.current { onLanguageChange?(choice) }
        }
        sender.selectedSegment = AppLanguage.allCases.firstIndex(of: AppLanguage.current) ?? 0
    }

    // Only copy transient UI state. Switching languages must never commit a draft.
    func restoreViewState(from previous: KindleSettingsWindow) {
        waiting = previous.waiting
        if previous.hasKindleAddressDraft {
            recipient.stringValue = previous.recipient.currentEditor()?.string ?? previous.recipient.stringValue
            showKindleAddressDraft()
        }
        if let error = previous.addressError { showAddressError(error) }
        else if previous.waiting != nil && readers.devices.isEmpty && !hasKindleAddressDraft && previous.setupScreen == nil {
            requestKindleAddress()
        }
    }

    // Keep the original deadline when the user opens settings or changes language.
    private func prepareUpdates(afterCompletion: Bool = false) {
        guard onReadyForUpdates != nil, setupProgress?.finished == true,
              waiting == nil, setupScreen == nil || setupScreen?.page == .ready else { return }
        if afterCompletion { updateDeadline = .now + .seconds(5) }
        updateTask?.cancel()
        updateTask = Task { [weak self, deadline = updateDeadline] in
            if let deadline {
                do { try await Task.sleep(until: deadline, clock: .continuous) }
                catch { return }
            }
            guard !Task.isCancelled, let self, self.window?.isVisible == true,
                  self.waiting == nil, self.setupScreen == nil || self.setupScreen?.page == .ready else { return }
            let start = self.onReadyForUpdates
            self.onReadyForUpdates = nil
            start?()
        }
    }

    func show() {
        guard let window else { return }
        defer { prepareUpdates() }
        if let screen = setupScreen {
            bringToFront()
            if screen.page == .kindle && screen.address.stringValue.isEmpty {
                window.makeFirstResponder(screen.address)
            }
            return
        }
        let emptyField = KindleReader.trimAddress(recipient.stringValue).isEmpty ? recipient : nil
        window.initialFirstResponder = emptyField
        bringToFront()
        // AppKit may select the first control when initialFirstResponder is nil.
        window.makeFirstResponder(emptyField)
    }

    func bringToFront(reopening: Bool = false) {
        guard let window else { return }
        // Only a deliberate reopen from Finder or the Dock should retrieve
        // a window from another Space. Keep ordinary activation native.
        let original = window.collectionBehavior
        let retrieve = reopening && !window.isOnActiveSpace
        if retrieve {
            window.orderOut(nil)
            window.collectionBehavior.insert(.moveToActiveSpace)
        }
        defer { if retrieve { window.collectionBehavior = original } }
        if window.isMiniaturized { window.deminiaturize(nil) }
        if reopening {
            let frame = window.frame
            let header = NSRect(x: frame.minX, y: frame.maxY - 44, width: frame.width, height: 44)
            if !NSScreen.screens.contains(where: {
                let area = $0.visibleFrame.intersection(header)
                return area.width >= 64 && area.height >= 16
            }) { window.center() }
        }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        provider?.stop()
        updateTask?.cancel()
        stopFinderMonitor()
        window?.makeFirstResponder(nil)
        setupTask?.cancel()
        refreshTimeout?.cancel()
        accountTask?.cancel()
        help.close()
        onClose?()
    }


    private(set) var setupScreen: SetupScreen?
    private var setupProgress: SetupProgress?
    var finderEnabled: () -> Bool = { false }
    var finderRunning: () -> Bool = { false }
    private var finderMonitor: Task<Void, Never>?
    private var finderMissingSince: ContinuousClock.Instant?
    // Keep the dismissed dialog until the next startup attempt so polling cannot reopen it.
    private var finderAlert: FinderExtensionOverlay?

    private func resetFinderAlert() {
        finderMissingSince = nil
        finderAlert?.dismiss()
        finderAlert = nil
    }

    private func stopFinderMonitor() {
        finderMonitor?.cancel()
        finderMonitor = nil
        resetFinderAlert()
    }

    static func matchesFinder(_ executable: URL?, in app: URL) -> Bool {
        guard let executable, executable.isFileURL else { return false }
        let expected = app.appendingPathComponent("Contents/PlugIns/KindleFinder.appex/Contents/MacOS/KindleFinder")
        return executable.resolvingSymlinksInPath().path == expected.resolvingSymlinksInPath().path
    }

    // Manual review belongs to this window, not the persisted first-run progress.
    private(set) var isReplayingSetup = false
    private var normalContent: NSView?
    private var setupTask: Task<Void, Never>?
    var authorizeSetupGmail: (GoogleLogin, GmailClient) async throws -> String = { login, client in
        let address = try await login.connect(client)
        try Task.checkCancellation()
        GmailAccounts.connected = GmailAccounts.merged([address], GmailAccounts.connected)
        return address
    }
    private var navigation: [SetupPage] = []
    // The address and provider already live in settings. Only a known connection failure
    // should prevent the wizard from reusing a saved choice.
    private var savedSenderUnavailable = false
    private var lastSetupAccounts: [String] = []
    private weak var activeSenderMenu: AddressMenu?
    private var setupAccountsBeforeMail: Set<String>?
    private var awaitingAccountSetupReturn = false
    private var waitingForNewSender = false

    private func showMissingSender(_ screen: SetupScreen) {
        screen.showAccountHint()
        screen.primary.title = localized("Обновить список", "Refresh list")
        screen.primary.isEnabled = true
    }
    private var refreshTimeout: Task<Void, Never>?
    var mailRefreshLimit: Duration = .seconds(10)
    var mailHelpDelay: Duration = .seconds(10)
    var mailSearchLimit: Duration = .seconds(60)
    var mailRefreshInterval: Duration = .seconds(1)

    func beginSetup(_ progress: SetupProgress, replacing previous: KindleSettingsWindow? = nil, showCompletion: Bool = false, reviewAmazon: Bool = false, reviewFinder: Bool = false) {
        setupProgress = progress
        if let recovery = previous?.senderRecovery, waiting != nil {
            recoverSender(recovery)
            return
        }
        isReplayingSetup = previous?.isReplayingSetup ?? false
        if (reviewAmazon || reviewFinder) && previous == nil && progress.finished,
           let reader = readers.destination(for: nil), !savedSenderAddress.isEmpty,
           progress.approved(SetupChecks.pair(sender: savedSenderAddress, recipient: reader.address)) {
            isReplayingSetup = true
            navigation = reviewFinder ? [.kindle, .sender, .amazon] : [.kindle, .sender]
            present(reviewFinder ? .finder : .amazon)
            return
        }
        if showCompletion && previous == nil && progress.finished {
            present(.ready)
            return
        }
        let page = previous?.setupScreen?.page ?? progress.start(reader: readers.destination(for: nil),
            sender: savedSenderAddress)
        guard let page else { return }
        navigation = previous?.navigation ?? []
        present(page, draft: previous?.setupScreen?.address.stringValue)
        lastSetupAccounts = previous?.lastSetupAccounts ?? []
        setupAccountsBeforeMail = previous?.setupAccountsBeforeMail
        awaitingAccountSetupReturn = previous?.awaitingAccountSetupReturn ?? false
        waitingForNewSender = previous?.waitingForNewSender ?? false
        if waitingForNewSender, let screen = setupScreen, screen.page == .sender {
            showMissingSender(screen)
        }
    }

    @objc func restartSetup(_ item: NSMenuItem) {
        guard setupProgress != nil, !hasKindleAddressDraft, waiting == nil else { NSSound.beep(); return }
        isReplayingSetup = true
        navigation = []
        present(.kindle)
    }

    private func present(_ page: SetupPage, draft: String? = nil) {
        guard let window else { return }
        provider?.stop()
        setupTask?.cancel()
        refreshTimeout?.cancel()
        refreshTimeout = nil
        setupTask = nil
        waitingForNewSender = false
        setupAccountsBeforeMail = nil
        awaitingAccountSetupReturn = false
        if normalContent == nil {
            normalContent = window.contentView
            accountTask?.cancel()
            accountTask = nil
            help.close()
        }
        let firstCompletion = page == .ready && setupProgress?.finished == false
        if page == .ready && waiting != nil {
            setupProgress?.save(.ready)
            finishSetup()
            return
        }
        let privacy = makePrivacyLink()
        let screen = SetupScreen(page: page, address: draft ?? readers.defaultReader?.address ?? "",
                                 sender: savedSenderAddress, privacyLink: privacy)
        let support = page == .ready ? addDonationFooter(to: screen, image: donationImage) : []
        if page == .ready {
            let links = support + [privacy]
            screen.primary.nextKeyView = links.first
            for (current, next) in zip(links, links.dropFirst()) { current.nextKeyView = next }
        }
        stopFinderMonitor()
        setupScreen = screen
        if (!isReplayingSetup || page == .ready) && !(page == .ready && setupProgress?.finished == true) { setupProgress?.save(page) }
        if page == .finder {
            refreshFinderStatus()
            finderMonitor = Task { [weak self, weak screen] in
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                    guard let self, let screen, self.setupScreen === screen else { return }
                    self.refreshFinderStatus()
                }
            }
            screen.openFinderSettings = { [weak self, weak screen] in
                guard let self, let screen, self.setupScreen === screen,
                      screen.finderSettingsLink?.isEnabled == true, let open = self.manageFinder else { return }
                open()
            }
        }
        screen.advance = { [weak self] in self?.advanceSetup() }
        screen.finish = { [weak self] in self?.finishSetup() }
        screen.open = { [weak self, weak screen] url in
            guard let self, let screen, self.setupScreen === screen,
                  self.openExternalURL(url), screen.page == .sender,
                  url == SetupScreen.internetAccountsURL else { return }
            // A manual refresh may still be running when the link is clicked.
            self.setupTask?.cancel()
            self.setupTask = nil
            screen.picker?.setLoading(false)
            self.awaitingAccountSetupReturn = true
        }
        screen.changeLanguage = { [weak self] language in
            if language != AppLanguage.current { self?.onLanguageChange?(language) }
        }
        screen.back = { [weak self] in
            guard let self else { return }
            let prior = self.navigation.popLast() ?? (page == .sender ? .kindle : .sender)
            self.present(prior)
        }
        screen.choose = { [weak self] in
            guard let self else { return }
            if self.refreshTimeout != nil && self.setupTask != nil {
                self.showSetupMenu(self.lastSetupAccounts, checking: true)
            } else {
                self.loadSetupAccounts(selecting: true)
            }
        }
        replaceSetupContent(screen, in: window)
        if page == .sender, googleClient != nil {
            if !savedSenderAddress.isEmpty && !savedSenderUnavailable {
                screen.picker?.select(savedSenderAddress)
            }
            showSetupProviders()
        }
        if page == .ready { prepareUpdates(afterCompletion: firstCompletion) }
        window.initialFirstResponder = page == .kindle && screen.address.stringValue.isEmpty ? screen.address : nil
        window.makeFirstResponder(window.initialFirstResponder)
    }

    private func replaceSetupContent(_ content: NSView, in window: NSWindow) {
        window.makeFirstResponder(nil)
        let current = window.frame
        // AppKit can resize the outgoing settings view to a taller setup step.
        // Its cached bounds no longer describe the intended settings size.
        let bounds = content === normalContent ? Layout.bounds : content.bounds
        var target = window.frameRect(forContentRect: bounds)
        target.origin = NSPoint(x: current.minX, y: current.maxY - target.height)
        let motion = window.isVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let animate = motion && target.height != current.height
        if content === normalContent, let previous = window.contentView as? SetupScreen, previous.page == .ready {
            content.setFrameSize(bounds.size)
            if animate {
                for view in previous.subviews where view is DonationFooter {
                    view.autoresizingMask = .minYMargin
                }
                let reveal = SettingsReveal(from: previous, to: content)
                previous.primary.autoresizingMask = .minYMargin
                previous.addSubview(reveal)
                // Animated setFrame is synchronous. Drive the fade from the actual
                // frame so it cannot lag behind the last resize notification.
                window.setFrame(target, display: true, animate: true)
                content.removeFromSuperview()
                reveal.removeFromSuperview()
                content.setFrameOrigin(.zero)
            } else {
                window.setFrame(target, display: false)
            }
            window.contentView = content
            return
        }
        if let previous = window.contentView as? SetupScreen, let next = content as? SetupScreen,
           previous.page == next.page && current.size == target.size {
            window.contentView = next
            return
        }
        if motion, let previous = window.contentView as? SetupScreen, let next = content as? SetupScreen {
            // AppKit runs the animated frame change synchronously. Keep the old header
            // in place until the window settles, then reveal the new step.
            previous.setStepVisible(false)
            next.setStepVisible(false)
            window.setFrame(target, display: true, animate: animate)
            let progress = previous.progressBar?.progress
            window.contentView = next
            if let progress { next.progressBar?.transition(from: progress, reduceMotion: false) }
            next.setStepVisible(true, animated: true)
            return
        }
        // Display the shorter page during the transition so no controls get clipped.
        let shrink = target.height < current.height
        if shrink { window.contentView = content }
        window.setFrame(target, display: window.isVisible, animate: animate)
        if !shrink { window.contentView = content }
    }

    private func finishSetup() {
        guard let content = normalContent, let window else { return }
        replaceSetupContent(content, in: window)
        normalContent = nil
        stopFinderMonitor()
        setupScreen = nil
        isReplayingSetup = false
        navigation.removeAll()
        window.initialFirstResponder = nil
        reviewSelection()
        prepareUpdates()
    }

    private func advanceSetup() {
        guard let screen = setupScreen, let progress = setupProgress else { return }
        defer { screen.updateBorder() }
        switch screen.page {
        case .kindle:
            let value = KindleReader.trimAddress(screen.address.stringValue)
            guard KindleReader.accepts(value) else {
                screen.message.stringValue = localized("Введи адрес вида name@kindle.com.", "Enter an address like name@kindle.com.")
                return
            }
            selectKindleAddress(value)
            guard readers.destination(for: nil)?.address.caseInsensitiveCompare(value) == .orderedSame else {
                screen.message.stringValue = SettingsFailure.inlineMessage
                return
            }
            navigation.append(.kindle)
            present(.sender)
        case .sender:
            guard screen.primary.isEnabled else { return }
            if screen.permissionDenied {
                _ = openExternalURL(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
            } else if !waitingForNewSender, screen.picker?.verifiedAddress == savedSenderAddress {
                continueWithSender(savedSenderAddress)
            } else {
                loadSetupAccounts(selecting: false)
            }
        case .amazon:
            guard let reader = readers.destination(for: nil), !savedSenderAddress.isEmpty else { return }
            progress.approve(SetupChecks.pair(sender: savedSenderAddress, recipient: reader.address))
            navigation.append(.amazon)
            present(.finder)
        case .finder:
            refreshFinderStatus()
            guard screen.primary.isEnabled else { return }
            present(.ready)
        case .ready:
            finishSetup()
        }
    }

    private func showSetupProviders() {
        providerChoice(setup:true) { [weak self] in self?.loadSetupAccounts(selecting:true) }
    }

    func setupSender(_ address: String, via provider: SenderProvider = .mail) {
        guard let screen = setupScreen, screen.page == .sender, !address.isEmpty else { return }
        waitingForNewSender = false
        setupAccountsBeforeMail = nil
        selectSender(address,via:provider)
        screen.hideAccountHint()
        screen.picker?.select(address)
        screen.primary.title = localized("Продолжить", "Continue")
        screen.primary.isEnabled = true
        screen.message.stringValue = ""
        if googleClient != nil { showSetupProviders() }
    }

    private func continueWithSender(_ address: String) {
        guard let page = setupScreen?.page, page == .sender, let reader = readers.destination(for: nil),
              let progress = setupProgress, !address.isEmpty else { return }
        navigation.append(page)
        let pair = SetupChecks.pair(sender: address, recipient: reader.address)
        if isReplayingSetup || !progress.approved(pair) { present(.amazon) }
        else { present(.finder) }
    }

    var presentSetupSenderMenu: (AddressMenu, NSPoint, NSView) -> Void = { menu, point, view in
        menu.popUp(positioning: nil, at: point, in: view)
    }

    private func openAccountSetup() -> Bool? {
        guard explainMailSetup?() != false else { return nil }
        return openMailForSetup()
    }

    private func openMailForSetup() -> Bool {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: MailAutomation.bundleID)
            ?? URL(fileURLWithPath: "/System/Applications/Mail.app")
        // Reopen the main window even if the user closed the last Mail window.
        guard openExternalURL(url) else { return false }
        // Wait for NSMenu tracking to end before handing over keyboard focus.
        RunLoop.main.perform(inModes: [.default]) { [weak self] in
            self?.bringMailForward?()
        }
        return true
    }

    private func openSetupMail(accounts: [String]) {
        guard let opened = openAccountSetup() else { return }
        awaitingAccountSetupReturn = opened
        if awaitingAccountSetupReturn {
            setupAccountsBeforeMail = Set(accounts.map { $0.lowercased() })
        } else {
            setupScreen?.hideAccountHint()
            setupScreen?.message.stringValue = localized("Открой «Почту» и выбери «Добавить учётную запись».", "Open Mail and choose Add Account.")
        }
    }

    private func loadSetupAccounts(selecting: Bool, afterMail: Bool = false) {
        guard let screen = setupScreen, let pick = screen.picker, let loadAccounts, setupTask == nil else { return }
        pick.verifiedAddress = nil
        pick.setLoading(true, allowMenu: afterMail)
        screen.primary.title = localized("Продолжить", "Continue")
        screen.primary.isEnabled = false
        let baseline = setupAccountsBeforeMail
        let interval = mailRefreshInterval
        let limit = mailRefreshLimit
        if afterMail {
            screen.hideAccountHint()
            waitingForNewSender = false
            screen.message.textColor = .secondaryLabelColor
            screen.message.stringValue = localized(
                "Новый адрес может появиться не сразу. Проверим ещё раз автоматически.",
                "A new address may take a moment to appear. We’ll check again automatically.")
            // Bound the visible wait even when a Mail request itself is slow.
            refreshTimeout = Task { [weak self, weak screen] in
                do { try await Task.sleep(for: limit) } catch { return }
                guard !Task.isCancelled, let self, let screen, self.setupScreen === screen else { return }
                self.setupTask?.cancel()
                self.setupTask = nil
                self.refreshTimeout = nil
                pick.setLoading(false)
                self.waitingForNewSender = true
                self.showMissingSender(screen)
                screen.updateBorder()
            }
        } else if screen.message.textColor == .systemRed || (baseline != nil && !waitingForNewSender) {
            screen.message.stringValue = ""
        }
        screen.updateBorder()
        setupTask = Task { [weak self, weak screen] in
            let result: Result<[String], Error>
            var added = Set<String>()
            do {
                while true {
                    try Task.checkCancellation()
                    let accounts = try await loadAccounts()
                    try Task.checkCancellation()
                    self?.lastSetupAccounts = accounts
                    if let baseline { added = Set(accounts.map { $0.lowercased() }).subtracting(baseline) }
                    if !afterMail || !added.isEmpty {
                        result = .success(accounts)
                        break
                    }
                    try await Task.sleep(for: interval)
                }
            } catch { result = .failure(error) }
            guard !Task.isCancelled, let self, let screen, self.setupScreen === screen else { return }
            self.refreshTimeout?.cancel()
            self.refreshTimeout = nil
            self.setupTask = nil
            pick.setLoading(false)
            switch result {
            case .failure(let error):
                screen.hideAccountHint()
                screen.message.stringValue = ""
                screen.message.textColor = .systemRed
                if (error as? MailAutomation.Failure)?.code == -1743 {
                    screen.showMailPermission()
                } else {
                    screen.permissionDenied = false
                    screen.primary.isEnabled = true
                    screen.primary.title = localized("Повторить", "Retry")
                    screen.message.stringValue = localized("Не удалось подключиться к «Почте».", "Couldn’t connect to Mail.")
                }
            case .success(let accounts):
                if !added.isEmpty { self.waitingForNewSender = false }
                if !self.waitingForNewSender { screen.hideAccountHint(); screen.message.stringValue = "" }
                screen.permissionDenied = false
                screen.primary.title = localized("Продолжить", "Continue")
                let selected = accounts.first { $0.caseInsensitiveCompare(self.savedSenderAddress) == .orderedSame }
                screen.primary.isEnabled = selected != nil
                if !selecting, baseline == nil, let selected {
                    self.setupSender(selected)
                    self.continueWithSender(selected)
                    return
                }
                if baseline != nil {
                    // A refresh is not consent to choose a different sender.
                    if let selected { pick.select(selected) } else { pick.clearSelection() }
                } else if accounts.isEmpty {
                    pick.clearSelection()
                }
                if self.waitingForNewSender { self.showMissingSender(screen) }
                if afterMail, self.window?.isVisible == true, self.window?.isKeyWindow != true { return }
                self.showSetupMenu(accounts, added: added)
            }
        }
    }

    private func stopSetupRefresh() {
        guard let screen = setupScreen, refreshTimeout != nil else { return }
        refreshTimeout?.cancel()
        refreshTimeout = nil
        setupTask?.cancel()
        setupTask = nil
        screen.picker?.setLoading(false)
        screen.message.stringValue = ""
        screen.primary.isEnabled = lastSetupAccounts.contains { $0.caseInsensitiveCompare(savedSenderAddress) == .orderedSame }
    }

    private func showSetupMenu(_ accounts: [String], added: Set<String> = [], checking: Bool = false) {
        guard let screen = setupScreen, let pick = screen.picker else { return }
        let menu = AddressMenu(addresses: accounts, currentAddress: savedSenderAddress,
            emptyTitle: checking ? nil : localized("Доступных адресов не найдено", "No addresses available"),
            newAddresses: added,
            addTitle: AddressMenu.addSenderTitle, add: { [weak self] in
                self?.stopSetupRefresh()
                self?.openSetupMail(accounts: accounts)
            }, select: { [weak self] address in
                self?.stopSetupRefresh()
                self?.setupSender(address)
            })
        activeSenderMenu?.cancelTracking()
        activeSenderMenu = menu
        screen.updateBorder(menuOpen: true)
        defer { if activeSenderMenu === menu { activeSenderMenu = nil; screen.updateBorder() } }
        menu.minimumWidth = pick.frame.width
        presentSetupSenderMenu(menu, NSPoint(x: pick.frame.minX, y: pick.frame.minY - 2), screen)
    }

    private(set) var waiting: SendQueue.Entry?
    var onResume: ((FinderRequest.Selection, KindleReader, String) -> Void)?
    var confirmResume: ((NSAlert, @escaping (Bool) -> Void) -> Void)?
    private var confirming = false

    func pause(_ entry: SendQueue.Entry, needsSender: Bool = false, permissionDenied: Bool = false) {
        guard waiting == nil else { return }
        waiting = entry
        if needsSender || permissionDenied { savedSenderUnavailable = true }
        if needsSender && !permissionDenied && setupScreen == nil && !hasKindleAddressDraft &&
            readers.destination(for: entry.selection.readerID) != nil {
            recoverSender(.warning)
            return
        }
        if setupScreen?.page == .ready { finishSetup(); return }
        if let screen = setupScreen {
            screen.message.textColor = .secondaryLabelColor
            screen.message.stringValue = localized("Книги выбраны. После настройки подтверди отправку.", "Books selected. Confirm sending after setup.")
        } else if setupProgress?.finished == true && readers.devices.isEmpty &&
                    !hasKindleAddressDraft && !savedSenderAddress.isEmpty && !permissionDenied && !needsSender {
            requestKindleAddress()
        } else if hasKindleAddressDraft || readers.destination(for: nil) == nil {
            present(.kindle, draft: hasKindleAddressDraft ? (recipient.currentEditor()?.string ?? recipient.stringValue) : nil)
        } else if needsSender || savedSenderAddress.isEmpty || permissionDenied {
            present(.sender)
            if permissionDenied { setupScreen?.showMailPermission() }
        } else {
            reviewSelection()
        }
    }

    private enum SenderRecovery { case warning, choosing }
    private var senderRecovery: SenderRecovery?

    private func recoverSender(_ step: SenderRecovery) {
        guard let content = window?.contentView, waiting != nil else { return }
        senderRecovery = step
        if step == .choosing {
            providerChoice(setup:false)
            return
        }
        if let provider, provider.superview != nil {
            provider.stop()
            provider.goBack?()
        }
        help.close()
        let alert = MissingSenderOverlay(bounds:content.bounds, sender:savedSenderAddress)
        alert.onRetry = { [weak self] in self?.recoverSender(.choosing) }
        alert.onCancel = { [weak self] in self?.cancelSenderRecovery() }
        alert.present(in:content)
    }

    private func cancelSenderRecovery() {
        senderRecovery = nil
        waiting = nil
        prepareUpdates()
    }

    private func requestKindleAddress() {
        recipientFeedback.textColor = .secondaryLabelColor
        recipientFeedback.stringValue = localized("Введи адрес Kindle, чтобы продолжить отправку.",
                                                  "Enter your Kindle address to continue sending.")
        updateFieldOutlines()
        window?.makeFirstResponder(recipient)
    }

    private func reviewSelection() {
        guard let entry = waiting, setupScreen == nil, senderRecovery == nil, !hasKindleAddressDraft,
              !confirming, let reader = readers.destination(for: entry.selection.readerID), !savedSenderAddress.isEmpty,
              let confirmResume else { return }
        let from = savedSenderAddress
        let fromProvider = senderProvider
        let count = entry.selection.urls.count
        let alert = NSAlert()
        alert.messageText = localized("Продолжить отправку?", "Continue sending?")
        alert.informativeText = localized("Файлов: \(count)\nПолучатель: \(reader.address)\nОтправитель: \(from)",
                                          "Files: \(count)\nTo: \(reader.address)\nFrom: \(from)")
        alert.addButton(withTitle: localized("Отмена", "Cancel"))
        alert.addButton(withTitle: localized("Продолжить отправку", "Continue sending"))
        alert.buttons[0].keyEquivalent = "\u{1b}"
        confirming = true
        confirmResume(alert) { [weak self] accepted in
            guard let self, self.confirming else { return }
            self.confirming = false
            self.waiting = nil
            // A pending Finder send skips the final setup screen.
            self.prepareUpdates(afterCompletion: true)
            guard accepted, self.savedSenderAddress == from, self.senderProvider == fromProvider,
                  !self.hasKindleAddressDraft, self.readers.destination(for: entry.selection.readerID) == reader,
                  entry.selection.readerID != nil || self.matchesSavedReader(reader) else { return }
            self.onResume?(entry.selection, reader, from)
        }
    }

    func refreshFinderStatus(now: ContinuousClock.Instant = .now) {
        guard let screen = setupScreen, screen.page == .finder else { return }
        let enabled = finderEnabled()
        let running = enabled && finderRunning()
        screen.primary.isEnabled = running
        guard enabled && !running else {
            resetFinderAlert()
            return
        }
        guard let since = finderMissingSince else {
            finderMissingSince = now
            return
        }
        guard finderAlert == nil, now >= since + .seconds(5) else { return }
        let alert = FinderExtensionOverlay(bounds: screen.bounds)
        finderAlert = alert
        alert.onRetry = { [weak screen] in screen?.openFinderSettings?() }
        alert.present(in: screen)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        refreshFinderStatus()
        updateFieldOutlines()
        if let panel = provider, panel.superview != nil,
           let resume = panel.returnFromMail ?? panel.pendingMailAddition {
            // Refocusing the window is not a new Add action. An active search
            // already checks Mail every second and owns the original help delay.
            guard panel.returnFromMail != nil || panel.mailResultsExpired else { return }
            panel.returnFromMail = nil
            resume()
            return
        }
        if let screen = setupScreen {
            if screen.page == .sender && (screen.permissionDenied || awaitingAccountSetupReturn) {
                let afterMail = awaitingAccountSetupReturn
                awaitingAccountSetupReturn = false
                loadSetupAccounts(selecting: true, afterMail: afterMail)
            }
            return
        }
        refreshAccountsAfterSettings()
    }

    func windowDidResignKey(_ notification: Notification) {
        updateFieldOutlines()
    }

    private func updateFieldOutlines() {
        setupScreen?.updateBorder()
        updateRecipientAccessory()
        positionCloseMailRow()
        for (field, outline) in [(recipient, recipientOutline), (sender, senderOutline)] {
            let focused = window?.isKeyWindow == true && field.currentEditor() != nil
            let feedback = field === recipient ? recipientFeedback : senderFeedback
            let hasError = !feedback.stringValue.isEmpty && feedback.textColor == .systemRed
            Self.updateBorder(outline, focused: focused, hasError: hasError)
        }
    }

    private func addAppearanceRows(to content: NSView) -> [NSControl] {
        let row = AppearanceRows(frame: NSRect(x: 28, y: DonationFooter.height + 24, width: content.bounds.width - 56, height: AppearanceRows.spacing + 30))
        appearanceRows = row
        row.identifier = NSUserInterfaceItemIdentifier("AppearanceRows")
        row.autoresizingMask = .width
        content.addSubview(row)
        if KindleTheme.selectionEnabled { addThemeOptions(to: row) }
        let languageLabel = fieldLabel(localized("Язык", "Language"))
        languageLabel.frame.origin.y = row.languages.frame.midY - floor(languageLabel.frame.height / 2)
        row.addSubview(languageLabel)
        let languages = row.languages
        languages.identifier = NSUserInterfaceItemIdentifier("LanguageTabs")
        languages.setAccessibilityLabel(localized("Язык приложения", "App language"))
        languages.font = .systemFont(ofSize: 12, weight: .regular)
        languages.segmentCount = AppLanguage.allCases.count
        languages.trackingMode = .selectOne
        languages.segmentDistribution = .fillEqually
        languages.segmentStyle = .rounded
        languages.target = self
        languages.action = #selector(changeLanguage(_:))
        for (index, language) in AppLanguage.allCases.enumerated() {
            languages.setLabel(language == .russian ? "RU" : "ENG", forSegment: index)
            languages.setToolTip(language.name, forSegment: index)
        }
        languages.selectedSegment = AppLanguage.allCases.firstIndex(of: AppLanguage.current) ?? 0
        row.addSubview(languages)
        row.needsLayout = true
        return row.swatches + [languages]
    }

    private func addThemeOptions(to row: AppearanceRows) {
        let label = fieldLabel(localized("Тема", "Theme"))
        label.frame.origin.y = row.bounds.height - 14 - floor(label.frame.height / 2)
        row.addSubview(label)
        for (index, theme) in KindleTheme.allCases.enumerated() {
            let selected = theme == KindleTheme.current
            let button = NSButton(title: "", target: self, action: #selector(changeTheme(_:)))
            button.frame.size = NSSize(width: 28, height: 28)
            button.imageScaling = .scaleProportionallyDown
            button.tag = index
            button.isBordered = false
            button.imagePosition = .imageOnly
            button.image = Self.themeSwatch(theme, selected: selected)
            button.setAccessibilityRole(.radioButton)
            button.state = selected ? .on : .off
            button.toolTip = localized("Тема «\(theme.rawValue)»", "\(theme.rawValue) theme")
            button.setAccessibilityLabel(button.toolTip)
            row.addSubview(button)
            row.swatches.append(button)
        }
    }

    static func themeSwatch(_ theme: KindleTheme, selected: Bool) -> NSImage {
        NSImage(size: NSSize(width: 28, height: 28), flipped: false) { rect in
            if selected {
                theme.controlOutline.setStroke()
                let outline = NSBezierPath(roundedRect: rect.insetBy(dx: 1.5, dy: 1.5), xRadius: 7, yRadius: 7)
                outline.lineWidth = 1
                outline.stroke()
            }
            theme.swatch.setFill()
            NSBezierPath(roundedRect: rect.insetBy(dx: 4, dy: 4), xRadius: 4, yRadius: 4).fill()
            if selected {
                let mark = NSBezierPath()
                mark.move(to: NSPoint(x: 9.5, y: 14))
                mark.line(to: NSPoint(x: 13, y: 10.5))
                mark.line(to: NSPoint(x: 19, y: 17.5))
                mark.lineWidth = 2
                mark.lineCapStyle = .round
                mark.lineJoinStyle = .round
                theme.checkmarkColor.setStroke()
                mark.stroke()
            }
            return true
        }
    }

    @objc private func changeTheme(_ sender: NSButton) {
        guard KindleTheme.selectionEnabled else { return }
        let theme = KindleTheme.allCases[sender.tag]
        guard theme != KindleTheme.current else { return }
        onThemeChange?(theme)
    }

    private static let privacyID = NSUserInterfaceItemIdentifier("PrivacyPolicyLink")

    private func makePrivacyLink() -> NSButton {
        let title = localized("Политика конфиденциальности", "Privacy Policy")
        let link = PointingHandButton(title: title, target: self, action: #selector(openPrivacyPolicy))
        link.identifier = Self.privacyID
        link.isBordered = false
        link.setAccessibilityRole(.link)
        link.setAccessibilityLabel(title)
        link.toolTip = title
        link.attributedTitle = settingsLink(localized("Конфиденциальность ↗", "Privacy Policy ↗"))
        link.setFrameSize(NSSize(width: ceil(link.attributedTitle.size().width) + 4, height: 22))
        return link
    }

    @objc private func openPrivacyPolicy() {
        let url = localized("https://escapism-commits.github.io/Drop2Read/privacy/",
                            "https://escapism-commits.github.io/Drop2Read/en/privacy/")
        if let page = URL(string: url) { _ = openExternalURL(page) }
    }

    private func addDonationFooter(to content: NSView, image: NSImage?) -> [NSButton] {
        let footer = DonationFooter(frame: NSRect(x: 28, y: 0, width: content.bounds.width - 56, height: DonationFooter.height))
        footer.autoresizingMask = .width
        content.addSubview(footer)

        let divider = NSBox(frame: NSRect(x: 0, y: footer.bounds.height - 1, width: footer.bounds.width, height: 1))
        divider.boxType = .separator
        divider.autoresizingMask = .width
        footer.addSubview(divider)

        let link = footer.link
        link.target = self
        link.action = #selector(openDonationPage)
        guard let image else {
            let space = NSView()
            footer.installCode(space)
            let label = NSTextField(labelWithString: localized("QR-код", "QR code"))
            label.frame = NSRect(x: 0, y: space.bounds.midY - 9, width: space.bounds.width, height: 18)
            label.autoresizingMask = [.width, .minYMargin, .maxYMargin]
            label.alignment = .center
            label.font = .systemFont(ofSize: 11)
            label.textColor = .secondaryLabelColor
            space.addSubview(label)
            return [link]
        }

        let qr = DonationQRButton(image: image, target: self, action: #selector(openDonationPage))
        qr.isBordered = false
        qr.imageScaling = .scaleProportionallyUpOrDown
        qr.toolTip = localized("Открыть страницу доната на Boosty", "Open the donation page on Boosty")
        qr.setAccessibilityLabel(localized("QR-код для поддержки автора", "QR code to support the developer"))
        footer.installCode(qr)

        return [qr, link]
    }

    @objc private func openDonationPage() {
        _ = openExternalURL(Self.donationURL)
    }

    private func addHelpButton(after anchor: NSTextField, label: String, explanation: String, in view: NSView) -> NSButton {
        let button = NSButton(
            image: NSImage(systemSymbolName: "info.circle", accessibilityDescription: nil) ?? NSImage(),
            target: self, action: #selector(showHelp(_:))
        )
        button.isBordered = false
        button.contentTintColor = .systemGray
        button.frame = NSRect(x: anchor.frame.maxX, y: anchor.frame.midY - 13, width: 20, height: 25)
        button.toolTip = explanation
        button.setAccessibilityLabel(label)
        button.setAccessibilityHelp(explanation)
        view.addSubview(button)
        return button
    }

    @objc private func showHelp(_ button: NSButton) {
        guard let message = button.toolTip else { return }
        showPopover(message, at: button, width: 294)
    }

    @objc private func jumpToGuideSection(_ sender: NSButton) {
        guard let scroll = sender.enclosingScrollView as? GuideScrollView,
              let text = scroll.documentView?.subviews.compactMap({ $0 as? NSTextView }).first,
              let layout = text.layoutManager, let container = text.textContainer else { return }
        let glyph = layout.glyphIndexForCharacter(at: sender.tag)
        let line = layout.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
        let y = floor(text.frame.minY + line.minY) - 3
        scroll.navigate(to: y)
    }

    private func guideFieldSnapshot(sender isSender: Bool, width: CGFloat) -> NSImageView {
        let sample = NSView(frame: NSRect(x: 0, y: 0, width: width - 2 * GuideFieldSnapshot.paddingX,
                                          height: GuideFieldSnapshot.contentHeight))
        let label = isSender ? localized("Адрес отправителя", "Sender address") : localized("Адрес Kindle", "Kindle address")
        let field = NSTextField()
        let title = addField(field, outline: NSBox(), label: label, placeholder: "",
                             value: isSender ? "reader@example.com" : "reader@kindle.com", y: 1, in: sample)
        _ = addHelpButton(after: title, label: label, explanation: "", in: sample)
        _ = addAddressPicker(for: field, label: label, action: #selector(chooseKindleAddress), in: sample)
        return GuideFieldSnapshot(sample: sample, label: localized("Пример поля «\(label)»", "Example of the \(label) field"))
    }

    @objc private func showGuide(_ button: NSButton) {
        guard let window, window.attachedSheet == nil else { return }
        help.close()
        let width = min(438, max(360, window.contentView?.bounds.width ?? 438))
        let bounds = NSRect(x: 0, y: 0, width: width, height: 516)
        let sheet = NSPanel(contentRect: bounds, styleMask: [.titled, .fullSizeContentView],
                            backing: .buffered, defer: false)
        sheet.title = button.title
        sheet.titleVisibility = .hidden
        sheet.titlebarAppearsTransparent = true
        sheet.backgroundColor = NSColor.white.inDarkMode(.graphitePanel)
        sheet.hidesOnDeactivate = false
        let content = NSView(frame: bounds)
        sheet.contentView = content
        let titleWidth = width - 80
        let title = addLabel(Self.guideSpacing(button.title), at: NSRect(x: 22, y: bounds.maxY - 53, width: titleWidth, height: 30),
                             font: .systemFont(ofSize: 20, weight: .bold), in: content)
        while let font = title.font, font.pointSize > 16, title.intrinsicContentSize.width > titleWidth {
            title.font = .systemFont(ofSize: font.pointSize - 0.5, weight: .bold)
        }

        let headerDivider = NSBox()
        headerDivider.boxType = .separator
        headerDivider.frame = NSRect(x: 0, y: title.frame.minY - 14, width: bounds.width, height: 1)
        content.addSubview(headerDivider)

        let arrowPadding: CGFloat = 8
        let arrow = GuideArrow(frame: NSRect(x: bounds.midX - 12, y: arrowPadding, width: 24, height: 24))
        arrow.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: localized("Листай вниз", "Scroll down"))?
            .withSymbolConfiguration(.init(pointSize: 15, weight: .light))
        arrow.contentTintColor = KindleInterface.guideArrowColor(for: .current)
        content.addSubview(arrow)

        let scrollBottom = arrow.frame.maxY + arrowPadding
        let scroll = GuideScrollView(frame: NSRect(x: 24, y: scrollBottom, width: width - 36,
                                                   height: headerDivider.frame.minY - 11 - scrollBottom))
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        let columnWidth = min(386, scroll.contentSize.width - 4)
        let exampleWidth = columnWidth - Self.stepIndent
        let rowWidth = exampleWidth - 2 * GuideSnapshot.paddingX
        let appIcon = KindleTheme.current.icon
        let rowImage = NSImage(size: NSSize(width: rowWidth, height: 36), flipped: false) { bounds in
            NSColor.controlBackgroundColor.setFill()
            bounds.fill()
            appIcon.draw(in: NSRect(x: 6, y: 4, width: 28, height: 28))
            ("Drop2Read" as NSString).draw(at: NSPoint(x: 40, y: 10), withAttributes: [
                .font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor])
            NSColor.systemBlue.setFill()
            NSBezierPath(roundedRect: NSRect(x: rowWidth - 41, y: 8, width: 34, height: 20), xRadius: 10, yRadius: 10).fill()
            NSColor.white.setFill()
            NSBezierPath(ovalIn: NSRect(x: rowWidth - 25, y: 10, width: 16, height: 16)).fill()
            return true
        }
        let extensionSnapshot = GuideSnapshot(frame: NSRect(x: 0, y: 0, width: exampleWidth,
                                                             height: 36 + 2 * GuideSnapshot.paddingY))
        extensionSnapshot.imageScaling = .scaleNone
        extensionSnapshot.image = rowImage
        extensionSnapshot.setAccessibilityLabel(localized("Приложение Drop2Read включено в Finder", "Drop2Read is enabled in Finder"))
        let guide = Self.guideText(extensionHeight: extensionSnapshot.frame.height, gmailAvailable: googleClient != nil, width: columnWidth)
        guard let instructions = makeTextView(guide.text, width: columnWidth),
              let layout = instructions.layoutManager, let container = instructions.textContainer else { return }
        let document = GuideDocument()
        let rowHeight: CGFloat = 22
        var y: CGFloat = 0
        var items: [GuideLinkButton] = []
        for (index, heading) in guide.headings.enumerated() {
            let hasSubsections = index + 1 < guide.headings.count && !guide.headings[index + 1].section
            if heading.section && hasSubsections {
                if y > 0 { y += 7 }
                let label = NSTextField(labelWithString: heading.title)
                label.font = .systemFont(ofSize: 13, weight: .semibold)
                label.textColor = .labelColor
                label.sizeToFit()
                label.frame.origin = NSPoint(x: -2, y: y + floor((rowHeight - label.frame.height) / 2))
                document.addSubview(label)
            } else {
                let item = GuideLinkButton(title: heading.title, target: self, action: #selector(jumpToGuideSection(_:)))
                item.tag = heading.index
                item.configure()
                item.frame = NSRect(x: heading.section ? 0 : 11, y: y, width: ceil(item.attributedTitle.size().width) + (heading.section ? 0 : 10), height: rowHeight)
                document.addSubview(item)
                items.last?.nextKeyView = item
                items.append(item)
            }
            y += rowHeight
        }

        let gapAbove: CGFloat = 12
        func snapshotTop(after character: Int) -> CGFloat {
            let glyph = layout.glyphIndexForCharacter(at: character)
            let line = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            return ceil(line.minY + layout.location(forGlyphAt: glyph).y) + 13
        }
        // Measure heading gaps from the visible panel or image when it ends a section.
        var previousBottoms: [Int: CGFloat] = [:]
        for (hint, _) in guide.hints {
            let glyphs = layout.glyphRange(forCharacterRange: hint, actualCharacterRange: nil)
            previousBottoms[NSMaxRange(hint) + 1] = layout.boundingRect(forGlyphRange: glyphs, in: container).maxY + 10
        }
        if let character = guide.examples.last {
            previousBottoms[character + 2] = snapshotTop(after: character) + extensionSnapshot.frame.height
        }
        let gapBelow = Self.spaceGuideHeadings(guide.headings, in: instructions, previousBottoms: previousBottoms)
        let divider = NSBox()
        divider.boxType = .separator
        divider.frame = NSRect(x: 0, y: y + gapAbove, width: columnWidth, height: 1)
        document.addSubview(divider)
        instructions.setFrameOrigin(NSPoint(x: 0, y: y + gapAbove + 1 + gapBelow))
        document.setFrameSize(NSSize(width: columnWidth, height: instructions.frame.maxY))
        for (hint, indent) in guide.hints {
            let glyphs = layout.glyphRange(forCharacterRange: hint, actualCharacterRange: nil)
            let hintBounds = layout.boundingRect(forGlyphRange: glyphs, in: container)
            let hintBox = NSBox()
            hintBox.boxType = .custom
            hintBox.borderWidth = 0
            hintBox.cornerRadius = 8
            hintBox.fillColor = KindleTheme.current.panelBackground
            hintBox.frame = NSRect(x: indent, y: instructions.frame.minY + hintBounds.minY - 10,
                                   width: columnWidth - indent, height: hintBounds.height + 20)
            document.addSubview(hintBox)
        }
        document.addSubview(instructions)
        // Anchor decorative icons to the final text layout, after all heading gaps are applied.
        for (index, provider) in guide.icons {
            let glyph = layout.glyphIndexForCharacter(at: index)
            let line = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let size: CGFloat = provider == .gmail ? 17 : 21
            let icon = NSImageView(frame: NSRect(x: Self.stepIndent + 9 - size / 2,
                                                y: instructions.frame.minY + line.midY - size / 2,
                                                width: size, height: size))
            icon.image = provider.icon
            icon.imageScaling = .scaleProportionallyUpOrDown
            icon.setAccessibilityElement(false)
            document.addSubview(icon)
        }
        for (index, character) in guide.examples.enumerated() {
            let snapshot: NSView
            if index == 2 {
                snapshot = extensionSnapshot
            } else {
                snapshot = guideFieldSnapshot(sender: index == 1, width: exampleWidth)
            }
            snapshot.setFrameOrigin(NSPoint(x: Self.stepIndent, y: instructions.frame.minY + snapshotTop(after: character)))
            document.addSubview(snapshot)
        }
        scroll.documentView = document
        content.addSubview(scroll)

        let close = GuideCircleButton(.close, target: self, action: #selector(closeGuide(_:)))
        let baseline = title.frame.maxY - title.firstBaselineOffsetFromTop
        let scale = window.backingScaleFactor
        let centerY = ((baseline + (title.font?.capHeight ?? 0) / 2) * scale).rounded() / scale
        let columnRight = instructions.convert(instructions.bounds, to: content).maxX
        let closeX = columnRight - GuideCircleButton.diameter / 2
        close.setFrameOrigin(NSPoint(x: closeX - close.bounds.midX, y: centerY - close.bounds.midY))
        close.setAccessibilityLabel(localized("Закрыть", "Close"))
        close.toolTip = localized("Закрыть", "Close")
        content.addSubview(close)
        close.keyEquivalent = "\u{1b}"
        close.keyEquivalentModifierMask = []
        close.nextKeyView = items.first
        items.last?.nextKeyView = instructions
        let topButton = GuideCircleButton(.up, target: scroll, action: #selector(GuideScrollView.returnToTop(_:)))
        topButton.setFrameOrigin(NSPoint(x: arrow.frame.midX - topButton.bounds.midX,
                                         y: arrow.frame.midY - topButton.bounds.midY))
        topButton.setAccessibilityLabel(localized("Вернуться к оглавлению", "Back to contents"))
        let up = GuideUpGlyph(frame: arrow.frame.offsetBy(dx: -topButton.frame.minX, dy: -topButton.frame.minY))
        up.image = arrow.image
        up.contentTintColor = arrow.contentTintColor
        up.setAccessibilityElement(false)
        topButton.addSubview(up)
        content.addSubview(topButton)
        arrow.track(scroll, topButton: topButton)
        instructions.nextKeyView = topButton
        topButton.nextKeyView = close
        sheet.initialFirstResponder = close
        window.beginSheet(sheet)
    }

    @objc private func closeGuide(_ sender: NSButton) {
        guard let sheet = sender.window else { return }
        sheet.sheetParent?.endSheet(sheet)
    }

    private func makeTextView(_ text: NSAttributedString, width textWidth: CGFloat) -> NSTextView? {
        let explanation = NSTextView(usingTextLayoutManager: false)
        guard let layout = explanation.layoutManager, let container = explanation.textContainer else { return nil }
        explanation.textContainerInset = .zero
        container.widthTracksTextView = false
        container.heightTracksTextView = false
        container.containerSize = NSSize(width: textWidth, height: .greatestFiniteMagnitude)
        container.lineFragmentPadding = 0
        explanation.textStorage?.setAttributedString(text)
        layout.ensureLayout(for: container)

        let textHeight = ceil(layout.usedRect(for: container).maxY)
        explanation.frame = NSRect(x: 0, y: 0, width: textWidth, height: textHeight)
        explanation.selectedTextAttributes[.backgroundColor] = KindleTheme.current.textSelection
        explanation.selectedTextAttributes[.foregroundColor] = NSColor.labelColor
        explanation.isEditable = false
        explanation.isSelectable = true
        explanation.drawsBackground = false
        return explanation
    }

    private func showPopover(_ message: String, at button: NSButton, width: CGFloat) {
        guard let controller = helpContent(message, width: width) else { return }
        help.close()
        help.contentViewController = controller
        help.contentSize = controller.view.frame.size
        help.behavior = .transient
        help.show(relativeTo: button.bounds, of: button, preferredEdge: .maxX)
    }

    func helpContent(_ message: String, width: CGFloat) -> NSViewController? {
        let text = NSAttributedString(string: message, attributes: [
            .font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor
        ])
        guard let explanation = makeTextView(text, width: width) else { return nil }
        let controller = NSViewController()
        controller.view = HelpBackground(frame: NSRect(x: 0, y: 0, width: width + 32, height: explanation.frame.height + 32))
        explanation.setFrameOrigin(NSPoint(x: 16, y: 16))
        controller.view.addSubview(explanation)
        return controller
    }

    private static func switchImage(isOn: Bool) -> NSImage {
        NSImage(size: NSSize(width: 38, height: 22), flipped: false) { bounds in
            let track = isOn ? KindleTheme.current.swatch : NSColor(srgbRed: 0.84, green: 0.84, blue: 0.86, alpha: 1)
            track.inDarkMode(NSColor(white: isOn ? 0.8 : 0.29, alpha: 1)).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 11, yRadius: 11).fill()
            let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 10.5, yRadius: 10.5)
            KindleTheme.current.controlOutline.setStroke()
            outline.lineWidth = 1
            outline.stroke()
            NSColor.white.inDarkMode(isOn ? .graphitePanel : .white).setFill()
            NSBezierPath(ovalIn: NSRect(x: isOn ? 18 : 2, y: 2, width: 18, height: 18)).fill()
            return true
        }
    }

    private func updateRecipientAccessory() {
        guard let picker = recipientPicker else { return }
        let confirming = !saved.isHidden && saved.superview === recipient.superview &&
                         recipientOutline.frame.contains(saved.frame)
        picker.isHidden = hasKindleAddressDraft
        // Keep the address menu clickable while the confirmation replaces its chevron.
        picker.imagePosition = confirming ? .noImage : .imageOnly
        saveButton.isHidden = !hasKindleAddressDraft
        let trailing = hasKindleAddressDraft || confirming ? saveButton.frame.minX : picker.frame.minX
        recipient.frame.size.width = trailing - 6 - recipient.frame.minX
    }

    private func showSaved(in row: NSView, y: CGFloat? = nil) {
        hideSaved?.cancel()
        saved.removeFromSuperview()
        saved.stringValue = localized("✓ Сохранено", "✓ Saved")
        saved.alignment = y == nil ? .center : .right
        if let y {
            saved.frame = NSRect(x: row.bounds.width - 103, y: y - 8, width: 103, height: 16)
        } else {
            let slot = saveButton.frame
            let height = ceil(saved.intrinsicContentSize.height)
            saved.frame = NSRect(x: slot.minX, y: slot.midY - height / 2, width: slot.width, height: height)
        }
        row.addSubview(saved)
        saved.isHidden = false
        updateRecipientAccessory()
        let hide = DispatchWorkItem { [weak self] in
            self?.saved.isHidden = true
            self?.updateRecipientAccessory()
        }
        hideSaved = hide
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: hide)
    }

    @objc private func commitAddress() {
        window?.makeFirstResponder(nil)
        saveKindleInput()
    }

    @objc private func optionChanged(_ toggle:NSButton) {
        guard toggle.isEnabled, let row = toggle.superview else { return }
        showSaved(in:row,y:row.bounds.midY)
        if toggle === sound { onSaveSound?(toggle.state == .on) }
        else { onSaveCloseMail?(toggle.state == .on) }
    }

    private func saveKindleDraft(at location: NSPoint) {
        guard hasKindleAddressDraft, let content = window?.contentView,
              let clicked = content.hitTest(content.superview?.convert(location, from: nil) ?? location),
              clicked === content || clicked === recipient.superview || clicked is HeaderBackground else { return }
        window?.makeFirstResponder(nil)
        saveKindleInput()
    }

    private func saveKindleInput() {
        let address = KindleReader.trimAddress(recipient.stringValue)
        let current = readers.defaultReader?.address ?? ""
        if address.isEmpty || address == current {
            setKindleAddress(current)
            return
        }
        guard KindleReader.accepts(address) else {
            showAddressError(.format)
            return
        }
        var updated = readers
        updated.selectAddress(address)
        if saveReaders(updated) {
            setKindleAddress(readers.defaultReader?.address ?? address)
            reviewSelection()
        }
    }

    private func saveReaders(_ updated: KindleReaders) -> Bool {
        do {
            try onSaveReaders?(updated)
            readers = updated
            if let form = recipient.superview { showSaved(in: form) }
            return true
        } catch {
            saved.isHidden = true
            showAddressError(.save)
            return false
        }
    }

    func controlTextDidChange(_ notification: Notification) {
        if notification.object as? NSTextField === recipient {
            showKindleAddressDraft()
        }
    }

    private func showKindleAddressDraft() {
        addressError = nil
        saved.isHidden = true
        if !hasKindleAddressDraft {
            hasKindleAddressDraft = true
        }
        recipientFeedback.stringValue = ""
        updateFieldOutlines()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        guard control === recipient else { return false }
        if command == #selector(NSResponder.insertNewline(_:)) { commitAddress(); return true }
        if command == #selector(NSResponder.cancelOperation(_:)) {
            window?.makeFirstResponder(nil)
            setKindleAddress(readers.defaultReader?.address ?? "")
            return true
        }
        return false
    }

    @objc private func chooseKindleAddress() {
        window?.makeFirstResponder(nil)
        showAddressMenu(kindleAddressMenu(), below: recipientOutline)
    }

    func kindleAddressMenu() -> AddressMenu {
        AddressMenu(
            addresses: readers.devices.map(\.address),
            currentAddress: readers.defaultReader?.address ?? "",
            add: { [weak self] in
                guard let self else { return }
                self.setKindleAddress("")
                self.showKindleAddressDraft()
                self.recipient.selectText(nil)
            },
            remove: { [weak self] address in self?.confirmKindleRemoval(address) },
            select: { [weak self] address in self?.selectKindleAddress(address) }
        )
    }

    func selectKindleAddress(_ address: String) {
        let current = readers.defaultReader?.address ?? ""
        setKindleAddress(current)
        guard KindleReader.accepts(address) else { showAddressError(.format); return }
        guard address != current || readers.destination(for: nil) == nil else { return }
        var updated = readers
        updated.selectAddress(address)
        if saveReaders(updated) {
            setKindleAddress(updated.defaultReader?.address ?? "")
            reviewSelection()
        }
    }

    private func setKindleAddress(_ address: String) {
        recipient.stringValue = address
        addressError = nil
        recipientFeedback.stringValue = ""
        hasKindleAddressDraft = false
        if waiting != nil && address.isEmpty && readers.devices.isEmpty { requestKindleAddress() }
        else { updateFieldOutlines() }
    }

    private func confirmKindleRemoval(_ address: String) {
        guard let window else { return }
        let alert = Self.kindleRemovalAlert(for: address, last: readers.devices.count == 1)
        alert.icon = KindleTheme.current.icon
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertSecondButtonReturn else { return }
            self?.removeKindleAddress(address)
        }
    }

    static func kindleRemovalAlert(for address: String, last: Bool = false) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = localized("Удалить адрес Kindle?", "Remove Kindle address?")
        alert.informativeText = localized("\(address) будет удалён из списка читалок.",
                                          "\(address) will be removed from your list of Kindles.")
        alert.addButton(withTitle: localized("Отмена", "Cancel"))
        if last {
            alert.informativeText += localized("\nДля отправки книг понадобится новый адрес Kindle.",
                                               "\nYou’ll need another Kindle address to send books.")
        }
        alert.addButton(withTitle: localized("Удалить", "Remove")).hasDestructiveAction = true
        return alert
    }

    func removeKindleAddress(_ address: String) {
        let current = recipient.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        var updated = readers
        updated.removeAddress(address)
        guard saveReaders(updated) else { return }
        addressError = nil
        recipientFeedback.stringValue = ""
        updateFieldOutlines()
        if readers.devices.isEmpty && !hasKindleAddressDraft {
            saved.isHidden = true
            setKindleAddress("")
            window?.makeFirstResponder(recipient)
        } else if current.caseInsensitiveCompare(address) == .orderedSame {
            setKindleAddress(readers.defaultReader?.address ?? "")
        }
    }

    private var selectedGmail: Bool {
        senderProvider == .gmail
    }

    @objc private func chooseAccount(_ button: NSButton) {
        window?.makeFirstResponder(nil)
        refreshSenderMenu(from:button) { [weak self] menu in
            guard let self else { return }
            self.showAddressMenu(menu, below:self.senderOutline)
        }
    }

    func refreshSenderMenu(from button:NSButton, show:@escaping (AddressMenu)->Void) {
        fetchAccounts(from:button, silent:true) { [weak self] result in
            guard let self else { return }
            if case .success(let accounts) = result { self.refreshSenderConnection(from:accounts) }
            show(self.senderAddressMenu(accounts:(try? result.get()) ?? []))
        }
    }

    func senderAddressMenu(accounts: [String], newMail: Set<String> = []) -> AddressMenu {
        let cachedMail = GmailAccounts.merged([],accounts)
        let gmail = GmailAccounts.merged([],connectedGmailAccounts())
        return AddressMenu(addresses:cachedMail, currentAddress:sender.stringValue, newAddresses:newMail,
                    addTitle: AddressMenu.addSenderTitle, gmailAddresses:googleClient == nil && gmail.isEmpty ? nil : gmail,
                    currentProvider:senderProvider, selectGmail:{ [weak self] in self?.selectSender($0,via:.gmail) },
                    add: { [weak self] in
            self?.providerChoice(setup:false) { [weak self] in
                self?.openMailAccountSettings(from:accounts)
            }
        }, select: { [weak self] address in
            self?.selectSenderFromMail(address)
        })
    }

    private func refreshAccountsAfterSettings() {
        guard let previous = accountsBeforeSettings, let senderPicker, accountTask == nil else { return }
        accountsBeforeSettings = nil
        fetchAccounts(from: senderPicker) { [weak self] result in
            guard let self, case .success(let accounts) = result else { return }
            self.refreshSenderConnection(from: accounts)
            let current = Set(accounts.map { $0.lowercased() })
            if !current.subtracting(previous).isEmpty {
                self.showSenderFeedback(localized("Адреса обновлены. Нажми на поле и выбери отправителя.", "Addresses updated. Click the field to choose a sender."), neutral: true)
            } else if self.senderFeedback.stringValue.isEmpty {
                self.showSenderFeedback(localized("Нет нового адреса? В «Почте» выбери «Добавить учётную запись».", "Missing address? In Mail, choose Mail → Add Account."), neutral: true)
            }
        }
    }

    private func openMailAccountSettings(from accounts: [String]) {
        window?.initialFirstResponder = nil
        window?.makeFirstResponder(nil)
        guard let opened = openAccountSetup() else { return }
        accountsBeforeSettings = Set(accounts.map { $0.lowercased() })
        if !opened {
            accountsBeforeSettings = nil
            showSenderFeedback(localized("Открой «Почта → Добавить учётную запись».", "Open Mail → Add Account."))
        }
    }

    func selectSenderFromMail(_ address: String) {
        selectSender(address,via:.mail)
    }

    private func selectSender(_ address:String, via provider:SenderProvider) {
        let changed = address != savedSenderAddress || provider != senderProvider
        senderProvider = provider
        savedSenderUnavailable = false
        configureSenderOption(google:selectedGmail)
        sender.stringValue = address
        refreshProviderIcon()
        if changed {
            onSaveSender?(address,provider)
            savedSenderAddress = address
            if let form = sender.superview { showSaved(in: form, y: senderOutline.frame.maxY + 17) }
        }
        showSenderFeedback("", neutral: true)
    }

    func showMissingSender(from accounts: [String]) {
        refreshSenderConnection(from: accounts)
    }

    func refreshSenderConnection(from accounts: [String]) {
        let address = savedSenderAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        let unavailableSender = !selectedGmail && !address.isEmpty && !accounts.contains(where: { $0.caseInsensitiveCompare(address) == .orderedSame })
        savedSenderUnavailable = unavailableSender
        if !unavailableSender {
            showSenderFeedback("", neutral: true)
        } else {
            showSenderFeedback(localized("Адрес недоступен в Почте. Выбери другой в настройках приложения.",
                                         "Address unavailable in Mail. Choose another in the app settings."))
        }
    }

    private func showAddressMenu(_ menu: NSMenu, below outline: NSBox) {
        guard window?.isVisible == true, let container = outline.superview else { return }
        help.close()
        menu.minimumWidth = outline.frame.width
        menu.popUp(positioning: nil, at: NSPoint(x: outline.frame.minX, y: outline.frame.minY - 2), in: container)
    }

    private func fetchAccounts(from button: NSButton, silent:Bool = false, completion: @escaping (Result<[String], Error>) -> Void) {
        guard let loadAccounts = silent ? (loadAuthorizedAccounts ?? self.loadAccounts) : self.loadAccounts, accountTask == nil else { return }
        showSenderFeedback("", neutral: true)
        setSenderLoading(true, picker: button)
        button.isEnabled = false
        accountTask = Task { [weak self] in
            let result: Result<[String], Error>
            do {
                result = .success(try await loadAccounts())
            } catch {
                result = .failure(error)
            }
            button.isEnabled = true
            guard let self else { return }
            self.setSenderLoading(false, picker: button)
            self.accountTask = nil
            guard !Task.isCancelled else { return }
            if case .failure(let error) = result {
                if silent && (error as? MailAutomation.Failure)?.code == -1743 {
                    completion(result)
                    return
                } else if (error as? MailAutomation.Failure)?.code == -1743 {
                    self.showSenderFeedback(localized("Разреши управление Почтой в настройках «Автоматизация».", "Allow access to Mail in Automation settings."))
                } else {
                    self.showSenderFeedback(localized("Не удалось подключиться к Почте.", "Couldn’t connect to Mail."))
                }
            }
            completion(result)
        }
    }

    private func showSenderFeedback(_ message: String, neutral: Bool = false) {
        senderFeedback.textColor = neutral ? .secondaryLabelColor : .systemRed
        senderFeedback.stringValue = message
        updateFieldOutlines()
    }

    private func positionCloseMailRow() {
        guard let content = closeMailRow.superview else { return }
        // Preserve the label-to-field gap. Make room only for visible feedback.
        let extra: CGFloat = recipientFeedback.stringValue.isEmpty ? 0 : 3
        let delta = recipientOutline.frame.minY - 68 - extra - senderOutline.frame.minY
        if delta != 0 { senderControls.forEach { $0.frame.origin.y += delta } }
        if saved.superview === sender.superview && saved.frame.midY < recipientOutline.frame.minY {
            saved.frame.origin.y = senderOutline.frame.maxY + 9
        }
        let bottom = senderOutline.convert(senderOutline.bounds, to: content).minY
        let gap: CGFloat = senderFeedback.stringValue.isEmpty ? 16 : 21
        closeMailRow.frame.origin.y = bottom - gap - closeMailRow.frame.height
        soundRow.frame.origin.y = closeMailRow.frame.minY - Layout.optionSpacing
        if let rows = appearanceRows {
            rows.frame.origin.y = min(DonationFooter.height + 24, soundRow.frame.minY - rows.frame.height - 15)
        }
    }

    private func setSenderLoading(_ loading: Bool, picker: NSButton) {
        sender.isHidden = loading
        refreshProviderIcon()
        picker.isHidden = loading
        senderLoading.isHidden = !loading
        senderProgress.isHidden = !loading
        if loading {
            senderProgress.startAnimation(nil)
            window?.displayIfNeeded()
        } else {
            senderProgress.stopAnimation(nil)
        }
    }

    private func addAddressPicker(for field: NSTextField, label: String, action: Selector, in view: NSView) -> NSButton {
        field.frame.size.width -= 34
        let button = AddressPicker(
            image: NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil) ?? NSImage(),
            target: self, action: action
        )
        button.isBordered = false
        button.contentTintColor = accent
        button.autoresizingMask = .minXMargin
        button.frame = NSRect(x: view.bounds.maxX - AddressMenu.pickerInset - 17.5, y: field.frame.midY - 12.5, width: 35, height: 25)
        button.toolTip = label
        button.setAccessibilityLabel(label)
        view.addSubview(button)
        return button
    }

    private func fieldLabel(_ text: String) -> NSTextField {
        let title = NSTextField(labelWithString: text)
        title.font = .systemFont(ofSize: 14, weight: .semibold)
        title.sizeToFit()
        return title
    }

    static func styleBorder(_ border: NSBox, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat = 27) {
        border.frame = NSRect(x: x, y: y, width: width, height: height)
        border.autoresizingMask = .width
        border.boxType = .custom
        border.cornerRadius = 6
        border.contentViewMargins = .zero
        border.borderWidth = 1
        border.borderColor = Self.inputBorder
        border.fillColor = .fieldSurface
    }

    static func updateBorder(_ outline: NSBox, focused: Bool, hasError: Bool) {
        outline.borderColor = hasError ? .systemRed : focused ? accent : Self.inputBorder
        outline.borderWidth = focused || hasError ? 1.5 : 1
    }

    static func styleAddress(_ field: NSTextField, in border: NSBox) {
        // A shared line box keeps the baseline stable when AppKit attaches the field editor.
        field.frame = NSRect(x: border.frame.minX + 8, y: round(border.frame.midY - 9.5), width: border.frame.width - 16, height: 19)
        field.autoresizingMask = .width
        field.cell = AddressFieldCell(textCell: "")
        field.font = .systemFont(ofSize: 14)
        let gray: CGFloat = 98.0 / 255.0
        field.textColor = NSColor(srgbRed: gray, green: gray, blue: gray, alpha: 1).inDarkMode(.labelColor)
        field.isBezeled = false
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.isEditable = true
        field.isSelectable = true
        field.usesSingleLineMode = true
    }

    private func addField(_ field: NSTextField, outline border: NSBox, label: String, placeholder: String,
                          value: String, y: CGFloat, in view: NSView) -> NSTextField {
        let title = fieldLabel(label)
        title.frame.origin = NSPoint(x: 0, y: y + 35)
        view.addSubview(title)

        Self.styleBorder(border, x: 0, y: y, width: view.bounds.width)
        view.addSubview(border)
        Self.styleAddress(field, in: border)
        field.placeholderString = placeholder
        field.stringValue = value
        field.setAccessibilityLabel(label)
        view.addSubview(field)
        return title
    }

    @discardableResult
    private func addLabel(_ title: String, at frame: NSRect, font: NSFont = .systemFont(ofSize: 13),
                          color: NSColor = .labelColor, in view: NSView) -> NSTextField {
        let label = NSTextField(labelWithString: title)
        label.frame = frame
        label.font = font
        label.textColor = color
        view.addSubview(label)
        return label
    }
}

func installMainMenu(in app: NSApplication) {
    let main = NSMenu()
    let appItem = NSMenuItem()
    let appMenu = NSMenu()
    appMenu.addItem(withTitle: localized("Завершить «Drop2Read»", "Quit Drop2Read"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    appItem.submenu = appMenu
    main.addItem(appItem)

    let editItem = NSMenuItem(title: localized("Правка", "Edit"), action: nil, keyEquivalent: "")
    let edit = NSMenu(title: localized("Правка", "Edit"))
    edit.addItem(withTitle: localized("Вырезать", "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
    edit.addItem(withTitle: localized("Скопировать", "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    edit.addItem(withTitle: localized("Вставить", "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    edit.addItem(withTitle: localized("Выбрать всё", "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
    editItem.submenu = edit
    main.addItem(editItem)
    appMenu.insertItem(.separator(), at: 0)
    appMenu.insertItem(withTitle: KindleSettingsWindow.setupWizardCommand, action: #selector(KindleSettingsWindow.restartSetup(_:)), keyEquivalent: "", at: 0)
    let windowItem = NSMenuItem()
    let windowMenu = NSMenu(title: localized("Окно", "Window"))
    windowMenu.addItem(withTitle: localized("Свернуть", "Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
    windowItem.submenu = windowMenu
    main.addItem(windowItem)
    app.mainMenu = main
}

enum SettingsFailure {
    static var title: String { localized("Что-то пошло не так", "Something went wrong") }
    static var details: String { localized("Попробуй ещё раз.", "Try again.") }
    static var inlineMessage: String { "\(title). \(details)" }
}

private final class HelpBackground: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.white.inDarkMode(.graphitePanel).setFill()
        bounds.fill()
    }
}

// CALayer stores a resolved CGColor. Re-resolve when an open window changes appearance.
private final class AdaptivePanel: NSView {
    var fill: NSColor? { didSet { updateFill() } }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateFill()
    }

    private func updateFill() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = fill?.cgColor
        }
    }
}

final class ProviderCard: PointingHandButton {
    var selectedProvider = false { didSet { setHovered(hovered) } }
    var connecting = false { didSet { setHovered(hovered) } }
    private var hovered = false
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self }.forEach { removeTrackingArea($0) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    override func resetCursorRects() {
        if isEnabled { super.resetCursorRects() }
    }
    override func mouseEntered(with event: NSEvent) { setHovered(true) }
    override func mouseExited(with event: NSEvent) { setHovered(false) }
    override var isEnabled: Bool {
        didSet {
            window?.invalidateCursorRects(for: self)
            setHovered(hovered)
        }
    }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        setHovered(hovered)
    }

    func setHovered(_ value: Bool) {
        hovered = value
        let active = value && isEnabled
        layer?.borderWidth = selectedProvider ? 2 : 1
        if effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua {
            let shade: CGFloat = selectedProvider ? (active ? 0.30 : 0.25) : (active || connecting ? 0.22 : 0.17)
            layer?.backgroundColor = NSColor(white: shade, alpha: 1).cgColor
            layer?.borderColor = NSColor(white: selectedProvider ? 0.81 : (active ? 0.68 : 0.43), alpha: 1).cgColor
            return
        }
        let accent = KindleTheme.current.accent
        let tint = selectedProvider ? (active ? 0.23 : 0.17) : (connecting ? 0.18 : (active ? 0.08 : 0))
        layer?.backgroundColor = tint > 0 ? accent.withAlphaComponent(CGFloat(tint)).cgColor : nil
        layer?.borderColor = accent.withAlphaComponent(selectedProvider || active ? 0.9 : 0.45).cgColor
    }
}

private final class GmailPermissionExample: NSView {
    override var isFlipped:Bool { true }
    override func draw(_ dirtyRect:NSRect) {
        func box(_ rect:NSRect,_ r:CGFloat,_ color:NSColor,_ stroke:NSColor?=nil,_ width:CGFloat=1){
            let path=NSBezierPath(roundedRect:rect,xRadius:r,yRadius:r)
            color.setFill();path.fill()
            if let stroke { stroke.setStroke();path.lineWidth=width;path.stroke() }
        }
        let theme = KindleTheme.current
        box(NSRect(x:0.75,y:36,width:396.5,height:54), 9,
            theme.background.inDarkMode(NSColor(white: 0.24, alpha: 1)),
            theme.accent.inDarkMode(NSColor(white: 0.59, alpha: 1)))
        box(NSRect(x:360.0,y:54,width:18,height:18),3,NSColor(srgbRed:0.08,green:0.37,blue:0.78,alpha:1))
        let check=NSBezierPath()
        check.move(to:.init(x:364.0,y:63))
        check.line(to:.init(x:367.5,y:66.5))
        check.line(to:.init(x:374.5,y:59))
        check.lineCapStyle = .round
        check.lineJoinStyle = .round
        check.lineWidth=2
        NSColor.white.setStroke()
        check.stroke()
        let p=NSBezierPath()
        p.move(to:.init(x:310.0,y:8))
        p.curve(to:.init(x:368.0,y:43),controlPoint1:.init(x:339.0,y:3),controlPoint2:.init(x:365.0,y:14))
        p.move(to:.init(x:359.0,y:36))
        p.line(to:.init(x:368.0,y:43))
        p.line(to:.init(x:375.0,y:33))
        p.lineWidth=2.3
        p.lineCapStyle = .round
        p.lineJoinStyle = .round
        theme.emphasis.setStroke()
        p.stroke()
    }
}

class SetupRecoveryOverlay: NSView {
    let retry = SetupButton()
    let cancel = PointingHandButton()
    let close = PointingHandButton()
    private let card = AdaptivePanel()
    private weak var previousFocus: NSResponder?
    var onRetry: (() -> Void)?
    var onCancel: (() -> Void)?

    init(bounds: NSRect, title: String, message: String, actionTitle: String,
         example: NSView, verticalOffset: CGFloat = 0, informational: Bool = false) {
        super.init(frame: bounds)
        autoresizingMask = [.width, .height]
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilitySubrole(.dialog)
        setAccessibilityLabel(title)
        let body = NSTextField(wrappingLabelWithString: message)
        body.font = .systemFont(ofSize: 14)
        let height = ceil(body.cell!.cellSize(forBounds: NSRect(x:0,y:0,width:378,height:500)).height)
        let bodyBottom = example.frame.maxY + 7
        let total = bodyBottom + height + 58
        card.frame = NSRect(x:round(bounds.midX-211), y:round(bounds.midY-total/2 + verticalOffset), width:422, height:total)
        card.autoresizingMask = [.minXMargin,.maxXMargin,.minYMargin,.maxYMargin]
        card.wantsLayer = true
        card.layer?.cornerRadius = 16
        card.fill = NSColor.white.inDarkMode(.graphitePanel)
        addSubview(card)

        let warning = NSImageView(frame:NSRect(x:21,y:total-44,width:22,height:22))
        warning.image = NSImage(systemSymbolName:informational ? "info.circle.fill" : "exclamationmark.circle.fill",accessibilityDescription:nil)
        warning.imageScaling = .scaleProportionallyUpOrDown
        warning.contentTintColor = informational ? .secondaryLabelColor : .systemRed
        card.addSubview(warning)
        let heading = NSTextField(labelWithString:title)
        heading.font = .systemFont(ofSize:19,weight:.semibold)
        heading.frame = NSRect(x:49,y:total-46,width:333,height:25)
        card.addSubview(heading)
        body.frame = NSRect(x:20,y:bodyBottom,width:378,height:height+1)
        card.addSubview(body)

        card.addSubview(example)

        close.frame = NSRect(x:380,y:total-47,width:28,height:28)
        close.image = NSImage(systemSymbolName:"xmark",accessibilityDescription:nil)
        close.imagePosition = .imageOnly
        close.contentTintColor = .secondaryLabelColor
        close.setAccessibilityLabel(localized("Закрыть","Close"))
        cancel.frame = NSRect(x:20,y:19,width:100,height:34)
        cancel.alignment = .left
        cancel.attributedTitle = settingsLink(informational ? localized("Закрыть","Close") : localized("Отмена","Cancel"),underlined:false)
        retry.frame = NSRect(x:204,y:19,width:196,height:34)
        retry.title = actionTitle
        for button in [close,cancel,retry] {
            button.isBordered = false
            button.target = self
            button.action = #selector(finish(_:))
            card.addSubview(button)
        }
    }

    required init?(coder:NSCoder) { fatalError() }
    override var acceptsFirstResponder: Bool { true }
    override func draw(_ dirtyRect:NSRect) {
        NSColor.black.withAlphaComponent(0.27).setFill()
        bounds.fill()
    }
    func present(in content:NSView) {
        previousFocus = content.window?.firstResponder
        content.addSubview(self,positioned:.above,relativeTo:nil)
        window?.makeFirstResponder(self)
    }
    override func keyDown(with event:NSEvent) {
        switch event.keyCode {
        case 53: finish(cancel)
        case 36,76: finish(retry)
        case 48: window?.makeFirstResponder(retry)
        default: super.keyDown(with:event)
        }
    }
    override func cancelOperation(_ sender: Any?) { finish(cancel) }
    func dismiss() {
        guard superview != nil else { return }
        window?.makeFirstResponder(previousFocus)
        removeFromSuperview()
    }

    @objc private func finish(_ sender:NSButton) {
        guard superview != nil else { return }
        dismiss()
        if sender === retry { onRetry?() } else { onCancel?() }
    }
}

final class MissingSenderOverlay: SetupRecoveryOverlay {
    init(bounds: NSRect, sender: String) {
        let address = NSTextField(labelWithString:sender)
        address.frame = NSRect(x:20, y:70, width:378, height:20)
        address.font = .systemFont(ofSize:14, weight:.medium)
        address.lineBreakMode = .byTruncatingMiddle
        address.toolTip = sender
        super.init(bounds:bounds,
                   title:localized("Адрес отправителя недоступен", "Sender address unavailable"),
                   message:localized("«Почта» не нашла этот адрес. Выбери другого отправителя, чтобы продолжить отправку.",
                                     "Mail couldn’t find this address. Choose another sender to continue sending."),
                   actionTitle:localized("Выбрать отправителя", "Choose sender"), example:address)
    }
    required init?(coder: NSCoder) { nil }
}

final class GmailPermissionOverlay: SetupRecoveryOverlay {
    static var permissionTitle: String {
        localized("Отправка электронных писем от вашего имени", "Send email on your behalf")
    }

    init?(error: Error, bounds: NSRect) {
        guard case GmailError.missingSendPermission = error else { return nil }
        let example = GmailPermissionExample(frame:NSRect(x:12,y:63,width:398,height:92))
        example.identifier = NSUserInterfaceItemIdentifier("GmailPermissionExample")
        let permission = NSTextField(labelWithString: Self.permissionTitle)
        permission.font = .systemFont(ofSize:14)
        permission.textColor = .labelColor
        permission.frame = NSRect(x:14,y:54,width:340,height:20)
        example.addSubview(permission)
        super.init(bounds: bounds,
                   title: localized("Разрешение не получено", "Permission not granted"),
                   message: localized(
                    "При входе в Google нужно разрешить Drop2Read отправку писем от твоего имени. Для этого поставь галочку, как на примере.",
                    "When you sign in to Google, allow Drop2Read to send email on your behalf. Check the box as shown below."),
                   actionTitle: localized("Попробовать ещё раз", "Try again"), example: example)
    }

    required init?(coder: NSCoder) { nil }
}

final class FinderSwitchIllustration: NSView {
    override var isFlipped: Bool { true }
    override init(frame: NSRect) {
        super.init(frame: frame)
        let icon = NSImageView(frame: NSRect(x: 12, y: 42, width: 36, height: 36))
        icon.image = KindleTheme.current.icon
        icon.imageScaling = .scaleProportionallyUpOrDown
        addSubview(icon)
        let label = NSTextField(labelWithString: "Drop2Read")
        label.font = .systemFont(ofSize: 14)
        label.frame = NSRect(x: 55, y: 50, width: 220, height: 20)
        addSubview(label)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(localized("Переключатель Drop2Read в разделе «Источники файлов»",
                                        "Drop2Read switch in File Providers"))
    }
    required init?(coder: NSCoder) { nil }
    override func draw(_ dirtyRect: NSRect) {
        let row = NSBezierPath(roundedRect: NSRect(x: 0.5, y: 33.5, width: bounds.width-1, height: 53), xRadius: 9, yRadius: 9)
        let theme = KindleTheme.current
        theme.background.inDarkMode(NSColor(white: 0.24, alpha: 1)).setFill()
        row.fill()
        theme.accent.inDarkMode(NSColor(white: 0.59, alpha: 1)).setStroke()
        row.stroke()
        let x = bounds.width-34
        NSColor.systemBlue.setFill()
        NSBezierPath(roundedRect: NSRect(x:x-17,y:50,width:34,height:20),xRadius:10,yRadius:10).fill()
        NSColor.white.setFill()
        NSBezierPath(ovalIn: NSRect(x:x-1,y:52,width:16,height:16)).fill()
        let arrow = NSBezierPath()
        arrow.move(to: NSPoint(x: x-58, y: 7))
        arrow.curve(to: NSPoint(x: x-1, y: 40), controlPoint1: NSPoint(x: x-29, y: 2), controlPoint2: NSPoint(x: x-5, y: 13))
        arrow.move(to: NSPoint(x: x-10, y: 33))
        arrow.line(to: NSPoint(x: x-1, y: 40))
        arrow.line(to: NSPoint(x: x+6, y: 30))
        arrow.lineCapStyle = .round
        arrow.lineJoinStyle = .round
        arrow.lineWidth = 2.3
        theme.emphasis.setStroke()
        arrow.stroke()
    }
}

final class FinderExtensionOverlay: SetupRecoveryOverlay {
    init(bounds: NSRect) {
        let example = FinderSwitchIllustration(frame: NSRect(x: 22, y: 67, width: 378, height: 88))
        super.init(bounds: bounds,
                   title: localized("Расширение не запустилось", "Extension didn’t start"),
                   message: localized(
                    "В разделе «Источники файлов» выключи\nрасширение Drop2Read и включи его ещё раз.",
                    "In File Providers, turn the Drop2Read extension\noff and then back on."),
                   actionTitle: localized("Открыть настройки", "Open Settings"),
                   example: example, verticalOffset: -18)
    }

    required init?(coder: NSCoder) { nil }
}

final class MailAddressHelpOverlay: SetupRecoveryOverlay {
    static var helpTitle: String { localized("Новый адрес не появился?", "New address missing?") }
    let accountsLink = PointingHandButton()
    var openAccounts: (() -> Void)?

    init(bounds: NSRect) {
        let next = NSTextField(wrappingLabelWithString: localized(
            "2. Если всё включено, возможно, «Почта» ещё синхронизирует данные с почтовым сервисом. Подожди немного и обнови список. Если адрес не появится, перезапусти «Почту».",
            "2. If Mail is on, it may still be syncing with your email provider. Wait a moment and refresh the list. If the address still doesn’t appear, restart Mail."))
        next.font = .systemFont(ofSize: 14)
        let textBounds = NSRect(x: 0, y: 0, width: 378, height: 500)
        let textHeight = ceil(next.cell!.cellSize(forBounds: textBounds).height) + 1
        next.frame = NSRect(x: 0, y: 0, width: textBounds.width, height: textHeight)
        let title = localized("Учётные записи интернета ↗", "Internet Accounts ↗")
        accountsLink.isBordered = false
        accountsLink.attributedTitle = settingsLink(title, font: .systemFont(ofSize: 13))
        accountsLink.setAccessibilityRole(.link)
        accountsLink.setAccessibilityLabel(title)
        accountsLink.frame = NSRect(x: 0, y: next.frame.maxY + 11, width: ceil(accountsLink.attributedTitle.size().width) + 6, height: 24)
        let steps = NSView(frame: NSRect(x: 20, y: 63, width: 380, height: accountsLink.frame.maxY + 2))
        steps.addSubview(accountsLink)
        steps.addSubview(next)
        super.init(bounds: bounds, title: Self.helpTitle,
                   message: localized("1. Проверь, есть ли нужный аккаунт в настройках Mac и включена ли для него «Почта».",
                                      "1. In System Settings, check that your account is listed and Mail is turned on for it."),
                   actionTitle: localized("Обновить список", "Refresh list"), example: steps, informational: true)
        accountsLink.target = self
        accountsLink.action = #selector(openInternetAccounts)
    }

    required init?(coder: NSCoder) { nil }

    @objc private func openInternetAccounts() {
        guard superview != nil else { return }
        openAccounts?()
    }
}

final class ProviderPanel: NSView {
    let spinner = NSProgressIndicator(frame: NSRect(x:399,y:26,width:16,height:16))
    let gmailBadge = NSTextField(labelWithString:"")
    let gmailArrow = NSImageView()
    private func setBadge(_ badge: NSTextField, title: String, recommendation: Bool = false, error: Bool = false) {
        guard let pill = badge.superview as? AdaptivePanel else { return }
        let inset: CGFloat = recommendation ? 7 : 0
        badge.stringValue = title
        badge.font = .systemFont(ofSize: recommendation ? 11 : 12, weight: .medium)
        badge.sizeToFit()
        pill.frame.size.width = badge.frame.width + 2 * inset
        let theme = KindleTheme.current
        pill.fill = recommendation ? theme.accent.withAlphaComponent(0.16)
            .inDarkMode(theme.lightAccent.withAlphaComponent(0.16)) : nil
        badge.frame.origin = NSPoint(x: inset, y: round((pill.bounds.height - badge.frame.height) / 2))
        badge.textColor = error ? .systemRed : KindleTheme.current.emphasis
    }

    static func loginErrorText(_ error: Error) -> String {
        let message: String
        switch error {
        case GmailError.missingSendPermission:
            message = localized("Нет разрешения на отправку писем.", "Permission to send email is missing.")
        case GmailError.browserTimeout:
            message = localized("Время ожидания истекло. Попробуй ещё раз.", "Sign-in timed out. Try again.")
        case GmailError.storage:
            message = localized("Проверь связку ключей и попробуй снова.", "Check Keychain and try again.")
        default:
            message = localized("Не удалось подключить Gmail. Нажми ещё раз.", "Couldn’t connect Gmail. Click to try again.")
        }
        return message
    }

    weak var permissionOverlay: GmailPermissionOverlay?
    var retryLogin: (() -> Void)?
    var returnFromMail: (() -> Void)?
    // An early return can precede Mail's account setup. Keep the original snapshot
    // across the timeout, until a new address appears or the user takes over.
    var pendingMailAddition: (() -> Void)?
    var mailResultsExpired: Bool { pendingMailAddition != nil && mailTimeout == nil }
    var mailMenuReady = false
    let mailBadge = NSTextField(labelWithString:"")
    let mailFeedback = NSTextField(labelWithString:"")
    private let mailArrow = NSImageView()
    let mailSpinner = NSProgressIndicator(frame:NSRect(x:399,y:26,width:16,height:16))

    private var mailTimeout: Task<Void, Never>?
    weak var mailHelp: MailAddressHelpOverlay?
    let mailHelpLink = PointingHandButton()
    var onMailHelp: (() -> Void)? {
        didSet {
            guard let card = mailFeedback.superview else { return }
            let show = onMailHelp != nil
            guard (oldValue == nil) != (onMailHelp == nil) else { return }
            // Grow downwards. Keep the link separate for keyboard and VoiceOver navigation.
            let extra: CGFloat = show ? 24 : -24
            var frame = card.frame
            frame.origin.y -= extra
            frame.size.height += extra
            card.frame = frame
            mailHelpLink.isHidden = !show
        }
    }

    @objc private func openMailHelp() {
        guard mailHelp?.superview == nil, let onMailHelp else { return }
        onMailHelp()
    }

    private var mailDetail = ""
    var searchBaseline: [String]?
    var liveMailMenu: AddressMenu?

    func stopMailSearch(keepingHelp: Bool = false) {
        if !keepingHelp { onMailHelp = nil }
        pendingMailAddition = nil
        let menu = liveMailMenu
        liveMailMenu = nil
        menu?.onClose = nil
        finishMailSearch()
        task?.cancel()
        task = nil
        menu?.cancelTracking()
    }

    func restoreMailCard() {
        mailStatus(mailDetail)
        guard let card = mailFeedback.superview as? ProviderCard else { return }
        if card.selectedProvider {
            let connected = localized("✓ Подключено", "✓ Connected")
            setBadge(mailBadge, title: connected)
            mailBadge.superview?.isHidden = false
            card.setAccessibilityLabel(localized("Другая почта. Подключено. ", "Other email. Connected. ") +
                                       mailDetail + localized(". Изменить адрес", ". Change address"))
        } else {
            mailFeedback.textColor = NSColor.secondaryLabelColor.inDarkMode(NSColor(white: 0.78, alpha: 1))
            card.setAccessibilityLabel(localized("Другая почта. ", "Other email. ") + mailDetail)
        }
    }

    func startMailSearch(_ menu: AddressMenu, until deadline: ContinuousClock.Instant,
                         helpAt: ContinuousClock.Instant? = nil, offerHelp: (() -> Void)? = nil,
                         timedOut: @escaping () -> Void) {
        liveMailMenu = menu
        menu.onClose = { [weak self, weak menu] in
            guard let self, self.liveMailMenu === menu else { return }
            self.liveMailMenu = nil
            self.stopMailSearch(keepingHelp: true)
        }
        mailStatus(localized("Ищем новый адрес…", "Looking for a new address…"), searching: true)
        mailTimeout = Task { [weak self, weak menu] in
            if let helpAt, let offerHelp {
                do { try await ContinuousClock().sleep(until: helpAt) }
                catch { return }
                guard !Task.isCancelled, let menu, self?.liveMailMenu === menu else { return }
                self?.onMailHelp = offerHelp
            }
            // Keep the lookup bounded even when Mail is slow to reply.
            do { try await ContinuousClock().sleep(until: deadline) }
            catch { return }
            guard !Task.isCancelled, let self, let menu, self.liveMailMenu === menu else { return }
            self.task?.cancel()
            timedOut()
        }
    }

    func finishMailSearch() {
        guard let mailTimeout else { return }
        mailTimeout.cancel()
        self.mailTimeout = nil
        restoreMailCard()
    }

    private func setMailDetail(_ detail: String) {
        mailFeedback.stringValue = detail
        mailFeedback.toolTip = detail
        let label = [localized("Другая почта", "Other email"), mailBadge.stringValue, detail]
            .filter { !$0.isEmpty }.joined(separator: ". ")
        mailFeedback.superview?.setAccessibilityLabel(label)
    }

    func mailStatus(_ detail:String, loading:Bool = false, error:Bool = false, searching:Bool = false) {
        busy(loading)
        let active = loading || searching
        let status = active ? localized("Подключаем…","Connecting…") : error ? localized("Ошибка","Error") : ""
        setBadge(mailBadge, title: status, error: error)
        mailBadge.superview?.isHidden = status.isEmpty
        setMailDetail(detail)
        mailFeedback.textColor = error ? .systemRed : .labelColor
        mailArrow.isHidden = loading
        mailSpinner.frame.origin.x = searching ? 374 : 399
        mailFeedback.frame.size.width = searching ? 310 : 336
        mailSpinner.isHidden = !active
        if active { mailSpinner.startAnimation(nil) } else { mailSpinner.stopAnimation(nil) }
        (mailFeedback.superview as? ProviderCard)?.connecting = active
    }

    func presentMailMenu(_ menu:AddressMenu, using show:(AddressMenu,NSPoint,NSView)->Void) {
        guard let card = mailFeedback.superview else { return }
        // Keep updating an open list, but let the user choose its sender.
        pendingMailAddition = nil
        menu.minimumWidth = card.frame.width
        show(menu,NSPoint(x:card.frame.minX,y:card.frame.minY-2),self)
    }

    private func configureIdleCard(_ card: ProviderCard, google: Bool, address: String) {
        let selected = card.selectedProvider
        let name = google ? "Gmail" : localized("Другая почта", "Other email")
        let detail = selected ? address : google
            ? localized("Отправка напрямую, без запуска «Почты».", "Send directly without opening Mail.")
            : localized("Для iCloud, Яндекса, Mail.ru и других сервисов.", "For iCloud, Yahoo, Outlook and other services.")
        let desc = google ? feedback : mailFeedback
        desc.stringValue = detail
        desc.font = .systemFont(ofSize: 13)
        desc.textColor = selected ? .labelColor : NSColor.secondaryLabelColor.inDarkMode(NSColor(white: 0.78, alpha: 1))
        desc.toolTip = selected ? address : nil
        if selected { desc.lineBreakMode = .byTruncatingMiddle }
        desc.frame = NSRect(x:58,y:38,width:336,height:18)
        let badge = google ? gmailBadge : mailBadge
        if !google && !selected {
            badge.superview?.isHidden = true
            card.setAccessibilityLabel(name + ". " + detail)
        } else {
            let status = selected ? localized("Подключено","Connected") : localized("Рекомендуем","Recommended")
            setBadge(badge, title: selected ? "✓ " + status : status, recommendation: !selected)
            card.setAccessibilityLabel(name + ". " + status + ". " + detail +
                (selected ? localized(". Изменить адрес", ". Change address") : ""))
        }
    }

    func restoreGmailCard(address: String) {
        guard let card = feedback.superview as? ProviderCard else { return }
        spinner.stopAnimation(nil)
        spinner.isHidden = true
        gmailArrow.isHidden = false
        card.connecting = false
        configureIdleCard(card, google: true, address: address)
    }

    func showLoginError(_ error: Error) {
        showFeedback(Self.loginErrorText(error), error: true)
    }

    func showFeedback(_ text: String, error: Bool = false) {
        (feedback.superview as? ProviderCard)?.connecting = !error
        let status = error ? localized("Ошибка", "Error") : localized("Подключаем…", "Connecting…")
        setBadge(gmailBadge, title:status, error:error)
        spinner.frame.origin.x = 374
        feedback.frame.size.width = error ? 336 : 310
        spinner.isHidden = error
        if error { spinner.stopAnimation(nil) } else { spinner.startAnimation(nil) }
        feedback.font = .systemFont(ofSize: 13, weight: error ? .medium : .regular)
        feedback.textColor = error ? .systemRed : .labelColor
        feedback.stringValue = text
        feedback.toolTip = text
        cards.first?.setAccessibilityLabel("Gmail. " + status + ". " + text)
    }
    var choose: ((Bool)->Void)?
    var goBack: (()->Void)?
    let feedback = NSTextField(labelWithString:"")
    var login: GoogleLogin?
    private weak var pendingGmailMenu: AddressMenu?

    func finishLogin() {
        login = nil
        pendingGmailMenu?.cancelTracking()
        pendingGmailMenu = nil
    }

    func cancelLogin() {
        guard let login else { return }
        task?.cancel()
        login.cancel()
        finishLogin()
    }
    var task: Task<Void,Never>?
    private var cards = [NSButton]()
    override func draw(_ dirtyRect:NSRect) {
        NSColor.canvas.setFill()
        bounds.fill()
    }
    init(height:CGFloat, setup:Bool, selectedAddress: String = "", googleSelected: Bool = false,
         recovering:Bool = false, offersGmail:Bool = true) {
        super.init(frame:NSRect(x:0,y:0,width:488,height:height))
        if !setup {
            let title = NSTextField(labelWithString:recovering ? localized("Выбери отправителя","Choose a sender")
                                                              : localized("Добавить отправителя","Add a sender"))
            let base = NSFont.systemFont(ofSize:24,weight:.medium)
            title.font = NSFont(descriptor:base.fontDescriptor.withDesign(.serif)!,size:24)
            title.textColor = HeaderBackground.brandColor
            title.frame = NSRect(x:26,y:height-56,width:436,height:32)
            addSubview(title)
        }
        let top = height - (setup ? 30 : 80)
        for google in [true,false] {
            if google && !offersGmail { continue }
            let y = top - (google || !offersGmail ? 68 : 150)
            let card = ProviderCard(frame:NSRect(x:28,y:y,width:432,height:68))
            card.title = ""
            card.isBordered = false
            card.tag = google ? 1:0
            card.target = self
            card.action = #selector(selectProvider(_:))
            card.wantsLayer = true
            card.layer?.cornerRadius = 9
            let name = google ? "Gmail" : localized("Другая почта","Other email")
            let selected = setup && !selectedAddress.isEmpty && google == googleSelected
            card.selectedProvider = selected
            let icon = NSImageView(frame:NSRect(x:google ? 18:15,y:google ? 21:18,width:google ? 26:32,height:google ? 26:32))
            icon.image = google ? Bundle.main.url(forResource:"Google",withExtension:"png").flatMap { NSImage(contentsOf:$0) } :
                NSWorkspace.shared.icon(forFile:"/System/Applications/Mail.app")
            card.addSubview(icon)
            let heading = NSTextField(labelWithString:name)
            heading.font = .systemFont(ofSize:15,weight:.semibold)
            // Keep space for the last glyph at fractional display scales.
            // Anchor the status to the measured title, excluding that extra space.
            let titleWidth = ceil(heading.intrinsicContentSize.width)
            heading.frame = NSRect(x:58,y:12,width:titleWidth + 4,height:20)
            card.addSubview(heading)
            card.addSubview(google ? feedback : mailFeedback)
            do {
                let badge = google ? gmailBadge : mailBadge
                badge.alignment = .center
                let x = heading.frame.minX + titleWidth + 12
                let pill = AdaptivePanel(frame:NSRect(x:x, y:heading.frame.midY-9, width:0, height:18))
                pill.wantsLayer = true
                pill.layer?.cornerRadius = 9
                pill.addSubview(badge)
                card.addSubview(pill)
            }
            configureIdleCard(card, google: google, address: selectedAddress)
            do {
                let spinner = google ? self.spinner : mailSpinner
                spinner.style = .spinning
                spinner.controlSize = .small
                spinner.isHidden = true
                card.addSubview(spinner)
            }
            let arrow = google ? gmailArrow : mailArrow
            arrow.frame = NSRect(x:398,y:24,width:18,height:20)
            arrow.image = NSImage(systemSymbolName:"chevron.right",accessibilityDescription:nil)
            arrow.contentTintColor = accent
            card.addSubview(arrow)
            cards.append(card)
            addSubview(card)
            if !google { mailDetail = mailFeedback.stringValue }
        }
        let back = NSButton(title:localized("‹  Назад","‹  Back"),target:self,action:#selector(previous))
        back.isBordered = false
        back.contentTintColor = accent
        back.frame = NSRect(x:28,y:KindleSettingsWindow.Layout.actionY,width:90,height:34)
        back.alignment = .left
        addSubview(back)

        if let card = mailFeedback.superview {
            let title = MailAddressHelpOverlay.helpTitle
            mailHelpLink.isBordered = false
            mailHelpLink.attributedTitle = settingsLink(title, font: .systemFont(ofSize: 13))
            mailHelpLink.setAccessibilityRole(.link)
            mailHelpLink.setAccessibilityLabel(title)
            let width = ceil(mailHelpLink.attributedTitle.size().width) + 8
            mailHelpLink.frame = NSRect(x: card.frame.minX + mailFeedback.frame.minX - 2,
                                        y: card.frame.minY - 16, width: width, height: 22)
            mailHelpLink.target = self
            mailHelpLink.action = #selector(openMailHelp)
            mailHelpLink.isHidden = true
            addSubview(mailHelpLink)
        }
    }
    required init?(coder:NSCoder) { fatalError() }
    override func hitTest(_ point:NSPoint) -> NSView? {
        let local = convert(point,from:superview)
        if !mailHelpLink.isHidden && mailHelpLink.frame.contains(local) { return mailHelpLink }
        return cards.first { $0.frame.contains(local) } ?? super.hitTest(point)
    }
    func chooseGmail(accounts: [String], current: String,
                     present: (AddressMenu, NSPoint, NSView) -> Void,
                     select: @escaping (String) -> Void, connect: @escaping () -> Void) {
        let saved = GmailAccounts.merged(accounts.filter { !$0.isEmpty }, [])
        guard !saved.isEmpty, let card = cards.first(where: { $0.tag == 1 }) else {
            connect()
            return
        }
        let menu = AddressMenu(addresses: [], currentAddress: current,
                               addTitle: localized("Добавить аккаунт Gmail", "Add Gmail account"),
                               gmailAddresses:saved,currentProvider:.gmail,selectGmail:select,
                               add: connect, select: select)
        if login != nil { pendingGmailMenu = menu }
        present(menu, NSPoint(x: card.frame.minX, y: card.frame.minY - 2), self)
    }

    func busy(_ value:Bool) { cards.forEach { $0.isEnabled = !value } }
    func stop() {
        stopMailSearch()
        returnFromMail = nil
        mailHelp?.dismiss()
        permissionOverlay?.removeFromSuperview()
        cancelLogin()
        removeFromSuperview()
    }
    @objc private func selectProvider(_ sender:NSButton) { choose?(sender.tag == 1) }
    @objc private func previous() { stop(); goBack?() }
}

extension KindleSettingsWindow {
    private func connectMail(_ panel: ProviderPanel, setup: Bool, select: @escaping (String) -> Void,
                             returningFrom baseline: [String]? = nil, checkOnce: Bool = false,
                             keepingHelp: Bool = false) {
        guard let loadAccounts, panel.superview != nil else { return }
        let screen = setup ? setupScreen : nil
        panel.stopMailSearch(keepingHelp: keepingHelp || checkOnce || panel.mailHelp?.superview != nil)
        panel.searchBaseline = baseline
        if let baseline {
            panel.restoreMailCard()
            screen?.primary.isEnabled = screen?.picker?.verifiedAddress != nil
            presentMailChoices(panel, setup: setup, select: select, accounts: baseline, searching: true, checkOnce: checkOnce)
            return
        }
        screen?.primary.isEnabled = false
        panel.mailStatus(localized("Проверяем адреса в «Почте»…", "Checking addresses in Mail…"), loading: true)
        panel.task = Task { [weak self, weak panel, weak screen] in
            do {
                let accounts = try await loadAccounts()
                guard !Task.isCancelled, let self, let panel, self.provider === panel, panel.superview != nil else { return }
                screen?.primary.isEnabled = screen?.picker?.verifiedAddress != nil
                self.presentMailChoices(panel, setup: setup, select: select,
                                        accounts: GmailAccounts.merged([], accounts.filter { !$0.isEmpty }))
            } catch {
                guard !Task.isCancelled, let panel else { return }
                self?.mailCheckFailed(error, panel: panel, screen: screen)
            }
        }
    }

    private func mailCheckFailed(_ error: Error, panel: ProviderPanel, screen: SetupScreen?) {
        guard provider === panel, panel.superview != nil else { return }
        panel.mailHelp?.dismiss()
        panel.stopMailSearch()
        panel.searchBaseline = nil
        screen?.primary.isEnabled = screen?.picker?.verifiedAddress != nil
        let denied = (error as? MailAutomation.Failure)?.code == -1743
        panel.mailStatus(denied
            ? localized("Разреши доступ в настройках «Автоматизация».","Allow access in Automation settings.")
            : localized("Нет связи с «Почтой». Нажми ещё раз.","Couldn’t reach Mail. Try again."),error:true)
    }

    private func searchForNewMailAddress(_ menu: AddressMenu, panel: ProviderPanel, baseline: [String], checkOnce: Bool,
                                         offerHelp: @escaping () -> Void,
                                         didFinish: @escaping ([String], Set<String>) -> Void) {
        guard let loadAccounts else { return }
        let previous = Set(baseline.map { $0.lowercased() })
        let interval = mailRefreshInterval
        let clock = ContinuousClock()
        let started = clock.now
        let deadline = started + (checkOnce ? mailRefreshLimit : mailSearchLimit)
        var latest = baseline
        let finish: (Set<String>) -> Void = { [weak panel, weak menu] added in
            guard let panel, let menu, panel.liveMailMenu === menu else { return }
            panel.finishMailSearch()
            didFinish(latest, added)
        }
        panel.startMailSearch(menu, until: deadline, helpAt: checkOnce ? nil : started + mailHelpDelay,
                              offerHelp: offerHelp) { finish([]) }
        panel.task = Task { [weak self, weak panel, weak menu] in
            do {
                while !Task.isCancelled {
                    let start = clock.now
                    let accounts = try await loadAccounts()
                    try Task.checkCancellation()
                    latest = GmailAccounts.merged([], accounts.filter { !$0.isEmpty })
                    let added = Set(latest.map { $0.lowercased() }).subtracting(previous)
                    if !added.isEmpty || checkOnce || clock.now >= deadline {
                        finish(added)
                        return
                    }
                    try await clock.sleep(until: min(start + interval, deadline))
                }
            } catch {
                guard !Task.isCancelled, let self, let panel, panel.liveMailMenu === menu else { return }
                self.mailCheckFailed(error, panel: panel, screen: self.setupScreen)
            }
        }
    }

    private func showMailHelp(_ panel: ProviderPanel, setup: Bool, accounts: [String], select: @escaping (String) -> Void) {
        guard provider === panel, panel.superview != nil, let content = window?.contentView else { return }
        let help = MailAddressHelpOverlay(bounds: content.bounds)
        let refresh = { [weak self, weak panel] in
            guard let self, let panel, self.provider === panel else { return }
            self.connectMail(panel, setup: setup, select: select, returningFrom: accounts)
        }
        help.onRetry = refresh
        help.onCancel = { [weak panel] in
            // The search can expire while the user is reading the instructions.
            if let panel, panel.mailResultsExpired { panel.pendingMailAddition?() }
        }
        help.openAccounts = { [weak self] in
            _ = self?.openExternalURL(SetupScreen.internetAccountsURL)
        }
        panel.mailHelp = help
        help.present(in: content)
        // The link also survives a timeout or closing the address menu.
        if panel.pendingMailAddition == nil || panel.mailResultsExpired { refresh() }
    }

    private func presentMailChoices(_ panel: ProviderPanel, setup: Bool, select: @escaping (String) -> Void,
                                    accounts: [String], searching: Bool = false, checkOnce: Bool = false) {
        let screen = setup ? setupScreen : nil
        var displayed = accounts
        let resumeAddition = { [weak self, weak panel] in
            guard let self, let panel, self.provider === panel, panel.superview != nil else { return }
            self.connectMail(panel, setup: setup, select: select, returningFrom: displayed)
        }
        let openMail = { [weak self, weak panel, weak screen] in
            guard let self, let panel, self.provider === panel, panel.superview != nil else { return }
            panel.stopMailSearch()
            let accounts = displayed
            panel.mailMenuReady = true
            panel.returnFromMail = resumeAddition
            screen?.primary.isEnabled = false
            panel.mailStatus(accounts.isEmpty
                ? localized("Выбери почтовый сервис и войди в аккаунт.", "Choose a provider and sign in to Mail.")
                : localized("В «Почте» выбери «Добавить учётную запись…».", "In Mail, choose Add Account…"), loading: true)
            if !self.openMailForSetup() {
                panel.returnFromMail = nil
                panel.mailMenuReady = false
                screen?.primary.isEnabled = screen?.picker?.verifiedAddress != nil
                panel.mailStatus(localized("Не удалось открыть «Почту». Попробуй ещё раз.", "Couldn’t open Mail. Try again."), error: true)
            }
        }
        if !searching && ((!setup && senderRecovery != .choosing) || (!panel.mailMenuReady && accounts.isEmpty)) {
            openMail()
            return
        }
        panel.mailMenuReady = true
        let menu = AddressMenu(addresses: accounts, currentAddress: savedSenderAddress,
            addTitle: localized("Добавить учётную запись в «Почте» ↗", "Add an account in Mail ↗"),
            gmailAddresses: [], currentProvider: senderProvider, add: openMail, select: { [weak panel] address in
                panel?.stopMailSearch()
                select(address)
            })
        if !searching {
            if !selectedGmail, screen?.picker?.verifiedAddress != nil {
                // Opening or dismissing the menu keeps the sender used by Continue.
                panel.restoreMailCard()
            } else {
                panel.mailStatus(accounts.isEmpty
                    ? localized("Адресов пока нет. Нажми для обновления.", "No addresses yet. Click to refresh.")
                    : localized("Выбери адрес из «Почты».", "Choose an address from Mail."))
            }
            guard window?.isVisible != true || window?.isKeyWindow == true else { return }
            panel.presentMailMenu(menu, using: presentSetupSenderMenu)
            return
        }

        // Prepare the menu as Mail changes. Only a card click may start menu tracking.
        let current = selectedGmail ? "" : savedSenderAddress
        if !checkOnce {
            panel.pendingMailAddition = { [weak self, weak panel] in
                guard let self, let panel else { return }
                self.connectMail(panel, setup: setup, select: select, returningFrom: accounts, keepingHelp: true)
            }
        }
        let offerHelp = { [weak self, weak panel] in
            guard let self, let panel else { return }
            self.showMailHelp(panel, setup: setup, accounts: accounts, select: select)
        }
        searchForNewMailAddress(menu, panel: panel, baseline: accounts, checkOnce: checkOnce,
                                offerHelp: offerHelp) { [weak self, weak panel, weak menu] result, added in
            guard let panel, let menu, self?.provider === panel, panel.superview != nil else { return }
            if panel.pendingMailAddition != nil && !added.isEmpty {
                panel.mailHelp?.dismiss()
                panel.pendingMailAddition = nil
                if added.count == 1, let address = result.first(where: { added.contains($0.lowercased()) }) {
                    panel.stopMailSearch()
                    select(address)
                    return
                }
            }
            displayed = result
            menu.finishMailSearch(accounts: result, added: added, current: current)
            if !added.isEmpty { panel.onMailHelp = nil }
        }
    }

    private func providerChoice(setup:Bool, mail:(()->Void)? = nil) {
        let recovering = senderRecovery == .choosing
        guard googleClient != nil || recovering, let content = window?.contentView else { mail?(); return }
        provider?.stop()
        let screen = setup ? content as? SetupScreen : nil
        let address = screen?.picker?.verifiedAddress ?? ""
        let panel = ProviderPanel(height:setup ? (setupScreen?.progressBar?.frame.minY ?? 330)-4 : content.bounds.height-Layout.headerHeight,
                                  setup:setup, selectedAddress:address, googleSelected:selectedGmail,
                                  recovering:recovering, offersGmail:googleClient != nil)
        screen?.primary.isEnabled = !address.isEmpty
        provider = panel
        let counter = screen?.stepLabel
        let privacy = content.subviews.first { $0.identifier == Self.privacyID }
        content.addSubview(panel, positioned: counter == nil ? .above : .below, relativeTo: counter)
        if setup && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            panel.alphaValue = 0
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.2
                panel.animator().alphaValue = 1
            }
        }
        let hidden = content.subviews.filter {
            $0 !== panel && $0 !== counter && $0 !== screen?.primary && $0 !== privacy &&
            !$0.isHidden && $0.frame.maxY <= panel.frame.height
        }
        hidden.forEach { $0.isHidden = true }
        panel.goBack = { [weak self] in
            hidden.forEach { $0.isHidden = false }
            if setup { self?.setupScreen?.back?() }
            if recovering { self?.cancelSenderRecovery() }
        }
        let selectAccount: (String, SenderProvider) -> Void = { [weak self, weak panel] selected, method in
            guard let self, let panel, self.provider === panel, panel.superview != nil else { return }
            panel.cancelLogin()
            panel.removeFromSuperview()
            hidden.forEach { $0.isHidden = false }
            if setup { self.setupSender(selected,via:method); return }
            self.selectSender(selected,via:method)
            if recovering {
                self.senderRecovery = nil
                self.reviewSelection()
            }
        }
        let connect: () -> Void = { [weak self, weak panel, weak screen] in
            guard let self, let panel, self.provider === panel, panel.superview != nil,
                  let client = self.googleClient else { return }
            screen?.primary.isEnabled = false
            // A closed browser tab never calls back. An explicit retry supersedes it.
            panel.cancelLogin()
            panel.showFeedback(localized("Заверши вход в браузере.","Finish signing in on the Google tab."))
            let authorize = self.authorizeSetupGmail
            let login = GoogleLogin()
            panel.login = login
            panel.task = Task { [weak self,weak panel,weak screen] in
                do {
                    try Task.checkCancellation()
                    let address = try await authorize(login, client)
                    guard let self, let panel, panel.window != nil, !Task.isCancelled, panel.login === login else { return }
                    panel.finishLogin()
                    self.window?.makeKeyAndOrderFront(nil)
                    selectAccount(address,.gmail)
                } catch {
                    guard let panel, panel.window != nil, !Task.isCancelled, panel.login === login else { return }
                    panel.finishLogin()
                    screen?.primary.isEnabled = !address.isEmpty
                    panel.busy(false)
                    if let window = panel.window, let content = window.contentView,
                       let overlay = GmailPermissionOverlay(error:error, bounds:content.bounds) {
                        panel.restoreGmailCard(address: address)
                        window.makeKeyAndOrderFront(nil)
                        panel.permissionOverlay = overlay
                        overlay.onRetry = panel.retryLogin
                        overlay.present(in:content)
                    } else {
                        panel.showLoginError(error)
                    }
                }
            }
        }
        panel.retryLogin = connect
        panel.choose = { [weak self,weak panel,weak screen] google in
            guard let self, let panel else { return }
            if !google {
                guard panel.returnFromMail == nil else { return }
                if panel.login != nil {
                    panel.cancelLogin()
                    panel.restoreGmailCard(address: address)
                    screen?.primary.isEnabled = !address.isEmpty
                }
                if panel.liveMailMenu == nil || panel.mailResultsExpired {
                    let previous = panel.searchBaseline
                    self.connectMail(panel, setup: setup, select: { selectAccount($0, .mail) },
                                     returningFrom: previous, checkOnce: previous != nil)
                }
                if let menu = panel.liveMailMenu {
                    panel.presentMailMenu(menu, using: self.presentSetupSenderMenu)
                }
                return
            }
            let pending = panel.login
            if pending == nil { panel.stopMailSearch() }
            // In settings the initial Add action goes straight to the browser.
            guard setup || recovering || pending != nil else { connect(); return }
            panel.chooseGmail(accounts: self.connectedGmailAccounts(), current: self.selectedGmail ? self.savedSenderAddress : "",
                              present: self.presentSetupSenderMenu, select: { [weak panel] address in
                guard let panel, panel.login === pending else { return }
                selectAccount(address, .gmail)
            }, connect: { [weak panel] in
                guard let panel, panel.login === pending else { return }
                connect()
            })
        }
    }
}
