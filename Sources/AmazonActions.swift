import AppKit

enum AmazonLinks {
    static let amazon = URL(string: "https://www.amazon.com/hz/mycd/preferences/myx#/home/settings")!
    static let help = URL(string: "https://digprjsurvey.amazon.com/csad/help/node/GX9XLEVV8G4DB28H")!
}

final class AmazonActions: NSView {
    let sender: String

    init(sender: String) {
        self.sender = sender
        super.init(frame: NSRect(x: 0, y: 0, width: 340, height: 68))
        let copy = NSButton(title: localized("Скопировать адрес", "Copy address"), target: self, action: #selector(copySender(_:)))
        let open = NSButton(title: localized("Открыть Amazon ↗", "Open Amazon ↗"), target: self, action: #selector(amazon))
        let help = PointingHandButton(title: localized("Ссылка не открывается?", "Link not working?"), target: self, action: #selector(region))
        help.isBordered = false
        help.contentTintColor = accent
        help.attributedTitle = settingsLink(help.title)
        help.setAccessibilityRole(.link)
        for (index, button) in [copy, open, help].enumerated() {
            button.frame = NSRect(x: index == 1 ? 170 : 0, y: index == 2 ? 0 : 32, width: index == 2 ? 340 : 170, height: 30)
            addSubview(button)
        }
    }

    required init?(coder: NSCoder) { nil }

    @objc private func copySender(_ button: NSButton) {
        NSPasteboard.general.clearContents()
        if NSPasteboard.general.setString(sender, forType: .string) {
            button.title = localized("Скопировано", "Copied")
        }
    }

    @objc private func amazon() { NSWorkspace.shared.open(AmazonLinks.amazon) }

    @objc private func region() {
        let alert = NSAlert()
        alert.messageText = localized("Открой Amazon своего региона", "Open your local Amazon site")
        alert.informativeText = "Manage Your Content and Devices → Preferences → Personal Document Settings" + " → Approved Personal Document Email List."
        alert.addButton(withTitle: localized("Назад", "Back"))
        alert.addButton(withTitle: localized("Инструкция Amazon ↗", "Amazon instructions ↗"))
        if alert.runModal() == .alertSecondButtonReturn { NSWorkspace.shared.open(AmazonLinks.help) }
    }
}

