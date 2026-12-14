import SwiftUI
import AudiobookCore

/// Every heading heard in a book: a tick to use it, where its chapter starts, its name to type
/// over, and what the reader said there, so a wrong one shows at a glance. What is left out or
/// renamed is kept by the hearing queue (`ChapterHearing.edits`) until the headings are used.
struct HeadingList: View {
    let doc: LibraryDocument
    let book: UUID
    let headings: [HeardChapter]

    var body: some View {
        let hearing = doc.chapterHearing
        let edits = hearing.edits[book] ?? HeadingEdits()
        let spoken = hearing.spokenTitles && ChapterSpotter.hasSpokenTitles(headings)
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text("Use").frame(width: 26, alignment: .leading)
                Text("Starts at").frame(width: 62, alignment: .trailing)
                Text("Chapter name").frame(width: 210, alignment: .leading)
                Text("What the reader said there")
                Spacer(minLength: 0)
                if !edits.isEmpty {
                    Button("Undo Changes") { hearing.edits[book] = nil }
                        .buttonStyle(.link)
                        .help("Use every heading again, with the names as heard")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondaryText)
            ForEach(headings) { heading in
                let heard = heading.name(withSpokenTitle: spoken)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Toggle("Use \(heard)", isOn: Binding(
                        get: { !edits.skipped.contains(heading.id) },
                        set: { on in
                            var changed = hearing.edits[book] ?? HeadingEdits()
                            if on { changed.skipped.remove(heading.id) } else { changed.skipped.insert(heading.id) }
                            hearing.edits[book] = changed.isEmpty ? nil : changed
                        }))
                        .labelsHidden()
                        .toggleStyle(.checkbox)
                        .frame(width: 26, alignment: .leading)
                    Text(Format.clock(heading.start)).monospacedDigit().foregroundStyle(.secondaryText)
                        .frame(width: 62, alignment: .trailing)
                    TextField("Chapter name", text: Binding(
                        get: { edits.names[heading.id] ?? heard },
                        set: { typed in
                            var changed = hearing.edits[book] ?? HeadingEdits()
                            changed.names[heading.id] = typed == heard ? nil : typed
                            hearing.edits[book] = changed.isEmpty ? nil : changed
                        }), prompt: Text(heard))
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                        .frame(width: 210)
                        .disabled(edits.skipped.contains(heading.id))
                    Text("“\(heading.heard)”").foregroundStyle(.secondaryText).lineLimit(1).truncationMode(.tail)
                        .help("Heard at \(Format.clock(heading.start)): “\(heading.heard)”")
                }
                .font(.callout)
                .opacity(edits.skipped.contains(heading.id) ? 0.5 : 1)
            }
        }
    }
}
