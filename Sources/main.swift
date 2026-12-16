import AppKit
import Carbon

private let settings = UserDefaults.standard
private let recipientKey = "KindleRecipient"
private let senderKey = "MailSender"
private let closeMailKey = "CloseMailAfterSending"

@MainActor
final class KindleApp: NSObject, NSApplicationDelegate {
    private var receivedFiles = false
    private var statusPanel: NSPanel?
    private var dismissStatus: Task<Void, Never>?
    private var mailAutomation: MailAutomation?
    private var settingsWindow: KindleSettingsWindow?
    private var queue = SendQueue()
    private var pendingDelivery: [MailTracking] = []
    private var partialFailure = false
    private var processingSelections = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        DispatchQueue.global(qos: .utility).async { FinderRequest.pruneExpired() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            if !self.receivedFiles { self.showSettings() }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !processingSelections || settingsWindow != nil { showSettings() }
        return false
    }

    func application(_ application: NSApplication, openFiles filenames: [String]) {
        openFiles(filenames)
        application.reply(toOpenOrPrint: .success)
    }

    func application(_ application: NSApplication, openFile filename: String) -> Bool {
        openFiles([filename])
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let files = urls.filter(\.isFileURL).map(\.path)
        if !files.isEmpty { openFiles(files) }
        if urls.contains(FinderRequest.settingsURL) || urls.contains(FinderRequest.legacySettingsURL) {
            showSettings()
        }
    }

    private func openFiles(_ filenames: [String]) {
        receivedFiles = true
        DispatchQueue.main.async {
            let result = FinderRequest.readSelections(filenames.map { URL(fileURLWithPath: $0) })
            for selection in result.selections { self.enqueue(selection) }
            if result.failed {
                let uncertain = result.missing || self.processingSelections || !self.pendingDelivery.isEmpty
                self.showSendNotice(SendNotice(uncertain ? .unknown : .failed))
            }
            self.terminateIfIdle()
        }
    }

    private func enqueue(_ request: FinderRequest.Selection) {
        guard settingsWindow?.hasKindleAddressDraft != true else { showSettings(); return }
        guard queue.enqueue(request, readers: configuredReaders()) else { return }
        guard !processingSelections else { return }
        dismissStatus?.cancel()
        dismissStatus = nil
        processingSelections = true
        Task { await processSelections() }
    }

    private func processSelections() async {
        while let entry = queue.first {
            let accepted = await sendSelection(entry)
            queue.complete(accepted: accepted)
        }
        processingSelections = false

        // Only the current send drives the transient status panel and optional Mail quit.
        if let mail = mailAutomation, !pendingDelivery.isEmpty {
            dismissStatus = Task {
                await self.confirmDelivery(using: mail)
            }
        } else {
            terminateIfIdle()
        }
    }

    private func confirmDelivery(using mail: MailAutomation) async {
        let clock = ContinuousClock()
        let start = clock.now
        var report = MailDeliveryReport(expected: pendingDelivery.count)
        var displayed: MailDeliveryStatus = .handedOff
        showStatus(displayed.title, symbol: "envelope")
        var hideAfter = start + .seconds(5)
        var nextReceiptCheck = start
        while !Task.isCancelled, clock.now < start + .seconds(120) {
            var states = (try? mail.deliveryStatus(for: &pendingDelivery)) ?? []
            var next = report
            next.record(states)
            let finalPoll = clock.now >= start + .seconds(115)
            if (next.hasStableCopies && clock.now >= nextReceiptCheck) || finalPoll {
                states = mail.resolve(states, tracking: pendingDelivery)
                nextReceiptCheck = clock.now + .seconds(10)
            }
            report.record(states)
            if report.finished || finalPoll { break }
            let status: MailDeliveryStatus = report.hasOutbox ? .outbox : .unconfirmed
            if displayed != status && (report.hasOutbox || displayed == .outbox || clock.now >= start + .seconds(3)) {
                displayed = status
                showStatus(status.title, symbol: "clock")
                hideAfter = clock.now + .seconds(5)
            }
            if clock.now >= hideAfter { statusPanel?.orderOut(nil) }
            // Slow down once sent copies are stable, leaving time for a delayed receipt.
            let delay: Duration = report.hasStableCopies ? .seconds(5) : .seconds(1)
            try? await clock.sleep(until: min(clock.now + delay, start + .seconds(115)))
        }
        guard !Task.isCancelled else { return }
        let status: MailDeliveryStatus
        if report.states.allSatisfy({ $0 == .rejected }) && !report.states.isEmpty { status = .notSent }
        else if partialFailure { status = .unconfirmed }
        else if report.canCloseMail { status = .sent }
        else if report.states.allSatisfy({ $0 == .outbox }) && !report.states.isEmpty { status = .outbox }
        else { status = .unconfirmed }
        showStatus(status.title, symbol: status == .sent ? "checkmark" : status == .notSent ? "xmark" : "clock")
        if status == .sent && settings.bool(forKey: closeMailKey) { mail.closeMail() }
        pendingDelivery.removeAll()
        partialFailure = false
        try? await Task.sleep(for: .seconds(5))
        guard !Task.isCancelled else { return }
        statusPanel?.orderOut(nil)
        dismissStatus = nil
        terminateIfIdle()
    }

    private func terminateIfIdle() {
        guard settingsWindow == nil, !processingSelections, dismissStatus == nil else { return }
        NSApp.terminate(nil)
    }

    private func sendSelection(_ entry: SendQueue.Entry) async -> Bool {
        let request = entry.selection
        let readers = configuredReaders()
        let reader = entry.reader
        let plan = KindleSelection.plan(for: request.urls)
        guard plan.canSend(allowSplit: request.split) else {
            if !request.urls.isEmpty && plan.unsupportedFiles.isEmpty {
                showSendNotice(SendNotice(.filesChanged))
            }
            return false
        }

        if reader == nil && (request.readerID != nil || !readers.devices.isEmpty) {
            let notice = SendNotice(.readerUnavailable)
            showAlert(notice.title, details: notice.details)
            return false
        }
        guard let reader,
              let sender = settings.string(forKey: senderKey) else {
            showSettings()
            return false
        }
        guard entry.matches(readers), settingsWindow?.hasKindleAddressDraft != true else {
            showSettings()
            return false
        }
        guard let mail = mailConnection() else {
            showSendNotice(SendNotice(.failed))
            return false
        }

        showStatus(localized("Подключаемся к Почте…", "Connecting to Mail…"), symbol: "envelope")
        var accepted = 0
        var attemptedTracking: MailTracking?
        var rejected = false
        do {
            let accounts = try await mail.accounts(waitingFor: sender)
            guard accounts.contains(where: { $0.caseInsensitiveCompare(sender) == .orderedSame }) else {
                statusPanel?.orderOut(nil)
                showSettings()
                settingsWindow?.showMissingSender(from: accounts)
                return false
            }
            settingsWindow?.refreshSenderConnection(from: accounts)
            for urls in plan.batches {
                let progress = plan.batches.count > 1 ? localized("Передаём письмо \(accepted + 1) из \(plan.batches.count)…", "Passing email \(accepted + 1) of \(plan.batches.count) to Mail…") : localized("Передаём письмо в Почту…", "Passing email to Mail…")
                showStatus(progress, symbol: "envelope")
                await Task.yield()
                // Validate again after Mail startup and the last suspension before sending.
                guard KindleSelection.plan(for: urls).canSend(allowSplit: false) else {
                    if !pendingDelivery.isEmpty { partialFailure = true }
                    showSendNotice(SendNotice(.filesChanged, accepted: accepted, total: plan.batches.count))
                    return accepted > 0
                }
                guard entry.matches(configuredReaders()),
                      request.readerID != nil || settingsWindow?.matchesSavedReader(reader) != false,
                      settingsWindow?.hasKindleAddressDraft != true,
                      settings.string(forKey: senderKey) == sender else {
                    if !pendingDelivery.isEmpty { partialFailure = true }
                    statusPanel?.orderOut(nil)
                    if accepted > 0 {
                        showSendNotice(SendNotice(.readerUnavailable, accepted: accepted, total: plan.batches.count))
                    } else { showSettings() }
                    return accepted > 0
                }
                let item = MailTracking(recipient: reader.address)
                attemptedTracking = item
                let result = try mail.send(urls, tracking: item, sender: sender)
                guard result == .queued else {
                    rejected = result == .rejected
                    throw MailAutomation.Failure(code: 0, details: "")
                }
                pendingDelivery.append(item)
                accepted += 1
                attemptedTracking = nil
            }
        } catch {
            let code = (error as? MailAutomation.Failure)?.code
            statusPanel?.orderOut(nil)
            if let item = attemptedTracking {
                let status: MailDeliveryStatus = rejected || code == -1743 ? .notSent : .unconfirmed
                if status == .unconfirmed { pendingDelivery.append(item) }
                if !pendingDelivery.isEmpty && (status == .notSent || accepted + 1 < plan.batches.count) { partialFailure = true }
                if code != -1743 {
                    if status == .notSent || plan.batches.count > 1 {
                        showSendNotice(SendNotice(status == .notSent ? .failed : .unknown,
                                                  accepted: accepted, total: plan.batches.count))
                    }
                    return accepted > 0
                }
            }
            if !pendingDelivery.isEmpty { partialFailure = true }
            NSLog("Kindle Mail operation failed (code %ld).", code ?? (error as NSError).code)
            showSendNotice(SendNotice(code == -1743 ? .permission : .failed,
                                      accepted: accepted, total: plan.batches.count))
        }
        return accepted > 0
    }

    private func mailConnection() -> MailAutomation? {
        if mailAutomation == nil { mailAutomation = MailAutomation() }
        return mailAutomation
    }

    private func configuredReaders() -> KindleReaders {
        do {
            return try KindleReaders.load(legacyAddress: settings.string(forKey: recipientKey))
        } catch {
            // Unreadable settings must not silently switch to a previous address.
            return KindleReaders(devices: [])
        }
    }

    private func showStatus(_ message: String, symbol: String) {
        statusPanel?.orderOut(nil)
        let panel = KindleInterface.status(message, symbol: symbol)
        statusPanel = panel
        panel.orderFrontRegardless()
    }

    private func showSettings(restoring previous: KindleSettingsWindow? = nil) {
        if previous == nil, let settingsWindow {
            settingsWindow.bringToFront()
            return
        }
        do {
            try FinderRequest.prepareDirectory()
        } catch {
            showAlert(SettingsFailure.title, details: SettingsFailure.details)
            terminateIfIdle()
            return
        }
        let window = KindleSettingsWindow(
            readers: configuredReaders(),
            senderAddress: settings.string(forKey: senderKey) ?? "",
            closesMail: settings.bool(forKey: closeMailKey),
            replacing: previous
        )
        window.loadAccounts = { [weak self] in
            guard let mail = self?.mailConnection() else {
                throw MailAutomation.Failure(code: 0, details: localized("Не удалось подключиться к Почте.", "Couldn’t connect to Mail."))
            }
            return try await mail.accounts()
        }
        window.onSaveReaders = {
            try $0.save()
            settings.removeObject(forKey: recipientKey)
        }
        window.onSaveSender = { settings.set($0, forKey: senderKey) }
        window.onSaveCloseMail = { settings.set($0, forKey: closeMailKey) }
        window.onLanguageChange = { [weak self, weak window] language in
            guard let self, let window else { return }
            do {
                try language.save()
            } catch {
                self.showAlert(SettingsFailure.title, details: SettingsFailure.details)
                return
            }
            AppLanguage.current = language
            installMainMenu(in: NSApp)
            self.showSettings(restoring: window)
        }
        window.onThemeChange = { [weak self, weak window] theme in
            guard KindleTheme.selectionEnabled, let self, let window else { return }
            theme.save(to: settings)
            KindleTheme.current = theme
            NSApp.applicationIconImage = theme.icon
            self.showSettings(restoring: window)
        }
        settingsWindow = window
        window.onClose = { [weak self] in
            self?.settingsWindow = nil
            self?.terminateIfIdle()
        }
        if previous == nil { NSApp.setActivationPolicy(.regular) }
        window.show()
    }

    private func showSendNotice(_ notice: SendNotice) {
        statusPanel?.orderOut(nil)
        showAlert(notice.title, details: notice.details)
    }

    private func showAlert(_ title: String, details: String) {
        let alert = NSAlert()
        alert.icon = KindleTheme.current.icon
        alert.messageText = title
        alert.informativeText = details
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}

MainActor.assumeIsolated {
    KindleTheme.current = .load(from: settings)
    AppLanguage.current = .load()
    settings.register(defaults: [closeMailKey: true])
    let app = NSApplication.shared
    app.applicationIconImage = KindleTheme.current.icon
    let delegate = KindleApp()
    app.delegate = delegate
    installMainMenu(in: app)
    withExtendedLifetime(delegate) { app.run() }
}
