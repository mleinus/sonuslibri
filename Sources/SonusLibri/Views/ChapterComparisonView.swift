import SwiftUI
import AudiobookCore

/// The book's chapters beside a catalogue's list (AudioSilo's), line by line: names and start
/// times, how far apart the starts are, and which names differ, as the list would be used
/// (split at its times, or its names put on the book's chapters in order). Compared by time, a
/// chapter only the catalogue has can be added to the book's own.
struct ChapterComparisonView: View {
    let ours: [SourceChapter]
    let theirs: [SourceChapter]
    let source: String
    let inOrder: Bool
    /// Puts chapter `j` of `theirs` in the book.
    var add: ((Int) -> Void)? = nil

    var body: some View {
        let lines = ChapterComparison.compare(ours: ours, theirs: theirs, inOrder: inOrder)
        VStack(alignment: .leading, spacing: 8) {
            Text("Your Chapters and \(source)'s").font(.headline)
            Text(ChapterComparison.summary(lines, source: source, inOrder: inOrder))
                .font(.callout)
                .foregroundStyle(.secondaryText)
            ScrollView {
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
                    GridRow {
                        Color.clear.gridCellUnsizedAxes([.horizontal, .vertical]).frame(width: 16)
                        Text("Your chapter")
                        Text("Starts").gridColumnAlignment(.trailing)
                        Text("\(source)")
                        Text("Starts").gridColumnAlignment(.trailing)
                        Text("Apart").gridColumnAlignment(.trailing)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondaryText)
                    Divider()
                    // Rows known by the chapters on them, so an added chapter doesn't hand its
                    // row's place to another one's.
                    ForEach(Array(lines.enumerated()), id: \.element) { index, line in
                        row(line, start: inOrder ? nil : ChapterComparison.startInBook(ofLine: index, in: lines, theirs: theirs))
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(minHeight: 120, maxHeight: 420)
            Text(inOrder
                 ? "Names only: \(source)'s names go on your chapters in order, and your times stay."
                 : "Split at their times: chapters starting within \(Int(ChapterComparison.tolerance)) s of each other are taken as the same break.")
                .font(.caption)
                .foregroundStyle(.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            if add != nil, !inOrder, lines.contains(where: { $0.ours == nil }) {
                Text("Add puts a chapter your list is missing in where it starts, cutting the chapter it falls in. Undo takes it back.")
                    .font(.caption)
                    .foregroundStyle(.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(width: 640)
    }

    /// `start`: where in the book a chapter only the catalogue has would go, when it can be added.
    @ViewBuilder private func row(_ line: ChapterMatch, start: Double?) -> some View {
        let mine = line.ours.map { ours[$0] }, other = line.theirs.map { theirs[$0] }
        GridRow {
            symbol(line)
            if mine == nil, let other, let j = line.theirs, let start, let add {
                HStack(spacing: 6) {
                    Text("Not in yours").italic().foregroundStyle(.secondaryText)
                    Button("Add") { add(j) }
                        .controlSize(.small)
                        .help("Add “\(other.title)” to your chapters, starting at \(Format.clock(start))")
                }
                .frame(maxWidth: 190, alignment: .leading)
                // Where it would start in the book.
                Text(Format.clock(start)).monospacedDigit().italic().foregroundStyle(.secondaryText)
            } else {
                name(mine?.title, missing: "Not in yours")
                Text(mine.map { Format.clock($0.start) } ?? "").monospacedDigit().foregroundStyle(.secondaryText)
            }
            name(other?.title, missing: "Not in \(source)", differs: mine != nil && other != nil && !line.sameName)
            Text(other.map { Format.clock($0.start) } ?? "").monospacedDigit().foregroundStyle(.secondaryText)
            Text(line.offset.map(Self.apart) ?? "")
                .monospacedDigit()
                .foregroundStyle(line.offset.map { abs($0) > ChapterComparison.tolerance } == true ? AnyShapeStyle(Color.warningText) : AnyShapeStyle(.secondary))
        }
        .font(.callout)
    }

    private func symbol(_ line: ChapterMatch) -> some View {
        let (name, tint, help): (String, Color, String) = switch (line.ours, line.theirs) {
        case (nil, _): ("plus.circle", .secondary, "Only in \(source)")
        case (_, nil): ("minus.circle", .secondary, "Only in your chapters")
        default: line.sameName ? ("checkmark.circle.fill", .green, "Same name") : ("pencil.circle.fill", .orange, "The names differ")
        }
        return Image(systemName: name).foregroundStyle(tint).help(help).accessibilityLabel(help)
    }

    private func name(_ text: String?, missing: String, differs: Bool = false) -> some View {
        Text(text ?? missing)
            .foregroundStyle(text == nil ? AnyShapeStyle(.secondaryText) : differs ? AnyShapeStyle(Color.warningText) : AnyShapeStyle(.primary))
            .italic(text == nil)
            .lineLimit(1)
            .truncationMode(.middle)
            .frame(maxWidth: 190, alignment: .leading)
            .help(text ?? "")
    }

    /// The gap between two starts: "same", "+3 s", "−1:12".
    static func apart(_ seconds: Double) -> String {
        if abs(seconds) < 0.5 { return "same" }
        let sign = seconds > 0 ? "+" : "−"
        return abs(seconds) < 60 ? "\(sign)\(Int(abs(seconds).rounded())) s" : sign + Format.clock(abs(seconds))
    }
}

/// The comparison for the open book, reading its chapters from the document, so a chapter added
/// here shows at once and the next Add works from the chapters as they are then.
struct BookChapterComparison: View {
    let doc: LibraryDocument
    let theirs: [SourceChapter]
    let source: String
    let inOrder: Bool

    var body: some View {
        ChapterComparisonView(ours: ChapterComparison.timeline(doc.data.chapters), theirs: theirs, source: source, inOrder: inOrder) { j in
            doc.addMissingChapter(j, of: theirs)
        }
    }
}
