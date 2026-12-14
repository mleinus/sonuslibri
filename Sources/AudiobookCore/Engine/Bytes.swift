import Foundation

// Whole numbers kept in bytes, as file headers (AIFF, WAV, PNG, JPEG, GIF) and the AccurateRip
// database store them.
extension Array where Element == UInt8 {
    /// The `count`-byte number at `at`, most significant byte first (AIFF, PNG, JPEG).
    package func bigEndian(at: Int, count: Int) -> Int {
        self[at..<at + count].reduce(0) { $0 << 8 | Int($1) }
    }

    /// The `count`-byte number at `at`, least significant byte first (WAV, GIF, AccurateRip).
    package func littleEndian(at: Int, count: Int) -> Int {
        self[at..<at + count].reversed().reduce(0) { $0 << 8 | Int($1) }
    }

    /// `value` as `count` bytes, least significant first, for writing a WAV header.
    package init(littleEndian value: Int, count: Int) {
        self = (0..<count).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }
    }
}
