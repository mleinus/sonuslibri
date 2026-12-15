import SwiftUI
import AVFoundation
import AudiobookCore
import PlatformMac

struct ChaptersSection: View {
    let doc: LibraryDocument
    /// One book opened from the library: its discs, chapters and files, with a way back.
    var bookMode = false
    private var player: PreviewPlayer { doc.preview }

    var body: some View {
        VStack(spacing: 0) {
            editBar
            Divider()
            ZStack {
                ChapterOutline(doc: doc, onlyBook: bookMode ? doc.openBookID : nil)
                if bookMode ? doc.data.chapters.isEmpty : (doc.data.allChapters.isEmpty && !doc.data.hasManyBooks) {
                    // Drops go to the list underneath; only the button takes clicks.
                    VStack(spacing: 0) {
                        ContentUnavailableView {
                            Label("Drag Your Audiobook Here", systemImage: "square.and.arrow.down.on.square")
                        } description: {
                            Text("Audio files, whole folders or playlists (M3U, PLS). Each file becomes a chapter; files with their own chapter marks are split at them. Several books at once become a book each.")
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .allowsHitTesting(false)
                        Button("Choose Files…") { LibraryActions.addFiles(doc) }
                            .controlSize(.large)
                    }
                    // At least this wide: the window's least size is asked of the text at its
                    // narrowest, and a few points wide it is thousands tall (the window grew).
                    .frame(minWidth: 260, maxWidth: 420)
                    .padding(24)
                    .background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: Corner.large))
                    .overlay(RoundedRectangle(cornerRadius: Corner.large)
                        .strokeBorder(.separator, style: StrokeStyle(lineWidth: 1, dash: [6, 4]))
                        .allowsHitTesting(false))
                }
            }
            if doc.showInspector {
                Divider()
                InspectorView(doc: doc, player: player)
                    .frame(height: 170)
            }
        }
    }

    /// The bar above the chapters: the open book, and the tools for what is selected in the
    /// list. Back to the library is in the window's toolbar.
    private var editBar: some View {
        HStack(spacing: 8) {
            if bookMode {
                VStack(alignment: .leading, spacing: 1) {
                    Text(doc.data.book.displayTitle).font(.headline).lineLimit(1)
                    Text(doc.data.book.displayAuthor + " · " + summary)
                        .font(.caption).foregroundStyle(.secondaryText).monospacedDigit().lineLimit(1)
                }
                .help(doc.data.book.listTitle)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            } else {
                Button { doc.newBook() } label: { Label("New Book", systemImage: "book.closed") }
                    .help("Make the selected chapters a book of their own, or add an empty book (⇧⌘B)")
            }
            Spacer(minLength: 8)
            if bookMode {
                Button { doc.requestedSheet = .fetchChapters } label: { Label("Fetch Chapters…", systemImage: "text.badge.checkmark") }
                    .disabled(doc.data.chapters.isEmpty)
                    .help("Look the book up in the catalogues with chapter lists (AudioSilo, Audible) and see their chapters beside yours")
            }
            Button { doc.requestedSheet = .rename } label: { Label("Rename…", systemImage: "character.cursor.ibeam") }
                .disabled(doc.data.chapters.isEmpty)
                .help("Rename chapters with a pattern")
            Button { doc.joinSelection() } label: { Label("Join", systemImage: "arrow.triangle.merge") }
                .disabled(!doc.canJoin)
                .help("Join the selection into one chapter (⌘J)")
            Button { doc.splitSelection() } label: { Label("Split", systemImage: "arrow.triangle.branch") }
                .disabled(!doc.canSplit)
                .help("Split chapters into one chapter per file (⇧⌘J)")
            Button(role: .destructive) { doc.requestRemove = true } label: { Label("Remove…", systemImage: "trash") }
                .disabled(!doc.canRemove)
                .help("Remove the selection (Delete)")
        }
        .labelStyle(.titleAndIcon)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var summary: String {
        if bookMode {
            let b = doc.data.book
            return "\(Format.counted(b.chapters.count, "chapter")), \(Format.counted(b.fileCount, "file")), \(Format.clock(b.duration))"
        }
        let d = doc.data
        let chapters = d.allChapters.count
        let files = d.books.reduce(0) { $0 + $1.fileCount }
        let length = d.books.reduce(0) { $0 + $1.duration }
        let books = d.hasManyBooks ? "\(d.books.count) books, " : ""
        return books + "\(Format.counted(chapters, "chapter")), \(Format.counted(files, "file")), \(Format.clock(length))"
    }
}

/// One stretch of one file to listen to.
struct PreviewClip: Hashable {
    var url: URL
    var start: Double
    var duration: Double

    init(_ url: URL, _ file: AudioFile) {
        self.url = url
        start = file.startInFile
        duration = file.duration
    }
}

/// One track to listen to: a chapter (its files back to back) or a single file.
struct PreviewTrack: Hashable {
    var name: String
    var clips: [PreviewClip]
    var duration: Double { clips.reduce(0) { $0 + $1.duration } }
}

/// What the play controls play and describe: a book, a disc, or the selected tracks.
struct PreviewTarget {
    var title: String
    var tracks: [PreviewTrack]
    var files: [AudioFile]
    var duration: Double { tracks.reduce(0) { $0 + $1.duration } }
}

extension LibraryDocument {
    /// A whole book, or one disc of it, from its first track.
    func previewTarget(book: Book, disc: Int? = nil) -> PreviewTarget {
        let chapters = book.chapters.filter { disc == nil || $0.disc == disc }
        let title = disc.map { "\(book.displayTitle) · \(CDRip.discName($0, of: book.discCount))" } ?? book.displayTitle
        return previewTarget(title, chapters.map { ($0.name, $0.files) })
    }

    /// The open book's selection in list order (a disc row selects its tracks), or the whole
    /// book when nothing is selected.
    var previewSelection: PreviewTarget {
        let book = data.book
        var pieces: [(name: String, files: [AudioFile])] = []
        var chosen: [Chapter] = []
        for ch in book.chapters {
            if selection.contains(ch.id) {
                pieces.append((ch.name, ch.files))
                chosen.append(ch)
            } else {
                for f in ch.files where selection.contains(f.id) { pieces.append((f.name, [f])) }
            }
        }
        guard !pieces.isEmpty else { return previewTarget(book: book) }
        let discs = Set(chosen.compactMap(\.disc))
        let title: String
        if pieces.count == chosen.count, discs.count == 1, let disc = discs.first,
           chosen.count == book.chapters.filter({ $0.disc == disc }).count {
            title = CDRip.discName(disc, of: book.discCount)
        } else if pieces.count == 1 {
            title = pieces[0].name
        } else {
            title = "\(pieces.count) tracks selected"
        }
        return previewTarget(title, pieces)
    }

    /// A chapter, or a file, as a track to listen to.
    func previewTrack(_ name: String, _ files: [AudioFile]) -> PreviewTrack {
        PreviewTrack(name: name, clips: files.map { PreviewClip(audioURL($0), $0) })
    }

    private func previewTarget(_ title: String, _ pieces: [(name: String, files: [AudioFile])]) -> PreviewTarget {
        PreviewTarget(title: title,
                      tracks: pieces.map { previewTrack($0.name, $0.files) },
                      files: pieces.flatMap(\.files))
    }
}

/// Plays a list of tracks one after another, for listening before making the audiobook: play
/// and pause, a track back or on, 15 seconds back or on. Each track is its own item, so a book of
/// hundreds of tracks starts at once, and pieces of a file (chapters split inside one file)
/// play only their own stretch.
@Observable
final class PreviewPlayer {
    private let player = AVPlayer()
    private(set) var isPlaying = false
    private(set) var tracks: [PreviewTrack] = []
    /// What is loaded, as the play controls name it.
    private(set) var title = ""
    /// The cover of the book being played, for the player bar.
    private(set) var cover: BookCover?
    private(set) var index = 0
    /// Seconds into the current track.
    private(set) var position: Double = 0
    /// A track that couldn't be played (a file moved or deleted).
    private(set) var problem: String?
    @ObservationIgnored private var loads = 0
    @ObservationIgnored private var timeWatch: Any?
    @ObservationIgnored private var endWatch: NSObjectProtocol?

    var isLoaded: Bool { !tracks.isEmpty }
    var current: PreviewTrack? { tracks.indices.contains(index) ? tracks[index] : nil }
    func isPlaying(_ tracks: [PreviewTrack]) -> Bool { isPlaying && tracks == self.tracks }

    /// Plays these tracks from the first, or pauses and resumes them when they are the ones loaded.
    /// The cover is shown in the player bar while they play.
    func toggle(_ tracks: [PreviewTrack], title: String = "", cover: BookCover? = nil) {
        guard !tracks.isEmpty else { return }
        if tracks != self.tracks {
            self.tracks = tracks
            self.title = title
            self.cover = cover
            load(0, playing: true)
        } else if isPlaying {
            player.pause()
            isPlaying = false
        } else if player.currentItem == nil {
            load(index, playing: true)
        } else {
            player.play()
            isPlaying = true
        }
    }

    func next() {
        guard index + 1 < tracks.count else { return }
        load(index + 1, playing: isPlaying)
    }

    /// The start of this track, or the track before when it has only just begun.
    func previous() {
        if position > 3 || index == 0 { seek(to: 0) } else { load(index - 1, playing: isPlaying) }
    }

    func skip(by seconds: Double) {
        guard let track = current, player.currentItem != nil else { return }
        let target = position + seconds
        if target >= track.duration - 0.5 { next() } else { seek(to: max(0, target)) }
    }

    func stop() {
        loads += 1
        player.pause()
        player.replaceCurrentItem(with: nil)
        tracks = []
        title = ""
        index = 0
        position = 0
        problem = nil
        isPlaying = false
    }

    /// To a point in the current track, kept inside it; nothing happens while nothing is loaded.
    func seek(to seconds: Double) {
        guard let track = current, player.currentItem != nil else { return }
        let clamped = min(max(0, seconds), track.duration)
        player.seek(to: CMTime(seconds: clamped, preferredTimescale: 600))
        position = clamped
    }

    private func load(_ i: Int, playing: Bool) {
        guard tracks.indices.contains(i) else { return }
        watchTime()
        loads += 1
        let attempt = loads
        index = i
        position = 0
        isPlaying = playing
        let track = tracks[i]
        Task {
            let composition = AVMutableComposition()
            var at = CMTime.zero
            var failed = false
            for clip in track.clips {
                let range = CMTimeRange(start: CMTime(seconds: clip.start, preferredTimescale: 600_000),
                                        duration: CMTime(seconds: clip.duration, preferredTimescale: 600_000))
                do {
                    try await composition.insertTimeRange(range, of: AVURLAsset(url: clip.url), at: at)
                    at = at + range.duration
                } catch {
                    NSLog("Preview skipped %@: %@", clip.url.lastPathComponent, error.localizedDescription)
                    failed = true
                }
            }
            guard attempt == loads else { return }
            if failed && at == .zero {
                problem = "Couldn't play “\(track.name)”: its file is missing or unreadable"
                if i + 1 < tracks.count { load(i + 1, playing: isPlaying) } else { player.replaceCurrentItem(with: nil); isPlaying = false }
                return
            }
            problem = nil
            let item = AVPlayerItem(asset: composition)
            watchEnd(of: item)
            player.replaceCurrentItem(with: item)
            if isPlaying { player.play() }
        }
    }

    private func watchEnd(of item: AVPlayerItem) {
        if let endWatch { NotificationCenter.default.removeObserver(endWatch) }
        endWatch = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.trackEnded() }
        }
    }

    /// On to the next track; after the last, back to the start, paused.
    private func trackEnded() {
        if index + 1 < tracks.count {
            load(index + 1, playing: true)
        } else {
            player.replaceCurrentItem(with: nil)
            isPlaying = false
            index = 0
            position = 0
        }
    }

    private func watchTime() {
        guard timeWatch == nil else { return }
        timeWatch = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, self.player.currentItem != nil, time.seconds.isFinite else { return }
                self.position = time.seconds
            }
        }
    }
}

/// The play controls above a list: what is selected (a book, a disc, tracks) plays from its first
/// track. Beside them, what plays and how far, and the selection's format (bit rate, mono or
/// stereo, sample rate).
struct PlayerBar: View {
    let player: PreviewPlayer
    let target: PreviewTarget?
    /// The selected book's cover, shown until something else is playing.
    var cover: BookCover? = nil
    @ViewState private var scrub = Scrubbing()

    var body: some View {
        let tracks = target?.tracks ?? []
        let isTarget = player.isLoaded && player.tracks == tracks
        let other = player.isLoaded && !isTarget
        HStack(spacing: 12) {
            CoverArt(other ? player.cover : cover)
                .frame(width: 36, height: 36)
            HStack(spacing: 2) {
                control("backward.end.fill", "Previous track (or the start of this one)") { player.previous() }
                    .disabled(!player.isLoaded)
                control("gobackward.15", "Back 15 seconds") { player.skip(by: -15) }
                    .disabled(!player.isLoaded)
                Button { player.toggle(tracks, title: target?.title ?? "", cover: cover) } label: {
                    Image(systemName: player.isPlaying(tracks) ? "pause.fill" : "play.fill")
                        .font(.title2)
                        .frame(width: 36, height: 36)
                        .overlay(Circle().strokeBorder(.quaternary))
                        .contentShape(Circle())
                }
                .disabled(tracks.isEmpty)
                .help(player.isPlaying(tracks) ? "Pause" : other ? "Play the selection instead" : "Play from the first track")
                .accessibilityLabel(player.isPlaying(tracks) ? "Pause" : "Play")
                control("goforward.15", "Forward 15 seconds") { player.skip(by: 15) }
                    .disabled(!player.isLoaded)
                control("forward.end.fill", "Next track") { player.next() }
                    .disabled(!player.isLoaded || player.index + 1 >= player.tracks.count)
            }
            .buttonStyle(.borderless)
            VStack(alignment: .leading, spacing: 1) {
                Text(other ? "Playing: \(player.title)" : (target?.title ?? "Nothing selected"))
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(statusLine(isTarget: isTarget || other))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(player.problem == nil ? AnyShapeStyle(.secondaryText) : AnyShapeStyle(Color.problemText))
                    .lineLimit(1)
                    .truncationMode(.middle)
                if (isTarget || other), let track = player.current, player.problem == nil {
                    scrubber(track.duration)
                }
            }
            .frame(maxWidth: 520, alignment: .leading)
            Spacer(minLength: 8)
            if let files = target?.files, !files.isEmpty {
                Text(AudioFile.formatLine(files))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help("The selection's format: kind, bit rate, mono or stereo, sample rate")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    /// Elapsed time, a slider through the current track, and the time left.
    private func scrubber(_ duration: Double) -> some View {
        let shown = scrub.dragging ?? player.position
        return HStack(spacing: 6) {
            Text(Format.clock(shown))
            Slider(value: Binding(get: { min(shown, duration) },
                                  set: { if let to = scrub.set($0) { player.seek(to: to) } }),
                   in: 0...max(duration, 1)) { editing in
                if let to = scrub.editingChanged(editing) { player.seek(to: to) }
            }
            .controlSize(.mini)
            .accessibilityLabel("Position")
            .accessibilityValue("\(Format.clock(shown)) of \(Format.clock(duration))")
            Text(Format.remaining(shown, of: duration))
        }
        .font(.caption2)
        .monospacedDigit()
        .foregroundStyle(.secondaryText)
    }

    private func control(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.callout)
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .help(help)
        .accessibilityLabel(help)
    }

    /// "Track 3 of 12 · Chapter 3" while loaded (the scrubber shows where), else the selection's size.
    private func statusLine(isTarget: Bool) -> String {
        if let problem = player.problem { return problem }
        if isTarget, let track = player.current {
            return "Track \(player.index + 1) of \(player.tracks.count) · \(track.name)"
        }
        guard let target, !target.tracks.isEmpty else { return "Select a book, disc or tracks to listen to them" }
        let count = target.tracks.count
        return "\(Format.counted(count, "track")) · \(Format.clock(target.duration))"
    }
}

struct InspectorView: View {
    let doc: LibraryDocument
    let player: PreviewPlayer

    var body: some View {
        let chapters = doc.selectedChapters
        let files = doc.selectedFiles.filter { !doc.selection.contains(doc.data.chapters[$0.chapter].id) }
        Group {
            if chapters.count == 1, files.isEmpty, let ch = chapters.first {
                chapterView(ch)
            } else if chapters.isEmpty, files.count == 1, let f = files.first {
                fileView(f.file, chapter: doc.data.chapters[f.chapter])
            } else if chapters.isEmpty && files.isEmpty {
                ContentUnavailableView("No Selection", systemImage: "bookmark",
                                       description: Text("Select a chapter or a file to see its details."))
            } else {
                let length = chapters.reduce(0) { $0 + $1.duration } + files.reduce(0) { $0 + $1.file.duration }
                Form {
                    LabeledContent("Length:", value: Format.longDuration(length))
                    LabeledContent("Chapters:", value: "\(chapters.count)")
                    LabeledContent("Files:", value: "\(chapters.reduce(0) { $0 + $1.files.count } + files.count)")
                }
                .formStyle(.columns)
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .background(Color(nsColor: .underPageBackgroundColor).opacity(0.4))
    }

    private func chapterView(_ ch: Chapter) -> some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Form {
                    TextField("Name:", text: Binding(get: { ch.name }, set: { doc.renameChapter(ch.id, to: $0) }))
                    LabeledContent("Length:", value: Format.longDuration(ch.duration))
                    LabeledContent("Files:", value: "\(ch.files.count)")
                }
                .formStyle(.columns)
                playback([doc.previewTrack(ch.name, ch.files)])
            }
            ArtworkWell(image: doc.image(named: ch.artName), placeholder: "Drag Chapter Artwork Here or Double-Click") {
                doc.setChapterArt(ch.id, $0)
            }
            .frame(width: 130, height: 130)
        }
        .padding(16)
    }

    private func fileView(_ file: AudioFile, chapter: Chapter) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Form {
                LabeledContent("Length:", value: Format.longDuration(file.duration))
                LabeledContent("Chapter:", value: chapter.name)
                LabeledContent("Format:", value: file.formatSummary)
            }
            .formStyle(.columns)
            playback([doc.previewTrack(file.name, [file])])
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func playback(_ tracks: [PreviewTrack]) -> some View {
        HStack(spacing: 4) {
            Button { player.skip(by: -15) } label: { Image(systemName: "gobackward.15") }
                .help("Back 15 seconds")
                .accessibilityLabel("Back 15 seconds")
            Button { player.toggle(tracks, title: tracks.first?.name ?? "", cover: doc.cover(of: doc.openBook)) } label: {
                Image(systemName: player.isPlaying(tracks) ? "pause.fill" : "play.fill").frame(width: 18)
            }
            .help(player.isPlaying(tracks) ? "Pause" : "Listen")
            .accessibilityLabel(player.isPlaying(tracks) ? "Pause" : "Listen")
            Button { player.skip(by: 15) } label: { Image(systemName: "goforward.15") }
                .help("Forward 15 seconds")
                .accessibilityLabel("Forward 15 seconds")
        }
        .controlSize(.large)
    }
}
