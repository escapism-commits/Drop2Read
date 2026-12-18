import Foundation
import AppKit
import Sparkle

// Only linked into the isolated test host. The standard Sparkle UI in Drop2Read
// never silently accepts an update.
@MainActor
final class Probe: NSObject, SPUUserDriver {
    static let directory = Bundle.main.bundleURL.deletingLastPathComponent()
    static func report(_ value: String) {
        try! Data(value.utf8).write(to: directory.appendingPathComponent("event"), options: .atomic)
    }

    func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        Self.report("unexpected consent prompt")
        exit(1)
    }
    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {}
    func showUpdateFound(with item: SUAppcastItem, state: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void) {
        guard item.versionString == "2", item.fileURL?.host == "127.0.0.1" else { exit(2) }
        Self.report("found 2")
        reply(.install)
    }
    func showUpdateReleaseNotes(with data: SPUDownloadData) {}
    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: Error) {}
    func showUpdateNotFoundWithError(_ error: Error, acknowledgement: @escaping () -> Void) {
        Self.report("current")
        acknowledgement()
    }
    func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) {
        let detail = error as NSError
        Self.report("error \(detail.domain) \(detail.code) \(detail)")
        acknowledgement()
    }
    func showDownloadInitiated(cancellation: @escaping () -> Void) {}
    func showDownloadDidReceiveExpectedContentLength(_ length: UInt64) {}
    func showDownloadDidReceiveData(ofLength length: UInt64) {}
    func showDownloadDidStartExtractingUpdate() { Self.report("extract") }
    func showExtractionReceivedProgress(_ progress: Double) {}
    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        Self.report("ready")
        reply(.install)
    }
    func showInstallingUpdate(withApplicationTerminated terminated: Bool, retryTerminatingApplication: @escaping () -> Void) {}
    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) { acknowledgement() }
    func dismissUpdateInstallation() {}
}

@main
struct SparkleProbe {
    @MainActor static func main() throws {
        let app = NSApplication.shared
        guard let id = Bundle.main.bundleIdentifier, id.hasPrefix("local.drop2read.sparkletest."),
              Bundle.main.bundleURL.path.hasPrefix("/private/"),
              Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String != nil else { exit(3) }
        let defaults = UserDefaults.standard
        if Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String == "2" {
            let retained = defaults.string(forKey: "sample") == "book"
            defaults.removePersistentDomain(forName: id)
            Probe.report(retained ? "relaunch 2" : "missing settings")
            return
        }
        let automatic = CommandLine.arguments.contains("--finder")
        if automatic {
            defaults.set(true, forKey: "SUEnableAutomaticChecks")
            defaults.set(Date.distantPast, forKey: "SULastCheckTime")
        }
        let updates = AppUpdates(driver: Probe())
        let menu = NSMenu()
        menu.addItem(NSMenuItem())
        try updates.start(fromFinder: true)
        updates.attachMenu(menu)
        if !automatic {
            precondition(!updates.validateMenuItem(menu.items[1]))
            try updates.start(fromFinder: false)
        }
        precondition(updates.validateMenuItem(menu.items[1]))
        defaults.set("book", forKey: "sample")
        updates.onIdle = { if !updates.isBusy { app.terminate(nil) } }
        if !automatic { DispatchQueue.main.async { updates.checkNow() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 50) { app.terminate(nil) }
        withExtendedLifetime(updates) { app.run() }
    }
}
