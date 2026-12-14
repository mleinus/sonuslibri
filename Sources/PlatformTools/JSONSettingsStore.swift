import Foundation
import Synchronization
import AudiobookCore

/// One stored value, as the settings file holds it.
private enum StoredValue: Codable, Sendable {
    case text(String), flag(Bool), whole(Int), decimal(Double), bytes(Data), list([String]), table([String: String])

    /// The key a file's JSON object carries when it stands for bytes (base64).
    private static let bytesKey = "$data"

    init?(_ value: Any) {
        switch value {
        case let v as String: self = .text(v)
        case let v as Bool: self = .flag(v)
        case let v as Int: self = .whole(v)
        case let v as Double: self = .decimal(v)
        case let v as Data: self = .bytes(v)
        case let v as [String]: self = .list(v)
        case let v as [String: String]: self = .table(v)
        default: return nil
        }
    }

    var value: Any {
        switch self {
        case .text(let v): return v
        case .flag(let v): return v
        case .whole(let v): return v
        case .decimal(let v): return v
        case .bytes(let v): return v
        case .list(let v): return v
        case .table(let v): return v
        }
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let v = try? c.decode(Bool.self) { self = .flag(v) }
        else if let v = try? c.decode(Int.self) { self = .whole(v) }
        else if let v = try? c.decode(Double.self) { self = .decimal(v) }
        else if let v = try? c.decode(String.self) { self = .text(v) }
        else if let v = try? c.decode([String].self) { self = .list(v) }
        else {
            let table = try c.decode([String: String].self)
            if table.count == 1, let coded = table[Self.bytesKey], let bytes = Data(base64Encoded: coded) {
                self = .bytes(bytes)
            } else {
                self = .table(table)
            }
        }
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .text(let v): try c.encode(v)
        case .flag(let v): try c.encode(v)
        case .whole(let v): try c.encode(v)
        case .decimal(let v): try c.encode(v)
        case .bytes(let v): try c.encode([Self.bytesKey: v.base64EncodedString()])
        case .list(let v): try c.encode(v)
        case .table(let v): try c.encode(v)
        }
    }
}

/// Settings in one JSON file, for systems without a preferences store. Every change is
/// written at once, the whole file swapped in one step, so a crash or a power cut leaves
/// either the old file or the new one.
package final class JSONSettingsStore: SettingsStore {
    private let file: URL
    private let values: Mutex<[String: StoredValue]>

    /// Opens the file, or starts empty when there is none. A file that can't be read as
    /// settings is kept beside it as `<name>.damaged` and the store starts empty, so a
    /// broken file never stops the program and nothing a person wrote is thrown away.
    package init(file: URL) {
        self.file = file
        var read: [String: StoredValue] = [:]
        if let data = try? Data(contentsOf: file) {
            if let decoded = try? JSONDecoder().decode([String: StoredValue].self, from: data) {
                read = decoded
            } else {
                let kept = file.appendingPathExtension("damaged")
                try? FileManager.default.removeItem(at: kept)
                try? FileManager.default.moveItem(at: file, to: kept)
            }
        }
        values = Mutex(read)
    }

    package func object(forKey key: String) -> Any? { values.withLock { $0[key]?.value } }

    package func set(_ value: Any?, forKey key: String) {
        values.withLock { stored in
            // A value of a kind settings don't hold removes the key, as nil does.
            stored[key] = value.flatMap(StoredValue.init)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            guard let data = try? encoder.encode(stored) else { return }
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
    }
}
