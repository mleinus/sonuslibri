import Foundation
import AudiobookCore

/// Pictures through FFmpeg: it resizes and re-encodes; what kind a picture is, its size and
/// which way up it goes are read here from its first bytes, so a picture that needs nothing
/// done never leaves the program.
package struct FFmpegPictures: PictureTools {
    package init() {}

    /// What a picture's own bytes say of it.
    struct Shape {
        enum Kind { case jpeg, png, other }
        var kind: Kind
        /// As stored, before turning.
        var width: Int
        var height: Int
        /// EXIF's orientation, 1…8 (1: as stored).
        var orientation = 1
        var transparent = false
        /// FFmpeg's reader for a picture that is neither JPEG nor PNG.
        var reader = ""

        var turnsSideways: Bool { orientation >= 5 }
        var upright: (width: Int, height: Int) { turnsSideways ? (height, width) : (width, height) }
    }

    package func prepared(_ data: Data, longestSide limit: Int) -> PreparedPicture? {
        guard let shape = Self.shape(of: data) else { return nil }
        let longest = max(shape.width, shape.height)
        guard longest > 0 else { return nil }
        let fits = limit <= 0 || longest <= limit
        if fits, shape.orientation == 1, shape.kind != .other {
            return PreparedPicture(data: data, fileExtension: shape.kind == .png ? "png" : "jpg", width: shape.width, height: shape.height)
        }
        let (w, h) = Self.fitted(shape.upright, longest: fits ? longest : limit)
        guard let made = Self.convert(data, shape: shape, filters: ["scale=\(w):\(h):flags=lanczos"],
                                      png: shape.transparent, quality: AudiobookFiles.keptPictureQuality) else { return nil }
        return PreparedPicture(data: made, fileExtension: shape.transparent ? "png" : "jpg", width: w, height: h)
    }

    package func jpeg(_ data: Data, quality: Double) -> Data? {
        guard var shape = Self.shape(of: data) else { return nil }
        // At its full size and as stored: the Mac doesn't turn it here either.
        shape.orientation = 1
        return Self.convert(data, shape: shape, filters: [], png: false, quality: quality)
    }

    package func size(ofPictureAt url: URL) -> (width: Int, height: Int)? {
        guard let data = try? Data(contentsOf: url), let shape = Self.shape(of: data) else { return nil }
        return shape.upright
    }

    package func squareJPEG(ofPictureAt url: URL, side: Int, backgroundHex: String, quality: Double) -> Data? {
        guard side > 0, side <= 16_384, let data = try? Data(contentsOf: url), let shape = Self.shape(of: data) else { return nil }
        let upright = shape.upright
        let scale = min(Double(side) / Double(upright.width), Double(side) / Double(upright.height))
        let w = max(1, min(side, Int((Double(upright.width) * scale).rounded()))), h = max(1, min(side, Int((Double(upright.height) * scale).rounded())))
        var hex = backgroundHex.trimmingCharacters(in: .whitespaces)
        if hex.hasPrefix("#") { hex.removeFirst() }
        if hex.count != 6 || UInt32(hex, radix: 16) == nil { hex = "FFFFFF" }
        return Self.convert(data, shape: shape,
                            filters: ["scale=\(w):\(h):flags=lanczos", "pad=\(side):\(side):(ow-iw)/2:(oh-ih)/2:color=0x\(hex)"],
                            png: false, quality: quality)
    }

    /// The size that keeps the picture's proportions with its long side at `longest`.
    static func fitted(_ size: (width: Int, height: Int), longest: Int) -> (Int, Int) {
        let scale = Double(longest) / Double(max(size.width, size.height))
        return (max(1, Int((Double(size.width) * scale).rounded())), max(1, Int((Double(size.height) * scale).rounded())))
    }

    /// Runs the picture through FFmpeg: turned upright as its orientation says, then the
    /// filters, then written as JPEG at the quality (0…1) or as PNG.
    private static func convert(_ data: Data, shape: Shape, filters: [String], png: Bool, quality: Double) -> Data? {
        guard let ffmpeg = Tools.find("ffmpeg") else { return nil }
        // EXIF orientations as filters; FFmpeg is told not to turn anything by itself, so the
        // result is the same whichever version runs.
        let turn: [String] = switch shape.orientation {
        case 2: ["hflip"]
        case 3: ["hflip", "vflip"]
        case 4: ["vflip"]
        case 5: ["transpose=0"]
        case 6: ["transpose=1"]
        case 7: ["transpose=3"]
        case 8: ["transpose=2"]
        default: []
        }
        var arguments = ["-v", "error", "-nostdin", "-noautorotate"] + input(shape)
        let chain = turn + filters
        if !chain.isEmpty { arguments += ["-vf", chain.joined(separator: ",")] }
        arguments += ["-frames:v", "1", "-f", "image2pipe"]
        if png {
            arguments += ["-c:v", "png", "-pix_fmt", "rgba"]
        } else {
            // FFmpeg's JPEG scale runs from 2 (best) to 31; 0.9 becomes 3, 0.85 becomes 4.
            let q = max(2, min(31, Int(((1 - quality) * 20).rounded()) + 1))
            arguments += ["-c:v", "mjpeg", "-pix_fmt", "yuvj444p", "-q:v", String(q)]
        }
        arguments.append("-")
        guard let result = ToolRunner.runBlocking(ffmpeg, arguments, input: data), result.status == 0, !result.output.isEmpty else { return nil }
        return result.output
    }

    // MARK: Reading a picture's first bytes

    static func shape(of data: Data) -> Shape? {
        let bytes = [UInt8](data.prefix(1 << 20))
        // Pictures come from files and from the network: nothing in them is taken on trust.
        let shape: Shape? = if bytes.starts(with: [0xFF, 0xD8]) {
            jpegShape(bytes)
        } else if bytes.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) {
            pngShape(bytes)
        } else {
            otherShape(data, bytes)
        }
        guard let shape, shape.width > 0, shape.height > 0, shape.width <= 65_535, shape.height <= 65_535 else { return nil }
        return shape
    }

    private static func be16(_ b: [UInt8], _ at: Int) -> Int { Int(b[at]) << 8 | Int(b[at + 1]) }
    private static func be32(_ b: [UInt8], _ at: Int) -> Int { be16(b, at) << 16 | be16(b, at + 2) }

    /// PNG: the size and colour type are in the first chunk; a `tRNS` chunk before the picture
    /// data gives a palette or plain colour its transparency.
    private static func pngShape(_ b: [UInt8]) -> Shape? {
        guard b.count >= 33, Array(b[12..<16]) == Array("IHDR".utf8) else { return nil }
        var shape = Shape(kind: .png, width: be32(b, 16), height: be32(b, 20))
        shape.transparent = b[25] == 4 || b[25] == 6
        var at = 8
        while at + 8 <= b.count {
            let length = be32(b, at), type = Array(b[(at + 4)..<(at + 8)])
            if type == Array("tRNS".utf8) { shape.transparent = true }
            if type == Array("IDAT".utf8) { break }
            // A chunk can't be longer than what is left of the file.
            guard length <= b.count - at - 8 else { break }
            at += 12 + length
        }
        return shape
    }

    /// JPEG: the size is in the frame header (SOF), the orientation in the EXIF block when
    /// there is one.
    private static func jpegShape(_ b: [UInt8]) -> Shape? {
        var at = 2
        var orientation = 1
        while at + 4 <= b.count, b[at] == 0xFF {
            let marker = b[at + 1]
            if marker == 0xFF { at += 1; continue }
            let length = be16(b, at + 2)
            // A segment's length counts its own two bytes: less is damage, and would never end.
            guard length >= 2 else { return nil }
            let end = min(b.count, at + 2 + length)
            if marker == 0xE1, end > at + 10, Array(b[(at + 4)..<(at + 10)]) == [0x45, 0x78, 0x69, 0x66, 0, 0] {
                orientation = exifOrientation(Array(b[(at + 10)..<end])) ?? orientation
            }
            // Frame headers: SOF0…SOF15, but for the tables that share the range (DHT, JPG, DAC).
            if (0xC0...0xCF).contains(marker), marker != 0xC4, marker != 0xC8, marker != 0xCC, at + 9 <= b.count {
                return Shape(kind: .jpeg, width: be16(b, at + 7), height: be16(b, at + 5), orientation: orientation)
            }
            at += 2 + length
        }
        return nil
    }

    /// The orientation (tag 0x0112) in a TIFF block, in either byte order.
    private static func exifOrientation(_ t: [UInt8]) -> Int? {
        guard t.count >= 8 else { return nil }
        let little = t[0] == 0x49
        func u16(_ at: Int) -> Int { at + 2 <= t.count ? (little ? Int(t[at]) | Int(t[at + 1]) << 8 : Int(t[at]) << 8 | Int(t[at + 1])) : 0 }
        func u32(_ at: Int) -> Int { little ? u16(at) | u16(at + 2) << 16 : u16(at) << 16 | u16(at + 2) }
        let directory = u32(4)
        guard directory >= 8, directory + 2 <= t.count else { return nil }
        for i in 0..<u16(directory) {
            let entry = directory + 2 + i * 12
            guard entry + 12 <= t.count else { break }
            if u16(entry) == 0x0112 {
                let value = u16(entry + 8)
                return (1...8).contains(value) ? value : nil
            }
        }
        return nil
    }

    /// The other kinds of picture taken, by their first bytes, each with FFmpeg's reader for it.
    /// FFmpeg is never left to guess what it was given: among its readers are playlists and
    /// scripts that open other files and addresses.
    private static func reader(for b: [UInt8]) -> String? {
        if b.starts(with: Array("GIF8".utf8)) { return "gif" }
        if b.starts(with: Array("BM".utf8)) { return "bmp_pipe" }
        if b.starts(with: [0x49, 0x49, 0x2A, 0x00]) || b.starts(with: [0x4D, 0x4D, 0x00, 0x2A]) { return "tiff_pipe" }
        if b.count >= 12, b.starts(with: Array("RIFF".utf8)), Array(b[8..<12]) == Array("WEBP".utf8) { return "webp_pipe" }
        return nil
    }

    /// FFmpeg's reader for a picture of this shape, and the only ways in it may use.
    private static func input(_ shape: Shape) -> [String] {
        let reader = switch shape.kind {
        case .jpeg: "jpeg_pipe"
        case .png: "png_pipe"
        case .other: shape.reader
        }
        return ["-protocol_whitelist", "pipe", "-f", reader, "-i", "pipe:0"]
    }

    /// Any other kind of picture (WebP, GIF, TIFF, BMP): FFmpeg's reader for that kind says
    /// its size and whether it has transparency.
    private static func otherShape(_ data: Data, _ bytes: [UInt8]) -> Shape? {
        struct Report: Decodable {
            struct Stream: Decodable { var codec_type: String?; var width: Int?; var height: Int?; var pix_fmt: String? }
            var streams: [Stream]?
        }
        guard let reader = reader(for: bytes), let ffprobe = Tools.find("ffprobe") else { return nil }
        var shape = Shape(kind: .other, width: 0, height: 0)
        shape.reader = reader
        guard let result = ToolRunner.runBlocking(ffprobe, ["-v", "error", "-print_format", "json", "-show_streams"] + input(shape), input: data),
              result.status == 0, let report = try? JSONDecoder().decode(Report.self, from: result.output),
              let stream = report.streams?.first(where: { $0.codec_type == "video" }),
              let width = stream.width, let height = stream.height else { return nil }
        shape.width = width
        shape.height = height
        let format = stream.pix_fmt ?? ""
        shape.transparent = format.contains("rgba") || format.contains("bgra") || format.contains("argb") || format.contains("abgr")
            || format.hasPrefix("yuva") || format.hasPrefix("ya") || format == "pal8"
        return shape
    }
}
