import Foundation
import AudiobookCore

/// `--try-checkup [library folder]`: Check Library on a library (Settings' one when none is
/// given), printing what it finds. Only reads: no lock is taken and nothing is written, so it
/// is safe on the library the app has open.
enum TryCheckup {
    static func run(_ args: [String]) -> Int32 {
        guard let i = args.firstIndex(of: "--try-checkup") else { return 2 }
        let folder = i + 1 < args.count && !args[i + 1].hasPrefix("-") ? args[i + 1] : nil
        let path = folder ?? AppSettings.shared.cdRipFolder
        let library = Library(root: path.isEmpty ? Library.defaultRoot : URL(fileURLWithPath: path, isDirectory: true))
        let started = Date()
        let books = library.books().filter(\.isListed)
        let ripsFolder = library.staging.appendingPathComponent("Ripping", isDirectory: true)
        let journals = ((try? FileManager.default.contentsOfDirectory(at: ripsFolder, includingPropertiesForKeys: nil)) ?? []).compactMap { folder in
            (try? Data(contentsOf: folder.appendingPathComponent(LibraryDocument.journalName))).flatMap { try? JSONDecoder().decode(RipJournal.self, from: $0) }
        }
        let inventory = InventoryRequest.make(books: books, library: library, rips: journals, ripsFolder: ripsFolder).read()
        let images = library.stagedPictures, imported = library.stagedAudio
        let findings = LibraryCheckup.findings(books, inventory: inventory, pictureLimit: AppSettings.shared.largestPicture,
                                               audioPath: { LibraryDocument.audioURL($0, in: imported).path },
                                               picturePath: { $0.hasPrefix("/") ? $0 : images.appendingPathComponent($0).path })
        print("\(library.root.path): \(books.count) books, \(inventory.files.count) files read in \(String(format: "%.1f", Date().timeIntervalSince(started))) s")
        for kind in CheckupKind.allCases {
            let items = findings.filter { $0.kind == kind }
            guard !items.isEmpty else { continue }
            print("\(kind.title) (\(items.count))")
            for f in items {
                print("  \(f.title) · \(f.detail)")
                for p in f.paths.prefix(args.contains("--paths") ? 50 : 0) { print("    \(p)") }
            }
        }
        if findings.isEmpty { print("Nothing to fix.") }
        return 0
    }
}
