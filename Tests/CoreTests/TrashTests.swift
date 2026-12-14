import Foundation
import Testing
import AudiobookCore

@Suite struct FilesPutAway {
    @Test func aFilePutAwayIsGoneFromItsPlaceAndStillOnDisk() throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("trash-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: folder) }
        let file = folder.appendingPathComponent("Old Book.m4b")
        for round in 1...2 {
            try Data("audio \(round)".utf8).write(to: file)
            try Trash.move(file)
            #expect(!fm.fileExists(atPath: file.path))
        }
        #if !canImport(Darwin)
        // No Trash to reach: both are beside where they were, neither written over.
        let kept = try fm.contentsOfDirectory(atPath: folder.appendingPathComponent(Trash.folderName).path)
        #expect(kept.count == 2 && kept.contains("Old Book.m4b") && kept.allSatisfy { $0.hasSuffix(".m4b") })
        #endif
    }

    @Test func aFileThatIsNotThereCannotBePutAway() {
        #expect(throws: (any Error).self) {
            try Trash.move(URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)/x.m4b"))
        }
    }

    @Test func aDiskSaysHowMuchRoomItHas() {
        let free = DiskSpace.available(at: FileManager.default.temporaryDirectory)
        #expect((free ?? 0) > 0)
    }
}
