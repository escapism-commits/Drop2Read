import AppKit
import Carbon

@MainActor
final class MailAutomation {
    static let bundleID = "com.apple.mail"

    private let scriptURL: URL
    private let script: NSAppleScript
    private var preparedMail: NSRunningApplication?

    init?() {
        guard let url = Bundle.main.url(forResource: "Send", withExtension: "scpt"),
              let script = NSAppleScript(contentsOf: url, error: nil) else { return nil }
        scriptURL = url
        self.script = script
    }

    struct Failure: LocalizedError {
        let code: Int
        let details: String

        var errorDescription: String? { details }
    }

    // A cold Mail launch can return an empty snapshot before its accounts load.
    // Retry it once for the picker. Sending still waits for the selected address.
    static func shouldRetryAccounts(_ addresses: [String], sender: String?, attempts: Int) -> Bool {
        if let sender { return !addresses.contains { $0.caseInsensitiveCompare(sender) == .orderedSame } }
        return addresses.isEmpty && attempts < 2
    }

    // NSAppleScript stays on the main thread. Run only the read-only picker
    // handler in a separate process, passing the bundled script path as data.
    nonisolated static func pickerAddresses(scriptURL: URL) async throws -> [String] {
        try await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", """
            on run argv
                try
                    set helper to load script (POSIX file (item 1 of argv))
                    set addresses to helper's mailAccounts()
                    set AppleScript's text item delimiters to linefeed
                    return "0" & linefeed & (addresses as text)
                on error number n
                    return n as text
                end try
            end run
            """, scriptURL.path]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            let lines = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline)
            guard process.terminationStatus == 0, let first = lines.first, let code = Int(first) else {
                throw Failure(code: -1, details: "Mail account lookup failed")
            }
            guard code == 0 else { throw Failure(code: code, details: "Mail account lookup failed") }
            return lines.dropFirst().map(String.init)
        }.value
    }

    func accounts(waitingFor sender: String? = nil) async throws -> [String] {
        let workspace = NSWorkspace.shared
        let mail: NSRunningApplication
        let needsStartup: Bool
        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).first {
            mail = running
            needsStartup = !running.isFinishedLaunching
        } else {
            guard let url = workspace.urlForApplication(withBundleIdentifier: Self.bundleID) else {
                throw Failure(code: -600, details: localized("Не удалось найти приложение «Почта».", "Couldn’t find the Mail app."))
            }
            let options = NSWorkspace.OpenConfiguration()
            options.activates = false
            options.hides = true
            mail = try await workspace.openApplication(at: url, configuration: options)
            needsStartup = true
        }

        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(12)
        while !mail.isFinishedLaunching {
            guard !mail.isTerminated, clock.now < deadline else {
                throw Failure(code: -600, details: localized("Почта не успела запуститься. Открой её и попробуй ещё раз.", "Mail took too long to start. Open it and try again."))
            }
            try await Task.sleep(for: .milliseconds(150))
        }

        // Retry only the read-only account check. Never resubmit a send after an ambiguous reply.
        var attempts = 0
        while true {
            do {
                try Task.checkCancellation()
                let addresses: [String]
                if sender == nil {
                    addresses = try await Self.pickerAddresses(scriptURL: scriptURL)
                    try Task.checkCancellation()
                } else {
                    addresses = strings(in: try run("mailaccounts", arguments: []))
                }
                preparedMail = mail
                attempts += 1
                if !needsStartup || clock.now >= deadline || !Self.shouldRetryAccounts(addresses, sender: sender, attempts: attempts) {
                    return Array(Set(addresses)).sorted()
                }
            } catch let error as Failure {
                guard needsStartup, [-600, -609, -1712, -10000].contains(error.code), clock.now < deadline else {
                    throw error
                }
            }
            try await Task.sleep(for: .milliseconds(300))
        }
    }

    enum Submission: String {
        case queued, rejected, unknown

        static func result(_ reply: String?) -> Submission {
            reply.flatMap(Submission.init(rawValue:)) ?? .unknown
        }
    }

    // A positive send reply confirms handoff to Mail, not delivery to Kindle.
    struct Batch {
        let expected: Int
        private(set) var accepted = 0
        private var stopped = false

        init(expected: Int) { self.expected = expected }
        var complete: Bool { expected > 0 && !stopped && accepted == expected }

        mutating func record(_ reply: Submission) -> Bool {
            guard !stopped, accepted < expected, reply == .queued else {
                stopped = true
                return false
            }
            accepted += 1
            return true
        }
    }

    func send(_ urls: [URL], tracking: MailTracking, sender: String) throws -> Submission {
        guard tracking.isValid else { return .rejected }
        let files = NSAppleEventDescriptor.list()
        for (index, url) in urls.enumerated() {
            files.insert(NSAppleEventDescriptor(string: url.path), at: index + 1)
        }
        let reply = try run("sendbooks", arguments: [
            NSAppleEventDescriptor(string: tracking.recipient), NSAppleEventDescriptor(string: sender),
            files, NSAppleEventDescriptor(string: tracking.subject)
        ])
        return Submission.result(reply.stringValue)
    }

    func closeMail() {
        guard let mail = preparedMail, !mail.isTerminated else { return }
        NSLog("Kindle requested normal Mail exit: %@.", mail.terminate() ? "accepted" : "not accepted")
    }

    private func strings(in result: NSAppleEventDescriptor) -> [String] {
        (0..<result.numberOfItems).compactMap { result.atIndex($0 + 1)?.stringValue }
    }

    private func run(_ handler: String, arguments: [NSAppleEventDescriptor]) throws -> NSAppleEventDescriptor {
        let parameters = NSAppleEventDescriptor.list()
        for (index, value) in arguments.enumerated() {
            parameters.insert(value, at: index + 1)
        }
        let event = NSAppleEventDescriptor(
            eventClass: AEEventClass(kASAppleScriptSuite),
            eventID: AEEventID(kASSubroutineEvent),
            targetDescriptor: nil,
            returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID)
        )
        event.setParam(NSAppleEventDescriptor(string: handler), forKeyword: AEKeyword(keyASSubroutineName))
        event.setParam(parameters, forKeyword: AEKeyword(keyDirectObject))

        var error: NSDictionary?
        let result = script.executeAppleEvent(event, error: &error)
        guard error == nil else {
            let code = error?[NSAppleScript.errorNumber] as? Int ?? 0
            let detail: String
            switch error?[NSAppleScript.errorMessage] as? String {
            case "Mail did not select the configured sender.":
                detail = localized("Почта не выбрала указанный адрес отправителя.", "Mail did not select the configured sender.")
            case "Mail did not attach all the selected files.":
                detail = localized("Почта вложила не все выбранные файлы.", "Mail did not attach all the selected files.")
            default:
                detail = localized("Почта вернула ошибку (код \(code)).", "Mail returned an error (code \(code)).")
            }
            throw Failure(code: code, details: detail)
        }
        return result
    }
}
