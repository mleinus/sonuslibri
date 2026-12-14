import SwiftUI
import AudiobookCore

/// The book's length and chapters as a bar, and under it a catalogue recording's (AudioSilo's)
/// on the same scale in a quieter colour, a segment per chapter (its name on hover). Seen at a
/// glance: whether the two are the same length, and whether their breaks fall in the same
/// places; chapters that don't line up with the other list are drawn in orange.
struct ChapterTimelineBar: View {
    let ours: [SourceChapter]
    var theirs: [SourceChapter]?
    var source: String?

    private static let trackHeight: CGFloat = 20

    var body: some View {
        let ourLength = Self.length(ours)
        let theirLength = theirs.map(Self.length) ?? 0
        let scale = max(ourLength, theirLength, 1)
        // Where the shorter one ends, marked across the longer one when they differ noticeably,
        // in the text colour so it shows over orange chapters too.
        let shorter = theirs == nil || abs(ourLength - theirLength) <= ChapterComparison.tolerance ? nil : min(ourLength, theirLength)
        let off = theirs.map { ChapterComparison.offTimes(ours: ours, theirs: $0) } ?? ([], [])
        VStack(alignment: .leading, spacing: 4) {
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
                track("Yours", ours, length: ourLength, scale: scale, marker: ourLength > theirLength ? shorter : nil,
                      fill: AnyShapeStyle(.tint), off: off.ours, offFill: AnyShapeStyle(.orange))
                if let theirs {
                    track(source ?? "Catalogue", theirs, length: theirLength, scale: scale, marker: theirLength > ourLength ? shorter : nil,
                          fill: AnyShapeStyle(Color.secondary.opacity(0.35)), off: off.theirs, offFill: AnyShapeStyle(Color.orange.opacity(0.5)))
                }
            }
            if !off.ours.isEmpty || !off.theirs.isEmpty {
                Label {
                    Text("Chapters that start or end more than \(Int(ChapterComparison.tolerance)) s from the other list's")
                } icon: {
                    RoundedRectangle(cornerRadius: 2).fill(.orange).frame(width: 10, height: 10)
                }
                .font(.caption)
                .foregroundStyle(.secondaryText)
                .padding(.leading, 104)
            }
        }
    }

    private static func length(_ list: [SourceChapter]) -> Double {
        list.last.map { $0.start + $0.duration } ?? 0
    }

    private func track(_ name: String, _ list: [SourceChapter], length: Double, scale: Double, marker: Double?,
                       fill: AnyShapeStyle, off: Set<Int>, offFill: AnyShapeStyle) -> some View {
        GridRow {
            VStack(alignment: .trailing, spacing: 0) {
                Text(name).font(.caption.weight(.semibold)).lineLimit(1)
                Text("\(Format.clock(length)) · \(list.count)")
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.secondaryText)
            }
            .frame(width: 96, alignment: .trailing)
            .gridColumnAlignment(.trailing)
            GeometryReader { geo in
                let perSecond = geo.size.width / scale
                ZStack(alignment: .leading) {
                    // The empty track shows how much shorter this one is than the longer.
                    RoundedRectangle(cornerRadius: Corner.small).fill(.quaternary.opacity(0.5))
                    ForEach(Array(list.enumerated()), id: \.offset) { index, chapter in
                        Rectangle()
                            .fill(off.contains(index) ? offFill : fill)
                            .frame(width: max(1, chapter.duration * perSecond - 1))
                            .help("\(chapter.title)\nStarts \(Format.clock(chapter.start)) · \(Format.clock(chapter.duration)) long"
                                  + (off.contains(index) ? "\nDoesn't line up with the other list" : ""))
                            .offset(x: chapter.start * perSecond)
                    }
                    if let marker {
                        Rectangle()
                            .fill(.primary)
                            .frame(width: 2)
                            .offset(x: marker * perSecond - 1)
                            .help("The other one ends here, at \(Format.clock(marker))")
                    }
                }
                .clipShape(.rect(cornerRadius: Corner.small))
            }
            .frame(height: Self.trackHeight)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name): \(Format.clock(length)), \(Format.counted(list.count, "chapter"))")
    }
}
