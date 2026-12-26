import AppKit

private final class AddressMenuRow: NSView {
    var highlighted = false { didSet { if highlighted != oldValue { needsDisplay = true } } }

    init(height: CGFloat) {
        // AppKit measures the view with menu margins, then expands it to the full field width.
        super.init(frame: NSRect(x: 0, y: 0, width: 396, height: height))
        autoresizingMask = .width
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        return hit is NSImageView || hit is NSTextField ? self : hit
    }

    override func mouseDown(with event: NSEvent) {
        // The leading symbol and padding are part of the primary command.
        guard let item = enclosingMenuItem, !item.isSeparatorItem, item.isEnabled,
              let menu = item.menu else { return }
        let index = menu.index(of: item)
        menu.cancelTracking()
        if index >= 0 { menu.performActionForItem(at: index) }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.fieldSurface.setFill()
        bounds.fill()
        if enclosingMenuItem?.isSeparatorItem == true {
            NSColor.separatorColor.setFill()
            NSRect(x: 12, y: floor(bounds.midY), width: bounds.width - 24, height: 1).fill()
            return
        }
        let current = enclosingMenuItem?.state == .on
        guard current || highlighted else { return }
        let theme = KindleTheme.current
        let color = current ? theme.background : .clear
        let area = NSBezierPath(roundedRect: bounds.insetBy(dx: 4, dy: 1), xRadius: 6, yRadius: 6)
        color.inDarkMode(current ? theme.lightAccent.withAlphaComponent(0.17) : .clear).setFill()
        area.fill()
        if highlighted {
            accent.withAlphaComponent(0.12).setFill()
            area.fill()
            theme.emphasis.withAlphaComponent(0.65).setStroke()
            area.stroke()
        }
    }
}

final class AddressMenu: NSMenu, NSMenuDelegate {
    static let fieldWidth: CGFloat = 432
    static let pickerInset: CGFloat = 18.5

    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        for entry in items {
            let active = entry === item && entry.isEnabled && !entry.isSeparatorItem
            (entry.view as? AddressMenuRow)?.highlighted = active
            // Custom menu views contain multiple buttons. Return always selects the primary action.
            let key = active ? "\r" : ""
            if entry.keyEquivalent != key { entry.keyEquivalent = key }
        }
    }

    private let selectGmail: ((String) -> Void)?
    private let select: (String) -> Void
    private let add: (() -> Void)?
    private let remove: ((String) -> Void)?

    static var addKindleTitle: String { localized("Добавить адрес Kindle", "Add") }
    static var addSenderTitle: String { localized("Добавить адрес отправителя", "Add Sender Address") }

    init(addresses: [String], currentAddress: String, emptyTitle: String? = nil, newAddresses: Set<String> = [],
         addTitle: String = AddressMenu.addKindleTitle,
         gmailAddresses: [String]? = nil, currentProvider: SenderProvider = .mail,
         selectGmail: ((String) -> Void)? = nil,
         add: (() -> Void)? = nil, remove: ((String) -> Void)? = nil, select: @escaping (String) -> Void) {
        self.selectGmail = selectGmail
        self.select = select
        self.add = add
        self.remove = remove
        super.init(title: "")
        delegate = self
        minimumWidth = Self.fieldWidth
        let selected = currentAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        let providers = gmailAddresses != nil
        for (index,address) in ((gmailAddresses ?? []) + addresses).enumerated() {
            let google = index < (gmailAddresses?.count ?? 0)
            let provider: SenderProvider = google ? .gmail : .mail
            let isSelected = address.caseInsensitiveCompare(selected) == .orderedSame && (!providers || provider == currentProvider)
            addItem(addressItem(address, provider: providers ? provider : nil, selected: isSelected,
                                isNew: !google && newAddresses.contains(address.lowercased())))
        }
        if items.isEmpty, let emptyTitle {
            let item = NSMenuItem(title: emptyTitle, action: nil, keyEquivalent: "")
            item.isEnabled = false
            let row = AddressMenuRow(height: 28)
            let label = NSTextField(labelWithString: emptyTitle)
            label.frame = NSRect(x: 8, y: 5, width: row.bounds.width - 16, height: 18)
            label.autoresizingMask = .width
            label.textColor = .secondaryLabelColor
            label.font = .systemFont(ofSize: 13)
            row.addSubview(label)
            item.view = row
            addItem(item)
        }
        if add != nil && !items.isEmpty { addItem(divider()) }
        if add != nil {
            appendCommand(addTitle, view: addressRow(addTitle, selected: false, adding: true), action: #selector(addAddress))
        }
    }

    private func addressItem(_ address: String, provider: SenderProvider?, selected: Bool, isNew: Bool) -> NSMenuItem {
        let item = NSMenuItem(title: address, action: #selector(choose(_:)), keyEquivalent: "")
        item.keyEquivalentModifierMask = []
        item.target = self
        item.tag = provider == .gmail ? 1 : 0
        item.state = selected ? .on : .off
        item.view = addressRow(address, provider: provider, selected: selected, isNew: isNew)
        return item
    }

    private func divider() -> NSMenuItem {
        let item = NSMenuItem.separator()
        item.view = AddressMenuRow(height: 7)
        item.view?.frame.size.width = Self.fieldWidth
        return item
    }

    var onClose: (() -> Void)?

    func menuDidClose(_ menu: NSMenu) {
        onClose?()
        onClose = nil
    }

    func finishMailSearch(accounts: [String], added: Set<String>, current: String) {
        // Preserve the order and identity of the rows the user can already select.
        let available = Set(accounts.map { $0.lowercased() })
        let rows = items.filter { $0.action == #selector(choose(_:)) }
        for item in rows where !available.contains(item.title.lowercased()) { removeItem(item) }
        let existing = Set(rows.map { $0.title.lowercased() })
        let separator = items.first(where: { $0.isSeparatorItem })
        if accounts.isEmpty, let separator { removeItem(separator) }
        if !accounts.isEmpty && separator == nil { insertItem(divider(), at: 0) }
        for address in accounts where !existing.contains(address.lowercased()) {
            let item = addressItem(address, provider: .mail, selected: current.caseInsensitiveCompare(address) == .orderedSame,
                                   isNew: added.contains(address.lowercased()))
            insertItem(item, at: numberOfItems - 2)
        }
        update()
    }

    private func appendCommand(_ title: String, view: NSView, action: Selector) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.view = view
        item.keyEquivalentModifierMask = []
        item.setAccessibilityLabel(title)
        item.target = self
        addItem(item)
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    @objc private func addAddress() {
        cancelTracking()
        add?()
    }

    private func addressRow(_ address: String, provider: SenderProvider? = nil, selected: Bool, isNew: Bool = false, adding: Bool = false) -> NSView {
        let row = AddressMenuRow(height: 28)
        if selected || adding {
            let mark = NSImageView(frame: NSRect(x: 9, y: 7, width: 14, height: 14))
            mark.image = NSImage(systemSymbolName: adding ? "plus" : "checkmark", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 11, weight: .medium))
            mark.contentTintColor = KindleTheme.current.emphasis
            mark.setAccessibilityElement(false)
            row.addSubview(mark)
        }

        let removable = !adding && remove != nil
        let action = adding ? #selector(addAddress) : #selector(chooseAddress(_:))
        let pick = NSButton(title: address, target: self, action: action)
        pick.frame = NSRect(x: 28, y: 0, width: row.bounds.width - 28 - (removable ? 36 : 10), height: 28)
        if let provider {
            let icon = NSImageView(frame:NSRect(x:28,y:5,width:18,height:18))
            icon.image = provider.icon
            icon.toolTip = provider.name
            pick.tag = provider == .gmail ? 1 : 0
            row.addSubview(icon)
            pick.frame.origin.x += 24
            pick.frame.size.width -= 24
        }
        pick.autoresizingMask = .width
        pick.isBordered = false
        pick.alignment = .left
        pick.font = .systemFont(ofSize: 13)
        let description = provider.map { address + ", " + $0.name } ?? address
        pick.toolTip = description
        pick.setAccessibilityLabel(description)
        if let cell = pick.cell as? NSButtonCell {
            cell.usesSingleLineMode = true
            cell.lineBreakMode = .byTruncatingMiddle
        }
        if selected { pick.setAccessibilityHelp(localized("Текущий адрес", "Current address")) }
        if isNew && !removable {
            let badge = NSTextField(labelWithString: localized("Новый", "New"))
            badge.font = .systemFont(ofSize: 12, weight: .medium)
            badge.textColor = KindleTheme.current.emphasis
            badge.sizeToFit()
            badge.frame.origin = NSPoint(x: row.bounds.width - badge.frame.width - 10,
                                         y: round((row.bounds.height - badge.frame.height) / 2))
            badge.autoresizingMask = .minXMargin
            pick.frame.size.width = badge.frame.minX - pick.frame.minX - 8
            pick.setAccessibilityLabel(description + ", " + badge.stringValue)
            row.addSubview(badge)
        }
        row.addSubview(pick)
        guard removable else { return row }
        let config = NSImage.SymbolConfiguration(pointSize: 10, weight: .medium)
            .applying(.init(hierarchicalColor: .secondaryLabelColor))
        let cross = NSButton(
            image: NSImage(systemSymbolName: "xmark", accessibilityDescription: nil)?.withSymbolConfiguration(config) ?? NSImage(),
            target: self, action: #selector(removeAddress(_:))
        )
        cross.frame = NSRect(x: row.bounds.width - Self.pickerInset - 13.5, y: 1, width: 27, height: 26)
        cross.autoresizingMask = .minXMargin
        cross.isBordered = false
        cross.contentTintColor = .secondaryLabelColor
        cross.identifier = NSUserInterfaceItemIdentifier(address)
        cross.toolTip = localized("Удалить \(address)", "Remove \(address)")
        cross.setAccessibilityLabel(localized("Удалить \(address)", "Remove \(address)"))
        row.addSubview(cross)
        return row
    }

    @objc private func chooseAddress(_ button: NSButton) {
        cancelTracking()
        if button.tag == 1, let selectGmail { selectGmail(button.title) } else { select(button.title) }
    }

    @objc private func removeAddress(_ button: NSButton) {
        guard let address = button.identifier?.rawValue else { return }
        cancelTracking()
        remove?(address)
    }

    @objc private func choose(_ item: NSMenuItem) {
        if item.tag == 1, let selectGmail { selectGmail(item.title) } else { select(item.title) }
    }
}
