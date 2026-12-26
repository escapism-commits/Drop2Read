import AppKit
import QuartzCore

enum SetupPage: Int, CaseIterable {
    // Keep existing raw values stable for saved onboarding progress.
    case kindle, sender, amazon, finder, ready
    static let standardSteps: [SetupPage] = [.kindle, .sender, .amazon, .finder]

    var title: String {
        switch self {
        case .kindle: return localized("Введи адрес своего Kindle", "Enter your Kindle address")
        case .sender: return localized("Выбери отправителя", "Choose a sender")
        case .amazon: return localized("Проверь адрес в Amazon", "Check your address on Amazon")
        case .finder: return localized("Включи расширение Finder", "Enable the Finder extension")
        case .ready: return localized("Настройка завершена", "Setup complete")
        }
    }

    // Asterisks mark controls the user needs to activate.
    var instructions: [String] {
        switch self {
        case .kindle:
            return [
                localized("На Kindle открой *Все настройки* → *Ваша учётная запись*.", "On your Kindle, open *All Settings* → *Your Account*."),
                localized("В разделе «Адрес электронной почты Kindle» найди\nадрес с окончанием @kindle.com и введи его ниже.", "Under Send to Kindle Email, find the address ending in @kindle.com and enter it below.")
            ]
        case .sender:
            return [
                localized("Нажми на поле ниже и разреши Drop2Read управлять «Почтой». Приложение автоматически загрузит из неё адреса отправителей.",
                          "Click the field below and allow Drop2Read to control Mail. Addresses will load automatically."),
                localized("Выбери, с какой почты отправлять книги на Kindle.\nЕсли нужной нет в списке, нажми\n*\(AddressMenu.addSenderTitle)*.", "Choose an address to send books to your Kindle.\nIf the address you need isn’t listed, choose\n*\(AddressMenu.addSenderTitle)*.")
            ]
        case .amazon:
            return [
                localized("В Amazon открой *Personal Document Settings*", "On Amazon, open *Personal Document Settings*"),
                localized("Проверь, есть ли этот электронный адрес в списке\nApproved Personal Document Email List.\n%@",
                          "Check whether this email address is on the\nApproved Personal Document Email List.\n%@"),
                localized("Если нет, нажми *Add a new e-mail address*, вставь адрес и нажми *Add Address*.", "If not, click *Add a new e-mail address*,\npaste the address and click *Add Address*.")
            ]
        case .finder:
            return [
                localized("Открой раздел *«Объекты входа и расширения»*\nв Системных настройках.",
                          "Open *Login Items & Extensions*\nin System Settings."),
                localized("Включи *Drop2Read* и вернись сюда.", "Turn on *Drop2Read* and return here.")
            ]
        case .ready: return []
        }
    }
}

struct SetupProgress {
    let store: UserDefaults
    static let key = "Drop2ReadSetupPage"
    static let pairsKey = "ManuallyConfirmedKindlePairs"
    var finished: Bool { store.integer(forKey: Self.key) == SetupPage.ready.rawValue }
    private static let promptKey = "Drop2ReadPendingUpdatePrompt"

    func save(_ page: SetupPage) {
        // Persist before the five-second wait, including when the app quits via Cmd-Q.
        if page == .ready && !finished && store.object(forKey: "SUEnableAutomaticChecks") == nil {
            store.set(true, forKey: Self.promptKey)
        }
        store.set(page.rawValue, forKey: Self.key)
    }

    var hasPendingUpdatePrompt: Bool {
        finished && store.bool(forKey: Self.promptKey) && store.object(forKey: "SUEnableAutomaticChecks") == nil
    }

    func didStartUpdatePrompt() {
        store.removeObject(forKey: Self.promptKey)
    }

    func approved(_ pair: [String]) -> Bool {
        (store.array(forKey: Self.pairsKey) as? [[String]] ?? []).contains(pair)
    }

    func approve(_ pair: [String]) {
        guard !approved(pair) else { return }
        var pairs = store.array(forKey: Self.pairsKey) as? [[String]] ?? []
        pairs.append(pair)
        store.set(pairs, forKey: Self.pairsKey)
    }

    func start(reader: KindleReader?, sender: String) -> SetupPage? {
        let saved = SetupPage(rawValue: store.integer(forKey: Self.key)) ?? .kindle
        if finished { return nil }
        guard saved != .kindle, let reader else { return .kindle }
        if saved == .sender || sender.isEmpty { return .sender }
        if !approved(SetupChecks.pair(sender: sender, recipient: reader.address)) { return .amazon }
        return .finder
    }
}

private final class CompletionArt: NSView {
    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.scaleBy(x: bounds.width / 212, y: bounds.height / 76)
        let ink = KindleTheme.current.emphasis
        let paper = KindleTheme.current.swatch.inDarkMode(NSColor(white: 0.7, alpha: 1))
        let trail = NSBezierPath()
        trail.move(to: NSPoint(x: 8, y: 29))
        trail.curve(to: NSPoint(x: 68, y: 28), controlPoint1: NSPoint(x: 28, y: 0), controlPoint2: NSPoint(x: 75, y: 6))
        trail.curve(to: NSPoint(x: 55, y: 18), controlPoint1: NSPoint(x: 61, y: 44), controlPoint2: NSPoint(x: 42, y: 31))
        trail.curve(to: NSPoint(x: 106, y: 20), controlPoint1: NSPoint(x: 65, y: 3), controlPoint2: NSPoint(x: 89, y: 7))
        trail.lineWidth = 1.5
        trail.lineCapStyle = .round
        trail.setLineDash([3, 5], count: 2, phase: 0)
        ink.withAlphaComponent(0.42).setStroke()
        trail.stroke()
        func fold(_ color: NSColor, _ a: CGPoint, _ b: CGPoint, _ d: CGPoint) {
            context.setFillColor(color.cgColor)
            context.move(to: a)
            context.addLine(to: b)
            context.addLine(to: d)
            context.closePath()
            context.fillPath()
        }
        let tip = CGPoint(x: 158, y: 64)
        let wing = CGPoint(x: 109, y: 31)
        let crease = CGPoint(x: 116, y: 27)
        let tail = CGPoint(x: 110, y: 12)
        fold(paper, tip, CGPoint(x: 88, y: 40), wing)
        fold(ink.withAlphaComponent(0.52), tip, wing, tail)
        fold(ink.withAlphaComponent(0.72), tail, crease, CGPoint(x: 127, y: 21))
        fold(KindleTheme.current.accent.inDarkMode(.graphiteAction), tip, crease, CGPoint(x: 139, y: 9))
        context.setFillColor(ink.withAlphaComponent(0.36).cgColor)
        for (x,y,size) in [(80,53,12),(176,31,17),(197,48,8),(41,43,7)] {
            KindleGlyph.drawSpark(in: context, center: CGPoint(x: x, y: y), diameter: CGFloat(size))
        }
    }
}

final class SetupButton: PointingHandButton {
    private var displaysLink = false
    var isWizardPrimary = false
    private var usesLightFill: Bool {
        isWizardPrimary && isEnabled && effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }
    private static let lightFill = NSColor(srgbRed: 232/255, green: 232/255, blue: 237/255, alpha: 1)
    private static let graphiteText = NSColor(srgbRed: 32/255, green: 32/255, blue: 35/255, alpha: 1)

    func useSettingsLinkStyle() {
        displaysLink = true
        isBordered = false
        alignment = .center
        attributedTitle = settingsLink(title, underlined: true)
        setAccessibilityRole(.link)
        setAccessibilityLabel(title)
    }

    var fillColor: NSColor {
        guard isEnabled else { return NSColor(white: 0.92, alpha: 1).inDarkMode(NSColor(white: 0.24, alpha: 1)) }
        if usesLightFill {
            return isHighlighted ? Self.lightFill.shadow(withLevel: 0.15) ?? Self.lightFill : Self.lightFill
        }
        let color = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor.graphiteAction : KindleTheme.current.strong
        return isHighlighted ? color.shadow(withLevel: 0.2) ?? color : color
    }

    var captionColor: NSColor {
        if usesLightFill { return Self.graphiteText }
        return isEnabled ? .white :
            NSColor(white: 0.49, alpha: 1).inDarkMode(NSColor(white: 0.65, alpha: 1))
    }

    override func draw(_ dirtyRect: NSRect) {
        if displaysLink {
            super.draw(dirtyRect)
            return
        }
        fillColor.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 9, yRadius: 9).fill()
        let text = NSAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: 14, weight: .medium), .foregroundColor: captionColor])
        text.draw(at: NSPoint(x: round(bounds.midX - text.size().width/2), y: round(bounds.midY - text.size().height/2)))
    }
}


// Draw both parts together so the background fades with the number.
private final class InstructionBadge: NSView {
    private let number: String

    init(number: Int, top: CGFloat) {
        self.number = String(number)
        super.init(frame: NSRect(x: 28, y: top - 21, width: 21, height: 21))
        identifier = NSUserInterfaceItemIdentifier("SetupInstructionBadge")
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityValue(self.number)
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(srgbRed: 240/255, green: 240/255, blue: 240/255, alpha: 1)
            .inDarkMode(NSColor(white: 0.23, alpha: 1)).setFill()
        NSBezierPath(ovalIn: bounds).fill()
        let text = NSAttributedString(string: number, attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
            .foregroundColor: NSColor(srgbRed: 64/255, green: 64/255, blue: 64/255, alpha: 1)
                .inDarkMode(NSColor(white: 0.9, alpha: 1))
        ])
        text.draw(at: NSPoint(x: bounds.midX - text.size().width / 2,
                              y: round(bounds.midY - text.size().height / 2)))
    }
}

private final class SenderHighlight: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor(srgbRed: 246/255, green: 247/255, blue: 246/255, alpha: 1).inDarkMode(NSColor(white: 0.21, alpha: 1)).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 5, yRadius: 5).fill()
    }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private final class InstructionLabel: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override var acceptsFirstResponder: Bool { false }
}

private final class SetupNotice: NSView {
    init(message: NSTextField, frame: NSRect) {
        super.init(frame: frame)
        // A wrapping label draws its text 2 pt inside its frame.
        // Match the guide’s visible insets with a 14 pt wrapping label.
        message.frame = NSRect(x: 10, y: 11, width: bounds.width - 20, height: bounds.height - 20)
        message.font = .systemFont(ofSize: 14)
        addSubview(message)
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        KindleTheme.current.panelBackground.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
    }
}

final class SetupSenderPicker: PointingHandButton {
    let caption = NSTextField(labelWithString: "")
    let chevron = NSImageView()
    private var empty: Bool
    var verifiedAddress: String?
    let progress = NSProgressIndicator()

    func clearSelection() {
        verifiedAddress = nil
        empty = true
        title = localized("Выбрать адрес", "Choose an address")
        setLoading(false)
    }

    func select(_ address: String) {
        verifiedAddress = address
        empty = false
        title = address
        setLoading(false)
    }

    func setLoading(_ loading: Bool, allowMenu: Bool = false) {
        chevron.isHidden = loading && !allowMenu
        progress.frame.origin.x = chevron.frame.midX - 8 - (allowMenu ? 24 : 0)
        caption.frame.size.width = bounds.width - (allowMenu ? 70 : 46)
        progress.isHidden = !loading
        if loading { progress.startAnimation(nil) } else { progress.stopAnimation(nil) }
        isEnabled = !loading || allowMenu
        let text = loading ? localized("Загружаем адреса…", "Loading addresses…") : title
        caption.stringValue = text
        caption.textColor = loading || empty ? .secondaryLabelColor : .labelColor
        toolTip = text
        setAccessibilityValue(text)
    }

    init(sender: String, frame: NSRect) {
        empty = sender.isEmpty
        super.init(frame: frame)
        isBordered = false
        title = sender.isEmpty ? localized("Выбрать адрес", "Choose an address") : sender
        setAccessibilityLabel(localized("Адрес отправителя", "Sender address"))
        caption.font = .systemFont(ofSize: 14)
        caption.usesSingleLineMode = true
        caption.lineBreakMode = .byTruncatingMiddle
        caption.frame = NSRect(x: 8, y: round(bounds.midY - 9.5), width: bounds.width - 46, height: 19)
        caption.setAccessibilityElement(false)
        addSubview(caption)
        chevron.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .medium))
        chevron.contentTintColor = accent
        chevron.frame = NSRect(x: bounds.width - AddressMenu.pickerInset - 8, y: bounds.midY - 8, width: 16, height: 16)
        chevron.setAccessibilityElement(false)
        addSubview(chevron)
        progress.style = .spinning
        progress.controlSize = .small
        progress.isIndeterminate = true
        progress.frame = NSRect(x: chevron.frame.midX - 8, y: chevron.frame.midY - 8, width: 16, height: 16)
        progress.setAccessibilityElement(false)
        addSubview(progress)
        setLoading(false)
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    override func draw(_ dirtyRect: NSRect) {
        // The shared field outline, caption and chevron supply the entire appearance.
    }
}

final class SetupProgressBar: NSView {
    let count: Int
    let target: CGFloat
    private(set) var progress: CGFloat { didSet { needsDisplay = true } }
    private var start: CGFloat = 0
    private var startTime: CFTimeInterval = 0
    private var timer: Timer?

    init(frame: NSRect, step: Int, count: Int) {
        self.count = count
        target = CGFloat(step)
        progress = CGFloat(step)
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { nil }

    func transition(from previous: CGFloat, reduceMotion: Bool) {
        timer?.invalidate()
        guard !reduceMotion, previous != target else { progress = target; return }
        start = previous
        progress = previous
        startTime = CACurrentMediaTime()
        let tick = Timer(timeInterval: 1.0 / 60, target: self, selector: #selector(advance), userInfo: nil, repeats: true)
        timer = tick
        RunLoop.main.add(tick, forMode: .common)
    }

    @objc private func advance() {
        update(elapsed: CACurrentMediaTime() - startTime)
    }

    func update(elapsed: TimeInterval) {
        let t = min(1, max(0, elapsed / 0.36))
        progress = start + (target - start) * t * t * (3 - 2 * t)
        if t >= 1 { timer?.invalidate(); timer = nil }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { timer?.invalidate(); timer = nil }
        super.viewWillMove(toWindow: newWindow)
    }

    func segmentColor(at index: Int) -> NSColor {
        let completed = progress - CGFloat(index + 1)
        if completed <= 0 { return accent }
        let previous = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(white: 0.55, alpha: 1) : KindleTheme.current.swatch
        if completed >= 1 { return previous }
        return accent.blended(withFraction: completed, of: previous) ?? accent
    }

    override func draw(_ dirtyRect: NSRect) {
        let gap: CGFloat = 8
        let width = (bounds.width - CGFloat(count - 1) * gap) / CGFloat(count)
        for i in 0..<count {
            let frame = NSRect(x: CGFloat(i) * (width + gap), y: 0, width: width, height: bounds.height)
            let track = NSBezierPath(roundedRect: frame, xRadius: 1.5, yRadius: 1.5)
            let fraction = min(1, max(0, progress - CGFloat(i)))
            if fraction < 1 { NSColor.separatorColor.setFill(); track.fill() }
            if fraction > 0 {
                segmentColor(at: i).setFill()
                let fill = NSRect(x: frame.minX, y: 0, width: width * fraction, height: frame.height)
                NSBezierPath(roundedRect: fill, xRadius: min(1.5, fill.width / 2), yRadius: 1.5).fill()
            }
        }
    }
}

final class SetupScreen: NSView, NSTextFieldDelegate {
    let page: SetupPage
    let address = NSTextField()
    let outline = NSBox()
    let message = NSTextField(wrappingLabelWithString: "")
    let primary = SetupButton()
    let stepLabel = NSTextField(labelWithString: "")
    private(set) var progressBar: SetupProgressBar?
    private var fixedHeader: [NSView] = []

    func setStepVisible(_ visible: Bool, animated: Bool = false) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = animated ? 0.2 : 0
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            // AppKit can leave the NSBox border transparent when it is first
            // attached at zero opacity. Fade the field contents, keeping the frame.
            for view in subviews where !fixedHeader.contains(view) && view !== progressBar && view !== outline {
                let opacity: CGFloat = visible ? 1 : 0
                if animated { view.animator().alphaValue = opacity }
                else { view.alphaValue = opacity }
            }
        }
    }

    var advance: (() -> Void)?
    var back: (() -> Void)?
    var choose: (() -> Void)?
    var changeLanguage: ((AppLanguage) -> Void)?
    var open: ((URL) -> Void)?
    var permissionDenied = false
    var picker: SetupSenderPicker?
    private let senderAddress: String
    private(set) var copyButton: NSButton?
    var copyPasteboard: NSPasteboard = .general

    init(page: SetupPage, address value: String, sender: String, privacyLink: NSButton? = nil) {
        self.page = page
        senderAddress = sender
        let layout = KindleSettingsWindow.Layout.self
        let margin: CGFloat = 28
        let buttonHeight: CGFloat = 34
        let fieldY = layout.actionY + buttonHeight + (page == .sender ? 64 : 48)
        let headerY = layout.bounds.height - layout.fullHeaderHeight
        let height = layout.bounds.height
        super.init(frame: layout.bounds)
        let header = HeaderBackground(frame: NSRect(x: 0, y: headerY, width: bounds.width, height: layout.fullHeaderHeight))
        addSubview(header)
        let language = LanguagePicker(frame: NSRect(x: bounds.width - margin - 84, y: height - 66, width: 84, height: 23))
        header.languageFrame = language.frame.offsetBy(dx: 0, dy: -headerY)
        language.segmentCount = 2
        language.setLabel("RU", forSegment: 0)
        language.setLabel("EN", forSegment: 1)
        language.font = .systemFont(ofSize: 12)
        language.selectedSegment = AppLanguage.current == .russian ? 0 : 1
        language.target = self
        language.action = #selector(languageChanged(_:))
        language.setAccessibilityLabel(localized("Язык", "Language"))
        addSubview(language)
        let brand = HeaderLabel(labelWithString: "Drop2Read")
        brand.font = HeaderBackground.brandFont
        brand.textColor = HeaderBackground.brandColor
        brand.frame = NSRect(x: 25, y: headerY + 40, width: 260, height: 46)
        addSubview(brand)
        let subtitle = HeaderLabel(labelWithString: localized("Мастер настройки", "Setup Wizard"))
        subtitle.font = .systemFont(ofSize: 14)
        subtitle.textColor = NSColor.black.withAlphaComponent(0.65).inDarkMode(.white.withAlphaComponent(0.65))
        let subtitleHeight = ceil(subtitle.intrinsicContentSize.height)
        subtitle.frame = NSRect(x: 26, y: brand.frame.minY - 3 - subtitleHeight, width: 260, height: subtitleHeight)
        subtitle.isHidden = page == .ready
        addSubview(subtitle)
        header.textEnd = max(brand.frame.minX + brand.intrinsicContentSize.width,
                             subtitle.frame.minX + subtitle.intrinsicContentSize.width)
        if let privacyLink {
            header.placePrivacyLink(privacyLink, in: self, rightEdge: language.frame.maxX, centerY: subtitle.frame.midY)
        }
        fixedHeader = subviews
        let instructionsTop = headerY - 80 - margin
        let progressY = instructionsTop + margin + 8
        let steps = SetupPage.standardSteps
        if let index = steps.firstIndex(of: page) {
            let n = index + 1
            let count = steps.count
            let frame = NSRect(x: margin, y: progressY - 2, width: bounds.width - 2 * margin, height: 3)
            let bar = SetupProgressBar(frame: frame, step: n, count: count)
            progressBar = bar
            addSubview(bar)
            stepLabel.stringValue = localized("Шаг \(n) из \(count)", "Step \(n) of \(count)")
            stepLabel.font = .systemFont(ofSize: 13)
            stepLabel.textColor = .secondaryLabelColor
            stepLabel.sizeToFit()
            addSubview(stepLabel)
        }
        let size: CGFloat = 24
        let base = NSFont.systemFont(ofSize: size, weight: .medium)
        let font = base.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: size) } ?? base
        // Center the visible ink between header and support divider. The last
        // Russian line has descenders that extend 2 pt lower than in English.
        let completionOffset: CGFloat = page == .ready ? (AppLanguage.current == .russian ? 13 : 14) : 0
        let titleBottom = headerY - 62 - completionOffset
        label(page.title, titleBottom, 38, font, HeaderBackground.brandColor)
        if page == .ready {
            setAccessibilityLabel(page.title)
            let art = CompletionArt(frame: NSRect(x: bounds.midX - 79.5, y: titleBottom - 26 - 57, width: 159, height: 57))
            art.identifier = NSUserInterfaceItemIdentifier("CompletionArt")
            art.setAccessibilityElement(false)
            addSubview(art)
            let heading = NSTextField(labelWithString: localized("Отправь первую книгу", "Send your first book"))
            heading.font = .systemFont(ofSize: 19, weight: .semibold)
            heading.textColor = KindleTheme.current.emphasis
            heading.alignment = .center
            heading.frame = NSRect(x: 24, y: art.frame.minY - 52, width: 440, height: 26)
            addSubview(heading)
            let instruction = localized("Выдели файлы в Finder, нажми на них\nправой кнопкой мыши и выбери «Отправить в Kindle».",
                                        "Select the files in Finder, right-click them,\nand choose “Send to Kindle”.")
            completionText(instruction, y: heading.frame.minY - 56, height: 42, font: .systemFont(ofSize: 14),
                           color: .labelColor, emphasis: AppLanguage.current.finderCommand)
        } else {
            addInstructions(top: instructionsTop)
        }

        // Keep the header and instructions against the top during window resizing.
        let topViews = subviews.filter { $0 !== stepLabel }
        for view in topViews { view.autoresizingMask.insert(.minYMargin) }
        let instructionBottom = topViews.map { $0.frame.minY }.min() ?? headerY

        if page == .kindle || page == .sender {
            KindleSettingsWindow.styleBorder(outline, x: 28, y: fieldY,
                                              width: AddressMenu.fieldWidth, height: 34)
            outline.borderColor = KindleTheme.current.controlOutline
            addSubview(outline)
        }
        var action = localized("Продолжить", "Continue")
        switch page {
        case .kindle:
            KindleSettingsWindow.styleAddress(address, in: outline)
            address.placeholderString = "name@kindle.com"
            address.stringValue = value
            address.delegate = self
            address.setAccessibilityLabel(localized("Адрес Kindle", "Kindle address"))
            address.target = self
            address.cell?.sendsActionOnEndEditing = false
            address.action = #selector(nextStep)
            addSubview(address)
        case .sender:
            let pick = SetupSenderPicker(sender: sender, frame: outline.frame)
            pick.target = self
            pick.action = #selector(selectSender)
            addSubview(pick)
            picker = pick
        case .amazon:
            action = localized("Адрес разрешён", "Sender approved")
        case .finder:
            primary.isEnabled = false
        case .ready:
            action = localized("Открыть настройки", "Open settings")
        }
        message.frame = NSRect(x: 26, y: layout.actionY + buttonHeight + (page == .amazon ? 5 : 2), width: 436, height: page == .amazon ? 16 : 38)
        if page == .sender { message.frame.origin.y += 16 }
        message.textColor = page == .finder ? .secondaryLabelColor : .systemRed
        message.font = .systemFont(ofSize: page == .finder ? 14 : 12)
        message.alignment = .left
        addSubview(message)
        if page != .kindle && page != .ready { button(localized("‹  Назад", "‹  Back"), #selector(previous), 28, layout.actionY, 86) }
        primary.isWizardPrimary = page != .ready
        primary.title = action
        primary.target = self
        primary.action = #selector(nextStep)
        primary.isBordered = false
        if page == .ready {
            primary.useSettingsLinkStyle()
            let width = ceil(primary.attributedTitle.size().width) + 4
            primary.frame = NSRect(x: subtitle.frame.minX, y: subtitle.frame.midY - 11,
                                   width: width, height: 22)
            header.textEnd = max(header.textEnd, primary.frame.maxX)
            primary.autoresizingMask = .minYMargin
        } else {
            let width: CGFloat = page == .finder ? 184 : 162
            primary.frame = NSRect(x: 460-width, y: layout.actionY, width: width, height: buttonHeight)
        }
        addSubview(primary)
        if stepLabel.superview != nil {
            stepLabel.frame.origin = NSPoint(x: primary.frame.minX - 16 - stepLabel.frame.width,
                                             y: round(primary.frame.midY - stepLabel.frame.height / 2))
        }
        // A saved sender can be checked against Mail on Continue.
        if page == .sender { primary.isEnabled = !sender.isEmpty }
        if page == .kindle { primary.isEnabled = !KindleReader.trimAddress(value).isEmpty }

        // Include hidden actions and feedback space so typing never changes the height.
        let controlsTop = subviews.filter {
            !$0.autoresizingMask.contains(.minYMargin) && !(page == .amazon && $0 === message)
        }
            .map { $0.frame.maxY }.max() ?? primary.frame.maxY
        let bottomSpace = page == .ready ? layout.footerHeight + 50 - completionOffset : controlsTop + 40
        setFrameSize(NSSize(width: bounds.width, height: height - instructionBottom + bottomSpace))
    }

    private func completionText(_ text: String, y: CGFloat, height: CGFloat, font: NSFont,
                                color: NSColor, emphasis: String? = nil) {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineSpacing = 4
        let rich = NSMutableAttributedString(string: text, attributes: [
            .font: font, .foregroundColor: color, .paragraphStyle: style
        ])
        if let emphasis {
            let range = (text as NSString).range(of: emphasis)
            if range.location != NSNotFound {
                rich.addAttribute(.font, value: NSFont.systemFont(ofSize: font.pointSize, weight: .semibold), range: range)
            }
        }
        let label = InstructionLabel(wrappingLabelWithString: "")
        label.isEditable = false
        label.isSelectable = false
        label.frame = NSRect(x: 26, y: y, width: bounds.width - 52, height: height)
        label.attributedStringValue = rich
        addSubview(label)
    }

    private(set) var finderSettingsLink: NSButton?
    var openFinderSettings: (() -> Void)?

    private func styleAdvice(_ message: NSTextField, text: String) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 2
        message.textColor = NSColor.black.withAlphaComponent(0.79).inDarkMode(.white.withAlphaComponent(0.79))
        message.attributedStringValue = NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: 14), .foregroundColor: message.textColor!,
            .paragraphStyle: paragraph
        ])
    }

    private(set) var internetAccountsLink: NSButton?

    func hideAccountHint() {
        guard let link = internetAccountsLink else { return }
        link.removeFromSuperview()
        internetAccountsLink = nil
        message.frame = NSRect(x: 26, y: primary.frame.maxY + 18, width: 436, height: 38)
        message.stringValue = ""
    }

    func showAccountHint() {
        guard internetAccountsLink == nil else { return }
        let prefix = localized("Адрес не появился? Открой ", "Address missing? Open ")
        let title = localized("«Учётные записи интернета» ↗", "Internet Accounts ↗")
        let font = NSFont.systemFont(ofSize: 12)
        let x = 28 + ceil((prefix as NSString).size(withAttributes: [.font: font]).width)
        let caption = settingsLink(title, font: font)
        message.frame = NSRect(x: 26, y: primary.frame.maxY + 6, width: 436, height: 49)
        message.textColor = .secondaryLabelColor
        message.stringValue = prefix + "\n" + localized(
            "Проверь, включена ли «Почта» для этой учётной записи.\nЕсли включена, перезапусти «Почту» и обнови список.",
            "Check that Mail is turned on for this account.\nIf it’s already on, restart Mail and refresh the list.")
        let link = button(title, #selector(openInternetAccounts), x, 0, ceil(caption.size().width) + 6, underlined: true)
        link.attributedTitle = caption
        link.frame = NSRect(x: x, y: message.frame.maxY - 17, width: link.frame.width, height: 18)
        internetAccountsLink = link
    }

    static let internetAccountsURL = URL(string: "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension")!

    @objc private func openInternetAccounts() {
        open?(Self.internetAccountsURL)
    }

    func showMailPermission() {
        hideAccountHint()
        permissionDenied = true
        primary.isEnabled = true
        primary.title = localized("Автоматизация ↗", "Automation ↗")
        message.textColor = .systemRed
        message.stringValue = localized("В разделе «Автоматизация» найди Drop2Read и разреши управление «Почтой».", "In Automation, find Drop2Read and allow access to Mail.")
    }

    var finish: (() -> Void)?
    required init?(coder: NSCoder) { nil }
    // Keep the address intact when it fits. Only the displayed string gets line breaks.
    private func addSender(to text: NSMutableAttributedString, width: CGFloat) -> (button: NSButton, highlight: NSRect) {
        let marker = (text.string as NSString).range(of: "%@")
        var attributes = text.attributes(at: marker.location, effectiveRange: nil)
        let font = NSFont.systemFont(ofSize: 14, weight: .regular)
        attributes[.font] = font
        attributes[.foregroundColor] = NSColor.labelColor
        let buttonSize: CGFloat = 24
        let padding: CGFloat = 9
        let iconOffset: CGFloat = 4
        let trailingPadding: CGFloat = 4
        let available = width - padding - buttonSize - iconOffset - trailingPadding
        func measure(_ part: String) -> CGFloat {
            (part as NSString).size(withAttributes: [.font: font]).width
        }
        var lines = [String]()
        var part = ""
        for character in senderAddress {
            let next = part + String(character)
            if !part.isEmpty && measure(next) > available {
                lines.append(part)
                part = ""
            }
            part.append(character)
        }
        lines.append(part)
        // Keep normal leading within the instruction and within a wrapped address.
        let preceding = (text.string as NSString).paragraphRange(for: NSRange(location: marker.location - 1, length: 1))
        let spaced = NSMutableParagraphStyle()
        spaced.lineSpacing = 2
        spaced.paragraphSpacing = 8
        text.addAttribute(.paragraphStyle, value: spaced, range: preceding)
        let inset = NSMutableParagraphStyle()
        inset.lineSpacing = 2
        inset.firstLineHeadIndent = padding
        inset.headIndent = padding
        attributes[.paragraphStyle] = inset
        let display = lines.joined(separator: "\n")
        text.replaceCharacters(in: marker, with: NSAttributedString(string: display, attributes: attributes))
        let end = padding + measure(part)
        let copy = PointingHandButton(frame: NSRect(x: ceil(end) + iconOffset, y: 0, width: buttonSize, height: buttonSize))
        copy.target = self
        copy.action = #selector(copySender(_:))
        copy.isBordered = false
        copy.title = ""
        copy.imagePosition = .imageOnly
        copy.contentTintColor = KindleTheme.current.emphasis
        copy.isEnabled = !senderAddress.isEmpty
        setCopyIcon(copy, copied: false)
        let highlight = NSRect(x: 0, y: 0,
                               width: max(padding + ceil(lines.map(measure).max() ?? 0), copy.frame.maxX) + trailingPadding,
                               height: CGFloat(lines.count * 19 + 7))
        return (copy, highlight)
    }

    private func instructionText(_ line: String, inlineLink: Bool = false) -> NSMutableAttributedString {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 2
        let text = NSMutableAttributedString(string: "")
        // Avoid darkening partially transparent text around the inline link
        // when AppKit redraws a mixed-direction or multi-run paragraph.
        let bodyColor = page == .finder
            ? NSColor(srgbRed: 0.26, green: 0.26, blue: 0.26, alpha: 1).inDarkMode(NSColor(white: 0.78, alpha: 1))
            : NSColor.black.withAlphaComponent(0.74).inDarkMode(.white.withAlphaComponent(0.74))
        let parts = line.components(separatedBy: "*")
        for (i, part) in parts.enumerated() {
            if inlineLink && i == 1 { continue }
            let emphasis = i % 2 == 1
            text.append(NSAttributedString(string: part, attributes: [
                .font: NSFont.systemFont(ofSize: 14, weight: emphasis ? .medium : .regular),
                .foregroundColor: emphasis ? NSColor.labelColor : bodyColor,
                .paragraphStyle: style
            ]))
        }
        return text
    }

    private func addInstructions(top: CGFloat) {
        var y = top
        for (index, line) in page.instructions.enumerated() {
            let inlineLink = index == 0 && (page == .amazon || page == .finder)
            let text = instructionText(line, inlineLink: inlineLink)
            let badge = InstructionBadge(number: index + 1, top: y)
            addSubview(badge)
            let row = InstructionLabel(wrappingLabelWithString: "")
            row.isEditable = false
            row.isSelectable = false
            row.identifier = NSUserInterfaceItemIdentifier("SetupInstruction")
            var senderHighlight: SenderHighlight?
            if page == .amazon && index == 1 {
                let sender = addSender(to: text, width: 398)
                copyButton = sender.button
                let highlight = SenderHighlight(frame: sender.highlight)
                highlight.identifier = NSUserInterfaceItemIdentifier("SenderHighlight")
                highlight.frame.origin.x += 62
                senderHighlight = highlight
                addSubview(highlight)
                row.setAccessibilityLabel(line.replacingOccurrences(of: "%@", with: senderAddress))
            }
            row.attributedStringValue = text
            let height = ceil(row.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: 402, height: 1000)).height)
            row.frame = NSRect(x: 60, y: y-2-height, width: 402, height: height)
            addSubview(row)
            if page == .amazon && index == 1, let copy = copyButton {
                let center = row.frame.minY + 8.5
                senderHighlight?.frame.origin.y = center - 13
                copy.frame.origin.x += row.frame.minX + 2
                copy.frame.origin.y = center - copy.frame.height / 2
                addSubview(copy)
            }
            if inlineLink {
                let parts = line.components(separatedBy: "*")
                let prefix = text.attributedSubstring(from: NSRange(location: 0, length: (parts[0] as NSString).length))
                if page == .amazon { row.frame.size.width = ceil(prefix.size().width) + 4 }
                let linkX = page == .finder ? row.frame.minX + 2 + round(prefix.size().width) : row.frame.maxX
                let action = page == .finder ? #selector(showFinderSettings) : #selector(amazon)
                let link = button(parts[1] + " ↗", action, linkX, 0, 200, underlined: true)
                link.identifier = NSUserInterfaceItemIdentifier(page == .finder ? "FinderSettingsLink" : "AmazonSettingsLink")
                if page == .finder { finderSettingsLink = link }
                link.frame.size.width = ceil(link.attributedTitle.size().width) + 4
                link.frame.size.height = 22
                link.frame.origin.y = round(row.frame.maxY - 8.5 - link.frame.height / 2)
            }
            if page == .amazon && index == 0 {
                let advice = InstructionLabel(wrappingLabelWithString: "")
                advice.isEditable = false
                advice.isSelectable = false
                let path = "Manage Your Content and Devices → Preferences"
                let hint = localized("Раздел также можно открыть вручную:\n\(path).\nЕсли страница пустая, открой ссылку, указанную\nрядом с почтой Kindle на читалке (шаг 1).",
                                     "You can also open this section manually:\n\(path).\nIf the page is blank, open the link shown next to\nyour Kindle email on the device (step 1).")
                styleAdvice(advice, text: hint)
                let left = row.frame.minX + 2
                let noticeHeight: CGFloat = 96
                let frame = NSRect(x: left, y: row.frame.minY - 16 - noticeHeight,
                                   width: bounds.width - 28 - left, height: noticeHeight)
                let notice = SetupNotice(message: advice, frame: frame)
                let text = NSMutableAttributedString(attributedString: advice.attributedStringValue)
                text.addAttribute(.font, value: NSFont.systemFont(ofSize: 14, weight: .medium),
                                  range: (hint as NSString).range(of: path + "."))
                advice.attributedStringValue = text
                notice.identifier = NSUserInterfaceItemIdentifier("AmazonNotice")
                addSubview(notice)
                y -= notice.frame.height + 16
            }
            y -= height + 16
        }
    }

    private func label(_ text: String, _ y: CGFloat, _ h: CGFloat, _ font: NSFont, _ color: NSColor) {
        let label = NSTextField(wrappingLabelWithString: text)
        label.frame = NSRect(x: 26, y: y, width: 436, height: h)
        label.font = font
        label.alignment = page == .ready ? .center : .left
        label.textColor = color
        addSubview(label)
    }
    @discardableResult private func button(_ title: String, _ selector: Selector, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, underlined: Bool = false) -> NSButton {
        let b = PointingHandButton(title: title, target: self, action: selector)
        b.isBordered = false
        b.alignment = x > 260 ? .right : .left
        b.attributedTitle = settingsLink(title)
        if underlined { b.setAccessibilityRole(.link) }
        b.frame = NSRect(x: x, y: y, width: width, height: 34)
        addSubview(b)
        return b
    }
    func updateBorder(menuOpen: Bool = false) {
        guard page == .kindle || page == .sender else { return }
        let focused = window?.isKeyWindow == true &&
            (page == .kindle ? address.currentEditor() != nil : window?.firstResponder === picker)
        let error = !message.stringValue.isEmpty && message.textColor == .systemRed
        let active = focused || menuOpen
        outline.borderColor = error ? .systemRed : active ? KindleTheme.current.languageForeground.inDarkMode(accent) : KindleTheme.current.controlOutline
        outline.borderWidth = active || error ? 1.5 : 1
    }

    override func mouseDown(with event: NSEvent) {
        if page == .kindle && outline.frame.contains(convert(event.locationInWindow, from: nil)) {
            window?.makeFirstResponder(address)
        } else { super.mouseDown(with: event) }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        if page == .kindle, let hit, hit === outline || hit.isDescendant(of: outline) { return self }
        return hit
    }

    func controlTextDidChange(_ notification: Notification) {
        defer { updateBorder() }
        primary.isEnabled = !KindleReader.trimAddress(address.stringValue).isEmpty
        message.stringValue = ""
    }
    @objc private func showFinderSettings() { openFinderSettings?() }
    @objc private func nextStep() { if primary.isEnabled { advance?() } }
    @objc private func previous() { back?() }
    @objc private func selectSender() { choose?() }
    @objc private func languageChanged(_ picker: NSSegmentedControl) {
        changeLanguage?(picker.selectedSegment == 0 ? .russian : .english)
    }
    @objc private func amazon() { open?(AmazonLinks.amazon) }
    private func setCopyIcon(_ button: NSButton, copied: Bool) {
        let label = copied ? localized("Скопировано", "Copied") : localized("Скопировать адрес", "Copy address")
        button.toolTip = label
        button.setAccessibilityLabel(label)
        button.image = NSImage(systemSymbolName: copied ? "checkmark" : "square.on.square",
                               accessibilityDescription: label)?.withSymbolConfiguration(.init(pointSize: 13, weight: .light))
    }

    @objc private func copySender(_ sender: NSButton) {
        guard !senderAddress.isEmpty else { return }
        copyPasteboard.clearContents()
        guard copyPasteboard.setString(senderAddress, forType: .string) else { NSSound.beep(); return }
        setCopyIcon(sender, copied: true)
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(resetCopyIcon), object: nil)
        perform(#selector(resetCopyIcon), with: nil, afterDelay: 1.4)
    }

    @objc private func resetCopyIcon() {
        if let copyButton { setCopyIcon(copyButton, copied: false) }
    }
}
