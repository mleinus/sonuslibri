#if canImport(SonusLibriServer)
import Foundation
import Testing
import HTTPTypes
import HummingbirdTesting
import AudiobookCore
import AudiobookEngine
import SonusLibriServer

@MainActor @Suite struct MediaThroughTheAPI {
    @Test func aRangeOfAPlayableFileIsSentAsItIs() async throws {
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("Soitettava", to: engine)
            let file = try #require(engine.data.books.first { $0.id == id }?.chapters.first?.files.first)
            let whole = try Data(contentsOf: engine.audioURL(file))
            #expect(whole.count > 20)

            let all = try await client.ask(.get, "/api/files/\(file.id)/audio")
            #expect(all.status == .ok && Data(buffer: all.body) == whole)
            #expect(all.headers[.acceptRanges] == "bytes" && all.headers[.contentType] == "audio/mpeg" && all.headers[.contentLength] == String(whole.count))

            let part = try await client.ask(.get, "/api/files/\(file.id)/audio", range: "bytes=4-9")
            #expect(part.status == .partialContent && Data(buffer: part.body) == whole[4...9])
            #expect(part.headers[.contentRange] == "bytes 4-9/\(whole.count)" && part.headers[.contentLength] == "6")
            let rest = try await client.ask(.get, "/api/files/\(file.id)/audio", range: "bytes=10-")
            #expect(rest.status == .partialContent && Data(buffer: rest.body) == whole[10...])
            let end = try await client.ask(.get, "/api/files/\(file.id)/audio", range: "bytes=-5")
            #expect(end.status == .partialContent && Data(buffer: end.body) == whole.suffix(5))
            let long = try await client.ask(.get, "/api/files/\(file.id)/audio", range: "bytes=4-999999")
            #expect(long.status == .partialContent && Data(buffer: long.body) == whole[4...], "an end past the file's is the file's end")

            let past = try await client.ask(.get, "/api/files/\(file.id)/audio", range: "bytes=\(whole.count)-")
            #expect(past.status == .rangeNotSatisfiable && past.headers[.contentRange] == "bytes */\(whole.count)")
            let odd = try await client.ask(.get, "/api/files/\(file.id)/audio", range: "pages=1-2")
            #expect(odd.status == .ok, "a range that isn't of bytes is not a range")
            let none = try await client.ask(.get, "/api/files/\(UUID())/audio")
            let wrong = try await client.ask(.get, "/api/files/kirja/audio")
            #expect(none.status == .notFound && wrong.status == .badRequest)
        }
    }

    @Test func aMadeAudiobookIsSentTheSameWay() async throws {
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("Valmis kuunneltavaksi", to: engine)
            let before = try await client.ask(.get, "/api/books/\(id)/created/0")
            #expect(before.status == .notFound && !before.words.isEmpty)
            engine.createAudiobooks([id])
            #expect(await FakePlatform.wait { engine.activity == nil && engine.data.books.first { $0.id == id }?.createdState == .upToDate })
            let made = try #require(engine.data.books.first { $0.id == id }?.createdFiles?.first)
            let whole = try Data(contentsOf: URL(fileURLWithPath: made))
            let all = try await client.ask(.get, "/api/books/\(id)/created/0")
            #expect(all.status == .ok && Data(buffer: all.body) == whole && all.headers[.acceptRanges] == "bytes")
            let second = try await client.ask(.get, "/api/books/\(id)/created/1")
            #expect(second.status == .notFound)
        }
    }

    @Test func aCoverUploadedIsTheBooksCover() async throws {
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("Kansikuva", to: engine)
            let none = try await client.ask(.get, "/api/books/\(id)/cover")
            #expect(none.status == .notFound)
            let picture = Data("a picture, as far as the stand-in picture tools can tell".utf8)
            let put = try await client.ask(.put, "/api/books/\(id)/cover", bytes: picture)
            #expect(put.status == .ok && put.json["revision"] as? Int != nil, "\(put.words)")
            let name = try #require(engine.data.books.first { $0.id == id }?.coverArtName)

            let cover = try await client.ask(.get, "/api/books/\(id)/cover")
            #expect(cover.status == .ok && Data(buffer: cover.body) == picture && cover.headers[.contentType] == "image/jpeg")
            let tag = try #require(cover.headers[.eTag])
            let again = try await client.ask(.get, "/api/books/\(id)/cover", ifNoneMatch: tag)
            #expect(again.status == .notModified && again.body.readableBytes == 0)
            // A picture still waiting in the working folder goes by its name; once the library has
            // put it in the book's folder it is the book's cover only (asked for by the book).
            if !name.contains("/"), engine.data.books.first(where: { $0.id == id })?.coverArtName == name {
                let byName = try await client.ask(.get, "/api/images/\(name)?size=300")
                let moved = engine.data.books.first { $0.id == id }?.coverArtName != name
                #expect(moved || (byName.status == .ok && Data(buffer: byName.body) == picture))
            }
            for path in ["/api/images/..%2F..%2Fbook.json", "/api/images/%2Fetc%2Fpasswd", "/api/images/eiole.jpg"] {
                let answer = try await client.ask(.get, path)
                #expect(answer.status == .notFound || answer.status == .forbidden, "\(path): \(answer.status)")
            }

            _ = try await client.ask(.post, "/api/undo")
            #expect(engine.data.books.first { $0.id == id }?.coverArtName == nil, "one step back, as on the Mac")
            _ = try await client.ask(.post, "/api/redo")
            let gone = try await client.ask(.delete, "/api/books/\(id)/cover")
            #expect(gone.status == .ok && engine.data.books.first { $0.id == id }?.coverArtName == nil)
        }
    }

    @Test func aChapterGetsAPictureOfItsOwn() async throws {
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("Lukukuvat", to: engine)
            _ = try await TestServer.addBook("Toinen kirja valittuna", to: engine)
            let chapter = try #require(engine.data.books.first { $0.id == id }?.chapters.last)
            let put = try await client.ask(.put, "/api/chapters/\(chapter.id)/picture", bytes: Data("a chapter's picture".utf8))
            #expect(put.status == .ok, "\(put.words)")
            // Asked for by the chapter: wherever the library keeps the picture by now.
            let shown = try await client.ask(.get, "/api/chapters/\(chapter.id)/picture")
            #expect(shown.status == .ok && Data(buffer: shown.body) == Data("a chapter's picture".utf8))
            let plain = try await client.ask(.get, "/api/chapters/\(try #require(engine.data.books.first { $0.id == id }?.chapters.first).id)/picture")
            #expect(plain.status == .notFound, "a chapter with no picture")
            let gone = try await client.ask(.delete, "/api/chapters/\(chapter.id)/picture")
            #expect(gone.status == .ok && engine.data.books.first { $0.id == id }?.chapters.last?.artName == nil)
            let lost = try await client.ask(.put, "/api/chapters/\(UUID())/picture", bytes: Data("x".utf8))
            #expect(lost.status == .notFound)
        }
    }

    @Test func whatIsNoPictureIsRefusedInWordsAndTheCoverKept() async throws {
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("Säilyvä kansi", to: engine)
            _ = try await client.ask(.put, "/api/books/\(id)/cover", bytes: Data("the cover to keep".utf8))
            let kept = try #require(engine.data.books.first { $0.id == id }?.coverArtName)
            // The stand-in picture tools read anything but nothing at all as a picture.
            let empty = try await client.ask(.put, "/api/books/\(id)/cover", bytes: Data())
            #expect(empty.status == .badRequest && !empty.words.isEmpty)
            #expect(engine.data.books.first { $0.id == id }?.coverArtName == kept)
        }
    }
}
#endif
