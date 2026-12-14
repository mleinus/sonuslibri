import AppKit
import ImageIO
import UniformTypeIdentifiers

// Encoding pictures: the library's kept pictures, the files' covers and chapter pictures. The
// qualities are AudiobookFiles.coverQuality and keptPictureQuality.

extension CGImage {
    /// The picture as JPEG, or as PNG (which ignores the quality).
    package func encoded(as type: UTType = .jpeg, quality: Double) -> Data? {
        let out = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(out, type.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, self, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? out as Data : nil
    }
}

extension NSImage {
    package var pixelSize: CGSize? {
        guard let rep = representations.first else { return nil }
        let w = rep.pixelsWide > 0 ? rep.pixelsWide : Int(size.width)
        let h = rep.pixelsHigh > 0 ? rep.pixelsHigh : Int(size.height)
        return CGSize(width: w, height: h)
    }

    /// The picture as JPEG at its full pixel size.
    package func jpegData(quality: Double) -> Data? {
        guard let tiff = tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .jpeg, properties: [.compressionFactor: quality])
    }
}
