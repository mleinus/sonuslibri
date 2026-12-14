import Foundation

/// A picture made ready to keep with a book.
package struct PreparedPicture: Sendable {
    package var data: Data
    /// "jpg", or "png" for a picture with transparency.
    package var fileExtension: String
    package var width: Int
    package var height: Int

    package init(data: Data, fileExtension: String, width: Int, height: Int) {
        self.data = data
        self.fileExtension = fileExtension
        self.width = width
        self.height = height
    }
}

/// Reading, resizing and re-encoding pictures (covers, chapter pictures). Each platform
/// supplies one (the Mac's is `MacPictureTools` over ImageIO) and installs it at start.
package protocol PictureTools: Sendable {
    /// The picture as books keep it: no longer than `limit` pixels on its long side (0 keeps
    /// its size), upright, as JPEG, or PNG when it has transparency. A picture already small
    /// enough, upright and JPEG or PNG comes back as it is. Nil when the data is no picture.
    func prepared(_ data: Data, longestSide limit: Int) -> PreparedPicture?
    /// The picture as JPEG at its full size and this quality (0…1), for a file's cover tag.
    func jpeg(_ data: Data, quality: Double) -> Data?
    /// The size in pixels of the picture in a file, once upright; nil when it is no picture.
    func size(ofPictureAt url: URL) -> (width: Int, height: Int)?
    /// The picture in a file, upright, fitted and centred on a square of `side` pixels filled
    /// with a colour (`#RRGGBB`; white when it can't be read), as JPEG: one picture of a
    /// book's picture track.
    func squareJPEG(ofPictureAt url: URL, side: Int, backgroundHex: String, quality: Double) -> Data?
}

/// Pictures as the books keep them: no larger than the setting allows on their long side (a
/// 2400 × 2400 cover becomes 1500 × 1500), upright (a scan's orientation applied), as JPEG, or
/// PNG when the picture has transparency. A picture already small enough, upright and JPEG or
/// PNG is kept as it is, so it isn't compressed again.
package enum PictureSize {
    package typealias Prepared = PreparedPicture

    /// The choices in Settings → General: the longest side in pixels, or 0 to keep pictures as
    /// they come.
    package static let choices = [1000, 1500, 2000, 3000, 0]
    package static let standard = 1500

    package static func prepared(_ data: Data, longestSide limit: Int) -> Prepared? {
        Platform.pictures.prepared(data, longestSide: limit)
    }
}
