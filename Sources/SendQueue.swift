import Foundation

/// Freeze the selected device at enqueue time. Recheck it after Mail starts and
/// before every batch so a changed preference cannot redirect the remaining files.
struct SendQueue {
    struct Entry {
        let selection: FinderRequest.Selection
        let reader: KindleReader?
        fileprivate let key: Key

        func matches(_ readers: KindleReaders) -> Bool {
            guard let reader else { return false }
            return readers.destination(for: selection.readerID) == reader
        }
    }

    fileprivate struct Key: Hashable {
        let files: Set<URL>
        let id: UUID?
    }

    private var pending: [Entry] = []
    private var recent: [Key: ContinuousClock.Instant] = [:]
    var first: Entry? { pending.first }

    mutating func enqueue(_ selection: FinderRequest.Selection, readers: KindleReaders,
                          now: ContinuousClock.Instant = .now) -> Bool {
        var files = Set<URL>()
        let urls = selection.urls.filter { files.insert($0).inserted }
        let selection = FinderRequest.Selection(urls: urls, readerID: selection.readerID, split: selection.split)
        guard !selection.urls.isEmpty else { return false }
        let reader = readers.destination(for: selection.readerID)
        let key = Key(files: files, id: selection.readerID ?? reader?.id)
        recent = recent.filter { $0.value > now }
        guard recent[key] == nil, !pending.contains(where: { $0.key == key }) else { return false }
        pending.append(Entry(selection: selection, reader: reader, key: key))
        return true
    }

    mutating func complete(accepted: Bool, now: ContinuousClock.Instant = .now) {
        let entry = pending.removeFirst()
        if accepted { recent[entry.key] = now + .seconds(5) }
    }
}
