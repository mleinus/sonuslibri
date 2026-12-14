import Foundation

/// One box of an MPEG-4 file's index (`moov`): a four-character type and either bytes or more
/// boxes inside it. Only the index is ever held like this; the sound stays in its file.
package struct MP4Box: Sendable {
    /// Four bytes, read as Latin-1 so "©nam" is four characters.
    package var type: String
    /// Bytes before the boxes inside (`meta` has four), or the whole content of a box with none.
    package var payload: Data
    package var children: [MP4Box]?

    package init(_ type: String, payload: Data = Data(), children: [MP4Box]? = nil) {
        self.type = type
        self.payload = payload
        self.children = children
    }

    /// Boxes that hold boxes. An item of the tag list (`ilst`) does too, whatever its name.
    private static let containers: Set<String> = ["moov", "trak", "mdia", "minf", "stbl", "udta", "edts", "ilst"]

    /// Reads the boxes that fill `data`. Throws when the sizes don't add up.
    package static func parse(_ data: Data, inTagList: Bool = false) throws -> [MP4Box] {
        var boxes: [MP4Box] = []
        var at = data.startIndex
        while at < data.endIndex {
            guard data.endIndex - at >= 8 else { throw MP4Failure.damaged }
            var size = Int(MP4Bytes.be32(data, at))
            var header = 8
            if size == 1 {
                guard data.endIndex - at >= 16, let long = Int(exactly: MP4Bytes.be64(data, at + 8)) else { throw MP4Failure.damaged }
                size = long
                header = 16
            } else if size == 0 {
                size = data.endIndex - at
            }
            guard size >= header, size <= data.endIndex - at else { throw MP4Failure.damaged }
            let type = String(data[(at + 4)..<(at + 8)].map { Character(UnicodeScalar($0)) })
            let content = data[(at + header)..<(at + size)]
            if inTagList || containers.contains(type) {
                boxes.append(MP4Box(type, children: try parse(Data(content), inTagList: type == "ilst")))
            } else if type == "meta" {
                // Four bytes of version and flags come first in MPEG-4's `meta`, none in QuickTime's.
                let plain = content.count >= 8 && content[(content.startIndex + 4)..<(content.startIndex + 8)].elementsEqual("hdlr".utf8)
                let skip = plain ? 0 : min(4, content.count)
                boxes.append(MP4Box(type, payload: Data(content.prefix(skip)), children: try parse(Data(content.dropFirst(skip)))))
            } else {
                boxes.append(MP4Box(type, payload: Data(content)))
            }
            at += size
        }
        return boxes
    }

    package var serialized: Data {
        var content = payload
        for child in children ?? [] { content.append(child.serialized) }
        var out = Data(capacity: content.count + 16)
        if content.count + 8 > Int(UInt32.max) {
            out.append(MP4Bytes.be32(1))
            out.append(typeBytes)
            out.append(MP4Bytes.be64(UInt64(content.count + 16)))
        } else {
            out.append(MP4Bytes.be32(UInt32(content.count + 8)))
            out.append(typeBytes)
        }
        out.append(content)
        return out
    }

    private var typeBytes: Data { Data(type.unicodeScalars.map { UInt8(truncatingIfNeeded: $0.value) }) }

    /// The first box of this type inside.
    package func child(_ type: String) -> MP4Box? { children?.first { $0.type == type } }

    /// Changes every box found by following `path` from here (all the `trak`s, say).
    package mutating func each(_ path: [String], _ change: (inout MP4Box) throws -> Void) rethrows {
        guard let next = path.first else { try change(&self); return }
        guard children != nil else { return }
        for i in children!.indices where children![i].type == next {
            try children![i].each(Array(path.dropFirst()), change)
        }
    }
}

package enum MP4Failure: Error { case damaged }

enum MP4Bytes {
    static func be32(_ data: Data, _ at: Int) -> UInt32 {
        data[at..<(at + 4)].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
    }
    static func be64(_ data: Data, _ at: Int) -> UInt64 {
        data[at..<(at + 8)].reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
    }
    static func be32(_ value: UInt32) -> Data { withUnsafeBytes(of: value.bigEndian) { Data($0) } }
    static func be64(_ value: UInt64) -> Data { withUnsafeBytes(of: value.bigEndian) { Data($0) } }
}
