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
