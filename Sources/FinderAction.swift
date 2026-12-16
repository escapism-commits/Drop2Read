import AppKit
import FinderSync

@objc(KindleFinderAction)
final class KindleFinderAction: FIFinderSync {
    private let finder = FIFinderSyncController.default()
    private var commands = FinderMenuSelections()

    override init() {
        super.init()
        AppLanguage.current = .load()
        var directories: Set = [URL(fileURLWithPath: "/", isDirectory: true)]
        if let user = getpwuid(getuid()) {
            directories.insert(URL(fileURLWithPath: String(cString: user.pointee.pw_dir), isDirectory: true))
        }
        finder.directoryURLs = directories
    }

    override var toolbarItemName: String { AppLanguage.load().finderCommand }
    override var toolbarItemToolTip: String { AppLanguage.load().text("Отправить выбранные файлы на Kindle", "Send selected files to Kindle") }

    override var toolbarItemImage: NSImage { KindleGlyph.toolbarImage }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        AppLanguage.current = .load()
        return commands.menu(for: menuKind, urls: finder.selectedItemURLs(), target: self,
                             send: #selector(sendSelection(_:)))
    }

    private var applicationURL: URL {
        Bundle.main.bundleURL.deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }

    @objc private func sendSelection(_ item: NSMenuItem) {
        guard item.isEnabled else { return }
        guard let selection = commands.selection(for: item.tag) else {
            NSLog("Drop2Read Finder ignored an expired menu command.")
            reportFailure(SendNotice(.filesChanged))
            return
        }
        do {
            let request = try FinderRequest.write(selection)
            let options = NSWorkspace.OpenConfiguration()
            options.activates = false
            NSWorkspace.shared.open([request], withApplicationAt: applicationURL, configuration: options) { _, error in
                if let error {
                    NSLog("Drop2Read Finder action could not open its request (code %ld)", (error as NSError).code)
                    // If the host has already claimed the request, it may have sent mail.
                    do {
                        try FileManager.default.removeItem(at: request)
                        self.reportFailure(SendNotice(.failed))
                    } catch {
                        self.reportFailure(SendNotice(.unknown))
                    }
                } else {
                    NSLog("Kindle Finder handed off a file selection.")
                }
            }
        } catch FinderRequest.WriteError.selectionTooLarge {
            reportFailure(SendNotice(.selectionTooLarge))
        } catch {
            NSLog("Drop2Read Finder action could not prepare its request (code %ld)", (error as NSError).code)
            reportFailure(SendNotice(.failed))
        }
    }

    private func reportFailure(_ notice: SendNotice) {
        DispatchQueue.global().async {
            CFUserNotificationDisplayNotice(
                0, CFOptionFlags(kCFUserNotificationCautionAlertLevel), nil, nil, nil,
                notice.title as CFString, notice.details as CFString, "OK" as CFString
            )
        }
    }
}

extension FinderMenuSelections {
    mutating func menu(for kind: FIMenuKind, urls: [URL]?, target: AnyObject, send: Selector) -> NSMenu? {
        // Even a menu without a command invalidates tags from the previous selection.
        beginMenu()
        guard kind == .contextualMenuForItems || kind == .toolbarItemMenu,
              let urls, !urls.isEmpty else { return nil }
        let command = FinderSendCommand(urls: urls)
        return command.makeMenu(target: target, send: send, selectionTag: add(command.selection))
    }
}
