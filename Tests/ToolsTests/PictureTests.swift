import Foundation
import Testing
import AudiobookCore
import PlatformTools

@Suite struct PicturesWithFFmpeg {
    let pictures = FFmpegPictures()

    static func picture(_ name: String, size: String, colour: String = "0x336699", extra: [String] = []) async throws -> Data {
        let url = MadeAudio.folder.appendingPathComponent("\(UUID().uuidString)-\(name)")
        try await MadeAudio.make(["-f", "lavfi", "-i", "color=c=\(colour):s=\(size)", "-frames:v", "1", "-update", "1"] + extra + [url.path])
        return try Data(contentsOf: url)
    }

    /// The JPEG with a note in it (EXIF) that it is to be shown turned a quarter clockwise.
    static func turned(_ jpeg: Data) -> Data {
        var exif = Data("Exif\0\0".utf8)
        exif.append(contentsOf: [0x49, 0x49, 0x2A, 0x00, 0x08, 0, 0, 0, 0x01, 0x00,
                                 0x12, 0x01, 0x03, 0x00, 0x01, 0, 0, 0, 0x06, 0x00, 0, 0, 0, 0, 0, 0])
        var out = Data(jpeg.prefix(2))
        out.append(contentsOf: [0xFF, 0xE1, UInt8((exif.count + 2) >> 8), UInt8((exif.count + 2) & 0xFF)])
        out.append(exif)
        out.append(jpeg.dropFirst(2))
        return out
    }

    /// The colour of the picture's top left pixel.
    static func corner(of data: Data) async throws -> [UInt8] {
        let result = try await ToolRunner.run(try MadeAudio.ffmpeg(),
            ["-v", "error", "-i", "pipe:0", "-frames:v", "1", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], input: data)
        return Array(result.output.prefix(3))
    }

    @Test func aLargeJPEGIsFittedToItsLimit() async throws {
        let big = try await Self.picture("big.jpg", size: "2400x1200")
        let prepared = try #require(pictures.prepared(big, longestSide: 1500))
        #expect(prepared.width == 1500 && prepared.height == 750 && prepared.fileExtension == "jpg")
        #expect(prepared.data.prefix(2) == Data([0xFF, 0xD8]) && prepared.data.count < big.count * 2)
        let again = try #require(pictures.prepared(prepared.data, longestSide: 1500))
        #expect(again.data == prepared.data, "a picture that fits is not compressed again")
    }

    @Test func aSmallJPEGComesBackUntouched() async throws {
        let small = try await Self.picture("small.jpg", size: "600x400")
        let prepared = try #require(pictures.prepared(small, longestSide: 1500))
        #expect(prepared.data == small && prepared.width == 600 && prepared.height == 400 && prepared.fileExtension == "jpg")
        #expect(pictures.prepared(small, longestSide: 0)?.data == small, "0 keeps pictures as they come")
    }

    @Test func aPNGWithTransparencyStaysPNG() async throws {
        let clear = try await Self.picture("clear.png", size: "800x800", colour: "red@0.5", extra: ["-pix_fmt", "rgba"])
        let prepared = try #require(pictures.prepared(clear, longestSide: 400))
        #expect(prepared.fileExtension == "png" && prepared.width == 400 && prepared.height == 400)
        #expect(prepared.data.prefix(4) == Data([0x89, 0x50, 0x4E, 0x47]))
        let solid = try await Self.picture("solid.png", size: "800x800")
        #expect(pictures.prepared(solid, longestSide: 400)?.fileExtension == "jpg", "a PNG without transparency becomes JPEG when made smaller")
        #expect(pictures.prepared(solid, longestSide: 0)?.fileExtension == "png", "and stays as it is when it fits")
    }

    @Test func aTurnedPictureIsMadeUpright() async throws {
        let turned = Self.turned(try await Self.picture("wide.jpg", size: "600x300"))
        let prepared = try #require(pictures.prepared(turned, longestSide: 1500))
        #expect(prepared.width == 300 && prepared.height == 600, "got \(prepared.width)×\(prepared.height)")
        let file = MadeAudio.folder.appendingPathComponent("turned-\(UUID().uuidString).jpg")
        try turned.write(to: file)
        let size = try #require(pictures.size(ofPictureAt: file))
        #expect(size.width == 300 && size.height == 600)
    }

    @Test func squareJPEGIsSideBySideWithTheBackgroundColour() async throws {
        let file = MadeAudio.folder.appendingPathComponent("wide-\(UUID().uuidString).jpg")
        try (try await Self.picture("wide.jpg", size: "600x300", colour: "white")).write(to: file)
        let square = try #require(pictures.squareJPEG(ofPictureAt: file, side: 500, backgroundHex: "#204080", quality: 0.9))
        let shape = try #require(pictures.prepared(square, longestSide: 0))
        #expect(shape.width == 500 && shape.height == 500)
        let corner = try await Self.corner(of: square)
        #expect(abs(Int(corner[0]) - 0x20) < 12 && abs(Int(corner[1]) - 0x40) < 12 && abs(Int(corner[2]) - 0x80) < 12, "got \(corner)")
    }

    @Test func aPictureBecomesAJPEGAtItsFullSize() async throws {
        let png = try await Self.picture("solid.png", size: "320x200")
        let jpeg = try #require(pictures.jpeg(png, quality: 0.8))
        let shape = try #require(pictures.prepared(jpeg, longestSide: 0))
        #expect(shape.fileExtension == "jpg" && shape.width == 320 && shape.height == 200)
    }

    @Test func damagedPicturesAreTurnedDownNotCrashedOn() async throws {
        // A JPEG whose EXIF block says it is shorter than its own heading.
        var short = Data([0xFF, 0xD8, 0xFF, 0xE1, 0x00, 0x02])
        short.append(Data("Exif\0\0".utf8))
        short.append(Data(repeating: 0, count: 40))
        #expect(pictures.prepared(short, longestSide: 1500) == nil)
        // Segments with a length of nothing, which would never end.
        #expect(pictures.prepared(Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x00, 0xFF, 0xE0, 0x00, 0x00]), longestSide: 1500) == nil)
        // A frame header and a PNG that say they are nothing wide.
        let flat = Data([0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0x11, 0x08, 0x00, 0x10, 0x00, 0x00, 0x03, 0x01, 0x11, 0x00, 0x02, 0x11, 0x01, 0x03, 0x11, 0x01])
        #expect(pictures.prepared(flat, longestSide: 1500) == nil && pictures.jpeg(flat, quality: 0.8) == nil)
        var png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13])
        png.append(Data("IHDR".utf8))
        png.append(Data([0, 0, 0, 0, 0, 0, 0, 0, 8, 6, 0, 0, 0, 0, 0, 0, 0]))
        // A chunk that says it is four thousand million bytes long.
        png.append(Data([0xFF, 0xFF, 0xFF, 0xFF]))
        png.append(Data("junk".utf8))
        let file = MadeAudio.folder.appendingPathComponent("flat-\(UUID().uuidString).png")
        try png.write(to: file)
        #expect(pictures.prepared(png, longestSide: 1500) == nil && pictures.size(ofPictureAt: file) == nil)
        #expect(pictures.squareJPEG(ofPictureAt: file, side: 500, backgroundHex: "#FFFFFF", quality: 0.9) == nil)
    }

    @Test func somethingThatIsNotAPictureNeverReachesFFmpegsOtherReaders() async throws {
        // A playlist that names a file on this machine: FFmpeg left to guess would open it.
        let secret = MadeAudio.folder.appendingPathComponent("secret-\(UUID().uuidString).wav")
        try await MadeAudio.make(["-f", "lavfi", "-i", "color=c=red:s=64x64", "-frames:v", "1", "-update", "1", secret.deletingPathExtension().appendingPathExtension("png").path])
        let playlist = Data("ffconcat version 1.0\nfile '\(secret.deletingPathExtension().appendingPathExtension("png").path)'\n".utf8)
        #expect(pictures.prepared(playlist, longestSide: 100) == nil)
        #expect(pictures.jpeg(playlist, quality: 0.8) == nil)
        let m3u = Data("#EXTM3U\n#EXT-X-TARGETDURATION:1\n#EXTINF:1,\nfile://\(secret.deletingPathExtension().appendingPathExtension("png").path)\n#EXT-X-ENDLIST\n".utf8)
        #expect(pictures.prepared(m3u, longestSide: 100) == nil)
        // Other real picture kinds still work.
        let gif = try await Self.picture("small.gif", size: "64x48")
        // A GIF may have see-through parts, and FFmpeg can't say whether this one does: it is kept as PNG.
        #expect(pictures.prepared(gif, longestSide: 0)?.fileExtension == "png")
        let bmp = try await Self.picture("small.bmp", size: "64x48")
        let prepared = try #require(pictures.prepared(bmp, longestSide: 32))
        #expect(prepared.width == 32 && prepared.height == 24)
    }

    @Test func noPictureGivesNil() {
        #expect(pictures.prepared(Data("not a picture".utf8), longestSide: 1500) == nil)
        #expect(pictures.jpeg(Data(), quality: 0.8) == nil)
        #expect(pictures.size(ofPictureAt: URL(fileURLWithPath: "/nowhere/picture.jpg")) == nil)
        #expect(pictures.squareJPEG(ofPictureAt: URL(fileURLWithPath: "/nowhere/picture.jpg"), side: 500, backgroundHex: "#FFFFFF", quality: 0.9) == nil)
    }
}
