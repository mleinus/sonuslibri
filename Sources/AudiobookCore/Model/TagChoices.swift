import Foundation

/// The tag a name (author, narrator) is written to.
package enum TagSlot: String, StoredChoice {
    case albumArtist = "album-artist"
    case artist
    case composer

    package static let earlierNumbers: [Int: TagSlot] = [0: .albumArtist, 1: .artist, 2: .composer]
    package static let unknown = TagSlot.artist
    package init(from decoder: Decoder) throws { self = try Self.read(from: decoder) }

    package var title: String {
        switch self {
        case .albumArtist: return "Album Artist"
        case .artist: return "Artist"
        case .composer: return "Composer"
        }
    }

    package var atom: String {
        switch self {
        case .albumArtist: return TagAtom.albumArtist
        case .artist: return TagAtom.artist
        case .composer: return TagAtom.composer
        }
    }
}

/// How files of One File per Chapter are named: after their chapter (the default), or the book's title and
/// the part's number.
package enum PerChapterPartNames: String, StoredChoice {
    case chapterName = "chapter"
    case titleAndNumber = "title-and-number"

    package static let earlierNumbers: [Int: PerChapterPartNames] = [1: .chapterName, 0: .titleAndNumber]
    package static let unknown = PerChapterPartNames.chapterName
    package init(from decoder: Decoder) throws { self = try Self.read(from: decoder) }

    package var title: String { self == .chapterName ? "Chapter Name" : "Book Title and Number" }
}
