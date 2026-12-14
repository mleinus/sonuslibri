import Foundation

/// What a book was when its audiobook was created, in two parts: its audio (which files, cut
/// where, written how) and its details (tags, cover, chapter names and marks). When only the
/// details changed since, the files can be updated without writing the audio again (#12).
package struct CreatedKey: Codable, Hashable, Sendable {
    package var audio: String
    package var details: String

    package init(audio: String, details: String) {
        self.audio = audio
        self.details = details
    }
}

/// How a book stands against the audiobook made of it.
package enum CreatedState: Equatable, Sendable {
    case notCreated
    /// Created, and nothing changed since (or created before this was kept).
    case upToDate
    /// Only the details changed: the files can be updated in place.
    case detailsChanged
    /// The audio changed (files added or taken out, cut elsewhere, other quality): made again.
    case audioChanged

    /// What a card, a row and the panel all say of a book that changed after it was made:
    /// what changed, and since when. `ownFile` is a book that is its own audiobook, which
    /// was marked complete rather than made. Nil for a book that didn't change.
    package func changedLine(kind: String, ownFile: Bool) -> String? {
        let since = ownFile ? "it was marked complete" : "the \(kind) was made"
        switch self {
        case .detailsChanged: return "Details changed since \(since)"
        case .audioChanged: return "Audio changed since \(since)"
        case .notCreated, .upToDate: return nil
        }
    }
}

extension Book {
    /// `CreatedState.changedLine` for this book.
    package var changedLine: String? {
        createdState.changedLine(kind: audiobookOptions.format.fileExtension.uppercased(), ownFile: OriginalFiles.isAlreadyM4B(self))
    }
}

extension Book {
    /// The book as it is now, to compare with `createdAs`.
    package var createdKey: CreatedKey { Self.createdKey(of: self, parts: plannedParts) }

    package static func createdKey(of book: Book, parts: [PartPlan]) -> CreatedKey {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        func json<T: Encodable>(_ value: T) -> String { (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? "" }
        func time(_ seconds: Double) -> String { String(format: "%.3f", seconds) }

        let options = book.audiobookOptions
        var audio = ["\(options.format)", json(options.audio)]
        // Only when on, so books made before levelling existed still count as up to date.
        if options.levels { audio.append("level \(Loudness.target) \(Loudness.ceiling)") }
        for part in parts {
            audio.append("part")
            audio += part.segments.map { "\($0.file.storedName)|\(time($0.start))|\(time($0.duration))" }
        }
        // Where a detail came from, and the ISBNs, aren't written into the files.
        var metadata = book.metadata
        metadata.detailSources = nil
        metadata.isbns = nil
        var details = [json(metadata), book.coverArtName ?? "", "\(options.partStyle)"]
        for part in parts {
            details.append("part")
            details += part.chapters.map { "\($0.title)|\(time($0.start))|\(time($0.duration))|\($0.artName ?? "")" }
        }
        return CreatedKey(audio: fingerprint(audio.joined(separator: "\n")), details: fingerprint(details.joined(separator: "\n")))
    }

    /// FNV-1a: the same text gives the same key on every run and platform (Swift's own hashing
    /// is seeded anew each run).
    private static func fingerprint(_ text: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return String(hash, radix: 16)
    }

    /// This book after its files or pictures were moved (into its folder, or with it), `before`
    /// the same book as it was: where they are kept is not part of what was made, so each half
    /// of the book that matched its audiobook still does, and one that didn't still doesn't.
    package func keepingCreatedState(of before: Book) -> Book {
        guard let was = before.createdAs, lastCreated != nil else { return self }
        let then = before.createdKey, now = createdKey
        guard then != now else { return self }
        var book = self
        book.createdAs = CreatedKey(audio: was.audio == then.audio ? now.audio : (was.audio == now.audio ? "moved" : was.audio),
                                    details: was.details == then.details ? now.details : (was.details == now.details ? "moved" : was.details))
        return book
    }

    package var createdState: CreatedState {
        guard lastCreated != nil else { return .notCreated }
        guard let was = createdAs else { return .upToDate }
        let now = createdKey
        if now.audio != was.audio { return .audioChanged }
        return now.details == was.details ? .upToDate : .detailsChanged
    }
}
