import AppKit

enum FinderRequest {
    static let settingsURL = URL(string: "drop2read://settings")!
    static let legacySettingsURL = URL(string: "send-to-kindle://settings")!

    struct Selection {
        let urls: [URL]
        var readerID: UUID?
        var split = false
    }

    private struct Payload: Codable {
        let paths: [String]
        let readerID: UUID?
        let split: Bool
    }
    private static let suffix = "kindle-request"
    enum WriteError: Error { case selectionTooLarge }
    private static let maximumLength = 100_000

    private static var defaultDirectory: URL {
        // Foundation reports the container as home inside the Finder extension.
        let home = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        return URL(fileURLWithPath: home, isDirectory: true)
            .appendingPathComponent("Library/Caches/local.sendtokindle.requests", isDirectory: true)
    }

    static func prepareDirectory(in directory: URL = defaultDirectory) throws {
        try FileManager().createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
    }

    struct ReadResult {
        var selections: [Selection] = []
        var failed = false
        var missing = false
    }

    static func readSelections(_ urls: [URL], in directory: URL = defaultDirectory) -> ReadResult {
        var result = ReadResult()
        for url in urls {
            do {
                result.selections.append(try consume(url, in: directory))
            } catch {
                result.failed = true
                if !FileManager.default.fileExists(atPath: url.path) { result.missing = true }
            }
        }
        return result
    }

    // Only prune old request files created by this app, never links or unrelated files.
    static func pruneExpired(in directory: URL = defaultDirectory) {
        guard let urls = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return }
        let cutoff = time(nil) - 86400
        for url in urls {
            let request = url.pathExtension == "processing" ? url.deletingPathExtension() : url
            var info = stat()
            guard request.pathExtension == suffix,
                  UUID(uuidString: request.deletingPathExtension().lastPathComponent) != nil,
                  lstat(url.path, &info) == 0, info.st_uid == getuid(),
                  info.st_mode & S_IFMT == S_IFREG, info.st_mtimespec.tv_sec < cutoff else { continue }
            try? FileManager.default.removeItem(at: url)
        }
    }

    static func write(_ selection: Selection, in directory: URL = defaultDirectory) throws -> URL {
        try prepareDirectory(in: directory)
        let url = directory.appendingPathComponent(UUID().uuidString).appendingPathExtension(suffix)
        let payload = Payload(paths: selection.urls.map(\.path), readerID: selection.readerID, split: selection.split)
        let data = try JSONEncoder().encode(payload)
        guard data.count <= maximumLength else { throw WriteError.selectionTooLarge }
        try data.write(to: url, options: .atomic)
        return url
    }

    static func consume(_ url: URL, in directory: URL = defaultDirectory) throws -> Selection {
        let parent = url.deletingLastPathComponent().resolvingSymlinksInPath()
        var metadata = stat()
        let now = time(nil)
        guard parent.path == directory.resolvingSymlinksInPath().path,
              url.pathExtension == suffix,
              UUID(uuidString: url.deletingPathExtension().lastPathComponent) != nil,
              lstat(url.path, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_uid == getuid(),
              metadata.st_size > 0,
              metadata.st_size <= maximumLength,
              (now - 120...now).contains(metadata.st_mtimespec.tv_sec) else {
            throw CocoaError(.fileReadNoPermission)
        }

        let processingURL = url.appendingPathExtension("processing")
        let files = FileManager()
        try files.moveItem(at: url, to: processingURL)
        defer { try? files.removeItem(at: processingURL) }
        let data = try Data(contentsOf: processingURL)
        if let payload = try? JSONDecoder().decode(Payload.self, from: data) {
            return Selection(urls: payload.paths.map { URL(fileURLWithPath: $0) }, readerID: payload.readerID, split: payload.split)
        }
        let paths = try JSONDecoder().decode([String].self, from: data)
        return Selection(urls: paths.map { URL(fileURLWithPath: $0) })
    }
}

struct FinderSendCommand {
    let title: String
    let selection: FinderRequest.Selection
    let isEnabled: Bool

    init(urls: [URL]) {
        let plan = KindleSelection.plan(for: urls)
        let count = plan.batches.count
        isEnabled = count > 0
        selection = FinderRequest.Selection(urls: urls, split: count > 1)
        let action = AppLanguage.current.finderCommand
        if let reason = plan.problem {
            title = "\(action) (\(reason))"
        } else if count > 1 {
            title = "\(action) (\(count) \(Self.emailNoun(for: count)))"
        } else {
            title = action
        }
    }

    func makeMenu(target: AnyObject, send: Selector, selectionTag: Int) -> NSMenu {
        let menu = NSMenu()
        guard !selection.urls.isEmpty else { return menu }
        menu.autoenablesItems = false

        let sendItem = NSMenuItem(title: title, action: send, keyEquivalent: "")
        sendItem.target = target
        sendItem.isEnabled = isEnabled
        // Finder copies the item and preserves its tag, but drops representedObject.
        sendItem.tag = selectionTag
        menu.addItem(sendItem)

        return menu
    }

    private static func emailNoun(for count: Int) -> String {
        if AppLanguage.current == .english { return count == 1 ? "email" : "emails" }
        if (11...14).contains(count % 100) { return "писем" }
        switch count % 10 {
        case 1: return "письмо"
        case 2...4: return "письма"
        default: return "писем"
        }
    }
}

struct FinderMenuSelections {
    private var nextTag = 1
    private var selections: [Int: FinderRequest.Selection] = [:]

    mutating func beginMenu() {
        selections.removeAll()
    }

    mutating func add(_ selection: FinderRequest.Selection) -> Int {
        let tag = nextTag
        nextTag += 1
        selections[tag] = selection
        return tag
    }

    func selection(for tag: Int) -> FinderRequest.Selection? {
        selections[tag]
    }
}

extension KindleGlyph {
    static var toolbarImage: NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 20), flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            defer { context.restoreGState() }
            let scale = (rect.height - 2) / bounds.height
            context.translateBy(x: rect.midX, y: rect.midY)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -bounds.midX, y: -bounds.midY)
            context.setFillColor(NSColor.black.cgColor)
            draw(in: context)
            return true
        }
        image.isTemplate = true
        return image
    }
}
