import Foundation
import Synchronization
import Testing
import AudiobookCore
import PlatformTools

@Suite struct WritingWithFFmpeg {
    let engine = FFmpegAudioEngine()

    /// A writer fits its settings to whatever engine the test run has installed (the engine
    /// tests install a stand-in), so every job here uses the one quality all of them offer.
    init() { if !Platform.isInstalled { Platform.install(audio: FFmpegAudioEngine()) } }

    static func settings(channels: Int = 1, sampleRate: Double = 44_100) -> AudioSettings {
        AudioSettings(preset: .custom, encoder: .aac, dataRate: 64_000, channels: channels, sampleRate: sampleRate)
    }

    /// A new, empty folder and the book's place in it: what is left in the folder afterwards
    /// is all the writer left behind.
    static func place() throws -> (folder: URL, book: URL) {
        let folder = MadeAudio.folder.appendingPathComponent("written-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return (folder, folder.appendingPathComponent("Tähtien äänet; osa #1 = 'alku'.m4b"))
    }

    static func left(in folder: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
    }

    static func whole(_ name: String) async throws -> WriterSegment {
        let url = try await MadeAudio.file(name)
        return WriterSegment(url: url, start: 0, duration: try await FFmpegProbe.duration(of: url))
    }

    /// The loudest sample in a stretch of a file.
    static func peak(_ url: URL, from start: Double, seconds: Double) async throws -> Float {
        var peak: Float = 0
        try await FFmpegSound().read(url, from: start, seconds: seconds, sampleRate: 44_100, channels: 1) { block in
            for sample in block { peak = max(peak, abs(sample)) }
        }
        return peak
    }

    static func packetSizes(_ url: URL) async throws -> [Int] {
        let result = try await ToolRunner.run(try Tools.require("ffprobe", settings: MemorySettings()),
            ["-v", "error", "-select_streams", "a:0", "-show_entries", "packet=size", "-of", "csv=p=0", url.path])
        return String(decoding: result.output, as: UTF8.self).split(whereSeparator: \.isNewline).compactMap { Int($0.trimmingCharacters(in: [","])) }
    }

    @Test func segmentsAreJoinedWithTheirTrimsAndGain() async throws {
        let a = try await Self.whole("tone-a.wav"), c = try await Self.whole("tone-c.wav")
        // Half the level is 6.02 dB down.
        let b = WriterSegment(url: try await MadeAudio.file("tone-b.wav"), start: 1.0, duration: 2.0, gain: -6.0206)
        let place = try Self.place()
        try await engine.write(AudioWriter(segments: [a, b, c], settings: Self.settings(), passthrough: false), to: place.book)
        let made = try await engine.probe(place.book)
        #expect(abs(made.duration - 5.5) < 0.03, "2 + 2 + 1.5 seconds, got \(made.duration)")
        #expect(made.formatID == AudioFormat.aac && made.channels == 1 && made.sampleRate == 44_100)
        let first = try await Self.peak(place.book, from: 0.5, seconds: 1), middle = try await Self.peak(place.book, from: 2.5, seconds: 1)
        let last = try await Self.peak(place.book, from: 4.3, seconds: 1)
        #expect(abs(middle / first - 0.5) < 0.08, "the middle part is at half the level: \(first) then \(middle)")
        #expect(abs(last / first - 1) < 0.12)
        #expect(Self.left(in: place.folder) == [place.book.lastPathComponent])
    }

    @Test func chaptersKeepTheirExactTimes() async throws {
        let chapters = [
            WriterChapter(title: "Alku", start: 0, duration: 12.345),
            WriterChapter(title: "Keskikohta; a=b #2 \\ \"pitkä\"", start: 12.345, duration: 3660 - 12.345),
            WriterChapter(title: "Loppu — 日本語", start: 3660, duration: 40)
        ]
        let place = try Self.place()
        try await engine.write(AudioWriter(segments: [try await Self.whole("hour.flac")], chapters: chapters,
                                           settings: Self.settings(sampleRate: 22_050), passthrough: false), to: place.book)
        let made = try await engine.probe(place.book)
        #expect(abs(made.duration - 3700) < 0.05)
        #expect(made.chapters.map(\.title) == chapters.map(\.title))
        for (read, written) in zip(made.chapters, chapters) {
            #expect(abs(read.start - written.start) < 0.0015, "\(written.title) starts at \(read.start)")
        }
    }

    @Test func tagsCoverAndLanguageAreTheJobs() async throws {
        let cover = try Data(contentsOf: try await MadeAudio.file("cover.jpg"))
        let tags: [BookTag] = [
            BookTag(.atom(TagAtom.songName), .text("Tähtien äänet")),
            BookTag(.atom(TagAtom.albumArtist), .text("Lukija \"Öhman\"")),
            BookTag(.atom(TagAtom.longDescription), .text("Ensimmäinen rivi; a=b\n#toinen rivi\\")),
            BookTag(.atom(TagAtom.coverArt), .jpeg(cover)),
            BookTag(.atom(TagAtom.mediaKind), .int8(2)),
            BookTag(.freeform("SERIES"), .text("Tähtisarja"))
        ]
        let place = try Self.place()
        try await engine.write(AudioWriter(segments: [try await Self.whole("tone-a.wav")],
                                           chapters: [WriterChapter(title: "Yksi", start: 0, duration: 2)], metadata: tags,
                                           settings: Self.settings(), passthrough: false, language: "fi"), to: place.book)
        #expect(try MP4Editor.tags(in: place.book).map(\.value) == tags.map(\.value), "the tags are the job's and nothing else")
        let made = try await engine.probe(place.book)
        #expect(made.title == "Tähtien äänet" && made.artwork == cover && made.tags.series == "Tähtisarja" && made.tags.language == "fi")
    }

    @Test func passthroughCopiesAACWithoutReencoding() async throws {
        let a = try await Self.whole("a.m4a"), b = try await Self.whole("b.m4a"), c = try await Self.whole("c.m4a")
        let place = try Self.place()
        try await engine.write(AudioWriter(segments: [a, b, c], chapters: [WriterChapter(title: "Yksi", start: 0, duration: 5),
                                                                          WriterChapter(title: "Kaksi", start: 5, duration: 10)],
                                           settings: Self.settings(), passthrough: true, language: "fi"), to: place.book)
        let made = try await engine.probe(place.book)
        #expect(made.formatID == AudioFormat.aac && abs(made.duration - 15) < 0.03, "got \(made.duration)")
        #expect(made.chapters.map(\.start) == [0, 5])
        // The very packets of the sources, but for the encoder's run-in at the two joins.
        let sizes = try await Self.packetSizes(place.book)
        let first = try await Self.packetSizes(a.url), second = try await Self.packetSizes(b.url), third = try await Self.packetSizes(c.url)
        #expect(sizes == first + second.dropFirst() + third.dropFirst())
        // The tones are where the sources' were.
        #expect(try await Self.peak(place.book, from: 7, seconds: 1) > 0.1)

        // A book split inside a file keeps the stretch asked for, to within a packet or two.
        let part = try Self.place()
        try await engine.write(AudioWriter(segments: [WriterSegment(url: b.url, start: 1.0, duration: 2.0), c],
                                           settings: Self.settings(), passthrough: true), to: part.book)
        let split = try await engine.probe(part.book)
        #expect(abs(split.duration - 7) < 0.06, "got \(split.duration)")
        #expect(Self.left(in: part.folder) == [part.book.lastPathComponent])
    }

    @Test func aFileNameCannotAddLinesToTheListOfFilesToJoin() async throws {
        // A name with a line break and a quote in it, as a file system allows.
        let a = try await Self.whole("a.m4a")
        let folder = try Self.place().folder
        let odd = folder.appendingPathComponent("osa 1'\nfile 'hostname'\n# .m4a")
        try FileManager.default.copyItem(at: a.url, to: odd)
        let place = try Self.place()
        try await engine.write(AudioWriter(segments: [a, WriterSegment(url: odd, start: 0, duration: a.duration)],
                                           settings: Self.settings(), passthrough: true), to: place.book)
        #expect(abs(try await engine.probe(place.book).duration - 10) < 0.03)
    }

    @Test func losslessIsALACAndDecodesToTheSameSamples() async throws {
        let source = try await Self.whole("plain.wav")
        let place = try Self.place()
        try await engine.write(AudioWriter(segments: [source], settings: Self.settings(channels: 2), passthrough: false, lossless: true), to: place.book)
        let made = try await engine.probe(place.book)
        #expect(made.formatID == AudioFormat.appleLossless && made.channels == 2)
        var before = Data(), after = Data()
        try await FFmpegSound().readCDAudio(source.url) { before.append($0) }
        try await FFmpegSound().readCDAudio(place.book) { after.append($0) }
        #expect(before == after && !before.isEmpty)
    }

    @Test func bitRatesListAACAndHideHEWithoutFdk() async throws {
        let rates = engine.encodableBitRates(format: AudioFormat.aac, sampleRate: 44_100, channels: 1)
        #expect(rates.contains(64_000) && rates == rates.sorted() && rates.count > 5)
        #expect(engine.encodableBitRates(format: AudioFormat.aac, sampleRate: 44_100, channels: 2).contains(128_000))
        #expect(engine.encodableBitRates(format: AudioFormat.mp3, sampleRate: 44_100, channels: 2).isEmpty)
        let hasFdk = await Tools.encoders(of: try MadeAudio.ffmpeg()).contains("libfdk_aac")
        #expect(engine.encodableBitRates(format: AudioFormat.heAAC, sampleRate: 44_100, channels: 1).isEmpty == !hasFdk)
    }

    @Test func heAACBecomesAACOfTheSameQualityWithoutItsEncoder() {
        let small = AudioSettings(preset: .monoSmall, encoder: .heAAC, dataRate: 32_000, channels: 1, sampleRate: 44_100)
        let plain: Set<String> = ["aac", "alac"], fraunhofer: Set<String> = ["aac", "alac", "libfdk_aac"]
        let made = MadeSound.made(small, encoders: plain)
        #expect(made.encoder == .aac && made.dataRate == 64_000 && made.channels == 1 && made.sampleRate == 44_100, "twice the bits say as much without HE-AAC's trick")
        #expect(MadeSound.note(for: small, encoders: plain)?.contains("HE-AAC") == true && MadeSound.note(for: small, encoders: plain)?.contains("64 kbps") == true)
        #expect(MadeSound.made(small, encoders: fraunhofer) == small && MadeSound.note(for: small, encoders: fraunhofer) == nil)
        var stereo = small
        (stereo.channels, stereo.dataRate) = (2, 48_000)
        #expect(MadeSound.made(stereo, encoders: plain).dataRate == 96_000)
        var most = small
        most.dataRate = 80_000
        #expect(MadeSound.made(most, encoders: plain).dataRate == 160_000)
        // AAC as it is, and an FFmpeg that makes no AAC at all, are left for the writer to say.
        let aac = Self.settings()
        #expect(MadeSound.made(aac, encoders: plain) == aac && MadeSound.note(for: aac, encoders: plain) == nil)
        #expect(MadeSound.made(small, encoders: ["alac"]) == small)
    }

    @Test func aBookSetToHEAACIsMadeWhateverTheEncoders() async throws {
        let hasFdk = await Tools.encoders(of: try MadeAudio.ffmpeg()).contains("libfdk_aac")
        var settings = Self.settings()
        (settings.encoder, settings.dataRate) = (.heAAC, 32_000)
        let place = try Self.place()
        let job = AudioWriter(segments: [try await Self.whole("tone-a.wav")], settings: settings, passthrough: false)
        try await engine.write(job, to: place.book)
        let made = try await engine.probe(place.book)
        #expect(abs(made.duration - 2) < 0.1 && made.channels == 1)
        // With Fraunhofer's encoder it is HE-AAC; without, plain AAC (at twice the bits: the
        // check above; a plain tone takes so few that the file's own rate says nothing).
        #expect(hasFdk ? [AudioFormat.heAAC, AudioFormat.heAACv2].contains(made.formatID) : made.formatID == AudioFormat.aac, "format \(made.formatID)")
        #expect(Self.left(in: place.folder) == [place.book.lastPathComponent])
    }

    @Test func progressRisesToOne() async throws {
        let seen = Mutex<[Double]>([])
        let place = try Self.place()
        try await engine.write(AudioWriter(segments: [try await Self.whole("ten-minutes.flac")], settings: Self.settings(sampleRate: 22_050), passthrough: false,
                                           progress: { value in seen.withLock { $0.append(value) } }), to: place.book)
        let values = seen.withLock { $0 }
        #expect(values.last == 1 && values.count >= 3, "got \(values.count) reports")
        #expect(values == values.sorted() && values.allSatisfy { (0...1).contains($0) })
        #expect(values.contains { $0 > 0.05 && $0 < 0.95 }, "it is reported on the way, not only at the end")
    }

    @Test func cancelStopsAndLeavesNoFile() async throws {
        let cancel = CancelFlag()
        let asked = Mutex<Date?>(nil)
        let place = try Self.place()
        let job = AudioWriter(segments: [try await Self.whole("hour.flac")], settings: Self.settings(channels: 2), passthrough: false,
                              cancel: cancel, progress: { value in
                                  guard value > 0.02 else { return }
                                  asked.withLock { if $0 == nil { $0 = Date() } }
                                  cancel.set()
                              })
        do {
            try await engine.write(job, to: place.book)
            Issue.record("the writing went on to its end")
        } catch WriterError.canceled {
        }
        let since = try #require(asked.withLock { $0 })
        #expect(Date().timeIntervalSince(since) < 10, "both FFmpegs are gone soon after the asking")
        #expect(Self.left(in: place.folder).isEmpty, "left: \(Self.left(in: place.folder))")
    }

    @Test func aDamagedSourceThrowsAndLeavesNoFile() async throws {
        let good = try await Self.whole("tone-a.wav")
        let bad = WriterSegment(url: try await MadeAudio.file("cut-short.m4a"), start: 0, duration: 2.5)
        for passthrough in [false, true] {
            let place = try Self.place()
            do {
                try await engine.write(AudioWriter(segments: passthrough ? [bad] : [good, bad, good], settings: Self.settings(), passthrough: passthrough), to: place.book)
                Issue.record("a file with half of it missing was written into a book")
            } catch let WriterError.cannotRead(message) {
                #expect(message.contains("cut-short.m4a") && message.contains("damaged"), "got \(message)")
            }
            #expect(Self.left(in: place.folder).isEmpty, "left: \(Self.left(in: place.folder))")
        }
        // A file that isn't there at all.
        let place = try Self.place()
        let gone = WriterSegment(url: place.folder.appendingPathComponent("gone.mp3"), start: 0, duration: 3)
        do {
            try await engine.write(AudioWriter(segments: [good, gone], settings: Self.settings(), passthrough: false), to: place.book)
            Issue.record("a missing file was written into a book")
        } catch let WriterError.cannotRead(message) {
            #expect(message.contains("gone.mp3"), "got \(message)")
        }
        #expect(Self.left(in: place.folder).isEmpty)
    }

    @Test func threeThousandSegments() async throws {
        // Fifty milliseconds at a time, from a file with an awkward name.
        let source = MadeAudio.folder.appendingPathComponent("Luku 1: \"alku\" [2019], 100% 'outoa'; a=b #1.wav")
        if !FileManager.default.fileExists(atPath: source.path) {
            try? FileManager.default.copyItem(at: try await MadeAudio.file("tone-b.wav"), to: source)
        }
        let segments = (0..<3000).map { WriterSegment(url: source, start: Double($0 % 70) * 0.05, duration: 0.05) }
        let place = try Self.place()
        try await engine.write(AudioWriter(segments: segments, chapters: [WriterChapter(title: "Kaikki", start: 0, duration: 150)],
                                           settings: Self.settings(), passthrough: false), to: place.book)
        let made = try await engine.probe(place.book)
        #expect(abs(made.duration - 150) < 0.1, "3000 pieces of 0.05 s, got \(made.duration)")
        #expect(try await Self.peak(place.book, from: 100, seconds: 1) > 0.1)
    }
}
