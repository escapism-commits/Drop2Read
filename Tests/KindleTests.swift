import AppKit
import FinderSync
import Vision

private final class PickerProbe: NSObject {
    var count = 0
    @objc func clicked(_ sender: NSButton) { count += 1 }
}

private struct TestFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

private func expect(_ condition: Bool, _ message: String) throws {
    guard condition else { throw TestFailure(message: message) }
}

private func expectRejected(_ operation: () throws -> Void) throws {
    do {
        try operation()
    } catch {
        return
    }
    throw TestFailure(message: "Операция должна завершиться ошибкой")
}

private func makeFile(_ directory: URL, name: String, bytes: UInt64 = 1) throws -> URL {
    let url = directory.appendingPathComponent(name)
    guard FileManager.default.createFile(atPath: url.path, contents: nil) else {
        throw TestFailure(message: "Не удалось создать временный файл")
    }
    let file = try FileHandle(forWritingTo: url)
    defer { try? file.close() }
    try file.truncate(atOffset: bytes)
    return url
}

@main
@MainActor
struct KindleTests {
    private static func onboarding(_ directory: URL) throws {
        let saved = AppLanguage.current
        defer { AppLanguage.current = saved }
        for language in AppLanguage.allCases {
            AppLanguage.current = language
            let controller = KindleSettingsWindow(readers: KindleReaders(devices: []), senderAddress: "", closesMail: false)
            let base = controller.window!.frame.height
            controller.selectKindleAddress("reader@kindle.com")
            controller.selectSenderFromMail("test@example.com")
            try expect(controller.window!.frame.height == base, "Settings stay compact")
            var queue = SendQueue()
            let file = try makeFile(directory, name: language.rawValue + ".epub")
            _ = queue.enqueue(.init(urls: [file]), readers: KindleReaders(devices: []))
            var calls = 0
            controller.onResume = { files, reader, from in
                if files.urls == [file] && reader.address == "reader@kindle.com" && from == "test@example.com" { calls += 1 }
            }
            var decision: ((Bool) -> Void)?
            controller.confirmResume = { _, complete in decision = complete }
            controller.pause(queue.first!)
            try expect(calls == 0 && decision != nil, "Require confirmation")
            decision?(true)
            decision?(true)
            try expect(calls == 1 && controller.waiting == nil, "Resume once")
            controller.pause(queue.first!)
            decision?(false)
            try expect(calls == 1 && controller.waiting == nil, "Cancel pending")
            let suite = UUID().uuidString
            let store = UserDefaults(suiteName: suite)!
            defer { store.removePersistentDomain(forName: suite) }
            let progress = SetupProgress(store: store)
            progress.save(.ready)
            controller.beginSetup(progress)
            let last = KindleSettingsWindow.kindleRemovalAlert(for: "reader@kindle.com", last: true)
            try expect(last.informativeText.contains(localized("новый адрес", "another Kindle address")), "Explain last removal")
            controller.removeKindleAddress("reader@kindle.com")
            guard let win = controller.window, let form = addressForm(in: win.contentView!),
                  let field = form.subviews.compactMap({$0 as? NSTextField}).first(where: {$0.placeholderString == "name@kindle.com"}) else {
                throw TestFailure(message: "Missing recipient field")
            }
            try expect(field.stringValue.isEmpty && field.currentEditor() != nil, "Focus empty Kindle field after last removal")
            decision = nil
            controller.pause(queue.first!)
            try expect(controller.setupScreen == nil && progress.finished && decision == nil &&
                       form.subviews.compactMap({$0 as? NSTextField}).contains { $0.stringValue.contains(localized("продолжить отправку", "continue sending")) },
                       "Ask for an address without restarting setup")
            controller.selectKindleAddress("invalid")
            try expect(decision == nil && controller.waiting != nil, "Never send invalid drafts")
            controller.selectKindleAddress("reader@kindle.com")
            try expect(decision != nil && calls == 1, "Confirm before resuming after replacement")
            decision?(true)
            try expect(calls == 2 && controller.waiting == nil, "Sender preserved and selected files resumed once")
            controller.pause(queue.first!, permissionDenied: true)
            try expect(controller.setupScreen?.page == .sender && controller.setupScreen?.permissionDenied == true, "Permission recovery")
        }
    }

    private static func senderContinue(_ directory: URL) throws {
        let fixture = directory.appendingPathComponent("mock accounts.scpt")
        for (body, expected): (String, [String]) in [("return {}", []), ("return {\"a@example.org\", \"b@example.org\"}", ["a@example.org", "b@example.org"]), ("error number -1743", [])] {
            let compile = Process()
            compile.executableURL = URL(fileURLWithPath: "/usr/bin/osacompile")
            compile.arguments = ["-o", fixture.path, "-e", "on mailAccounts()\n\(body)\nend mailAccounts"]
            try compile.run()
            compile.waitUntilExit()
            try expect(compile.terminationStatus == 0, "Compile account fixture")
            var result: [String]?
            var failure: Int?
            Task { @MainActor in
                do { result = try await MailAutomation.pickerAddresses(scriptURL: fixture) }
                catch { failure = (error as? MailAutomation.Failure)?.code ?? -1 }
            }
            let deadline = Date().addingTimeInterval(5)
            while result == nil && failure == nil && Date() < deadline {
                RunLoop.current.run(until: Date().addingTimeInterval(0.01))
            }
            try expect(body.hasPrefix("error") ? failure == -1743 : result == expected, "Background Mail lookup: " + body + " failure " + String(describing: failure))
        }
        let saved = AppLanguage.current
        defer { AppLanguage.current = saved }
        for language in AppLanguage.allCases {
            AppLanguage.current = language
            let suite = UUID().uuidString
            let store = UserDefaults(suiteName: suite)!
            defer { store.removePersistentDomain(forName: suite) }
            let progress = SetupProgress(store: store)
            let reader = KindleReader(name: "Kindle", address: "device@kindle.com")
            let sender = "reader@example.com"
            var menu: AddressMenu?
            var loads = 0
            func make(_ address: String) -> KindleSettingsWindow {
                progress.save(.sender)
                let c = KindleSettingsWindow(readers: .init(devices: [reader], defaultID: reader.id),
                                             senderAddress: address, closesMail: false)
                c.loadAccounts = { loads += 1; return [sender] }
                c.presentSetupSenderMenu = { presented, _, _ in menu = presented }
                c.beginSetup(progress)
                return c
            }
            let c = make("")
            defer { c.close() }
            guard let screen = c.setupScreen, let picker = screen.picker else { throw TestFailure(message: "Missing picker") }
            let frame = screen.primary.frame
            let next = localized("Продолжить", "Continue")
            func check(_ enabled: Bool, _ title: String) throws {
                try expect(!screen.primary.isHidden && screen.primary.frame == frame &&
                           screen.primary.isEnabled == enabled && screen.primary.title == title &&
                           screen.stepLabel.frame.maxX + 16 == frame.minX, "Stable sender button: " + title)
            }
            func finishLoad(_ view: SetupScreen) throws {
                let deadline = Date().addingTimeInterval(2)
                repeat { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
                while view.picker?.progress.isHidden == false && Date() < deadline
                try expect(view.picker?.isEnabled == true && view.picker?.progress.isHidden == true, "Account lookup finished")
            }
            try check(false, next)
            if let enter = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                            windowNumber: c.window!.windowNumber, context: nil,
                                            characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36) {
                _ = screen.performKeyEquivalent(with: enter)
            }
            screen.primary.performClick(nil)
            screen.advance?()
            try expect(picker.isEnabled && c.setupScreen === screen && loads == 0, "Disabled action cannot advance or load")
            c.loadAccounts = { [] }
            screen.choose?()
            try expect(!picker.progress.isHidden && picker.chevron.isHidden && !picker.isEnabled &&
                       picker.progress.frame == picker.chevron.frame && picker.progress.isIndeterminate &&
                       picker.caption.stringValue == localized("Загружаем адреса…", "Loading addresses…"),
                       "Progress replaces the chevron while waiting")
            try check(false, next)
            screen.advance?()
            try finishLoad(screen)
            try check(false, next)
            guard let emptyMenu = menu, let first = emptyMenu.items.first,
                  let hint = first.view?.subviews.first as? NSTextField else {
                throw TestFailure(message: "Missing empty sender row")
            }
            try expect(!first.isEnabled && first.action == nil && hint.frame.minX == picker.caption.frame.minX &&
                       hint.stringValue == localized("Доступных адресов не найдено", "No addresses available") &&
                       hint.textColor == .secondaryLabelColor && emptyMenu.items.count == 3 &&
                       emptyMenu.items[1].isSeparatorItem && emptyMenu.items[2].title == AddressMenu.addSenderTitle &&
                       !picker.chevron.isHidden && picker.progress.isHidden && screen.message.stringValue.isEmpty,
                       "Empty sender list shows a disabled row and an add command")
            try expect(MailAutomation.shouldRetryAccounts([], sender: nil, attempts: 1) &&
                       !MailAutomation.shouldRetryAccounts([], sender: nil, attempts: 2) &&
                       !MailAutomation.shouldRetryAccounts([sender], sender: nil, attempts: 1) &&
                       MailAutomation.shouldRetryAccounts([], sender: sender, attempts: 2) &&
                       !MailAutomation.shouldRetryAccounts([sender.uppercased()], sender: sender, attempts: 2),
                       "Only one retry for an empty picker, keep waiting for the actual sender when sending")
            let mailAlert = KindleInterface.mailSetupAlert()
            try expect(mailAlert.informativeText.hasSuffix(localized(
                "Почта → Добавить учётную запись…\n\nЗатем вернись в Drop2Read.",
                "Mail → Add Account…\n\nThen return to Drop2Read.")) &&
                mailAlert.buttons.map(\.title) == [localized("Открыть «Почту»", "Open Mail"), localized("Отмена", "Cancel")],
                "Mail setup explains the fallback menu and returning to Drop2Read")
            var addRequested = false
            c.openExternalURL = { _ in false }
            c.explainMailSetup = { addRequested = true; return false }
            emptyMenu.performActionForItem(at: 2)
            try expect(addRequested, "Add can be cancelled")
            try check(false, next)
            addRequested = false
            c.explainMailSetup = { addRequested = true; return true }
            var destinations = [URL]()
            c.openExternalURL = { url in destinations.append(url); return true }
            emptyMenu.performActionForItem(at: 2)
            try expect(addRequested, "Show the Mail instructions even when there are no senders")
            try expect(destinations.count == 1 && destinations.first?.isFileURL == true &&
                       destinations.first?.lastPathComponent == "Mail.app", "Empty picker opens Mail directly")
            try expect(c.mailRefreshLimit == .seconds(10), "Maximum Mail wait")
            c.mailRefreshInterval = .milliseconds(10)
            var attempts = 0
            c.loadAccounts = {
                attempts += 1
                return attempts == 1 ? [] : [sender]
            }
            c.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
            try expect(picker.isEnabled && !picker.chevron.isHidden && picker.progress.frame.maxX < picker.chevron.frame.minX,
                       "Spinner and menu remain available during polling")
            menu = nil
            screen.choose?()
            try expect(menu?.items.map(\.title) == [AddressMenu.addSenderTitle] && !picker.progress.isHidden,
                       "An empty refresh gives immediate access to Add without declaring the list empty")
            try expect(!picker.progress.isHidden && picker.caption.stringValue == localized("Загружаем адреса…", "Loading addresses…") &&
                       screen.message.stringValue.contains(localized("автоматически", "automatically")) &&
                       screen.message.cell!.cellSize(forBounds: screen.message.bounds).height <= screen.message.bounds.height,
                       "Keep the loading spinner and visible explanation while waiting for Mail")
            try finishLoad(screen)
            let badge = localized("Новый", "New")
            try expect(attempts == 2 && menu?.items.first?.title == sender && !picker.chevron.isHidden && picker.progress.isHidden &&
                       screen.message.stringValue.isEmpty && picker.verifiedAddress == nil &&
                       menu?.items.first?.view?.subviews.contains { ($0 as? NSTextField)?.stringValue == badge } == true,
                       "Stop immediately on a new address, label it and wait for selection")
            try check(false, next)
            menu?.performActionForItem(at: 2)
            menu = nil
            c.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
            screen.choose?()
            try expect(menu?.items.first?.title == sender, "Show known senders immediately during refresh")
            addRequested = false
            c.explainMailSetup = { addRequested = true; return false }
            menu?.performActionForItem(at: 2)
            try expect(addRequested && picker.progress.isHidden && screen.message.stringValue.isEmpty,
                       "Reopen instructions without waiting, stop checking and allow cancellation")
            c.explainMailSetup = { true }
            menu?.performActionForItem(at: 2)
            menu = nil
            c.mailRefreshLimit = .milliseconds(60)
            c.loadAccounts = { [sender.uppercased()] }
            c.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
            try finishLoad(screen)
            try check(true, localized("Обновить список", "Refresh list"))
            try expect(menu == nil && picker.progress.isHidden && screen.message.textColor == .secondaryLabelColor &&
                       screen.message.stringValue.contains(localized("Проверь, включена", "Check that Mail")) &&
                       screen.message.cell!.cellSize(forBounds: screen.message.bounds).height <= screen.message.bounds.height,
                       "Show the account hint only after timeout")
            guard let accountsLink = screen.internetAccountsLink else { throw TestFailure(message: "Missing accounts link") }
            try expect(accountsLink.frame.maxX <= picker.frame.maxX && accountsLink.frame.maxY < picker.frame.minY &&
                       accountsLink.accessibilityRole() == .link &&
                       screen.hitTest(NSPoint(x: accountsLink.frame.midX, y: accountsLink.frame.midY)) === accountsLink,
                       "Internet Accounts link fits and is clickable")
            accountsLink.performClick(nil)
            try expect(destinations.last?.absoluteString == "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension",
                       "Open Internet Accounts directly")
            let missingHint = screen.message.stringValue
            returnToSetup(c)
            try expect(!picker.progress.isHidden && screen.internetAccountsLink == nil, "Refresh after returning from Internet Accounts")
            try finishLoad(screen)
            try expect(screen.message.stringValue == missingHint && screen.internetAccountsLink != nil, "Restore hint on timeout")
            returnToSetup(c)
            try expect(picker.progress.isHidden, "Ordinary focus changes do not restart polling")
            c.openExternalURL = { _ in false }
            screen.internetAccountsLink?.performClick(nil)
            returnToSetup(c)
            try expect(picker.progress.isHidden && screen.message.stringValue == missingHint, "No refresh when Settings could not open")
            screen.choose?()
            try expect(screen.message.stringValue == missingHint, "Opening the list keeps the restart hint")
            try finishLoad(screen)
            try expect(screen.message.stringValue == missingHint && menu != nil, "Unchanged list keeps the hint")
            screen.advance?()
            try expect(screen.message.stringValue == missingHint, "Keep hint while refreshing")
            try finishLoad(screen)
            try check(true, localized("Обновить список", "Refresh list"))
            try expect(screen.message.stringValue == missingHint, "Manual refresh without a new sender keeps hint")
            c.loadAccounts = { [sender, "new@example.org"] }
            screen.advance?()
            try finishLoad(screen)
            try expect(menu?.items[1].title == "new@example.org" && menu?.items[1].view?.subviews.contains {
                ($0 as? NSTextField)?.stringValue == badge
            } == true && screen.message.stringValue.isEmpty && screen.internetAccountsLink == nil, "Manual refresh marks only new senders")
            try check(false, next)
            c.loadAccounts = { throw MailAutomation.Failure(code: -600, details: "offline") }
            screen.choose?()
            try finishLoad(screen)
            try check(true, localized("Повторить", "Retry"))
            try expect(picker.progress.isHidden && !picker.chevron.isHidden, "Stop animation after failure")
            c.loadAccounts = { throw MailAutomation.Failure(code: -1743, details: "permission") }
            screen.advance?()
            try check(false, next)
            try finishLoad(screen)
            try check(true, localized("Автоматизация ↗", "Automation ↗"))
            var permissionRequested = false
            c.openExternalURL = { _ in permissionRequested = true; return true }
            screen.advance?()
            try expect(permissionRequested, "Permission action available")
            c.loadAccounts = { [sender] }
            c.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
            try finishLoad(screen)
            try check(false, next)
            menu?.performActionForItem(at: 0)
            try check(true, next)
            try expect(c.setupScreen === screen && picker.verifiedAddress == sender, "Selection waits for Continue")
            screen.choose?()
            try check(false, next)
            try finishLoad(screen)
            try check(true, next)
            c.openExternalURL = { _ in true }
            menu?.performActionForItem(at: 2)
            c.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
            try finishLoad(screen)
            screen.choose?()
            try finishLoad(screen)
            screen.advance?()
            try finishLoad(screen)
            try expect(c.setupScreen === screen && screen.message.stringValue == missingHint, "Refresh cannot advance with an old selection")
            menu?.performActionForItem(at: 0)
            try expect(screen.message.stringValue.isEmpty && screen.internetAccountsLink == nil, "Choosing an existing sender clears the restart hint")
            try check(true, next)
            menu?.performActionForItem(at: 2)
            returnToSetup(c)
            try finishLoad(screen)
            guard let retryLink = screen.internetAccountsLink else { throw TestFailure(message: "Missing retry link") }
            retryLink.performClick(nil)
            c.mailRefreshLimit = .seconds(1)
            var settingsChecks = 0
            c.loadAccounts = {
                settingsChecks += 1
                return settingsChecks == 1 ? [sender] : [sender, "extra@example.org"]
            }
            c.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
            try finishLoad(screen)
            try expect(settingsChecks == 2 && screen.internetAccountsLink == nil && screen.message.stringValue.isEmpty,
                       "Stop polling when Internet Accounts exposes the new sender")
            try expect(c.setupScreen === screen && picker.verifiedAddress == sender &&
                       menu?.items.first?.state == .on && menu?.items[1].state == .off,
                       "Do not replace an existing sender or advance when another mailbox appears")
            menu?.performActionForItem(at: 0)
            c.loadAccounts = { ["other@example.com"] }
            screen.choose?()
            try finishLoad(screen)
            try check(false, next)
            screen.advance?()
            try expect(c.setupScreen === screen && picker.isEnabled, "Unavailable saved sender cannot advance")
            let restored = make(sender)
            defer { restored.close() }
            guard let previous = restored.setupScreen else { throw TestFailure(message: "Missing sender review") }
            try expect(previous.primary.isEnabled, "Saved address can be verified")
            previous.advance?()
            try expect(!previous.primary.isHidden && !previous.primary.isEnabled, "Disabled during verification")
            try finishLoad(previous)
            try expect(restored.setupScreen?.page == .amazon && loads == 1, "Verified saved sender proceeds")
        }
    }

    private static func setupFlow(_ directory: URL) throws {
        let app = directory.appendingPathComponent("Drop2Read.app")
        let path = "Contents/PlugIns/KindleFinder.appex/Contents/MacOS/KindleFinder"
        try expect(KindleSettingsWindow.matchesFinder(app.appendingPathComponent(path), in: app) &&
                   !KindleSettingsWindow.matchesFinder(directory.appendingPathComponent("Old.app/" + path), in: app) &&
                   !KindleSettingsWindow.matchesFinder(nil, in: app), "Only the installed extension can unlock Finder setup")
        let suite = UUID().uuidString
        let store = UserDefaults(suiteName: suite)!
        let progress = SetupProgress(store: store)
        let language = AppLanguage.current
        defer { store.removePersistentDomain(forName: suite); AppLanguage.current = language }
        for locale in AppLanguage.allCases {
            store.removePersistentDomain(forName: suite)
            AppLanguage.current = locale
            let controller = KindleSettingsWindow(readers: .init(devices: []), senderAddress: "", closesMail: false)
            var opened = 0
            controller.manageFinder = { opened += 1 }
            var readers = KindleReaders(devices: [])
            controller.onSaveReaders = { readers = $0 }
            let settingsSize = controller.window?.contentView?.bounds.size
            let settingsHeader: CGFloat = 121
            controller.beginSetup(progress)
            try expect(controller.setupScreen?.page == .kindle, "Setup starts with Kindle")
            for page in SetupPage.standardSteps + [.ready] {
                let screen = SetupScreen(page: page, address: "", sender: "")
                try expect(screen.bounds.width == settingsSize?.width && screen.subviews.first?.frame.height == settingsHeader, "Stable width and header")
                let labels = screen.subviews.compactMap { $0 as? NSTextField }
                guard let header = screen.subviews.first as? HeaderBackground,
                      let language = screen.subviews.compactMap({ $0 as? LanguagePicker }).first,
                      let brand = labels.first(where: { $0.stringValue == "Drop2Read" }),
                      let subtitle = labels.first(where: { $0.stringValue == localized("Мастер настройки", "Setup Wizard") }),
                      let stepTitle = labels.first(where: { $0.stringValue == page.title })
                else { throw TestFailure(message: "Missing setup header") }
                try expect(screen.hitTest(NSPoint(x: 85, y: brand.frame.midY)) === header &&
                           screen.hitTest(NSPoint(x: 85, y: subtitle.frame.midY)) === (page == .ready ? screen.primary as NSView : header) &&
                           screen.hitTest(NSPoint(x: language.frame.midX, y: language.frame.midY)) === language,
                           "Title and subtitle allow dragging, language picker remains clickable")
                try expect(brand.font == HeaderBackground.brandFont && brand.font?.pointSize == 36 &&
                           brand.font != NSFont.systemFont(ofSize: 36, weight: .medium) &&
                           brand.intrinsicContentSize.width <= brand.frame.width &&
                           brand.intrinsicContentSize.height <= brand.frame.height && subtitle.font?.pointSize == 14 && subtitle.textColor != accent && !subtitle.isSelectable &&
                           header.frame.contains(brand.frame) && header.frame.contains(subtitle.frame) && subtitle.isHidden == (page == .ready) &&
                           brand.frame.minY - subtitle.frame.maxY == 3 && header.frame.minY - stepTitle.frame.maxY == (page == .ready ? (locale == .russian ? 37 : 38) : 24),
                           "Brand and subtitle above step title")
                try expect(stepTitle.font?.pointSize == 24 && stepTitle.textColor == brand.textColor, "24 pt step heading in brand color")
                if page == .kindle {
                    let button = screen.primary
                    for value in ["", "test@kindle.com", "   "] {
                        screen.address.stringValue = value
                        screen.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: screen.address))
                        if value.contains("@") {
                            try expect(button.isEnabled && button.fillColor == KindleTheme.current.strong &&
                                       button.captionColor == .white, "Active button has white text on dark green")
                        } else {
                            try expect(!button.isEnabled, "Empty address disables Continue")
                            for color in [button.fillColor, button.captionColor] {
                                guard let rgb = color.usingColorSpace(.sRGB) else { throw TestFailure(message: "Missing button color") }
                                try expect(abs(rgb.redComponent - rgb.greenComponent) < 0.001 &&
                                           abs(rgb.greenComponent - rgb.blueComponent) < 0.001, "Disabled button stays neutral")
                            }
                        }
                    }
                }
                try expect(language.frame.maxX == screen.bounds.width - 28 &&
                           language.frame.maxY == screen.bounds.height - 43 &&
                           header.languageFrame == language.frame.offsetBy(dx: 0, dy: -header.frame.minY),
                           "Language control aligned to brand")
                let covered = HeaderBackground.sparks.filter { header.languageFrame.contains(NSPoint(x: $0.x, y: 121 - $0.y)) }
                try expect(covered.count == 1 && covered.first?.x == 411, "Only one star behind language picker")
                let rows = labels.filter { $0.identifier?.rawValue == "SetupInstruction" }
                let links = screen.subviews.compactMap { $0 as? NSButton }.filter { $0 !== screen.primary && $0 !== screen.picker && $0 !== screen.copyButton }
                for link in links {
                    let style = link.attributedTitle
                    let color = style.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
                    let font = style.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
                    try expect(color?.usingColorSpace(.sRGB) == accent.usingColorSpace(.sRGB) &&
                               font == NSFont.systemFont(ofSize: 14), "Settings link style: \(link.title)")
                }
                if page == .amazon {
                    guard let link = links.first(where: { $0.title == "Personal Document Settings ↗" }),
                          let prefix = rows.first else { throw TestFailure(message: "Missing inline Amazon link") }
                    var destination: URL?
                    screen.open = { destination = $0 }
                    try expect(link.attributedTitle.attribute(.underlineStyle, at: 0, effectiveRange: nil) != nil &&
                               link.attributedTitle.attribute(.underlineStyle, at: link.attributedTitle.length - 1, effectiveRange: nil) == nil,
                               "Only Amazon link text is underlined")
                    link.performClick(nil)
                    try expect(destination == AmazonLinks.amazon && link.frame.minX == prefix.frame.maxX &&
                               link.frame.maxX <= 460 && link.frame.minY > rows[1].frame.maxY,
                               "Open Amazon directly from first instruction")
                    try expect(links.filter { $0.accessibilityRole() == .link }.count == 1,
                               "Only Personal Document Settings is a link on this step")
                    let board = NSPasteboard.withUniqueName()
                    defer { board.releaseGlobally() }
                    try expect(screen.copyButton?.isEnabled == false, "Cannot copy an empty address")
                    for email in ["reader.name@example.com", "reader@example.com", "first.last+kindle@example.com",
                                  String(repeating: "long", count: 15) + "@example.com",
                                  String(repeating: "w", count: 62) + "@mail.example.com"] {
                        let amazon = SetupScreen(page: .amazon, address: "device@kindle.com", sender: email)
                        amazon.copyPasteboard = board
                        let steps = amazon.subviews.compactMap { $0 as? NSTextField }.filter { $0.identifier?.rawValue == "SetupInstruction" }
                        guard let copy = amazon.copyButton, steps.count == 3 else { throw TestFailure(message: "Missing sender below instruction") }
                        let row = steps[1]
                        let expected = localized("Проверь, есть ли этот электронный адрес в списке Approved Personal Document Email List. \(email)",
                                                 "Check whether this email address is on the Approved Personal Document Email List. \(email)")
                        try expect(amazon.outline.superview == nil && amazon.address.superview == nil &&
                                   row.stringValue.replacingOccurrences(of: "\n", with: "").contains(email) &&
                                   row.accessibilityLabel()?.replacingOccurrences(of: "\n", with: " ") == expected &&
                                   copy.frame.maxX <= row.frame.maxX && copy.frame.minY > steps[2].frame.maxY &&
                                   row.frame.minY <= copy.frame.midY && copy.frame.midY <= row.frame.maxY &&
                                   steps[2].frame.minY - amazon.primary.frame.maxY == 40 &&
                                   copy.title.isEmpty && copy.image != nil && copy.accessibilityLabel() == localized("Скопировать адрес", "Copy address"),
                                   "Complete sender below instruction and copy button without field")
                        let content = row.attributedStringValue
                        guard let chip = amazon.subviews.first(where: { $0.identifier?.rawValue == "SenderHighlight" }),
                              let font = content.attribute(.font, at: (content.string as NSString).range(of: String(email.prefix(4))).location, effectiveRange: nil) as? NSFont else {
                            throw TestFailure(message: "Missing sender highlight or font")
                        }
                        try expect(chip.frame.insetBy(dx: 0, dy: -3).contains(copy.frame) &&
                                   chip.frame.maxX <= row.frame.maxX && chip.frame.minY > steps[2].frame.maxY &&
                                   font == NSFont.systemFont(ofSize: 14, weight: .regular) && chip.frame.height >= 26,
                                   "Shared address and copy highlight retains proportional type")
                        let displayLines = content.string.components(separatedBy: "\n")
                        try expect(displayLines.count >= 3 && displayLines[1] == "Approved Personal Document Email List." &&
                                   displayLines.dropFirst(2).joined() == email && chip.frame.minX == row.frame.minX + 2 &&
                                   chip.frame.maxY < row.frame.maxY - 36 && chip.frame.maxX <= row.frame.maxX - 2,
                                   "Sender starts below two normally spaced lines, aligned with the instruction")
                        let lastPart = displayLines.last! as NSString
                        let trailing = chip.frame.minX + 9 + lastPart.size(withAttributes: [.font: font]).width
                        try expect(abs(copy.frame.minX - trailing - 4) < 2 &&
                                   abs(copy.frame.midY - row.frame.minY - 8.5) < 1 &&
                                   (displayLines.count > 3 || chip.frame.maxX == copy.frame.maxX + 4) &&
                                   row.frame.height == CGFloat(19 * displayLines.count - 2 + 8),
                                   "Compact copy button follows the last line with a single gap above the address")
                        copy.performClick(nil)
                        try expect(board.string(forType: .string) == email && copy.accessibilityLabel() == localized("Скопировано", "Copied"),
                                   "Copy only the complete sender address and confirm")
                    }
                }
                let step = screen.stepLabel
                let bar = screen.progressBar
                screen.setStepVisible(false)
                try expect(screen.primary.alphaValue == 0 && screen.subviews.first?.alphaValue == 1 &&
                           (bar?.alphaValue ?? 1) == 1, "Keep header while resizing")
                screen.setStepVisible(true)
                try expect(screen.primary.alphaValue == 1, "Reveal step after resize")
                let art = screen.subviews.filter { $0.identifier?.rawValue == "CompletionArt" }
                try expect(art.count == (page == .ready ? 1 : 0), "Only completion has an illustration")
                if page == .ready {
                    try expect(screen.accessibilityLabel() == localized("Настройка завершена", "Setup complete") &&
                               stepTitle.stringValue == screen.accessibilityLabel() && stepTitle.alignment == .center && stepTitle.frame.midX == screen.bounds.midX &&
                               stepTitle.frame.minY > art[0].frame.maxY, "Consistent final heading")
                    try expect(bar == nil && step.superview == nil && step.stringValue.isEmpty, "Completion has no progress indicator")
                    try expect(rows.isEmpty && labels.contains {
                        $0.stringValue == localized("Отправь первую книгу", "Send your first book") &&
                        $0.alignment == .center && $0.frame.midX == screen.bounds.midX &&
                        $0.frame.maxY < art[0].frame.minY && $0.intrinsicContentSize.width <= $0.frame.width
                    }, "Completion title without numbered tasks")
                    try expect(header.frame.contains(screen.primary.frame) &&
                               screen.primary.frame.maxY < language.frame.minY &&
                               art.first?.frame.midX == screen.bounds.midX &&
                               labels.contains { $0.stringValue.contains(localized("файлы", "files")) && $0.stringValue.contains(locale.finderCommand) } &&
                               !labels.contains { $0.frame.intersects(art[0].frame) } &&
                               labels.contains { $0.stringValue.contains(locale.finderCommand) && $0.frame.maxY < screen.primary.frame.minY }, "Finder command below header link")
                    let caption = screen.primary.attributedTitle
                    try expect(screen.primary.accessibilityRole() == .link && !screen.primary.isBordered, "Borderless final link")
                    try expect(screen.primary.accessibilityLabel() == screen.primary.title, "Accessible link label")
                    let attributes = caption.attributes(at: 0, effectiveRange: nil)
                    try expect(attributes[.font] as? NSFont == NSFont.systemFont(ofSize: 14) &&
                               (attributes[.foregroundColor] as? NSColor)?.usingColorSpace(.sRGB) == accent.usingColorSpace(.sRGB) &&
                               (attributes[.underlineStyle] as? Int) == NSUnderlineStyle.single.rawValue, "Match settings links")
                    guard let instruction = labels.first(where: { $0.stringValue.contains(locale.finderCommand) }) else {
                        throw TestFailure(message: "Missing completion instructions")
                    }
                    let sentence = localized("Выдели файлы в Finder, нажми на них правой кнопкой мыши и выбери «Отправить в Kindle».",
                                             "Select the files in Finder, right-click them, and choose “Send to Kindle”.")
                    let command = (instruction.stringValue as NSString).range(of: locale.finderCommand)
                    try expect(instruction.stringValue.replacingOccurrences(of: "\n", with: " ") == sentence &&
                               instruction.attributedStringValue.attribute(.font, at: command.location, effectiveRange: nil) as? NSFont == .systemFont(ofSize: 14, weight: .semibold),
                               "One sentence with the Finder command emphasized")
                    try expect(instruction.cell!.cellSize(forBounds: instruction.bounds).height <= instruction.frame.height &&
                               instruction.frame.minY - KindleSettingsWindow.Layout.footerHeight == (locale == .russian ? 37 : 36) &&
                               stepTitle.frame.minY - art[0].frame.maxY == 26, "Compact final layout without clipping")
                    try expect(links.isEmpty && screen.primary.title == localized("Открыть настройки", "Open settings") &&
                               caption.size().width + 4 <= screen.primary.frame.width && screen.primary.frame.midY == subtitle.frame.midY &&
                               screen.primary.frame.minX == subtitle.frame.minX && screen.primary.frame.maxX < language.frame.minX,
                               "One underlined Settings link in the header, aligned in both languages")
                    var action = false
                    screen.advance = { action = true }
                    screen.primary.performClick(nil)
                    try expect(action, "Finish invokes primary action")
                    continue
                }
                try expect(screen.primary.accessibilityRole() != .link, "Numbered steps keep primary buttons")
                let index = page.rawValue + 1
                try expect(step.stringValue == localized("Шаг \(index) из 4", "Step \(index) of 4") &&
                           abs(step.frame.midY - screen.primary.frame.midY) <= 0.5, "Localized step counter")
                if page == .sender {
                    let empty = SetupScreen(page: .kindle, address: "", sender: "")
                    try expect(!screen.primary.isHidden && !screen.primary.isEnabled &&
                               screen.primary.fillColor.usingColorSpace(.sRGB) == empty.primary.fillColor.usingColorSpace(.sRGB) &&
                               screen.primary.captionColor.usingColorSpace(.sRGB) == empty.primary.captionColor.usingColorSpace(.sRGB),
                               "Visible disabled Continue matches first step")
                }
                try expect(step.frame.maxX + 16 == screen.primary.frame.minX && links.allSatisfy { !$0.frame.intersects(step.frame) }, "Step beside primary")
                guard let bar else { throw TestFailure(message: "Missing progress") }
                try expect(bar.count == 4 && bar.frame.minX == 28 && bar.frame.maxX == 460 &&
                           bar.progress == CGFloat(index), "Four segments matching current step")
                try expect(header.frame.minY - bar.frame.minY == 74 &&
                           bar.segmentColor(at: index - 1).usingColorSpace(.sRGB) == accent.usingColorSpace(.sRGB) &&
                           (0..<(index - 1)).allSatisfy { bar.segmentColor(at: $0) == KindleTheme.current.swatch },
                           "Raised progress bar with light completed segments")
                let from: CGFloat = index == 1 ? 2 : CGFloat(index - 1)
                bar.transition(from: from, reduceMotion: false)
                try expect(bar.progress == from, "No flash of the destination")
                bar.update(elapsed: 0.18)
                try expect(bar.progress == (from + CGFloat(index)) / 2, "Smooth forward and reverse fill")
                let fading = bar.segmentColor(at: Int(min(from, CGFloat(index))) - 1).usingColorSpace(.sRGB)
                try expect(fading != accent.usingColorSpace(.sRGB) && fading != KindleTheme.current.swatch.usingColorSpace(.sRGB),
                           "Completed color interpolates in both directions")
                bar.update(elapsed: 0.36)
                try expect(bar.progress == CGFloat(index), "Reach destination")
                bar.transition(from: from, reduceMotion: true)
                try expect(bar.progress == CGFloat(index), "Respect reduced motion")
                guard let title = labels.first(where: { $0.stringValue == page.title }),
                      let last = rows.last else { throw TestFailure(message: "Missing setup labels") }
                if locale == .russian && page == .kindle {
                    try expect(title.stringValue == "Введи адрес своего Kindle" &&
                               rows.first?.stringValue == "На Kindle открой Все настройки → Ваша учётная запись." &&
                               last.stringValue == "В разделе «Адрес электронной почты Kindle» найди\nадрес с окончанием @kindle.com и введи его ниже." &&
                               rows[0].frame.height <= 20 && last.frame.height <= 40,
                               "Путь Kindle помещается в одну строку, пояснение — в две")
                }
                if page == .kindle {
                    try expect(last.stringValue.contains(localized("Адрес электронной почты Kindle", "Send to Kindle Email")),
                               "Kindle email section on step one")
                }
                let notices = screen.subviews.filter { $0.identifier?.rawValue == "AmazonNotice" }
                var instructions = rows.map { $0.frame }
                if page == .amazon {
                    guard notices.count == 1, let notice = notices.first, rows.count == 3,
                          let advice = notice.subviews.compactMap({ $0 as? NSTextField }).first else {
                        throw TestFailure(message: "Expected one Amazon notice and three numbered rows")
                    }
                    try expect(notice.subviews.count == 1 && advice.frame.minX == 10 &&
                               advice.frame.maxX == notice.bounds.maxX - 10, "Full-width hint with no icon column")
                    guard let panel = notice.bitmapImageRepForCachingDisplay(in: notice.bounds) else {
                        throw TestFailure(message: "Missing Amazon hint image")
                    }
                    notice.cacheDisplay(in: notice.bounds, to: panel)
                    let sage = KindleTheme.current.panelBackground.usingColorSpace(.sRGB)!
                    guard let fill = panel.colorAt(x: panel.pixelsWide / 2, y: 4)?.usingColorSpace(.sRGB) else {
                        throw TestFailure(message: "Missing Amazon hint background")
                    }
                    try expect(abs(fill.redComponent - sage.redComponent) < 0.01 &&
                               abs(fill.greenComponent - sage.greenComponent) < 0.01 &&
                               abs(fill.blueComponent - sage.blueComponent) < 0.01, "Guide and Amazon hint share a background")
                    let needed = advice.cell!.cellSize(forBounds: advice.bounds).height
                    let expectedHint = localized(
                        "Раздел также можно открыть вручную: Manage Your Content and Devices → Preferences. Если страница пустая, открой ссылку, указанную рядом с почтой Kindle на читалке (шаг 1).",
                        "You can also open this section manually: Manage Your Content and Devices → Preferences. If the page is blank, open the link shown next to your Kindle email on the device (step 1).")
                    let hint = advice.attributedStringValue
                    let lines = hint.string.components(separatedBy: "\n")
                    var fullSize = true
                    hint.enumerateAttribute(.font, in: NSRange(location: 0, length: hint.length)) { font, _, _ in
                        if (font as? NSFont)?.pointSize != 14 { fullSize = false }
                    }
                    var uniformSpacing = true
                    hint.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: hint.length)) { value, _, _ in
                        let style = value as? NSParagraphStyle
                        if style?.lineSpacing != 2 || style?.paragraphSpacing != 0 || style?.paragraphSpacingBefore != 0 {
                            uniformSpacing = false
                        }
                    }
                    try expect(lines.joined(separator: " ") == expectedHint && fullSize && uniformSpacing &&
                               notice.frame.height == 96 && advice.frame.minY == 11 && notice.bounds.maxY - advice.frame.maxY == 9 &&
                               advice.bounds.height - needed <= 3 &&
                               lines.count == 4 && lines[0].hasSuffix(":") && lines[1] == "Manage Your Content and Devices → Preferences." &&
                               !notice.subviews.contains { $0 is NSButton } &&
                               needed > 70 && needed <= advice.bounds.height &&
                               notice.frame.minX == rows[1].frame.minX + 2 && notice.frame.maxX == rows[1].frame.maxX - 2 &&
                               notice.frame.maxX == screen.primary.frame.maxX &&
                               rows[1].stringValue.contains("Approved Personal Document Email List") &&
                               rows[2].stringValue.replacingOccurrences(of: "\n", with: " ") == localized(
                                   "Если нет, нажми Add a new e-mail address, вставь адрес и нажми Add Address.",
                                   "If not, click Add a new e-mail address, paste the address and click Add Address."), "Region notice before address checks")
                    let pathIndex = (hint.string as NSString).range(of: lines[1]).location
                    let point = NSPoint(x: advice.frame.midX, y: advice.frame.midY)
                    try expect(!advice.isEditable && !advice.isSelectable && !advice.acceptsFirstResponder &&
                               advice.hitTest(point) == nil && notice.hitTest(point) !== advice,
                               "Amazon advice must never start field editing")
                    let original = NSAttributedString(attributedString: hint)
                    advice.performClick(nil)
                    try expect(advice.attributedStringValue.isEqual(to: original) &&
                               hint.attribute(.font, at: pathIndex, effectiveRange: nil) as? NSFont == .systemFont(ofSize: 14, weight: .medium) &&
                               hint.attribute(.font, at: 0, effectiveRange: nil) as? NSFont == .systemFont(ofSize: 14),
                               "Only the Amazon path keeps its emphasis after a click")
                    instructions.insert(notice.frame, at: 1)
                } else {
                    try expect(notices.isEmpty, "Amazon notice only on approval step")
                }
                let top = rows[0].frame.maxY + 2
                try expect(screen.bounds.height - top == settingsHeader + 108 && bar.frame.maxY < title.frame.minY && top < bar.frame.minY, "Progress between heading and instructions")
                try expect(zip(instructions, instructions.dropFirst()).allSatisfy { $0.minY - $1.maxY == 16 },
                           "16 pt between rows, including the notice between items 1 and 2")
                try expect(screen.primary.frame.minY == KindleSettingsWindow.Layout.actionY && links.allSatisfy { $0.frame.minY >= KindleSettingsWindow.Layout.actionY }, "Bottom action margin")
                let emphasized = page.instructions.flatMap { line in
                    line.components(separatedBy: "*").enumerated().compactMap { $0.offset % 2 == 1 ? $0.element : nil }
                }
                let targets: [String]
                switch page {
                case .kindle: targets = [localized("Все настройки", "All Settings"), localized("Ваша учётная запись", "Your Account")]
                case .sender:
                    targets = [localized("Добавить адрес отправителя", "Add Sender Address")]
                    try expect(targets == [AddressMenu.addSenderTitle], "Instruction matches sender picker")
                case .amazon: targets = ["Personal Document Settings", "Add a new e-mail address", "Add Address"]
                case .finder: targets = [localized("«Объекты входа и расширения»", "Login Items & Extensions"), "Drop2Read"]
                case .ready: targets = []
                }
                try expect(emphasized == targets, "Only actionable controls receive emphasis")
                for row in rows {
                    let font = row.attributedStringValue.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
                    try expect(font?.pointSize == 14, "Instruction font size")
                    let before = row.attributedStringValue.copy() as! NSAttributedString
                    let point = NSPoint(x: row.frame.midX, y: row.frame.midY)
                    try expect(!row.isEditable && !row.isSelectable && row.hitTest(point) == nil && !row.acceptsFirstResponder, "Instructions do not take focus")
                    row.performClick(nil)
                    try expect(before.isEqual(to: row.attributedStringValue), "Instruction styles survive clicks")
                }
                if page == .sender || page == .kindle {
                    let border = screen.outline
                    try expect(border.borderColor.usingColorSpace(.sRGB) == KindleTheme.current.controlOutline.usingColorSpace(.sRGB) && border.frame.height == 34 && border.cornerRadius == 6 && border.borderWidth == 1, "Match settings border")
                    try expect(last.frame.minY >= border.frame.maxY + 10, "Room for field")
                    if page == .kindle {
                        try expect(screen.message.frame.minY > screen.primary.frame.maxY && screen.message.frame.maxY < border.frame.minY &&
                                   border.frame.minY - screen.primary.frame.maxY == 48, "Kindle feedback below the field")
                    }
                    screen.updateBorder(menuOpen: true)
                    try expect(border.borderWidth == 1.5, "Focus border")
                    screen.updateBorder()
                    try expect(border.borderWidth == 1, "Restore field border")
                }
                if page == .sender {
                    guard let pick = screen.picker else { throw TestFailure(message: "No sender picker") }
                    let long = SetupSenderPicker(sender: String(repeating: "long", count: 20) + "@example.com", frame: screen.outline.frame)
                    long.setLoading(true)
                    long.setLoading(false)
                    try expect(long.isEnabled && long.caption.stringValue == long.title && long.title.contains("@example.com"), "Restore sender after loading")
                    try expect(pick.frame.width == AddressMenu.fieldWidth && pick.chevron.image != nil &&
                        pick.chevron.frame == long.chevron.frame && long.caption.frame.maxX < long.chevron.frame.minX &&
                        long.caption.lineBreakMode == .byTruncatingMiddle, "Fixed trailing sender chevron")
                    try expect(screen.message.superview === screen && screen.message.stringValue.isEmpty &&
                               pick.frame.maxY + 40 == last.frame.minY && pick.frame.minY - screen.primary.frame.maxY == 64 &&
                               screen.message.frame.maxY < pick.frame.minY && screen.message.frame.minY > screen.primary.frame.maxY,
                               "No sender notice or leftover space, feedback below picker")
                    screen.showMailPermission()
                    try expect(!screen.message.stringValue.isEmpty && screen.permissionDenied &&
                               screen.message.cell!.cellSize(forBounds: screen.message.bounds).height <= screen.message.bounds.height,
                               "Mail permission feedback fits below field")
                    let choice = localized("Выбери, с какой почты отправлять книги на Kindle.", "Choose an address to send books to your Kindle.")
                    try expect(rows.first?.stringValue.contains(choice) == false && rows.last?.stringValue.hasPrefix(choice) == true,
                               "Separate loading addresses from choosing a sender")
                    let loadingText = localized("Нажми на поле ниже и разреши Drop2Read управлять «Почтой». Приложение автоматически загрузит из неё адреса отправителей.",
                                                "Click the field below and allow Drop2Read to control Mail. Addresses will load automatically.")
                    try expect(rows.first?.stringValue == loadingText, "Mail permission and automatic loading in the first instruction")
                    if locale == .russian {
                        try expect(rows.last?.stringValue == choice + "\nЕсли нужной нет в списке, нажми\n\(AddressMenu.addSenderTitle).", "Missing sender instructions")
                    }
                }
                try expect(rows.count == page.instructions.count && title.intrinsicContentSize.width <= title.frame.width + 1, "Setup heading and steps")
                try expect(rows.allSatisfy { !$0.stringValue.contains("*") && $0.frame.height <= 69 && screen.bounds.contains($0.frame) }, "Setup text fits: \(page)")
                try expect(zip(rows, rows.dropFirst()).allSatisfy { $0.0.frame.minY > $0.1.frame.maxY }, "Separate instructions")
                let actions = screen.subviews.compactMap { $0 as? NSControl }.filter {
                    !$0.isHidden && $0 !== title && $0 !== screen.copyButton && !($0 is LanguagePicker) &&
                    $0.identifier?.rawValue != "SetupInstruction" &&
                    (($0 is NSButton) || $0 === screen.address || $0 === screen.message || $0.toolTip != nil)
                }
                try expect(screen.bounds.contains(screen.primary.frame) && actions.allSatisfy { $0 === screen.finderSettingsLink || $0.identifier?.rawValue == "AmazonSettingsLink" || last.frame.minY >= $0.frame.maxY }, "No action overlap: \(page)")
            }
            let initialFrame = controller.window!.frame
            try expect(initialFrame.height < settingsSize!.height, "Compact first step")
            controller.setupScreen?.address.stringValue = "bad"
            controller.setupScreen?.advance?()
            try expect(controller.setupScreen?.page == .kindle && readers.devices.isEmpty, "Reject invalid address")
            controller.setupScreen?.address.stringValue = "reader@kindle.com"
            controller.setupScreen?.advance?()
            try expect(controller.setupScreen?.page == .sender, "Sender next")
            try expect(controller.window!.frame.maxY == initialFrame.maxY && controller.window!.frame.width == initialFrame.width, "Keep top edge and width")
            if locale == .russian {
                try expect(controller.window!.frame.height > initialFrame.height, "Fit longer sender instructions")
            }
            controller.loadAccounts = { [] }
            controller.setupScreen?.choose?()
            let loading = localized("Загружаем адреса…", "Loading addresses…")
            try expect(controller.setupScreen?.picker?.caption.stringValue == loading &&
                       controller.setupScreen?.message.stringValue == "", "Loading only inside sender field")
            controller.setupScreen?.back?()
            controller.loadAccounts = nil
            let badges = controller.setupScreen!.subviews.filter { $0.identifier?.rawValue == "SetupInstructionBadge" }
            try expect(badges.count == 2, "Restore both number badges after navigating back")
            for badge in badges {
                guard let image = badge.bitmapImageRepForCachingDisplay(in: badge.bounds) else {
                    throw TestFailure(message: "Missing badge image")
                }
                badge.cacheDisplay(in: badge.bounds, to: image)
                let fill = image.colorAt(x: image.pixelsWide / 6, y: image.pixelsHigh / 2)?.usingColorSpace(.sRGB)
                let corner = image.colorAt(x: 0, y: 0)
                guard let fill else { throw TestFailure(message: "Missing badge fill") }
                try expect(fill.alphaComponent > 0.95 && (corner?.alphaComponent ?? 1) < 0.05 &&
                           abs(fill.redComponent - 240/255) < 0.02 &&
                           abs(fill.redComponent - fill.greenComponent) < 0.005 &&
                           abs(fill.blueComponent - fill.greenComponent) < 0.005, "Neutral round badges survive step changes")
                var graphite = false
                for x in 0..<image.pixelsWide {
                    for y in 0..<image.pixelsHigh {
                        guard let ink = image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                              ink.alphaComponent > 0.95, ink.redComponent < 0.4 else { continue }
                        try expect(abs(ink.greenComponent - ink.redComponent) < 0.02 &&
                                   abs(ink.blueComponent - ink.redComponent) < 0.02, "Digits have no green tint")
                        graphite = true
                    }
                }
                try expect(graphite, "Visible graphite digits")
            }
            try expect(controller.window!.frame == initialFrame, "Restore first step frame")
            try expect(controller.setupScreen?.address.stringValue == "reader@kindle.com", "Back preserves Kindle")
            controller.setupScreen?.advance?()
            controller.setupSender("sender@example.com")
            try expect(controller.setupScreen?.page == .sender &&
                       controller.setupScreen?.picker?.caption.stringValue == "sender@example.com" &&
                       controller.setupScreen?.message.stringValue == "" &&
                       controller.setupScreen?.primary.isHidden == false &&
                       progress.start(reader: readers.defaultReader, sender: "sender@example.com") == .sender,
                       "Sender selection waits for explicit Continue")
            controller.setupScreen?.primary.performClick(nil)
            try expect(controller.setupScreen?.page == .amazon && !progress.finished, "Manual confirmation required")
            try expect(progress.start(reader: readers.defaultReader, sender: "sender@example.com") == .amazon, "Resume after relaunch")
            controller.setupScreen?.advance?()
            try checkFinderInstructions(controller, opened: false)
            let disabledFill = controller.setupScreen!.primary.fillColor
            controller.setupScreen?.primary.performClick(nil)
            controller.setupScreen?.advance?()
            controller.refreshFinderStatus()
            try expect(opened == 0 && controller.setupScreen?.primary.isEnabled == false && !progress.finished,
                       "Disabled Continue and unsolicited activation do nothing")
            controller.setupScreen?.finderSettingsLink?.performClick(nil)
            controller.refreshFinderStatus()
            returnToSetup(controller)
            try expect(opened == 1 && controller.setupScreen?.primary.isEnabled == false, "Retry after unsuccessful open")
            try checkFinderInstructions(controller, opened: false)
            controller.setupScreen?.finderSettingsLink?.performClick(nil)
            returnToSetup(controller)
            controller.setupScreen?.advance?()
            try checkFinderInstructions(controller, opened: false)
            controller.finderEnabled = { true }
            let start = ContinuousClock.now
            controller.refreshFinderStatus(now: start)
            try checkFinderInstructions(controller, opened: false)
            try expect(controller.setupScreen?.message.stringValue == "", "Allow Finder to start")
            controller.refreshFinderStatus(now: start + .seconds(3))
            try expect(controller.setupScreen?.subviews.contains { $0 is FinderExtensionOverlay } == false &&
                       controller.setupScreen?.message.stringValue == "", "No premature warning")
            controller.setupScreen?.advance?()
            try checkFinderInstructions(controller, opened: false)
            controller.finderRunning = { true }
            controller.refreshFinderStatus()
            try expect(controller.setupScreen?.message.stringValue == "", "Clear hint after startup")
            controller.finderRunning = { false }
            controller.setupScreen?.advance?()
            try checkFinderInstructions(controller, opened: false)
            controller.finderRunning = { true }
            controller.refreshFinderStatus()
            try expect(opened == 2 && controller.setupScreen?.primary.isEnabled == true &&
                       controller.setupScreen?.primary.fillColor != disabledFill && !progress.finished,
                       "Enabled extension allows Continue")
            controller.finderEnabled = { false }
            controller.setupScreen?.advance?()
            try checkFinderInstructions(controller, opened: false)
            try expect(!progress.finished, "Recheck approval on click")
            controller.finderEnabled = { true }
            returnToSetup(controller)
            try checkFinderInstructions(controller, opened: true)
            controller.setupScreen?.primary.performClick(nil)
            try expect(opened == 2 && controller.setupScreen?.page == .ready && progress.finished,
                       "Continue finishes setup without opening settings")
            controller.setupScreen?.finish?()
            try expect(controller.window?.contentView?.bounds.size == settingsSize && controller.window!.frame.maxY == initialFrame.maxY, "Restore settings dimensions")
            try expect(controller.setupScreen == nil && !(controller.window?.contentView is SetupScreen), "Clean settings after setup")
            controller.restartSetup(NSMenuItem())
            try expect(controller.setupScreen?.page == .kindle && progress.finished, "Review starts without resetting progress")
            controller.setupScreen?.advance?()
            controller.setupSender("sender@example.com")
            try expect(controller.setupScreen?.page == .sender && controller.setupScreen?.primary.isHidden == false,
                       "Review waits for explicit Continue")
            controller.setupScreen?.primary.performClick(nil)
            try expect(controller.setupScreen?.page == .amazon, "Review includes previously approved pair")
            controller.setupScreen?.back?()
            controller.setupSender("other@example.com")
            controller.setupScreen?.primary.performClick(nil)
            try expect(controller.setupScreen?.page == .amazon &&
                       controller.setupScreen?.subviews.compactMap({ $0 as? NSTextField }).contains(where: {
                           $0.stringValue.contains("other@example.com")
                       }) == true, "Approve changed sender")
            var queue = SendQueue()
            let book = try makeFile(directory, name: "pending-" + locale.rawValue + ".epub")
            _ = queue.enqueue(.init(urls: [book]), readers: readers)
            var sent = false
            controller.onResume = { _,_,_ in sent = true }
            controller.pause(queue.first!)
            controller.finderEnabled = { false }
            controller.setupScreen?.advance?()
            try expect(controller.setupScreen?.page == .finder && !sent, "Pending selection must not skip manual Finder review")
            try checkFinderInstructions(controller, opened: false)
            controller.setupScreen?.finderSettingsLink?.performClick(nil)
            controller.finderEnabled = { true }
            controller.refreshFinderStatus()
            returnToSetup(controller)
            try checkFinderInstructions(controller, opened: true)
            try expect(!sent && opened == 3, "Replay waits for extension approval")
            controller.setupScreen?.primary.performClick(nil)
            try expect(controller.setupScreen == nil && !controller.isReplayingSetup && controller.waiting?.selection.urls == [book] && !sent, "Skip extra page for pending books, require explicit send")
        }
    }

    private static func checkFinderInstructions(_ controller: KindleSettingsWindow, opened: Bool) throws {
        guard let screen = controller.setupScreen, screen.page == .finder else {
            throw TestFailure(message: "Expected Finder step")
        }
        let visible = screen.subviews.filter { !$0.isHidden }
        let rows = visible.compactMap { $0 as? NSTextField }.filter { $0.identifier?.rawValue == "SetupInstruction" }
        let badges = visible.filter { $0.identifier?.rawValue == "SetupInstructionBadge" }
        let title = localized("Продолжить", "Continue")
        guard let first = rows.first, let link = screen.finderSettingsLink else {
            throw TestFailure(message: "Missing Finder instructions or settings link")
        }
        try expect(screen.primary.title == title && rows.count == 2 && badges.count == rows.count &&
                   !link.isHidden && link.isEnabled && screen.primary.isEnabled == opened &&
                   link.action != screen.primary.action && link.target === screen.primary.target &&
                   rows.allSatisfy { $0.cell!.cellSize(forBounds: $0.bounds).height <= $0.bounds.height + 1 },
                   "Visible Finder button, emphasis, numbering and layout")
        let caption = link.attributedTitle
        let expected = localized("Открой раздел «Объекты входа и расширения» ↗ в Системных настройках.",
                                 "Open Login Items & Extensions ↗ in System Settings.")
        let visibleText = first.stringValue.replacingOccurrences(of: "\n", with: link.title + " ")
        let prefix = first.stringValue.components(separatedBy: "\n")[0]
        let normal = first.attributedStringValue.attributes(at: 0, effectiveRange: nil)
        let end = first.attributedStringValue.attributes(at: first.attributedStringValue.length - 1, effectiveRange: nil)
        let other = rows[1].attributedStringValue.attributes(at: 0, effectiveRange: nil)
        try expect(first.attributedStringValue.length > (prefix as NSString).length &&
                   normal[.font] as? NSFont == end[.font] as? NSFont &&
                   (normal[.foregroundColor] as? NSColor)?.usingColorSpace(.sRGB) == (other[.foregroundColor] as? NSColor)?.usingColorSpace(.sRGB) &&
                   (end[.foregroundColor] as? NSColor)?.usingColorSpace(.sRGB) == (other[.foregroundColor] as? NSColor)?.usingColorSpace(.sRGB),
                   "Both lines use regular text in the same color as the second instruction")
        let point = NSPoint(x: link.frame.midX, y: link.frame.midY)
        try expect(visibleText == expected &&
                   screen.hitTest(point) === link &&
                   link.title == localized("«Объекты входа и расширения» ↗", "Login Items & Extensions ↗") &&
                   link.accessibilityRole() == .link && link.frame.minX > first.frame.minX && link.frame.midY > first.frame.maxY - 16 &&
                   link.frame.maxX <= 460 && link.frame.minY > rows[1].frame.maxY &&
                   caption.attribute(.underlineStyle, at: 0, effectiveRange: nil) as? Int == NSUnderlineStyle.single.rawValue &&
                   caption.attribute(.underlineStyle, at: caption.length - 1, effectiveRange: nil) == nil &&
                   (caption.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor)?.usingColorSpace(.sRGB) == accent.usingColorSpace(.sRGB) &&
                   !first.acceptsFirstResponder &&
                   rows[1].stringValue == localized("Включи Drop2Read и вернись сюда.",
                                                  "Turn on Drop2Read and return here."),
                   "All manual actions stay visible before and after opening settings")
    }

    private static func returnToSetup(_ controller: KindleSettingsWindow) {
        controller.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
        controller.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
    }

    private static let interfaceThemes: [KindleTheme] = KindleTheme.selectionEnabled ? KindleTheme.allCases : [.matcha]

    static func gmailSound(_ directory: URL) throws {
        var count = 0
        GmailStartSound.begin(enabled: false) { count += 1 }
        try expect(count == 0, "Disabled sound")
        GmailStartSound.begin(enabled: true) { count += 1 }
        try expect(count == 1, "Single start sound")
        let controller = KindleSettingsWindow(readers: KindleReaders(devices: []), senderAddress: "", closesMail: false)
        let row = controller.window?.contentView?.subviews.first { $0.identifier?.rawValue == "CloseMailRow" }
        let soundRow = controller.window?.contentView?.subviews.first { $0.identifier?.rawValue == "SoundRow" }
        guard let quit = row?.subviews.compactMap({$0 as? NSButton}).first,
              let sound = soundRow?.subviews.compactMap({$0 as? NSButton}).first else { throw TestFailure(message:"Missing options") }
        func checkInactiveOption(_ row: NSView?, _ toggle: NSButton, _ scope: String) throws {
            guard let row, let info = row.subviews.compactMap({ $0 as? NSButton }).first(where: {
                $0.action == NSSelectorFromString("showHelp:")
            }) else { throw TestFailure(message:"Missing option help") }
            try expect(!toggle.isEnabled && toggle.alphaValue < 1 && row.alphaValue == 1 &&
                       info.isEnabled && info.alphaValue == 1, "Only the inactive toggle is dimmed")
            try expect(info.toolTip?.contains(scope) == true && info.accessibilityHelp() == info.toolTip,
                       "Help explains which sending method uses this option")
        }
        var changes = [Bool]()
        controller.onSaveSound = { changes.append($0) }
        controller.configureSenderOption(google:false)
        try expect(sound.state == .on && !sound.isEnabled && quit.isEnabled && quit.state == .off, "Sound stays on but disabled for Mail")
        try checkInactiveOption(soundRow, sound, localized("При отправке через Gmail короткий сигнал подскажет, что книги уже в пути.", "When you send books through Gmail, a short sound lets you know they’re on their way."))
        quit.performClick(nil)
        controller.configureSenderOption(google:true)
        try expect(quit.state == .on && !quit.isEnabled && sound.isEnabled && changes.isEmpty, "Mail setting preserved for Gmail")
        try checkInactiveOption(row, quit, localized("При отправке книг через «Почту» она автоматически закроется, даже если была открыта заранее.", "When you send books through Mail, it quits automatically afterward, even if it was already open."))
        sound.performClick(nil)
        controller.configureSenderOption(google:false)
        try expect(!sound.isEnabled && sound.state == .off && changes == [false] && quit.state == .on, "Independent options")
        controller.configureSenderOption(google:true)
        try expect(sound.isEnabled && sound.state == .off && changes == [false], "Remember sound state")
        try expect(NSSound(contentsOfFile:"Assets/SendStart.wav", byReference:false) != nil, "Load flight sound")
    }

    static func gmail(_ directory:URL) throws {
        try expect(GoogleLogin.browserTimeout == .seconds(300), "Five minutes for Gmail sign-in")
        let attempt = GoogleLogin()
        var timedOut = false
        Task { @MainActor in
            do { _ = try await attempt.waitForCode(timeout: .milliseconds(5)) {} }
            catch GmailError.browserTimeout { timedOut = true }
            catch {}
        }
        let deadline = Date().addingTimeInterval(2)
        while !timedOut && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
        try expect(timedOut, "Missing browser callback raises a distinct timeout")
        let pdf = try makeFile(directory,name:"Книга 1.pdf",bytes:3)
        let suite = UUID().uuidString
        let store = UserDefaults(suiteName:suite)!
        defer { store.removePersistentDomain(forName:suite) }
        let reader = KindleReader(name:"Test", address:"reader@kindle.com")
        let wizard = KindleSettingsWindow(readers:.init(devices:[reader],defaultID:reader.id),
            senderAddress:"", closesMail:false,
            googleClient:GmailClient(config:.init(client_id:"test",client_secret:"test"),session:.shared))
        // A successful Automation prompt must continue the original Add sender action.
        let settings = KindleSettingsWindow(readers:.init(devices:[reader],defaultID:reader.id),
            senderAddress:"one@gmail.com", closesMail:false,initialProvider:.gmail,
            googleClient:GmailClient(config:.init(client_id:"test",client_secret:"test"),session:.shared))
        settings.connectedGmailAccounts = { ["one@gmail.com"] }
        var mailOpens = 0
        var mailAddresses: [String] = []
        store.set(["one@gmail.com"],forKey:"GoogleSenders")
        try expect(SenderProvider.selected(for:"ONE@gmail.com",in:store) == .gmail, "Legacy sender retains Gmail")
        SenderProvider.mail.save(for:"one@gmail.com",in:store)
        try expect(SenderProvider.selected(for:"ONE@gmail.com",in:store) == .mail, "Explicit Mail wins over Gmail registration")
        var permitMail = false
        settings.loadAccounts = {
            await Task.yield()
            guard permitMail else { throw MailAutomation.Failure(code:-1743,details:"Denied") }
            return mailAddresses
        }
        settings.openExternalURL = { url in
            if url.lastPathComponent == "Mail.app" { mailOpens += 1 }
            return true
        }
        var mailMenu: AddressMenu?
        var savedMail: String?
        settings.onSaveSender = { address, provider in
            savedMail = address
            provider.save(for:address,in:store)
        }
        settings.presentSetupSenderMenu = { menu,_,_ in mailMenu = menu }
        let addMail = settings.senderAddressMenu(accounts:[])
        addMail.performActionForItem(at:addMail.numberOfItems-1)
        for allowed in [false,true] {
            permitMail = allowed
            guard let providers = settings.window?.contentView?.subviews.compactMap({ $0 as? ProviderPanel }).first else {
                throw TestFailure(message:"Missing provider choices")
            }
            providers.choose?(false)
            try expect(providers.superview != nil && !providers.mailSpinner.isHidden && savedMail == nil, "Keep provider visible while requesting access")
            RunLoop.current.run(until:Date().addingTimeInterval(0.1))
            try expect(providers.superview != nil && providers.mailSpinner.isHidden == !allowed && mailMenu == nil, "Denial permits retry and Mail opens without closing choices")
            try expect(mailOpens == (allowed ? 1 : 0), "Only granted access proceeds directly to Mail")
        }
        settings.mailRefreshInterval = .milliseconds(10)
        var reads = 0
        settings.loadAccounts = {
            reads += 1
            if reads == 1 { return [] }
            return ["one@gmail.com","ONE@gmail.com"]
        }
        let returnToSettings = Notification(name:NSWindow.didBecomeKeyNotification,object:settings.window)
        settings.windowDidBecomeKey(returnToSettings)
        RunLoop.current.run(until:Date().addingTimeInterval(0.1))
        try expect(reads == 2 && mailMenu == nil && savedMail == "one@gmail.com" && settings.senderProvider == .mail &&
                   SenderProvider.selected(for:"one@gmail.com",in:store) == .mail,
                   "Adding a single Mail address selects Mail even when the previous Gmail spelling matches")
        mailMenu = nil
        settings.loadAccounts = { mailAddresses }
        let restore = settings.senderAddressMenu(accounts:["one@gmail.com"])
        restore.performActionForItem(at:0)
        savedMail = nil
        let both = ["one@gmail.com","two@gmail.com"]
        settings.connectedGmailAccounts = { both }
        mailAddresses = both + ["ONE@gmail.com"]
        var refreshCount = 0
        settings.loadAuthorizedAccounts = {
            refreshCount += 1
            guard permitMail else { throw MailAutomation.Failure(code:-1743,details:"Denied") }
            return mailAddresses
        }
        let button = NSButton()
        for allowed in [true,false,true] {
            permitMail = allowed
            var result: AddressMenu?
            settings.refreshSenderMenu(from:button) { result = $0 }
            RunLoop.current.run(until:Date().addingTimeInterval(0.1))
            try expect(result?.items.filter { both.contains($0.title) }.map(\.title) == (allowed ? both + both : both), "Fresh addresses per provider, Gmail still available without permission")
        }
        try expect(refreshCount == 3 && button.isEnabled, "Refresh on every opening")
        let root = settings.senderAddressMenu(accounts:both)
        root.performActionForItem(at:root.numberOfItems-1)
        guard let mailPanel = settings.window?.contentView?.subviews.compactMap({ $0 as? ProviderPanel }).first else { throw TestFailure(message:"Mail provider missing") }
        mailPanel.choose?(false)
        RunLoop.current.run(until:Date().addingTimeInterval(0.1))
        try expect(mailOpens == 2 && mailPanel.returnFromMail != nil && mailMenu == nil, "Add opens Mail directly even with existing accounts")
        settings.mailHelpDelay = .milliseconds(75)
        settings.windowDidBecomeKey(returnToSettings)
        RunLoop.current.run(until:Date().addingTimeInterval(0.03))
        func visibleMailHints() -> [NSTextField] {
            mailPanel.subviews.compactMap { $0 as? NSTextField }.filter {
                !$0.isHidden && !$0.stringValue.isEmpty && $0.frame.maxY < mailPanel.mailFeedback.superview!.frame.minY
            }
        }
        let searching = localized("Ищем новый адрес…", "Looking for a new address…")
        try expect(mailMenu == nil && !mailPanel.mailSpinner.isHidden && mailPanel.mailHelpLink.isHidden,
                   "Returning starts only the card indicator")
        mailPanel.choose?(false)
        guard let missingMenu = mailMenu else { throw TestFailure(message: "Expected menu while searching") }
        try expect(!mailPanel.mailSpinner.isHidden && visibleMailHints().isEmpty &&
                   mailPanel.mailFeedback.stringValue == searching && missingMenu.numberOfItems == 4 &&
                   missingMenu.items.prefix(2).map(\.title) == both && missingMenu.items.last?.isEnabled == true,
                   "Keep addresses and Add available while progress is shown on the card")
        try waitForUI("Help should become available while the existing menu is open") { !mailPanel.mailHelpLink.isHidden }
        try expect(mailMenu === missingMenu, "Offering help preserves the open menu")
        let helpTitle = localized("Новый адрес не появился?", "New address missing?")
        try expect(missingMenu.items.prefix(2).map(\.title) == both && missingMenu.numberOfItems == 4 &&
                   missingMenu.items[2].isSeparatorItem && !missingMenu.items.contains { $0.title == helpTitle } &&
                   !mailPanel.mailHelpLink.isHidden && mailPanel.mailHelpLink.attributedTitle.string == helpTitle &&
                   missingMenu.items.first?.state == .off && !mailPanel.mailSpinner.isHidden &&
                   visibleMailHints().isEmpty && mailPanel.mailHelp == nil &&
                   savedMail == nil && settings.senderProvider == .gmail, "Show existing Mail accounts, add and help without changing Gmail")
        missingMenu.menuDidClose(missingMenu)
        try expect(!mailPanel.mailHelpLink.isHidden, "Closing the menu keeps the link available")
        mailPanel.mailHelpLink.performClick(nil)
        guard let help = mailPanel.mailHelp else { throw TestFailure(message: "Expected help in the card") }
        mailMenu = nil
        var refreshReads = 0
        settings.loadAccounts = { refreshReads += 1; return mailAddresses }
        settings.mailHelpDelay = .milliseconds(200)
        help.retry.performClick(nil)
        RunLoop.current.run(until: Date().addingTimeInterval(0.06))
        try expect(mailMenu == nil && mailPanel.mailHelpLink.isHidden, "Refresh hides help and keeps the list closed")
        mailPanel.choose?(false)
        try expect(help.superview == nil && mailMenu?.numberOfItems == 4 && refreshReads > 1 &&
                   !mailPanel.mailSpinner.isHidden && mailPanel.mailFeedback.stringValue == searching && savedMail == nil,
                   "Refresh must keep searching in the open menu when only known addresses come back")
        try waitForUI("Refresh should offer help during continued search") { !mailPanel.mailHelpLink.isHidden }
        try expect(!mailPanel.mailSpinner.isHidden && !mailPanel.mailHelpLink.isHidden &&
                   mailMenu?.numberOfItems == 4 && mailOpens == 2 &&
                   savedMail == nil && settings.senderProvider == .gmail,
                   "Refresh offers help while still searching without replacing the sender or reopening Mail")
        var openedAccounts = false
        settings.openExternalURL = { url in openedAccounts = url == SetupScreen.internetAccountsURL; return openedAccounts }
        if let mailMenu { mailMenu.menuDidClose(mailMenu) }
        mailPanel.mailHelpLink.performClick(nil)
        guard let instructions = mailPanel.mailHelp else { throw TestFailure(message: "Missing help for Internet Accounts") }
        let previousReads = refreshReads
        instructions.accountsLink.performClick(nil)
        mailMenu = nil
        try expect(openedAccounts && mailPanel.returnFromMail == nil && instructions.superview != nil,
                   "Opening Internet Accounts keeps the instructions visible")
        settings.windowDidBecomeKey(returnToSettings)
        try waitForUI("Returning from Internet Accounts checks Mail in the background") { refreshReads > previousReads }
        try expect(instructions.superview != nil && instructions.retry.isEnabled && !mailPanel.mailSpinner.isHidden &&
                   savedMail == nil && mailMenu == nil, "Keep instructions visible until Mail syncs")
        mailAddresses.insert("added@example.org",at:0)
        try waitForUI("New Mail account closes help without pressing Refresh") { savedMail != nil }
        try expect(instructions.superview == nil && mailMenu == nil && mailPanel.mailSpinner.isHidden &&
                   mailPanel.superview == nil && savedMail == "added@example.org" && settings.senderProvider == .mail,
                   "Settings select the only new Mail sender without reopening the menu")
        let simultaneous = settings.senderAddressMenu(accounts:both, newMail:Set(both))
        let badges = simultaneous.items.prefix(4).map { item in
            item.view?.subviews.contains { ($0 as? NSTextField)?.stringValue == localized("Новый","New") } == true
        }
        try expect(badges == [false,false,true,true], "Mark new addresses only on Mail rows")
        settings.connectedGmailAccounts = { ["one@gmail.com"] }
        settings.selectSenderFromMail("one@gmail.com")
        let same = settings.senderAddressMenu(accounts:["one@gmail.com"])
        try expect(same.items.prefix(2).map(\.state) == [.off,.on], "Only Mail checked")
        same.performActionForItem(at:0)
        try expect(settings.senderProvider == .gmail && SenderProvider.selected(for:"one@gmail.com",in:store) == .gmail, "Provider-only change persisted")
        let again = settings.senderAddressMenu(accounts:["one@gmail.com"])
        try expect(again.items.prefix(2).map(\.state) == [.on,.off], "Only Gmail checked")
        guard let mailButton = again.items[1].view?.subviews.compactMap({$0 as? NSButton}).first else { throw TestFailure(message:"Missing Mail row") }
        mailButton.performClick(nil)
        try expect(settings.senderProvider == .mail && SenderProvider.selected(for:"one@gmail.com",in:store) == .mail, "Same-address Mail click persists independently")
        let senderProgress = SetupProgress(store:store)
        senderProgress.save(.sender)
        wizard.beginSetup(senderProgress)
        guard let step = wizard.setupScreen, step.page == .sender else { throw TestFailure(message:"Missing sender step") }
        try expect(!step.primary.isHidden && !step.primary.isEnabled && !step.stepLabel.isHidden, "Visible inactive Continue before connection")
        let hit = step.hitTest(NSPoint(x:step.primary.frame.midX,y:step.primary.frame.midY))
        try expect(hit === step.primary, "Provider panel does not cover Continue")
        step.advance?()
        try expect(wizard.setupScreen === step, "Cannot advance without sender")
        try GoogleLogin.requireSendPermission("openid https://www.googleapis.com/auth/gmail.send email")
        for scope: String? in [nil, "", "openid email", "openid https://www.googleapis.com/auth/gmail.send.other"] {
            do {
                try GoogleLogin.requireSendPermission(scope)
                throw TestFailure(message:"Unexpected send permission")
            } catch let error as GmailError {
                let alert = GmailPermissionOverlay(error:error,bounds:step.bounds)
                try expect((alert != nil) == !(scope ?? "").isEmpty, "Only explicit missing send scope shows example")
            }
        }
        for error in [GmailError.browserTimeout, .login, .storage, .rejected] {
            try expect(GmailPermissionOverlay(error:error,bounds:step.bounds) == nil, "No permission example for unrelated errors")
        }
        let host = NSView(frame: NSRect(x:0,y:0,width:488,height:498))
        var retries = 0
        for action in 0...2 {
            guard let overlay = GmailPermissionOverlay(error:GmailError.missingSendPermission,bounds:host.bounds) else {
                throw TestFailure(message:"Missing Gmail dialog")
            }
            overlay.onRetry = { retries += 1 }
            overlay.present(in:host)
            let labels = overlay.subviews.first?.subviews.compactMap { $0 as? NSTextField } ?? []
            try expect(labels.contains { $0.stringValue == localized("Разрешение не получено","Permission not granted") }, "Permission title")
            guard let explanation = labels.first(where: { $0.stringValue.contains(localized("Drop2Read отправку писем от твоего имени", "Drop2Read to send email on your behalf")) }) else { throw TestFailure(message:"Missing Gmail permission explanation") }
            try expect(explanation.cell!.cellSize(forBounds: NSRect(x:0,y:0,width:explanation.bounds.width,height:500)).height <= explanation.bounds.height, "Permission explanation fits")
            let example = overlay.subviews.first?.subviews.first { $0.identifier?.rawValue == "GmailPermissionExample" }
            guard let caption = example?.subviews.first as? NSTextField else { throw TestFailure(message:"Missing checkbox illustration") }
            try expect(caption.intrinsicContentSize.width <= caption.frame.width && example?.frame.height == 92, "Full permission fits below arrow")
            [overlay.cancel,overlay.close,overlay.retry][action].performClick(nil)
            try expect(host.subviews.isEmpty && retries == (action == 2 ? 1 : 0), "Dismiss or retry once")
        }
        let gmailAddresses = ["one@gmail.com", "two@gmail.com", "ONE@gmail.com"]
        wizard.connectedGmailAccounts = { gmailAddresses }
        var gmailMenu: AddressMenu?
        wizard.presentSetupSenderMenu = { menu, _, _ in gmailMenu = menu }
        for index in [0, 1] {
            guard let provider = step.subviews.compactMap({ $0 as? ProviderPanel }).first else {
                throw TestFailure(message:"Missing Gmail card")
            }
            gmailMenu = nil
            provider.choose?(true)
            guard let menu = gmailMenu else { throw TestFailure(message:"Missing saved Gmail menu") }
            try expect(menu.items.map(\.title).prefix(2).elementsEqual(gmailAddresses.prefix(2)) && menu.numberOfItems == 4,
                       "Unique Gmail accounts, divider and add")
            try expect(provider.login == nil && step.primary.isEnabled == (index == 1), "Opening menu preserves selection without login")
            if index == 1 { try expect(menu.items[0].state == .on, "Current Gmail checked") }
            menu.performActionForItem(at:index)
            try expect(provider.login == nil && step.picker?.verifiedAddress == gmailAddresses[index] &&
                       step.primary.isEnabled && wizard.setupScreen === step, "Reuse Gmail without OAuth or auto-advance")
        }
        let chooser = ProviderPanel(height:410,setup:true)
        var connections = 0
        for accounts in [[], gmailAddresses] {
            chooser.chooseGmail(accounts:accounts, current:"", present:{ menu,_,_ in
                menu.performActionForItem(at:menu.numberOfItems-1)
            }, select:{ _ in connections = -100 }, connect:{ connections += 1 })
        }
        try expect(connections == 2, "First login and explicit Add both start authorization")
        wizard.loadAccounts = { ["first@example.com","second@example.com"] }
        wizard.presentSetupSenderMenu = { menu,_,_ in mailMenu = menu }
        for address in ["first@example.com","second@example.com"] {
            mailMenu = nil
            if let current = step.subviews.compactMap({$0 as? ProviderPanel}).first {
                current.choose?(false)
            }
            RunLoop.current.run(until:Date().addingTimeInterval(0.1))
            guard let menu = mailMenu, let index = menu.items.firstIndex(where: { $0.title == address }) else { throw TestFailure(message:"Mail menu missing in setup") }
            menu.performActionForItem(at:index)
            let panels = step.subviews.compactMap { $0 as? ProviderPanel }
            try expect(wizard.setupScreen === step && step.primary.isEnabled && !step.primary.isHidden && panels.count == 1, "Selection waits for Continue")
            try expect(panels.first?.subviews.compactMap { $0 as? ProviderCard }.first { $0.tag == 0 }?.subviews.compactMap { $0 as? NSTextField }.contains { $0.stringValue == address } == true, "Selected Mail sender visible")
            let connected = ProviderPanel(height:410,setup:true,selectedAddress:address,googleSelected:true)
            try expect(connected.subviews.compactMap { $0 as? ProviderCard }.first { $0.tag == 1 }?.subviews.compactMap { $0 as? NSTextField }.contains { $0.stringValue == address } == true, "Selected Gmail sender visible")
            for (panel, tag) in [(panels[0], 0), (connected, 1)] {
                let cards = panel.subviews.compactMap { $0 as? ProviderCard }
                try expect(cards.count == 2, "Both providers available")
                for card in cards {
                    card.setHovered(true)
                    card.setHovered(false)
                    try expect((card.layer?.backgroundColor != nil) == (card.tag == tag) &&
                               card.layer?.borderWidth == (card.tag == tag ? 2 : 1),
                               "Only selected provider stays highlighted for the same email")
                }
            }
        }
        guard let addInWizard = mailMenu else { throw TestFailure(message:"No Mail menu in setup") }
        // Open a fresh menu on the current panel, then return from Mail with a new sender.
        try expect(addInWizard.numberOfItems > 0, "Previous Mail menu displayed")
        let currentPanel = step.subviews.compactMap { $0 as? ProviderPanel }.first
        wizard.openExternalURL = { $0.lastPathComponent == "Mail.app" }
        currentPanel?.choose?(false)
        RunLoop.current.run(until:Date().addingTimeInterval(0.06))
        if let menu = mailMenu { menu.performActionForItem(at:menu.numberOfItems-1) }
        mailMenu = nil
        wizard.loadAccounts = { ["first@example.com","second@example.com","added@example.com"] }
        wizard.windowDidBecomeKey(Notification(name:NSWindow.didBecomeKeyNotification,object:wizard.window))
        RunLoop.current.run(until:Date().addingTimeInterval(0.1))
        try expect(step.picker?.verifiedAddress == "added@example.com" && wizard.senderProvider == .mail &&
                   step.primary.isEnabled && wizard.setupScreen === step && mailMenu == nil,
                   "Selecting a new Mail sender still waits for Continue")
        step.advance?()
        try expect(wizard.setupScreen?.page == .amazon, "Manual confirmation advances to Amazon")
        try expect(wizard.setupScreen?.subviews.compactMap { $0 as? NSTextField }.contains { $0.stringValue.contains("added@example.com") } == true, "Last selected sender reaches Amazon")
        wizard.setupScreen?.back?()
        try expect(wizard.setupScreen?.primary.isEnabled == true && wizard.setupScreen?.picker?.verifiedAddress == "added@example.com", "Back retains verified sender")
        var loginCalls = 0
        wizard.authorizeSetupGmail = { _,_ in
            loginCalls += 1
            if loginCalls == 1 { throw GmailError.browserTimeout }
            if loginCalls == 2 { throw GmailError.missingSendPermission }
            return "added@example.com"
        }
        wizard.connectedGmailAccounts = { [] }
        wizard.setupScreen?.subviews.compactMap { $0 as? ProviderPanel }.first?.choose?(true)
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        guard let sender = wizard.setupScreen, let retry = sender.subviews.compactMap({ $0 as? ProviderPanel }).first else { throw TestFailure(message:"Missing sender") }
        try expect(sender.page == .sender && loginCalls == 1 && retry.feedback.stringValue == ProviderPanel.loginErrorText(GmailError.browserTimeout), "Timeout stays on sender")
        retry.choose?(true)
        try expect(!sender.primary.isEnabled, "Wait for Google")
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        guard let dialog = retry.permissionOverlay else { throw TestFailure(message:"Missing inline dialog") }
        wizard.connectedGmailAccounts = { gmailAddresses }
        dialog.retry.performClick(nil)
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        try expect(wizard.senderProvider == .gmail && loginCalls == 3 && wizard.setupScreen === sender && sender.primary.isEnabled && sender.picker?.verifiedAddress == "added@example.com", "Connected on step two")
        sender.advance?()
        try expect(wizard.setupScreen?.page == .amazon && wizard.setupScreen?.progressBar?.target == 3 && wizard.setupScreen?.progressBar?.count == 4, "Amazon is third")
        wizard.setupScreen?.back?()
        wizard.connectedGmailAccounts = { gmailAddresses }
        wizard.presentSetupSenderMenu = { menu,_,_ in menu.performActionForItem(at:menu.numberOfItems-1) }
        wizard.setupScreen?.subviews.compactMap { $0 as? ProviderPanel }.first?.choose?(true)
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        try expect(loginCalls == 4 && wizard.setupScreen?.page == .sender, "Add stays on sender")
        wizard.presentSetupSenderMenu = { menu,_,_ in menu.performActionForItem(at:0) }
        wizard.setupScreen?.subviews.compactMap { $0 as? ProviderPanel }.first?.choose?(true)
        wizard.setupScreen?.advance?()
        try expect(wizard.setupScreen?.page == .amazon && wizard.setupScreen?.progressBar?.count == 4 &&
                   wizard.setupScreen?.progressBar?.target == 3 && loginCalls == 4, "Saved Gmail skips authorization")
        let panel = ProviderPanel(height:410,setup:false)
        try expect(panel.feedback.stringValue == localized("Отправка напрямую, без запуска «Почты».","Send directly without opening Mail.") && panel.feedback.intrinsicContentSize.width <= panel.feedback.frame.width, "Gmail description fits")
        let cards = panel.subviews.compactMap { $0 as? NSButton }.filter { $0.frame.height == 68 }
        try expect(cards.count == 2,"Two sender choices")
        try expect(cards.allSatisfy { $0 is ProviderCard }, "Interactive sender cards")
        let gmailCard = cards[0] as! ProviderCard
        gmailCard.setHovered(true)
        try expect(gmailCard.layer?.backgroundColor != nil, "Hover highlights the card")
        panel.busy(true)
        try expect(gmailCard.layer?.backgroundColor == nil, "No hover during login")
        panel.busy(false)
        gmailCard.setHovered(false)
        try expect(gmailCard.layer?.backgroundColor == nil, "Hover clears on exit")
        let pill = gmailCard.subviews.first { $0.layer?.cornerRadius == 9 }
        try expect(pill?.frame.midY == 22 && abs((pill?.subviews.first?.frame.midY ?? 0)-9) <= 0.5, "Centered Gmail badge")
        let oldLanguage = AppLanguage.current
        defer { AppLanguage.current = oldLanguage }
        for language in AppLanguage.allCases {
            AppLanguage.current = language
            let connected = ProviderPanel(height:410,setup:true,selectedAddress:"one@gmail.com",googleSelected:true)
            try expect(connected.gmailBadge.stringValue == localized("✓ Подключено","✓ Connected") &&
                       connected.feedback.stringValue == "one@gmail.com" && !connected.gmailArrow.isHidden &&
                       connected.spinner.isHidden, "Connected badge, address and change arrow")
            let login = ProviderPanel(height:410,setup:true)
            try expect(login.feedback.intrinsicContentSize.width <= login.feedback.frame.width, "Localized Gmail description fits")
            try expect(login.gmailBadge.stringValue == localized("Рекомендуем","Recommended"), "Recommendation before login")
            try expect(login.mailBadge.superview?.isHidden == true && login.mailSpinner.isHidden, "Mail starts without a badge")
            let mail = ProviderPanel(height:330,setup:true,selectedAddress:"saved@example.org")
            let searchMenu = AddressMenu(addresses:["saved@example.org"],currentAddress:"saved@example.org",select:{ _ in })
            mail.startMailSearch(searchMenu, until: .now + .seconds(10)) {}
            try expect(mail.mailFeedback.stringValue == localized("Ищем новый адрес…", "Looking for a new address…") &&
                       !mail.mailSpinner.isHidden, "Search temporarily replaces the connected badge")
            searchMenu.menuDidClose(searchMenu)
            try expect(mail.mailSpinner.isHidden && mail.mailFeedback.stringValue == "saved@example.org" &&
                       mail.mailBadge.stringValue == localized("✓ Подключено","✓ Connected") &&
                       mail.mailBadge.superview?.isHidden == false, "Restore the connected Mail address after dismissal")
            let pending = ProviderPanel(height:410,setup:true)
            pending.mailStatus("Mail",loading:true)
            try expect(pending.mailBadge.stringValue == localized("Подключаем…","Connecting…") && !pending.mailSpinner.isHidden && pending.spinner.isHidden, "Only Mail shows connection progress")

            for sample in [connected, login, ProviderPanel(height:410,setup:true,selectedAddress:"a@example.com")] {
                for card in sample.subviews.compactMap({ $0 as? ProviderCard }) {
                    let labels = card.subviews.compactMap { $0 as? NSTextField }
                    let heading = labels[0].frame
                    let titleWidth = ceil(labels[0].intrinsicContentSize.width)
                    try expect(heading.width >= titleWidth + 4, "Provider heading has room for final glyph")
                    try expect(labels[1].frame.minY - heading.maxY == 6, "Sender rows have breathing room")
                    if let tag = card.subviews.first(where: { !$0.isHidden && $0.layer?.cornerRadius == 9 }) {
                        let label = tag.subviews.first as? NSTextField
                        let recommended = label?.stringValue == localized("Рекомендуем","Recommended")
                        if !recommended {
                            try expect(label?.stringValue == localized("✓ Подключено", "✓ Connected") &&
                                       labels[1].textColor == .labelColor, "Checked status and primary sender address color")
                        }
                        try expect((tag.layer?.backgroundColor != nil) == recommended &&
                                   label?.font?.pointSize == (recommended ? 11 : 12) &&
                                   label?.frame.minX == (recommended ? 7 : 0), "Only recommendations have a pill")
                        try expect(tag.frame.minX - heading.minX - titleWidth == 12 && tag.frame.midY == heading.midY &&
                                   tag.frame.maxX < 398, "Provider badge spacing and alignment")
                    }
                }
            }
            let hint = localized("Заверши вход в браузере.","Finish signing in on the Google tab.")
            login.showFeedback(hint)
            try expect(login.gmailBadge.font?.pointSize == 12 && login.gmailBadge.superview?.layer?.backgroundColor == nil &&
                       login.gmailBadge.textColor?.usingColorSpace(.sRGB) == KindleTheme.current.emphasis.usingColorSpace(.sRGB), "Plain connecting status")
            try expect(login.feedback.superview is ProviderCard && !login.gmailArrow.isHidden && !login.spinner.isHidden &&
                       login.feedback.textColor == .labelColor && login.gmailBadge.stringValue == localized("Подключаем…","Connecting…"),
                       "Browser hint and spinner inside Gmail")
            let card = login.feedback.superview as? ProviderCard
            card?.isEnabled = false
            card?.setHovered(false)
            try expect(card?.layer?.backgroundColor != nil && login.feedback.font == NSFont.systemFont(ofSize:13),
                       "Waiting tint persists without hover and browser hint uses regular font")
            login.showLoginError(GmailError.browserTimeout)
            try expect(login.feedback.stringValue == localized("Время ожидания истекло. Попробуй ещё раз.", "Sign-in timed out. Try again.") &&
                       login.feedback.intrinsicContentSize.width <= login.feedback.frame.width && card?.layer?.backgroundColor == nil &&
                       login.spinner.isHidden, "Timeout clears tint and shows retry hint")
            login.showLoginError(GmailError.login)
            try expect(login.feedback.stringValue == localized("Не удалось подключить Gmail. Нажми ещё раз.", "Couldn’t connect Gmail. Click to try again."), "Other errors stay distinct")
            try expect(login.gmailBadge.font?.pointSize == 12 && login.gmailBadge.superview?.layer?.backgroundColor == nil &&
                       login.gmailBadge.textColor == .systemRed, "Plain red error status")
            try expect(login.spinner.isHidden && !login.gmailArrow.isHidden && login.feedback.textColor == .systemRed &&
                       login.feedback.intrinsicContentSize.width <= login.feedback.frame.width, "Inline error fits and restores arrow")
            login.showFeedback(hint)
            try expect(!login.spinner.isHidden && login.feedback.textColor == .labelColor, "Retry clears error")
            login.spinner.stopAnimation(nil)
        }
        AppLanguage.current = oldLanguage
        func response(_ code:Int) -> HTTPURLResponse {
            HTTPURLResponse(url:URL(string:"https://example.invalid")!,statusCode:code,httpVersion:nil,headerFields:nil)!
        }
        try GmailClient.validate(Data(#"{"id":"123"}"#.utf8),response(200))
        try expectRejected { try GmailClient.validate(Data("{}".utf8),response(200)) }
        try expectRejected { try GmailClient.validate(Data(),response(403)) }
        try expectRejected { try GmailClient.validate(Data(),response(503)) }
        let books = try (1...26).map { try makeFile(directory,name:"book-\($0).pdf") }
        let split = KindleSelection.plan(for:books)
        try expect(split.batches.map { $0.count } == [25,1],"Gmail split")
        for batch in split.batches {
            _ = try GmailMessage.raw(sender:"a@gmail.com",recipient:"b@kindle.com",files:batch)
        }
        try expectRejected { _ = try GmailMessage.raw(sender:"a@gmail.com",recipient:"b@kindle.com",files:books) }
        let raw = try GmailMessage.raw(sender:"a@gmail.com",recipient:"b@kindle.com",files:[pdf])
        var encoded = raw.replacingOccurrences(of:"-",with:"+").replacingOccurrences(of:"_",with:"/")
        while encoded.count % 4 != 0 { encoded += "=" }
        let message = String(decoding:Data(base64Encoded:encoded) ?? Data(),as:UTF8.self)
        try expect(message.contains("To: b@kindle.com") && message.contains("application/pdf") && message.contains("%20") && message.contains("AAAA"),"Gmail MIME")
        try expectRejected { _ = try GmailMessage.raw(sender:"a@gmail.com\r\nBcc:x",recipient:"b@kindle.com",files:[pdf]) }
        try expectRejected { _ = try GmailMessage.raw(sender:"a@gmail.com",recipient:"b@example.com",files:[pdf]) }
        for language in AppLanguage.allCases {
            let response = GoogleLogin.returnPage(language:language,resources:URL(fileURLWithPath:"docs",isDirectory:true))
            let parts = String(decoding:response,as:UTF8.self).components(separatedBy:"\r\n\r\n")
            try expect(parts.count == 2 && parts[0].contains("Content-Length: \(parts[1].utf8.count)") &&
                       parts[0].contains("Cache-Control: no-store") && parts[0].contains("default-src 'none'"), "Private local HTML")
            try expect(parts[1].contains("grid-template-rows:1fr auto 1fr") &&
                       parts[1].contains("main{grid-row:2;padding:20px}") &&
                       parts[1].contains("footer{grid-row:3;position:relative}") &&
                       parts[1].contains(".hills{position:absolute;bottom:0;"),
                       "Center the Google return message in the viewport independently of the hill height")
            try expect(parts[1].contains(language.text("Вернись в Drop2Read","Return to Drop2Read")) &&
                       parts[1].contains("data:image/png;base64,") && parts[1].contains("data:image/svg+xml;base64,") &&
                       !parts[1].contains("https:") && !parts[1].contains("<script"), "Localized self-contained Google return page")
        }
        try expectRejected { _ = try GoogleLogin.callback("/?state=bad&code=x",state:"good") }
        let code = try GoogleLogin.callback("/?state=good&code=a%2Bb",state:"good")
        try expect(code == "a+b" && GmailClient.form(["code":code]) == "code=a%2Bb","OAuth callback")
        try expect(GmailAccounts.merged(["a@gmail.com"],["A@gmail.com","b@icloud.com"]) == ["a@gmail.com","b@icloud.com"],"Gmail priority")
    }

    static func main() throws {
        NSApplication.shared.appearance = NSAppearance(named: .aqua)
        let cases: [(String, (URL) throws -> Void)] = [
            ("Gmail flight sound and independent settings", gmailSound),
            ("Gmail MIME, OAuth, sender priority", gmail),
            ("Онбординг RU/EN, прогресс и повторная настройка", setupFlow),
            ("Выбор отправителя и доступность кнопки Продолжить RU/EN", senderContinue),
            ("Автофокус и смена языка без скачков", setupLanguageAndFocus),
            ("Высота настроек после возобновления мастера на Amazon", settingsAfterSetup),
            ("Переход с финала без смещения шапки", settingsRevealLayout),
            ("Запрос обновлений через пять секунд после настройки", updatePromptTiming),
            ("Отложенный запрос обновлений после закрытия мастера", deferredFinderPrompt),
            ("Выбор Gmail во время входа в браузере", pendingSenderChoice),
            ("Переход в Почту во время входа в Google", mailDuringGoogleLogin),
            ("Повторный вход после закрытия вкладки Google", restartGoogleLogin),
            ("Закрытие подсказки Gmail без повторного входа", dismissGmailPermission),
            ("Повторные попытки, отказ в доступе и смена способа отправки", senderRecovery),
            ("255 добавлений и выбор из 510 отправителей", manySenders),
            ("Поиск адреса без обратного отсчёта RU/EN", mailCardSearchStatus),
            ("Возврат из Почты после окончания поиска", lateMailAddition),
            ("Закрытие меню при поиске адреса", interruptedMailSearch),
            ("Почта на переднем плане только при добавлении аккаунта", mailSetupActivation),
            ("Завершение фоновой Почты после последнего запроса адресов", mailLookupCleanup),
            ("Переход в Почту или отправка отменяют завершение после поиска", mailLookupTakeover),
            ("Ссылка внутри карточки Почты во время поиска RU/EN", missingMailHelp),
            ("Новый адрес после появления подсказки без возврата в окно", mailAfterHelpDelay),
            ("Автовыбор после открытия и закрытия подсказки Почты", mailAfterOpeningHelp),
            ("Подсказка при переключении между окнами Почты и Drop2Read", mailHelpAcrossWindows),
            ("Ошибка расширения Finder и повторное включение", finderExtensionAlert),
            ("Контраст основной кнопки мастера в тёмной теме", wizardButtonContrast),
            ("Сохранённый адрес и способ отправки при повторе мастера", savedWizardSender),
            ("Все шаги при ручном повторе, фокус Finder и выход", manualSetupReview),
            ("Рамки полей после анимации шага", setupFieldBorders),
            ("Подтверждение и отмена отложенной отправки", onboarding),
            ("Удалённый отправитель при отправке из Finder RU/EN", missingSenderRecovery),
            ("Смена оформления, серые значки и центровка языков", systemAppearance),
            ("Сообщения о сбоях и частичной отправке RU/EN", sendNotices),
            ("Повторная проверка после выбора в Finder", recheckAfterFinder),
            ("Проверка адреса из хранилища и миграция", storedRecipient),
            ("Получатель при смене читалки и повторная отправка", queuedRecipient),
            ("Несохранённый адрес после смены языка", failedDraft),
            ("Независимые запросы Finder и очистка кеша", independentRequests),
            ("Поздний отчёт о доставке", lateReceipt),
            ("Пустое выделение", emptySelection),
            ("Поддерживаемые расширения файлов Kindle", supportedFiles),
            ("Блокировка неподдерживаемых форматов в Finder и перед отправкой", unsupportedFiles),
            ("Отклонение неподходящих файлов", invalidSelection),
            ("Ровно 18 МБ помещаются в одно письмо", acceptsByteLimit),
            ("Файл больше 18 МБ нельзя отправить даже частями", rejectsOversizedFile),
            ("Разбиение по размеру сохраняет порядок", splitsBySize),
            ("25 файлов помещаются, 26 разбиваются", splitsByCount),
            ("Повторная проверка изменившихся файлов", checksFreshFileSize),
            ("Адреса читалок Kindle", validatesReaderAddresses),
            ("Явно выбранная читалка по умолчанию", usesSelectedReader),
            ("Адрес отправки из меню Finder", usesRequestedReader),
            ("Статус нескольких писем", tracksDelivery),
            ("Отказ и противоречивые ответы Почты", mailSnapshots),
            ("Поздний отказ и совместимость истории", lateReports),
            ("История хранит результаты каждого письма после перезапуска", sendHistory),
            ("Настройки без вкладок и пустого места на двух языках", settingsOnly),
            ("Скользящий лимит истории по файлам и чтение старого архива", historyFileLimit),
            ("Совместимость группировки старых записей", groupedHistory),
            ("Порядок файлов, повторы и обновление статуса письма", historyFileOrder),
            ("Контраст подсказок и разрешения Gmail при смене оформления", systemHelpBackground),
            ("Проверка расположена под полем отправителя", settingsLayout),
            ("Матча при любом прежнем выборе без перезаписи настроек", matchaOnly),
            ("Смена языка сохраняет активное окно", languageWindowFocus),
            ("Смена языка, сохранение, черновик и Finder", languageAndFinder),
            ("Центрирование адресов при просмотре и редактировании", addressAlignment),
            ("Искра в центре экрана в активном оформлении и на панели Finder", sparkIcon),
            ("Пять искр и отсутствие переключателя шапки на двух языках", headerIconLayout),
            ("Политика до ввода адреса, в мастере и настройках RU/EN", privacyLink),
            ("Инструкция открывается из настроек на двух ширинах", guideDialog),
            ("Подключение отправителя и ошибки под адресными полями", senderConnectionFeedback),
            ("Ошибка отправителя исчезает, когда адрес снова доступен", senderConnectionRestoration),
            ("Удаление адреса Kindle из выпадающего списка", kindleAddressRemoval),
            ("Окно настроек поднимается при повторном открытии", settingsPresentation),
            ("Цвет и положение бегунка в обоих состояниях", toggleColors),
            ("Цвет сегмента, ссылки и бегунка в активном оформлении", themeAccentColors),
            ("Ссылка под текстом в двух локализациях", donationLinkLayout),
            ("Автосохранение настроек без закрытия окна", settingsAutosave),
            ("Выбор сохранённого адреса Kindle и добавление нового", readerList),
            ("Прокрутка адресов Kindle и кнопка «Добавить адрес Kindle»", readerListLayout),
            ("Оформление и действия меню адресов", addressMenuStyle),
            ("Выбор из нативного меню отправителей", senderList),
            ("Загрузка адресов отмечена прямо в поле отправителя", senderLoadingState),
            ("Список отправителей обновляется после возврата из настроек macOS", senderRefreshAfterSettings),
            ("Ввод нового адреса Kindle и подсветка ошибки", kindleAddressEntry),
            ("Место для QR-кода внизу настроек", donationFooterLayout),
            ("Чтение QR со звёздами из PNG и окна настроек", donationQRRendering),
            ("QR-код и ссылка Boosty открывают одну страницу доната", donationLinks),
            ("Резервный выбор после удаления читалки", fallsBackToFirstReader),
            ("Сохранение списка и выбора читалки в JSON", preservesReaderSettings),
            ("Передача запроса Finder с читалкой и разбиением", roundTripsFinderRequest),
            ("Finder делит книги по основной команде и показывает количество писем", finderSplitCommand),
            ("Меню Finder содержит только команду отправки", finderMenuActions),
            ("Finder сохраняет тег команды при копировании пункта меню", routesCopiedFinderMenuItem),
            ("Совместимость со старыми запросами Finder", consumesLegacyRequest),
            ("Просроченный запрос Finder не обрабатывается", rejectsStaleRequest),
            ("Finder отклоняет запрос вне каталога", rejectsForeignRequest)
        ]

        var failures = 0
        for (name, test) in cases {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString, isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
                defer { try? FileManager.default.removeItem(at: directory) }
                try test(directory)
                print("PASS \(name)")
            } catch {
                failures += 1
                let message = "FAIL \(name) — \(error.localizedDescription)\n"
                FileHandle.standardError.write(Data(message.utf8))
            }
        }

        print("Пройдено \(cases.count - failures) из \(cases.count)")
        if failures > 0 { exit(1) }
    }

    private static func matchaOnly(_ directory: URL) throws {
        let suite = "KindleTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        try expect(!KindleTheme.selectionEnabled && KindleTheme.current == .matcha,
                   "До загрузки предпочтений нужна Матча")
        for value in KindleTheme.allCases.map(\.rawValue) + ["unknown"] {
            defaults.set(value, forKey: "KindleTheme")
            for _ in 0..<2 {
                let active = KindleTheme.load(from: defaults)
                try expect(active == .matcha, "После запуска нужна Матча")
                active.save(to: defaults)
                try expect(defaults.string(forKey: "KindleTheme") == value, "Потерян прежний выбор темы")
            }
        }
    }

    private static func setupFieldBorders(_ directory: URL) throws {
        let window = NSWindow(contentRect: KindleSettingsWindow.Layout.bounds, styleMask: .borderless,
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.appearance = NSAppearance(named: .aqua)
        window.orderFrontRegardless()
        defer { window.close() }
        for page in [SetupPage.sender, .kindle] {
            let screen = SetupScreen(page: page, address: "reader@kindle.com", sender: "test@example.com")
            window.contentView = nil
            window.setContentSize(screen.frame.size)
            screen.setStepVisible(false)
            window.contentView = screen
            screen.setStepVisible(true, animated: true)
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
            // Sample the rendered field before a focus change or redraw can mask the bug.
            let rect = screen.outline.frame
            guard let image = screen.bitmapImageRepForCachingDisplay(in: rect) else {
                throw TestFailure(message: "No field image")
            }
            screen.cacheDisplay(in: rect, to: image)
            for y in [0, image.pixelsHigh - 1] {
                guard let edge = image.colorAt(x: image.pixelsWide / 2, y: y)?.usingColorSpace(.sRGB) else {
                    throw TestFailure(message: "Missing border pixels")
                }
                try expect(edge.alphaComponent > 0.9 && edge.greenComponent < 0.9 &&
                           edge.greenComponent > edge.redComponent, "Visible field border after fade: \(page)")
            }
        }
    }

    private static func pendingSenderChoice(_ directory: URL) throws {
        let originalLanguage = AppLanguage.current
        defer { AppLanguage.current = originalLanguage }
        for setup in [true, false] {
            AppLanguage.current = setup ? .english : .russian
            let suite = UUID().uuidString
            let store = UserDefaults(suiteName: suite)!
            defer { store.removePersistentDomain(forName: suite) }
            let reader = KindleReader(name: "Kindle", address: "reader@kindle.com")
            let saved = ["first@gmail.com", "second@gmail.com"]
            let c = KindleSettingsWindow(readers: .init(devices:[reader], defaultID:reader.id),
                senderAddress: saved[0], closesMail: false, initialProvider: .gmail,
                googleClient: GmailClient(config:.init(client_id:"test", client_secret:"test"), session:.shared))
            defer { c.close() }
            c.connectedGmailAccounts = { saved }
            var selection: [String] = []
            var presented: AddressMenu?
            var loginCount = 0
            var complete: CheckedContinuation<String, Never>?
            c.authorizeSetupGmail = { _,_ in
                loginCount += 1
                return await withCheckedContinuation { complete = $0 }
            }
            c.onSaveSender = { address,_ in selection.append(address) }
            c.presentSetupSenderMenu = { menu,_,_ in presented = menu }
            if setup {
                let progress = SetupProgress(store: store)
                progress.save(.sender)
                c.beginSetup(progress)
            } else {
                let menu = c.senderAddressMenu(accounts: [])
                menu.performActionForItem(at: menu.numberOfItems - 1)
            }
            guard let panel = c.window?.contentView?.subviews.compactMap({$0 as? ProviderPanel}).first,
                  let gmail = panel.feedback.superview as? ProviderCard else { throw TestFailure(message: "Missing Gmail panel") }
            panel.choose?(true)
            if setup, let menu = presented { menu.performActionForItem(at: menu.numberOfItems - 1) }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            guard let pending = complete, let login = panel.login else { throw TestFailure(message: "No pending sign-in") }
            try expect(panel.feedback.stringValue == localized("Заверши вход в браузере.", "Finish signing in on the Google tab.") &&
                       panel.feedback.intrinsicContentSize.width <= panel.feedback.frame.width, "Localized browser hint fits the Gmail card")
            let task = panel.task
            presented = nil
            gmail.performClick(nil)
            let firstMenu = presented
            let canSwitch = gmail.isEnabled && !panel.gmailArrow.isHidden && !panel.spinner.isHidden &&
                panel.spinner.frame.maxX < panel.gmailArrow.frame.minX && firstMenu?.items.map(\.title) == saved + ["", localized("Добавить аккаунт Gmail", "Add Gmail account")]
            presented = nil
            if let firstMenu { firstMenu.menuDidClose(firstMenu) }
            gmail.performClick(nil)
            let stillPending = panel.login === login && task?.isCancelled == false && loginCount == 1
            presented?.performActionForItem(at: 1)
            pending.resume(returning: "late@gmail.com")
            RunLoop.current.run(until: Date().addingTimeInterval(0.06))
            try expect(canSwitch && stillPending && presented !== firstMenu, "Saved Gmail menu remains usable without starting another login")
            try expect(task?.isCancelled == true && panel.login == nil && selection == [saved[1]] &&
                       c.senderProvider == .gmail && (!setup || c.setupScreen?.primary.isEnabled == true),
                       "Manual Gmail choice wins even if a cancelled browser login completes late")
        }
    }

    private static func restartGoogleLogin(_ directory: URL) throws {
        for (setup, hasSaved) in [(true,true), (true,false), (false,true), (false,false)] {
            let suite = UUID().uuidString
            let store = UserDefaults(suiteName:suite)!
            defer { store.removePersistentDomain(forName:suite) }
            let reader = KindleReader(name:"Test", address:"reader@kindle.com")
            let saved = "existing@example.org"
            let c = KindleSettingsWindow(readers:.init(devices:[reader],defaultID:reader.id),
                senderAddress:hasSaved ? saved : "", closesMail:false, initialProvider:.gmail,
                googleClient:GmailClient(config:.init(client_id:"test",client_secret:"test"),session:.shared))
            defer { c.close() }
            c.connectedGmailAccounts = { hasSaved ? [saved] : [] }
            var replies = [CheckedContinuation<String, Never>]()
            defer { for reply in replies { reply.resume(returning:"discarded@example.org") } }
            c.authorizeSetupGmail = { _,_ in await withCheckedContinuation { replies.append($0) } }
            var changes = [String]()
            c.onSaveSender = { address,_ in changes.append(address) }
            var presented: AddressMenu?
            c.presentSetupSenderMenu = { menu,_,_ in presented = menu }
            if setup {
                let progress = SetupProgress(store:store)
                progress.save(.sender)
                c.beginSetup(progress)
            } else {
                let root = c.senderAddressMenu(accounts:[])
                root.performActionForItem(at:root.numberOfItems-1)
            }
            guard let panel = c.window?.contentView?.subviews.compactMap({$0 as? ProviderPanel}).first,
                  let gmail = panel.feedback.superview as? ProviderCard else { throw TestFailure(message:"Missing Gmail card") }
            func add() throws {
                presented = nil
                gmail.performClick(nil)
                if let menu = presented {
                    try expect(menu.items.last?.title == localized("Добавить аккаунт Gmail","Add Gmail account"),
                               "Add Gmail must remain available while waiting for the browser")
                    menu.performActionForItem(at:menu.numberOfItems-1)
                }
            }
            try add()
            try waitForUI("First sign-in") { replies.count == 1 }
            let first = panel.task
            try add()
            try waitForUI("Retry after closing browser tab") { replies.count == 2 }
            let second = panel.login
            replies.removeFirst().resume(returning:"stale@example.org")
            RunLoop.current.run(until:Date().addingTimeInterval(0.06))
            try expect(first?.isCancelled == true && second != nil && panel.login === second &&
                       !panel.spinner.isHidden && changes.isEmpty, "Ignore a late reply from the abandoned tab")
            replies.removeFirst().resume(returning:"new@example.org")
            try waitForUI("Accept the new Google sign-in") { changes == ["new@example.org"] }
            try expect(c.senderProvider == .gmail && panel.login == nil &&
                       (!setup || c.setupScreen?.primary.isEnabled == true), "Only the new sign-in is saved")
        }
    }

    private static func mailDuringGoogleLogin(_ directory: URL) throws {
        for initial in [SenderProvider.mail, .gmail, nil] {
            let suite = UUID().uuidString
            let store = UserDefaults(suiteName:suite)!
            defer { store.removePersistentDomain(forName:suite) }
            let reader = KindleReader(name:"Test", address:"reader@kindle.com")
            let saved = "first@example.org"
            let next = "second@example.org"
            let c = KindleSettingsWindow(readers:.init(devices:[reader],defaultID:reader.id),
                senderAddress:initial == nil ? "" : saved, closesMail:false, initialProvider:initial ?? .mail,
                googleClient:GmailClient(config:.init(client_id:"test",client_secret:"test"),session:.shared))
            defer { c.close() }
            c.connectedGmailAccounts = { initial == nil ? [] : [saved] }
            c.loadAccounts = { [saved, next] }
            c.openExternalURL = { _ in false }
            var changes = [String]()
            c.onSaveSender = { address,_ in changes.append(address) }
            var menu: AddressMenu?
            c.presentSetupSenderMenu = { value,_,_ in menu = value }
            var reply: CheckedContinuation<String, Never>?
            c.authorizeSetupGmail = { _,_ in await withCheckedContinuation { reply = $0 } }
            defer { reply?.resume(returning:"late@example.org") }
            let progress = SetupProgress(store:store)
            progress.save(.sender)
            c.beginSetup(progress)
            guard let step = c.setupScreen,
                  let panel = step.subviews.compactMap({$0 as? ProviderPanel}).first,
                  let mail = panel.mailFeedback.superview as? ProviderCard else {
                throw TestFailure(message:"Missing Mail card")
            }
            let gmailDetail = panel.feedback.stringValue
            panel.choose?(true)
            if let menu { menu.performActionForItem(at:menu.numberOfItems-1) }
            menu = nil
            try waitForUI("Google sign-in started") { reply != nil }
            let task = panel.task
            try expect(mail.isEnabled && !step.primary.isEnabled, "Mail must be clickable while Google sign-in is pending")
            mail.performClick(nil)
            try waitForUI("Mail list opens during Google sign-in") { menu != nil }
            try expect(menu?.items.prefix(2).map(\.title) == [saved,next] && panel.login == nil &&
                       task?.isCancelled == true && panel.spinner.isHidden && panel.feedback.stringValue == gmailDetail &&
                       changes.isEmpty && step.primary.isEnabled == (initial != nil),
                       "Switching cancels only the pending login, restoring the previous choice")
            if initial == .mail {
                if let menu { menu.menuDidClose(menu) }
                try expect(panel.mailFeedback.stringValue == saved && panel.mailBadge.superview?.isHidden == false,
                           "Dismissing Mail keeps the existing address visible")
                menu = nil
                mail.performClick(nil)
                try waitForUI("Reopen Mail menu") { menu != nil }
            }
            menu?.performActionForItem(at:1)
            reply?.resume(returning:"late@example.org")
            reply = nil
            RunLoop.current.run(until:Date().addingTimeInterval(0.06))
            try expect(changes == [next] && c.senderProvider == .mail && step.picker?.verifiedAddress == next &&
                       step.primary.isEnabled && c.setupScreen === step,
                       "A late Google result cannot replace the chosen Mail sender")
        }
    }

    private static func waitForUI(_ reason: String, until ready: () -> Bool) throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while !ready() {
            if ContinuousClock.now >= deadline { throw TestFailure(message: reason) }
            RunLoop.current.run(until: Date().addingTimeInterval(0.002))
        }
    }

    private static func dismissGmailPermission(_ directory: URL) throws {
        let language = AppLanguage.current
        defer { AppLanguage.current = language }
        let reader = KindleReader(name: "Test", address: "reader@kindle.com")
        for (setup, saved) in [(true, nil), (true, SenderProvider.gmail), (true, .mail), (false, .gmail)] {
            AppLanguage.current = saved == .gmail ? .english : .russian
            let suite = UUID().uuidString
            let store = UserDefaults(suiteName: suite)!
            defer { store.removePersistentDomain(forName: suite) }
            let email = saved == nil ? "" : "saved@example.org"
            let c = KindleSettingsWindow(readers: .init(devices:[reader],defaultID:reader.id),
                senderAddress: email, closesMail: false, initialProvider: saved ?? .mail,
                googleClient: GmailClient(config:.init(client_id:"test",client_secret:"test"),session:.shared))
            defer { c.close() }
            c.window?.animationBehavior = .none
            c.window?.setFrameOrigin(NSPoint(x:-9000,y:-8000))
            c.connectedGmailAccounts = { saved == .gmail ? [email] : [] }
            var attempts = 0
            var saves = 0
            c.authorizeSetupGmail = { _,_ in
                attempts += 1
                throw GmailError.missingSendPermission
            }
            c.onSaveSender = { _,_ in saves += 1 }
            c.presentSetupSenderMenu = { menu,_,_ in menu.performActionForItem(at: menu.numberOfItems - 1) }
            if setup {
                let progress = SetupProgress(store: store)
                progress.save(.sender)
                c.beginSetup(progress)
            } else {
                let menu = c.senderAddressMenu(accounts: [])
                menu.performActionForItem(at: menu.numberOfItems - 1)
            }
            guard let panel = c.window?.contentView?.subviews.compactMap({$0 as? ProviderPanel}).first,
                  let card = panel.feedback.superview as? ProviderCard else {
                throw TestFailure(message:"Missing Gmail card")
            }
            let detail = panel.feedback.stringValue
            let badge = panel.gmailBadge.stringValue
            let label = card.accessibilityLabel()
            let tooltip = panel.feedback.toolTip
            let selected = card.selectedProvider
            let originalMail = panel.mailFeedback.stringValue
            let verified = c.setupScreen?.picker?.verifiedAddress
            for action in 1...3 {
                panel.choose?(true)
                try waitForUI("Expected missing Gmail permission dialog") { panel.permissionOverlay?.superview != nil }
                guard let dialog = panel.permissionOverlay else { throw TestFailure(message: "Missing dialog") }
                switch action {
                case 1: dialog.close.performClick(nil)
                case 2: dialog.cancel.performClick(nil)
                default: dialog.cancelOperation(nil)
                }
                try expect(dialog.superview == nil && attempts == action && saves == 0 && panel.login == nil,
                           "Dismissing the permission dialog must never retry or save")
                try expect(panel.feedback.stringValue == detail && panel.gmailBadge.stringValue == badge &&
                           panel.feedback.textColor != .systemRed && panel.gmailBadge.textColor != .systemRed &&
                           panel.feedback.toolTip == tooltip && card.accessibilityLabel() == label &&
                           !card.connecting && card.isEnabled && panel.spinner.isHidden && !panel.gmailArrow.isHidden,
                           "Restore the idle Gmail card without a second error after dismissal \(action)")
                try expect(card.selectedProvider == selected && panel.mailFeedback.stringValue == originalMail &&
                           c.senderProvider == (saved ?? .mail) && c.setupScreen?.picker?.verifiedAddress == verified &&
                           (!setup || c.setupScreen?.primary.isEnabled == (saved != nil)),
                           "Preserve the previous sender and Continue state")
            }
        }
    }

    private static func senderRecovery(_ directory: URL) throws {
        let reader = KindleReader(name:"Test", address:"reader@kindle.com")
        let c = KindleSettingsWindow(readers:.init(devices:[reader],defaultID:reader.id),
            senderAddress:"saved@example.org", closesMail:false, initialProvider:.gmail,
            googleClient:GmailClient(config:.init(client_id:"test",client_secret:"test"),session:.shared))
        defer { c.close() }
        c.window?.setFrameOrigin(NSPoint(x:-9000,y:-8000))
        c.window?.animationBehavior = .none
        c.connectedGmailAccounts = { ["saved@example.org"] }
        var changes = [String]()
        c.onSaveSender = { address,_ in changes.append(address) }
        var attempts = 0
        c.authorizeSetupGmail = { _,_ in
            attempts += 1
            if attempts == 1 { throw GmailError.missingSendPermission }
            if attempts == 2 { throw GmailError.browserTimeout }
            return "next@example.org"
        }
        func add() throws -> ProviderPanel {
            let root = c.senderAddressMenu(accounts: [])
            root.performActionForItem(at: root.numberOfItems - 1)
            guard let panel = c.window?.contentView?.subviews.compactMap({$0 as? ProviderPanel}).first else {
                throw TestFailure(message:"Add must reopen provider choices")
            }
            return panel
        }
        let first = try add()
        first.choose?(true)
        try waitForUI("Missing permission should offer Retry") { first.permissionOverlay?.superview != nil }
        first.permissionOverlay?.retry.performClick(nil)
        try waitForUI("Retry timed out") { attempts == 2 && first.login == nil }
        try expect(first.permissionOverlay?.superview == nil && first.spinner.isHidden && changes.isEmpty &&
                   first.feedback.stringValue == ProviderPanel.loginErrorText(GmailError.browserTimeout),
                   "Timeout must clear the permission prompt without changing the saved account")
        guard let back = first.subviews.compactMap({$0 as? NSButton}).first(where: { !($0 is ProviderCard) }) else {
            throw TestFailure(message:"Missing Back")
        }
        back.performClick(nil)
        try expect(first.superview == nil && changes.isEmpty, "Back after an error leaves the sender unchanged")
        // The permission overlay raised a window. Our simulated Mail round trip
        // has no foreground app to give it key status, so use the offscreen menu presenter.
        c.window?.orderOut(nil)
        let second = try add()
        var menu: AddressMenu?
        c.presentSetupSenderMenu = { value,_,_ in menu = value }
        c.openExternalURL = { $0.lastPathComponent == "Mail.app" }
        var reads = 0
        c.loadAccounts = {
            reads += 1
            if reads == 2 { throw MailAutomation.Failure(code:-1743,details:"Denied") }
            return ["saved@example.org"]
        }
        second.choose?(false)
        try waitForUI("Open Mail on Add") { second.returnFromMail != nil }
        c.windowDidBecomeKey(Notification(name:NSWindow.didBecomeKeyNotification,object:c.window))
        try expect(menu == nil, "No automatic menu before a failed lookup")
        second.choose?(false)
        try waitForUI("Surface Mail denial while the menu is open") { reads == 2 && second.liveMailMenu == nil }
        try expect(menu != nil && second.mailSpinner.isHidden && second.mailFeedback.textColor == .systemRed &&
                   second.searchBaseline == nil && changes.isEmpty, "Denied refresh must release the menu and stop the spinner")
        menu = nil
        second.choose?(false)
        try waitForUI("Reopen Mail after denial") { second.returnFromMail != nil }
        c.windowDidBecomeKey(Notification(name:NSWindow.didBecomeKeyNotification,object:c.window))
        try expect(menu == nil, "Retrying Mail must also wait for a click")
        second.choose?(false)
        try waitForUI("Retry must open a new menu") { menu != nil && !second.mailSpinner.isHidden }
        if let menu { menu.menuDidClose(menu) }
        try expect(second.mailSpinner.isHidden && changes.isEmpty, "Dismissing the menu cancels only the lookup")
        second.choose?(true)
        try waitForUI("Switch back to Gmail and complete sign-in") { second.superview == nil }
        try expect(attempts == 3 && changes == ["next@example.org"] && c.senderProvider == .gmail,
                   "Only the final successful account is saved")
    }

    private static func manySenders(_ directory: URL) throws {
        let reader = KindleReader(name:"Test",address:"reader@kindle.com")
        let c = KindleSettingsWindow(readers:.init(devices:[reader],defaultID:reader.id),senderAddress:"",closesMail:false,
            googleClient:GmailClient(config:.init(client_id:"test",client_secret:"test"),session:.shared))
        defer { c.close() }
        c.window?.setFrameOrigin(NSPoint(x:-9000,y:-8000))
        c.window?.animationBehavior = .none
        let accounts = (1...255).map { "sender\($0)@example.org" }
        var connected = [String]()
        var saved = [String]()
        c.connectedGmailAccounts = { connected }
        c.onSaveSender = { address,_ in saved.append(address) }
        c.authorizeSetupGmail = { _,_ in
            let address = accounts[connected.count]
            connected = GmailAccounts.merged([address], connected)
            return address
        }
        for (index,address) in accounts.enumerated() {
            try autoreleasepool {
                let menu = c.senderAddressMenu(accounts: [])
                let entries = menu.items.filter { $0.tag == 1 }
                try expect(entries.count == index && entries.first?.title == connected.first &&
                           entries.filter { $0.state == .on }.map(\.title) == Array(connected.prefix(1)) &&
                           menu.items.last?.title == AddressMenu.addSenderTitle, "Incorrect menu before adding \(address)")
                menu.performActionForItem(at: menu.numberOfItems - 1)
                guard let panel = c.window?.contentView?.subviews.compactMap({$0 as? ProviderPanel}).first else {
                    throw TestFailure(message:"Cannot add \(address)")
                }
                panel.choose?(true)
                try waitForUI("Did not finish adding \(address)") { panel.superview == nil }
                try expect(saved.last == address && c.senderProvider == .gmail, "Wrong sender after adding \(address)")
            }
        }
        try expect(saved == accounts, "Save every new account once, in order")
        let mail = accounts + [accounts[0].uppercased()]
        for index in [0, 254, 127] {
            for method in [SenderProvider.mail, .gmail] {
                let menu = c.senderAddressMenu(accounts: mail)
                let rows = menu.items.filter { $0.title == accounts[index] }
                try expect(menu.numberOfItems == 512 && rows.map(\.tag) == [1,0] &&
                           menu.items.filter { $0.state == .on }.count == 1,
                           "Keep both providers and deduplicate only within each provider")
                let row = rows[method == .gmail ? 0 : 1]
                menu.performActionForItem(at: menu.index(of:row))
                let reopened = c.senderAddressMenu(accounts: mail)
                let checks = reopened.items.filter { $0.state == .on }
                try expect(checks.count == 1 && checks.first?.tag == row.tag && checks.first?.title == accounts[index] &&
                           c.senderProvider == method && saved.last == accounts[index],
                           "Reopen with exactly the chosen sender and method at \(index)")
            }
        }
    }

    private static func mailCardSearchStatus(_ directory: URL) throws {
        let language = AppLanguage.current
        defer { AppLanguage.current = language }
        for locale in AppLanguage.allCases {
            AppLanguage.current = locale
            let panel = ProviderPanel(height: 410, setup: true, selectedAddress: "old@example.org")
            let menu = AddressMenu(addresses: ["old@example.org"], currentAddress: "old@example.org", select: { _ in })
            let rows = menu.items.map(\.title)
            var expired = false
            panel.startMailSearch(menu, until: .now + .seconds(10)) { expired = true }
            guard let badge = panel.mailBadge.superview else { throw TestFailure(message: "Missing search badge") }
            let searching = localized("Ищем новый адрес…", "Looking for a new address…")
            try expect(panel.mailFeedback.stringValue == searching &&
                       panel.mailBadge.stringValue == localized("Подключаем…", "Connecting…") &&
                       panel.mailFeedback.intrinsicContentSize.width <= panel.mailFeedback.frame.width &&
                       badge.frame.maxX < panel.mailSpinner.frame.minX && !panel.mailSpinner.isHidden,
                       "Show the search hint and spinner without a countdown")
            RunLoop.current.run(until: Date().addingTimeInterval(1.05))
            try expect(panel.mailFeedback.stringValue == searching &&
                       panel.mailFeedback.superview?.accessibilityLabel()?.hasSuffix(searching) == true &&
                       panel.mailFeedback.toolTip == searching && !panel.mailSpinner.isHidden &&
                       menu.items.map(\.title) == rows && !expired, "Keep the hint stable while waiting for Mail")
            panel.finishMailSearch()
            try expect(panel.mailFeedback.stringValue == "old@example.org" && panel.mailSpinner.isHidden,
                       "Restore the connected sender immediately when discovery finishes")
            panel.startMailSearch(menu, until: .now + .milliseconds(90)) { expired = true }
            try expect(panel.mailFeedback.stringValue == localized("Ищем новый адрес…", "Looking for a new address…"),
                       "A short search shows the same hint without seconds")
            panel.stopMailSearch()
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))
            try expect(!expired && panel.mailSpinner.isHidden && panel.mailFeedback.stringValue == "old@example.org",
                       "No stale timeout or countdown after cancelling a restarted search")
        }
    }

    private static func mailAfterHelpDelay(_ directory: URL) throws {
        try checkLateMailSender(.linkOnly)
    }

    private enum MailHelpAction { case linkOnly, keepOpen, close, openAfterTimeout, closeAfterTimeout, switchWindows }

    private static func mailHelpAcrossWindows(_ directory: URL) throws {
        try checkLateMailSender(.switchWindows)
    }

    private static func mailAfterOpeningHelp(_ directory: URL) throws {
        for action in [MailHelpAction.keepOpen, .close, .openAfterTimeout, .closeAfterTimeout] {
            try checkLateMailSender(action)
        }
    }

    private static func checkLateMailSender(_ action: MailHelpAction) throws {
        let suite = UUID().uuidString
        let store = UserDefaults(suiteName: suite)!
        defer { store.removePersistentDomain(forName: suite) }
        let reader = KindleReader(name: "Kindle", address: "reader@kindle.com")
        let before = "saved@example.org"
        let added = "added@example.org"
        let c = KindleSettingsWindow(readers: .init(devices: [reader], defaultID: reader.id),
            senderAddress: before, closesMail: false, initialProvider: .gmail,
            googleClient: GmailClient(config: .init(client_id: "test", client_secret: "test"), session: .shared))
        defer { c.close() }
        try expect(c.mailHelpDelay == .seconds(10) && c.mailSearchLimit > .seconds(15),
                   "Help after ten seconds must leave time for a late reply")
        c.mailHelpDelay = .milliseconds(100)
        c.mailSearchLimit = .milliseconds(action == .linkOnly ? 600 : 350)
        c.mailRefreshInterval = .milliseconds(10)
        c.connectedGmailAccounts = { [before] }
        c.openExternalURL = { _ in true }
        var accounts = [String]()
        var selected = [String]()
        var menus = 0
        c.loadAccounts = { accounts }
        c.onSaveSender = { address, _ in selected.append(address) }
        c.presentSetupSenderMenu = { _,_,_ in menus += 1 }
        let progress = SetupProgress(store: store)
        progress.save(.sender)
        c.beginSetup(progress)
        guard let step = c.setupScreen,
              let panel = step.subviews.compactMap({ $0 as? ProviderPanel }).first,
              let card = panel.mailFeedback.superview else { throw TestFailure(message: "Missing Mail card") }
        let initialFrame = card.frame
        panel.choose?(false)
        try waitForUI("Mail should open") { panel.returnFromMail != nil }
        c.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification, object: c.window))
        try expect(panel.mailHelpLink.isHidden && card.frame == initialFrame, "No premature help")
        func switchBack() {
            c.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification, object: c.window))
            c.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification, object: c.window))
        }
        if action == .switchWindows {
            let originalMenu = panel.liveMailMenu
            switchBack()
            try expect(originalMenu != nil && panel.liveMailMenu === originalMenu && panel.mailHelpLink.isHidden,
                       "Returning before the hint must not restart its delay")
        }
        try waitForUI("Help should appear during the search") { !panel.mailHelpLink.isHidden }
        try expect(!panel.mailSpinner.isHidden && panel.mailFeedback.stringValue == localized("Ищем новый адрес…", "Looking for a new address…") &&
                   card.frame.maxY == initialFrame.maxY && card.frame.height > initialFrame.height &&
                   step.picker?.verifiedAddress == before && selected.isEmpty, "Keep searching under the original heading")
        var help: MailAddressHelpOverlay?
        if action == .switchWindows {
            let search = panel.liveMailMenu
            let expanded = card.frame
            for _ in 1...4 {
                switchBack()
                try expect(panel.liveMailMenu === search && !panel.mailHelpLink.isHidden &&
                           card.frame == expanded && !panel.mailSpinner.isHidden && menus == 0,
                           "Focus changes keep the current search and hint")
            }
            try waitForUI("Search reaches its original deadline") { panel.mailResultsExpired }
            switchBack()
            try expect(!panel.mailHelpLink.isHidden && card.frame == expanded && !panel.mailSpinner.isHidden &&
                       panel.liveMailMenu !== search && selected.isEmpty,
                       "A late return resumes polling without hiding help or changing sender")
        } else if action != .linkOnly {
            if action == .openAfterTimeout {
                try waitForUI("Initial search ended") { panel.mailResultsExpired }
            }
            panel.mailHelpLink.performClick(nil)
            guard let overlay = panel.mailHelp, overlay.superview != nil else { throw TestFailure(message: "Missing help") }
            help = overlay
            try expect(!panel.mailSpinner.isHidden && panel.pendingMailAddition != nil,
                       "Opening help must keep automatic selection active")
            if action == .closeAfterTimeout {
                try waitForUI("Search expired with instructions open") { panel.mailResultsExpired }
            }
            if action == .close || action == .closeAfterTimeout {
                overlay.close.performClick(nil)
                try expect(overlay.superview == nil && !panel.mailSpinner.isHidden,
                           "Closing help must leave the lookup running")
            }
        }
        // Simulate Mail syncing at 15 seconds, with all delays scaled down by 100.
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        accounts = [added]
        try waitForUI("Continued polling must pick the late address") { !selected.isEmpty }
        try expect(selected == [added] && c.senderProvider == .mail && step.picker?.verifiedAddress == added &&
                   panel.mailHelpLink.isHidden && panel.mailSpinner.isHidden && card.frame == initialFrame &&
                   step.primary.isEnabled && menus == 0 && help?.superview == nil,
                   "Select once and remove help without another click or window activation")
    }

    private static func lateMailAddition(_ directory: URL) throws {
        enum Return { case single, multiple, manual, changeMind }
        for scenario in [Return.single, .multiple, .manual, .changeMind] {
            let suite = UUID().uuidString
            let store = UserDefaults(suiteName:suite)!
            defer { store.removePersistentDomain(forName:suite) }
            let reader = KindleReader(name:"Test", address:"reader@kindle.com")
            let before = "saved@example.org"
            let added = "added@example.org"
            let c = KindleSettingsWindow(readers:.init(devices:[reader],defaultID:reader.id),
                senderAddress:before, closesMail:false, initialProvider:.gmail,
                googleClient:GmailClient(config:.init(client_id:"test",client_secret:"test"),session:.shared))
            defer { c.close() }
            c.connectedGmailAccounts = { [before, "other@example.org"] }
            c.mailHelpDelay = .milliseconds(35)
            c.mailSearchLimit = .milliseconds(90)
            c.mailRefreshInterval = .milliseconds(10)
            var accounts = [String]()
            var reads = 0
            c.loadAccounts = { reads += 1; return accounts }
            var launches = 0
            c.openExternalURL = { _ in launches += 1; return true }
            var changes = [String]()
            c.onSaveSender = { address,_ in changes.append(address) }
            var menus = [AddressMenu]()
            c.presentSetupSenderMenu = { menu,_,_ in menus.append(menu) }
            let progress = SetupProgress(store:store)
            progress.save(.sender)
            c.beginSetup(progress)
            guard let step = c.setupScreen,
                  let panel = step.subviews.compactMap({$0 as? ProviderPanel}).first else {
                throw TestFailure(message:"Missing Mail card")
            }
            panel.choose?(false)
            try waitForUI("Expected Mail to open") { panel.returnFromMail != nil }
            let returned = Notification(name:NSWindow.didBecomeKeyNotification,object:c.window)
            c.windowDidBecomeKey(returned)
            try waitForUI("No new address during the first search") { panel.mailSpinner.isHidden && reads > 1 }
            try expect(menus.isEmpty && changes.isEmpty && step.picker?.verifiedAddress == before &&
                       c.senderProvider == .gmail && step.primary.isEnabled, "An empty search preserves Gmail")
            try expect(!panel.mailHelpLink.isHidden, "Offer help after timeout even with the menu closed")
            let previousReads = reads
            accounts = scenario == .multiple ? [added,before] : [added,added.uppercased()]
            if scenario == .changeMind {
                panel.choose?(true)
                menus.last?.performActionForItem(at:1)
                c.windowDidBecomeKey(returned)
                RunLoop.current.run(until: Date().addingTimeInterval(0.13))
                try expect(changes == ["other@example.org"] && c.senderProvider == .gmail && reads == previousReads,
                           "A manual Gmail choice ends the pending Mail addition")
                continue
            }
            if scenario == .manual {
                panel.choose?(false)
            } else {
                c.windowDidResignKey(Notification(name:NSWindow.didResignKeyNotification,object:c.window))
                c.windowDidBecomeKey(returned)
            }
            try waitForUI("Late Mail address should be read again") { reads > previousReads && panel.mailSpinner.isHidden }
            try expect(launches == 1 && panel.mailHelpLink.isHidden, "Late addresses hide help without reopening Mail")
            if scenario == .single {
                try expect(menus.isEmpty && changes == [added] && c.senderProvider == .mail &&
                           step.picker?.verifiedAddress == added && step.primary.isEnabled && c.setupScreen === step,
                           "One late address replaces Gmail and waits on the sender step")
                c.windowDidBecomeKey(returned)
                RunLoop.current.run(until: Date().addingTimeInterval(0.03))
                try expect(changes == [added] && reads == previousReads + 1, "Consume the pending addition only once")
                guard let selected = step.subviews.compactMap({ $0 as? ProviderPanel }).first else {
                    throw TestFailure(message:"Missing selected Mail card")
                }
                let connected = localized("✓ Подключено", "✓ Connected")
                for attempt in 1...2 {
                    selected.choose?(false)
                    try waitForUI("Reopen the list of Mail senders") { menus.count == attempt }
                    let list = menus[attempt-1]
                    list.menuDidClose(list)
                    try expect(selected.mailFeedback.stringValue == added && selected.mailFeedback.toolTip == added &&
                               selected.mailBadge.stringValue == connected && selected.mailBadge.superview?.isHidden == false &&
                               selected.mailSpinner.isHidden && step.primary.isEnabled && step.picker?.verifiedAddress == added &&
                               changes == [added] && c.senderProvider == .mail,
                               "Closing the sender list must keep the late address and Connected visible when Continue is enabled")
                }
                step.advance?()
                try expect(c.setupScreen?.page == .amazon && c.setupScreen?.subviews.compactMap { $0 as? NSTextField }
                    .contains { $0.stringValue.contains(added) } == true, "Continue uses the displayed Mail address")
            } else {
                if scenario == .multiple {
                    try expect(menus.isEmpty, "Do not open the menu for multiple matches")
                    panel.choose?(false)
                }
                guard let menu = menus.first else { throw TestFailure(message:"No menu after explicit click") }
                try expect(menus.count == 1 && changes.isEmpty && c.senderProvider == .gmail &&
                           menu.items.first?.title == added && menu.items.first?.view?.subviews.contains {
                               ($0 as? NSTextField)?.stringValue == localized("Новый","New")
                           } == true, "Keep manual choice and mark late addresses in the first menu")
                menu.performActionForItem(at:0)
                try expect(changes == [added] && c.senderProvider == .mail, "Choose a late sender manually")
            }
        }
    }

    @MainActor private final class TestMailProcess: LookupMailProcess {
        var isHidden = true
        var isActive = false
        var isTerminated = false
        var quitRequests = 0

        func terminate() -> Bool {
            quitRequests += 1
            return true
        }
    }

    private static func mailLookupCleanup(_ directory: URL) throws {
        let session = MailLookupSession(idleDelay: .milliseconds(50))
        let mail = TestMailProcess()
        let request = session.begin()
        session.didLaunch(mail, for: request)
        _ = session.begin()
        session.end()
        RunLoop.current.run(until: Date().addingTimeInterval(0.09))
        try expect(mail.quitRequests == 0, "One of two overlapping reads is still active")
        session.end()
        _ = session.begin()
        RunLoop.current.run(until: Date().addingTimeInterval(0.09))
        try expect(mail.quitRequests == 0, "Polling must cancel the previous quit timer")
        session.end()
        try waitForUI("Quit hidden Mail once after the final lookup") { mail.quitRequests == 1 }
        // A subsequent read finding Mail already running does not acquire it.
        _ = session.begin()
        session.end()
        session.closeIfHidden()
        try expect(mail.quitRequests == 1, "Do not quit already-running Mail or retry a refused quit")

        let onExit = TestMailProcess()
        session.didLaunch(onExit, for: session.begin())
        session.end()
        session.closeIfHidden()
        RunLoop.current.run(until: Date().addingTimeInterval(0.09))
        try expect(onExit.quitRequests == 1, "Exiting Drop2Read must not leave a second quit scheduled")
    }

    private static func mailLookupTakeover(_ directory: URL) throws {
        let session = MailLookupSession(idleDelay: .milliseconds(40))
        let mail = TestMailProcess()
        let pending = session.begin()
        session.relinquish()
        session.didLaunch(mail, for: pending)
        session.end()
        session.closeIfHidden()
        try expect(mail.quitRequests == 0, "Taking over while Mail launches invalidates its late result")

        session.didLaunch(mail, for: session.begin())
        session.end()
        mail.isActive = true
        session.relinquish()
        mail.isActive = false
        mail.isHidden = true
        RunLoop.current.run(until: Date().addingTimeInterval(0.08))
        try expect(mail.quitRequests == 0, "Switching back to Drop2Read must not re-arm closing Mail")

        session.didLaunch(mail, for: session.begin())
        session.relinquish()
        session.end()
        session.closeIfHidden()
        try expect(mail.quitRequests == 0, "Discard picker ownership when a send begins")
        for (hidden, active, terminated) in [(false, false, false), (true, true, false), (true, false, true)] {
            mail.isHidden = hidden
            mail.isActive = active
            mail.isTerminated = terminated
            session.didLaunch(mail, for: session.begin())
            session.end()
            session.closeIfHidden()
            try expect(mail.quitRequests == 0, "No quit for a visible, active, or terminated process")
        }
    }

    private static func mailSetupActivation(_ directory: URL) throws {
        for setup in [true, false] {
            let suite = UUID().uuidString
            let store = UserDefaults(suiteName: suite)!
            defer { store.removePersistentDomain(forName: suite) }
            let reader = KindleReader(name: "Kindle", address: "reader@kindle.com")
            let sender = "old@example.org"
            let c = KindleSettingsWindow(readers: .init(devices: [reader], defaultID: reader.id),
                senderAddress: sender, closesMail: false,
                googleClient: GmailClient(config: .init(client_id: "test", client_secret: "test"), session: .shared))
            defer { c.close() }
            var events = [String]()
            var menus = [AddressMenu]()
            var accounts = [sender]
            var canOpen = true
            c.connectedGmailAccounts = { [] }
            c.loadAccounts = { accounts }
            c.presentSetupSenderMenu = { menu,_,_ in menus.append(menu) }
            c.openExternalURL = { url in
                events.append(url.lastPathComponent)
                return canOpen
            }
            c.bringMailForward = { events.append("activate") }
            if setup {
                let progress = SetupProgress(store: store)
                progress.save(.sender)
                c.beginSetup(progress)
            } else {
                let root = c.senderAddressMenu(accounts: accounts)
                root.performActionForItem(at: root.numberOfItems - 1)
            }
            guard let panel = c.window?.contentView?.subviews.compactMap({$0 as? ProviderPanel}).first else {
                throw TestFailure(message: "Missing provider choices")
            }
            panel.choose?(false)
            if setup {
                try waitForUI("Show existing Mail accounts") { !menus.isEmpty }
                try expect(events.isEmpty, "Reading existing senders must not bring Mail forward")
                let menu = menus[0]
                menu.performActionForItem(at: menu.numberOfItems - 1)
                try expect(events == ["Mail.app"], "Wait for menu tracking to end before activation")
            }
            try waitForUI("Add must explicitly activate Mail") { events.count >= 2 }
            try expect(events == ["Mail.app", "activate"] && panel.returnFromMail != nil,
                       "One foreground request per explicit Add")
            accounts.append("new@example.org")
            c.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification, object: c.window))
            try waitForUI("Return from Mail completes the addition") { panel.superview == nil }
            try expect(events.count == 2, "Automatic discovery must not pull the user back to Mail")
            if setup {
                guard let next = c.setupScreen?.subviews.compactMap({ $0 as? ProviderPanel }).first else {
                    throw TestFailure(message: "Missing connected provider")
                }
                next.choose?(false)
                try waitForUI("Reopen the list") { menus.count == 2 }
                canOpen = false
                menus[1].performActionForItem(at: menus[1].numberOfItems - 1)
                RunLoop.current.run(until: Date().addingTimeInterval(0.04))
                try expect(events == ["Mail.app", "activate", "Mail.app"] && next.returnFromMail == nil &&
                           next.mailSpinner.isHidden && next.mailFeedback.textColor == .systemRed,
                           "A failed open must not activate Mail or leave a pending return")
            }
        }
    }

    private static func interruptedMailSearch(_ directory: URL) throws {
        for choose in [false, true] {
            let reader = KindleReader(name:"Test", address:"reader@kindle.com")
            let c = KindleSettingsWindow(readers:.init(devices:[reader], defaultID:reader.id), senderAddress:"", closesMail:false,
                googleClient:GmailClient(config:.init(client_id:"test",client_secret:"test"), session:.shared))
            defer { c.close() }
            var menus: [AddressMenu] = []
            var selected: [String] = []
            c.connectedGmailAccounts = { [] }
            c.presentSetupSenderMenu = { menu,_,_ in menus.append(menu) }
            c.onSaveSender = { address,_ in selected.append(address) }
            c.openExternalURL = { _ in true }
            c.loadAccounts = { ["old@example.org"] }
            let root = c.senderAddressMenu(accounts: [])
            root.performActionForItem(at: root.numberOfItems - 1)
            guard let panel = c.window?.contentView?.subviews.compactMap({$0 as? ProviderPanel}).first else {
                throw TestFailure(message: "Missing provider panel")
            }
            panel.choose?(false)
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            var delayed: CheckedContinuation<[String], Never>?
            c.loadAccounts = { await withCheckedContinuation { delayed = $0 } }
            c.windowDidBecomeKey(Notification(name:NSWindow.didBecomeKeyNotification, object:c.window))
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            try expect(menus.isEmpty && !panel.mailSpinner.isHidden, "Keep menu closed while the Mail reply is pending")
            panel.choose?(false)
            guard let menu = menus.first, let delayed else { throw TestFailure(message:"Menu must open before Mail answers") }
            let oldVisible = menu.items.first?.title == "old@example.org" && menu.numberOfItems == 3 &&
                !panel.mailSpinner.isHidden && panel.mailFeedback.stringValue == localized("Ищем новый адрес…", "Looking for a new address…")
            let task = panel.task
            if choose { menu.performActionForItem(at: 0) } else { menu.menuDidClose(menu) }
            delayed.resume(returning: ["old@example.org", "late@example.org"])
            RunLoop.current.run(until: Date().addingTimeInterval(0.06))
            try expect(oldVisible && task?.isCancelled == true && panel.liveMailMenu == nil && menus.count == 1 &&
                       panel.mailSpinner.isHidden && panel.mailBadge.superview?.isHidden == true &&
                       selected == (choose ? ["old@example.org"] : []) && !menu.items.contains { $0.title == "late@example.org" },
                       "Dismissal or manual selection cancels the lookup and ignores late replies")
        }
    }

    private static func missingMailHelp(_ directory: URL) throws {
        let language = AppLanguage.current
        defer { AppLanguage.current = language }
        for locale in AppLanguage.allCases {
            AppLanguage.current = locale
            for setup in [true, false] {
                let suite = UUID().uuidString
                let store = UserDefaults(suiteName: suite)!
                defer { store.removePersistentDomain(forName: suite) }
                let reader = KindleReader(name: "Kindle", address: "reader@kindle.com")
                let c = KindleSettingsWindow(readers: .init(devices:[reader], defaultID:reader.id),
                    senderAddress: "", closesMail: false,
                    googleClient: GmailClient(config:.init(client_id:"test", client_secret:"test"), session:.shared))
                defer { c.close() }
                c.connectedGmailAccounts = { [] }
                var launches = 0
                var selected: String?
                var menus: [AddressMenu] = []
                c.loadAccounts = { [] }
                c.openExternalURL = { url in
                    guard url.lastPathComponent == "Mail.app" else { return false }
                    launches += 1
                    return true
                }
                c.onSaveSender = { address,_ in selected = address }
                c.mailHelpDelay = .milliseconds(50)
                c.mailRefreshInterval = .milliseconds(10)
                if setup {
                    let progress = SetupProgress(store: store)
                    progress.save(.sender)
                    c.beginSetup(progress)
                } else {
                    let add = c.senderAddressMenu(accounts: [])
                    add.performActionForItem(at: add.numberOfItems - 1)
                }
                guard let panel = c.window?.contentView?.subviews.compactMap({ $0 as? ProviderPanel }).first else {
                    throw TestFailure(message: "Missing provider panel")
                }
                let original = panel.mailFeedback.stringValue
                var progressOnCard = false
                c.presentSetupSenderMenu = { [weak panel] menu,_,_ in
                    menus.append(menu)
                    guard let panel, let badge = panel.mailBadge.superview,
                          let card = panel.mailFeedback.superview as? ProviderCard else { return }
                    progressOnCard = !badge.isHidden && !panel.mailSpinner.isHidden && card.isEnabled &&
                        badge.frame.maxX < panel.mailSpinner.frame.minX &&
                        panel.mailFeedback.frame.maxX < panel.mailSpinner.frame.minX &&
                        panel.mailFeedback.intrinsicContentSize.width <= panel.mailFeedback.frame.width &&
                        panel.mailFeedback.stringValue == localized("Ищем новый адрес…", "Looking for a new address…") &&
                        panel.mailBadge.stringValue == localized("Подключаем…", "Connecting…") &&
                        card.accessibilityLabel()?.contains(panel.mailBadge.stringValue) == true &&
                        menu.numberOfItems == 1 && menu.items[0].isEnabled
                }
                panel.choose?(false)
                RunLoop.current.run(until: Date().addingTimeInterval(0.05))
                try expect(launches == 1 && menus.isEmpty, "First use still opens Mail for an empty list")
                let returned = Notification(name: NSWindow.didBecomeKeyNotification, object: c.window)
                c.windowDidBecomeKey(returned)
                try expect(menus.isEmpty && !panel.mailSpinner.isHidden && panel.mailHelpLink.isHidden,
                           "Keep the menu closed and hide help while searching")
                panel.choose?(false)
                RunLoop.current.run(until: Date().addingTimeInterval(0.13))
                let helpTitle = localized("Новый адрес не появился?", "New address missing?")
                guard menus.count == 1, let menu = menus.first else { throw TestFailure(message: "No empty fallback menu") }
                try expect(progressOnCard && !panel.mailSpinner.isHidden && panel.mailBadge.superview?.isHidden == false &&
                           !panel.mailHelpLink.isHidden && panel.mailFeedback.stringValue == localized("Ищем новый адрес…", "Looking for a new address…"),
                           "Offer help without replacing the search status or stopping the spinner")
                let addTitle = localized("Добавить учётную запись в «Почте» ↗", "Add an account in Mail ↗")
                try expect(menu.items.map(\.title) == [addTitle] && menu.items[0].isEnabled &&
                           panel.mailHelp == nil && selected == nil && c.setupScreen?.primary.isEnabled != true,
                           "Only Add remains in the empty menu")
                menu.menuDidClose(menu)
                try expect(panel.mailFeedback.stringValue == original && panel.mailSpinner.isHidden,
                           "Dismissing the menu restores the idle description")
                let link = panel.mailHelpLink
                guard let mailCard = panel.mailFeedback.superview else { throw TestFailure(message:"Missing Mail card") }
                try expect(!link.isHidden && link.superview === panel && link.accessibilityRole() == .link &&
                           link.accessibilityLabel() == helpTitle && link.attributedTitle.string == helpTitle &&
                           link.attributedTitle.attribute(.underlineStyle, at: 0, effectiveRange: nil) as? Int == NSUnderlineStyle.single.rawValue,
                           "An underlined help link remains visible outside the menu")
                let subtitle = panel.convert(panel.mailFeedback.bounds, from: panel.mailFeedback)
                try expect(mailCard.frame.contains(link.frame) && link.frame.maxY <= subtitle.minY &&
                           abs(link.frame.minX - subtitle.minX) <= 2 && mailCard.frame.minY > 62 &&
                           link.frame.width >= link.attributedTitle.size().width, "Third line inside the card, clear of the footer")
                let linkPoint = panel.convert(NSPoint(x: link.frame.midX, y: link.frame.midY), to: panel.superview)
                let subtitlePoint = panel.convert(NSPoint(x: subtitle.midX, y: subtitle.midY), to: panel.superview)
                try expect(panel.hitTest(linkPoint) === link && panel.hitTest(subtitlePoint) === mailCard,
                           "Only the link opens help, the rest of the card opens the address menu")
                link.performClick(nil)
                guard let help = panel.mailHelp else { throw TestFailure(message: "Card link must open help") }
                try expect(help.accountsLink.accessibilityRole() == .link && help.retry.title == localized("Обновить список", "Refresh list"),
                           "Localized refresh action and Internet Accounts link")
                guard let card = help.subviews.first,
                      let firstStep = card.subviews.compactMap({ $0 as? NSTextField }).first(where: { $0.stringValue.hasPrefix("1. ") }),
                      let steps = help.accountsLink.superview,
                      let secondStep = steps.subviews.compactMap({ $0 as? NSTextField }).first(where: { $0.stringValue.hasPrefix("2. ") }) else {
                    throw TestFailure(message: "Missing Mail help steps")
                }
                try expect(help.accessibilityLabel() == helpTitle &&
                           firstStep.stringValue.contains(localized("есть ли нужный аккаунт", "your account is listed")) &&
                           firstStep.stringValue.contains(localized("включена ли для него «Почта»", "Mail is turned on for it")),
                           "Check both account presence and Mail access")
                let detail = secondStep.stringValue
                guard let refresh = detail.range(of: localized("Подожди немного и обнови список", "Wait a moment and refresh the list")),
                      let restart = detail.range(of: localized("Если адрес не появится, перезапусти «Почту»", "If the address still doesn’t appear, restart Mail")) else {
                    throw TestFailure(message: "Missing refresh or conditional restart instructions")
                }
                try expect(refresh.upperBound <= restart.lowerBound &&
                           detail.contains(localized("возможно, «Почта» ещё синхронизирует данные", "it may still be syncing")),
                           "Suggest waiting and refreshing before restarting Mail")
                for field in [firstStep, secondStep] {
                    let measured = field.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: field.frame.width, height: 500))
                    try expect(measured.height <= field.frame.height, "Show both Mail instructions without clipping")
                }
                try expect(help.bounds.contains(card.frame) && firstStep.frame.minY > steps.frame.maxY &&
                           secondStep.frame.maxY < help.accountsLink.frame.minY && steps.frame.minY > help.retry.frame.maxY,
                           "Keep the steps, link and actions separate")
                var accountSettingsOpens = 0
                let openNormally = c.openExternalURL
                c.openExternalURL = { url in
                    guard url == SetupScreen.internetAccountsURL else { return false }
                    accountSettingsOpens += 1
                    return accountSettingsOpens == 1
                }
                for attempt in 1...2 {
                    help.accountsLink.performClick(nil)
                    c.windowDidBecomeKey(returned)
                    try expect(accountSettingsOpens == attempt && help.superview === c.window?.contentView &&
                               !secondStep.isHiddenOrHasHiddenAncestor && panel.returnFromMail == nil &&
                               !panel.mailSpinner.isHidden && menus.count == 1,
                               "Keep searching with step two visible after both successful and failed settings opens")
                }
                c.openExternalURL = openNormally
                help.cancelOperation(nil)
                try expect(help.superview == nil && launches == 1 && selected == nil && !link.isHidden,
                           "Dismissing help leaves the link available and selection unchanged")
                panel.choose?(false)
                RunLoop.current.run(until: Date().addingTimeInterval(0.08))
                try expect(menus.count == 2 && menus.last?.items.map(\.title) == [addTitle] && !link.isHidden && launches == 1,
                           "Reopen the empty menu without launching Mail")
                if setup {
                    menus.last?.performActionForItem(at: 0)
                    try expect(launches == 2 && link.isHidden, "Add hides help and opens Mail again")
                    c.windowDidBecomeKey(returned)
                    try waitForUI("Show help without opening the menu") { !link.isHidden }
                    try expect(menus.count == 2 && !panel.mailSpinner.isHidden, "Help alone never opens the list or ends the search")
                } else if let last = menus.last {
                    last.menuDidClose(last)
                }
                link.performClick(nil)
                guard let retry = panel.mailHelp else { throw TestFailure(message: "Missing help for retry") }
                let count = menus.count
                var reads = 0
                let expectedReads = locale == .russian ? 1 : 3
                c.mailHelpDelay = .seconds(10)
                c.loadAccounts = {
                    reads += 1
                    return reads >= expectedReads ? ["added@example.com"] : []
                }
                retry.retry.performClick(nil)
                RunLoop.current.run(until: Date().addingTimeInterval(0.15))
                try expect(menus.count == count && panel.mailSpinner.isHidden && link.isHidden && reads == expectedReads &&
                           selected == "added@example.com" && c.senderProvider == .mail && panel.superview == nil,
                           "A single new address completes the retry without opening the menu")
            }
        }
    }

    private static func finderExtensionAlert(_ directory: URL) throws {
        let language = AppLanguage.current
        defer { AppLanguage.current = language }
        for locale in AppLanguage.allCases {
            AppLanguage.current = locale
            let suite = UUID().uuidString
            let store = UserDefaults(suiteName: suite)!
            defer { store.removePersistentDomain(forName: suite) }
            let reader = KindleReader(name: "Kindle", address: "reader@kindle.com")
            let sender = "sender@example.com"
            let progress = SetupProgress(store: store)
            progress.approve(SetupChecks.pair(sender: sender, recipient: reader.address))
            progress.save(.finder)
            let controller = KindleSettingsWindow(readers: .init(devices: [reader], defaultID: reader.id),
                                                  senderAddress: sender, closesMail: false)
            defer { controller.close() }
            var enabled = false, running = false
            var opened = 0
            controller.manageFinder = { opened += 1 }
            controller.finderEnabled = { enabled }
            controller.finderRunning = { running }
            controller.beginSetup(progress)
            guard let screen = controller.setupScreen, screen.page == .finder else {
                throw TestFailure(message: "Missing Finder step")
            }
            func dialogs() -> [FinderExtensionOverlay] {
                screen.subviews.compactMap { $0 as? FinderExtensionOverlay }
            }
            let origin = ContinuousClock.now
            for attempt in 1...5 {
                let start = origin + .seconds(20 * attempt)
                enabled = false
                controller.refreshFinderStatus(now: start - .seconds(1))
                try expect(dialogs().isEmpty && !screen.primary.isEnabled, "Disabled Finder cannot time out")
                enabled = true
                controller.refreshFinderStatus(now: start)
                controller.refreshFinderStatus(now: start + .milliseconds(4999))
                try expect(dialogs().isEmpty, "Each startup gets five seconds")
                controller.refreshFinderStatus(now: start + .seconds(5))
                controller.refreshFinderStatus(now: start + .seconds(6))
                guard dialogs().count == 1, let alert = dialogs().first, let card = alert.subviews.first else {
                    throw TestFailure(message: "Expected exactly one Finder warning")
                }
                try expect(alert.accessibilityLabel() == localized("Расширение не запустилось", "Extension didn’t start") &&
                           alert.retry.title == localized("Открыть настройки", "Open Settings") &&
                           card.subviews.contains { $0 is FinderSwitchIllustration } &&
                           screen.message.stringValue.isEmpty && !screen.primary.isEnabled, "Localized recovery instructions")
                switch attempt {
                case 1: alert.cancel.performClick(nil)
                case 2: alert.close.performClick(nil)
                case 3: alert.cancelOperation(nil)
                case 4:
                    alert.retry.performClick(nil)
                    alert.retry.performClick(nil)
                default:
                    enabled = false
                    controller.refreshFinderStatus(now: start + .seconds(7))
                    try expect(dialogs().isEmpty, "Switching off dismisses warning")
                    enabled = true
                    controller.refreshFinderStatus(now: start + .seconds(8))
                    controller.refreshFinderStatus(now: start + .seconds(13))
                    try expect(dialogs().count == 1, "New attempt can warn again")
                    running = true
                }
                controller.refreshFinderStatus(now: start + .seconds(15))
                try expect(dialogs().isEmpty && opened == (attempt < 4 ? 0 : 1), "Handle each action only once")
                try expect(screen.primary.isEnabled == running && controller.setupScreen === screen &&
                           !progress.finished, "Recovery enables Continue without advancing")
            }
        }
    }

    private static func wizardButtonContrast(_ directory: URL) throws {
        for page in [SetupPage.kindle, .sender, .amazon, .finder] {
            let screen = SetupScreen(page: page, address: "reader@kindle.com", sender: "sender@example.com")
            let button = screen.primary
            screen.appearance = NSAppearance(named: .darkAqua)
            button.isEnabled = false
            var inactive: CGFloat = 1
            screen.effectiveAppearance.performAsCurrentDrawingAppearance { inactive = luminance(button.fillColor) }
            button.isEnabled = true
            let active = luminance(button.fillColor)
            let text = luminance(button.captionColor)
            try expect(inactive < 0.07 && active > 0.76 && active < 0.88 &&
                       (active + 0.05) / (text + 0.05) > 10 &&
                       (active + 0.05) / (inactive + 0.05) > 7,
                       "Dark wizard action must be distinct from disabled and have dark text")
            screen.appearance = NSAppearance(named: .aqua)
            try expect(button.fillColor == KindleTheme.current.strong && button.captionColor == .white,
                       "Keep the original light appearance after switching back")
        }
    }

    private static func savedWizardSender(_ directory: URL) throws {
        let suite = UUID().uuidString
        let store = UserDefaults(suiteName: suite)!
        defer { store.removePersistentDomain(forName: suite) }
        let reader = KindleReader(name: "Kindle", address: "reader@kindle.com")
        let readers = KindleReaders(devices: [reader], defaultID: reader.id)
        let email = "shared@gmail.com"
        let client = GmailClient(config: .init(client_id: "test", client_secret: "test"), session: .shared)
        let progress = SetupProgress(store: store)
        store.set([email], forKey: "GoogleSenders")
        var requests = 0
        func make(_ address: String) -> KindleSettingsWindow {
            let window = KindleSettingsWindow(readers: readers, senderAddress: address, closesMail: false,
                initialProvider: SenderProvider.selected(for: address, in: store), googleClient: client)
            window.loadAccounts = { requests += 1; return [email] }
            window.connectedGmailAccounts = { [email] }
            window.authorizeSetupGmail = { _, _ in requests += 1; return email }
            window.onSaveSender = { _, _ in requests += 1 }
            window.beginSetup(progress)
            return window
        }
        func check(_ window: KindleSettingsWindow, _ expected: SenderProvider?) throws {
            guard let step = window.setupScreen, step.page == .sender,
                  let panel = step.subviews.compactMap({ $0 as? ProviderPanel }).first else {
                throw TestFailure(message: "Missing sender cards on wizard replay")
            }
            let chosen = panel.subviews.compactMap { $0 as? ProviderCard }.filter { $0.selectedProvider }
            try expect(step.primary.isEnabled == (expected != nil) && chosen.count == (expected == nil ? 0 : 1),
                       "Only a usable saved choice enables Continue")
            if let expected {
                try expect(step.picker?.verifiedAddress == email && chosen.first?.tag == (expected == .gmail ? 1 : 0) &&
                    chosen.first?.subviews.contains { ($0 as? NSTextField)?.stringValue == email } == true,
                    "Reuse the correct provider when Mail and Gmail share an address")
            }
        }
        for method in [SenderProvider.mail, .gmail] {
            method.save(for: email, in: store)
            progress.save(.ready)
            let window = make(email)
            defer { window.close() }
            window.restartSetup(NSMenuItem())
            window.setupScreen?.advance?()
            try check(window, method)
            window.setupScreen?.advance?()
            try expect(window.setupScreen?.page == .amazon && requests == 0, "Continue without reselecting or signing in")
            window.setupScreen?.back?()
            try check(window, method)
            progress.save(.sender)
            let restored = make(email)
            defer { restored.close() }
            try check(restored, method)
        }
        SenderProvider.mail.save(for: email, in: store)
        progress.save(.ready)
        let missing = make(email)
        defer { missing.close() }
        missing.refreshSenderConnection(from: ["different@example.com"])
        missing.restartSetup(NSMenuItem())
        missing.setupScreen?.advance?()
        try check(missing, nil)
        missing.setupSender(email, via: .mail)
        try check(missing, .mail)
    }

    private static func missingSenderRecovery(_ directory: URL) throws {
        let language = AppLanguage.current
        defer { AppLanguage.current = language }
        enum Action: CaseIterable { case close, cancel, escape, back, gmail, mail, mailOnly, decline }
        let reader = KindleReader(name:"Kindle",address:"reader@kindle.com")
        let second = KindleReader(name:"Work",address:"other@kindle.com")
        let readers = KindleReaders(devices:[reader,second],defaultID:reader.id)
        let books = [directory.appendingPathComponent("one.epub"),directory.appendingPathComponent("two.pdf")]
        let removed = "removed@example.org"
        let other = "other@example.org"
        let client = GmailClient(config:.init(client_id:"test",client_secret:"test"),session:.shared)
        for language in AppLanguage.allCases {
            AppLanguage.current = language
            for action in Action.allCases {
                let destination = action == .mail ? second : reader
                var queue = SendQueue()
                _ = queue.enqueue(.init(urls:books,readerID:action == .mail ? second.id : nil), readers:readers)
                let suite = UUID().uuidString
                let store = UserDefaults(suiteName:suite)!
                defer { store.removePersistentDomain(forName:suite) }
                let progress = SetupProgress(store:store)
                progress.save(.ready)
                let c = KindleSettingsWindow(readers:readers, senderAddress:removed, closesMail:false,
                    initialProvider:.mail, googleClient:action == .mailOnly ? nil : client)
                defer { c.close() }
                c.beginSetup(progress)
                var menu: AddressMenu?
                var saves = 0, opens = 0, sends = 0
                var decision: ((Bool)->Void)?
                var summary = ""
                c.connectedGmailAccounts = { [removed] }
                c.loadAccounts = { [other] }
                c.openExternalURL = { _ in opens += 1; return false }
                c.authorizeSetupGmail = { _,_ in opens += 1; return "unexpected@example.org" }
                c.presentSetupSenderMenu = { value,_,_ in menu = value }
                c.onSaveSender = { _,_ in saves += 1 }
                c.confirmResume = { alert,reply in summary = alert.informativeText; decision = reply }
                let expected = action == .gmail ? removed : other
                c.onResume = { selection, device, address in
                    sends += selection.urls == books && device == destination && address == expected ? 1 : 100
                }
                c.pause(queue.first!, needsSender:true)
                guard c.setupScreen == nil, let content = c.window?.contentView,
                      let alert = content.subviews.compactMap({$0 as? SetupRecoveryOverlay}).first else {
                    throw TestFailure(message:"Missing Mail sender needs a visible warning instead of the setup wizard")
                }
                try expect(c.waiting?.selection.urls == books && progress.finished && decision == nil &&
                           alert.retry.title == localized("Выбрать отправителя","Choose sender") &&
                           alert.subviews.flatMap(\.subviews).compactMap { $0 as? NSTextField }.contains { $0.stringValue == removed },
                           "Warn about the exact missing address without sending or restarting setup")
                switch action {
                case .close: alert.close.performClick(nil)
                case .cancel: alert.cancel.performClick(nil)
                case .escape: alert.cancelOperation(nil)
                default:
                    alert.retry.performClick(nil)
                    guard c.setupScreen == nil, let panel = content.subviews.compactMap({ $0 as? ProviderPanel }).first else {
                        throw TestFailure(message:"Show standalone provider cards without setup steps")
                    }
                    try expect(panel.subviews.compactMap { $0 as? NSTextField }.contains {
                        $0.stringValue == localized("Выбери отправителя","Choose a sender")
                    } && !panel.subviews.compactMap { $0 as? ProviderCard }.contains { $0.selectedProvider } &&
                        c.waiting?.selection.urls == books && menu == nil, "Wait for an explicit sender choice")
                    if action == .back {
                        panel.subviews.compactMap { $0 as? NSButton }.first { !($0 is ProviderCard) }?.performClick(nil)
                    } else {
                        panel.choose?(action == .gmail)
                        try waitForUI("Show existing accounts before adding a new one") { menu != nil }
                        try expect(menu?.items.first?.title == expected && decision == nil, "Offer the existing sender")
                        menu?.performActionForItem(at:0)
                        try expect(panel.superview == nil && c.setupScreen == nil && saves == 1 && decision != nil &&
                                   sends == 0 && summary.contains(expected) && summary.contains(destination.address) &&
                                   c.senderProvider == (action == .gmail ? .gmail : .mail),
                                   "Confirm the new choice before resuming the pending files")
                        decision?(action != .decline)
                        decision?(true)
                    }
                }
                let chose = [.mail,.mailOnly,.gmail,.decline].contains(action)
                try expect(alert.superview == nil && c.waiting == nil && progress.finished && c.setupScreen == nil &&
                           opens == 0 && saves == (chose ? 1 : 0) && sends == (chose && action != .decline ? 1 : 0),
                           "Back or dismissal releases the queue and confirmation sends exactly once")
            }
        }
    }

    private static func manualSetupReview(_ directory: URL) throws {
        let saved = AppLanguage.current
        let suite = UUID().uuidString
        let store = UserDefaults(suiteName: suite)!
        defer { AppLanguage.current = saved; store.removePersistentDomain(forName: suite) }
        let progress = SetupProgress(store: store)
        let reader = KindleReader(name: "Kindle", address: "reader@kindle.com")
        let sender = "sender@example.com"
        let pair = SetupChecks.pair(sender: sender, recipient: reader.address)
        progress.approve(pair)
        progress.save(.ready)
        var opened = 0
        var writes = 0
        func make(_ previous: KindleSettingsWindow? = nil) -> KindleSettingsWindow {
            let c = KindleSettingsWindow(readers: .init(devices: [reader], defaultID: reader.id),
                                         senderAddress: sender, closesMail: true, replacing: previous)
            c.manageFinder = { opened += 1 }
            if let previous { c.finderEnabled = previous.finderEnabled; c.finderRunning = previous.finderRunning }
            c.onSaveReaders = { _ in writes += 1 }
            c.onSaveSender = { _,_ in writes += 1 }
            c.beginSetup(progress, replacing: previous)
            return c
        }
        let app = NSApplication.shared
        let previousMenu = app.mainMenu
        defer { app.mainMenu = previousMenu }
        for locale in AppLanguage.allCases {
            AppLanguage.current = locale
            installMainMenu(in: app)
            let minimize = app.mainMenu?.items.last?.submenu?.items.first
            try expect(minimize?.action == #selector(NSWindow.performMiniaturize(_:)) && minimize?.keyEquivalent == "m",
                       "Cmd-M minimizes the window")
            let command = app.mainMenu?.items.first?.submenu?.items.first
            try expect(command?.title == localized("Открыть мастер настройки…", "Open Setup Wizard…") &&
                       command?.action == #selector(KindleSettingsWindow.restartSetup(_:)), "Setup menu title and action")
        }
        AppLanguage.current = saved
        func hasTitle(_ controller: KindleSettingsWindow, _ title: String) -> Bool {
            controller.setupScreen?.subviews.contains { ($0 as? NSTextField)?.stringValue == title } == true
        }
        let initial = make()
        try expect(initial.setupScreen == nil, "Ordinary launch opens settings")
        initial.restartSetup(NSMenuItem())
        try expect(initial.setupScreen?.address.stringValue == reader.address, "Reuse Kindle")
        initial.setupScreen?.advance?()
        try expect(initial.setupScreen?.picker?.caption.stringValue == sender, "Reuse sender")
        initial.setupSender(sender)
        initial.setupScreen?.advance?()
        try expect(initial.setupScreen?.page == .amazon && progress.approved(pair), "Do not forget approval")
        AppLanguage.current = .english
        let english = make(initial)
        try expect(english.setupScreen?.page == .amazon &&
                   english.setupScreen?.subviews.compactMap({ $0 as? NSTextField }).contains(where: {
                       $0.stringValue.contains(sender)
                   }) == true, "Keep Amazon sender on language change")
        english.setupScreen?.advance?()
        english.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
        try checkFinderInstructions(english, opened: false)
        try expect(opened == 0 && hasTitle(english, "Enable the Finder extension"), "Disabled extension on entry")
        english.setupScreen?.finderSettingsLink?.performClick(nil)
        english.finderRunning = { true }
        english.finderEnabled = { true }
        english.refreshFinderStatus()
        returnToSetup(english)
        try checkFinderInstructions(english, opened: true)
        AppLanguage.current = .russian
        let c = make(english)
        try checkFinderInstructions(c, opened: true)
        try expect(c.setupScreen?.primary.isEnabled == true && opened == 1, "Opening survives language change")
        c.setupScreen?.back?()
        try expect(c.setupScreen?.page == .amazon, "Back to Amazon")
        c.setupScreen?.advance?()
        c.finderEnabled = { false }
        try checkFinderInstructions(c, opened: true)
        returnToSetup(c)
        try checkFinderInstructions(c, opened: false)
        try expect(c.setupScreen?.primary.isEnabled == false, "New visit without extension starts disabled")
        c.setupScreen?.finderSettingsLink?.performClick(nil)
        c.finderEnabled = { true }
        c.refreshFinderStatus()
        returnToSetup(c)
        try checkFinderInstructions(c, opened: true)
        c.setupScreen?.primary.performClick(nil)
        try expect(opened == 2, "Only the links opened settings")
        try expect(c.setupScreen?.page == .ready, "Ready after checking")
        c.setupScreen?.primary.performClick(nil)
        try expect(!c.isReplayingSetup && c.setupScreen == nil && progress.finished && writes == 0, "Finish without rewriting accounts")
        c.restartSetup(NSMenuItem())
        c.setupScreen?.advance?()
        c.close()
        let reopened = make()
        defer { reopened.close() }
        try expect(reopened.setupScreen == nil && !reopened.isReplayingSetup && progress.approved(pair) && progress.finished,
                   "Closing a review preserves completed setup")
        progress.save(.sender)
        let automatic = make()
        defer { automatic.close() }
        automatic.setupSender(sender)
        automatic.setupScreen?.advance?()
        try expect(automatic.setupScreen?.page == .finder && !progress.finished, "Approved sender still needs Finder")
        let restored = make()
        defer { restored.close() }
        returnToSetup(restored)
        returnToSetup(restored)
        try checkFinderInstructions(restored, opened: false)
        try expect(restored.setupScreen?.primary.isEnabled == false && !progress.finished, "Unknown status permits retry")
    }

    private static func settingsRevealLayout(_ directory: URL) throws {
        let saved = AppLanguage.current
        defer { AppLanguage.current = saved }
        for language in AppLanguage.allCases {
            AppLanguage.current = language
            let ready = SetupScreen(page: .ready, address: "", sender: "")
            let settings = NSView(frame: KindleSettingsWindow.Layout.bounds)
            let footer = DonationFooter(frame: NSRect(x: 28, y: 0, width: 432, height: DonationFooter.height))
            settings.addSubview(footer)
            let footerTop = settings.bounds.height - footer.frame.maxY
            let reveal = SettingsReveal(from: ready, to: settings)
            ready.addSubview(reveal)
            let start = ready.bounds.height
            let end = settings.bounds.height
            for sample in 0...Int(start - end) {
                let progress = CGFloat(sample) / (start - end)
                ready.setFrameSize(NSSize(width: ready.bounds.width, height: start + (end - start) * progress))
                try expect(reveal.frame.minY == 0 &&
                           abs(reveal.frame.maxY - ready.bounds.height) < 0.01 &&
                           abs(settings.frame.maxY - reveal.bounds.height) < 0.01 &&
                           ready.bounds.height - ready.convert(footer.bounds, from: footer).maxY == footerTop &&
                           settings.frame.size == KindleSettingsWindow.Layout.bounds.size &&
                           abs(reveal.alphaValue - progress) < 0.01, "Top, footer and fade follow the same frame")
            }
        }
    }

    private static func deferredFinderPrompt(_ directory: URL) throws {
        let suite = UUID().uuidString
        let store = UserDefaults(suiteName: suite)!
        defer { store.removePersistentDomain(forName: suite) }
        let setup = SetupProgress(store: store)
        setup.save(.finder)
        try expect(!setup.hasPendingUpdatePrompt, "Never ask during setup")
        setup.save(.ready)
        let nextLaunch = SetupProgress(store: UserDefaults(suiteName: suite)!)
        try expect(nextLaunch.hasPendingUpdatePrompt, "Early quit must preserve the unanswered prompt")
        for choice in [false, true] {
            store.set(choice, forKey: "SUEnableAutomaticChecks")
            try expect(!nextLaunch.hasPendingUpdatePrompt, "Both Sparkle choices suppress another prompt")
        }
        store.removeObject(forKey: "SUEnableAutomaticChecks")
        nextLaunch.didStartUpdatePrompt()
        nextLaunch.save(.ready)
        try expect(!nextLaunch.hasPendingUpdatePrompt, "Replaying setup must not rearm the prompt")
        store.removePersistentDomain(forName: suite)
        store.set(SetupPage.ready.rawValue, forKey: SetupProgress.key)
        try expect(!setup.hasPendingUpdatePrompt, "Existing installations have no interrupted setup prompt")
    }

    private static func updatePromptTiming(_ directory: URL) throws {
        let suite = UUID().uuidString
        let store = UserDefaults(suiteName: suite)!
        defer { store.removePersistentDomain(forName: suite) }
        let progress = SetupProgress(store: store)
        let reader = KindleReader(name: "Kindle", address: "reader@kindle.com")
        let readers = KindleReaders(devices: [reader], defaultID: reader.id)
        let sender = "sender@example.com"
        progress.approve(SetupChecks.pair(sender: sender, recipient: reader.address))
        var starts: [String: ContinuousClock.Instant] = [:]
        var count = 0
        func make(_ name: String, replacing old: KindleSettingsWindow? = nil) -> KindleSettingsWindow {
            let c = KindleSettingsWindow(readers: readers, senderAddress: sender, closesMail: false, replacing: old)
            c.finderEnabled = { true }
            c.finderRunning = { true }
            c.beginSetup(progress, replacing: old)
            c.onReadyForUpdates = { starts[name] = .now; count += 1 }
            c.window?.alphaValue = 0
            c.show()
            return c
        }
        progress.save(.finder)
        let finalScreen = make("final")
        defer { finalScreen.close() }
        let finalStart = ContinuousClock.now
        finalScreen.setupScreen?.advance?()
        try expect(finalScreen.setupScreen?.page == .ready, "Show the final page before asking")
        progress.save(.finder)
        let c = make("initial")
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        try expect(c.setupScreen?.page == .finder && count == 0, "No updater on resumed setup")
        let start = ContinuousClock.now
        c.setupScreen?.advance?()
        try expect(c.setupScreen?.page == .ready && count == 0, "No prompt on entering completion")
        c.setupScreen?.finish?()
        let settings = make("settings", replacing: c)
        defer { settings.close() }
        progress.save(.finder)
        let closed = make("closed")
        closed.setupScreen?.advance?()
        closed.close()
        try expect(progress.hasPendingUpdatePrompt, "Closing during the delay leaves a Finder fallback")
        progress.save(.finder)
        let pending = make("pending")
        defer { pending.close() }
        var decision: ((Bool) -> Void)?
        pending.confirmResume = { _, reply in decision = reply }
        var queue = SendQueue()
        let book = try makeFile(directory, name: "pending.epub")
        _ = queue.enqueue(.init(urls: [book]), readers: readers)
        pending.pause(queue.first!)
        pending.setupScreen?.advance?()
        try expect(decision != nil && pending.setupScreen == nil, "Finder confirmation replaces completion")
        let reopened = make("reopen")
        defer { reopened.close() }
        let timeout = ContinuousClock.now + .seconds(7)
        while (starts["settings"] == nil || starts["final"] == nil) && ContinuousClock.now < timeout {
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
        guard let shown = starts["final"], let ready = starts["settings"], let existing = starts["reopen"] else {
            throw TestFailure(message: "Updater never started")
        }
        try expect(shown - finalStart >= .seconds(5) && finalScreen.setupScreen?.page == .ready,
                   "Wait at least five seconds without requiring a click on Open settings")
        try expect(ready - start >= .seconds(5) && existing < ready && count == 3,
                   "Keep the five-second delay through settings, suppress closed and pending windows")
        decision?(false)
        settings.beginSetup(progress, showCompletion: true)
        settings.setupScreen?.finish?()
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        try expect(count == 3, "No second request on replay or immediately after a pending send")
    }

    private static func settingsAfterSetup(_ directory: URL) throws {
        let saved = AppLanguage.current
        let suite = UUID().uuidString
        let store = UserDefaults(suiteName: suite)!
        defer { AppLanguage.current = saved; store.removePersistentDomain(forName: suite) }
        let progress = SetupProgress(store: store)
        let reader = KindleReader(name: "Kindle", address: "reader@kindle.com")
        func make(_ previous: KindleSettingsWindow? = nil) -> KindleSettingsWindow {
            let controller = KindleSettingsWindow(readers: .init(devices: [reader], defaultID: reader.id),
                                                  senderAddress: "sender@example.com", closesMail: false, replacing: previous,
                                                  donationImage: NSImage(contentsOfFile: "Assets/DonationQR.png"))
            controller.beginSetup(progress, replacing: previous)
            controller.window?.alphaValue = 0
            controller.show()
            return controller
        }
        func check(_ controller: KindleSettingsWindow, _ stage: String) throws {
            guard controller.setupScreen == nil, let window = controller.window, let content = window.contentView,
                  let header = content.subviews.first(where: { $0 is HeaderBackground }) else {
                throw TestFailure(message: "Missing settings header: " + stage)
            }
            let expected = KindleSettingsWindow.Layout.bounds
            try expect(content.bounds == expected && window.frame.size == window.frameRect(forContentRect: expected).size &&
                       header.frame.maxY == content.bounds.maxY && header.frame.width == expected.width,
                       "Settings size and flush header (" + stage + "): " + String(describing: content.bounds.size) +
                       ", top gap " + String(describing: content.bounds.maxY - header.frame.maxY))
            try expect(content.subviews.filter { !$0.isHidden }.allSatisfy { $0.frame.minY >= 0 && $0.frame.maxY <= expected.maxY },
                       "Settings controls fit: " + stage)
        }
        for language in AppLanguage.allCases {
            AppLanguage.current = language
            store.removePersistentDomain(forName: suite)
            progress.save(.amazon)
            let resumed = make()
            defer { resumed.close() }
            try expect(resumed.setupScreen?.page == .amazon && resumed.window!.frame.height > KindleSettingsWindow.Layout.bounds.height,
                       "Resume on the taller Amazon step")
            resumed.setupScreen?.advance?()
            returnToSetup(resumed)
            try checkFinderInstructions(resumed, opened: false)
            resumed.manageFinder = {}
            resumed.setupScreen?.finderSettingsLink?.performClick(nil)
            resumed.finderRunning = { true }
            resumed.finderEnabled = { true }
            resumed.refreshFinderStatus()
            returnToSetup(resumed)
            try checkFinderInstructions(resumed, opened: true)
            try expect(resumed.setupScreen?.primary.title == localized("Продолжить", "Continue") && !progress.finished, "Explicit completion")
            resumed.setupScreen?.advance?()
            try expect(resumed.setupScreen?.page == .ready, "Completed setup")
            guard let ready = resumed.setupScreen, let footer = ready.subviews.compactMap({ $0 as? DonationFooter }).first else {
                throw TestFailure(message: "Missing support block after setup")
            }
            let support = footer.subviews.compactMap { $0 as? DonationButton }
            try expect(footer.frame.minY == 0 &&
                       footer.frame.maxY == KindleSettingsWindow.Layout.footerHeight &&
                       ready.bounds.height == 576 && ready.primary.frame.minY > footer.frame.maxY &&
                       footer.frame.midX == ready.bounds.midX && support.count == 2 &&
                       support.contains { $0.image != nil && $0.frame.size == NSSize(width: 96, height: 96) } &&
                       footer.subviews.contains { ($0 as? NSBox)?.boxType == .separator } &&
                       support.allSatisfy { footer.bounds.contains($0.frame) }, "Same support block below primary button")
            var destinations: [URL] = []
            resumed.openExternalURL = { destinations.append($0); return true }
            for button in support { button.performClick(nil) }
            try expect(destinations.count == 2 && destinations.allSatisfy {
                $0.absoluteString == "https://boosty.to/its_too_much/donate?qr=true"
            }, "Check both donation actions with an injected URL handler")
            var external = false
            resumed.openExternalURL = { _ in external = true; return false }
            resumed.manageFinder = { external = true }
            let originalFooterFrame = footer.frame
            let originalFrame = resumed.window!.frame
            resumed.setupScreen?.primary.performClick(nil)
            try expect(resumed.window!.frame.maxY == originalFrame.maxY &&
                       resumed.window!.frame.minX == originalFrame.minX &&
                       resumed.window!.frame.width == originalFrame.width &&
                       resumed.window?.contentView?.subviews.contains(where: { $0 is SettingsReveal }) == false,
                       "Settings keep the window origin and width after transition")
            try expect(!external && progress.finished, "Finish shows app settings without opening other apps")
            try check(resumed, "after setup")
            let snapshot = store.persistentDomain(forName: suite) as NSDictionary?
            resumed.beginSetup(progress, showCompletion: true)
            try expect(resumed.setupScreen?.page == .ready, "Replay completion without repeating setup")
            resumed.setupScreen?.primary.performClick(nil)
            try check(resumed, "after replay")
            resumed.beginSetup(progress, reviewAmazon: true)
            guard let review = resumed.setupScreen, review.page == .amazon,
                  let notice = review.subviews.first(where: { $0.identifier?.rawValue == "AmazonNotice" }),
                  let label = notice.subviews.compactMap({$0 as? NSTextField}).first else {
                throw TestFailure(message: "Review Amazon without resetting the wizard")
            }
            let styled = NSAttributedString(attributedString: label.attributedStringValue)
            resumed.window?.makeFirstResponder(review.primary)
            resumed.window?.makeFirstResponder(label)
            try expect(label.currentEditor() == nil && resumed.window?.firstResponder !== label &&
                       label.attributedStringValue.isEqual(to: styled), "Focus cannot flatten the Amazon path")
            resumed.window?.makeFirstResponder(nil)
            review.finish?()
            // Simulate an already configured Mac. A previous completion never
            // authorizes Continue, and neither does returning from another app.
            for _ in 0..<2 {
                resumed.beginSetup(progress, reviewFinder: true)
                resumed.finderEnabled = { false }
                let frameBeforeReview = resumed.window!.frame
                returnToSetup(resumed)
                try checkFinderInstructions(resumed, opened: false)
                resumed.setupScreen?.advance?()
                try checkFinderInstructions(resumed, opened: false)
                resumed.manageFinder = {}
                resumed.setupScreen?.finderSettingsLink?.performClick(nil)
                resumed.finderEnabled = { true }
                resumed.refreshFinderStatus()
                try checkFinderInstructions(resumed, opened: true)
                returnToSetup(resumed)
                try checkFinderInstructions(resumed, opened: true)
                try expect(resumed.window!.frame == frameBeforeReview, "Finder activation never changes layout")
                resumed.setupScreen?.primary.performClick(nil)
                try expect(resumed.setupScreen?.page == .ready, "Continue completes each review")
                resumed.setupScreen?.finish?()
            }
            try expect(snapshot == store.persistentDomain(forName: suite) as NSDictionary?, "Replay preserves saved data")
            guard let settingsFooter = resumed.window?.contentView?.subviews.compactMap({ $0 as? DonationFooter }).first else {
                throw TestFailure(message: "Settings must retain their own support block")
            }
            try expect(!settingsFooter.isHidden && settingsFooter !== footer && settingsFooter.frame == originalFooterFrame &&
                       settingsFooter.subviews.compactMap { ($0 as? NSTextField)?.stringValue } ==
                       footer.subviews.compactMap { ($0 as? NSTextField)?.stringValue } &&
                       settingsFooter.link.title == footer.link.title, "Same support content and layout in both windows")
            resumed.window?.orderOut(nil)
            resumed.show()
            try check(resumed, "reopen")
            resumed.close()
            let direct = make()
            try check(direct, "direct launch")
            AppLanguage.current = language == .english ? .russian : .english
            let translated = make(direct)
            defer { translated.close() }
            try check(translated, "language switch")
        }
    }

    private static func setupLanguageAndFocus(_ directory: URL) throws {
        let saved = AppLanguage.current
        let suite = UUID().uuidString
        let store = UserDefaults(suiteName: suite)!
        defer { AppLanguage.current = saved; store.removePersistentDomain(forName: suite) }
        let progress = SetupProgress(store: store)
        AppLanguage.current = .russian
        func make(_ previous: KindleSettingsWindow? = nil) -> KindleSettingsWindow {
            KindleSettingsWindow(readers: .init(devices: []), senderAddress: "", closesMail: false, replacing: previous)
        }
        var controller = make()
        let window = controller.window!
        defer { controller.close() }
        controller.beginSetup(progress)
        controller.show()
        let frame = window.frame
        for language in [AppLanguage.english, .russian] {
            let previous = controller
            let field = previous.setupScreen!.address
            guard let editor = field.currentEditor() else { throw TestFailure(message: "Empty Kindle field has no caret") }
            try expect(window.firstResponder === editor && editor.selectedRange.length == 0, "Empty Kindle field ready for typing")
            AppLanguage.current = language
            controller = make(previous)
            try expect(window.frame == frame && window.contentView === previous.setupScreen, "Do not show settings between translations")
            controller.beginSetup(progress, replacing: previous)
            controller.show()
            try expect(window.frame == frame && controller.setupScreen?.page == .kindle, "No resize on language switch")
        }
        controller.setupScreen?.finish?()
        try expect(window.contentView?.bounds == KindleSettingsWindow.Layout.bounds, "Localized settings restored")
    }

    private static func languageWindowFocus(_ directory: URL) throws {
        let saved = AppLanguage.current
        defer { AppLanguage.current = saved }
        AppLanguage.current = .russian
        func makeSettings(_ previous: KindleSettingsWindow? = nil) -> KindleSettingsWindow {
            KindleSettingsWindow(readers: KindleReaders(devices: []), senderAddress: "sender@example.com",
                                 closesMail: true, replacing: previous)
        }
        var controller = makeSettings()
        guard let window = controller.window else { throw TestFailure(message: "Нет окна настроек") }
        window.animationBehavior = .none
        controller.show()
        window.setFrameOrigin(NSPoint(x: window.frame.minX + 16, y: window.frame.minY + 10))
        let frame = window.frame
        let key = window.isKeyWindow
        for language in [AppLanguage.english, .russian] {
            guard let picker = window.contentView?.subviews.flatMap(\.subviews)
                .first(where: { $0.identifier?.rawValue == "LanguageTabs" }) as? NSSegmentedControl,
                  let index = AppLanguage.allCases.firstIndex(of: language) else {
                throw TestFailure(message: "Нет выбора языка")
            }
            controller.onLanguageChange = { selected in
                AppLanguage.current = selected
                controller = makeSettings(controller)
                controller.show()
            }
            picker.selectedSegment = index
            _ = picker.sendAction(picker.action, to: picker.target)
            try expect(AppLanguage.current == language && KindleTheme.current == .matcha &&
                       controller.window === window && window.delegate === controller &&
                       window.isVisible && (!key || window.isKeyWindow) && window.frame.minX == frame.minX &&
                       window.level == .normal, "При смене языка должны сохраняться окно, фокус и Матча")
        }
        var closed = false
        controller.onClose = { closed = true }
        controller.close()
        try expect(closed && !window.isVisible, "Окно должно закрываться сразу после смены языка")
    }

    private static func languageAndFinder(_ directory: URL) throws {
        defer { AppLanguage.current = .russian; KindleTheme.current = .matcha }
        let suite = "KindleTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        try expect(AppLanguage.load(in: directory) == .russian && KindleTheme.load(from: defaults) == .matcha,
                   "По умолчанию должны быть выбраны русский и Matcha")
        let file = try makeFile(directory, name: "sample.txt", bytes: 42)
        let ru = KindleSettingsWindow(readers: KindleReaders(devices: []), senderAddress: "sender@example.com", closesMail: true)
        guard let content = ru.window?.contentView, let form = addressForm(in: content),
              let address = form.subviews.compactMap({$0 as? NSTextField}).first(where: {$0.isEditable}),
              let picker = content.subviews.flatMap({ $0.subviews }).first(where: { $0.identifier?.rawValue == "LanguageTabs" }) as? NSSegmentedControl else {
            throw TestFailure(message: "Нет переключателя языка")
        }
        try expect(!content.subviews.contains { $0 is NSPopUpButton } && picker.segmentCount == 2 &&
                   picker.trackingMode == .selectOne && picker.segmentDistribution == .fillEqually &&
                   picker.label(forSegment: 0) == "RU" && picker.label(forSegment: 1) == "ENG" &&
                   picker.toolTip(forSegment: 0) == "Русский" && picker.toolTip(forSegment: 1) == "English",
                   "Нужны два равных сегмента RU и ENG с полными названиями языков")
        _ = picker.sendAction(picker.action, to: picker.target)
        try expect(picker.isSelected(forSegment: 0) && !picker.isSelected(forSegment: 1),
                   "Текущий язык нельзя отключить повторным нажатием")
        address.stringValue = "draft@kindle.com"
        ru.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: address))
        var saved = false
        ru.onSaveReaders = { _ in saved = true }
        ru.onLanguageChange = { AppLanguage.current = $0 }
        picker.selectedSegment = 1
        _ = picker.sendAction(picker.action, to: picker.target)
        try expect(AppLanguage.current == .english, "English должен применяться сразу")
        try AppLanguage.current.save(in: directory)
        try expect(AppLanguage.load(in: directory) == .english, "Язык не сохранён")
        let en = KindleSettingsWindow(readers: KindleReaders(devices: []), senderAddress: "sender@example.com", closesMail: true)
        en.restoreViewState(from: ru)
        guard let window = en.window, let view = window.contentView, let fields = addressForm(in: view),
              let guide = view.subviews.compactMap({$0 as? NSButton}).first(where: {$0.title == "Guide"}),
              let palette = view.subviews.first(where: {$0.identifier?.rawValue == "AppearanceRows"}) else {
            throw TestFailure(message: "Не найден английский интерфейс")
        }
        try expect(!saved && fields.subviews.compactMap({ $0 as? NSTextField }).contains {
            $0.accessibilityLabel() == "Kindle address" && $0.stringValue == "draft@kindle.com"
        }, "Переключение языка не должно терять или сохранять черновик")
        try expect(window.title == "Drop2Read" && fields.subviews.compactMap({$0 as? NSButton}).contains {
            $0.toolTip?.contains("Amazon account") == true
        }, "Подсказки и заголовки должны переводиться при переключении")
        window.animationBehavior = .none
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        guide.performClick(nil)
        guard let sheet = window.attachedSheet, let dialog = sheet.contentView,
              let scroll = dialog.subviews.compactMap({$0 as? NSScrollView}).first,
              let text = scroll.documentView?.subviews.compactMap({ $0 as? NSTextView }).first,
              let close = dialog.subviews.compactMap({$0 as? NSButton}).first else {
            throw TestFailure(message: "Нет английской инструкции")
        }
        try checkGuideAlignment(dialog, text, close, gmailAvailable: false)
        try expect(plainGuide(text.string).hasPrefix("About the app\n") && plainGuide(text.string).contains("switch between them as needed") &&
                   plainGuide(text.string).contains("Limits") && !plainGuide(text.string).contains("Delivery status") && plainGuide(text.string).contains("control Mail") &&
                   plainGuide(text.string).contains("Add Sender Address") && plainGuide(text.string).contains("up to \(KindleSelection.maxAttachments) files") &&
                   plainGuide(text.string).contains("over \(KindleSelection.maxMegabytes) MB") && !plainGuide(text.string).contains("Почт") &&
                   close.accessibilityLabel() == "Close", "Инструкция и закрытие должны быть на английском")
        sheet.animationBehavior = .none
        close.performClick(nil)
        let removal = KindleSettingsWindow.kindleRemovalAlert(for: "reader@kindle.com")
        try expect(removal.messageText == "Remove Kindle address?" &&
                   removal.informativeText == "reader@kindle.com will be removed from your list of Kindles." &&
                   removal.buttons.map { $0.title } == ["Cancel", "Remove"],
                   "Диалог удаления должен учитывать язык")
        guard let englishTabs = palette.subviews.first(where: { $0.identifier?.rawValue == "LanguageTabs" }) as? NSSegmentedControl,
              let russianRow = picker.superview, let ruWindow = ru.window else {
            throw TestFailure(message: "Нет строки языка")
        }
        try expect(!englishTabs.isSelected(forSegment: 0) && englishTabs.isSelected(forSegment: 1),
                   "Активный сегмент должен соответствовать языку")
        for (host, row, languages) in [(window, palette, englishTabs), (ruWindow, russianRow, picker)] {
            guard let root = host.contentView, let form = addressForm(in: root),
                  let languageLabel = row.subviews.compactMap({ $0 as? NSTextField }).first,
                  let switchRow = root.subviews.first(where: { $0.identifier?.rawValue == "SoundRow" }),
                  let field = form.subviews.compactMap({ $0 as? NSTextField }).first(where: {
                      ["Адрес Kindle", "Kindle address"].contains($0.stringValue)
                  }) else { throw TestFailure(message: "Нет заголовков настроек") }
            let footerLabels = root.subviews.flatMap { $0.subviews }.compactMap { $0 as? NSTextField }
            try expect(!footerLabels.contains { $0.stringValue.contains("SurfCoffee") } &&
                       !footerLabels.contains { $0.stringValue.contains("Boosty.") }, "Проверка текста поддержки на обоих языках")
            try expect(row.subviews.filter { !$0.isHidden }.count == 2 && languageLabel.stringValue == (host === window ? "Language" : "Язык") &&
                       languageLabel.font == field.font && languageLabel.textColor == field.textColor &&
                       row.convert(languageLabel.frame, to: root).minX == form.convert(field.frame, to: root).minX,
                       "В строке оформления нужны только подпись языка и переключатель")
            let height = root.frame.height
            try expect(height == (host === window ? 566 : 568), "Ссылка в шапке не увеличивает окно настроек")
            for width: CGFloat in [488,360,410,488] {
                host.setContentSize(NSSize(width: width, height: height))
                root.layoutSubtreeIfNeeded()
                let gap = switchRow.frame.minY + 3.5 - row.frame.maxY
                try expect((18...19).contains(gap) && row.frame.height == 30 &&
                           row.bounds.contains(languages.frame) && languages.frame.minX > languageLabel.frame.maxX &&
                           abs(languages.frame.midY - languageLabel.frame.midY) <= 0.5,
                           "Между звуком и выбором языка не должно быть пустой строки")
            }
        }
        try expect(MailDeliveryStatus.sent.title == "Sent" &&
                   MailDeliveryStatus.outbox.title == "Sending" && MailDeliveryStatus.notSent.title == "Sending failed",
                   "Статусы текущей отправки должны переводиться")
        let split = FinderSendCommand(urls: Array(repeating: file, count: 26))
        try expect(split.title == "Send to Kindle (2 emails)",
                   "Число писем в английском меню Finder")
        en.onLanguageChange = { AppLanguage.current = $0 }
        englishTabs.selectedSegment = 0
        _ = englishTabs.sendAction(englishTabs.action, to: englishTabs.target)
        try expect(AppLanguage.current == .russian, "Вкладка RU должна вернуть русский")
        for language in [AppLanguage.english, .russian, .english, .russian] {
            try language.save(in: directory)
            AppLanguage.current = .load(in: directory)
            let command = FinderSendCommand(urls: [file])
            let menu = command.makeMenu(target: en, send: NSSelectorFromString("testSend:"), selectionTag: 1)
            try expect(menu.numberOfItems == 1 && menu.items[0].isEnabled &&
                       menu.items[0].title == (language == .russian ? "Отправить в Kindle" : "Send to Kindle"),
                       "В Finder должна оставаться одна команда на выбранном языке")
        }
    }

    private static func sparkIcon(_ directory: URL) throws {
        for theme in interfaceThemes {
            let bitmap = NSBitmapImageRep(cgImage: KindleIcon.render(theme))
            func white(_ x: Int, _ y: Int) -> Bool {
                guard let pixel = bitmap.colorAt(x: x, y: 1023 - y)?.usingColorSpace(.sRGB) else { return false }
                return min(pixel.redComponent, pixel.greenComponent, pixel.blueComponent, pixel.alphaComponent) > 0.96
            }
            try expect(white(300, 537) && white(512, 252) && white(512, 798) && white(512, 537),
                       "Сохраняются корпус и белый центр искры")
            for sign in [-1, 1] {
                try expect(white(512 + sign * 88, 537) && white(512, 537 + sign * 88) &&
                           !white(512 + sign * 118, 537) && !white(512, 537 + sign * 118) &&
                           !white(512 + sign * 44, 537 + sign * 44),
                           "У искры четыре узких луча с радиусом 112 и вогнутые стороны")
            }
            for y in [656, 584, 512, 440] {
                try expect(!white(395, y), "На экране не должно остаться прежних строк")
            }
        }
        let icon = KindleGlyph.toolbarImage
        guard let data = icon.tiffRepresentation, let rep = NSBitmapImageRep(data: data) else {
            throw TestFailure(message: "Не удалось отрисовать значок Finder")
        }
        let x = rep.pixelsWide / 2, y = rep.pixelsHigh / 2
        try expect(icon.isTemplate && (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.8 &&
                   (rep.colorAt(x: x / 2, y: y)?.alphaComponent ?? 1) < 0.1,
                   "В Finder нужна одноцветная искра без фоновой плитки")
    }

    private static func headerIconLayout(_ directory: URL) throws {
        defer { AppLanguage.current = .russian }
        for language in AppLanguage.allCases {
            AppLanguage.current = language
            try checkHeaderIcon()
        }
    }

    private static func checkHeaderIcon() throws {
        let controller = KindleSettingsWindow(readers: KindleReaders(devices: []), senderAddress: "", closesMail: false)
        guard let window = controller.window, let content = window.contentView,
              let header = content.subviews.first(where: { $0.identifier?.rawValue == "HeaderBackground" }),
              let link = content.subviews.compactMap({ $0 as? NSButton }).first(where: { $0.title == localized("Инструкция", "Guide") }) else {
            throw TestFailure(message: "Шапка или ссылка не найдены")
        }
        let labels = content.subviews.compactMap { $0 as? NSTextField }
        let addressHelp = localized("Где найти адрес Kindle", "Where to find your Kindle address")
        let path = localized("«Все настройки» → «Ваша учётная запись» → «Адрес электронной почты Kindle»",
                             "All Settings → Your Account → Send to Kindle Email")
        guard let info = content.subviews.flatMap(\.subviews).compactMap({ $0 as? NSButton })
            .first(where: { $0.accessibilityLabel() == addressHelp }),
              let message = info.toolTip, let view = controller.helpContent(message, width: 294)?.view,
              let text = view.subviews.first as? NSTextView, let layout = text.layoutManager,
              let container = text.textContainer else { throw TestFailure(message: "Missing Kindle help") }
        try expect(plainGuide(message).contains(path) && view.bounds.contains(text.frame) &&
                   layout.usedRect(for: container).maxY <= text.bounds.height,
                   "Localized Kindle path fits address help")
        let frames = labels.map(\.frame)
        let linkFrame = link.frame
        window.animationBehavior = .none
        controller.show()
        defer { if window.isVisible { window.close() } }
        let controls = content.subviews.flatMap(\.subviews)
        let pickers = controls.compactMap { $0 as? NSSegmentedControl }
        try expect(pickers.count == 1 && pickers.first?.identifier?.rawValue == "LanguageTabs" &&
                   !controls.contains { $0.identifier?.rawValue == "HeaderPicker" ||
                       ["Шапка", "Header"].contains(($0 as? NSTextField)?.stringValue ?? "") },
                   "Должен остаться только выбор языка без подписи и переключателя шапки")
        let originalOpacity: [CGFloat] = [0.26, 0.35, 0.29, 0.44, 0.30]
        try expect(zip(HeaderBackground.sparks, originalOpacity).allSatisfy { abs($0.alpha - $1 * 0.5525) < 0.00001 } &&
                   HeaderBackground.sparks.map(\.diameter) == [21, 50, 24, 13, 11],
                   "Размеры и контраст пяти искр в шапке")
        let large = HeaderBackground.sparks[1]
        try expect(large.y + large.diameter / 2 <= 72 && large.x + large.diameter / 2 == 376 - 24,
                   "Большая звезда выше текста, в 24 пт от RU/EN")
        let centers: [(CGFloat, CGFloat)] = [(253, 72), (327, 47), (411, 54), (450, 28), (277, 28)]
        for width: CGFloat in [488, 410, 360, 488] {
            window.setContentSize(NSSize(width: width, height: content.bounds.height))
            content.layoutSubtreeIfNeeded()
            try expect(labels.map(\.frame) == frames && link.frame == linkFrame &&
                       content.hitTest(NSPoint(x: link.frame.midX, y: link.frame.midY)) === link &&
                       content.hitTest(NSPoint(x: width - 32, y: header.frame.midY)) === header &&
                       window.styleMask.contains(.miniaturizable) && window.isMovable,
                       "Шапка позволяет перемещать окно, ссылка остаётся доступной")
            let end = labels.map { $0.frame.minX + $0.intrinsicContentSize.width }.max() ?? 0
            guard let bitmap = header.bitmapImageRepForCachingDisplay(in: header.bounds) else {
                throw TestFailure(message: "Не удалось отрисовать шапку")
            }
            header.cacheDisplay(in: header.bounds, to: bitmap)
            let scale = CGFloat(bitmap.pixelsWide) / width
            let base = bitmap.colorAt(x: 1, y: 1)
            let left = Int((max(end, link.frame.minX + link.intrinsicContentSize.width) + 6) * scale)
            // No spark can cross the right edge of the text.
            try expect((0..<bitmap.pixelsHigh).allSatisfy { bitmap.colorAt(x: left, y: $0) == base },
                       "Искры должны оставлять зазор после текста")
            if width == 488 && AppLanguage.current == .russian {
                // Measure each centre in a local crop, excluding nearby sparks.
                for ((x, y), spark) in zip(centers, HeaderBackground.sparks) {
                    let radius = Int(ceil((spark.diameter / 2 + 2) * scale))
                    func midpoint(_ center: CGFloat, _ ink: (Int) -> Bool) -> CGFloat {
                        let px = Int(center * scale)
                        let pixels = ((px - radius)..<(px + radius)).filter(ink)
                        guard let start = pixels.first, let end = pixels.last else { return -1 }
                        return CGFloat(start + end + 1) / (2 * scale)
                    }
                    let midY = midpoint(y) { bitmap.colorAt(x: Int(x * scale), y: $0) != base }
                    let midX = midpoint(x) { bitmap.colorAt(x: $0, y: Int(y * scale)) != base }
                    try expect(abs(midY - y) <= 0.5 && abs(midX - x) <= 0.5,
                               "Неверное положение искры при x = \(x), y = \(y)")
                }
                guard let form = addressForm(in: content),
                      let lastPixel = (0..<bitmap.pixelsWide).last(where: {
                          bitmap.colorAt(x: $0, y: Int(28 * scale)) != base
                      }) else { throw TestFailure(message: "Не найден край правой звезды или поля") }
                let tip = CGFloat(lastPixel + 1) / scale
                let fields = form.subviews.compactMap { $0 as? NSBox }
                let edges = fields.map { form.convert($0.frame, to: content).maxX }
                try expect(edges.count == 2 && edges.allSatisfy {
                    abs(($0 - tip) - 3.5) <= 0.5 / scale
                }, "Правый луч звезды должен отступать на 3,5 пт от правого края полей")
            }
        }
    }

    // Measure the rendered glyphs, excluding transparent padding in both controls.
    private static func inkBounds(_ view: NSView) throws -> NSRect {
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            throw TestFailure(message: "Не удалось отрисовать элемент")
        }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let scale = CGFloat(bitmap.pixelsWide) / view.bounds.width
        var ink = NSRect.null
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide where (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) >= 0.5 {
                ink = ink.union(NSRect(x: x, y: bitmap.pixelsHigh - y - 1, width: 1, height: 1))
            }
        }
        guard !ink.isNull else { throw TestFailure(message: "Не виден элемент") }
        return NSRect(x: view.frame.minX + ink.minX / scale, y: view.frame.minY + ink.minY / scale,
                      width: ink.width / scale, height: ink.height / scale)
    }

    private static func luminance(_ color: NSColor) -> CGFloat {
        guard let rgb = color.usingColorSpace(.sRGB) else { return 0 }
        func linear(_ v: CGFloat) -> CGFloat { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(rgb.redComponent) + 0.7152 * linear(rgb.greenComponent) + 0.0722 * linear(rgb.blueComponent)
    }

    private static func plainGuide(_ value: String) -> String {
        value.replacingOccurrences(of: "\u{00A0}", with: " ")
    }

    private static func checkBreaks(_ text: NSTextView, _ title: NSTextField, _ links: [NSButton]) throws {
        guard let layout = text.layoutManager, let container = text.textContainer,
              let storage = text.textStorage else { throw TestFailure(message: "Нет разметки инструкции") }
        let words = localized("в|на|из|с|к|до|и|или|если|чтобы|to", "in|on|of|to|from|for|with|over|across|and|or|if|&")
        let dangling = #"(?i)(?<![\p{L}@.-])("# + words + #")$"#
        for string in [title.stringValue, text.string] + links.map({ $0.attributedTitle.string }) {
            try expect(string.range(of: #"(?i)(?<![\p{L}@.-])("# + words + #") "#, options: .regularExpression) == nil,
                       "После предлога или союза нужен неразрывный пробел")
        }
        try expect(title.intrinsicContentSize.width <= title.frame.width &&
                   text.string.contains(localized("Адрес электронной почты Kindle", "Send to\u{00A0}Kindle Email")) &&
                   text.string.contains(localized("до\u{00A0}25", "and\u{00A0}choose")),
                   "Заголовок и связанные слова должны помещаться без обрезки")
        var issues: [String] = []
        layout.enumerateLineFragments(forGlyphRange: layout.glyphRange(for: container)) { _, used, _, glyphs, _ in
            let range = layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
            let row = (storage.string as NSString).substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
            if row.range(of: dangling, options: .regularExpression) != nil ||
                used.maxX > text.bounds.maxX + 0.5 || used.maxY > text.bounds.maxY + 0.5 ||
                layout.truncatedGlyphRange(inLineFragmentForGlyphAt: glyphs.location).location != NSNotFound {
                issues.append(row)
            }
        }
        try expect(issues.isEmpty, "Обрыв строки или висячее слово: \(issues)")
        print("  Guide layout", AppLanguage.current.rawValue, text.bounds.size)
    }

    private static func checkGuideAlignment(_ dialog: NSView, _ text: NSTextView, _ close: NSButton, gmailAvailable: Bool) throws {
        guard let title = dialog.subviews.compactMap({ $0 as? NSTextField }).first else {
            throw TestFailure(message: "Нет заголовка инструкции")
        }
        try expect(title.stringValue == localized("Инструкция", "Guide"), "Localized guide title")
        guard let font = title.font else { throw TestFailure(message: "Нет шрифта заголовка") }
        let capCenter = title.frame.maxY - title.firstBaselineOffsetFromTop + font.capHeight / 2
        let circle = try inkBounds(close)
        let right = text.convert(text.bounds, to: dialog).maxX
        guard let document = text.superview, let layout = text.layoutManager, let container = text.textContainer,
              let scroll = text.enclosingScrollView as? GuideScrollView, let storage = text.textStorage else {
            throw TestFailure(message: "Нет маршрута Finder")
        }
        guard let sheet = dialog.window else { throw TestFailure(message: "Нет окна справки") }
        for mode in [NSAppearance.Name.aqua, .darkAqua] {
            var color: NSColor?
            NSAppearance(named: mode)?.performAsCurrentDrawingAppearance {
                color = sheet.backgroundColor.usingColorSpace(.sRGB)
            }
            guard let color else { throw TestFailure(message: "Нет цвета фона справки") }
            let target: CGFloat = mode == .aqua ? 1 : 0.18
            let blue: CGFloat = mode == .aqua ? 1 : 0.195
            try expect(abs(color.redComponent - target) < 0.001 && abs(color.greenComponent - target) < 0.001 &&
                       abs(color.blueComponent - blue) < 0.001 && color.alphaComponent == 1,
                       "Фон справки должен быть белым в светлом режиме и графитовым в тёмном")
        }
        let links = document.subviews.compactMap { $0 as? NSButton }
        let labels = document.subviews.compactMap { $0 as? NSTextField }
        let titles = AppLanguage.current == .russian
            ? ["Адрес Kindle и почта отправителя", "Настройка Finder", "Отправка книг на Kindle", "Ограничения"]
            : ["Kindle address and sender email", "Finder setup", "Sending books to Kindle", "Limits"]
        let about = localized("О приложении", "About the app")
        let wizard = localized("Мастер настройки", "Setup Wizard")
        let manual = localized("Настройка вручную", "Manual setup")
        let wizardPath = localized("Drop2Read → Открыть мастер настройки…", "Drop2Read → Open Setup Wizard…")
        let wizardText = localized(
            "Мастер поможет настроить Drop2Read за несколько простых шагов. Чтобы повторить настройку, в строке меню выбери \(wizardPath) Сохранённые адреса останутся на месте.",
            "The wizard guides you through setup in a few simple steps. To run it again, choose \(wizardPath) in the menu bar. Your saved addresses will stay in place.")
        let updates = localized("Обновления", "Updates")
        let contents = [about, wizard] + titles + [updates]
        let methods = gmailAvailable ? localized("Gmail или «Почту» на Mac", "Gmail or Mail on your Mac")
                                     : localized("«Почту» на Mac", "Mail on your Mac")
        let introduction = localized(
            "По команде «Отправить в Kindle» в контекстном меню Finder Drop2Read прикрепляет выбранные книги к письму и отправляет их на твой адрес Kindle через \(methods).",
            "When you choose “Send to Kindle” from the Finder shortcut menu, Drop2Read attaches the selected books to an email and sends them to your Kindle address using \(methods).")
        try expect(text.string.contains("Gmail") == gmailAvailable, "Only offer Gmail in builds with a Google client")
        try expect(plainGuide(text.string).hasPrefix(about + "\n" + introduction + "\n"), "Введение должно объяснять выбор команды Finder")
        try expect(plainGuide(text.string).contains([introduction, wizard, wizardText, manual, titles[0]].joined(separator: "\n")) &&
                   wizardPath == "Drop2Read → " + KindleSettingsWindow.setupWizardCommand, "Wizard instructions match app menu")
        try checkBreaks(text, title, links)
        let files = localized("\(KindleSelection.maxAttachments) файлов", "\(KindleSelection.maxAttachments) files")
        let total = localized("\(KindleSelection.maxMegabytes) МБ", "\(KindleSelection.maxMegabytes) MB")
        let limitParagraph = localized(
            "Обрати внимание: в одном письме можно отправить до \(files) общим размером до \(total). Если книги не поместятся в одно письмо, приложение распределит их по нескольким письмам. Finder покажет число писем рядом с командой. Файл больше \(total) отправить нельзя.",
            "You can send up to \(files) per email with a combined size of up to \(total). If the books don’t fit in one email, the app splits them across several emails. Finder shows the number of emails next to the command. Individual files over \(total) can’t be sent.")
        try expect(plainGuide(text.string).contains("\n" + limitParagraph + "\n" + updates + "\n"),
                   "Лимиты, разбиение и размер одного файла должны быть одним абзацем")
        try expect(links.map { plainGuide($0.attributedTitle.string) } == contents &&
                   links.allSatisfy { !$0.isBordered && scroll.documentVisibleRect.contains($0.frame) },
                   "В оглавлении должно быть семь ссылок, включая обновления")
        try expect(labels.map { $0.stringValue } == [manual, localized("Отправка", "Sending")] &&
                   labels.allSatisfy { $0.textColor == .labelColor && $0.font == .systemFont(ofSize: 13, weight: .semibold) &&
                       !$0.isSelectable && $0.action == nil } &&
                   links[1].frame.maxY <= labels[0].frame.minY && labels[0].frame.maxY <= links[2].frame.minY && labels[1].frame.minY >= links[3].frame.maxY &&
                   labels[1].frame.maxY <= links[4].frame.minY, "Два нейтральных заголовка не должны быть ссылками")
        let captions = [localized("Напрямую, без запуска «Почты»", "Directly, without opening Mail"),
                        localized("Через приложение «Почта» на Mac", "Using Mail on your Mac")]
        let captionRanges = gmailAvailable ? captions.map { (plainGuide(storage.string) as NSString).range(of: $0) } : []
        var neutral = true
        storage.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: storage.length)) { color, range, _ in
            if (color as? NSColor) != .labelColor && !captionRanges.contains(range) { neutral = false }
        }
        try expect(neutral, "Only the two method captions may use a secondary text color")
        guard let headerLink = sheet.sheetParent?.contentView?.subviews.compactMap({ $0 as? NSButton }).first(where: { $0.title == sheet.title }),
              let headerColor = headerLink.attributedTitle.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        else { throw TestFailure(message: "Нет ссылки в шапке") }
        for mode in [NSAppearance.Name.aqua, .darkAqua] {
            var minimum: CGFloat = 21
            var themed = true
            NSAppearance(named: mode)?.performAsCurrentDrawingAppearance {
                let background = luminance(sheet.backgroundColor)
                for theme in interfaceThemes {
                    let foreground = luminance(KindleInterface.guideArrowColor(for: theme))
                    minimum = min(minimum, (max(background, foreground) + 0.05) / (min(background, foreground) + 0.05))
                }
                let expected = headerColor.usingColorSpace(.sRGB)
                for link in links {
                    let color = link.attributedTitle.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
                    if color?.usingColorSpace(.sRGB) != expected { themed = false }
                }
            }
            print("  Arrow contrast \(mode.rawValue) — \(minimum)")
            try expect(themed && minimum >= 3.0, "Цвет ссылок должен совпадать с шапкой, стрелка должна контрастировать с фоном")
        }
        let headerLines = dialog.subviews.compactMap { $0 as? NSBox }
        guard headerLines.count == 1, let headerLine = headerLines.first, headerLine.boxType == .separator else {
            throw TestFailure(message: "Под шапкой должна быть одна закреплённая линия")
        }
        let arrows = dialog.subviews.compactMap { $0 as? NSImageView }
        guard arrows.count == 1, let arrow = arrows.first, arrow.image != nil else {
            throw TestFailure(message: "Нужна одна стрелка вниз")
        }
        guard let topButton = dialog.subviews.compactMap({ $0 as? NSButton }).first(where: {
            $0.accessibilityLabel() == localized("Вернуться к оглавлению", "Back to contents")
        }) else { throw TestFailure(message: "Нет доступной кнопки возврата") }
        try expect(topButton.isHidden && topButton.title.isEmpty && !topButton.isBordered &&
                   topButton.frame.size == NSSize(width: 32, height: 32) && topButton.frame.midX == arrow.frame.midX &&
                   topButton.frame.midY == arrow.frame.midY &&
                   topButton.frame.maxY < scroll.frame.minY && topButton.frame.minY >= 0 &&
                   arrow.frame.minY == 8 && scroll.frame.minY - arrow.frame.maxY == 8,
                   "Квадратная кнопка по центру под текстом должна быть скрыта в начале")
        let chevron = try inkBounds(arrow)
        try expect(chevron.width > 1.4 * chevron.height && chevron.height <= 11,
                   "Внизу нужен лёгкий шеврон без вертикального стержня")
        try expect(!arrow.isHidden && arrow.frame.maxY < scroll.frame.minY && arrow.frame.midX == dialog.bounds.midX,
                   "При открытии стрелка должна быть под текстом по центру")
        let fixedLine = headerLine.frame
        try expect(title.frame.minY - fixedLine.minY == 14 && fixedLine.minY - scroll.frame.maxY == 11,
                   "Отступ до верхней линии должен увеличиться на 8 pt без смещения оглавления относительно линии")
        try expect(fixedLine.minX == dialog.bounds.minX && fixedLine.maxX == dialog.bounds.maxX &&
                   fixedLine.midY < min(title.frame.minY, close.frame.minY) && fixedLine.midY > scroll.frame.maxY,
                   "Верхняя линия должна идти от края до края между шапкой и оглавлением")
        let dividers = document.subviews.compactMap { $0 as? NSBox }.filter { $0.boxType == .separator }
        guard dividers.count == 1, let divider = dividers.first, let last = links.last else {
            throw TestFailure(message: "В прокручиваемом тексте должна быть одна линия после оглавления")
        }
        try expect(divider.frame.minX == text.frame.minX && divider.frame.maxX == text.frame.maxX &&
                   divider.frame.midY - last.frame.maxY == 12.5,
                   "Разделитель должен сохранить положение под оглавлением")
        func ink(at character: Int) -> ClosedRange<CGFloat> {
            let glyph = layout.glyphIndexForCharacter(at: character)
            var line = NSRange()
            let frame = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &line)
            let chars = layout.characterRange(forGlyphRange: line, actualGlyphRange: nil)
            let bounds = CTLineGetBoundsWithOptions(CTLineCreateWithAttributedString(storage.attributedSubstring(from: chars)), .useGlyphPathBounds)
            let baseline = frame.minY + layout.location(forGlyphAt: glyph).y
            return (baseline - bounds.maxY)...(baseline - bounds.minY)
        }
        let boxes = document.subviews.compactMap { $0 as? NSBox }.filter { $0.boxType == .custom }.sorted { $0.frame.minY < $1.frame.minY }
        try expect(boxes.count == 3, "Нужны подсказки для двух адресов и разрешений")
        let examples = document.subviews.compactMap { $0 as? GuideSnapshot }.sorted { $0.frame.minY < $1.frame.minY }
        let icons = document.subviews.compactMap { $0 as? NSImageView }.filter { !($0 is GuideSnapshot) }.sorted { $0.frame.minY < $1.frame.minY }
        try expect(icons.count == (gmailAvailable ? 2 : 0), "Show icons only for a choice of two providers")
        let providerTitles = ["Gmail", localized("Другая почта", "Other email")]
        try expect(examples.count == 3, "Нужны два снимка адресов и пример настройки Finder")
        let sectionTitles = [manual, localized("Отправка", "Sending"), about, wizard, updates]
        let updateText = plainGuide(storage.string).components(separatedBy: "\n" + updates + "\n").last ?? ""
        try expect([AppLanguage.current.checkUpdatesCommand, AppLanguage.current.automaticUpdatesCommand,
                    localized("Через 5 секунд", "Five seconds"), localized("успешной отправки через Finder", "successful send from Finder"),
                    localized("раз в сутки", "once a day")].allSatisfy { updateText.contains($0) },
                   "Explain consent, Finder fallback and both update menu commands")
        let guideBody = plainGuide(storage.string)
        var offset = 0
        for line in guideBody.components(separatedBy: "\n") {
            let font: NSFont
            if sectionTitles.contains(line) {
                font = .systemFont(ofSize: 17, weight: .bold)
            } else if titles.contains(line) {
                font = .systemFont(ofSize: 14, weight: .bold)
            } else {
                font = .systemFont(ofSize: 13)
            }
            let range = NSRange(location: offset, length: (line as NSString).length)
            var accents: [String] = []
            let field = localized("Адрес отправителя", "Sender address")
            if line == wizardText { accents = [wizardPath] }
            if line.contains(AppLanguage.current.checkUpdatesCommand) {
                accents = [AppLanguage.current.checkUpdatesCommand, AppLanguage.current.automaticUpdatesCommand]
            }
            if line.hasPrefix(introduction) { accents = [AppLanguage.current.finderCommand] }
            let kindleSection = localized("Адрес электронной почты Kindle", "Send to Kindle Email")
            if line.contains(kindleSection) { accents = [kindleSection] }
            if line.contains("Add Address") { accents = ["Add a new e-mail address", "Add Address"] }
            if line.contains(localized("доступ к папке", "access to the folder")) {
                accents = [localized("доступ к папке", "access to the folder")]
            }
            if line.hasPrefix("1.\t") { accents = [localized("адреса других Kindle", "addresses for other Kindles")] }
            if line.hasPrefix("2.\t") {
                accents = [field, AddressMenu.addSenderTitle]
            }
            var captionRange = NSRange(location: NSNotFound, length: 0)
            if let provider = providerTitles.firstIndex(where: { line.hasPrefix($0) }) {
                accents = [providerTitles[provider]]
                captionRange = (line as NSString).range(of: captions[provider])
                try expect(captionRange.location != NSNotFound, "Missing provider caption")
            }
            if line.hasPrefix("3.\t") || line.hasPrefix(localized("Выдели ", "Select one or more")) {
                accents = [AppLanguage.current.finderCommand]
            }
            if line.hasPrefix(localized("Обрати внимание:", "You can send up to")) {
                accents = [localized("25 файлов", "25 files"), localized("18 МБ", "18 MB")]
            }
            let highlights = accents.map { (line as NSString).range(of: $0) }
            try expect(highlights.allSatisfy { $0.location != NSNotFound }, "Не найдено выделение в \(line)")
            for i in 0..<range.length {
                let expectedFont: NSFont
                if NSLocationInRange(i, captionRange) { expectedFont = .systemFont(ofSize: 12) }
                else if highlights.contains(where: { NSLocationInRange(i, $0) }) { expectedFont = .systemFont(ofSize: 13, weight: .semibold) }
                else { expectedFont = font }
                let actual = storage.attribute(.font, at: offset + i, effectiveRange: nil) as? NSFont
                if actual == expectedFont { continue }
                try expect((line as NSString).character(at: i) == 0x24D8 && actual?.fontDescriptor.symbolicTraits.contains(.bold) == false,
                           "Проверь выделение в позиции \(i) строки \(line)")
            }
            offset = NSMaxRange(range) + 1
        }
        try expect(links.allSatisfy {
            $0.attributedTitle.attribute(.font, at: 0, effectiveRange: nil) as? NSFont == .systemFont(ofSize: 13)
        }, "Ссылки оглавления должны быть обычного начертания")
        for title in sectionTitles + titles {
            let start = (plainGuide(text.string) as NSString).range(of: title + "\n").location
            guard start != NSNotFound else { throw TestFailure(message: title) }
            let previous: CGFloat
            if title == titles[1] {
                previous = boxes[1].frame.maxY - text.frame.minY
            } else if title == titles[3] {
                previous = boxes[2].frame.maxY - text.frame.minY
            } else if title == sectionTitles[1] {
                previous = examples[2].frame.maxY - text.frame.minY
            } else {
                previous = start == 0 ? divider.frame.maxY - text.frame.minY : ink(at: start - 2).upperBound
            }
            let gap = ink(at: start).lowerBound - previous
            let expected: CGFloat = sectionTitles.contains(title) ? 28 : 20
            print("GAP", dialog.bounds.width, title, gap)
            try expect(abs(gap - expected) <= 0.51, "Отступ перед \(title) равен \(gap) вместо \(expected) pt")
        }
        let command = AppLanguage.current.finderCommand
        let expected = localized(
            "Выдели одну или несколько книг в Finder. Нажми на выделение правой кнопкой мыши и выбери «\(command)».",
            "Select one or more books in Finder. Right-click your selection and choose “\(command)”.")
        try expect(plainGuide(text.string).contains(titles[2] + "\n" + expected) &&
                   plainGuide(text.string).components(separatedBy: expected).count == 2, "Шаги Finder нужны только в разделе отправки")
        let instructions = plainGuide(text.string)
        try expect(!instructions.localizedCaseInsensitiveContains("свободное место") &&
                   !instructions.localizedCaseInsensitiveContains("blank area"), "В инструкции не нужен совет нажать вне поля")
        let hint = localized("Где найти адрес Kindle?", "Where can I find my Kindle address?")
        let first = localized(
            "Чтобы получать книги на Kindle, введи его адрес в соответствующее поле. В это же поле можно добавить адреса других Kindle и при необходимости переключаться между ними.",
            "To receive books on your Kindle, enter its email address in the Kindle address field. You can add addresses for other Kindles in the same field and switch between them as needed.")
        let senderLines = Array((instructions.components(separatedBy: "2.\t").last ?? "").components(separatedBy: "\n").prefix(gmailAvailable ? 3 : 1))
        let choice = localized("выбери один из двух способов", "choose one of the two options")
        try expect(senderLines.count == (gmailAvailable ? 3 : 1) &&
                   senderLines[0].contains(AddressMenu.addSenderTitle) &&
                   senderLines[0].contains(choice) == gmailAvailable &&
                   senderLines.last?.contains(localized("управлять «Почтой»", "control Mail")) == true,
                   "Sender setup includes the add action and explains Mail access")
        let permission = localized("Отправка электронных писем от вашего имени", "Send email on your behalf")
        try expect(instructions.contains(permission) == gmailAvailable, "Only show the Google permission when Gmail is available")
        if gmailAvailable {
            try expect(senderLines[1].contains(permission) &&
                       senderLines[1].contains(localized("стоит галочка", "is checked")) &&
                       senderLines[1].contains(localized("«Продолжить»", "“Continue”")) &&
                       !senderLines[1].contains(localized("управлять «Почтой»", "control Mail")),
                       "Gmail consent and Mail automation must be separate")
            for (i, icon) in icons.enumerated() {
                let row = senderLines[i + 1]
                try expect(row.hasPrefix(providerTitles[i]) && row.contains(captions[i] + "\u{2028}"),
                           "Each method has its own title, caption and instructions")
                let start = (instructions as NSString).range(of: row).location
                let caption = start + (row as NSString).range(of: captions[i]).location
                let end = caption + (captions[i] as NSString).length - 1
                let body = end + 2
                let position = layout.location(forGlyphAt: layout.glyphIndexForCharacter(at: start))
                let center = text.frame.minY + layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: start), effectiveRange: nil).midY
                try expect(icon.image != nil && abs(icon.frame.midY - center) < 1 &&
                           icon.frame.maxX + 6 <= position.x && icon.frame.minX >= 20 &&
                           ink(at: start).lowerBound - ink(at: start - 2).upperBound >= 12 &&
                           abs(ink(at: caption).lowerBound - ink(at: end).lowerBound) < 1 &&
                           ink(at: body).lowerBound > ink(at: end).upperBound &&
                           layout.location(forGlyphAt: layout.glyphIndexForCharacter(at: body)).x == position.x,
                           "Provider icon, heading and body alignment: \(providerTitles[i])")
                guard let captionColor = storage.attribute(.foregroundColor, at: caption, effectiveRange: nil) as? NSColor else {
                    throw TestFailure(message: "Missing provider caption color")
                }
                for mode in [NSAppearance.Name.aqua, .darkAqua] {
                    var contrast: CGFloat = 0
                    NSAppearance(named: mode)?.performAsCurrentDrawingAppearance {
                        let a = luminance(captionColor.usingColorSpace(.sRGB)!)
                        let b = luminance(sheet.backgroundColor.usingColorSpace(.sRGB)!)
                        contrast = (max(a, b) + 0.05) / (min(a, b) + 0.05)
                    }
                    try expect(contrast >= 4.5, "Readable provider captions in both appearances")
                }
            }
        }
        let second = senderLines.joined(separator: "\n")
        let detail = localized(
            "Чтобы найти адрес Kindle, открой «Все настройки» → «Ваша учётная запись» → «Адрес электронной почты Kindle». Там указан адрес, который заканчивается на @kindle.com.",
            "To find your Kindle address, go to All Settings → Your Account → Send to Kindle Email. The address shown there ends in @kindle.com.")
        let senderDetail = localized(
            "Перед первой отправкой проверь адрес отправителя на сайте Amazon в разделе Manage Your Content and Devices → Preferences → Personal Document Settings. Если адреса нет в списке разрешённых, нажми Add a new e-mail address, введи адрес отправителя и нажми Add Address.",
            "Before sending, check the sender in Manage Your Content and Devices → Preferences → Personal Document Settings on Amazon. If the sender is missing from the approved list, click Add a new e-mail address, enter the sender’s address, then click Add Address.")
        let formatList = "(" + KindleSelection.supportedFormats.joined(separator: ", ") + ")"
        let formatWarning = localized(
            "Выбирай файлы поддерживаемых форматов \(formatList), иначе отправка будет недоступна.",
            "Select only files in supported formats \(formatList), or the “Send to Kindle” command will be unavailable.")
        try expect(instructions.contains(titles[3] + "\n" + formatWarning + "\n"),
                   "В ограничениях нужны все форматы в скобках и пояснение о блокировке отправки")
        let steps = "1.\t\(first)\n\(detail)\n2.\t\(second)\n\(senderDetail)\n"
        try expect(instructions.contains(titles[0] + "\n" + steps + titles[1] + "\n3.\t") &&
                   !instructions.contains("4.\t") && instructions.components(separatedBy: first).count == 2 &&
                   instructions.components(separatedBy: second).count == 2,
                   "Нужны два шага с подсказками без повторов, настройка Finder — шаг 3")
        let permissions = localized(
            "Если macOS запросит доступ к папке с выбранными книгами, разреши его.",
            "If macOS asks for access to the folder containing your books, allow it.")
        let enable = localized("Чтобы команда «\(command)» появилась в контекстном меню Finder, открой «Системные настройки»",
                               "To add “\(command)” to the Finder shortcut menu, go to System Settings")
        try expect(instructions.contains("3.\t" + enable) &&
                   instructions.contains(expected + "\n" + permissions + "\n" + titles[3]),
                   "Включение должно называть команду Finder, а подсказка о разрешениях — идти после отправки")
        let ranges = [detail, senderDetail, permissions].map { (instructions as NSString).range(of: $0) }
        let box = boxes[0]
        let hintRange = ranges[0]
        let hintGlyphs = layout.glyphRange(forCharacterRange: hintRange, actualCharacterRange: nil)
        for (panel, range) in zip(boxes, ranges) {
            let glyphs = layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            let bounds = layout.boundingRect(forGlyphRange: glyphs, in: container).offsetBy(dx: 0, dy: text.frame.minY)
            try expect(panel.frame.minY == bounds.minY - 10 && panel.frame.maxY == bounds.maxY + 10 &&
                       panel.frame.minX == (panel === boxes[2] ? text.frame.minX : box.frame.minX) &&
                       panel.frame.maxX == text.frame.maxX &&
                       layout.location(forGlyphAt: glyphs.location).x + text.frame.minX - panel.frame.minX == 12 &&
                       panel.frame.maxY < text.frame.minY + ink(at: NSMaxRange(range) + 1).lowerBound &&
                       panel.fillColor.usingColorSpace(.sRGB) == KindleTheme.current.background.usingColorSpace(.sRGB),
                       "Все подсказки должны помещаться на одинаковых плашках без перекрытий")
        }
        let labelsForExamples = [localized("Адрес Kindle", "Kindle address"), localized("Адрес отправителя", "Sender address")]
        let extensionImage = examples[2]
        let end = (instructions as NSString).range(of: sectionTitles[1] + "\n").location - 2
        guard let photo = extensionImage.image else {
            throw TestFailure(message: "Нет снимка системных настроек")
        }
        try expect(instructions.contains(localized("«Источники файлов»", "File Providers")) &&
                   instructions.contains(localized("выключи расширение и включи его ещё раз", "turn the extension off and back on")) &&
                   extensionImage.accessibilityLabel()?.contains("Drop2Read") == true && photo.size.height == 36 &&
                   extensionImage.frame.minX == box.frame.minX && extensionImage.frame.maxX == box.frame.maxX &&
                   extensionImage.frame.minY > text.frame.minY + ink(at: end).upperBound &&
                   photo.size.width == extensionImage.frame.width - 20 && photo.size.height <= extensionImage.frame.height - 16 &&
                   extensionImage.hitTest(.zero) == nil, "Пример настройки Finder должен помещаться под шагом 3 без искажений")
        for (index, imageView) in examples.prefix(2).enumerated() {
            guard let bitmap = imageView.image?.representations.first as? NSBitmapImageRep else {
                throw TestFailure(message: "Нет снимка поля \(index + 1)")
            }
            let previous = ranges[index].location - 2
            let bottom = boxes[index].frame.minY
            try expect(imageView.frame.minX == box.frame.minX && imageView.frame.maxX == box.frame.maxX &&
                       imageView.frame.minY > text.frame.minY + ink(at: previous).upperBound &&
                       imageView.frame.maxY < bottom &&
                       imageView.hitTest(NSPoint(x: imageView.frame.midX, y: imageView.frame.midY)) == nil &&
                       imageView.accessibilityLabel()?.contains(labelsForExamples[index]) == true &&
                       bitmap.pixelsWide == Int((imageView.frame.width - 20) * sheet.backingScaleFactor) &&
                       bitmap.pixelsHigh == Int((imageView.frame.height - 16) * sheet.backingScaleFactor),
                       "Снимки должны быть чёткими и находиться под своими шагами")
            let scale = Int(sheet.backingScaleFactor)
            func hasInk(_ xRange: Range<Int>, _ yRange: Range<Int>) -> Bool {
                xRange.contains { x in yRange.contains { y in
                    guard let c = bitmap.colorAt(x: x * scale, y: y * scale) else { return false }
                    return c.alphaComponent > 0.6 && luminance(c) < 0.65
                } }
            }
            let edge = bitmap.pixelsWide / scale
            try expect(hasInk(2..<100, 1..<21) && hasInk(9..<120, 34..<49) && hasInk((edge-27)..<(edge-9), 35..<49),
                       "На снимке должны быть видны подпись, пример адреса и шеврон")
            let original = imageView.appearance
            defer { imageView.appearance = original }
            for mode in [NSAppearance.Name.aqua, .darkAqua] {
                imageView.appearance = NSAppearance(named: mode)
                guard let frame = imageView.bitmapImageRepForCachingDisplay(in: imageView.bounds) else {
                    throw TestFailure(message: "Не удалось отрисовать рамку")
                }
                imageView.cacheDisplay(in: imageView.bounds, to: frame)
                let w = frame.pixelsWide, h = frame.pixelsHigh
                let softGray: ClosedRange<CGFloat> = mode == .aqua ? 0.79...0.89 : 0.26...0.45
                for (x, y) in [(0, h/2), (w-1, h/2), (w/2, 0), (w/2, h-1)] {
                    guard let c = frame.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else {
                        throw TestFailure(message: "Нет цвета рамки")
                    }
                    let channels = [c.redComponent, c.greenComponent, c.blueComponent]
                    try expect(c.alphaComponent > 0.95 && channels.allSatisfy { softGray.contains($0) && abs($0 - c.redComponent) < 0.01 },
                               "Внешняя рамка снимка \(index + 1) должна быть мягкой серой в \(mode), получено \(c)")
                }
                try expect((frame.colorAt(x: 4 * scale, y: h/2)?.alphaComponent ?? 1) < 0.05,
                           "Между внешней рамкой и полем должен оставаться отступ")
            }
        }
        let firstStep = (plainGuide(text.string) as NSString).range(of: "1.").location
        let style = storage.attribute(.paragraphStyle, at: firstStep, effectiveRange: nil) as? NSParagraphStyle
        let bodyRange = (plainGuide(text.string) as NSString).range(of: first)
        let firstGlyph = layout.glyphIndexForCharacter(at: bodyRange.location)
        let startX = layout.location(forGlyphAt: firstGlyph).x + text.frame.minX
        try expect(box.frame.minX == startX && box.frame.minX == style?.headIndent &&
                   box.frame.maxX == text.frame.maxX && layout.location(forGlyphAt: hintGlyphs.location).x - box.frame.minX == 12,
                   "Левый край плашки должен совпадать с текстом шага, правый — с краем колонки")
        try expect(!instructions.contains(hint), "Подсказке не нужен отдельный заголовок")
        let hintBody = storage.attribute(.paragraphStyle, at: NSMaxRange(hintRange) - 1, effectiveRange: nil) as? NSParagraphStyle
        try expect(style?.lineSpacing == 3 && style?.paragraphSpacing == 92 &&
                   hintBody?.lineSpacing == 3 && hintBody?.paragraphSpacing == 20 &&
                   hintBody?.paragraphSpacingBefore == 10 && hintBody?.tailIndent == -12,
                   "Межстрочный интервал шагов и подсказки — 3 pt, отступы между абзацами сохранены")
        func finishNavigation() throws {
            let deadline = Date().addingTimeInterval(1)
            while scroll.isNavigating && Date() < deadline {
                RunLoop.current.run(until: Date().addingTimeInterval(0.01))
            }
            try expect(!scroll.isNavigating, "Прокрутка должна завершиться")
        }
        scroll.navigate(to: 200, reduceMotion: false)
        RunLoop.current.run(until: Date().addingTimeInterval(0.06))
        let intermediate = scroll.documentVisibleRect.minY
        try expect(intermediate > 0 && intermediate < 200, "Переход должен проходить промежуточные позиции")
        scroll.navigate(to: 350, reduceMotion: false)
        try expect(scroll.documentVisibleRect.minY == intermediate, "Новый переход начинается с текущей позиции")
        try finishNavigation()
        try expect(scroll.documentVisibleRect.minY == 350, "Должна победить последняя цель")
        scroll.navigate(to: 0, reduceMotion: false)
        scroll.navigate(to: 100, reduceMotion: true)
        try expect(!scroll.isNavigating && scroll.documentVisibleRect.minY == 100,
                   "Уменьшение движения отключает анимацию и отменяет предыдущий переход")
        scroll.navigate(to: 0, reduceMotion: true)
        let fixedTitle = title.frame
        let fixedClose = close.frame
        for (index, link) in links.enumerated() {
            try expect(abs(link.frame.midX - link.attributedTitle.size().width / 2 - (sectionTitles.contains(contents[index]) ? 0 : 16)) <= 0.5 &&
                       (index == 0 || link.frame.minY >= links[index - 1].frame.maxY) &&
                       link.accessibilityRole() == .link && link.acceptsFirstResponder &&
                       link.frame.maxX <= document.bounds.maxX && link.image == nil &&
                       link.attributedTitle.size().width <= link.frame.width &&
                       link.font == .systemFont(ofSize: 13),
                       "Оглавление должно помещаться в одну колонку с отступом у подпунктов")
            if index > 0 {
                try expect(links[index - 1].nextKeyView === link, "Порядок Tab должен совпадать с оглавлением")
            }
            let range = (plainGuide(text.string) as NSString).range(of: contents[index] + "\n")
            guard range.location != NSNotFound else { throw TestFailure(message: contents[index]) }
            let glyphs = layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            let rect = layout.boundingRect(forGlyphRange: glyphs, in: container).offsetBy(dx: 0, dy: text.frame.minY)
            link.performClick(nil)
            try finishNavigation()
            let visible = scroll.documentVisibleRect
            try expect(arrow.isHidden == (visible.maxY >= document.bounds.maxY - 0.5) && topButton.isHidden != arrow.isHidden,
                       "После перехода шеврон должен учитывать оставшийся текст")
            if index == contents.count - 1 {
                try expect(arrow.isHidden && !topButton.isHidden, "В конце инструкции нужен возврат к оглавлению")
            }
            try expect(visible.minY > divider.frame.midY && rect.minY >= visible.minY - 1 &&
                       rect.maxY <= visible.maxY && (rect.minY - visible.minY < 8 || visible.maxY >= document.bounds.maxY - 1) &&
                       fixedTitle == title.frame && fixedClose == close.frame && fixedLine == headerLine.frame, "Не виден заголовок \(contents[index]) \(rect) в \(visible)")
            scroll.contentView.scroll(to: .zero)
        }
        let addresses = plainGuide(text.string).components(separatedBy: titles[1] + "\n")[0]
        try expect(addresses.contains(localized("адреса других Kindle", "addresses for other Kindles")) &&
                   addresses.contains(localized("Адрес отправителя", "Sender address")),
                   "Оба адреса и смена Kindle должны быть вместе")
        let item = links[4]
        func highlighted() -> Bool {
            (item.attributedTitle.attribute(.underlineStyle, at: 0, effectiveRange: nil) as? Int ?? 0) != 0
        }
        guard let hover = NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [],
                                                timestamp: 0, windowNumber: sheet.windowNumber, context: nil,
                                                eventNumber: 0, trackingNumber: 0, userData: nil),
              let enter = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                          windowNumber: sheet.windowNumber, context: nil, characters: "\r",
                                          charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36) else {
            throw TestFailure(message: "Нет события наведения или Enter")
        }
        func pixels(_ button: NSButton) throws -> Data {
            guard let bitmap = button.bitmapImageRepForCachingDisplay(in: button.bounds) else {
                throw TestFailure(message: "Не удалось отрисовать ссылку")
            }
            button.cacheDisplay(in: button.bounds, to: bitmap)
            return bitmap.tiffRepresentation ?? Data()
        }
        item.mouseExited(with: hover)
        let normal = try pixels(item)
        try expect(highlighted(), "Ссылка подчёркнута до наведения")
        let adjacent = try pixels(links[3])
        item.mouseEntered(with: hover)
        let active = try pixels(item)
        let neighbor = try pixels(links[3])
        try expect(highlighted() && active != normal && neighbor == adjacent,
                   "Наведение меняет цвет только выбранной ссылки")
        item.mouseExited(with: hover)
        let restored = try pixels(item)
        try expect(highlighted() && normal == restored, "Подчёркивание должно оставаться после ухода курсора")
        sheet.makeFirstResponder(links[3])
        sheet.selectNextKeyView(nil)
        let focused = try pixels(item)
        try expect(sheet.firstResponder === item && highlighted() && focused != normal && focused != active,
                   "Фокус после Tab должен отличаться от наведения")
        item.keyDown(with: enter)
        try finishNavigation()
        try expect(scroll.documentVisibleRect.minY > text.frame.minY, "Enter должен переходить к отправке")
        sheet.makeFirstResponder(close)
        scroll.contentView.scroll(to: .zero)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: document.bounds.height - scroll.contentSize.height))
        try expect(arrow.isHidden && !topButton.isHidden, "В конце шеврон уступает место кнопке возврата")
        try expect(scroll.documentVisibleRect.maxY >= document.bounds.maxY - 1 && scroll.documentVisibleRect.minY > 0 &&
                   text.bounds.width <= scroll.contentSize.width, "Последняя строка должна быть доступна без прокрутки по горизонтали")
        let upInk = try inkBounds(topButton)
        try expect(circle.size == NSSize(width: 18, height: 18) && upInk.size == chevron.size &&
                   upInk.midX == chevron.midX && upInk.midY + chevron.midY == 2 * arrow.frame.midY &&
                   dialog.hitTest(NSPoint(x: topButton.frame.midX, y: topButton.frame.midY)) === topButton,
                   "Одинаковые шевроны без постоянного фона, область нажатия принадлежит кнопке")
        guard let up = topButton.subviews.first as? NSImageView,
              let rendered = up.bitmapImageRepForCachingDisplay(in: up.bounds) else {
            throw TestFailure(message: "Не найден шеврон возврата")
        }
        up.cacheDisplay(in: up.bounds, to: rendered)
        var upper = 0, lower = 0
        for y in 0..<rendered.pixelsHigh {
            let mid = rendered.pixelsWide / 2
            for x in (mid - 1)...mid where (rendered.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.2 {
                if y < rendered.pixelsHigh / 2 { upper += 1 } else { lower += 1 }
            }
        }
        try expect(upper > 0 && lower == 0, "Вершина шеврона должна быть направлена вверх")
        let resting = try pixels(topButton)
        topButton.mouseEntered(with: hover)
        let over = try pixels(topButton)
        topButton.highlight(true)
        let pressed = try pixels(topButton)
        topButton.highlight(false)
        topButton.mouseExited(with: hover)
        let normalButton = try pixels(topButton)
        try expect(resting != over && pressed != over && normalButton == resting,
                   "Кнопка возврата должна реагировать на наведение и нажатие")
        topButton.performClick(nil)
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            try expect(scroll.isNavigating, "Возврат к оглавлению должен быть плавным")
        }
        try finishNavigation()
        try expect(scroll.documentVisibleRect.minY == 0 && !arrow.isHidden && topButton.isHidden,
                   "При возврате в начало должен снова появиться шеврон")
        let originalSize = document.frame.size
        document.setFrameSize(NSSize(width: originalSize.width, height: scroll.contentSize.height))
        scroll.reflectScrolledClipView(scroll.contentView)
        try expect(arrow.isHidden && topButton.isHidden, "Если всё помещается, оба элемента должны быть скрыты")
        document.setFrameSize(originalSize)
        scroll.reflectScrolledClipView(scroll.contentView)

        print("  \(title.stringValue) — Δy = \(circle.midY - capCenter) pt, Δx = \(circle.maxX - right) pt")
        try expect(abs(circle.midY - capCenter) <= 0.5 &&
                   abs(circle.maxX - right) <= 0.5 && close.frame.size == NSSize(width: 32, height: 32),
                   "Центр кружка должен совпадать с серединой прописной буквы, правый край — с краем текста")
    }


    private static func privacyLink(_ directory: URL) throws {
        let saved = AppLanguage.current
        defer { AppLanguage.current = saved }
        for language in AppLanguage.allCases {
            AppLanguage.current = language
            let suite = UUID().uuidString
            let store = UserDefaults(suiteName: suite)!
            defer { store.removePersistentDomain(forName: suite) }
            let progress = SetupProgress(store: store)
            let reader = KindleReader(name:"Test", address:"reader@kindle.com")
            let sender = "sender@example.org"
            let target = "https://escapism-commits.github.io/Drop2Read/" + (language == .english ? "en/" : "") + "privacy/"
            func check(_ window: KindleSettingsWindow) throws {
                guard let content = window.window?.contentView,
                      let link = content.subviews.first(where: { $0.identifier?.rawValue == "PrivacyPolicyLink" }) as? NSButton else {
                    throw TestFailure(message: "Missing policy in \(String(describing:window.setupScreen?.page))")
                }
                let center = NSPoint(x:link.frame.midX,y:link.frame.midY)
                try expect(!link.isHidden && link.isEnabled && link.accessibilityRole() == .link &&
                           link.accessibilityLabel() == localized("Политика конфиденциальности", "Privacy Policy") &&
                           link.attributedTitle.size().width <= link.frame.width && content.bounds.contains(link.frame) &&
                           content.hitTest(center) === link,
                           "Privacy link must be visible and clickable above the sender panel")
                func checkClearance(_ header: HeaderBackground) throws {
                    let top = header.frame.maxY - link.frame.maxY
                    guard let image = header.bitmapImageRepForCachingDisplay(in: header.bounds) else {
                        throw TestFailure(message: "Missing header image")
                    }
                    header.cacheDisplay(in: header.bounds, to: image)
                    let scale = CGFloat(image.pixelsHigh) / header.bounds.height
                    let columns = Int(link.frame.minX * scale)..<Int(ceil(link.frame.maxX * scale))
                    let rows = Int((top - 8) * scale)..<Int(ceil((top + link.frame.height) * scale))
                    let background = image.colorAt(x: 1, y: 1)
                    try expect(rows.allSatisfy { y in
                        columns.allSatisfy { x in image.colorAt(x: x, y: y) == background }
                    },
                               "Keep 8 pt of clear space above the privacy link in both headers")
                }
                if let step = window.setupScreen {
                    guard let header = step.subviews.compactMap({ $0 as? HeaderBackground }).first,
                          let picker = step.subviews.compactMap({ $0 as? LanguagePicker }).first,
                          let subtitle = step.subviews.compactMap({ $0 as? HeaderLabel }).first(where: {
                              $0.stringValue == localized("Мастер настройки", "Setup Wizard")
                          }) else { throw TestFailure(message: "Missing setup header") }
                    try checkClearance(header)
                    let leading = step.page == .ready ? step.primary.frame : subtitle.frame
                    try expect(header.frame.contains(link.frame) && link.alignment == .right &&
                               link.frame.maxX == picker.frame.maxX && link.frame.maxY < picker.frame.minY &&
                               link.frame.midY == leading.midY && leading.maxX + 8 <= link.frame.minX &&
                               link.attributedTitle.string == localized("Конфиденциальность ↗", "Privacy Policy ↗") &&
                               link.toolTip == link.accessibilityLabel(), "Privacy aligns with the right edge of the language picker")
                    step.setStepVisible(false)
                    try expect(link.alphaValue == 1, "The header link stays visible between steps")
                    step.setStepVisible(true)
                    try expect(step.page == .ready || step.primary.frame.minY == 28, "No empty footer under setup actions")
                } else {
                    guard let guide = content.subviews.compactMap({$0 as? NSButton}).first(where: {
                        $0.title == localized("Инструкция", "Guide")
                    }) else { throw TestFailure(message: "Missing guide in settings") }
                    guard let header = content.subviews.compactMap({ $0 as? HeaderBackground }).first,
                          let form = content.subviews.first(where: { $0.identifier?.rawValue == "AddressForm" })
                    else { throw TestFailure(message: "Missing settings header or address form") }
                    let size = content.frame.size
                    defer { content.setFrameSize(size) }
                    for width in [size.width, 430, 420, 400, 380, 360] {
                        content.setFrameSize(NSSize(width: width, height: size.height))
                        try checkClearance(header)
                        try expect(link.alignment == .right && link.frame.maxX == width - 28 &&
                                   link.frame.maxX == form.frame.maxX && link.frame.midY == guide.frame.midY &&
                                   link.frame.minX >= guide.frame.maxX + 12 && guide.nextKeyView === link &&
                                   header.frame.contains(link.frame),
                                   "Settings privacy aligns with the right edge of the form at width \(width)")
                    }
                }
                var opened = [String]()
                window.openExternalURL = { opened.append($0.absoluteString); return true }
                let page = window.setupScreen?.page
                link.performClick(nil)
                try expect(opened == [target] && window.setupScreen?.page == page, "Localized policy opens without advancing setup")
            }
            for page in SetupPage.allCases {
                let first = page == .kindle
                let c = KindleSettingsWindow(readers:first ? .init(devices:[]) : .init(devices:[reader],defaultID:reader.id),
                    senderAddress:first ? "" : sender, closesMail:false,
                    googleClient:GmailClient(config:.init(client_id:"test",client_secret:"test"),session:.shared))
                defer { c.close() }
                c.connectedGmailAccounts = { [] }
                c.finderRunning = { false }
                c.finderEnabled = { false }
                if first {
                    try check(c)
                    let menu = c.senderAddressMenu(accounts:[])
                    menu.performActionForItem(at:menu.numberOfItems-1)
                    try check(c)
                    c.window?.contentView?.subviews.compactMap { $0 as? ProviderPanel }.first?.goBack?()
                }
                if page == .finder { progress.approve(SetupChecks.pair(sender:sender,recipient:reader.address)) }
                progress.save(page)
                c.beginSetup(progress,showCompletion:page == .ready)
                try expect(c.setupScreen?.page == page, "Expected \(page) for privacy test")
                try check(c)
            }
        }
    }

    private static func guideDialog(_ directory: URL) throws {
        defer { AppLanguage.current = .russian }
        for language in [AppLanguage.russian, .english] {
            try checkGuideWindow(language, googleClient: nil)
            try checkGuideWindow(language, googleClient: GmailClient(config: .init(client_id: "test", client_secret: "test"), session: .shared))
        }
    }

    private static func checkGuideWindow(_ language: AppLanguage, googleClient: GmailClient?) throws {
        AppLanguage.current = language
        let controller = KindleSettingsWindow(readers: KindleReaders(devices: []), senderAddress: "", closesMail: false, googleClient: googleClient)
        guard let window = controller.window, let content = window.contentView,
              let guide = content.subviews.compactMap({ $0 as? NSButton }).first(where: { $0.title == localized("Инструкция", "Guide") }) else {
            throw TestFailure(message: "Не найдена ссылка на инструкцию")
        }
        window.animationBehavior = .none
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        for index in 0...1 {
            window.setContentSize(NSSize(width: index == 0 ? 488 : 360, height: content.bounds.height))
            guide.performClick(nil)
            guard let sheet = window.attachedSheet, let view = sheet.contentView,
                  let scroll = view.subviews.compactMap({ $0 as? NSScrollView }).first,
                  let text = scroll.documentView?.subviews.compactMap({ $0 as? NSTextView }).first,
                  let title = view.subviews.compactMap({ $0 as? NSTextField }).first(where: { plainGuide($0.stringValue) == guide.title }),
                  let close = view.subviews.compactMap({ $0 as? NSButton }).first(where: { $0.accessibilityLabel() == localized("Закрыть", "Close") }) else {
                throw TestFailure(message: "Нет диалога с инструкцией и кнопкой закрытия")
            }
            try expect(view.bounds.width == (index == 0 ? 438 : 360) && sheet.title == guide.title &&
                       scroll.hasVerticalScroller && text.frame.height > scroll.frame.height,
                       "Инструкция должна учитывать ширину родительского окна")
            if language == .russian {
                try expect(
                       plainGuide(text.string).hasPrefix("О приложении\n") && plainGuide(text.string).contains("Отправка книг на Kindle") &&
                       plainGuide(text.string).contains("Ограничения") &&
                       plainGuide(text.string).contains("«Все настройки» → «Ваша учётная запись» → «Адрес электронной почты Kindle»") &&
                       plainGuide(text.string).contains("В поле «Адрес отправителя» выбери свой почтовый адрес") &&
                       plainGuide(text.string).contains("«Добавить адрес отправителя»") && !plainGuide(text.string).contains("«Добавить адрес Kindle»") &&
                       plainGuide(text.string).contains("Если адреса нет в списке разрешённых") &&
                       plainGuide(text.string).contains("управлять «Почтой»") &&
                       plainGuide(text.string).contains("Обрати внимание: в одном письме можно отправить до \(KindleSelection.maxAttachments) файлов общим размером до \(KindleSelection.maxMegabytes) МБ.") &&
                       plainGuide(text.string).contains("Файл больше \(KindleSelection.maxMegabytes) МБ") &&
                       !plainGuide(text.string).contains("Проверка отправки") &&
                       !text.isEditable && close.frame.minY > scroll.frame.maxY,
                       "Инструкция должна прокручиваться отдельно от кнопки закрытия")
            }
            try checkGuideAlignment(view, text, close, gmailAvailable: googleClient != nil)
            try expect(close.title.isEmpty && close.frame.width >= 32 && close.frame.height >= 32 &&
                       close.frame.minX > title.frame.maxX &&
                       title.intrinsicContentSize.width <= title.frame.width && view.bounds.maxX - close.frame.maxX <= 24 &&
                       view.subviews.compactMap({ $0 as? NSButton }).filter({ !$0.isHidden }).count == 1 &&
                       view.hitTest(NSPoint(x: close.frame.midX, y: close.frame.midY)) === close,
                       "В начале инструкции виден только крестик справа от заголовка")
            sheet.animationBehavior = .none
            if index == 0 {
                guard let escape = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                    windowNumber: sheet.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                    isARepeat: false, keyCode: 53) else { throw TestFailure(message: "Не создано событие Escape") }
                _ = sheet.performKeyEquivalent(with: escape)
            } else {
                close.performClick(nil)
            }
            let deadline = Date().addingTimeInterval(1)
            while window.attachedSheet != nil && Date() < deadline {
                RunLoop.current.run(until: Date().addingTimeInterval(0.01))
            }
            try expect(window.attachedSheet == nil && window.isVisible && addressForm(in: content)?.isHidden == false,
                       "После закрытия инструкции должна быть видна форма настроек")
        }
    }

    private static func settingsPresentation(_ directory: URL) throws {
        let app = NSApplication.shared
        let controller = KindleSettingsWindow(readers: KindleReaders(devices: []), senderAddress: "", closesMail: true)
        guard let window = controller.window else {
            throw TestFailure(message: "Окно настроек не создано")
        }
        let otherWindow = NSWindow(contentRect: window.frame, styleMask: [.titled], backing: .buffered, defer: false)
        otherWindow.isReleasedWhenClosed = false
        defer {
            window.orderOut(nil)
            otherWindow.close()
        }
        otherWindow.orderFrontRegardless()
        controller.show()
        try expect(window.isVisible && app.orderedWindows.first === window, "Настройки должны открываться на переднем плане")
        otherWindow.orderFrontRegardless()
        try expect(app.orderedWindows.first === otherWindow, "Another window can cover settings")
        let behavior = window.collectionBehavior
        try expect(behavior.contains([.primary, .managed, .participatesInCycle]) &&
                   behavior.intersection([.moveToActiveSpace, .canJoinAllSpaces, .transient, .canJoinAllApplications]).isEmpty,
                   "Settings participate in Mission Control as a single regular window")
        window.orderOut(nil)
        controller.bringToFront(reopening: true)
        try expect(window.isVisible && window.collectionBehavior == behavior, "Explicit reopen retrieves a hidden window")
        let origin = window.frame.origin
        controller.bringToFront(reopening: true)
        try expect(window.collectionBehavior == behavior && window.frame.origin == origin,
                   "Reopening keeps a reachable window in place")
        window.setFrameOrigin(NSPoint(x: -99999, y: -99999))
        controller.bringToFront(reopening: true)
        try expect(NSScreen.screens.contains { $0.visibleFrame.intersects(window.frame) },
                   "Reopen recovers an offscreen window")
        try expect(app.orderedWindows.first === window && window.level == .normal,
                   "Повторное открытие должно поднимать обычное окно настроек")
    }

    private static func addressForm(in content: NSView) -> NSView? {
        content.subviews.first { $0.identifier?.rawValue == "AddressForm" }
    }

    private static func clickEmptySettingsSpace(in window: NSWindow) throws {
        guard let click = NSEvent.mouseEvent(with: .leftMouseDown, location: NSPoint(x: 10, y: 210),
                                             modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                             context: nil, eventNumber: 1, clickCount: 1, pressure: 1) else {
            throw TestFailure(message: "Не удалось создать клик в свободном месте окна")
        }
        window.sendEvent(click)
    }

    private static func toggleColors(_ directory: URL) throws {
        let controller = KindleSettingsWindow(readers: KindleReaders(devices: []), senderAddress: "", closesMail: true,
                                              donationImage: NSImage(size: NSSize(width: 150, height: 150)))
        guard let content = controller.window?.contentView,
              let link = content.subviews.flatMap({ $0.subviews }).compactMap({ $0 as? NSButton }).first(where: { $0.accessibilityLabel() == "Boosty" }),
              let linkColor = link.attributedTitle.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor,
              let rgb = linkColor.usingColorSpace(.sRGB),
              let row = content.subviews.first(where: { $0.identifier?.rawValue == "CloseMailRow" }),
              let toggle = row.subviews.compactMap({ $0 as? NSButton }).first,
              let space = CGColorSpace(name: CGColorSpace.sRGB) else {
            throw TestFailure(message: "Не найден переключатель")
        }
        try expect(rgb == NSColor(srgbRed: 0.43, green: 0.54, blue: 0.34, alpha: 1),
                   "Ссылка Boosty должна сохранять исходный оттенок Matcha")
        for (image, center) in [(toggle.image, 11), (toggle.alternateImage, 27)] {
            guard let image, image.size == NSSize(width: 38, height: 22),
                  let context = CGContext(data: nil, width: 38, height: 22, bitsPerComponent: 8,
                                          bytesPerRow: 152, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
                  let data = context.data else { throw TestFailure(message: "Нужен тумблер 38 × 22 pt") }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            image.draw(in: NSRect(origin: .zero, size: image.size))
            NSGraphicsContext.restoreGraphicsState()
            let pixels = data.assumingMemoryBound(to: UInt8.self)
            func color(_ x: Int, _ y: Int) -> [Int] {
                (0..<3).map { Int(pixels[y * 152 + x * 4 + $0]) }
            }
            let track = color(38 - center, 11)
            let white = [255, 255, 255]
            try expect((0..<38).filter { color($0, 11).allSatisfy { $0 >= 250 } } == Array(center-9..<center+9) &&
                       (0..<22).filter { color(center, $0).allSatisfy { $0 >= 250 } } == Array(2..<20) &&
                       color(center, 11) == white,
                       "Белый круг 18 pt с отступом 2 pt должен сохранять размер и положение")
            let border = color(19, 0)
            try expect(border != white && border != track && color(19, 21) == border &&
                       color(19, 1) == track && color(19, 20) == track,
                       "Сразу за контуром 1 pt должна начинаться заливка без белого зазора")
            if center == 11 {
                try expect(track.allSatisfy { (205...225).contains($0) }, "Выключенный тумблер должен быть светло-серым")
            }
        }
    }

    private static func settingsAutosave(_ directory: URL) throws {
        _ = NSApplication.shared
        let first = KindleReader(name: "Kindle", address: "test@kindle.com")
        let second = KindleReader(name: "Другой Kindle", address: "other@kindle.com")
        let controller = KindleSettingsWindow(readers: KindleReaders(devices: [first, second], defaultID: first.id),
                                              senderAddress: "test@example.com", closesMail: true)
        guard let window = controller.window, let content = window.contentView,
              let form = addressForm(in: content),
              let closeMailRow = content.subviews.first(where: { $0.identifier?.rawValue == "CloseMailRow" }),
              let toggle = closeMailRow.subviews.compactMap({ $0 as? NSButton }).first(where: {
                  $0.accessibilityLabel() == "Закрывать Почту после отправки"
              }),
              let recipient = form.subviews.compactMap({ $0 as? NSTextField }).first(where: {
                  $0.accessibilityLabel() == "Адрес Kindle"
              }),
              let sender = form.subviews.compactMap({ $0 as? NSTextField }).first(where: {
                  $0.accessibilityLabel() == "Адрес отправителя"
              }) else {
            throw TestFailure(message: "Элементы настроек не найдены")
        }
        try expect(!content.subviews.compactMap { $0 as? NSButton }.contains { $0.title == "Сохранить" },
                   "В окне не должно быть кнопки сохранения")

        var savedReaders: [KindleReaders] = []
        var savedSenders: [String] = []
        var savedToggle: [Bool] = []
        controller.onSaveReaders = { savedReaders.append($0) }
        controller.onSaveSender = { value,_ in savedSenders.append(value) }
        controller.onSaveCloseMail = { savedToggle.append($0) }
        controller.show()
        defer { window.orderOut(nil) }

        for field in [recipient, sender] {
            for x in [CGFloat(2), field.frame.midX, form.bounds.width - 2] {
                let click = form.convert(NSPoint(x: x, y: field.frame.midY), to: content)
                guard let picker = form.hitTest(click) as? NSButton else {
                    throw TestFailure(message: "Всё поле должно открывать список")
                }
                if x == field.frame.midX {
                    let probe = PickerProbe()
                    let original = (picker.target, picker.action)
                    picker.target = probe
                    picker.action = #selector(PickerProbe.clicked(_:))
                    let event = NSEvent.mouseEvent(with: .leftMouseDown, location: content.convert(click, to: nil),
                        modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                        context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
                    window.sendEvent(event)
                    (picker.target, picker.action) = original
                    try expect(probe.count == 1, "Клик по тексту должен вызвать действие стрелки")
                }
            }
        }
        let pair = SetupChecks.pair(sender: "A@example.com", recipient: second.address)
        try expect(pair == SetupChecks.pair(sender: "a@example.com", recipient: second.address.uppercased()) &&
                   pair != SetupChecks.pair(sender: "a@example.com", recipient: first.address) &&
                   pair != SetupChecks.pair(sender: "b@example.com", recipient: second.address), "Проверка каждой пары")
        let alert = SetupChecks.amazonAlert(sender: "a@example.com", recipient: second.address)
        try expect(alert.informativeText.contains(second.address) && alert.informativeText.contains("a@example.com") &&
                   alert.buttons.last?.keyEquivalent != "\r", "Отправка требует явного согласия")
        func showsSaved(_ view: NSView?) -> Bool {
            view?.subviews.contains { !$0.isHidden && ($0 as? NSTextField)?.stringValue == "✓ Сохранено" } == true
        }
        controller.selectKindleAddress(second.address)
        try expect(showsSaved(form), "Подтверждение выбора Kindle")
        controller.selectSenderFromMail("mail@example.com")
        try expect(showsSaved(form), "Подтверждение выбора отправителя")
        toggle.performClick(nil)
        try expect(showsSaved(toggle.superview), "Подтверждение переключателя")
        try expect(savedReaders.last?.defaultReader == second && savedSenders == ["mail@example.com"] &&
                   savedToggle == [false] && window.isVisible, "Выбор и переключатель должны сохраняться сразу")

        window.makeFirstResponder(recipient)
        guard let kindleEditor = recipient.currentEditor() else {
            throw TestFailure(message: "Не удалось начать ручное редактирование")
        }
        kindleEditor.string = "new@kindle.com"
        controller.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: recipient))
        window.makeFirstResponder(nil)
        try expect(savedReaders.count == 1, "Смена фокуса сама по себе не должна сохранять черновик")
        try clickEmptySettingsSpace(in: window)
        try expect(savedReaders.last?.defaultReader?.address == "new@kindle.com",
                   "Корректный адрес Kindle должен сохраниться по клику в свободном месте")
        try expect(!sender.isEditable && savedSenders == ["mail@example.com"],
                   "Отправитель должен сохраняться только при выборе из списка")

        controller.onSaveReaders = { _ in throw CocoaError(.fileWriteNoPermission) }
        let savedLanguage = AppLanguage.current
        defer { AppLanguage.current = savedLanguage }
        for language in [AppLanguage.russian, .english] {
            AppLanguage.current = language
            let ru = language == .russian
            try expect(SettingsFailure.title == (ru ? "Что-то пошло не так" : "Something went wrong") &&
                       SettingsFailure.details == (ru ? "Попробуй ещё раз." : "Try again."),
                       "Открытие настроек и сохранение языка используют общую ошибку")
            controller.selectKindleAddress(first.address)
            try expect(recipient.stringValue == "new@kindle.com" && controller.matchesSavedReader(savedReaders.last!.defaultReader!),
                       "При отказе записи в поле должен остаться сохранённый получатель")
            let message = ru ? "Что-то пошло не так. Попробуй ещё раз." : "Something went wrong. Try again."
            try expect(window.isVisible && window.attachedSheet == nil && form.subviews.compactMap { $0 as? NSTextField }
                .contains { $0.stringValue == message },
                       "Ошибка записи должна появиться под полем без отдельного окна")
        }
        try expect(!showsSaved(form), "После ошибки нельзя показывать успех")
    }

    private static func addressAlignment(_ directory: URL) throws {
        let reader = KindleReader(name: "Reader", address: "reader@kindle.com")
        let controller = KindleSettingsWindow(readers: KindleReaders(devices: [reader]),
                                              senderAddress: "sender@example.com", closesMail: false)
        guard let window = controller.window, let content = window.contentView, let form = addressForm(in: content) else {
            throw TestFailure(message: "Нет формы адресов")
        }
        window.animationBehavior = .none
        controller.show()
        defer { window.close() }
        window.makeFirstResponder(nil)
        let fields = form.subviews.compactMap { $0 as? NSTextField }.filter { $0.placeholderString != nil }
        let borders = form.subviews.compactMap { $0 as? NSBox }
        try expect(fields.count == 2, "Ожидаются два поля адресов")
        for field in fields {
            guard let border = borders.first(where: { $0.frame.contains(field.frame) }) else {
                throw TestFailure(message: "Нет рамки поля адреса")
            }
            try expect(field.frame.midY == border.frame.midY && field.frame.height == 19,
                       "Для обоих адресов нужна одна высота строки по центру поля")
            func inkRows() throws -> ClosedRange<Int> {
                let area = border.frame.insetBy(dx: 0, dy: 2)
                guard let bitmap = form.bitmapImageRepForCachingDisplay(in: area) else {
                    throw TestFailure(message: "Не удалось отрисовать адрес")
                }
                form.cacheDisplay(in: area, to: bitmap)
                let scale = CGFloat(bitmap.pixelsWide) / area.width
                let rows = (0..<bitmap.pixelsHigh).filter { y in
                    (Int(10 * scale)..<Int(120 * scale)).contains { x in
                        (bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)?.redComponent ?? 1) < 0.74
                    }
                }
                guard let top = rows.first, let bottom = rows.last else { throw TestFailure(message: "Текст адреса не виден") }
                try expect(abs(CGFloat(top + bottom + 1 - bitmap.pixelsHigh)) <= scale * 1.5,
                           "Текст должен быть визуально по центру с учётом выносных элементов")
                return top...bottom
            }
            let initial = try inkRows()
            if field.isEditable {
                window.makeFirstResponder(field)
                guard let editor = field.currentEditor() as? NSTextView else { throw TestFailure(message: "Нет редактора Kindle") }
                editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
                let editing = try inkRows()
                window.makeFirstResponder(nil)
                let finished = try inkRows()
                try expect(initial == editing && editing == finished, "При редактировании текст не должен сдвигаться")
            }
        }
    }

    private static func settingsLayout(_ directory: URL) throws {
        _ = NSApplication.shared
        let controller = KindleSettingsWindow(readers: KindleReaders(devices: []), senderAddress: "", closesMail: true)
        guard let content = controller.window?.contentView,
              let form = addressForm(in: content) else {
            throw TestFailure(message: "Элементы окна настроек не найдены")
        }
        try expect(!content.subviews.compactMap { $0 as? NSButton }.contains { $0.title == "Проверить настройки" },
                   "У проверки не должно быть отдельной кнопки в общем блоке")
        let closeMailRow = content.subviews.first { $0.identifier?.rawValue == "CloseMailRow" }
        let borders = form.subviews.compactMap { $0 as? NSBox }.sorted { $0.frame.minY < $1.frame.minY }
        try expect(borders.count == 2 && borders[1].frame.minY - borders[0].frame.minY == 68,
                   "Сохраняем компактный интервал между группами адресов")
        try expect(!(form is NSBox) && closeMailRow.map { form.frame.minY + 40 - $0.frame.maxY == 16 } == true,
                   "Без сообщения под адресом переключатель должен стоять ближе к полям")
        let labels = form.subviews.compactMap { $0 as? NSTextField }
        let titles = labels.filter { ["Адрес Kindle", "Адрес отправителя"].contains($0.stringValue) }
        let addresses = labels.filter { $0.placeholderString != nil }
        let toggleLabel = closeMailRow?.subviews.compactMap { $0 as? NSTextField }.first
        try expect(titles.count == 2 && titles.allSatisfy { $0.font?.pointSize == 14 } &&
                   addresses.count == 2 && addresses.allSatisfy { $0.font?.pointSize == 14 && $0.intrinsicContentSize.height <= $0.frame.height } &&
                   toggleLabel?.font?.pointSize == 14,
                   "Подписи и адреса должны быть 14 пт и помещаться в поля")
        let outlines = form.subviews.compactMap { $0 as? NSBox }
        let inactiveBorder = NSColor(srgbRed: 0.82, green: 0.82, blue: 0.84, alpha: 1)
        try expect(outlines.count == 2 && outlines.allSatisfy { outline in
            outline.borderColor.usingColorSpace(.sRGB) == inactiveBorder &&
            titles.contains { $0.frame.minY - outline.frame.maxY == 8 }
        }, "Оба поля должны иметь светло-серую рамку и отступ 8 пт от границы подписи")
        let limits = "До \(KindleSelection.maxMegabytes) МБ и \(KindleSelection.maxAttachments) файлов"
        let headerLabels = content.subviews.compactMap { $0 as? NSTextField }
        try expect(!headerLabels.contains { $0.stringValue == limits }, "Лимиты должны быть в инструкции")
        guard let title = headerLabels.first(where: { $0.stringValue == "Drop2Read" }),
              let guide = content.subviews.compactMap({ $0 as? NSButton }).first(where: { $0.title == "Инструкция" }) else {
            throw TestFailure(message: "Заголовок или ссылка на инструкцию не найдены")
        }
        try expect(title.frame.minX + 3 == form.frame.minX && !content.subviews.contains { $0 is NSImageView } &&
                   !headerLabels.contains { $0.stringValue == "Отправка книг из Finder через Почту" },
                   "Заголовок сохраняет отступ, иконка рисуется только на фоне шапки")
        try expect(guide.attributedTitle.size().width <= guide.frame.width &&
                   title.font == HeaderBackground.brandFont && title.font?.pointSize == 36 &&
                   title.intrinsicContentSize.width <= title.frame.width && title.intrinsicContentSize.height <= title.frame.height &&
                   guide is PointingHandButton && guide.accessibilityRole() == .link &&
                   headerLabels.count == 1 && guide.frame.minX == form.frame.minX &&
                   title.frame.minY == guide.frame.maxY &&
                   content.subviews.contains { view in
                       view.identifier?.rawValue == "HeaderBackground" &&
                       view.frame.minX == 0 && view.frame.width == content.bounds.width &&
                       view.frame.maxY == content.bounds.maxY && view.frame.minY - form.frame.maxY == 24 &&
                       guide.frame.minY - view.frame.minY == 18 && view.frame.height == 121 &&
                       view.frame.maxY - title.frame.maxY == 35 &&
                       view.hitTest(NSPoint(x: 10, y: view.frame.midY)) === view
                   },
                   "Шапка должна занимать всю ширину, сохранять отступы и принимать перетаскивание за фон")
        let buttons = form.subviews.compactMap { $0 as? NSButton }
        try expect(buttons.contains { $0.accessibilityLabel() == "Выбрать адрес Kindle" },
                   "В поле Kindle должна быть стрелка выбора адреса")
        let senderHelp = buttons.first { $0.accessibilityLabel() == "Как настроить адрес отправителя" }?.toolTip
        try expect(senderHelp == "Выбери адрес Gmail или «Почты» на Mac. Если его нет в списке, нажми «Добавить адрес отправителя». Лучше использовать адрес, на который зарегистрирован твой аккаунт Amazon.",
                   "Подсказка ⓘ должна объяснять, откуда берутся адреса и как подключить новый")
        guard let picker = buttons.first(where: { $0.accessibilityLabel() == "Выбрать адрес отправителя" }),
              let sender = form.subviews.compactMap({ $0 as? NSTextField }).first(where: { $0.accessibilityLabel() == "Адрес отправителя" }) else {
            throw TestFailure(message: "Стрелка или поле отправителя не найдены")
        }
        try expect(picker.frame.minX >= sender.frame.maxX && picker.frame.midY == sender.frame.midY,
                   "Стрелка должна быть справа от текста в строке отправителя")
        try expect(!sender.isEditable && !sender.isSelectable &&
                   !buttons.contains { $0.attributedTitle.string == "Проверить подключение" },
                   "Отправителя можно выбрать из Почты без ручного ввода и отдельной проверки")
    }

    private static func senderConnectionRestoration(_ directory: URL) throws {
        let address = "mail@example.com"
        let saved = AppLanguage.current
        defer { AppLanguage.current = saved }
        for language in AppLanguage.allCases {
            AppLanguage.current = language
            let controller = KindleSettingsWindow(readers: KindleReaders(devices: []),
                                                  senderAddress: address, closesMail: true)
            guard let content = controller.window?.contentView, let form = addressForm(in: content) else {
                throw TestFailure(message: "Поля адресов не найдены")
            }
            let labels = form.subviews.compactMap { $0 as? NSTextField }
            let expected = language == .russian
                ? "Адрес недоступен в Почте. Выбери другой в настройках приложения."
                : "Address unavailable in Mail. Choose another in the app settings."
            controller.showMissingSender(from: [])
            guard let feedback = labels.first(where: { $0.stringValue == expected }) else {
                throw TestFailure(message: "Ошибка должна появляться и при удалении последнего аккаунта Почты")
            }
            try expect(feedback.intrinsicContentSize.width <= feedback.bounds.width,
                       "Подсказка о недоступном отправителе должна помещаться полностью")
            controller.refreshSenderConnection(from: ["other@example.com"])
            try expect(feedback.stringValue == expected, "Отсутствие выбранного адреса при других доступных адресах")
            controller.refreshSenderConnection(from: [address.uppercased()])
            try expect(feedback.stringValue.isEmpty,
                       "Доступный адрес должен очистить ошибку даже при отличающемся регистре")
        }
    }

    private static func senderConnectionFeedback(_ directory: URL) throws {
        let controller = KindleSettingsWindow(readers: KindleReaders(devices: []),
                                              senderAddress: "old@example.com", closesMail: true)
        guard let content = controller.window?.contentView,
              let form = addressForm(in: content),
              let sender = form.subviews.compactMap({ $0 as? NSTextField }).first(where: { $0.accessibilityLabel() == "Адрес отправителя" }),
              let recipient = form.subviews.compactMap({ $0 as? NSTextField }).first(where: { $0.accessibilityLabel() == "Адрес Kindle" }),
              let outline = form.subviews.compactMap({ $0 as? NSBox }).first(where: { $0.frame.contains(sender.frame) }) else {
            throw TestFailure(message: "Элементы формы не найдены")
        }
        guard let closeMailRow = content.subviews.first(where: { $0.identifier?.rawValue == "CloseMailRow" }) else {
            throw TestFailure(message: "Переключатель закрытия Почты не найден")
        }
        let addressColor = NSColor(srgbRed: 0x62 / 255.0, green: 0x62 / 255.0, blue: 0x62 / 255.0, alpha: 1)
        try expect([recipient, sender].allSatisfy {
            $0.textColor?.usingColorSpace(.sRGB) == addressColor && $0.font == .systemFont(ofSize: 14, weight: .regular)
        }, "Оба адреса должны быть набраны обычным шрифтом 14 пт, цвет sRGB #626262")
        let initialY = closeMailRow.frame.minY
        let labels = form.subviews.compactMap { $0 as? NSTextField }
        controller.refreshSenderConnection(from: ["mail@example.com"])
        recipient.stringValue = "не адрес Kindle"
        controller.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: recipient))
        guard let window = controller.window else { throw TestFailure(message: "Окно настроек не найдено") }
        try clickEmptySettingsSpace(in: window)
        guard let recipientTitle = labels.first(where: { $0.stringValue == "Адрес Kindle" }),
              let senderTitle = labels.first(where: { $0.stringValue == "Адрес отправителя" }),
              let recipientError = labels.first(where: { $0.stringValue == "Введи адрес вида name@kindle.com." }),
              let senderFeedback = labels.first(where: { $0.stringValue == "Адрес недоступен в Почте. Выбери другой в настройках приложения." }) else {
            throw TestFailure(message: "Ошибки обоих адресов должны быть видны")
        }
        try expect(recipientError.frame.minX == recipientTitle.frame.minX &&
                   senderFeedback.frame.minX == senderTitle.frame.minX &&
                   recipient.frame.minY - recipientError.frame.maxY == sender.frame.minY - senderFeedback.frame.maxY &&
                   recipient.frame.minY - sender.frame.minY == 71 &&
                   recipientError.frame.minY >= senderTitle.frame.maxY &&
                   recipientError.textColor == .systemRed && senderFeedback.textColor == .systemRed &&
                   outline.borderColor == .systemRed && sender.stringValue == "old@example.com",
                   "Исчезнувший адрес должен оставаться видимым с красной обводкой и сообщением")
        try expect(initialY - closeMailRow.frame.minY == 8 &&
                   senderFeedback.convert(senderFeedback.bounds, to: content).minY - closeMailRow.frame.maxY == 4,
                   "При двух ошибках должно оставаться место для обеих подписей")
        controller.selectSenderFromMail("mail@example.com")
        try expect(closeMailRow.frame.minY == initialY - 3 && senderFeedback.stringValue.isEmpty &&
                   outline.borderColor != .systemRed && sender.stringValue == "mail@example.com",
                   "Выбор нового адреса должен убрать сообщение и придвинуть переключатель обратно")
    }

    private static func addressMenuStyle(_ directory: URL) throws {
        let saved = (AppLanguage.current, KindleTheme.current)
        defer { (AppLanguage.current, KindleTheme.current) = saved }
        for language in AppLanguage.allCases {
            AppLanguage.current = language
            for theme in interfaceThemes {
                KindleTheme.current = theme
                for kindle in [true, false] {
                    let address = String(repeating: "long.", count: 15) + (kindle ? "@kindle.com" : "@example.org")
                    var selected: String?
                    var added = false
                    let command = kindle ? AddressMenu.addKindleTitle : AddressMenu.addSenderTitle
                    let menu = AddressMenu(addresses: [address, "other@example.org"], currentAddress: address.uppercased(),
                                           addTitle: command, add: { added = true }, remove: kindle ? { _ in } : nil,
                                           select: { selected = $0 })
                    guard let row = menu.items.first?.view, let add = menu.items.last?.view,
                          let pick = row.subviews.compactMap({ $0 as? NSButton }).first,
                          let action = add.subviews.compactMap({ $0 as? NSButton }).first,
                          let mark = row.subviews.compactMap({ $0 as? NSImageView }).first,
                          let plus = add.subviews.compactMap({ $0 as? NSImageView }).first else {
                        throw TestFailure(message: "Нужны адрес, галочка и команда с плюсом")
                    }
                    row.frame.size.width = menu.minimumWidth
                    add.frame.size.width = menu.minimumWidth
                    let buttons = row.subviews.compactMap { $0 as? NSButton }
                    try expect(menu.items.first?.state == .on && mark.image != nil && plus.image != nil &&
                               plus.frame.midX == mark.frame.midX && plus.frame.maxX < action.frame.minX &&
                               pick.frame.minX == action.frame.minX && action.title == command &&
                               pick.accessibilityLabel() == address && action.accessibilityLabel() == command &&
                               pick.toolTip == address && pick.cell?.lineBreakMode == .byTruncatingMiddle &&
                               buttons.count == (kindle ? 2 : 1), "Проверка строк меню, \(language), \(theme)")
                    if kindle {
                        let cross = buttons[1]
                        try expect(cross.frame.midX == menu.minimumWidth - 18.5 && cross.frame.minX > pick.frame.maxX &&
                                   cross.contentTintColor == .secondaryLabelColor && cross.frame.width >= 24,
                                   "Крестик должен совпасть с шевроном и иметь удобную область нажатия")
                    }
                    menu.menu(menu, willHighlight: menu.items[1])
                    if theme == .matcha {
                        guard let enter = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                                          timestamp: 0, windowNumber: 0, context: nil,
                                                          characters: "\r", charactersIgnoringModifiers: "\r",
                                                          isARepeat: false, keyCode: 36) else {
                            throw TestFailure(message: "Нет события Enter")
                        }
                        try expect(menu.performKeyEquivalent(with: enter) && selected == "other@example.org",
                                   "Enter выбирает выделенный адрес")
                        menu.menu(menu, willHighlight: menu.items.last)
                        try expect(menu.performKeyEquivalent(with: enter) && added, "Enter вызывает добавление")
                        added = false
                        menu.menu(menu, willHighlight: nil)
                        try expect(!menu.performKeyEquivalent(with: enter), "Без выделения Enter не выполняет действие")
                    }
                    menu.performActionForItem(at: 0)
                    try expect(selected == address && !added, "Выбор должен передавать полный адрес")
                    if theme == .matcha {
                        action.performClick(nil)
                        try expect(added, "Кнопка добавления должна вызывать исходную команду")
                    }
                }
            }
        }
    }

    private static func kindleAddressRemoval(_ directory: URL) throws {
        let first = KindleReader(name: "Первая", address: "first@kindle.com")
        let second = KindleReader(name: "Вторая", address: "second@kindle.com")
        var readers = KindleReaders(devices: [first, second], defaultID: first.id)
        var selected: String?
        var requestedRemoval: String?
        let menu = AddressMenu(addresses: readers.devices.map(\.address), currentAddress: first.address,
                               add: {}, remove: { requestedRemoval = $0 }, select: { selected = $0 })
        guard let row = menu.items[1].view,
              let cross = row.subviews.compactMap({ $0 as? NSButton }).first(where: {
                  $0.accessibilityLabel() == "Удалить \(second.address)"
              }),
              let pick = row.subviews.compactMap({ $0 as? NSButton }).first(where: { $0.title == second.address }) else {
            throw TestFailure(message: "В строке адреса ожидаются выбор и крестик удаления")
        }
        try expect(cross.frame.minX > pick.frame.maxX && menu.items.last?.title == "Добавить адрес Kindle",
                   "Крестик должен быть справа, а добавление оставаться внизу")
        cross.performClick(nil)
        try expect(requestedRemoval == second.address && selected == nil && readers.defaultReader == first,
                   "Крестик должен запросить удаление своего адреса без его выбора")
        let confirmation = KindleSettingsWindow.kindleRemovalAlert(for: requestedRemoval ?? "")
        try expect(confirmation.messageText == "Удалить адрес Kindle?" &&
                   confirmation.informativeText == "\(second.address) будет удалён из списка читалок." &&
                   confirmation.buttons.map(\.title) == ["Отмена", "Удалить"],
                   "Подтверждение должно показывать нужный адрес и предлагать отмену")
        pick.performClick(nil)
        try expect(selected == second.address, "Нажатие на адрес выбирает его обычным способом")
        readers.removeAddress(first.address)
        try expect(readers.devices == [second] && readers.defaultReader == second,
                   "После удаления основного адреса должен остаться следующий адрес")
        let controller = KindleSettingsWindow(readers: readers, senderAddress: "test@example.com", closesMail: true)
        var saved: KindleReaders?
        controller.onSaveReaders = { saved = $0 }
        controller.removeKindleAddress(second.address)
        try expect(saved?.devices.isEmpty == true && saved?.defaultReader == nil,
                   "Удаление последнего адреса должно сохраняться сразу после подтверждения")
    }

    private static func readerList(_ directory: URL) throws {
        _ = NSApplication.shared
        let first = KindleReader(name: "Первая", address: "first@kindle.com")
        let second = KindleReader(name: "Вторая", address: "second@kindle.com")
        var readers = KindleReaders(devices: [first, second], defaultID: first.id)
        let menu = AddressMenu(addresses: readers.devices.map(\.address), currentAddress: first.address,
                               add: {}) { readers.selectAddress($0) }
        let rows = menu.items.filter { !$0.isSeparatorItem }
        try expect(rows.map(\.title) == [first.address, second.address, "Добавить адрес Kindle"], "Адреса и «Добавить адрес Kindle» должны быть в одном меню")
        try expect(rows.first?.state == .on && rows[1].state == .off, "Текущий адрес должен быть отмечен")
        menu.performActionForItem(at: 1)
        try expect(readers.defaultReader == second && readers.devices == [first, second],
                   "Выбор существующего адреса должен сохранить оба адреса и записи читалок")
        readers.selectAddress(second.address.uppercased())
        try expect(readers.devices.count == 2 && readers.defaultID == second.id, "Регистр не должен создавать дубликаты")
        readers.selectAddress("new@kindle.com")
        try expect(readers.devices.count == 3 && readers.defaultReader?.address == "new@kindle.com",
                   "Новый адрес должен добавляться и становиться текущим")
        try expect(readers.devices.prefix(2) == [first, second], "Добавление не должно заменять старые адреса")
    }

    private static func readerListLayout(_ directory: URL) throws {
        _ = NSApplication.shared
        let addresses = (1...12).map { "family-reader-\($0)@kindle.com" }
        var adding = false
        let menu = AddressMenu(addresses: addresses, currentAddress: addresses[0],
                               add: { adding = true }, select: { _ in })
        try expect(menu.items.prefix(addresses.count).map(\.title) == addresses, "Длинный список должен содержать все адреса")
        try expect(menu.items.dropLast().last?.isSeparatorItem == true && menu.items.last?.title == "Добавить адрес Kindle",
                   "Добавление должно стоять внизу меню после разделителя")
        menu.performActionForItem(at: menu.numberOfItems - 1)
        try expect(adding, "Кнопка должна начинать добавление нового адреса")
        let empty = AddressMenu(addresses: [], currentAddress: "", add: {}, select: { _ in })
        try expect(empty.items.map(\.title) == ["Добавить адрес Kindle"] &&
                   empty.items.first?.accessibilityLabel() == "Добавить адрес Kindle", "В пустом списке нужен один пункт без разделителя")
    }

    private static func senderLoadingState(_ directory: URL) throws {
        let controller = KindleSettingsWindow(readers: KindleReaders(devices: []),
                                              senderAddress: "", closesMail: true)
        controller.loadAccounts = { [] }
        guard let content = controller.window?.contentView,
              let form = addressForm(in: content),
              let picker = form.subviews.compactMap({ $0 as? NSButton }).first(where: { $0.accessibilityLabel() == "Выбрать адрес отправителя" }),
              let indicator = form.subviews.compactMap({ $0 as? NSProgressIndicator }).first,
              let label = form.subviews.compactMap({ $0 as? NSTextField }).first(where: { $0.stringValue == "Загружаем адреса…" }),
              let sender = form.subviews.compactMap({ $0 as? NSTextField }).first(where: { $0.accessibilityLabel() == "Адрес отправителя" }) else {
            throw TestFailure(message: "Элементы загрузки адресов не найдены")
        }
        try expect(label.isHidden && indicator.isHidden && !sender.isHidden, "Индикатор должен появляться только при запросе")
        picker.performClick(nil)
        try expect(!label.isHidden && !indicator.isHidden && sender.isHidden && picker.isHidden,
                   "Загрузка должна отображаться прямо в поле отправителя")
        let deadline = Date().addingTimeInterval(2)
        while picker.isHidden && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        }
        try expect(label.isHidden && indicator.isHidden && !picker.isHidden && picker.isEnabled &&
                   !sender.isHidden && sender.stringValue.isEmpty,
                   "Пустой ответ должен вернуть поле и стрелку без выбора отправителя")
        let feedback = form.subviews.compactMap { $0 as? NSTextField }.first { $0.frame.maxY < sender.frame.minY }
        try expect(feedback?.stringValue.isEmpty == true, "Пустой список не должен дублировать пункт добавления под полем")
    }

    private static func senderList(_ directory: URL) throws {
        _ = NSApplication.shared
        let addresses = (1...9).map { "user\($0)@example.com" }
        let controller = KindleSettingsWindow(readers: KindleReaders(devices: []),
                                              senderAddress: addresses[0].uppercased(), closesMail: true)
        var selected: String?
        var openedURLs: [URL] = []
        guard let window = controller.window,
              let form = window.contentView.flatMap({ addressForm(in: $0) }) else {
            throw TestFailure(message: "Окно настроек не создано")
        }
        let labels = form.subviews.compactMap { $0 as? NSTextField }
        guard let sender = labels.first(where: { $0.accessibilityLabel() == "Адрес отправителя" }) else {
            throw TestFailure(message: "Поле отправителя не найдено")
        }
        controller.show()
        defer { window.orderOut(nil) }
        window.makeFirstResponder(sender)
        try expect(sender.currentEditor() == nil, "Список отправителей не должен открывать текстовый редактор")
        var fieldWasFocusedAtOpen = true
        controller.onSaveSender = { value,_ in selected = value }
        controller.openExternalURL = { url in
            openedURLs.append(url)
            fieldWasFocusedAtOpen = sender.currentEditor() != nil
            return openedURLs.count == 1
        }
        let menu = controller.senderAddressMenu(accounts: addresses)
        let addTitle = "Добавить адрес отправителя"
        try expect(menu.items.prefix(addresses.count).map(\.title) == addresses, "Все адреса отправителя должны быть доступны в меню")
        try expect(menu.items.first?.state == .on, "Текущий адрес определяется без учёта регистра")
        try expect(menu.items.dropLast().last?.isSeparatorItem == true && menu.items.last?.title == addTitle &&
                   menu.items.last?.accessibilityLabel() == addTitle,
                   "Подключение аккаунта должно быть доступно внизу списка")
        menu.performActionForItem(at: menu.numberOfItems - 1)
        try expect(openedURLs.first?.lastPathComponent == "Mail.app" && selected == nil,
                   "Добавление должно открывать Почту и сохранять текущий выбор")
        try expect(!fieldWasFocusedAtOpen && sender.currentEditor() == nil,
                   "Поле должно потерять фокус до открытия системных настроек")
        let feedback = labels.first { $0.frame.maxY < sender.frame.minY }
        try expect(feedback?.stringValue.isEmpty == true,
                   "Успешное открытие системного раздела не должно показывать временную подсказку")
        menu.performActionForItem(at: addresses.count - 1)
        try expect(selected == addresses.last, "Нажатие должно выбирать адрес из списка")
        let empty = controller.senderAddressMenu(accounts: [])
        try expect(empty.items.map(\.title) == [addTitle], "Подключение аккаунта доступно и в пустом списке")
        empty.performActionForItem(at: 0)
        try expect(openedURLs.count == 2 && openedURLs.allSatisfy { $0.isFileURL && $0.lastPathComponent == "Mail.app" },
                   "Settings and onboarding both open Mail, including when there are no senders")
        try expect(labels.contains { $0.stringValue == "Открой «Почта → Добавить учётную запись»." },
                   "Если системный раздел не открылся, под полем должен появиться путь через Почту")
    }

    private static func senderRefreshAfterSettings(_ directory: URL) throws {
        let saved = AppLanguage.current
        defer { AppLanguage.current = saved }
        for language in AppLanguage.allCases {
            AppLanguage.current = language
            try checkSenderRefreshAfterSettings()
        }
    }

    private static func checkSenderRefreshAfterSettings() throws {
        let previous = "old@example.com"
        let added = "new@example.com"
        let controller = KindleSettingsWindow(readers: KindleReaders(devices: []),
                                              senderAddress: previous, closesMail: true)
        guard let window = controller.window else { throw TestFailure(message: "Окно не найдено") }
        var fetches = 0
        var accounts = [previous, added]
        var opensSettings = true
        var selected: String?
        controller.loadAccounts = {
            fetches += 1
            return accounts
        }
        controller.openExternalURL = { _ in opensSettings }
        controller.onSaveSender = { value,_ in selected = value }
        let didReturn = Notification(name: NSWindow.didBecomeKeyNotification, object: window)
        controller.windowDidBecomeKey(didReturn)
        try expect(fetches == 0,
                   "Обычное переключение на окно не должно обращаться к Почте")

        let menu = controller.senderAddressMenu(accounts: [previous])
        menu.performActionForItem(at: menu.numberOfItems - 1)
        controller.windowDidBecomeKey(didReturn)
        let deadline = Date().addingTimeInterval(2)
        while fetches < 1 && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        }
        // Opening the menu refreshes feedback again, so inspect it before taking the menu.
        guard let form = window.contentView.flatMap({ addressForm(in: $0) }) else {
            throw TestFailure(message: "Нет формы адресов после возврата")
        }
        let fields = form.subviews.compactMap { $0 as? NSTextField }
        guard let sender = fields.first(where: { $0.stringValue == previous }),
              let feedback = fields.first(where: { $0.frame.maxY < sender.frame.minY }) else {
            throw TestFailure(message: "Нет поля отправителя или подписи под ним")
        }
        try expect(!feedback.stringValue.isEmpty && selected == nil,
                   "После добавления нужна подсказка без автоматического выбора")
        var latest:AddressMenu?
        let button = NSButton()
        controller.refreshSenderMenu(from:button) { latest = $0 }
        RunLoop.current.run(until:Date().addingTimeInterval(0.1))
        guard let refreshed = latest else { throw TestFailure(message:"Missing freshly loaded addresses") }
        try expect(fetches == 2, "Menu always requests current addresses")
        try expect(refreshed.items.prefix(2).map(\.title) == [previous, added] &&
                   refreshed.items.first?.state == .on && selected == nil,
                   "Обновление должно добавить новый адрес и сохранить прежний выбор")
        refreshed.performActionForItem(at: 1)
        try expect(selected == added,
                   "Новый адрес должен выбираться из готового списка, который используется один раз")
        controller.windowDidBecomeKey(didReturn)
        RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        try expect(fetches == 2, "Следующее переключение на окно не должно запускать повторную загрузку")

        accounts = [previous]
        menu.performActionForItem(at: menu.numberOfItems - 1)
        controller.windowDidBecomeKey(didReturn)
        let secondDeadline = Date().addingTimeInterval(2)
        while fetches < 3 && Date() < secondDeadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        }
        let unavailable = AppLanguage.current == .russian
            ? "Адрес недоступен в Почте. Выбери другой в настройках приложения."
            : "Address unavailable in Mail. Choose another in the app settings."
        try expect(feedback.stringValue == unavailable && feedback.textColor == .systemRed,
                   "После возврата должна сохраняться ошибка недоступного отправителя")
        try expect(fetches == 3,
                   "Если новый аккаунт ещё не появился, стрелка должна запросить список заново")
        opensSettings = false
        menu.performActionForItem(at: menu.numberOfItems - 1)
        controller.windowDidBecomeKey(didReturn)
        RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        try expect(fetches == 3, "После неудачного перехода автоматическая загрузка не нужна")
    }

    private static func kindleAddressEntry(_ directory: URL) throws {
        let reader = KindleReader(name: "Kindle", address: "old@kindle.com")
        let controller = KindleSettingsWindow(readers: KindleReaders(devices: [reader], defaultID: reader.id),
                                              senderAddress: "sender@example.com", closesMail: true)
        guard let window = controller.window,
              let form = window.contentView.flatMap({ addressForm(in: $0) }) else {
            throw TestFailure(message: "Окно не найдено")
        }
        let labels = form.subviews.compactMap { $0 as? NSTextField }
        let buttons = form.subviews.compactMap { $0 as? NSButton }
        guard let field = labels.first(where: { $0.accessibilityLabel() == "Адрес Kindle" }),
              let outline = form.subviews.compactMap({ $0 as? NSBox }).first(where: {
                  $0.frame.contains(field.frame)
              }),
              let picker = buttons.first(where: { $0.accessibilityLabel() == "Выбрать адрес Kindle" }) else {
            throw TestFailure(message: "Поле адреса Kindle не найдено")
        }
        controller.show()
        defer { window.orderOut(nil) }
        var saved: KindleReaders?
        controller.onSaveReaders = { saved = $0 }
        let menu = controller.kindleAddressMenu()
        menu.performActionForItem(at: menu.numberOfItems - 1)
        guard let editor = field.currentEditor() as? NSTextView else {
            throw TestFailure(message: "Добавить должно ставить курсор в адрес Kindle")
        }
        let hint = "Для сохранения нажми Enter."
        try expect(editor.string.isEmpty && editor.selectedRange().length == 0 &&
                   picker.isHidden && buttons.contains { $0.title == "Сохранить" && !$0.isHidden } &&
                   !labels.contains { $0.stringValue == hint },
                   "При добавлении пустого адреса подсказка о сохранении должна быть скрыта")
        let didChange = Notification(name: NSControl.textDidChangeNotification, object: field)
        editor.string = "reader@kindle.com.example"
        controller.controlTextDidChange(didChange)
        try expect(!labels.contains { $0.stringValue == hint }, "Для неверного адреса подсказка должна быть скрыта")
        try clickEmptySettingsSpace(in: window)
        try expect(field.currentEditor() == nil && outline.borderColor == .systemRed && saved == nil &&
                   labels.contains { $0.stringValue == "Введи адрес вида name@kindle.com." },
                   "Клик вне поля с ошибочным адресом должен подсветить ошибку")

        window.makeFirstResponder(field)
        guard let corrected = field.currentEditor() as? NSTextView else {
            throw TestFailure(message: "Не удалось исправить адрес")
        }
        corrected.string = "\u{FEFF} test.reader_123@KINDLE.COM \u{200B}"
        controller.controlTextDidChange(didChange)
        try expect(!labels.contains { $0.stringValue == hint }, "При вводе достаточно кнопки сохранения")
        guard let save = buttons.first(where: { $0.title == "Сохранить" }) else {
            throw TestFailure(message: "Нет кнопки сохранения")
        }
        try expect(!save.isHidden && !save.isBordered && outline.frame.contains(save.frame) &&
                   save.frame.maxX == outline.frame.maxX - 3 && save.frame.midY == outline.frame.midY &&
                   field.frame.maxX + 6 <= save.frame.minX && picker.isHidden &&
                   form.hitTest(NSPoint(x: form.frame.minX + save.frame.midX, y: form.frame.minY + save.frame.midY)) === save &&
                   save.frame.width >= save.attributedTitle.size().width + 15,
                   "Кнопка видна внутри поля и вмещает галочку и подпись")
        let enter = #selector(NSResponder.insertNewline(_:))
        try expect(controller.control(field, textView: corrected, doCommandBy: enter) &&
                   saved != nil && field.currentEditor() == nil,
                   "Enter должен сохранить корректный адрес")
        try clickEmptySettingsSpace(in: window)
        try expect(saved?.defaultReader?.address == "test.reader_123@KINDLE.COM" &&
                   saved?.devices.contains(reader) == true && field.currentEditor() == nil &&
                   outline.borderColor != .systemRed && !labels.contains { $0.stringValue == hint },
                   "Клик по свободному месту должен сохранить корректный адрес и убрать подсказку")

        window.makeFirstResponder(field)
        field.currentEditor()?.string = "button@kindle.com"
        controller.controlTextDidChange(didChange)
        try expect(!save.isHidden && !form.subviews.contains { !$0.isHidden && ($0 as? NSTextField)?.stringValue == "✓ Сохранено" },
                   "Новый ввод сразу скрывает предыдущее подтверждение")
        save.performClick(nil)
        guard let status = form.subviews.compactMap({ $0 as? NSTextField }).first(where: {
            $0.stringValue == "✓ Сохранено" && !$0.isHidden
        }) else { throw TestFailure(message: "Нет подтверждения внутри поля") }
        try expect(saved?.defaultReader?.address == "button@kindle.com" && save.isHidden &&
                   picker.imagePosition == .noImage && save.frame.contains(status.frame) &&
                   status.intrinsicContentSize.width <= status.frame.width && field.frame.maxX < status.frame.minX,
                   "Подтверждение занимает место кнопки и не перекрывает адрес")
        let deadline = Date().addingTimeInterval(2.6)
        while !status.isHidden && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        try expect(status.isHidden && !picker.isHidden && picker.imagePosition == .imageOnly &&
                   field.frame.maxX <= picker.frame.minX, "После подтверждения возвращается стрелка")
        menu.performActionForItem(at: menu.numberOfItems - 1)
        guard let draft = field.currentEditor() as? NSTextView else { throw TestFailure(message: "Нет редактора") }
        try expect(controller.control(field, textView: draft, doCommandBy: #selector(NSResponder.cancelOperation(_:))) &&
                   save.isHidden && !picker.isHidden && field.stringValue == "button@kindle.com",
                   "Esc возвращает сохранённый адрес и стрелку")
        try expect(KindleReader.accepts("reader+test@free.kindle.com") &&
                   !KindleReader.accepts("@kindle.com") && !KindleReader.accepts("a..b@kindle.com") &&
                   !KindleReader.accepts("reader@kindle") && !KindleReader.accepts("reader@fakekindle.com"),
                   "Маска должна проверять всю строку и оба поддерживаемых домена")
    }

    private static func donationFooterLayout(_ directory: URL) throws {
        let controller = KindleSettingsWindow(readers: KindleReaders(devices: []), senderAddress: "", closesMail: true)
        guard let content = controller.window?.contentView,
              let footer = content.subviews.first(where: { view in
                  view.subviews.compactMap { $0 as? NSTextField }.contains { $0.stringValue == "Поддержите автора приложения" }
              }),
              let divider = footer.subviews.compactMap({ $0 as? NSBox }).first(where: { $0.boxType == .separator }),
              let qrSpace = footer.subviews.first(where: { view in
                  view.subviews.compactMap { $0 as? NSTextField }.contains { $0.stringValue == "QR-код" }
              }) else {
            throw TestFailure(message: "Блок поддержки, разделитель или место под QR-код отсутствует")
        }
        let labels = footer.subviews.compactMap { $0 as? NSTextField }
        guard let title = labels.first(where: { $0.stringValue == "Поддержите автора приложения" }),
              let message = labels.first(where: {
                  $0.stringValue.replacingOccurrences(of: "\n", with: " ") == "Если отправлять книги стало проще, буду рада твоей поддержке."
              }) else {
            throw TestFailure(message: "Подписи блока поддержки не найдены")
        }
        try expect(labels.count == 2 && !footer.subviews.contains { $0 is NSImageView } &&
                   title.font == .systemFont(ofSize: 16, weight: .semibold),
                   "В блоке поддержки нужны только заголовок и пояснение без сердечка")
        try expect(qrSpace.frame.width == 96 && qrSpace.frame.midY == footer.bounds.midY && message.frame.maxY < title.frame.minY,
                   "QR центрирован в блоке, пояснение ниже заголовка")
        try expect(title.intrinsicContentSize.width <= title.frame.width &&
                   title.intrinsicContentSize.height <= title.frame.height && title.frame.maxX < qrSpace.frame.minX,
                   "Заголовок поддержки должен целиком помещаться в одну строку слева от QR-кода")
        let line = footer.convert(divider.frame, to: content)
        let palette = content.subviews.first { $0.identifier?.rawValue == "AppearanceRows" }
        try expect(palette.map { $0.frame.minY + 4 - line.maxY == 28 } == true,
                   "От переключателя языка до линии над блоком поддержки должно быть 28 пунктов")
        try expect(!(footer is NSBox) &&
                   line.height == 1 && line.minX > 0 && line.minX == content.bounds.maxX - line.maxX &&
                   line.minY > footer.convert(qrSpace.frame, to: content).maxY &&
                   qrSpace.frame.width == qrSpace.frame.height,
                   "Блок без рамки должен быть под тонким разделителем с симметричными отступами")
        for width: CGFloat in [488, 410, 360, 488] {
            controller.window?.setContentSize(NSSize(width: width, height: content.bounds.height))
            content.layoutSubtreeIfNeeded()
            try expect(footer.frame.width == width - 56 && title.frame.minY > message.frame.maxY &&
                       message.frame.minY > 0 && footer.frame.height == 152,
                       "На каждой ширине обе подписи должны помещаться в компактный блок")
            for label in [title, message] {
                let size = label.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: label.frame.width, height: 1000))
                try expect(label.frame.maxX < qrSpace.frame.minX && (size?.height ?? 1000) <= label.frame.height,
                           "Текст поддержки должен переноситься целиком слева от QR-кода")
            }
        }
    }

    private static func themeAccentColors(_ directory: URL) throws {
        defer { KindleTheme.current = .matcha }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else {
            throw TestFailure(message: "Нет цветового пространства sRGB")
        }
        let paletteRGB: [KindleTheme: Int] = [
            .black: 0xFFFFFF, .graphite: 0xE4E6EB, .ube: 0x534078, .fig: 0xF7DBE6,
            .raspberry: 0xFFE2ED, .matcha: 0x425C36, .jade: 0xD7FFF4, .seaglass: 0x245C52, .alpine: 0x305878
        ]
        for theme in interfaceThemes {
            KindleTheme.current = theme
            let controller = KindleSettingsWindow(readers: KindleReaders(devices: []), senderAddress: "", closesMail: true)
            guard let root = controller.window?.contentView,
                  let toggleRow = root.subviews.first(where: { $0.identifier?.rawValue == "CloseMailRow" }),
                  let knob = toggleRow.subviews.compactMap({ $0 as? NSButton }).first?.alternateImage,
                  let picker = root.subviews.flatMap({ $0.subviews }).compactMap({ $0 as? NSSegmentedControl }).first,
                  let link = root.subviews.flatMap({ $0.subviews }).compactMap({ $0 as? DonationButton }).first,
                  let context = CGContext(data: nil, width: 144, height: 24, bitsPerComponent: 8, bytesPerRow: 576,
                                          space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
                  let data = context.data else { throw TestFailure(message: "Нет переключателя языка или Почты") }
            guard let window = controller.window,
                  let guide = root.subviews.compactMap({ $0 as? NSButton }).first(where: {
                      $0.title == localized("Инструкция", "Guide")
                  }) else { throw TestFailure(message: "Нет ссылки на инструкцию") }
            window.animationBehavior = .none
            window.orderFront(nil)
            defer { window.orderOut(nil) }
            guide.performClick(nil)
            guard let sheet = window.attachedSheet, let dialog = sheet.contentView,
                  let scroll = dialog.subviews.compactMap({ $0 as? NSScrollView }).first,
                  let document = scroll.documentView,
                  let hint = document.subviews.compactMap({ $0 as? NSBox }).first(where: { $0.boxType == .custom }),
                  let arrow = dialog.subviews.compactMap({ $0 as? NSImageView }).first else {
                throw TestFailure(message: "Не найдены плашка и стрелка инструкции")
            }
            let links = document.subviews.compactMap { $0 as? NSButton }
            let arrowColor = KindleInterface.guideArrowColor(for: theme).usingColorSpace(.sRGB)
            let headerColor = guide.attributedTitle.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
            try expect(hint.fillColor.usingColorSpace(.sRGB) == theme.background.usingColorSpace(.sRGB) &&
                       arrow.contentTintColor?.usingColorSpace(.sRGB) == arrowColor && links.count == 7 &&
                       links.allSatisfy {
                           let color = $0.attributedTitle.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
                           return color?.usingColorSpace(.sRGB) == headerColor?.usingColorSpace(.sRGB)
                       }, "Плашка, стрелка и ссылки инструкции должны учитывать тему \(theme.rawValue)")
            guard let top = dialog.subviews.compactMap({ $0 as? NSButton }).first(where: {
                $0.accessibilityLabel() == localized("Вернуться к оглавлению", "Back to contents")
            }), let close = dialog.subviews.compactMap({ $0 as? NSButton }).first(where: {
                $0.accessibilityLabel() == localized("Закрыть", "Close")
            }) else { throw TestFailure(message: "Нет кнопок инструкции") }
            scroll.contentView.scroll(to: NSPoint(x: 0, y: document.bounds.height - scroll.contentSize.height))
            let base = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? theme.strong : theme.accent
            let expected = [base.redComponent, base.greenComponent, base.blueComponent].map { Int(($0 * 255).rounded()) }
            guard let glyph = top.subviews.first as? NSImageView else { throw TestFailure(message: "Нет значка возврата") }
            try expect(glyph.image === arrow.image && glyph.contentTintColor?.usingColorSpace(.sRGB) == arrowColor &&
                       glyph.frame.size == arrow.frame.size, "Одинаковый размер, символ и цвет шевронов в активном оформлении")
            do {
                context.clear(CGRect(x: 0, y: 0, width: 144, height: 24))
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
                context.saveGState()
                context.translateBy(x: -20, y: -20)
                context.scaleBy(x: 2, y: 2)
                close.draw(close.bounds)
                context.restoreGState()
                NSGraphicsContext.restoreGraphicsState()
                let bytes = data.assumingMemoryBound(to: UInt8.self)
                func matches(_ x: Int, _ y: Int, _ rgb: [Int]) -> Bool {
                    let offset = y * context.bytesPerRow + x * 4
                    return (0..<3).allSatisfy { abs(Int(bytes[offset + $0]) - rgb[$0]) <= 2 }
                }
                let white = (4..<20).contains { y in (3..<21).contains { x in matches(x, y, [255, 255, 255]) } }
                try expect(white && matches(12, 2, expected),
                           "Белый крестик на цветном фоне в теме \(theme.rawValue)")
            }
            window.endSheet(sheet)
            let swatch = KindleSettingsWindow.themeSwatch(theme, selected: true)
            guard let hex = paletteRGB[theme] else { throw TestFailure(message: "Нет цвета темы") }
            let expectedMark = [hex >> 16, (hex >> 8) & 255, hex & 255]
            func containsMark(_ data: UnsafeMutablePointer<UInt8>, stride: Int) -> Bool {
                for y in 7..<20 {
                    for x in 6..<21 {
                        let offset = y * stride + x * 4
                        if (0..<3).allSatisfy({ abs(Int(data[offset + $0]) - expectedMark[$0]) <= 2 }) { return true }
                    }
                }
                return false
            }
            let pixels = data.assumingMemoryBound(to: UInt8.self)
            func rgb(_ x: Int) -> [Int] { (0..<3).map { Int(pixels[12 * context.bytesPerRow + x * 4 + $0]) } }
            for segment in 0...1 {
                picker.selectedSegment = segment
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
                context.clear(CGRect(x: 0, y: 0, width: 144, height: 24))
                swatch.draw(in: NSRect(x: 0, y: 0, width: 28, height: 28))
                let background = rgb(7)
                let swatchOutline = rgb(1)
                let swatchFits = containsMark(pixels, stride: context.bytesPerRow) && rgb(4) == background && rgb(23) == background && rgb(26) == swatchOutline &&
                    pixels[12 * context.bytesPerRow + 3] == 0 &&
                    pixels[12 * context.bytesPerRow + 2 * 4 + 3] == 0 &&
                    pixels[12 * context.bytesPerRow + 3 * 4 + 3] == 0 &&
                    pixels[12 * context.bytesPerRow + 24 * 4 + 3] == 0
                let foreground = theme.languageForeground
                let channels = [foreground.redComponent, foreground.greenComponent, foreground.blueComponent]
                    .map { Int(($0 * 255).rounded()) }
                knob.draw(in: NSRect(x: 100, y: 1, width: 38, height: 22))
                picker.draw(picker.bounds)
                NSGraphicsContext.restoreGraphicsState()
                let active = segment == 0 ? 4 : 84
                let white = [255, 255, 255]
                let left = segment == 0 ? background : white
                let right = segment == 1 ? background : white
                try expect(rgb(0) == rgb(44) && rgb(44) == rgb(87) && rgb(44) != left && rgb(44) != right &&
                           rgb(43) == left && rgb(45) == right && rgb(1) == left && rgb(86) == right,
                           "Разделитель и контур должны совпадать по цвету и толщине без тёмного шва")
                // Read the glyphs inside the selected half, away from its white outer corners.
                let start = segment * 44
                var textPixels = 0
                for y in 5..<19 {
                    for x in (start + 5)..<(start + 39) {
                        let offset = y * context.bytesPerRow + x * 4
                        if (0..<3).allSatisfy({ abs(Int(pixels[offset + $0]) - channels[$0]) <= 35 }) {
                            textPixels += 1
                        }
                    }
                }
                let fill = NSColor(srgbRed: CGFloat(background[0]) / 255, green: CGFloat(background[1]) / 255,
                                   blue: CGFloat(background[2]) / 255, alpha: 1)
                let base = luminance(fill)
                func ratio(_ color: NSColor) -> CGFloat {
                    let ink = luminance(color)
                    return (max(base, ink) + 0.05) / (min(base, ink) + 0.05)
                }
                print("  Contrast", theme.rawValue, ratio(foreground), ratio(theme.checkmarkColor), textPixels)
                try expect(textPixels > 3 && ratio(foreground) >= 4.5 && ratio(theme.checkmarkColor) >= 3,
                           "Недостаточный контраст текста или знака в теме \(theme.rawValue)")
                try expect(swatchFits && picker.bounds.size == NSSize(width: 88, height: 24),
                           "Образец 20 pt с зазором и область нажатия языка 88 × 24 pt")
                guard let retina = CGContext(data: nil, width: 176, height: 48, bitsPerComponent: 8,
                                             bytesPerRow: 704, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
                      let retinaData = retina.data else { throw TestFailure(message: "Нет контекста Retina") }
                retina.scaleBy(x: 2, y: 2)
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: retina, flipped: false)
                picker.draw(picker.bounds)
                NSGraphicsContext.restoreGraphicsState()
                let rgba = retinaData.assumingMemoryBound(to: UInt8.self)
                let visibleRows = (0..<48).filter { rgba[$0 * retina.bytesPerRow + 88 * 4 + 3] > 0 }
                let visibleColumns = (0..<176).filter { rgba[24 * retina.bytesPerRow + $0 * 4 + 3] > 0 }
                try expect(visibleRows == Array(1..<47) && visibleColumns == Array(0..<176),
                           "На Retina переключатель должен занимать 176 × 46 пикселей с отступом по пикселю сверху и снизу")
                let top = context.bytesPerRow + 119 * 4
                let outline = (0..<3).map { Int(pixels[top + $0]) }
                let inside = (0..<3).map { Int(pixels[top + context.bytesPerRow + $0]) }
                try expect(outline == rgb(44) && outline == swatchOutline && inside == background,
                           "Контуры выбранного цвета, тумблера и языка должны совпадать в активном оформлении")
                try expect(rgb(active) == background && rgb(110) == background && rgb(127) == white && rgb(88 - active) == [255, 255, 255] &&
                           (link.attributedTitle.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor)?.usingColorSpace(.sRGB) == theme.accent,
                           "Фон сегмента и тумблера должен совпадать с образцом темы, а ссылка — с акцентом в теме \(theme.rawValue)")
            }
        }
    }

    private static func donationLinkLayout(_ directory: URL) throws {
        defer { AppLanguage.current = .russian }
        for language in AppLanguage.allCases {
            AppLanguage.current = language
            let controller = KindleSettingsWindow(readers: KindleReaders(devices: []), senderAddress: "", closesMail: false,
                                                  donationImage: NSImage(size: NSSize(width: 150, height: 150)))
            guard let window = controller.window, let root = window.contentView,
                  let link = root.subviews.flatMap({ $0.subviews }).compactMap({ $0 as? DonationButton })
                    .first(where: { $0.accessibilityLabel() == "Boosty" }),
                  let footer = link.superview,
                  let qr = footer.subviews.compactMap({ $0 as? DonationButton }).first(where: { $0 !== link }),
                  let message = footer.subviews.compactMap({ $0 as? NSTextField }).first(where: {
                      $0.stringValue.contains("проще") || $0.stringValue.contains("easier")
                  }) else { throw TestFailure(message: "Не найден текст поддержки") }
            guard let header = root.subviews.first(where: { $0.identifier?.rawValue == "HeaderBackground" }),
                  let heading = root.subviews.compactMap({ $0 as? NSTextField }).first,
                  let guide = root.subviews.compactMap({ $0 as? NSButton }).first(where: { $0.title == localized("Инструкция", "Guide") }) else {
                throw TestFailure(message: "Отсутствует шапка")
            }
            let inset: CGFloat = language == .english ? 2 : 0
            try expect(header.frame.height == 121 - inset && header.frame.maxY - heading.frame.maxY == 35 &&
                       heading.frame.minY - guide.frame.maxY == (language == .english ? 0.5 : 0),
                       "Интервал заголовок-ссылка должен сохраняться при увеличении полей шапки")
            let expected = language == .russian
                ? "Если отправлять книги стало проще, буду рада твоей поддержке. Сказать спасибо на Boosty ↗"
                : "If sending books is easier now, I’d love your support Say thanks on Boosty ↗"
            for width: CGFloat in [488, 410, 360, 488] {
                window.setContentSize(NSSize(width: width, height: root.frame.height))
                root.layoutSubtreeIfNeeded()
                try expect(qr.frame.width == 96 && qr.frame.minY == 28 && footer.bounds.maxY - qr.frame.maxY == 28,
                           "QR сохраняет размер и центрирование при смене языка и ширины окна")
                let phrase = (message.stringValue + " " + link.attributedTitle.string)
                    .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
                try expect(phrase == expected && link.attributedTitle.string.hasSuffix("Boosty ↗") &&
                           link.attributedTitle.size().width <= link.frame.width && link.frame.maxX < qr.frame.minX &&
                           link.frame.minX == message.frame.minX && message.frame.minY - link.frame.maxY == 12 &&
                           footer.bounds.contains(message.frame) && footer.bounds.contains(link.frame),
                           "Ссылка со стрелкой должна идти отдельной строкой")
                let title = footer.subviews.compactMap { $0 as? NSTextField }.first { $0 !== message }
                try expect(title?.font == .systemFont(ofSize: 16, weight: .semibold) &&
                           (title?.frame.minY ?? 0) - message.frame.maxY == 12 &&
                           qr.frame.maxX == footer.bounds.maxX &&
                           footer.convert(qr.frame, to: root).maxX == addressForm(in: root)?.frame.maxX,
                           "Заголовок поддержки 16 пт semibold, правый край матрицы совпадает с краем полей")
                try expect(qr.frame.width == qr.frame.height && footer.bounds.contains(qr.frame) &&
                           (title?.frame.maxX ?? .infinity) < qr.frame.minX &&
                           qr.frame.minX - link.frame.maxX >= qr.frame.width * 4 / 33,
                           "Матрица QR должна быть выровнена по тексту и сохранять белое поле")
                for x in [link.frame.minX + 5, link.frame.maxX - 5] {
                    let point = footer.convert(NSPoint(x: x, y: link.frame.midY), to: root)
                    try expect(footer.hitTest(point) === link, "Слово и стрелка должны реагировать как одна ссылка")
                }
            }
        }
    }

    private static func donationQRRendering(_ directory: URL) throws {
        let url = URL(fileURLWithPath: "Assets/DonationQR.png")
        let expected = "https://boosty.to/its_too_much/donate?qr=true"
        func check(_ image: CGImage, _ name: String) throws {
            let request = VNDetectBarcodesRequest()
            request.symbologies = [.qr]
            try VNImageRequestHandler(cgImage: image).perform([request])
            try expect(request.results?.compactMap(\.payloadStringValue) == [expected],
                       "QR должен читаться и вести на страницу поддержки: \(name)")
            print("  QR", name, image.width, image.height)
        }
        guard let image = NSImage(contentsOf: url),
              let original = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw TestFailure(message: "Нет исходного QR-кода")
        }
        try check(original, "PNG")
        let controller = KindleSettingsWindow(readers: KindleReaders(devices: []), senderAddress: "",
                                              closesMail: false, donationImage: image)
        guard let window = controller.window, let root = window.contentView,
              let qr = root.subviews.flatMap(\.subviews).compactMap({ $0 as? DonationButton })
                .first(where: { $0.image === image }) else {
            throw TestFailure(message: "Нет кнопки с QR-кодом")
        }
        window.animationBehavior = .none
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        for mode in [NSAppearance.Name.aqua, .darkAqua] {
            window.appearance = NSAppearance(named: mode)
            window.displayIfNeeded()
            root.layoutSubtreeIfNeeded()
            let rect = qr.convert(qr.bounds, to: root).insetBy(dx: -8, dy: -8)
            guard let bitmap = root.bitmapImageRepForCachingDisplay(in: rect) else {
                throw TestFailure(message: "Не удалось получить изображение QR в окне")
            }
            window.effectiveAppearance.performAsCurrentDrawingAppearance {
                root.cacheDisplay(in: rect, to: bitmap)
            }
            guard let rendered = bitmap.cgImage else { throw TestFailure(message: "Нет изображения QR") }
            try check(rendered, "\(mode) \(qr.bounds.width) pt")
        }
    }

    private static func donationLinks(_ directory: URL) throws {
        let image = NSImage(size: NSSize(width: 150, height: 150))
        let controller = KindleSettingsWindow(readers: KindleReaders(devices: []), senderAddress: "", closesMail: true,
                                              donationImage: image)
        guard let content = controller.window?.contentView,
              let guide = content.subviews.compactMap({ $0 as? NSButton }).first(where: { $0.title == "Инструкция" }),
              let qr = content.subviews.flatMap({ $0.subviews }).compactMap({ $0 as? NSButton }).first(where: {
                  $0.accessibilityLabel() == "QR-код для поддержки автора"
              }),
              let link = qr.nextKeyView as? NSButton, link.accessibilityLabel() == "Boosty", link.nextKeyView === guide else {
            throw TestFailure(message: "Оба элемента для перехода на Boosty должны быть доступны в порядке Tab")
        }
        try expect(link.frame.maxX < qr.frame.minX && qr.image === image && link.accessibilityRole() == .link,
                   "Ссылка должна находиться под текстом слева от QR-кода")
        try expect(link.attributedTitle.string == "Сказать спасибо на Boosty ↗" && link.image == nil,
                   "Стрелка должна входить в ту же ссылку без точки")
        final class CursorProbe: DonationButton {
            var regions: [(NSRect, NSCursor)] = []
            override func addCursorRect(_ rect: NSRect, cursor: NSCursor) {
                regions.append((rect, cursor))
            }
        }
        for button in [qr, link] {
            try expect(button is DonationButton, "QR-код и ссылка должны показывать курсор-руку")
            let probe = CursorProbe(frame: button.frame)
            probe.resetCursorRects()
            try expect(probe.regions.count == 1 && probe.regions.first?.0 == button.bounds &&
                       probe.regions.first?.1 == NSCursor.pointingHand,
                       "Курсор-рука должен действовать на всей кнопке и только в её границах")
        }
        for button in [guide, link] {
            let attributes = button.attributedTitle.attributes(at: 0, effectiveRange: nil)
            try expect(attributes[.font] as? NSFont == .systemFont(ofSize: 14) &&
                       attributes[.underlineStyle] as? Int == NSUnderlineStyle.single.rawValue &&
                       (button !== link || button.attributedTitle.attribute(.underlineStyle, at: button.attributedTitle.length - 1, effectiveRange: nil) == nil) &&
                       (attributes[.foregroundColor] as? NSColor)?.usingColorSpace(.sRGB) == link.contentTintColor?.usingColorSpace(.sRGB),
                       "Обе ссылки подчёркнуты до стрелки, обе ссылки сохраняют цвет и размер")
        }
        var openedURLs: [URL] = []
        controller.openExternalURL = { url in
            openedURLs.append(url)
            return true
        }
        qr.performClick(nil)
        link.performClick(nil)
        let expected = "https://boosty.to/its_too_much/donate?qr=true"
        try expect(openedURLs.map(\.absoluteString) == [expected, expected], "QR и ссылка должны открывать страницу из QR-кода")
    }

    private static func sendHistory(_ directory: URL) throws {
        let first = directory.appendingPathComponent("first.epub")
        let second = directory.appendingPathComponent("second.epub")
        let reader = "reader@kindle.com"
        var history = KindleSendHistory()
        history.add([first], to: reader, status: .handedOff, subject: "first")
        history.add([second], to: reader, status: .handedOff, subject: "second")
        history.add([first, second], to: reader, status: .notSent)
        try expect(!history.record([.sent], for: ["first", "second"]), "Неполный ответ не должен менять историю")
        try expect(history.record([.sent, .outbox], for: ["first", "second"]), "Статусы писем должны сохраниться")
        history.add([second], to: reader, status: .handedOff, subject: "waiting")
        try expect(history.record([.pending, .pending], for: ["first", "second"]),
                   "Отсутствие результата не должно стирать подтверждённые статусы")
        try expect(history.finishChecking(["waiting", "second"]), "Письмо без подтверждения должно получить понятный статус")
        let data = try JSONEncoder().encode(history)
        let restored = try JSONDecoder().decode(KindleSendHistory.self, from: data)
        try expect(restored.entries.map(\.status) == [.unconfirmed, .notSent, .unconfirmed, .sent] &&
                   restored.entries[1].filenames == ["first.epub", "second.epub"] &&
                   restored.entries.last?.recipient == reader,
                   "История должна хранить имена файлов и состояние каждого письма")
        for _ in 0..<101 { history.add([first], to: reader, status: .notSent) }
        try expect(history.entries.count == 100, "История должна хранить 100 свежих записей")
    }

    private static func systemAppearance(_ directory: URL) throws {
        var darkSpark: NSColor?
        defer { KindleTheme.current = .matcha }
        for theme in interfaceThemes {
            KindleTheme.current = theme
            let settings = KindleSettingsWindow(readers: KindleReaders(devices: []), senderAddress: "", closesMail: false)
            guard let window = settings.window, let root = window.contentView,
                  let header = root.subviews.first(where: { $0.identifier?.rawValue == "HeaderBackground" }),
                  let field = addressForm(in: root)?.subviews.compactMap({ $0 as? NSTextField }).first(where: { $0.isEditable }),
                  let picker = root.subviews.flatMap(\.subviews).compactMap({ $0 as? NSSegmentedControl }).first else {
                throw TestFailure(message: "Нет окна или полей настроек")
            }
            let icons = root.subviews.flatMap(\.subviews).compactMap { $0 as? NSButton }.filter {
                $0.action == NSSelectorFromString("showHelp:")
            }
            try expect(icons.count == 4 && icons.allSatisfy { $0.contentTintColor == .systemGray },
                       "Все четыре значка подсказок должны быть системными серыми")
            for mode in [NSAppearance.Name.aqua, .darkAqua, .aqua] {
                window.appearance = NSAppearance(named: mode)
                window.displayIfNeeded()
                var valid = false
                window.effectiveAppearance.performAsCurrentDrawingAppearance {
                    guard let body = window.backgroundColor.usingColorSpace(.sRGB),
                          let text = field.textColor?.usingColorSpace(.sRGB),
                          let bitmap = header.bitmapImageRepForCachingDisplay(in: header.bounds) else { return }
                    header.cacheDisplay(in: header.bounds, to: bitmap)
                    guard let top = bitmap.colorAt(x: 4, y: 4)?.usingColorSpace(.sRGB) else { return }
                    if mode == .darkAqua {
                        // Sample the centre of the largest spark in design 04.
                        let spark = (0..<bitmap.pixelsWide).compactMap {
                            bitmap.colorAt(x: $0, y: bitmap.pixelsHigh * 46 / 121)?.usingColorSpace(.sRGB)
                        }.max { $0.redComponent < $1.redComponent }
                        guard let spark else { return }
                        if darkSpark == nil { darkSpark = spark }
                        let channels = [spark.redComponent, spark.greenComponent, spark.blueComponent]
                        valid = spark == darkSpark && (channels.max()! - channels.min()!) < 0.02 &&
                            (0.17...0.25).contains((spark.redComponent - top.redComponent) / 0.5525) &&
                            body.redComponent < 0.2 && text.redComponent > 0.8 &&
                            top.redComponent > body.redComponent && top.redComponent < 0.25 &&
                            abs(top.redComponent - top.greenComponent) < 0.01
                    } else {
                        valid = body.redComponent > 0.98 && text.redComponent < 0.5 && top.redComponent > 0.85
                    }
                }
                try expect(valid, "Окно должно менять оформление без перезапуска, \(theme.rawValue) \(mode)")
            }
            if theme == .matcha {
                for selected in 0...1 {
                    picker.selectedSegment = selected
                    try expect((picker as? LanguagePicker)?.titleFont(forSegment: selected) == .systemFont(ofSize: 12, weight: .medium) &&
                               (picker as? LanguagePicker)?.titleFont(forSegment: 1 - selected) == .systemFont(ofSize: 12, weight: .regular),
                               "Только выбранный язык должен иметь среднее начертание")
                    guard let bitmap = picker.bitmapImageRepForCachingDisplay(in: picker.bounds) else {
                        throw TestFailure(message: "Не удалось отрисовать языки")
                    }
                    picker.cacheDisplay(in: picker.bounds, to: bitmap)
                    let scale = bitmap.pixelsWide / 88
                    let divider = Int((43.5 * Double(scale)).rounded())
                    for (index, range) in [(0, scale..<divider), (1, (divider + scale)..<(87 * scale))] {
                        let letters = range.filter { x in
                            (5 * scale..<19 * scale).contains { y in
                                (bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)?.redComponent ?? 1) < 0.45
                            }
                        }
                        guard let first = letters.first, let last = letters.last else {
                            throw TestFailure(message: "Не видна надпись языка")
                        }
                        let left = first - range.lowerBound
                        let right = range.upperBound - last - 1
                        print("  \(picker.label(forSegment: index) ?? "") selected=\(index == selected) @\(scale)x: \(left)/\(right) px")
                        try expect(picker.bounds.size == NSSize(width: 88, height: 24) && min(left, right) >= 8 * scale,
                                   "Буквы RU и ENG должны помещаться с запасом в сегментах по 44 пункта")
                        try expect(abs(left - right) <= 1, "Отступы видимых букв должны отличаться максимум на пиксель")
                    }
                }
            }
        }
    }


    private static func systemHelpBackground(_ directory: URL) throws {
        defer { KindleTheme.current = .matcha }
        let settings = KindleSettingsWindow(readers: KindleReaders(devices: []), senderAddress: "", closesMail: false)
        guard let window = settings.window,
              let help = settings.helpContent("Подсказка", width: 294)?.view,
              let text = help.subviews.first as? NSTextView else { throw TestFailure(message: "Нет подсказки") }
        try expect(!text.drawsBackground && text.string == "Подсказка" && help.bounds.contains(text.frame),
                   "Текст подсказки должен помещаться на общем фоне")
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 488, height: 498))
        window.contentView = host
        guard let overlay = GmailPermissionOverlay(error: GmailError.missingSendPermission, bounds: host.bounds),
              let card = overlay.subviews.first,
              let example = card.subviews.first(where: { $0.identifier?.rawValue == "GmailPermissionExample" }),
              let caption = example.subviews.first as? NSTextField else { throw TestFailure(message: "Нет примера разрешения Gmail") }
        host.addSubview(overlay)
        host.addSubview(help)
        window.setFrameOrigin(NSPoint(x: -9000, y: -8000))
        defer { window.orderOut(nil) }
        window.orderFrontRegardless()
        for theme in interfaceThemes {
            KindleTheme.current = theme
            for mode in [NSAppearance.Name.aqua, .darkAqua, .aqua] {
                window.appearance = NSAppearance(named: mode)
                window.displayIfNeeded()
                var readable = false
                window.effectiveAppearance.performAsCurrentDrawingAppearance {
                    @MainActor func contrast(_ view: NSView, y: CGFloat, ink: NSColor?) -> CGFloat {
                        guard let ink, let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return 0 }
                        view.cacheDisplay(in: view.bounds, to: bitmap)
                        guard let sample = bitmap.colorAt(x: 7, y: Int(y * CGFloat(bitmap.pixelsHigh) / view.bounds.height)),
                              sample.alphaComponent > 0.99 else { return 0 }
                        let a = luminance(sample), b = luminance(ink)
                        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
                    }
                    guard let fill = card.layer?.backgroundColor.flatMap({ NSColor(cgColor: $0) }),
                          let button = overlay.retry.fillColor.usingColorSpace(.sRGB) else { return }
                    let dark = mode == .darkAqua
                    readable = contrast(example, y: 63, ink: caption.textColor) >= 4.5 &&
                        contrast(help, y: 8, ink: text.textColor) >= 4.5 &&
                        (dark ? luminance(fill) < 0.1 : luminance(fill) > 0.9) &&
                        (!dark || abs(button.redComponent - button.greenComponent) < 0.01)
                }
                try expect(readable, "Контраст подсказок и фон Gmail при смене темы \(theme.rawValue) \(mode)")
            }
        }
    }

    private static func groupedHistory(_ directory: URL) throws {
        defer { AppLanguage.current = .russian; KindleTheme.current = .matcha }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 3 * 3600)!
        let midnight = calendar.date(from: DateComponents(year: 2026, month: 12, day: 14))!
        let longName = String(repeating: "Длинное имя ", count: 15) + ".epub"
        let longAddress = String(repeating: "reader", count: 9) + "@kindle.com"
        func entry(_ offset: Double) -> KindleSendHistory.Entry {
            .init(date: midnight.addingTimeInterval(offset), filenames: [longName, "second.pdf"],
                  recipient: longAddress, subject: nil, status: .unconfirmed)
        }
        let input = [entry(-1), entry(0), entry(60)]
        let rows = KindleSendHistory.rows(for: input, calendar: calendar)
        guard rows.count == 8, case let .day(today) = rows[0], case let .delivery(newest, _) = rows[1],
              case let .delivery(second, _) = rows[3], case let .day(yesterday) = rows[5] else {
            throw TestFailure(message: "Одна дата над каждой группой отправок")
        }
        try expect(today == midnight && newest.date == input[2].date && second.date == midnight &&
                   yesterday == calendar.startOfDay(for: input[0].date), "Нужны местные сутки с новыми записями вверху")
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        try expect(KindleSendHistory.rows(for: input, calendar: calendar).count == 7,
                   "После смены часового пояса границы групп должны измениться")
    }

    private static func historyFileLimit(_ directory: URL) throws {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let reader = "reader@kindle.com"
        func urls(_ names: [String]) -> [URL] { names.map { directory.appendingPathComponent($0) } }
        let newest = ["a.epub", "a.epub", "b.pdf", "c.pdf", "d.epub"]
        for count in [98, 100] {
            var history = KindleSendHistory()
            let old = (0..<count).map { "old\($0).epub" }
            history.add(urls(Array(old[90...])), to: reader, status: .handedOff, subject: "old", date: date)
            for start in [75, 50, 25, 0] {
                history.add(urls(Array(old[start..<min(start + 25, 90)])), to: reader, status: .sent,
                            date: date.addingTimeInterval(Double(100 - start)))
            }
            history.add(urls(newest), to: reader, status: .notSent, date: date.addingTimeInterval(200))
            let restored = try JSONDecoder().decode(KindleSendHistory.self, from: JSONEncoder().encode(history))
            guard let last = restored.entries.last else { throw TestFailure(message: "Пустая история") }
            try expect(restored.entries.flatMap(\.filenames) == newest + Array(old.prefix(95)) &&
                       restored.entries.first?.status == .notSent && last.filenames == Array(old[90..<95]) &&
                       last.date == date && last.recipient == reader && last.subject == "old" && last.status == .unconfirmed,
                       "\(count) + 5 должны оставить 5 новых файлов и 95 прежних с данными письма")
            try expect(history.record([.sent], for: ["old"]) && history.entries.last?.status == .sent,
                       "Статус частичного письма должен обновляться")
        }

        let legacy: [KindleSendHistory.Entry] = [
            .init(date: date, filenames: ["hidden"], recipient: reader, subject: nil, status: .sent),
            .init(date: date.addingTimeInterval(86400), filenames: ["100", "101"], recipient: reader, subject: nil, status: .sent),
            .init(date: date.addingTimeInterval(172800), filenames: Array(repeating: "same", count: 99),
                  recipient: reader, subject: nil, status: .notSent),
            .init(date: date.addingTimeInterval(259200), filenames: [], recipient: reader, subject: nil, status: .sent)
        ]
        let data = try JSONEncoder().encode(["entries": legacy])
        var archive = try JSONDecoder().decode(KindleSendHistory.self, from: data)
        let rows = KindleSendHistory.rows(for: archive.entries)
        let names = rows.compactMap { row -> String? in
            if case let .delivery(_, name) = row { return name }
            return nil
        }
        try expect(rows.count == 102 && names == Array(repeating: "same", count: 99) + ["100"] &&
                   archive.entries.flatMap(\.filenames).count == 102, "Просмотр не меняет архив и не оставляет пустых дат")
        archive.add(urls(newest), to: reader, status: .sent)
        try expect(archive.entries.flatMap(\.filenames) == newest + Array(repeating: "same", count: 95),
                   "При новой отправке старый архив должен сократиться до 100 последних файлов")
    }

    private static func historyFileOrder(_ directory: URL) throws {
        let files = ["a.epub", "b.pdf", "a.epub"] + (4...25).map { "book\($0).epub" }
        var history = KindleSendHistory()
        history.add(files.map { directory.appendingPathComponent($0) }, to: "reader@kindle.com",
                    status: .handedOff, subject: "batch")
        let data = try JSONEncoder().encode(history)
        var restored = try JSONDecoder().decode(KindleSendHistory.self, from: data)
        try expect(restored.record([.sent], for: ["batch"]), "Нужно обновить статус письма")
        let rows = KindleSendHistory.rows(for: restored.entries)
        let names = rows.compactMap { row -> String? in
            guard case let .delivery(entry, name) = row, entry.status == .sent,
                  entry.date == history.entries[0].date, entry.recipient == "reader@kindle.com" else { return nil }
            return name
        }
        try expect(names == files && rows.count == 26 && restored.entries.count == 1 &&
                   restored.entries[0].filenames == files, "Файлы сохраняют порядок и повторы, в архиве остаётся одно письмо")
    }

    private static func settingsOnly(_ directory: URL) throws {
        let original = AppLanguage.current
        defer { AppLanguage.current = original }
        for language in AppLanguage.allCases {
            AppLanguage.current = language
            let settings = KindleSettingsWindow(readers: KindleReaders(devices: []),
                                                senderAddress: "sender@example.com", closesMail: true)
            guard let window = settings.window, let root = window.contentView,
                  let header = root.subviews.first(where: { $0.identifier?.rawValue == "HeaderBackground" }),
                  let form = addressForm(in: root),
                  let address = form.subviews.compactMap({ $0 as? NSTextField }).first(where: { $0.isEditable }),
                  let guide = root.subviews.compactMap({ $0 as? NSButton }).first(where: { $0.title == localized("Инструкция", "Guide") }) else {
                throw TestFailure(message: "Нужны шапка, инструкция и адреса")
            }
            root.layoutSubtreeIfNeeded()
            func tree(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(tree) }
            let views = tree(root)
            let titles = ["Настройки", "История отправок", "Settings", "Send history", "Тема", "Theme"]
            try expect(!views.contains { $0 is NSTableView || $0 is NSStackView ||
                       $0.identifier?.rawValue == "ActiveTabUnderline" || $0.identifier?.rawValue == "ThemePicker" ||
                       ($0 as? NSButton)?.action == NSSelectorFromString("changeTheme:") ||
                       titles.contains(($0 as? NSButton)?.title ?? "") ||
                       titles.contains(($0 as? NSTextField)?.stringValue ?? "") },
                       "Не должно быть вкладок, заголовка настроек и скрытой таблицы истории")
            try expect(guide.nextKeyView?.identifier?.rawValue == "PrivacyPolicyLink" && guide.nextKeyView?.nextKeyView === address && !form.isHidden && !address.isHiddenOrHasHiddenAncestor &&
                       header.frame.maxY == root.bounds.maxY && header.frame.minY - form.frame.maxY == 24 &&
                       root.bounds.contains(form.frame) && form.frame.minX == 28,
                       "Форма должна идти сразу под шапкой, Tab из инструкции ведёт через политику к адресу")
            try expect(views.contains { $0.identifier?.rawValue == "LanguageTabs" } &&
                       views.contains { $0.identifier?.rawValue == "AppearanceRows" } &&
                       views.contains { ($0 as? NSTextField)?.stringValue == "sender@example.com" },
                       "Язык и отправитель должны остаться в настройках")
        }
    }

    private static func finderSplitCommand(_ directory: URL) throws {
        let books = try (1...22).map { try makeFile(directory, name: "book-\($0).epub", bytes: 10_000_000) }
        let single = FinderSendCommand(urls: Array(books.prefix(1)))
        try expect(single.isEnabled && !single.selection.split && single.title == "Отправить в Kindle",
                   "Для одного письма основной пункт должен остаться обычным")
        for (count, label) in [(2, "2 письма"), (5, "5 писем"), (11, "11 писем"), (21, "21 письмо"), (22, "22 письма")] {
            let selected = Array(books.prefix(count))
            let command = FinderSendCommand(urls: selected)
            try expect(command.isEnabled && command.title == "Отправить в Kindle (\(label))" &&
                       command.selection.split && command.selection.urls == selected && command.selection.readerID == nil,
                       "Основная команда должна разбивать подборку для читалки по умолчанию")
        }
        let oversized = try makeFile(directory, name: "oversized.epub", bytes: 18_000_001)
        let blocked = FinderSendCommand(urls: [books[0], oversized])
        try expect(!blocked.isEnabled && !blocked.selection.split && blocked.title == "Отправить в Kindle (файл больше 18 МБ)",
                   "Один слишком большой файл должен блокировать отправку и показывать причину")
    }

    private static func finderMenuActions(_ directory: URL) throws {
        let file = try makeFile(directory, name: "test.epub")
        let command = FinderSendCommand(urls: [file])
        let target = NSApplication.shared
        let send = #selector(NSApplication.hide(_:))
        let menu = command.makeMenu(target: target, send: send, selectionTag: 17)
        try expect(menu.numberOfItems == 1 && menu.items.first?.title == "Отправить в Kindle" &&
                   menu.items.first?.action == send && menu.items.first?.isEnabled == true &&
                   menu.items.first?.tag == 17,
                   "Меню должно содержать только команду отправки с сохранённым тегом")
        let noSelection = FinderSendCommand(urls: [])
            .makeMenu(target: target, send: send, selectionTag: 1)
        try expect(noSelection.items.isEmpty, "Пустое выделение не должно создавать пункт отправки")
        let unsupported = try makeFile(directory, name: "invalid.zip")
        let saved = AppLanguage.current
        defer { AppLanguage.current = saved }
        var commands = FinderMenuSelections()
        for language in AppLanguage.allCases {
            AppLanguage.current = language
            for kind in [FIMenuKind.toolbarItemMenu, .contextualMenuForItems] {
                for empty: [URL]? in [[], nil] {
                    guard let item = commands.menu(for: kind, urls: [file], target: target, send: send)?.items.first else {
                        throw TestFailure(message: "Нет команды для выбранной книги")
                    }
                    try expect(item.isEnabled && commands.selection(for: item.tag)?.urls == [file],
                               "Команда должна использовать текущее выделение")
                    let cleared = commands.menu(for: kind, urls: empty, target: target, send: send)
                    try expect(cleared == nil && commands.selection(for: item.tag) == nil,
                               "Без выделения скрыть команду и забыть тег предыдущей книги")
                }
                let mixed = commands.menu(for: kind, urls: [file, unsupported], target: target, send: send)
                let title = localized("Отправить в Kindle (неверный формат файлов)", "Send to Kindle (invalid file format)")
                try expect(mixed?.numberOfItems == 1 && mixed?.items.first?.isEnabled == false &&
                           mixed?.items.first?.title == title && mixed?.items.first?.toolTip == nil,
                           "При неверном формате оставить только отключённую команду без подсказки")
            }
        }
    }

    private static func supportedFiles(_ directory: URL) throws {
        let formats = ["epub", "pdf", "doc", "docx", "txt", "rtf", "html", "htm", "jpeg", "jpg", "png", "gif", "bmp"]
        try expect(KindleSelection.supportedFormats == formats.map { $0.uppercased() }, "Список форматов Kindle изменился")
        for ext in formats {
            for (index, suffix) in [ext, ext.uppercased(), ext.prefix(1).uppercased() + ext.dropFirst()].enumerated() {
                let file = try makeFile(directory, name: "test.\(index).\(suffix)")
                let plan = KindleSelection.plan(for: [file])
                try expect(plan.batches == [[file]] && plan.problem == nil && FinderSendCommand(urls: [file]).isEnabled,
                           "Расширение \(suffix) должно приниматься независимо от регистра")
            }
        }
    }

    private static func unsupportedFiles(_ directory: URL) throws {
        let original = AppLanguage.current
        defer { AppLanguage.current = original }
        let good = try makeFile(directory, name: "good.EPub", bytes: 10_000_000)
        let next = try makeFile(directory, name: "next.pdf", bytes: 10_000_000)
        let invalid = try ["book.fb2", "file", "other.MOBI", "book.epub.zip", ".pdf", "trailing."].map {
            try makeFile(directory, name: $0)
        }
        let oversized = try makeFile(directory, name: "large.pdf", bytes: 18_000_001)
        for language in AppLanguage.allCases {
            AppLanguage.current = language
            let title = localized("Отправить в Kindle (неверный формат файлов)", "Send to Kindle (invalid file format)")
            for selection in invalid.map({ [$0] }) + [[good] + invalid, invalid + [good], [good, next, invalid[0]], [oversized, invalid[0]]] {
                let bad = selection.filter { invalid.contains($0) }
                let plan = KindleSelection.plan(for: selection)
                let command = FinderSendCommand(urls: selection)
                let item = command.makeMenu(target: NSApplication.shared, send: #selector(NSApplication.hide(_:)), selectionTag: 1).items[0]
                try expect(!command.isEnabled && !command.selection.split && !item.isEnabled && item.title == title &&
                           plan.batches.isEmpty && plan.unsupportedFiles == bad && !KindleSelection.plan(for: selection).canSend(allowSplit: false) &&
                           item.toolTip == nil,
                           "Неверный формат должен блокировать всё выделение до обращения к Почте, \(selection)")
            }
        }
    }

    private static func sendNotices(_ directory: URL) throws {
        let saved = AppLanguage.current
        defer { AppLanguage.current = saved }
        for language in [AppLanguage.russian, .english] {
            AppLanguage.current = language
            let ru = language == .russian
            let retry = ru ? "Попробуй отправить ещё раз." : "Try sending again."
            let failed = SendNotice(.failed)
            try expect(failed.title == (ru ? "Не удалось отправить книги" : "Couldn’t send books") &&
                       failed.details == retry, "Короткая ошибка отправки")
            let reader = SendNotice(.readerUnavailable)
            try expect(reader.title == (ru ? "Читалка недоступна" : "Kindle unavailable") &&
                       reader.details == (ru ? "Проверь адрес Kindle в настройках приложения." : "Check the Kindle address in the app settings."),
                       "Проверка адреса недоступной читалки")
            let unknown = SendNotice(.unknown)
            try expect(unknown.title == (ru ? "Не удалось подтвердить отправку" : "Couldn’t confirm sending") &&
                       unknown.details.contains(ru ? "Исходящие" : "Outbox") &&
                       unknown.details.contains(ru ? "Отправленные" : "Sent") &&
                       unknown.details.contains(ru ? "могло уйти" : "may have been sent"), "Avoid duplicate sends")
            try expect(MailDeliveryStatus.unconfirmed.mailAdvice == unknown.details &&
                       MailDeliveryStatus.sent.mailAdvice == nil && MailDeliveryStatus.handedOff.mailAdvice == nil &&
                       MailDeliveryStatus.outbox.mailAdvice?.contains(ru ? "Исходящие" : "Outbox") == true &&
                       MailDeliveryStatus.notSent.mailAdvice?.contains("Kindle") == true, "Status-specific recovery")
            try expect(SendNotice(.permission).details.contains(ru ? "Автоматизация" : "Automation"), "Доступ к Почте")
            try expect(SendNotice(.filesChanged).details.contains("Finder") &&
                       SendNotice(.selectionTooLarge).details.contains(ru ? "меньше" : "fewer") &&
                       SendNotice(.fileTooLarge).details.contains(ru ? "18 МБ" : "18 MB"), "File selection recovery")
            for (accepted, total) in [(1, 3), (2, 5), (11, 12)] {
                let title = ru ? "«Почта» приняла \(accepted) из \(total) писем" : "Mail accepted \(accepted) of \(total) emails"
                let details = ru
                    ? "Проверь папки «Исходящие» и «Отправленные», чтобы не отправить книги дважды."
                    : "Check Outbox and Sent in Mail to avoid sending the books twice."
                for reason in [SendNotice.Reason.failed, .unknown, .filesChanged, .permission, .selectionTooLarge, .readerUnavailable] {
                    let partial = SendNotice(reason, accepted: accepted, total: total)
                    try expect(partial.title == title && partial.details == details,
                               "Единый диалог частичной передачи с фактическими счётчиками")
                }
            }
        }
    }

    private static func recheckAfterFinder(_ directory: URL) throws {
        let saved = AppLanguage.current
        defer { AppLanguage.current = saved }
        let book = try makeFile(directory, name: "grow.epub", bytes: 9_000_000)
        let other = try makeFile(directory, name: "other.pdf", bytes: 9_000_000)
        let request = FinderSendCommand(urls: [book, other]).selection
        let handle = try FileHandle(forWritingTo: book)
        defer { try? handle.close() }
        try handle.truncate(atOffset: 9_000_001)
        let changed = KindleSelection.plan(for: request.urls)
        try expect(!changed.canSend(allowSplit: request.split) && changed.canSend(allowSplit: true),
                   "Не разбивать без выбора в Finder")
        try handle.truncate(atOffset: 18_000_001)
        for language in [AppLanguage.russian, .english] {
            AppLanguage.current = language
            let command = FinderSendCommand(urls: request.urls)
            try expect(!command.isEnabled && command.title.contains(language == .russian ? "18 МБ" : "18 MB")
                       && !KindleSelection.plan(for: request.urls).canSend(allowSplit: true), "Лимит в отключённом меню")
        }
        do {
            _ = try FinderRequest.write(.init(urls: Array(repeating: book, count: 3000)), in: directory)
            try expect(false, "Слишком длинный запрос")
        } catch FinderRequest.WriteError.selectionTooLarge {}
    }

    private static func emptySelection(_ directory: URL) throws {
        let plan = KindleSelection.plan(for: [])
        try expect(plan.problem == nil && !plan.canSend(allowSplit: true), "Пустое выделение не отправляется и не требует подсказки")
    }

    private static func invalidSelection(_ directory: URL) throws {
        let book = try makeFile(directory, name: "книга.epub")
        let empty = try makeFile(directory, name: "empty.epub", bytes: 0)
        let missing = directory.appendingPathComponent("missing.epub")
        let link = directory.appendingPathComponent("link.epub")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: book)
        let remote = try URL("https://example.com/book.epub", strategy: .url)
        let large = try makeFile(directory, name: "large.pdf", bytes: 18_000_001)
        let saved = AppLanguage.current
        defer { AppLanguage.current = saved }
        var commands = FinderMenuSelections()
        for language in AppLanguage.allCases {
            AppLanguage.current = language
            let unavailable = localized("Отправить в Kindle", "Send to Kindle")
            let oversized = localized("Отправить в Kindle (файл больше 18 МБ)", "Send to Kindle (file larger than 18 MB)")
            for invalid in [directory, empty, missing, link, remote, large, directory.appendingPathComponent("gone")] {
                for urls in [[invalid], [book, invalid]] {
                    let plan = KindleSelection.plan(for: urls)
                    try expect(!plan.canSend(allowSplit: true) && plan.batches.isEmpty, "Запрещено частично отправлять выделение с \(invalid)")
                    for kind in [FIMenuKind.toolbarItemMenu, .contextualMenuForItems] {
                        let menu = commands.menu(for: kind, urls: urls, target: NSApplication.shared, send: #selector(NSApplication.hide(_:)))
                        let item = menu?.items.first
                        try expect(menu?.numberOfItems == 1 && item?.isEnabled == false && item?.toolTip == nil &&
                                   item?.title == (invalid == large ? oversized : unavailable),
                                   "Причина нужна для превышения лимита, для недоступного файла оставить только команду")
                    }
                }
            }
        }
    }

    private static func acceptsByteLimit(_ directory: URL) throws {
        let first = try makeFile(directory, name: "first.epub", bytes: 10_000_000)
        let second = try makeFile(directory, name: "second.pdf", bytes: 8_000_000)
        let plan = KindleSelection.plan(for: [first, second])
        try expect(plan.problem == nil && plan.batches == [[first, second]], "18 МБ должны помещаться")
    }

    private static func rejectsOversizedFile(_ directory: URL) throws {
        let file = try makeFile(directory, name: "large.pdf", bytes: 18_000_001)
        let plan = KindleSelection.plan(for: [file])
        try expect(plan.problem != nil && plan.batches.isEmpty, "Файл на байт больше лимита должен быть отклонён")
    }

    private static func splitsBySize(_ directory: URL) throws {
        let first = try makeFile(directory, name: "first.epub", bytes: 10_000_000)
        let second = try makeFile(directory, name: "second.pdf", bytes: 8_000_001)
        let third = try makeFile(directory, name: "third.epub")
        let plan = KindleSelection.plan(for: [first, second, third])
        try expect(plan.problem == nil && !plan.canSend(allowSplit: false) && plan.canSend(allowSplit: true), "Отправка одним письмом должна быть недоступна")
        try expect(plan.batches == [[first], [second, third]], "Ожидаются два письма в порядке выделения")
    }

    private static func splitsByCount(_ directory: URL) throws {
        let files = try (1...26).map { try makeFile(directory, name: "Book \($0).epub") }
        let firstBatch = Array(files.prefix(25))
        let allowed = KindleSelection.plan(for: firstBatch)
        try expect(allowed.problem == nil && allowed.batches == [firstBatch], "Ожидается письмо с 25 файлами")
        let split = KindleSelection.plan(for: files)
        try expect(split.problem == nil && !split.canSend(allowSplit: false) && split.canSend(allowSplit: true) && split.batches == [firstBatch, Array(files.suffix(1))], "Ожидаются письма с 25 и 1 файлами")
    }

    private static func checksFreshFileSize(_ directory: URL) throws {
        let file = try makeFile(directory, name: "book.epub")
        let input = [file]
        try expect(KindleSelection.plan(for: input).canSend(allowSplit: false), "Исходный файл должен пройти проверку")
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.truncate(atOffset: 18_000_001)
        try expect(!KindleSelection.plan(for: input).canSend(allowSplit: false), "Повторная проверка должна увидеть новый размер")
    }

    private static func validatesReaderAddresses(_ directory: URL) throws {
        for address in ["reader@kindle.com", "reader+books@FREE.KINDLE.COM"] {
            try expect(KindleReader.accepts(address), "Отклонён адрес \(address)")
        }
        for address in ["", "@kindle.com", "reader@example.com", "reader@kindle.com.example.com",
                        "reader one@kindle.com", "reader@@kindle.com", "reader@kindle.com,other@kindle.com"] {
            try expect(!KindleReader.accepts(address), "Принят некорректный адрес \(address)")
        }
    }

    private static func usesSelectedReader(_ directory: URL) throws {
        let first = KindleReader(name: "Первая", address: "first@kindle.com")
        let second = KindleReader(name: "Вторая", address: "second@kindle.com")
        let readers = KindleReaders(devices: [first, second], defaultID: second.id)
        try expect(readers.defaultReader == second, "Ожидается выбранная вторая читалка")
    }

    private static func fallsBackToFirstReader(_ directory: URL) throws {
        let first = KindleReader(name: "Первая", address: "first@kindle.com")
        let missing = UUID()
        for defaultID in [nil, missing] {
            let readers = KindleReaders(devices: [first], defaultID: defaultID)
            try expect(readers.defaultReader == first, "Ожидается первая доступная читалка")
        }
        try expect(KindleReaders(devices: [], defaultID: missing).defaultReader == nil, "Список пуст")
    }

    private static func storedRecipient(_ directory: URL) throws {
        let file = directory.appendingPathComponent("readers.json")
        let old = "old@kindle.com"
        let legacy = try KindleReaders.load(from: file, legacyAddress: old)
        let again = try KindleReaders.load(from: file, legacyAddress: old)
        try expect(legacy.destination(for: nil)?.address == old && legacy.defaultID == again.defaultID,
                   "Старая читалка доступна только при отсутствии файла списка")
        try Data("invalid".utf8).write(to: file)
        try expectRejected { _ = try KindleReaders.load(from: file, legacyAddress: old) }
        let invalid = KindleReader(name: "Invalid", address: "bad@example.org")
        let valid = KindleReader(name: "OK", address: "ok@kindle.com")
        let saved = KindleReaders(devices: [valid, invalid], defaultID: invalid.id)
        try JSONEncoder().encode(saved).write(to: file)
        let loaded = try KindleReaders.load(from: file, legacyAddress: old)
        try expect(loaded.destination(for: nil) == nil && loaded.destination(for: invalid.id) == nil &&
                   loaded.destination(for: valid.id) == valid, "Не подменять неверный адрес другим")
        var copy = valid
        copy.address = old
        try expect(KindleReaders(devices: [valid, copy], defaultID: valid.id).destination(for: valid.id) == nil &&
                   KindleReaders(devices: [valid], defaultID: UUID()).destination(for: nil) == nil,
                   "Не отправлять на неоднозначный или пропавший адрес")
    }

    private static func queuedRecipient(_ directory: URL) throws {
        let a = KindleReader(name: "A", address: "a@kindle.com")
        let b = KindleReader(name: "B", address: "b@kindle.com")
        var readers = KindleReaders(devices: [a, b], defaultID: a.id)
        var queue = SendQueue()
        let request = FinderRequest.Selection(urls: [directory.appendingPathComponent("test.epub")])
        let now = ContinuousClock.now
        try expect(queue.enqueue(request, readers: readers, now: now) && queue.first?.matches(readers) == true,
                   "Получатель должен быть определён при постановке в очередь")
        try expect(!queue.enqueue(request, readers: readers, now: now), "Не дублировать активную команду")
        var duplicates = SendQueue()
        let bURL = directory.appendingPathComponent("second.epub")
        let repeated = FinderRequest.Selection(urls: request.urls + [bURL] + request.urls)
        try expect(duplicates.enqueue(repeated, readers: readers) && duplicates.first?.selection.urls == request.urls + [bURL],
                   "Один путь в одном запросе передаётся только один раз с сохранением порядка")
        readers.defaultID = b.id
        try expect(queue.first?.matches(readers) == false, "Не перенаправлять книги другой читалке")
        readers.defaultID = a.id
        readers.devices[0].address = "changed@kindle.com"
        try expect(queue.first?.matches(readers) == false, "Даже при прежнем ID адрес нужно сверять")
        readers.devices[0] = a
        queue.complete(accepted: false, now: now)
        try expect(queue.enqueue(request, readers: readers, now: now), "Разрешить повтор неподтверждённой команды")
        queue.complete(accepted: true, now: now)
        try expect(!queue.enqueue(request, readers: readers, now: now) &&
                   queue.enqueue(request, readers: readers, now: now + .seconds(6)), "Сохранить прежнее окно защиты от повтора")
    }

    private static func failedDraft(_ directory: URL) throws {
        let saved = AppLanguage.current
        defer { AppLanguage.current = saved }
        AppLanguage.current = .russian
        let reader = KindleReader(name: "A", address: "a@kindle.com")
        let readers = KindleReaders(devices: [reader], defaultID: reader.id)
        let controller = KindleSettingsWindow(readers: readers, senderAddress: "mail@example.org", closesMail: false)
        controller.onSaveReaders = { _ in throw CocoaError(.fileWriteNoPermission) }
        guard let window = controller.window, let content = window.contentView,
              let form = addressForm(in: content),
              let field = form.subviews.compactMap({$0 as? NSTextField}).first(where: { $0.stringValue == reader.address })
        else { throw TestFailure(message: "Нет поля получателя") }
        controller.show()
        defer { window.orderOut(nil) }
        field.stringValue = "draft@kindle.com"
        controller.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
        try clickEmptySettingsSpace(in: window)
        try expect(controller.hasKindleAddressDraft && !controller.matchesSavedReader(reader), "Черновик не разрешает отправку")
        AppLanguage.current = .english
        let en = KindleSettingsWindow(readers: readers, senderAddress: "mail@example.org", closesMail: false, replacing: controller)
        let labels = window.contentView.flatMap { addressForm(in: $0) }?.subviews.compactMap { $0 as? NSTextField } ?? []
        try expect(labels.contains { $0.stringValue == SettingsFailure.inlineMessage } && en.hasKindleAddressDraft,
                   "Смена языка не должна превращать ошибку записи в ошибку формата")
        en.selectKindleAddress(reader.address)
        try expect(en.matchesSavedReader(reader), "Явный выбор сохранённого адреса снимает блокировку")
    }

    private static func independentRequests(_ directory: URL) throws {
        let a = try makeFile(directory, name: "a.epub")
        let b = try makeFile(directory, name: "b.pdf")
        func request(_ url: URL) throws -> URL {
            try FinderRequest.write(.init(urls: [url]), in: directory)
        }
        let future = try request(a)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 3600)], ofItemAtPath: future.path)
        let result = try FinderRequest.readSelections([request(a), future, request(b)], in: directory)
        try expect(result.failed && !result.missing && result.selections.map(\.urls) == [[a], [b]],
                   "Не принимать будущий запрос и не терять последующие")
        let expired = try request(a)
        let other = try makeFile(directory, name: "other.kindle-request")
        for file in [expired, other] {
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -90000)], ofItemAtPath: file.path)
        }
        FinderRequest.pruneExpired(in: directory)
        try expect(!FileManager.default.fileExists(atPath: expired.path) && FileManager.default.fileExists(atPath: other.path) &&
                   FileManager.default.fileExists(atPath: future.path), "Удалять только старые собственные запросы")
    }

    private static func lateReceipt(_ directory: URL) throws {
        var check = MailDeliveryReport(expected: 1)
        for snapshot: [MailDeliveryReport.State] in [[], [.pending], [.outbox], [.conflict], [.copy], [.copy]] {
            check.record(snapshot)
            try expect(check.visibleResult(partialFailure: false) == nil, "No alert for unresolved sends")
        }
        check.record([.copy])
        try expect(check.visibleResult(partialFailure: false) == .sent &&
                   check.visibleResult(partialFailure: true) == nil, "Only complete batches show success")
        check.record([.rejected])
        try expect(check.visibleResult(partialFailure: false) == .notSent, "Explicit failure is visible")
        for receipt in [MailDeliveryReport.State.sent, .rejected] {
            var report = MailDeliveryReport(expected: 1)
            for _ in 0..<8 { report.record([.copy]) }
            try expect(report.hasStableCopies && report.finished && report.canCloseMail, "Не ждём квитанцию после отправки")
            report.record([receipt])
            try expect(report.finished && report.canCloseMail == (receipt == .sent), "Учесть поздний отчёт")
        }
    }

    private static func usesRequestedReader(_ directory: URL) throws {
        let first = KindleReader(name: "Первая", address: "first@kindle.com")
        let second = KindleReader(name: "Вторая", address: "second@kindle.com")
        let readers = KindleReaders(devices: [first, second], defaultID: second.id)
        try expect(readers.destination(for: nil) == second, "Обычное меню использует адрес по умолчанию")
        try expect(readers.destination(for: first.id) == first, "Явный выбор использует адрес другой читалки")
        try expect(readers.destination(for: UUID()) == nil, "Удалённую читалку нельзя подменять другой")
    }

    private static func tracksDelivery(_ directory: URL) throws {
        var delivery = MailDeliveryReport(expected: 2)
        delivery.record([.pending, .outbox])
        try expect(delivery.hasOutbox && !delivery.isSent, "Исходящие ещё не означают, что письмо отправлено")
        delivery.record([.sent])
        try expect(!delivery.isSent, "Неполный ответ не подтверждает отправку")
        delivery.record([.sent, .pending])
        try expect(!delivery.hasOutbox && !delivery.isSent, "Отправлена только часть писем")
        delivery.record([.pending, .sent])
        try expect(!delivery.isSent, "Нельзя объединять частичные ответы разных проверок")
        for _ in 0..<3 { delivery.record([.copy, .copy]) }
        try expect(delivery.finished && delivery.canCloseMail && delivery.isSent, "Все копии в Отправленных")
        delivery.record([.sent, .sent])
        try expect(delivery.isSent && delivery.canCloseMail, "Все письма подтверждены")
        delivery.record([.rejected, .sent])
        delivery.record([.sent, .sent])
        try expect(!delivery.isSent && !delivery.canCloseMail && delivery.hasRejection, "Отказ окончателен")
    }

    private static func mailSnapshots(_ directory: URL) throws {
        try expect(MailAutomation.Submission.result("rejected") == .rejected &&
                   MailAutomation.Submission.result("queued") == .queued &&
                   MailAutomation.Submission.result(nil) == .unknown &&
                   MailAutomation.Submission.result("sent") == .unknown, "Ответ на send не подтверждает успех")
        var single = MailAutomation.Batch(expected: 1)
        try expect(single.record(.queued) && single.complete, "Mail acceptance immediately confirms submission")
        var batch = MailAutomation.Batch(expected: 2)
        try expect(batch.record(.queued) && !batch.complete, "Partial acceptance cannot show Sent")
        try expect(batch.record(.queued) && batch.complete, "Last accepted message shows Sent")
        for reply in [MailAutomation.Submission.rejected, .unknown] {
            var failed = MailAutomation.Batch(expected: 2)
            try expect(failed.record(.queued) && !failed.record(reply) && !failed.complete &&
                       !failed.record(.queued) && failed.accepted == 1, "Do not retry or report success after an ambiguous or failed send")
        }
        try expect(!MailAutomation.Batch(expected: 0).complete, "An empty batch cannot show Sent")
    }

    private static func lateReports(_ directory: URL) throws {
        let item = MailTracking(recipient: "reader@kindle.com", messageID: "abc@example.org")
        let report = """
        Content-Type: multipart/report;
          report-type=delivery-status; boundary="test"

        --test
        Content-Type: text/plain

        failed
        --test
        Content-Type: message/delivery-status

        Reporting-MTA: dns; mail.example.org

        Final-Recipient: rfc822; reader@kindle.com
        Action: failed
        Status: 5.7.1

        --test
        Content-Type: text/rfc822-headers

        Message-ID: <abc@example.org>

        --test--
        """
        let failure = MailDeliveryNotice.parse(report.replacingOccurrences(of: "\n", with: "\r\n"))
        let success = MailDeliveryNotice.parse(report.replacingOccurrences(of: "failed", with: "delivered")
            .replacingOccurrences(of: "5.7.1", with: "2.0.0"))
        func resolve(_ reports: [MailDeliveryNotice], _ state: MailDeliveryReport.State = .copy) -> MailDeliveryReport.State {
            MailDeliveryNotice.resolve(state, for: item, notices: reports)
        }
        try expect(resolve(success) == .sent && resolve(success, .conflict) == .conflict &&
                   resolve(success + failure) == .rejected && resolve(failure, .pending) == .rejected &&
                   resolve(MailDeliveryNotice.parse(report.replacingOccurrences(of: "reader@", with: "other@"))) == .copy &&
                   resolve(MailDeliveryNotice.parse(report.replacingOccurrences(of: "abc@", with: "other@"))) == .copy &&
                   resolve(MailDeliveryNotice.parse(report.replacingOccurrences(of: "5.7.1", with: "4.7.1"))) == .conflict &&
                   MailDeliveryNotice.parse("failed abc@example.org reader@kindle.com").isEmpty,
                   "Учитываем только связанный с письмом отчёт, отказ важнее подтверждения")
        var history = KindleSendHistory()
        history.add([directory.appendingPathComponent("file.epub")], to: item.recipient, status: .handedOff, subject: item.subject)
        try expect(history.record([resolve(success)], tracking: [item]), "Сохранить подтверждение")
        let data = try JSONEncoder().encode(history)
        var restored = try JSONDecoder().decode(KindleSendHistory.self, from: data)
        let tracked = restored.tracked
        try expect(tracked.first?.messageID == item.messageID && restored.entries.first?.status == .sent &&
                   restored.record([resolve(failure)], tracking: tracked) &&
                   !restored.record([.sent], tracking: tracked) && restored.entries.first?.status == .notSent,
                   "Поздний отказ должен исправить статус и после перезапуска")
        var archive = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        archive.removeValue(forKey: "receiptBased")
        let old = try JSONDecoder().decode(KindleSendHistory.self, from: JSONSerialization.data(withJSONObject: archive))
        try expect(old.entries.first?.status == .unconfirmed && old.entries.first?.subject == item.subject,
                   "Старая отметка по копии не удостоверяет отправку")
    }

    private static func preservesReaderSettings(_ directory: URL) throws {
        let first = KindleReader(name: "Первая", address: "first@kindle.com")
        let second = KindleReader(name: "Вторая", address: "second@kindle.com")
        let original = KindleReaders(devices: [first, second], defaultID: second.id)
        let restored = try JSONDecoder().decode(KindleReaders.self, from: JSONEncoder().encode(original))
        try expect(restored.devices == original.devices, "Список должен сохраниться в прежнем порядке")
        try expect(restored.defaultID == second.id && restored.defaultReader == second, "Выбор читалки должен сохраниться")
    }

    private static func roundTripsFinderRequest(_ directory: URL) throws {
        let first = try makeFile(directory, name: "Первая книга.epub")
        let second = try makeFile(directory, name: "Вторая книга.pdf")
        let reader = UUID()
        let input = FinderRequest.Selection(urls: [first, second], readerID: reader, split: true)
        let request = try FinderRequest.write(input, in: directory)
        let output = try FinderRequest.consume(request, in: directory)
        try expect(output.urls == input.urls && output.readerID == reader && output.split, "Запрос должен передать файлы, читалку и разбиение")
        try expect(!FileManager.default.fileExists(atPath: request.path), "Обработанный запрос должен быть удалён")
        try expectRejected { _ = try FinderRequest.consume(request, in: directory) }
    }

    private static func routesCopiedFinderMenuItem(_ directory: URL) throws {
        let book = try makeFile(directory, name: "test.epub")
        let reader = UUID()
        var commands = FinderMenuSelections()
        let original = NSMenuItem(title: "Выбрать Kindle", action: nil, keyEquivalent: "")
        original.tag = commands.add(.init(urls: [book], readerID: reader, split: true))
        let delivered = NSMenuItem(title: original.title, action: original.action, keyEquivalent: "")
        delivered.tag = original.tag
        let request = commands.selection(for: delivered.tag)
        try expect(delivered.representedObject == nil && request?.urls == [book] &&
                   request?.readerID == reader && request?.split == true,
                   "Копия Finder должна передать выбор только по тегу")
        commands.beginMenu()
        let latest = commands.add(.init(urls: [book]))
        try expect(latest != original.tag && commands.selection(for: original.tag) == nil,
                   "Команда старого меню не должна отправлять файлы по новому запросу")
        try expect(commands.selection(for: latest)?.split == false, "Обычная команда сохраняет исходный режим отправки")
    }

    private static func consumesLegacyRequest(_ directory: URL) throws {
        let book = try makeFile(directory, name: "book.epub")
        let request = directory.appendingPathComponent(UUID().uuidString).appendingPathExtension("kindle-request")
        try JSONEncoder().encode([book.path]).write(to: request)
        let output = try FinderRequest.consume(request, in: directory)
        try expect(output.urls == [book] && output.readerID == nil && !output.split, "Старый запрос должен использовать читалку по умолчанию без разбиения")
    }

    private static func rejectsStaleRequest(_ directory: URL) throws {
        let book = try makeFile(directory, name: "book.epub")
        let request = try FinderRequest.write(.init(urls: [book]), in: directory)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: -180)],
            ofItemAtPath: request.path
        )
        try expectRejected { _ = try FinderRequest.consume(request, in: directory) }
        try expect(FileManager.default.fileExists(atPath: request.path), "Просроченный запрос не должен быть перемещён")
    }

    private static func rejectsForeignRequest(_ directory: URL) throws {
        let request = directory.appendingPathComponent(UUID().uuidString).appendingPathExtension("kindle-request")
        try JSONEncoder().encode(["/tmp/book.epub"]).write(to: request)
        try expectRejected { _ = try FinderRequest.consume(request) }
        try expect(FileManager.default.fileExists(atPath: request.path), "Посторонний файл должен остаться на месте")
    }
}
