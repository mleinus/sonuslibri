import Foundation

// How an audio file becomes the library's chapters: one rule for Add Files, folders adopted
// from the library, the CD rip and the try drivers, so a file reads the same whichever way it
// came in.

/// The settings that decide what an added file becomes.
package struct AddingRules: Sendable {
    /// Name each file from its title tag, else its file name ("Name" in Settings → General).
    package var nameFromTitleTag: Bool
    /// Split a file at its own chapter marks ("Split added files at their own chapter marks").
    package var splitAtFileChapters: Bool

    package init(nameFromTitleTag: Bool = true, splitAtFileChapters: Bool = true) {
        self.nameFromTitleTag = nameFromTitleTag
        self.splitAtFileChapters = splitAtFileChapters
    }
}

extension AudioFile {
    /// The library's entry for a probed file.
    package init(probed p: ProbedAudio, name: String, storedName: String, originalPath: String? = nil,
                 monoContent: Bool? = nil, disc: Int? = nil) {
        self.init(name: name, storedName: storedName, duration: p.duration, formatID: p.formatID,
                  formatDescriptionCount: p.formatDescriptionCount, bitRate: p.bitRate, channels: p.channels,
                  sampleRate: p.sampleRate, originalPath: originalPath, monoContent: monoContent, disc: disc)
    }

    /// The file as chapters: one per mark when it has two or more, each playing its own
    /// stretch of the file (the first from the file's start, so nothing before the first mark
    /// is lost), else one chapter of the whole file.
    package func chapters(splitAt marks: [SourceChapter]) -> [Chapter] {
        guard marks.count > 1 else { return [Chapter(name: name, files: [self])] }
        let sorted = marks.sorted { $0.start < $1.start }
        return sorted.enumerated().compactMap { i, mark in
            let start = i == 0 ? 0 : mark.start
            let end = i + 1 < sorted.count ? sorted[i + 1].start : duration
            guard end - start > PartPlanner.slack else { return nil }
            var piece = self
            piece.id = UUID()
            piece.name = mark.title
            piece.clipStart = startInFile + start
            piece.duration = end - start
            return Chapter(name: mark.title, files: [piece])
        }
    }
}

extension AudioProbe {
    /// A file's name as the library shows it: its title tag when the rules say so and it has
    /// one, else the file name without its extension.
    package static func name(of url: URL, probed: ProbedAudio, rules: AddingRules) -> String {
        let fileName = url.deletingPathExtension().lastPathComponent
        guard rules.nameFromTitleTag, let title = probed.title?.trimmingCharacters(in: .whitespaces), !title.isEmpty else { return fileName }
        return title
    }

    /// Whether a stereo file really carries one voice twice; nil for mono files and when it
    /// can't tell. Same as Source encodes such a book in mono (`AudioFile.effectiveChannels`).
    package static func monoContent(of url: URL, channels: Int) async -> Bool? {
        guard channels == 2 else { return nil }
        return await isTrueStereo(url).map { !$0 }
    }

    /// The chapters an added file becomes. `url` is where it was found (its name comes from
    /// it), `stored` the file the library plays (a copy, or the same file), `storedName` how
    /// the book records it.
    package static func libraryChapters(of url: URL, probed: ProbedAudio, stored: URL, storedName: String,
                                        originalPath: String?, disc: Int? = nil, rules: AddingRules) async -> [Chapter] {
        let file = AudioFile(probed: probed, name: name(of: url, probed: probed, rules: rules), storedName: storedName,
                             originalPath: originalPath, monoContent: await monoContent(of: stored, channels: probed.channels), disc: disc)
        return file.chapters(splitAt: rules.splitAtFileChapters ? probed.chapters : [])
    }
}
