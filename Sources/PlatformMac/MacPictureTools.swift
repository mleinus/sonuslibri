import AppKit
import ImageIO
import UniformTypeIdentifiers
import AudiobookCore

/// The Mac's picture tools: ImageIO for reading and resizing, AppKit for a plain JPEG.
package struct MacPictureTools: PictureTools {
    package init() {}

    package func prepared(_ data: Data, longestSide limit: Int) -> PreparedPicture? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return nil }
        let width = properties[kCGImagePropertyPixelWidth] as? Int ?? 0
        let height = properties[kCGImagePropertyPixelHeight] as? Int ?? 0
        let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
        let type = CGImageSourceGetType(source).map { $0 as String } ?? ""
        let longest = max(width, height)
        guard longest > 0 else { return nil }
        let fits = limit <= 0 || longest <= limit
        if fits, orientation == 1, type == UTType.jpeg.identifier || type == UTType.png.identifier {
            return PreparedPicture(data: data, fileExtension: type == UTType.png.identifier ? "png" : "jpg", width: width, height: height)
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: fits ? longest : limit,
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let transparent = ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
        guard let data = image.encoded(as: transparent ? .png : .jpeg, quality: AudiobookFiles.keptPictureQuality) else { return nil }
        return PreparedPicture(data: data, fileExtension: transparent ? "png" : "jpg", width: image.width, height: image.height)
    }

    package func jpeg(_ data: Data, quality: Double) -> Data? {
        NSImage(data: data)?.jpegData(quality: quality)
    }

    package func size(ofPictureAt url: URL) -> (width: Int, height: Int)? {
        Self.pictureImage(url).map { ($0.width, $0.height) }
    }

    package func squareJPEG(ofPictureAt url: URL, side: Int, backgroundHex: String, quality: Double) -> Data? {
        guard let image = Self.pictureImage(url), side > 0,
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.setFillColor(Self.colour(hex: backgroundHex))
        context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        let scale = min(Double(side) / Double(image.width), Double(side) / Double(image.height))
        let w = Double(image.width) * scale, h = Double(image.height) * scale
        context.draw(image, in: CGRect(x: (Double(side) - w) / 2, y: (Double(side) - h) / 2, width: w, height: h))
        return context.makeImage()?.encoded(quality: quality)
    }

    /// A stored picture, upright.
    private static func pictureImage(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: 10_000]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// `#RRGGBB` as an sRGB colour; white when it isn't one.
    private static func colour(hex: String) -> CGColor {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return CGColor(gray: 1, alpha: 1) }
        return CGColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255,
                       blue: CGFloat(v & 0xff) / 255, alpha: 1)
    }
}
