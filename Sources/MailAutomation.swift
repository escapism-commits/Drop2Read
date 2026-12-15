import AppKit
import Carbon

@MainActor
final class MailAutomation {
    static let bundleID = "com.apple.mail"

    private let script: NSAppleScript
    private var preparedMail: NSRunningApplication?

    init?() {
        guard let url = Bundle.main.url(forResource: "Send", withExtension: "scpt"),
              let script = NSAppleScript(contentsOf: url, error: nil) else { return nil }
        self.script = script
    }

    struct Failure: LocalizedError {
        let code: Int
        let details: String

        var errorDescription: String? { details }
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
        while true {
            do {
                let addresses = strings(in: try run("mailaccounts", arguments: []))
                preparedMail = mail
                let ready = sender.map { expected in addresses.contains { $0.caseInsensitiveCompare(expected) == .orderedSame } }
                    ?? !addresses.isEmpty
                if ready || !needsStartup || clock.now >= deadline {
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

    private func list(_ values: [String]) -> NSAppleEventDescriptor {
        let result = NSAppleEventDescriptor.list()
        for (index, value) in values.enumerated() {
            result.insert(NSAppleEventDescriptor(string: value), at: index + 1)
        }
        return result
    }

    private func requireMail() throws {
        guard let mail = preparedMail, !mail.isTerminated else {
            throw Failure(code: -600, details: localized("Почта закрыта.", "Mail is closed."))
        }
    }

    func deliveryStatus(for items: inout [MailTracking]) throws -> [MailDeliveryReport.State] {
        try requireMail()
        let reply = try run("deliverystatus", arguments: [list(items.map(\.subject)), list(items.map(\.recipient))])
        return Self.decodeSnapshot(reply, for: &items)
    }

    static func decodeSnapshot(_ reply: NSAppleEventDescriptor,
                               for items: inout [MailTracking]) -> [MailDeliveryReport.State] {
        guard reply.numberOfItems == items.count, Set(items.map(\.subject)).count == items.count else {
            return Array(repeating: .pending, count: items.count)
        }
        return items.indices.map { index in
            guard items[index].isValid, let row = reply.atIndex(index + 1), row.numberOfItems == 6,
                  row.atIndex(1)?.stringValue == items[index].subject,
                  let sent = row.atIndex(2), let queued = row.atIndex(3), let drafts = row.atIndex(4),
                  [sent, queued, drafts].allSatisfy({ $0.descriptorType == typeSInt32 }),
                  let matched = row.atIndex(5), [typeBoolean, typeTrue, typeFalse].contains(matched.descriptorType),
                  let id = row.atIndex(6)?.stringValue else { return .conflict }
            let state = MailDeliveryReport.mailboxState(sent: Int(sent.int32Value), outbox: Int(queued.int32Value),
                                                         drafts: Int(drafts.int32Value), matches: matched.booleanValue)
            if sent.int32Value == 1, matched.booleanValue {
                guard let current = MailDeliveryNotice.messageID(id) else { return .conflict }
                if let previous = items[index].messageID, previous != current { return .conflict }
                items[index].messageID = current
            }
            return state
        }
    }

    func notices(for items: [MailTracking]) throws -> [MailDeliveryNotice] {
        let ids = Set(items.compactMap(\.messageID))
        guard !ids.isEmpty else { return [] }
        try requireMail()
        let result = try run("deliveryreports", arguments: [list(Array(ids))])
        return strings(in: result).flatMap(MailDeliveryNotice.parse)
    }


    func resolve(_ states: [MailDeliveryReport.State], tracking: [MailTracking]) -> [MailDeliveryReport.State] {
        let reports = (try? notices(for: tracking)) ?? []
        let ids = Dictionary(grouping: tracking.compactMap(\.messageID), by: { $0 })
        return zip(states, tracking).map { state, item in
            if let id = item.messageID, ids[id]?.count != 1 { return .conflict }
            return MailDeliveryNotice.resolve(state, for: item, notices: reports)
        }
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
