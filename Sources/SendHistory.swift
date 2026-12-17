import Foundation

// Retain the archive format for compatibility tests only. Not linked into the app.
struct KindleSendHistory: Codable {
    typealias Status = MailDeliveryStatus

    struct Entry: Codable {
        let date: Date
        let filenames: [String]
        let recipient: String?
        let subject: String?
        var status: Status
        var messageID: String? = nil
    }

    // Presentation only. Keep the existing flat archive and original dates intact.
    enum Row {
        case day(Date)
        case delivery(Entry, filename: String)
    }

    static let fileLimit = 100

    // Entries are newest first. A partial batch keeps its original order and tracking data.
    private static func recentFiles(_ entries: [Entry]) -> [Entry] {
        var remaining = fileLimit
        var result: [Entry] = []
        for entry in entries {
            guard remaining > 0 else { break }
            guard !entry.filenames.isEmpty else { continue }
            if entry.filenames.count > remaining {
                result.append(Entry(date: entry.date, filenames: Array(entry.filenames.prefix(remaining)),
                                    recipient: entry.recipient, subject: entry.subject, status: entry.status, messageID: entry.messageID))
                break
            }
            result.append(entry)
            remaining -= entry.filenames.count
        }
        return result
    }

    static func rows(for entries: [Entry], calendar: Calendar = .autoupdatingCurrent) -> [Row] {
        var rows: [Row] = []
        var previousDay: Date?
        for entry in recentFiles(entries.sorted(by: { $0.date > $1.date })) {
            let day = calendar.startOfDay(for: entry.date)
            if day != previousDay {
                rows.append(.day(day))
                previousDay = day
            }
            for filename in entry.filenames {
                rows.append(.delivery(entry, filename: filename))
            }
        }
        return rows
    }

    private(set) var entries: [Entry] = []
    // Old archives used "sent" for a folder match, without a delivery receipt.
    private var receiptBased: Bool? = true

    init() {}

    init(from decoder: Decoder) throws {
        let data = try decoder.container(keyedBy: CodingKeys.self)
        entries = try data.decode([Entry].self, forKey: .entries)
        let verified = try data.decodeIfPresent(Bool.self, forKey: .receiptBased) == true
        for i in entries.indices {
            if (!verified && entries[i].status == .sent) || entries[i].status == .handedOff {
                entries[i].status = .unconfirmed
            }
        }
    }

    mutating func add(_ files: [URL], to recipient: String?, status: Status, subject: String? = nil, date: Date = .now) {
        guard !files.isEmpty else { return }
        let entry = Entry(date: date, filenames: files.map(\.lastPathComponent), recipient: recipient,
                          subject: subject, status: status)
        entries = Self.recentFiles([entry] + entries.sorted(by: { $0.date > $1.date }))
    }

    var tracked: [MailTracking] {
        let subjects = entries.compactMap(\.subject)
        let counts = Dictionary(grouping: subjects, by: { $0 })
        return entries.compactMap { entry in
            guard entry.status != .notSent, let subject = entry.subject, counts[subject]?.count == 1,
                  let recipient = entry.recipient else { return nil }
            let item = MailTracking(recipient: recipient, subject: subject, messageID: entry.messageID)
            return item.isValid ? item : nil
        }
    }

    mutating func record(_ states: [MailDeliveryReport.State], tracking: [MailTracking]) -> Bool {
        var ids: [String: String] = [:]
        for item in tracking { ids[item.subject] = item.messageID }
        return record(states, for: tracking.map(\.subject), identifiers: ids)
    }

    mutating func record(_ states: [MailDeliveryReport.State], for subjects: [String],
                         identifiers: [String: String] = [:]) -> Bool {
        guard states.count == subjects.count, Set(subjects).count == subjects.count else { return false }
        let bySubject = Dictionary(uniqueKeysWithValues: zip(subjects, states))
        var changed = false
        for index in entries.indices {
            guard entries[index].status != .notSent, let subject = entries[index].subject,
                  let state = bySubject[subject] else { continue }
            let status: Status
            switch state {
            case .rejected: status = .notSent
            case .sent: status = .sent
            case .outbox: status = .outbox
            case .conflict: status = .unconfirmed
            case .copy, .pending:
                // A missing copy cannot revoke a previously matched delivery receipt.
                if entries[index].status == .sent || entries[index].status == .handedOff { continue }
                status = .unconfirmed
            }
            if entries[index].status != status {
                entries[index].status = status
                changed = true
            }
        }
        for index in entries.indices where entries[index].messageID == nil {
            if let subject = entries[index].subject, bySubject[subject] != nil, let id = identifiers[subject] {
                entries[index].messageID = id
                changed = true
            }
        }
        return changed
    }


    mutating func finishChecking(_ subjects: [String]) -> Bool {
        let checked = Set(subjects)
        var changed = false
        for index in entries.indices where entries[index].status == .handedOff {
            guard let subject = entries[index].subject, checked.contains(subject) else { continue }
            entries[index].status = .unconfirmed
            changed = true
        }
        return changed
    }
}

// Legacy history compatibility only.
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
    var isSent: Bool {
        expected > 0 && states.count == expected && states.allSatisfy { $0 == .copy || $0 == .sent }
    }
    var canCloseMail: Bool { hasStableCopies && isSent }
    var finished: Bool { hasRejection || canCloseMail }

    func visibleResult(partialFailure: Bool) -> MailDeliveryStatus? {
        if hasRejection { return .notSent }
        return canCloseMail && !partialFailure ? .sent : nil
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
