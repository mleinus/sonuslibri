import Foundation
import AudiobookCore

/// A book whose discs are ripped in another computer's drive (a SonusLibri server) and kept
/// in this library (#204): after each disc this library takes the server's book as it is, with
/// its details, chapters and discs, bringing over the files it doesn't have yet. Once the
/// server has every disc and isn't asking for more, the book is taken off the server.
package enum RemoteCopy {
    /// The server's book as this library keeps it: the files where `stored` says (names in
    /// the staging Imported folder, or where this library filed them), this library's id,
    /// folder, cover and chapter pictures when it has the book already. Nothing of making it
    /// comes along: it hasn't been made here. No path of the server's is kept: a file's
    /// original goes, and a file `stored` doesn't name keeps only its bare name, which can
    /// name nothing outside the staging folder.
    package static func local(_ server: Book, existing: Book?, stored: [UUID: String], cover: String?) -> Book {
        var book = server
        book.id = existing?.id ?? UUID()
        book.folderName = existing?.folderName
        book.coverArtName = cover
        book.lastCreated = nil
        book.createdFiles = nil
        book.createdAs = nil
        let art = Dictionary((existing?.chapters ?? []).map { ($0.id, $0.artName) }, uniquingKeysWith: { first, _ in first })
        for c in book.chapters.indices {
            book.chapters[c].artName = art[book.chapters[c].id] ?? nil
            for f in book.chapters[c].files.indices {
                let file = book.chapters[c].files[f]
                book.chapters[c].files[f].storedName = stored[file.id] ?? safeName(file)
                book.chapters[c].files[f].originalPath = nil
            }
        }
        return book
    }

    /// A server file's name as this library may use it: its last part, made safe.
    static func safeName(_ file: AudioFile) -> String {
        AudiobookFiles.safeFileName(URL(fileURLWithPath: file.storedName).lastPathComponent)
    }

    /// Whether the server is done with the book: every disc of a known count is in (or the
    /// count isn't known), and it isn't asking for more discs of it.
    package static func isComplete(_ server: Book, askingForMore: Bool) -> Bool {
        !askingForMore && (server.discCount == nil || server.missingDiscs.isEmpty)
    }
}

extension LibraryEngine {
    /// Takes the server's book into this library, as `RemoteCopy.local` says, and returns its
    /// id here. `audio` brings one of the server's files to a place in the staging Imported
    /// folder; files this library has already are kept. `cover` brings the cover, asked for
    /// only while the book has none here. One Undo step, and none when nothing changed. Nothing
    /// is taken when a file can't be brought over, and what was brought for it is removed.
    package func takeRemoteBook(_ server: Book, existing localID: UUID?,
                                audio: (AudioFile, URL) async throws -> Void,
                                cover: () async throws -> Data?) async throws -> UUID {
        let local = localID.flatMap { id in data.books.first { $0.id == id } }
        var stored: [UUID: String] = [:]
        for file in local?.chapters.flatMap(\.files) ?? [] { stored[file.id] = file.storedName }
        var brought: [URL] = []
        do {
            for file in server.chapters.flatMap(\.files) where stored[file.id] == nil {
                let url = Library.unique(in: importedFolder, preferred: RemoteCopy.safeName(file))
                try await audio(file, url)
                brought.append(url)
                stored[file.id] = url.lastPathComponent
            }
        } catch {
            for url in brought { try? FileManager.default.removeItem(at: url) }
            throw error
        }
        var coverName = local?.coverArtName
        if coverName == nil, server.coverArtName != nil, let picture = try? await cover() { coverName = storeImage(picture) }
        let copy = RemoteCopy.local(server, existing: local, stored: stored, cover: coverName)
        guard copy != local else { return copy.id }
        edit { library in
            if let i = library.bookIndex(of: copy.id) { library.books[i] = copy } else { library.books.append(copy) }
        }
        return copy.id
    }
}
