import Foundation

enum KindleSelection {
    static let supportedFormats = ["EPUB", "PDF", "DOC", "DOCX", "TXT", "RTF", "HTML", "HTM",
                                   "JPEG", "JPG", "PNG", "GIF", "BMP"]
    static let maxMegabytes = 18
    static let maxAttachments = 25
    private static let maxBytes = maxMegabytes * 1_000_000

    struct Plan {
        let batches: [[URL]]
        // Optional explanation in Finder. Only batches determine whether sending is allowed.
        let problem: String?
        private(set) var unsupportedFiles: [URL] = []

        // Finder must have offered splitting before we can create multiple emails.
        func canSend(allowSplit: Bool) -> Bool {
            !batches.isEmpty && (allowSplit || batches.count == 1)
        }
    }

    static func plan(for urls: [URL]) -> Plan {
        guard !urls.isEmpty else { return Plan(batches: [], problem: nil) }

        // A folder without a supported suffix is still a folder, not a file format error.
        let unsupported = urls.filter { !supportedFormats.contains($0.pathExtension.uppercased()) }
        if !unsupported.isEmpty {
            let reason = unsupported.allSatisfy { regularFileSize($0) != nil }
                ? localized("неверный формат файлов", "invalid file format") : nil
            return Plan(batches: [], problem: reason, unsupportedFiles: unsupported)
        }

        var batches: [[URL]] = []
        var batch: [URL] = []
        var batchBytes = 0
        for url in urls {
            guard let size = regularFileSize(url) else {
                return Plan(batches: [], problem: nil)
            }
            guard size <= maxBytes else {
                return Plan(batches: [], problem: localized("файл больше \(maxMegabytes) МБ", "file larger than \(maxMegabytes) MB"))
            }
            if batch.count == maxAttachments || batchBytes + size > maxBytes {
                batches.append(batch)
                batch = []
                batchBytes = 0
            }
            batch.append(url)
            batchBytes += size
        }
        batches.append(batch)

        return Plan(batches: batches, problem: nil)
    }

    // Read fresh metadata in Finder and again in the host, without following links.
    private static func regularFileSize(_ url: URL) -> Int? {
        var metadata = stat()
        guard url.isFileURL,
              url.withUnsafeFileSystemRepresentation({ path in
                  guard let path else { return false }
                  return lstat(path, &metadata) == 0
              }),
              metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_size > 0 else { return nil }
        return Int(metadata.st_size)
    }
}

// Shared by Finder and the host. A retry is safe only before any handoff
// or after a definite rejection of the first message.
struct SendNotice {
    enum Reason { case failed, filesChanged, permission, unknown, selectionTooLarge, readerUnavailable }
    let title: String
    let details: String

    init(_ reason: Reason, accepted: Int = 0, total: Int = 1) {
        if accepted > 0 {
            title = localized("«Почта» приняла \(accepted) из \(total) писем", "Mail accepted \(accepted) of \(total) emails")
            details = localized(
                "Проверь папки «Исходящие» и «Отправленные», чтобы не отправить книги дважды.",
                "Check Outbox and Sent in Mail to avoid sending the books twice.")
            return
        }

        switch reason {
        case .readerUnavailable:
            title = localized("Читалка недоступна", "Kindle unavailable")
            details = localized("Проверь адрес Kindle в настройках приложения.", "Check the Kindle address in the app settings.")
        case .unknown:
            title = localized("Не удалось подтвердить отправку", "Couldn’t confirm sending")
            details = localized("Проверь папку «Отправленные» в «Почте».", "Check the Sent mailbox in Mail.")
        case .permission, .failed, .filesChanged, .selectionTooLarge:
            title = localized("Не удалось отправить книги", "Couldn’t send books")
            if reason == .permission {
                details = localized(
                    "Разреши «Отправить в Kindle» управлять Почтой в «Системные настройки → Конфиденциальность и безопасность → Автоматизация».",
                    "Allow Send to Kindle to control Mail in System Settings → Privacy & Security → Automation.")
            } else {
                details = localized("Попробуй отправить ещё раз.", "Try sending again.")
            }
        }
    }
}
