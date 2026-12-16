import AppKit
import QuartzCore

enum KindleInterface {
    static func guideArrowColor(for theme: KindleTheme) -> NSColor {
        let light = theme.swatch.blended(withFraction: 0.56, of: .white) ?? .white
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

    static func status(_ message: String, symbol: String) -> NSPanel {
        let label = NSTextField(labelWithString: message)
        label.font = .systemFont(ofSize: 14, weight: .semibold)
        label.sizeToFit()

        let size = NSSize(width: ceil(label.frame.width) + 71, height: 62)
        let bounds = NSRect(origin: .zero, size: size)
        let panel = NSPanel(contentRect: bounds, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.ignoresMouseEvents = true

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

    static let canvas = NSColor.white.inDarkMode(NSColor(srgbRed: 0.125, green: 0.125, blue: 0.135, alpha: 1))
    static let fieldSurface = NSColor.white.inDarkMode(NSColor(white: 0.21, alpha: 1))
}

extension KindleTheme {
    var controlOutline: NSColor {
        // Keep the stroke opaque over both selected and unselected backgrounds.
        (strong.blended(withFraction: 0.45, of: .white) ?? strong).inDarkMode(.systemGray)
    }

    var lightAccent: NSColor { swatch.blended(withFraction: 0.42, of: .white) ?? .white }
    var emphasis: NSColor { strong.inDarkMode(lightAccent) }
    var panelBackground: NSColor {
        background.inDarkMode(NSColor(srgbRed: 0.18, green: 0.18, blue: 0.195, alpha: 1))
    }
    var textSelection: NSColor { selection.inDarkMode(.selectedTextBackgroundColor) }
}

var accent: NSColor {
    let theme = KindleTheme.current
    return theme.accent.inDarkMode(theme.lightAccent)
}

class DonationButton: NSButton {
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
                theme.swatch.setFill()
                frame.fill()
            }
            let title = NSAttributedString(string: label(forSegment: index) ?? "", attributes: [
                .font: titleFont(forSegment: index),
                .foregroundColor: selected ? theme.languageForeground : NSColor.labelColor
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

private final class DonationFooter: NSView {
    private var code: NSView?

    func installCode(_ view: NSView) {
        code = view
        addSubview(view)
        arrangeText()
    }

    private let title = NSTextField(wrappingLabelWithString: localized("Поддержите автора приложения", "Support the developer"))
    private let message = NSTextField(wrappingLabelWithString: "")
    let link = DonationButton(title: "Boosty ↗", target: nil, action: nil)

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
        let width = bounds.width - 76 - 12
        let compact = width < 310
        title.font = .systemFont(ofSize: 16, weight: .semibold)
        let font = NSFont.systemFont(ofSize: compact ? 13 : 14)
        message.font = font
        func place(_ label: NSTextField, width: CGFloat, top: CGFloat) {
            label.preferredMaxLayoutWidth = width - 4
            let height = ceil(label.intrinsicContentSize.height)
            label.frame = NSRect(x: 0, y: top - height, width: width, height: height)
        }
        let gap: CGFloat = compact ? 5 : 12
        let titleTop = bounds.height - (compact ? 25.5 : 26.5)
        place(title, width: width, top: titleTop)
        // Keep the link and its arrow in a single keyboard-accessible control.
        let caption = NSMutableAttributedString(string: "Boosty ↗", attributes: [
            .font: font, .foregroundColor: accent
        ])
        caption.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue,
                             range: NSRange(location: 0, length: "Boosty".utf16.count))
        link.attributedTitle = caption
        let text = localized("Если отправлять книги стало проще,\nбуду рада твоей поддержке на",
                             "If sending books is easier now,\nI’d love your support on")
        func lineWidth(_ line: String) -> CGFloat {
            (line as NSString).size(withAttributes: [.font: font]).width
        }
        let last = String(text.split(separator: "\n").last ?? "")
        let fits = lineWidth(last + " ") + caption.size().width + 6 <= width
        message.stringValue = fits ? text : localized(
            "Если отправлять книги\nстало проще, буду рада\nтвоей поддержке на",
            "If sending books is\neasier now, I’d love your\nsupport on")
        // The extra line also makes the square QR larger on narrow windows.
        let textWidth = fits ? width : width - 17
        if !fits { place(title, width: textWidth, top: titleTop) }
        place(message, width: textWidth, top: title.frame.minY - gap)
        let tail = String(message.stringValue.split(separator: "\n").last ?? "")
        let linkWidth = ceil(caption.size().width) + 4
        link.frame = NSRect(x: lineWidth(tail + " "), y: message.frame.minY - 2,
                            width: linkWidth, height: ceil(caption.size().height) + 4)

        // Account for the title's visible cap height and the link underline.
        let capInset: CGFloat = AppLanguage.current == .russian ? 3.5 : 3
        let top = title.frame.maxY - capInset
        let bottom = link.frame.minY + 2.5
        let side = top - bottom
        code?.frame = NSRect(x: bounds.width - side, y: bottom, width: side, height: side)
    }
}

final class HeaderBackground: NSView {
    var textEnd: CGFloat = 0

    // Top-left coordinates in the 488 × 121 header.
    static let sparks: [(x: CGFloat, y: CGFloat, diameter: CGFloat, alpha: CGFloat)] = [
        (347, 72, 17, 0.22), (387, 85, 43, 0.304), (433, 70, 26, 0.25),
        (452, 40, 11, 0.38), (369, 47, 9, 0.26)
    ]

    override func draw(_ dirtyRect: NSRect) {
        let theme = KindleTheme.current
        theme.panelBackground.setFill()
        bounds.fill()
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let scale = min(1, (bounds.width - textEnd - 8) / 160, bounds.height / 121)
        guard scale > 0 else { return }
        let ink = theme.accent.inDarkMode(NSColor(srgbRed: 0.84, green: 0.84, blue: 0.84, alpha: 1))
        context.saveGState()
        // Keep the 2 pt optical offset independent of the responsive scale.
        context.translateBy(x: -2, y: 0)
        for (x, y, diameter, alpha) in Self.sparks {
            let center = CGPoint(x: bounds.maxX - (488 - x) * scale, y: bounds.midY + (60.5 - y) * scale)
            context.setFillColor(ink.withAlphaComponent(alpha).cgColor)
            KindleGlyph.drawSpark(in: context, center: center, diameter: diameter * scale)
        }
        context.restoreGState()
    }

    // Keep blank space available for click-to-save and window dragging.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private final class SettingsWindow: NSWindow {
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
    private static var closeMailHelp: String { localized("Включено. Почта закроется после отправки книги, даже если была открыта заранее.\n\nВыключено. Почта останется открытой после отправки.", "On — Mail quits after sending, even if it was already open.\n\nOff — Mail stays open after sending.") }
    private static var recipientHelp: String { localized("На читалке открой «Настройки» (Settings) → «Ваш аккаунт» (Your Account) → «Send to Kindle Email». Введи указанный там адрес, который заканчивается на @kindle.com.", "On your Kindle, open Settings → Your Account → Send to Kindle Email. Enter the address ending in @kindle.com.") }
    private static var senderHelp: String { localized("Выбери адрес из «Почты» на Mac. Если его нет в списке, нажми «\(AddressMenu.addSenderTitle)». Лучше использовать адрес, на который зарегистрирован твой аккаунт Amazon.", "Choose an address from Mail on this Mac. If it’s missing, select “Add Mail Account…”. We recommend the address you use for your Amazon account.") }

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

    private static func guideText(extensionHeight: CGFloat) -> (text: NSAttributedString, headings: [GuideHeading], hints: [(range: NSRange, indent: CGFloat)], examples: [Int]) {
        var headings: [GuideHeading] = []
        var hints: [(range: NSRange, indent: CGFloat)] = []
        var examples: [Int] = []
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
            let exampleHeight = step == 3 ? extensionHeight : (step == 1 || step == 2 ? GuideFieldSnapshot.height : 0)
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
        paragraph(localized(
            "Приложение позволяет отправлять книги на Kindle в пару кликов прямо из Finder. По команде «\(command)» в контекстном меню приложение самостоятельно прикрепляет выбранные файлы к письму и отправляет их через «Почту» на твоё устройство.",
            "You can send books to your Kindle directly from Finder in just a couple of clicks. When you choose “\(command)” from the shortcut menu, the app automatically attaches the selected files to an email and sends them to your device through Mail."),
            emphasis: [command])

        heading(localized("Настройка", "Setup"), section: true)
        heading(localized("Адрес Kindle и почта отправителя", "Kindle address and sender email"))
        paragraph(localized(
            "Чтобы получать книги на Kindle, введи его адрес в соответствующее поле. В это же поле можно добавить адреса других Kindle и при необходимости переключаться между ними.",
            "To receive books on your Kindle, enter its email address in the Kindle address field. You can add addresses for other Kindles in the same field and switch between them as needed."),
            step: 1, emphasis: [localized("адреса других Kindle", "addresses for other Kindles")])

        paragraph(localized(
            "Чтобы найти адрес Kindle, открой «Настройки» → «Ваш аккаунт» → Send to Kindle Email. Там указан адрес, который заканчивается на @kindle.com.",
            "To find your Kindle address, go to Settings → Your Account → Send to Kindle Email. The address shown there ends in @kindle.com."),
            hintIndent: stepIndent, emphasis: ["Send to Kindle Email"])

        paragraph(localized(
            "В поле «Адрес отправителя» выбери почту, с которой будут отправляться книги. При нажатии на стрелку адреса из «Почты» подтянутся автоматически. Если нужного адреса ещё нет в «Почте», нажми «\(AddressMenu.addSenderTitle)».",
            "In the Sender address field, choose the email address you’ll send books from. When you click the arrow, your addresses from Mail appear automatically. If the address you want isn’t in Mail yet, click “\(AddressMenu.addSenderTitle)”."),
            step: 2, emphasis: [localized("Адрес отправителя", "Sender address"), AddressMenu.addSenderTitle])
        paragraph(localized(
            "Если адрес отправителя отличается от адреса регистрации в Amazon, открой на сайте Amazon Manage Your Content and Devices → Preferences → Personal Document Settings. В списке разрешённых адресов нажми Add a new e-mail address, введи адрес отправителя и нажми Add Address.",
            "If the sender’s email address differs from your Amazon account email, go to Manage Your Content and Devices → Preferences → Personal Document Settings on Amazon. In the approved email list, click Add a new e-mail address, enter the sender’s address, then click Add Address."),
            hintIndent: stepIndent, emphasis: ["Add a new e-mail address", "Add Address"])

        heading(localized("Настройка Finder", "Finder setup"))
        paragraph(localized(
            "Чтобы команда «\(command)» появилась в контекстном меню Finder, открой «Системные настройки» → «Основные» → «Объекты входа и расширения». Нажми ⓘ рядом с «Источники файлов» и включи «Drop2Read».",
            "To add “\(command)” to the Finder shortcut menu, go to System Settings → General → Login Items & Extensions. Click ⓘ next to File Providers and enable Drop2Read."),
            step: 3, emphasis: [command])

        heading(localized("Отправка", "Sending"), section: true)
        heading(localized("Отправка книг на Kindle", "Sending books to Kindle"))
        paragraph(localized(
            "Выдели одну или несколько книг в Finder. Нажми на выделение правой кнопкой мыши и выбери «\(command)».",
            "Select one or more books in Finder. Right-click your selection and choose “\(command)”."), emphasis: [command])
        paragraph(localized(
            "При выборе отправителя или первой отправке разреши приложению управлять «Почтой» и предоставь доступ к папке с книгами.",
            "When you choose a sender or send books for the first time, allow the app to control Mail and grant it access to the folder containing your books."),
            hintIndent: 0, emphasis: [localized("управлять «Почтой»", "control Mail"), localized("доступ к папке", "access to the folder")])

        heading(localized("Ограничения", "Limits"))
        let formats = KindleSelection.supportedFormats.joined(separator: ", ")
        paragraph(localized("Выбирай файлы поддерживаемых форматов (\(formats)), иначе отправка будет недоступна.",
                            "Select only files in supported formats (\(formats)), or the Drop2Read command will be unavailable."))
        let files = localized("\(count) файлов", "\(count) files")
        let total = localized("\(size) МБ", "\(size) MB")
        paragraph(localized(
            "Обрати внимание: в одном письме можно отправить до \(files) общим размером до \(total). Если книги не поместятся в одно письмо, приложение распределит их по нескольким письмам. Finder покажет число писем рядом с командой. Файл больше \(total) отправить нельзя.",
            "You can send up to \(files) per email with a combined size of up to \(total). If the books don’t fit in one email, the app splits them across several emails. Finder shows the number of emails next to the command. Individual files over \(total) can’t be sent."), emphasis: [files, total])

        text.deleteCharacters(in: NSRange(location: text.length - 1, length: 1))
        return (text, headings, hints, examples)
    }

    private static let donationURL = URL(string: "https://boosty.to/its_too_much/donate?qr=true")!
    private static let inputBorder = NSColor(srgbRed: 0.82, green: 0.82, blue: 0.84, alpha: 1).inDarkMode(NSColor(white: 0.38, alpha: 1))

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
    private let sender = NSTextField()
    private let senderOutline = NSBox()
    private weak var senderPicker: NSButton?
    private var accountsBeforeSettings: Set<String>?
    private var refreshedSenderAccounts: [String]?
    private let senderLoading = NSTextField(labelWithString: localized("Загружаем адреса…", "Loading addresses…"))
    private let senderProgress = NSProgressIndicator()
    private let recipientFeedback = NSTextField(labelWithString: "")
    private let senderFeedback = NSTextField(labelWithString: "")
    private static let contentGap: CGFloat = 28
    private let closeMailRow = NSView()
    private var senderControls: [NSView] = []
    private weak var appearanceRows: AppearanceRows?
    private let closeMail = NSButton()
    private let help = NSPopover()
    private var readers: KindleReaders
    private var savedSenderAddress: String
    private var accountTask: Task<Void, Never>?
    var onClose: (() -> Void)?
    var onLanguageChange: ((AppLanguage) -> Void)?
    var onThemeChange: ((KindleTheme) -> Void)?
    var onSaveReaders: ((KindleReaders) throws -> Void)?
    var onSaveSender: ((String) -> Void)?
    var onSaveCloseMail: ((Bool) -> Void)?
    var loadAccounts: (() async throws -> [String])?
    var openExternalURL: (URL) -> Bool = { NSWorkspace.shared.open($0) }

    init(readers: KindleReaders, senderAddress: String, closesMail: Bool,
         replacing previous: KindleSettingsWindow? = nil,
         donationImage: NSImage? = Bundle.main.url(forResource: "DonationQR", withExtension: "png")
             .flatMap { NSImage(contentsOf: $0) }) {
        self.readers = readers
        self.savedSenderAddress = senderAddress
        // Reserve only the visible rows above the donation divider.
        let donationFooterHeight: CGFloat = 9 + Self.contentGap + 40 + AppearanceRows.spacing
        // Preserve the localized title-to-link spacing. English sits 2 pt lower
        // inside its text block, so reserve 2 pt less above it.
        let inset: CGFloat = AppLanguage.current == .english ? 2 : 0
        let headerHeight: CGFloat = 121 - inset
        // The visible top of the Kindle label sits 4 pt below the form's top edge.
        let formGap = Self.contentGap - 4
        let formFrame = NSRect(x: 28, y: 118, width: AddressMenu.fieldWidth, height: 161)
        let headerY = formFrame.maxY + formGap
        let bounds = NSRect(x: 0, y: 0, width: 488, height: headerY + headerHeight + donationFooterHeight)
        // Keep the key window in its current Space and stacking order across appearance changes.
        let existing = previous?.window as? SettingsWindow
        if let previous {
            previous.accountTask?.cancel()
            previous.help.close()
            _ = existing?.makeFirstResponder(nil)
            existing?.delegate = nil
            previous.window = nil
        }
        let window = existing ?? SettingsWindow(contentRect: bounds, styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        super.init(window: window)

        window.title = "Drop2Read"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.backgroundColor = .canvas
        window.isReleasedWhenClosed = false
        window.delegate = self
        if existing == nil {
            window.center()
        } else if window.contentView?.bounds.size != bounds.size {
            window.setContentSize(bounds.size)
        }

        let content = NSView(frame: bounds)
        window.contentView = content
        let header = HeaderBackground(frame: NSRect(x: 0, y: headerY, width: bounds.width, height: headerHeight))
        header.identifier = NSUserInterfaceItemIdentifier("HeaderBackground")
        header.autoresizingMask = [.width]
        content.addSubview(header)

        // Compensate for the text's visual inset so it lines up with the link and address fields.
        let headerTextX: CGFloat = 25
        let guideY = headerY + 18 + inset
        _ = addLabel(window.title, at: NSRect(x: headerTextX, y: headerY + 40 - inset, width: 435, height: 37),
                 font: .systemFont(ofSize: 29, weight: .bold), in: content)
        let guide = addButton(localized("Как пользоваться приложением?", "How do I use the app?"), #selector(showGuide(_:)),
                              frame: NSRect(x: 28, y: guideY, width: 232, height: 22), in: content)
        guide.isBordered = false
        guide.alignment = .left
        guide.attributedTitle = NSAttributedString(string: guide.title, attributes: [
            .font: NSFont.systemFont(ofSize: 12), .foregroundColor: accent, .underlineStyle: NSUnderlineStyle.single.rawValue
        ])

        let headerViews = content.subviews
        header.textEnd = headerViews.compactMap { view -> CGFloat? in
            guard let control = view as? NSControl else { return nil }
            return control.frame.minX + control.intrinsicContentSize.width
        }.max() ?? 0
        let fields = NSView(frame: formFrame)
        fields.autoresizingMask = .width
        fields.identifier = NSUserInterfaceItemIdentifier("AddressForm")
        content.addSubview(fields)
        let recipientLabel = addField(recipient, outline: recipientOutline, label: localized("Адрес Kindle", "Kindle address"),
                                      placeholder: "name@kindle.com", value: readers.defaultReader?.address ?? "", y: 108, in: fields)
        let recipientInfo = addHelpButton(after: recipientLabel, label: localized("Где найти адрес Kindle", "Where to find your Kindle address"), explanation: Self.recipientHelp, in: fields)
        let chooseReader = addAddressPicker(for: recipient, label: localized("Выбрать адрес Kindle", "Choose a Kindle address"), action: #selector(chooseKindleAddress), in: fields)
        let senderLabel = addField(sender, outline: senderOutline, label: localized("Адрес отправителя", "Sender address"),
                                   placeholder: localized("Выбери адрес из Почты", "Choose an address from Mail"), value: senderAddress, y: 40, in: fields)
        let senderInfo = addHelpButton(after: senderLabel, label: localized("Как настроить адрес отправителя", "How to set up your sender address"), explanation: Self.senderHelp, in: fields)
        let chooseSender = addAddressPicker(for: sender, label: localized("Выбрать адрес из Почты", "Choose an address from Mail"), action: #selector(chooseAccount(_:)), in: fields)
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
        closeMailRow.frame = NSRect(x: fields.frame.minX, y: 0, width: fields.frame.width, height: 29)
        closeMailRow.autoresizingMask = .width
        closeMailRow.identifier = NSUserInterfaceItemIdentifier("CloseMailRow")
        content.addSubview(closeMailRow)
        closeMail.frame = NSRect(x: 0, y: 0, width: 43, height: 29)
        closeMail.setButtonType(.pushOnPushOff)
        closeMail.isBordered = false
        closeMail.imagePosition = .imageOnly
        closeMail.image = Self.switchImage(isOn: false)
        closeMail.alternateImage = Self.switchImage(isOn: true)
        if let cell = closeMail.cell as? NSButtonCell {
            cell.showsStateBy = .contentsCellMask
        }
        closeMail.setAccessibilityRole(.checkBox)
        closeMail.setAccessibilityLabel(Self.closeMailTitle)
        closeMail.target = self
        closeMail.action = #selector(closeMailChanged)
        closeMail.state = closesMail ? .on : .off
        closeMailRow.addSubview(closeMail)
        let closeMailLabel = NSTextField(labelWithString: Self.closeMailTitle)
        closeMailLabel.font = .systemFont(ofSize: 14)
        closeMailLabel.sizeToFit()
        closeMailLabel.frame.origin = NSPoint(x: 52, y: 6)
        closeMailRow.addSubview(closeMailLabel)

        let info = addHelpButton(after: closeMailLabel, label: localized("Как работает автозакрытие Почты", "How quitting Mail works"),
                                 explanation: Self.closeMailHelp, in: closeMailRow)

        for view in content.subviews {
            view.frame.origin.y += donationFooterHeight
        }
        positionCloseMailRow()
        let appearanceButtons = addAppearanceRows(to: content)
        let donationLinks = addDonationFooter(to: content, image: donationImage)

        recipient.nextKeyView = recipientInfo
        recipientInfo.nextKeyView = chooseReader
        chooseReader.nextKeyView = senderInfo
        senderInfo.nextKeyView = chooseSender
        chooseSender.nextKeyView = closeMail
        closeMail.nextKeyView = info
        let controls = appearanceButtons + donationLinks
        info.nextKeyView = controls.first ?? guide
        for (current, next) in zip(controls, Array(controls.dropFirst()) + [guide]) {
            current.nextKeyView = next
        }
        guide.nextKeyView = recipient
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
        if previous.hasKindleAddressDraft {
            recipient.stringValue = previous.recipient.currentEditor()?.string ?? previous.recipient.stringValue
            showKindleAddressDraft()
        }
        if let error = previous.addressError { showAddressError(error) }
    }

    func show() {
        guard let window else { return }
        let emptyField = KindleReader.trimAddress(recipient.stringValue).isEmpty ? recipient : nil
        window.initialFirstResponder = emptyField
        bringToFront()
        // AppKit may select the first control when initialFirstResponder is nil.
        window.makeFirstResponder(emptyField)
    }

    func bringToFront() {
        guard let window else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        // The activation request can be deferred while the agent is starting up.
        window.orderFrontRegardless()
    }

    func windowWillClose(_ notification: Notification) {
        window?.makeFirstResponder(nil)
        accountTask?.cancel()
        help.close()
        onClose?()
    }

    func windowDidBecomeKey(_ notification: Notification) {
        updateFieldOutlines()
        refreshAccountsAfterSettings()
    }

    func windowDidResignKey(_ notification: Notification) {
        updateFieldOutlines()
    }

    private func updateFieldOutlines() {
        positionCloseMailRow()
        for (field, outline) in [(recipient, recipientOutline), (sender, senderOutline)] {
            let focused = window?.isKeyWindow == true && field.currentEditor() != nil
            let feedback = field === recipient ? recipientFeedback : senderFeedback
            let hasError = !feedback.stringValue.isEmpty && feedback.textColor == .systemRed
            outline.borderColor = hasError ? .systemRed : focused ? accent : Self.inputBorder
            outline.borderWidth = focused || hasError ? 1.5 : 1
        }
    }

    private func addAppearanceRows(to content: NSView) -> [NSControl] {
        let row = AppearanceRows(frame: NSRect(x: 28, y: 145, width: content.bounds.width - 56, height: AppearanceRows.spacing + 30))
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

    private func addDonationFooter(to content: NSView, image: NSImage?) -> [NSButton] {
        let footer = DonationFooter(frame: NSRect(x: 28, y: 0, width: content.bounds.width - 56, height: 121))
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
        sheet.backgroundColor = NSColor.white.inDarkMode(NSColor(srgbRed: 0.18, green: 0.18, blue: 0.195, alpha: 1))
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
        let guide = Self.guideText(extensionHeight: extensionSnapshot.frame.height)
        guard let instructions = makeTextView(guide.text, width: columnWidth),
              let layout = instructions.layoutManager, let container = instructions.textContainer else { return }
        let document = GuideDocument()
        let rowHeight: CGFloat = 22
        var y: CGFloat = 0
        var items: [GuideLinkButton] = []
        for heading in guide.headings {
            if heading.section && heading.index != 0 {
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
        controller.view = NSView(frame: NSRect(x: 0, y: 0, width: width + 32, height: explanation.frame.height + 32))
        explanation.setFrameOrigin(NSPoint(x: 16, y: 16))
        controller.view.addSubview(explanation)
        return controller
    }

    private static func switchImage(isOn: Bool) -> NSImage {
        NSImage(size: NSSize(width: 38, height: 22), flipped: false) { bounds in
            let track = isOn ? KindleTheme.current.swatch : NSColor(srgbRed: 0.84, green: 0.84, blue: 0.86, alpha: 1)
            track.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 11, yRadius: 11).fill()
            let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 10.5, yRadius: 10.5)
            KindleTheme.current.controlOutline.setStroke()
            outline.lineWidth = 1
            outline.stroke()
            NSColor.white.setFill()
            NSBezierPath(ovalIn: NSRect(x: isOn ? 18 : 2, y: 2, width: 18, height: 18)).fill()
            return true
        }
    }

    @objc private func closeMailChanged() {
        onSaveCloseMail?(closeMail.state == .on)
    }

    private func saveKindleDraft(at location: NSPoint) {
        guard hasKindleAddressDraft, let content = window?.contentView,
              let clicked = content.hitTest(content.superview?.convert(location, from: nil) ?? location),
              clicked === content || clicked === recipient.superview else { return }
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
        }
    }

    private func saveReaders(_ updated: KindleReaders) -> Bool {
        do {
            try onSaveReaders?(updated)
            readers = updated
            return true
        } catch {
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
        hasKindleAddressDraft = true
        recipientFeedback.textColor = .secondaryLabelColor
        let input = recipient.currentEditor()?.string ?? recipient.stringValue
        let isValid = KindleReader.accepts(KindleReader.trimAddress(input))
        recipientFeedback.stringValue = isValid ? localized("Нажми на свободное место, чтобы сохранить.", "Click a blank area of the window to save.") : ""
        updateFieldOutlines()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        guard control === recipient else { return false }
        if command == #selector(NSResponder.insertNewline(_:)) { return true }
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
        if saveReaders(updated) { setKindleAddress(updated.defaultReader?.address ?? "") }
    }

    private func setKindleAddress(_ address: String) {
        recipient.stringValue = address
        addressError = nil
        recipientFeedback.stringValue = ""
        hasKindleAddressDraft = false
        updateFieldOutlines()
    }

    private func confirmKindleRemoval(_ address: String) {
        guard let window else { return }
        let alert = Self.kindleRemovalAlert(for: address)
        alert.icon = KindleTheme.current.icon
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertSecondButtonReturn else { return }
            self?.removeKindleAddress(address)
        }
    }

    static func kindleRemovalAlert(for address: String) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = localized("Удалить адрес Kindle?", "Remove Kindle address?")
        alert.informativeText = localized("\(address) будет удалён из списка читалок.",
                                          "\(address) will be removed from your list of Kindles.")
        alert.addButton(withTitle: localized("Отмена", "Cancel"))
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
        if current.caseInsensitiveCompare(address) == .orderedSame {
            setKindleAddress(readers.defaultReader?.address ?? "")
        }
    }

    @objc private func chooseAccount(_ button: NSButton) {
        window?.makeFirstResponder(nil)
        if let menu = takeRefreshedSenderMenu() {
            showAddressMenu(menu, below: senderOutline)
            return
        }
        fetchAccounts(from: button) { [weak self] result in
            guard let self else { return }
            let accounts = (try? result.get()) ?? []
            if case .success = result {
                self.refreshSenderConnection(from: accounts)
            }
            self.showAddressMenu(self.senderAddressMenu(accounts: accounts), below: self.senderOutline)
        }
    }

    func senderAddressMenu(accounts: [String]) -> AddressMenu {
        AddressMenu(addresses: accounts, currentAddress: sender.stringValue,
                    addTitle: AddressMenu.addSenderTitle, add: { [weak self] in
            self?.openMailAccountSettings(from: accounts)
        }, select: { [weak self] address in
            self?.selectSenderFromMail(address)
        })
    }

    func takeRefreshedSenderMenu() -> AddressMenu? {
        guard let accounts = refreshedSenderAccounts else { return nil }
        refreshedSenderAccounts = nil
        refreshSenderConnection(from: accounts)
        return senderAddressMenu(accounts: accounts)
    }

    private func refreshAccountsAfterSettings() {
        guard let previous = accountsBeforeSettings, let senderPicker, accountTask == nil else { return }
        accountsBeforeSettings = nil
        fetchAccounts(from: senderPicker) { [weak self] result in
            guard let self, case .success(let accounts) = result else { return }
            self.refreshSenderConnection(from: accounts)
            let current = Set(accounts.map { $0.lowercased() })
            if !current.subtracting(previous).isEmpty {
                self.refreshedSenderAccounts = accounts
            }
        }
    }

    private func openMailAccountSettings(from accounts: [String]) {
        window?.initialFirstResponder = nil
        window?.makeFirstResponder(nil)
        let url = URL(string: "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension?ADD_ACCOUNT")!
        refreshedSenderAccounts = nil
        accountsBeforeSettings = Set(accounts.map { $0.lowercased() })
        if !openExternalURL(url) {
            accountsBeforeSettings = nil
            showSenderFeedback(localized("Открой «Почта → Добавить учётную запись».", "Open Mail → Add Account."))
        }
    }

    func selectSenderFromMail(_ address: String) {
        sender.stringValue = address
        if address != savedSenderAddress {
            onSaveSender?(address)
            savedSenderAddress = address
        }
        showSenderFeedback("", neutral: true)
    }

    func showMissingSender(from accounts: [String]) {
        refreshSenderConnection(from: accounts)
    }

    func refreshSenderConnection(from accounts: [String]) {
        let address = savedSenderAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        if address.isEmpty || accounts.contains(where: { $0.caseInsensitiveCompare(address) == .orderedSame }) {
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

    private func fetchAccounts(from button: NSButton, completion: @escaping (Result<[String], Error>) -> Void) {
        guard let loadAccounts, accountTask == nil else { return }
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
                if (error as? MailAutomation.Failure)?.code == -1743 {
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
        let bottom = senderOutline.convert(senderOutline.bounds, to: content).minY
        let gap: CGFloat = senderFeedback.stringValue.isEmpty ? 16 : 21
        closeMailRow.frame.origin.y = bottom - gap - closeMailRow.frame.height
        if let rows = appearanceRows {
            rows.frame.origin.y = min(145, closeMailRow.frame.minY - rows.frame.height - 15)
        }
    }

    private func setSenderLoading(_ loading: Bool, picker: NSButton) {
        sender.isHidden = loading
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

    private func addButton(_ title: String, _ action: Selector, frame: NSRect, in view: NSView) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .rounded
        button.frame = frame
        view.addSubview(button)
        return button
    }

    private func addAddressPicker(for field: NSTextField, label: String, action: Selector, in view: NSView) -> NSButton {
        field.frame.size.width -= 34
        let button = NSButton(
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

    private func addField(_ field: NSTextField, outline border: NSBox, label: String, placeholder: String,
                          value: String, y: CGFloat, in view: NSView) -> NSTextField {
        let title = fieldLabel(label)
        title.frame.origin = NSPoint(x: 0, y: y + 35)
        view.addSubview(title)

        border.frame = NSRect(x: 0, y: y, width: view.bounds.width, height: 27)
        border.autoresizingMask = .width
        border.boxType = .custom
        border.cornerRadius = 6
        border.contentViewMargins = .zero
        border.borderWidth = 1
        border.borderColor = Self.inputBorder
        border.fillColor = .fieldSurface
        view.addSubview(border)

        // A shared line box keeps the baseline stable when AppKit attaches the field editor.
        field.frame = border.frame.insetBy(dx: 8, dy: 4)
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
    app.mainMenu = main
}

enum SettingsFailure {
    static var title: String { localized("Что-то пошло не так", "Something went wrong") }
    static var details: String { localized("Попробуй ещё раз.", "Try again.") }
    static var inlineMessage: String { "\(title). \(details)" }
}
