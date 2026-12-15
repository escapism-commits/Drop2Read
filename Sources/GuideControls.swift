import AppKit
import QuartzCore

final class GuideLinkButton: DonationButton {
    private let linkColor = accent
    private var hovered = false
    private var focused = false
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { isEnabled && !isHiddenOrHasHiddenAncestor }

    func configure() {
        isBordered = false
        alignment = .center
        focusRingType = .none
        setAccessibilityRole(.link)
        font = .systemFont(ofSize: 13)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.inVisibleRect, .mouseEnteredAndExited, .activeInKeyWindow],
                                      owner: self, userInfo: nil))
        refreshTitle()
    }

    private func refreshTitle() {
        needsDisplay = true
        attributedTitle = NSAttributedString(string: title, attributes: [
            .font: font ?? NSFont.systemFont(ofSize: 13),
            .foregroundColor: linkColor,
            .underlineStyle: hovered ? NSUnderlineStyle.single.rawValue : 0
        ])
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if focused {
            NSColor.keyboardFocusIndicatorColor.setStroke()
            let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 4, yRadius: 4)
            ring.lineWidth = 2
            ring.stroke()
        }
    }

    override func mouseEntered(with event: NSEvent) {
        hovered = true
        refreshTitle()
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        refreshTitle()
    }

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        focused = true
        refreshTitle()
        scrollToVisible(bounds)
        return true
    }

    override func resignFirstResponder() -> Bool {
        guard super.resignFirstResponder() else { return false }
        focused = false
        refreshTitle()
        return true
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 || event.keyCode == 76 {
            performClick(nil)
        } else {
            super.keyDown(with: event)
        }
    }
}

final class GuideScrollView: NSScrollView {
    private var timer: Timer?
    private var startTime: CFTimeInterval = 0
    private var startY: CGFloat = 0
    private var targetY: CGFloat = 0
    private var lastY: CGFloat = 0
    var isNavigating: Bool { timer != nil }

    func navigate(to y: CGFloat, reduceMotion: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) {
        stopNavigation()
        startY = contentView.bounds.minY
        lastY = startY
        var destination = contentView.bounds
        destination.origin.y = y
        targetY = contentView.constrainBoundsRect(destination).minY
        guard !reduceMotion, abs(targetY - startY) > 1 else {
            move(to: targetY)
            return
        }
        startTime = CACurrentMediaTime()
        let tick = Timer(timeInterval: 1.0 / 60, target: self, selector: #selector(advance), userInfo: nil, repeats: true)
        timer = tick
        RunLoop.main.add(tick, forMode: .common)
    }

    @objc private func advance() {
        // A scrollbar drag or keyboard scroll supersedes the pending destination.
        guard contentView.bounds.minY == lastY else { stopNavigation(); return }
        let progress = min(1, (CACurrentMediaTime() - startTime) / 0.34)
        if progress >= 1 {
            stopNavigation()
            move(to: targetY)
        } else {
            let remaining = 1 - progress
            move(to: targetY + (startY - targetY) * remaining * remaining * remaining)
        }
    }

    @objc func returnToTop(_ sender: NSButton) {
        navigate(to: 0)
    }

    private func move(to y: CGFloat) {
        contentView.scroll(to: NSPoint(x: 0, y: y))
        reflectScrolledClipView(contentView)
        lastY = contentView.bounds.minY
    }

    private func stopNavigation() {
        timer?.invalidate()
        timer = nil
    }

    override func scrollWheel(with event: NSEvent) {
        stopNavigation()
        super.scrollWheel(with: event)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { stopNavigation() }
        super.viewWillMove(toWindow: newWindow)
    }
}

final class GuideCircleButton: NSButton {
    enum Symbol { case close, up }
    static let diameter: CGFloat = 18
    static let hitSize: CGFloat = 32
    let symbol: Symbol

    init(_ symbol: Symbol, target: AnyObject, action: Selector) {
        self.symbol = symbol
        super.init(frame: NSRect(x: 0, y: 0, width: Self.hitSize, height: Self.hitSize))
        title = ""
        isBordered = false
        self.target = target
        self.action = action
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    private var hovered = false

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.inVisibleRect, .mouseEnteredAndExited, .activeInKeyWindow],
                                      owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { hovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovered = false; needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        let theme = KindleTheme.current
        if symbol == .up {
            if hovered || isHighlighted {
                theme.accent.withAlphaComponent(isHighlighted ? 0.18 : 0.09).setFill()
                NSBezierPath(ovalIn: bounds.insetBy(dx: 3, dy: 3)).fill()
            }
            return
        }
        let amount: CGFloat = isHighlighted ? 0.26 : (hovered ? 0.12 : 0)
        let base = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? theme.strong : theme.accent
        (base.blended(withFraction: amount, of: .black) ?? base).setFill()
        let x = bounds.midX
        let y = bounds.midY
        let radius = Self.diameter / 2
        NSBezierPath(ovalIn: NSRect(x: x - radius, y: y - radius,
                                    width: Self.diameter, height: Self.diameter)).fill()

        let mark = NSBezierPath()
        mark.move(to: NSPoint(x: x - 3, y: y - 3))
        mark.line(to: NSPoint(x: x + 3, y: y + 3))
        mark.move(to: NSPoint(x: x + 3, y: y - 3))
        mark.line(to: NSPoint(x: x - 3, y: y + 3))
        mark.lineWidth = 1.4
        mark.lineCapStyle = .round
        mark.lineJoinStyle = .round
        NSColor.white.setStroke()
        mark.stroke()
    }
}

// Mirror the exact same symbol around its center, including its optical insets.
final class GuideUpGlyph: NSImageView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.translateBy(x: 0, y: bounds.height)
        context.scaleBy(x: 1, y: -1)
        super.draw(bounds)
        context.restoreGState()
    }
}

final class GuideArrow: NSImageView {
    private weak var topButton: NSButton?

    func track(_ scroll: NSScrollView, topButton: NSButton) {
        self.topButton = topButton
        let clip = scroll.contentView
        clip.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(updateVisibility(_:)),
                                               name: NSView.boundsDidChangeNotification, object: clip)
        if let document = scroll.documentView {
            document.postsFrameChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(updateVisibility(_:)),
                                                   name: NSView.frameDidChangeNotification, object: document)
        }
        refresh(scroll)
    }

    @objc private func updateVisibility(_ notification: Notification) {
        if let view = notification.object as? NSView, let scroll = view.enclosingScrollView {
            refresh(scroll)
        }
    }

    private func refresh(_ scroll: NSScrollView) {
        guard let document = scroll.documentView else { return }
        let visible = scroll.documentVisibleRect
        let scrollable = document.bounds.height > scroll.contentSize.height
        let atEnd = visible.maxY >= document.bounds.maxY - 0.5
        isHidden = !scrollable || atEnd
        topButton?.isHidden = !scrollable || !atEnd
    }
}

// Render only the demo controls, at the sheet's actual scale and appearance.
class GuideSnapshot: NSImageView {
    static let paddingX: CGFloat = 10
    static let paddingY: CGFloat = 8

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let gray: CGFloat = dark ? 80 / 255 : 213 / 255
        NSColor(srgbRed: gray, green: gray, blue: gray, alpha: 1).setStroke()
        let frame = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8)
        frame.lineWidth = 1
        frame.stroke()
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class GuideFieldSnapshot: GuideSnapshot {
    static let contentHeight: CGFloat = 56
    static let height = contentHeight + 2 * paddingY
    private let sample: NSView

    init(sample: NSView, label: String) {
        self.sample = sample
        super.init(frame: NSRect(x: 0, y: 0, width: sample.bounds.width + 2 * Self.paddingX, height: Self.height))
        imageAlignment = .alignCenter
        setAccessibilityLabel(label)
        imageScaling = .scaleNone
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        refresh()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refresh()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        refresh()
    }

    private func refresh() {
        guard window != nil, sample.superview == nil else { return }
        addSubview(sample)
        defer { sample.removeFromSuperview() }
        sample.layoutSubtreeIfNeeded()
        guard let bitmap = sample.bitmapImageRepForCachingDisplay(in: sample.bounds) else { return }
        sample.cacheDisplay(in: sample.bounds, to: bitmap)
        let snapshot = NSImage(size: sample.bounds.size)
        snapshot.addRepresentation(bitmap)
        image = snapshot
    }
}

final class GuideDocument: NSView {
    override var isFlipped: Bool { true }
}
