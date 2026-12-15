import Foundation

struct KindleReader: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var address: String

    static func trimAddress(_ address: String) -> String {
        let padding = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{200B}\u{FEFF}"))
        return address.trimmingCharacters(in: padding)
    }

    static func accepts(_ address: String) -> Bool {
        let format = #"\A[^\s@,;<>.]+(?:\.[^\s@,;<>.]+)*@(?:free\.)?kindle\.com\z"#
        return address.range(of: format, options: [.regularExpression, .caseInsensitive]) != nil
    }
}

struct KindleReaders: Codable {
    var devices: [KindleReader]
    var defaultID: UUID?

    var defaultReader: KindleReader? {
        devices.first { $0.id == defaultID } ?? devices.first
    }

    func destination(for id: UUID?) -> KindleReader? {
        // A missing or ambiguous saved ID must never redirect a send to another device.
        guard let target = id ?? defaultID ?? devices.first?.id,
              let index = devices.firstIndex(where: { $0.id == target }),
              !devices.dropFirst(index + 1).contains(where: { $0.id == target }) else { return nil }
        let reader = devices[index]
        guard KindleReader.accepts(reader.address) else { return nil }
        return reader
    }

    mutating func selectAddress(_ address: String) {
        if let reader = devices.first(where: { $0.address.caseInsensitiveCompare(address) == .orderedSame }) {
            defaultID = reader.id
        } else {
            let reader = KindleReader(name: address, address: address)
            devices.append(reader)
            defaultID = reader.id
        }
    }

    mutating func removeAddress(_ address: String) {
        devices.removeAll { $0.address.caseInsensitiveCompare(address) == .orderedSame }
        defaultID = defaultReader?.id
    }

    static let directory: URL = {
        let home = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        return URL(fileURLWithPath: home, isDirectory: true)
            .appendingPathComponent("Library/Application Support/local.sendtokindle", isDirectory: true)
    }()
    private static let file = directory.appendingPathComponent("readers.json")

    static func load(from url: URL = file, legacyAddress: String? = nil) throws -> Self {
        do {
            return try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
        } catch CocoaError.fileReadNoSuchFile {
            // Only installations predating readers.json may use the old preference.
            guard let address = legacyAddress, KindleReader.accepts(address) else {
                return Self(devices: [])
            }
            let reader = KindleReader(id: UUID(uuidString: "B340F908-ECF3-47D8-BFC9-DBB2E4C9CAAC")!,
                                      name: "Kindle", address: address)
            return Self(devices: [reader], defaultID: reader.id)
        }
    }

    func save() throws {
        try FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: Self.file, options: .atomic)
    }
}
