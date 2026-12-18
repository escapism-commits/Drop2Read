#if DROP2READ_SPARKLE
import Foundation
import AppKit
import Sparkle

/// Owned by the main application. Finder hands off the selection and never loads Sparkle.
@MainActor
final class AppUpdates: NSObject, SPUUpdaterDelegate, NSMenuItemValidation {
    private var updater: SPUUpdater!
    private var started = false
    var onIdle: (() -> Void)?
    // Sparkle opens the permission dialog on the next main-loop turn.
    private var startingPermissionRequest = false
    var isBusy: Bool { startingPermissionRequest || (started && updater.sessionInProgress) }

    init(driver: SPUUserDriver? = nil) {
        super.init()
        let bundle = Bundle.main
        updater = SPUUpdater(hostBundle: bundle, applicationBundle: bundle,
                             userDriver: driver ?? SPUStandardUserDriver(hostBundle: bundle, delegate: nil), delegate: self)
    }

    /// Only opted-in checks may run at the start of a Finder send.
    func start(fromFinder: Bool) throws {
        guard !started else { return }
        if fromFinder && !UserDefaults.standard.bool(forKey: "SUEnableAutomaticChecks") { return }
        try updater.start()
        started = true
        if UserDefaults.standard.object(forKey: "SUEnableAutomaticChecks") == nil &&
            Bundle.main.object(forInfoDictionaryKey: "SUEnableAutomaticChecks") == nil {
            startingPermissionRequest = true
            DispatchQueue.main.async { [weak self] in
                self?.startingPermissionRequest = false
            }
        }
    }

    func attachMenu(_ menu: NSMenu) {
        let check = NSMenuItem(title: AppLanguage.current.checkUpdatesCommand,
                               action: #selector(checkNow), keyEquivalent: "")
        let automatic = NSMenuItem(title: AppLanguage.current.automaticUpdatesCommand,
                                   action: #selector(toggleAutomatic), keyEquivalent: "")
        check.target = self
        automatic.target = self
        menu.insertItem(check, at: 1)
        menu.insertItem(automatic, at: 2)
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(toggleAutomatic) {
            item.state = updater.automaticallyChecksForUpdates ? .on : .off
            return started
        }
        return started && updater.canCheckForUpdates
    }

    @objc func checkNow() {
        guard started, updater.canCheckForUpdates else { return }
        updater.checkForUpdates()
    }

    @objc private func toggleAutomatic() {
        updater.automaticallyChecksForUpdates.toggle()
    }

    // A decline or a check scheduled for later never finishes a network cycle.
    func updaterWillNotScheduleUpdateCheck(_ updater: SPUUpdater) {
        notifyWhenIdle()
    }

    func updater(_ updater: SPUUpdater, willScheduleUpdateCheckAfterDelay delay: TimeInterval) {
        notifyWhenIdle()
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        notifyWhenIdle()
    }

    private func notifyWhenIdle() {
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isBusy else { return }
            self.onIdle?()
        }
    }
}
#endif
