import AppKit
import Carbon
import FinderSync

private let settings = UserDefaults.standard
private let setup = SetupProgress(store: settings)
private let recipientKey = "KindleRecipient"
private let senderKey = "MailSender"
private let closeMailKey = "CloseMailAfterSending"

@MainActor
final class KindleApp: NSObject, NSApplicationDelegate {
    #if DROP2READ_SPARKLE
    private lazy var updates = AppUpdates()
    func installUpdateMenu() {
        if let menu = NSApp.mainMenu?.items.first?.submenu { updates.attachMenu(menu) }
    }
    private var quitAfterSending = false
    private var completedFinderSend = false

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard processingSelections else { return .terminateNow }
        quitAfterSending = true
        return .terminateLater
    }

    private func startUpdates(fromFinder: Bool) {
        updates.onIdle = { [weak self] in self?.terminateIfIdle() }
        do {
            try updates.start(fromFinder: fromFinder)
            if !fromFinder { setup.didStartUpdatePrompt() }
        } catch { NSLog("Sparkle failed to start: %@", error.localizedDescription) }
    }
    #endif

    private var receivedFiles = false
    private var statusPanel: NSPanel?
    private var helpStatus: MailDeliveryStatus?
    private var dismissStatus: Task<Void, Never>?
    private var mailAutomation: MailAutomation?
    private var settingsWindow: KindleSettingsWindow?
    private var queue = SendQueue()

    private var processingSelections = false

    @objc private func workspaceActivated(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.bundleIdentifier == MailAutomation.bundleID else { return }
        // Once the user takes over Mail, even hiding it again must not end it.
        mailAutomation?.lookup.relinquish()
    }

    func applicationWillTerminate(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        mailAutomation?.lookup.closeIfHidden()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(workspaceActivated(_:)),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)
        DispatchQueue.global(qos: .utility).async { FinderRequest.pruneExpired() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            if !self.receivedFiles { self.showSettings() }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let settingsWindow { settingsWindow.bringToFront(reopening: true) }
        else if !processingSelections { showSettings() }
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
                let uncertain = result.missing || self.processingSelections
                self.showSendNotice(SendNotice(uncertain ? .unknown : .failed))
            }
            self.terminateIfIdle()
        }
    }

    private func enqueue(_ request: FinderRequest.Selection) {
        if settingsWindow?.waiting != nil {
            showSettings()
            showAlert(localized("Отправка приостановлена", "Sending paused"),
                      details: localized("Сначала продолжи или отмени предыдущую отправку. Затем выбери новые файлы в Finder ещё раз.", "Resume or cancel the pending send, then select the new files in Finder again."))
            return
        }
        guard queue.enqueue(request, readers: configuredReaders()) else { return }
        guard !processingSelections else { return }
        dismissStatus?.cancel()
        statusPanel?.orderOut(nil)
        dismissStatus = nil
        processingSelections = true
        Task { await processSelections() }
        #if DROP2READ_SPARKLE
        if setup.finished { startUpdates(fromFinder: true) }
        #endif
    }

    private func processSelections() async {
        while let entry = queue.first {
            dismissStatus?.cancel()
            dismissStatus = nil
            statusPanel?.orderOut(nil)
            let accepted: Bool
            if settingsWindow?.waiting != nil {
                showAlert(localized("Есть незавершённая отправка", "A send is pending"),
                          details: localized("Дополнительные файлы не отправлены. Выбери их снова после настройки.", "Select the additional files again after setup."))
                accepted = false
            } else {
                accepted = await sendSelection(entry)
            }
            queue.complete(accepted: accepted)
        }
        processingSelections = false
        #if DROP2READ_SPARKLE
        if quitAfterSending {
            NSApp.reply(toApplicationShouldTerminate: true)
            return
        }
        #endif

        if dismissStatus == nil { terminateIfIdle() }
    }

    private func showAccepted(using mail: MailAutomation?) {
        showStatus(MailDeliveryStatus.sent.title, symbol: "checkmark", help: mail == nil ? nil : .sent)
        dismissStatus = Task {
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            if settings.bool(forKey: closeMailKey) { mail?.closeMail() }
            statusPanel?.orderOut(nil)
            dismissStatus = nil
            terminateIfIdle()
        }
    }

    private func terminateIfIdle() {
        guard settingsWindow == nil, !processingSelections, dismissStatus == nil else { return }
        #if DROP2READ_SPARKLE
        // The success banner can be replaced by another queued send. Wait until
        // both the queue and banner are gone before showing the permission dialog.
        if completedFinderSend && setup.hasPendingUpdatePrompt {
            completedFinderSend = false
            startUpdates(fromFinder: false)
        }
        guard !updates.isBusy else { return }
        #endif
        NSApp.terminate(nil)
    }

    private func confirmSender(_ sender: String, recipient: String) -> Bool {
        let pair = SetupChecks.pair(sender: sender, recipient: recipient)
        if setup.approved(pair) { return true }
        let alert = SetupChecks.amazonAlert(sender: sender, recipient: recipient)
        NSApp.activate()
        guard alert.runModal() == .alertSecondButtonReturn else { return false }
        setup.approve(pair)
        return true
    }

    @objc private func deliveryHelp() {
        statusPanel?.orderOut(nil)
        if let status = helpStatus, let advice = status.mailAdvice {
            showSettings()
            showMailAdvice(status.title, advice)
            return
        }
        showSettings()
        let alert = NSAlert()
        alert.messageText = localized("Книга не появилась на Kindle?", "Book missing on Kindle?")
        alert.informativeText = localized("Проверь «Исходящие» и «Отправленные» в «Почте», адрес Kindle и список разрешённых отправителей в Amazon.", "Check Outbox and Sent in Mail, your Kindle address and your approved senders on Amazon.")
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: localized("Проверить отправителя ↗", "Check sender ↗"))
        alert.addButton(withTitle: localized("Открыть «Почту»", "Open Mail"))
        switch alert.runModal() {
        case .alertSecondButtonReturn: NSWorkspace.shared.open(AmazonLinks.amazon)
        case .alertThirdButtonReturn:
            if let mail = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.mail") { NSWorkspace.shared.open(mail) }
        default: break
        }
    }

    private func pauseForSetup(_ entry: SendQueue.Entry, needsSender: Bool = false, permissionDenied: Bool = false) {
        showSettings()
        settingsWindow?.pause(entry, needsSender: needsSender, permissionDenied: permissionDenied)
    }

    private func sendSelection(_ entry: SendQueue.Entry) async -> Bool {
        let request = entry.selection
        let readers = configuredReaders()
        let reader = entry.reader
        let plan = KindleSelection.plan(for: request.urls)
        guard plan.canSend(allowSplit: request.split) else {
            if request.urls.contains(where: { !FileManager.default.isReadableFile(atPath: $0.path) }) {
                showSettings()
                let alert = NSAlert()
                alert.messageText = localized("Не удалось открыть книгу", "Can’t open the book")
                alert.informativeText = localized("Проверь, что файл на месте и доступен в разделе «Файлы и папки». Повтори отправку из Finder.", "Check the file and access in Files and Folders, then try again from Finder.")
                alert.addButton(withTitle: localized("Открыть настройки", "Open Settings"))
                alert.addButton(withTitle: localized("Отмена", "Cancel"))
                if alert.runModal() == .alertFirstButtonReturn {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")!)
                }
            } else if !request.urls.isEmpty && plan.unsupportedFiles.isEmpty {
                let tooLarge = plan.problem != nil && plan.batches.isEmpty
                showSendNotice(SendNotice(tooLarge ? .fileTooLarge : .filesChanged))
            }
            return false
        }

        if reader == nil && (request.readerID != nil || !readers.devices.isEmpty) {
            let notice = SendNotice(.readerUnavailable)
            showAlert(notice.title, details: notice.details)
            return false
        }
        if settingsWindow?.setupScreen?.page == .ready { settingsWindow?.setupScreen?.finish?() }
        guard setup.finished, settingsWindow?.isReplayingSetup != true, let reader, let sender = settings.string(forKey: senderKey), !sender.isEmpty,
              settingsWindow?.hasKindleAddressDraft != true else {
            pauseForSetup(entry)
            return false
        }
        guard entry.matches(readers) else {
            showSettings()
            return false
        }
        guard confirmSender(sender, recipient: reader.address) else { return false }
        if SenderProvider.selected(for:sender) == .gmail {
            var accepted = 0
            var submitting = false
            showStatus(localized("Отправляем через Gmail…", "Sending via Gmail…"), symbol: "envelope")
            do {
                guard let client = GmailClient.installed else { throw GmailError.login }
                GmailStartSound.begin(enabled: settings.bool(forKey: GmailStartSound.key), play: GmailStartSound.play)
                let access = try await client.access(for:sender)
                for urls in plan.batches {
                    let raw = try await Task.detached {
                        try GmailMessage.raw(sender:sender,recipient:reader.address,files:urls)
                    }.value
                    guard entry.matches(configuredReaders()),
                          request.readerID != nil || settingsWindow?.matchesSavedReader(reader) != false,
                          settingsWindow?.hasKindleAddressDraft != true,
                          settings.string(forKey:senderKey) == sender,
                          SenderProvider.selected(for:sender) == .gmail else { throw GmailError.invalid }
                    submitting = true
                    try await client.send(raw:raw,access:access)
                    submitting = false
                    accepted += 1
                }
                #if DROP2READ_SPARKLE
                completedFinderSend = true
                #endif
                showAccepted(using:nil)
                return true
            } catch {
                statusPanel?.orderOut(nil)
                let uncertain = submitting && (error as? GmailError) != .rejected
                let title = uncertain ? localized("Gmail не подтвердил отправку", "Gmail did not confirm sending") :
                    localized("Не удалось отправить через Gmail", "Couldn’t send via Gmail")
                let advice = uncertain ? localized("Проверь «Отправленные» в Gmail перед повторной отправкой.", "Check Sent in Gmail before retrying.") :
                    localized("Проверь файлы и подключение. Если доступ истёк, заново подключи аккаунт Gmail.", "Check the files and connection. If access has expired, reconnect your Gmail account.")
                showAlert(title, details: localized("Подтверждено писем: ", "Confirmed messages: ") + String(accepted) + "/" + String(plan.batches.count) + ". " + advice)
                return accepted > 0
            }
        }
        guard let mail = mailConnection() else {
            showSendNotice(SendNotice(.failed))
            return false
        }

        showStatus(MailDeliveryStatus.handedOff.title, symbol: "envelope")
        var submission = MailAutomation.Batch(expected: plan.batches.count)
        var accepted: Int { submission.accepted }
        var sending = false
        do {
            let accounts = try await mail.accounts(waitingFor: sender)
            guard accounts.contains(where: { $0.caseInsensitiveCompare(sender) == .orderedSame }) else {
                statusPanel?.orderOut(nil)
                pauseForSetup(entry, needsSender: true)
                return false
            }
            settingsWindow?.refreshSenderConnection(from: accounts)
            for urls in plan.batches {
                await Task.yield()
                // Validate again after Mail startup and the last suspension before sending.
                guard KindleSelection.plan(for: urls).canSend(allowSplit: false) else {
                    showSendNotice(SendNotice(.filesChanged, accepted: accepted, total: plan.batches.count))
                    return accepted > 0
                }
                guard entry.matches(configuredReaders()),
                      request.readerID != nil || settingsWindow?.matchesSavedReader(reader) != false,
                      settingsWindow?.hasKindleAddressDraft != true,
                      settings.string(forKey: senderKey) == sender,
                      SenderProvider.selected(for:sender) == .mail else {
                    statusPanel?.orderOut(nil)
                    if accepted > 0 {
                        showSendNotice(SendNotice(.readerUnavailable, accepted: accepted, total: plan.batches.count))
                    } else { showSettings() }
                    return accepted > 0
                }
                let item = MailTracking(recipient: reader.address)
                sending = true
                let result = try mail.send(urls, tracking: item, sender: sender)
                sending = false
                guard submission.record(result) else {
                    statusPanel?.orderOut(nil)
                    if result == .rejected || plan.batches.count > 1 {
                        showSendNotice(SendNotice(result == .rejected ? .failed : .unknown,
                                                  accepted: accepted, total: plan.batches.count))
                    }
                    return accepted > 0
                }
            }
            if submission.complete {
                #if DROP2READ_SPARKLE
                completedFinderSend = true
                #endif
                showAccepted(using: mail)
            }
        } catch {
            let code = (error as? MailAutomation.Failure)?.code
            statusPanel?.orderOut(nil)
            if sending && code != -1743 {
                showSendNotice(SendNotice(.unknown, accepted: accepted, total: plan.batches.count))
                return accepted > 0
            }
            NSLog("Kindle Mail operation failed (code %ld).", code ?? (error as NSError).code)
            if code == -1743 && accepted == 0 {
                pauseForSetup(entry, permissionDenied: true)
                return false
            }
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

    private func showMailAdvice(_ title: String, _ details: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = details
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: localized("Открыть «Почту»", "Open Mail"))
        NSApp.activate()
        if alert.runModal() == .alertSecondButtonReturn,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.mail") {
            NSWorkspace.shared.open(url)
        }
    }

    private func showStatus(_ message: String, symbol: String, help: MailDeliveryStatus? = nil) {
        statusPanel?.orderOut(nil)
        helpStatus = help
        let caption = help?.mailAdvice == nil ? nil : localized("Что проверить?", "What should I check?")
        let panel = KindleInterface.status(message, symbol: symbol, helpTarget: self,
                                           helpAction: help == nil ? nil : #selector(deliveryHelp), helpTitle: caption)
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
        // A Finder-only launch stays an agent. Create the first visible
        // window only after AppKit has switched to a regular application.
        if previous == nil { NSApp.setActivationPolicy(.regular) }
        let window = KindleSettingsWindow(
            readers: configuredReaders(),
            senderAddress: settings.string(forKey: senderKey) ?? "",
            closesMail: settings.bool(forKey: closeMailKey),
            playsSound: settings.bool(forKey: GmailStartSound.key),
            replacing: previous
        )

        window.confirmResume = { [weak window] alert, complete in
            guard let parent = window?.window else { complete(false); return }
            alert.beginSheetModal(for: parent) { complete($0 == .alertSecondButtonReturn) }
        }
        window.onResume = { [weak self] request, reader, sender in
            guard let self else { return }
            let readers = self.configuredReaders()
            guard readers.destination(for: request.readerID) == reader,
                  settings.string(forKey: senderKey) == sender else {
                self.showSendNotice(SendNotice(.readerUnavailable))
                return
            }
            self.enqueue(request)
        }
        window.finderEnabled = { FIFinderSyncController.isExtensionEnabled }
        window.finderRunning = {
            NSRunningApplication.runningApplications(withBundleIdentifier: "local.sendtokindle.finder").contains {
                !$0.isTerminated && KindleSettingsWindow.matchesFinder($0.executableURL, in: Bundle.main.bundleURL)
            }
        }
        window.manageFinder = { FIFinderSyncController.showExtensionManagementInterface() }
        window.bringMailForward = { [weak self] in
            self?.mailAutomation?.lookup.relinquish()
            MailAutomation.bringToFrontForSetup()
        }
        window.explainMailSetup = {
            let alert = KindleInterface.mailSetupAlert()
            return alert.runModal() == .alertFirstButtonReturn
        }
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
        window.loadAuthorizedAccounts = { [weak self] in
            guard let mail = self?.mailConnection() else { throw MailAutomation.Failure(code:0,details:"Mail unavailable") }
            return try await mail.accounts(prompt:false)
        }
        window.onSaveSender = { address, provider in
            provider.save(for:address,in:settings)
            settings.set(address,forKey:senderKey)
        }
        window.onSaveSound = { settings.set($0, forKey: GmailStartSound.key) }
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
            #if DROP2READ_SPARKLE
            self.installUpdateMenu()
            #endif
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
        window.beginSetup(setup, replacing: previous, showCompletion: showCompletionOnLaunch, reviewAmazon: reviewAmazonOnLaunch, reviewFinder: reviewFinderOnLaunch)
        showCompletionOnLaunch = false
        reviewAmazonOnLaunch = false
        reviewFinderOnLaunch = false

        #if DROP2READ_SPARKLE
        window.onReadyForUpdates = { [weak self] in self?.startUpdates(fromFinder: false) }
        #endif
        window.show()
    }

    // Replay just the completed screen once without clearing setup or loading Mail.
    private var reviewFinderOnLaunch = CommandLine.arguments.contains("--review-setup-finder")
    private var reviewAmazonOnLaunch = CommandLine.arguments.contains("--review-setup-amazon")
    private var showCompletionOnLaunch = CommandLine.arguments.contains("--show-setup-completion")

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
    settings.register(defaults: [closeMailKey: true, GmailStartSound.key: true])
    let app = NSApplication.shared
    app.applicationIconImage = KindleTheme.current.icon
    let delegate = KindleApp()
    app.delegate = delegate
    installMainMenu(in: app)
    #if DROP2READ_SPARKLE
    delegate.installUpdateMenu()
    #endif
    withExtendedLifetime(delegate) { app.run() }
}
