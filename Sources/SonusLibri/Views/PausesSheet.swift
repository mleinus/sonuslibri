import SwiftUI
import AudiobookCore
import PlatformMac

/// Find Chapters from Pauses (#9), for a book whose reader doesn't say the chapter headings and
/// that no catalogue lists: the book's levels are measured once (nothing is played), then the
/// longest pauses, a chapter's length apart, are suggested as chapter starts. The two sliders
/// change the suggestion at once; each start can be heard, and left out, before they are used.
struct PausesSheet: View {
    let doc: LibraryDocument
    @Environment(\.dismiss) private var dismiss
    @ViewState private var model = PausesModel()

    private var book: Book { doc.data.book }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Find Chapters from Pauses").font(.headline)
            Text("For a book whose reader doesn't say the chapter headings: readers pause longer between chapters than between "
                 + "paragraphs, so chapters can start at the longest pauses in “\(book.displayTitle)”. Its sound is measured "
                 + "(nothing is played); then choose how long a pause and a chapter must be.")
                .font(.callout)
                .foregroundStyle(.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            settings
            Group {
                switch model.state {
                case .measuring: measuring
                case .done: results
                case .failed(let message): Text(message).font(.callout).foregroundStyle(.secondaryText)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .frame(height: 300)
            buttons
        }
        .padding(20)
        .frame(width: 620)
        .task {
            if DemoBooks.mode == "pauses" { model.demo(bookLength: book.duration) } else { await model.measure(book, doc: doc) }
        }
        .onDisappear { model.cancel.set() }
    }

    private var settings: some View {
        Form {
            LabeledContent("Shortest pause:") {
                HStack {
                    Slider(value: $model.shortestPause, in: 1...6, step: 0.1).frame(width: 260)
                    Text(String(format: "%.1f s", model.shortestPause)).monospacedDigit().frame(width: 48, alignment: .trailing)
                }
            }
            .help("Pauses shorter than this don't start a chapter. Raise it when chapters start mid-chapter; lower it when chapters are missed.")
            LabeledContent("Shortest chapter:") {
                HStack {
                    Slider(value: $model.shortestChapterMinutes, in: 1...30, step: 1).frame(width: 260)
                    Text("\(Int(model.shortestChapterMinutes)) min").monospacedDigit().frame(width: 48, alignment: .trailing)
                }
            }
            .help("No two chapters start closer together than this; of pauses closer than that, the longest is taken.")
        }
        .disabled(model.state != .done)
    }

    private var measuring: some View {
        VStack(alignment: .leading, spacing: 8) {
            ProgressView(value: model.fraction)
            Text(model.message).font(.callout).monospacedDigit().lineLimit(1)
        }
    }

    @ViewBuilder private var results: some View {
        let starts = model.starts(bookLength: book.duration)
        if starts.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(model.pauses.isEmpty ? "No pauses were found in the book." : "No pause is long enough for these settings.")
                Text(model.pauses.isEmpty ? "The book may have music or room sound under the reading."
                     : "Lower the shortest pause or the shortest chapter. The longest pause in the book is \(String(format: "%.1f", model.longest)) s.")
                    .foregroundStyle(.secondaryText)
            }
            .font(.callout)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                let chosen = starts.filter { !model.left.contains($0) }
                Text("\(chosen.count + 1) chapters, at pauses of \(model.range(chosen)) · the book now has \(Format.counted(book.chapters.count, "chapter"))")
                    .font(.callout).foregroundStyle(.secondaryText)
                List {
                    row(nil, number: 1)
                    ForEach(Array(starts.enumerated()), id: \.element) { i, pause in
                        row(pause, number: starts[..<i].filter { !model.left.contains($0) }.count + 2)
                    }
                }
                .listStyle(.bordered(alternatesRowBackgrounds: true))
            }
        }
    }

    /// What VoiceOver calls a row's tick box, which has no words of its own beside it.
    nonisolated static func tickName(number: Int, start: String) -> String { "Chapter \(number) at \(start)" }

    /// A chapter start: whether to use it, where it is, the pause before it, and a button to
    /// hear the start of the chapter.
    private func row(_ pause: Pause?, number: Int) -> some View {
        let at = pause?.chapterStart ?? 0
        let used = pause.map { !model.left.contains($0) } ?? true
        return HStack(spacing: 10) {
            Toggle("", isOn: Binding(get: { used }, set: { on in
                guard let pause else { return }
                if on { model.left.remove(pause) } else { model.left.insert(pause) }
            }))
            .labelsHidden()
            .accessibilityLabel(Self.tickName(number: number, start: Format.clock(at)))
            .disabled(pause == nil)
            Text(Format.clock(at)).monospacedDigit().frame(width: 70, alignment: .leading)
            Text(used ? "Chapter \(number)" : "Left out").foregroundStyle(used ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondaryText))
            Spacer()
            if let pause {
                Text(String(format: "%.1f s pause", pause.duration)).monospacedDigit().foregroundStyle(.secondaryText)
            }
            let track = doc.previewTrack(at: at, seconds: 20, name: "Chapter \(number)")
            Button {
                if let track { doc.preview.toggle([track], title: book.displayTitle, cover: doc.cover(of: book)) }
            } label: {
                Image(systemName: track.map { doc.preview.isPlaying([$0]) } == true ? "pause.fill" : "play.fill")
            }
            .buttonStyle(.borderless)
            .disabled(track == nil)
            .help("Hear the first 20 seconds of this chapter")
            .accessibilityLabel("Hear the start of chapter \(number)")
        }
        .font(.callout)
    }

    private var buttons: some View {
        HStack {
            HelpButton(topic: HelpTopic.sheet(.pauses))
            if model.state == .done {
                Text("Its chapters become these; Undo brings the old ones back.")
                    .font(.caption).foregroundStyle(.secondaryText).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
            if model.state == .done {
                let chosen = model.starts(bookLength: book.duration).filter { !model.left.contains($0) }
                Button("Use \(chosen.count + 1) Chapters") {
                    doc.applyChapterMarks(PauseFinder.marks(chosen, bookLength: book.duration), source: ChapterState.pausesSource)
                    doc.status = StatusNote(text: "\(chosen.count + 1) chapters from pauses: “\(book.displayTitle)”")
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(chosen.isEmpty)
            }
        }
    }
}

/// The book's pauses, measured once; the chapter starts follow the sliders.
@Observable
final class PausesModel {
    enum State: Equatable { case measuring, done, failed(String) }

    var state = State.measuring
    var fraction = 0.0
    var message = "Measuring…"
    var pauses: [Pause] = []
    var shortestPause = 2.0
    var shortestChapterMinutes = 5.0
    /// Starts unticked in the list.
    var left = Set<Pause>()
    @ObservationIgnored let cancel = CancelFlag()

    var longest: Double { pauses.map(\.duration).max() ?? 0 }

    func starts(bookLength: Double) -> [Pause] {
        PauseFinder.chapterStarts(pauses, bookLength: bookLength, shortestPause: shortestPause, shortestChapter: shortestChapterMinutes * 60)
    }

    func range(_ starts: [Pause]) -> String {
        let lengths = starts.map(\.duration)
        guard let low = lengths.min(), let high = lengths.max() else { return "–" }
        return low == high ? String(format: "%.1f s", low) : String(format: "%.1f–%.1f s", low, high)
    }

    /// `--demo-books pauses`: made-up pauses (a chapter pause every 20 minutes or so, and
    /// shorter ones between), for pictures of the sheet without audio.
    func demo(bookLength: Double) {
        var made: [Pause] = []
        var t = 40.0, n = 0
        while t < bookLength - 60 {
            n += 1
            let chapter = n % 23 == 0
            made.append(Pause(start: t, duration: chapter ? 4.2 + Double(n % 4) / 10 : 1 + Double(n % 15) / 10))
            t += 53
        }
        pauses = made
        shortestPause = PauseFinder.suggestedShortestPause(made, bookLength: bookLength)
        fraction = 1
        state = .done
    }

    @MainActor
    func measure(_ book: Book, doc: LibraryDocument) async {
        let files = book.chapters.flatMap(\.files)
        let total = max(1, book.duration)
        var found: [Pause] = []
        var offset = 0.0
        for (i, file) in files.enumerated() {
            message = "Measuring file \(i + 1) of \(files.count) · \(Format.clock(offset)) of \(Format.clock(book.duration))"
            let url = doc.audioURL(file), start = file.startInFile, seconds = file.duration, cancel = cancel, base = offset
            do {
                let levels = try await Task.detached {
                    try await AudioLevels.levels(of: url, from: start, seconds: seconds, cancel: cancel) { f in
                        Task { @MainActor in self.fraction = (base + f * seconds) / total }
                    }
                }.value
                found += PauseFinder.pauses(levels: levels, offset: offset)
            } catch WriterError.canceled {
                return
            } catch {
                state = .failed("“\(file.name)” couldn't be measured: \(error.localizedDescription)")
                return
            }
            offset += file.duration
        }
        pauses = PauseFinder.joined(found)
        shortestPause = PauseFinder.suggestedShortestPause(pauses, bookLength: book.duration)
        fraction = 1
        state = .done
    }
}

extension LibraryDocument {
    /// `seconds` of the open book from `at` on its timeline, as a track to hear.
    func previewTrack(at: Double, seconds: Double, name: String) -> PreviewTrack? {
        var offset = 0.0
        for file in data.book.chapters.flatMap(\.files) {
            if at < offset + file.duration {
                var clip = PreviewClip(audioURL(file), file)
                clip.start += at - offset
                clip.duration = min(seconds, offset + file.duration - at)
                return PreviewTrack(name: name, clips: [clip])
            }
            offset += file.duration
        }
        return nil
    }
}
