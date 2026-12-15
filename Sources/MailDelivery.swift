import Foundation

// A Sent copy is evidence about Mail's folder, never a receipt from Amazon.
struct MailTracking {
    let subject: String
    let recipient: String
    var messageID: String?

    init(recipient: String, subject: String = "Kindle · \(UUID().uuidString)", messageID: String? = nil) {
        self.subject = subject
        self.recipient = recipient
        self.messageID = messageID
    }

    var isValid: Bool {
        let prefix = "Kindle · "
        return subject.hasPrefix(prefix) && UUID(uuidString: String(subject.dropFirst(prefix.count))) != nil
            && KindleReader.accepts(recipient)
    }
}

struct MailDeliveryReport {
    enum State: String {
        case copy, sent, outbox, pending, conflict, rejected
    }

    let expected: Int
    private(set) var states: [State] = []
    private var consecutiveCopies = 0

    init(expected: Int) { self.expected = expected }

    var hasOutbox: Bool { states.contains(.outbox) }
    var hasRejection: Bool { states.contains(.rejected) }
    var hasStableCopies: Bool { consecutiveCopies >= 3 }
    var isSent: Bool { expected > 0 && states.count == expected && states.allSatisfy { $0 == .sent } }
    var canCloseMail: Bool { hasStableCopies && isSent }
    var finished: Bool {
        guard expected > 0, states.count == expected else { return false }
        return states.allSatisfy { $0 == .rejected } ||
            (hasStableCopies && states.allSatisfy { $0 == .sent || $0 == .rejected })
    }

    mutating func record(_ snapshot: [State]) {
        guard expected > 0 else { return }
        let current = snapshot.count == expected ? snapshot : Array(repeating: State.pending, count: expected)
        // Negative reports are terminal. All other evidence must come from the same poll.
        states = current.indices.map { index in
            states.indices.contains(index) && states[index] == .rejected ? .rejected : current[index]
        }
        let settled = states.allSatisfy { $0 == .sent || $0 == .copy || $0 == .rejected }
        consecutiveCopies = settled ? consecutiveCopies + 1 : 0
    }

    static func mailboxState(sent: Int, outbox: Int, drafts: Int, matches: Bool) -> State {
        guard matches, drafts == 0 else { return .conflict }
        switch (sent, outbox) {
        case (0, 0): return .pending
        case (0, 1): return .outbox
        case (1, 0): return .copy
        default: return .conflict
        }
    }
}


enum MailDeliveryStatus: String, Codable {
    case notSent, unconfirmed, handedOff, outbox, sent

    var title: String {
        switch self {
        case .sent: localized("Отправлен", "Sent")
        case .notSent: localized("Не отправлен", "Not sent")
        case .unconfirmed: localized("Нет подтверждения", "Unconfirmed")
        case .outbox: localized("В очереди", "Queued")
        case .handedOff: localized("Отправка", "Sending")
        }
    }
}

// Read only the machine-readable parts of an RFC 3464 report. Free text,
// localized subjects and the sender's display name cannot establish a failure.
struct MailDeliveryNotice {
    let originalID: String
    let recipient: String
    let state: MailDeliveryReport.State

    static func parse(_ source: String) -> [Self] {
        let raw = source.replacingOccurrences(of: "\r\n", with: "\n")
        func split(_ part: String) -> (String, String)? {
            guard let gap = part.range(of: "\n\n") else { return nil }
            return (String(part[..<gap.lowerBound]), String(part[gap.upperBound...]))
        }
        func field(_ name: String, in headers: String) -> String? {
            let unfolded = headers.replacingOccurrences(of: #"\n[ \t]+"#, with: " ", options: .regularExpression)
            let values = unfolded.split(separator: "\n").filter { $0.lowercased().hasPrefix(name + ":") }
            guard values.count == 1 else { return nil }
            return values[0].dropFirst(name.count + 1).trimmingCharacters(in: .whitespaces)
        }
        guard let (headers, body) = split(raw), let type = field("content-type", in: headers),
              type.lowercased().hasPrefix("multipart/report;"),
              type.range(of: #"(?i);\s*report-type\s*=\s*"?delivery-status"?\s*(;|$)"#, options: .regularExpression) != nil,
              let boundary = type.components(separatedBy: ";").dropFirst().compactMap({ parameter -> String? in
                  let pair = parameter.split(separator: "=", maxSplits: 1)
                  guard pair.count == 2, pair[0].trimmingCharacters(in: .whitespaces).lowercased() == "boundary" else { return nil }
                  return pair[1].trimmingCharacters(in: CharacterSet(charactersIn: " \t\""))
              }).first, !boundary.isEmpty, boundary.count <= 70 else { return [] }
        let parts = ("\n" + body).components(separatedBy: "\n--" + boundary)
        guard parts.count == 5, parts[1...3].allSatisfy({ $0.hasPrefix("\n") }), parts[4].hasPrefix("--"), let (statusHeader, status) = split(parts[2]),
              field("content-type", in: statusHeader)?.lowercased().components(separatedBy: ";").first == "message/delivery-status",
              let (originalHeader, original) = split(parts[3]),
              let partType = field("content-type", in: originalHeader)?.lowercased().components(separatedBy: ";").first,
              ["message/rfc822", "text/rfc822-headers"].contains(partType),
              let id = field("message-id", in: split(original)?.0 ?? original),
              let reporting = status.components(separatedBy: "\n\n").first,
              field("reporting-mta", in: reporting) != nil,
              let originalID = messageID(id) else { return [] }
        return status.components(separatedBy: "\n\n").dropFirst().compactMap { block in
            guard let target = field("final-recipient", in: block),
                  let separator = target.firstIndex(of: ";"),
                  target[..<separator].trimmingCharacters(in: .whitespaces).lowercased() == "rfc822",
                  let action = field("action", in: block)?.lowercased(),
                  let code = field("status", in: block) else { return nil }
            let address = target[target.index(after: separator)...].trimmingCharacters(in: .whitespaces)
            guard KindleReader.accepts(address) else { return nil }
            let failed = action == "failed" && code.range(of: #"^5\.\d{1,3}\.\d{1,3}$"#, options: .regularExpression) != nil
            let delivered = action == "delivered" && code.range(of: #"^2\.\d{1,3}\.\d{1,3}$"#, options: .regularExpression) != nil
            return Self(originalID: originalID, recipient: address, state: failed ? .rejected : (delivered ? .sent : .conflict))
        }
    }

    static func messageID(_ raw: String) -> String? {
        var id = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if id.hasPrefix("<"), id.hasSuffix(">") { id = String(id.dropFirst().dropLast()) }
        return id.range(of: #"^[^<>\s@]+@[^<>\s@]+$"#, options: .regularExpression) == nil ? nil : id
    }

    static func resolve(_ state: MailDeliveryReport.State, for tracking: MailTracking, notices: [Self]) -> MailDeliveryReport.State {
        guard state != .rejected, let id = tracking.messageID else { return state }
        let matches = notices.filter { $0.originalID == id && $0.recipient.caseInsensitiveCompare(tracking.recipient) == .orderedSame }
        if matches.contains(where: { $0.state == .rejected }) { return .rejected }
        guard !matches.isEmpty else { return state }
        return state == .copy && matches.allSatisfy { $0.state == .sent } ? .sent : .conflict
    }
}
