import Foundation
import Testing
import AudiobookCore
import PlatformTools

@Suite struct ProbingWithFFprobe {
    @Test func anMP3WithID3Tags() async throws {
        let probed = try await FFmpegProbe.probe(try await MadeAudio.file("tagged.mp3"))
        #expect(probed.title == "Ensimmäinen luku")
        #expect(probed.formatID == AudioFormat.mp3 && probed.channels == 2 && probed.sampleRate == 44_100)
        #expect(abs(probed.duration - 3) < 0.1 && abs(probed.bitRate - 96_000) < 8_000)
        let tags = probed.tags
        #expect(tags.album == "Tähtien äänet" && tags.artist == "Kirjailija Ääkkönen" && tags.albumArtist == "Lukija Öhman")
        #expect(tags.composer == "Säveltäjä" && tags.year == 2019 && tags.copyright == "© 2019 Kustantaja")
        #expect(tags.genres == BookTags.usefulGenres("Audiobook; Fantasy"))
        #expect(tags.series == "Tähtisarja" && tags.seriesPart == "2" && tags.seriesTotal == "5")
        #expect(tags.language == "fi")
        #expect(probed.artwork == nil && probed.chapters.isEmpty)
    }

    @Test func anM4BWithChaptersCoverAndITunesTags() async throws {
        let probed = try await FFmpegProbe.probe(try await MadeAudio.file("book.m4b"))
        #expect(probed.title == "Tähtien äänet" && probed.formatID == AudioFormat.aac)
        #expect(probed.channels == 1 && probed.sampleRate == 22_050 && probed.formatDescriptionCount == 1)
        #expect(abs(probed.duration - 12) < 0.1 && probed.bitRate > 20_000)
        #expect(probed.chapters.map(\.title) == ["Ensimmäinen luku", "Toinen luku", "Chapter 3"])
        #expect(probed.chapters.map(\.start) == [0, 4, 9.5])
        #expect(probed.chapters.map { ($0.duration * 1000).rounded() } == [4000, 5500, 2500])
        let cover = try #require(probed.artwork)
        #expect(cover == (try Data(contentsOf: try await MadeAudio.file("cover.jpg"))), "the cover is the picture's own bytes")
        let tags = probed.tags
        #expect(tags.album == "Tähtien äänet" && tags.artist == "Kirjailija Ääkkönen" && tags.albumArtist == "Lukija Öhman")
        #expect(tags.description == "Pitkä kuvaus, jossa on = ja ; merkkejä", "the long description wins over the short")
        #expect(tags.year == 2021 && tags.copyright == "© 2021 Kustantaja" && tags.genres == ["Fantasy"])
        #expect(tags.series == "Tähtisarja" && tags.seriesPart == "3", "a grouping like “Series, Book 3” names the series")
        #expect(tags.language == "fi", "the audio track's language is the book's when no tag says")
    }

    @Test func alacAndFlacAndWavFormats() async throws {
        #expect(try await FFmpegProbe.probe(try await MadeAudio.file("lossless.m4a")).formatID == AudioFormat.appleLossless)
        #expect(try await FFmpegProbe.probe(try await MadeAudio.file("lossless.flac")).formatID == AudioFormat.flac)
        let wav = try await FFmpegProbe.probe(try await MadeAudio.file("plain.wav"))
        #expect(wav.formatID == AudioFormat.linearPCM && wav.channels == 2 && wav.title == nil && wav.tags.isEmpty)
    }

    @Test func durationAloneIsExact() async throws {
        #expect(abs(try await FFmpegProbe.duration(of: try await MadeAudio.file("plain.wav")) - 2.5) < 0.001)
    }

    @Test func aFileCutShortThrowsCannotReadWithItsName() async throws {
        let file = try await MadeAudio.file("cut-short.m4a")
        do {
            _ = try await FFmpegProbe.probe(file)
            Issue.record("a file cut short was read")
        } catch let WriterError.cannotRead(message) {
            #expect(message.contains("cut-short.m4a"), "got \(message)")
        }
        await #expect(throws: WriterError.self) { _ = try await FFmpegProbe.duration(of: file) }
    }

    @Test func aFileThatIsNoAudioThrows() async throws {
        let file = try await MadeAudio.file("notes.txt")
        await #expect(throws: (any Error).self) { _ = try await FFmpegProbe.probe(file) }
        await #expect(throws: (any Error).self) {
            _ = try await FFmpegProbe.probe(URL(fileURLWithPath: "/nowhere/at-all.mp3"))
        }
    }

    @Test func audioIsKnownByItsExtension() {
        #expect(FFmpegProbe.readsAudio(extension: "opus") && FFmpegProbe.readsAudio(extension: "WMA") && !FFmpegProbe.readsAudio(extension: "txt"))
    }
}
