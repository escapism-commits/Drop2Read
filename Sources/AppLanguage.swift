import Foundation

enum AppLanguage: String, CaseIterable {
    case russian = "ru"
    case english = "en"

    // Each process loads its own copy. Finder refreshes it when building a menu.
    static var current: AppLanguage = .russian

    var checkUpdatesCommand: String { text("Проверить обновления…", "Check for Updates…") }
    var automaticUpdatesCommand: String { text("Проверять обновления автоматически", "Automatically Check for Updates") }
    var finderCommand: String { text("Отправить в Kindle", "Send to Kindle") }
    var name: String { self == .russian ? "Русский" : "English" }
    var locale: Locale { Locale(identifier: self == .russian ? "ru_RU" : "en_US") }

    func text(_ russian: String, _ english: String) -> String {
        self == .russian ? russian : english
    }

    static func load(in directory: URL = KindleReaders.directory) -> AppLanguage {
        guard let value = try? String(contentsOf: directory.appendingPathComponent("language"), encoding: .utf8)
        else { return .russian }
        return AppLanguage(rawValue: value) ?? .russian
    }

    func save(in directory: URL = KindleReaders.directory) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try rawValue.write(to: directory.appendingPathComponent("language"), atomically: true, encoding: .utf8)
    }
}

func localized(_ russian: String, _ english: String) -> String {
    AppLanguage.current.text(russian, english)
}
