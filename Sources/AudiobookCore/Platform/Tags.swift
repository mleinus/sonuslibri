import Foundation

/// One iTunes-style tag of an MPEG-4 file, written by the platform's audio engine. Core decides
/// what a book's files are tagged with; the engine only stores it.
package struct Tag: Hashable, Sendable {
    package enum Key: Hashable, Sendable {
        /// A four-character iTunes atom ("©nam", "trkn", "covr", "stik").
        case atom(String)
        /// A free-form tag in the com.apple.iTunes space ("LANGUAGE", "SERIES").
        case freeform(String)
    }

    package enum Value: Hashable, Sendable {
        case text(String)
        case jpeg(Data)
        case int8(Int8)
        case int16(Int16)
        /// Raw bytes, such as the track and disc number boxes.
        case bytes(Data)
    }

    package var key: Key
    package var value: Value

    package init(_ key: Key, _ value: Value) {
        self.key = key
        self.value = value
    }
}

/// The iTunes atoms the app writes, by the names AVFoundation gives them (its
/// `AVMetadataKey.iTunesMetadataKey…` values, where "@" stands for "©"), so files come out as they
/// always have. The movement (series) atoms are given with "©", as they always were. Another
/// platform's engine maps these names to its own.
package enum TagAtom {
    package static let songName = "@nam"
    package static let album = "@alb"
    package static let artist = "@ART"
    package static let albumArtist = "aART"
    package static let composer = "@wrt"
    package static let genre = "@gen"
    package static let releaseDate = "@day"
    package static let copyright = "cprt"
    package static let encodedBy = "@enc"
    package static let encodingTool = "@too"
    package static let description = "@des"
    package static let longDescription = "ldes"
    package static let lyrics = "@lyr"
    package static let comment = "@cmt"
    package static let grouping = "grup"
    package static let coverArt = "covr"
    package static let trackNumber = "trkn"
    package static let discNumber = "disk"
    package static let mediaKind = "stik"
    package static let movementName = "\u{00A9}mvn"
    package static let movementNumber = "\u{00A9}mvi"
    package static let movementCount = "\u{00A9}mvc"
}
