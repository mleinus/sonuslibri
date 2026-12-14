import SwiftUI
import AudiobookCore

/// Choose Cover: every cover the cover plugins find for the book, best first, with its size and
/// where it is from. Clicking one and Use Cover (or double-clicking it) makes it the book's cover.
struct ChooseCoverSheet: View {
    let doc: LibraryDocument
    @Environment(\.dismiss) private var dismiss
    @ViewState private var covers: [CoverSearch.Fetched] = []
    @ViewState private var searching = true
    @ViewState private var picked: String?

    private var book: Book { doc.data.book }
    private var providers: [any CoverProvider] { Plugins.shared.enabled((any CoverProvider).self) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Choose a Cover").font(.headline)
            Text(book.metadata.title.isEmpty ? "Give the book a title first: covers are looked for by title and author."
                 : "Covers of “\(book.metadata.title)”\(book.metadata.author.isEmpty ? "" : " by \(book.metadata.author)") from "
                    + "\(providers.map(\.name).joined(separator: ", ")). The best for an audiobook (large and square) is first.")
                .font(.callout)
                .foregroundStyle(.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            Group {
                if searching {
                    ProgressView("Looking for covers…").frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if covers.isEmpty {
                    ContentUnavailableView {
                        Label(providers.isEmpty ? "No Cover Plugins Are On" : "No Covers Found", systemImage: "photo.on.rectangle.angled")
                    } description: {
                        Text((providers.isEmpty ? "Turn a catalogue on in Settings → Metadata. " : "")
                             + "Or use a picture of your own: a scan or photo of the box, or a cover saved from a web page.")
                    }
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 14) {
                            ForEach(covers, id: \.candidate.id) { tile($0) }
                        }
                        .padding(4)
                    }
                }
            }
            .frame(height: 430)
            HStack {
                HelpButton(topic: HelpTopic.sheet(.chooseCover))
                Button("Choose a Picture…") { chooseFile() }
                    .help("Use a picture file of your own: a scan, a photo or a saved cover")
                Text(verbatim: largest == 0 ? "" : "Larger pictures are kept at \(largest) × \(largest) at most.")
                    .font(.caption)
                    .foregroundStyle(.secondaryText)
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Use Cover") { use(picked) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(picked == nil)
            }
        }
        .padding(20)
        .frame(width: 720)
        .task { await search() }
    }

    private func tile(_ cover: CoverSearch.Fetched) -> some View {
        let id = cover.candidate.id
        return VStack(spacing: 4) {
            Group {
                if let image = NSImage(data: cover.data) {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                } else {
                    Image(systemName: "photo").foregroundStyle(.secondaryText)
                }
            }
            .frame(height: 150)
            Text(verbatim: cover.size.map { "\($0.width) × \($0.height)" } ?? "size unknown").font(.caption).monospacedDigit()
            Text(([cover.candidate.source] + (cover.candidate.note.isEmpty ? [] : [cover.candidate.note])).joined(separator: " · "))
                .font(.caption2)
                .foregroundStyle(.secondaryText)
                .lineLimit(2)
                .multilineTextAlignment(.center)
        }
        .padding(6)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: Corner.large).fill(picked == id ? Color.accentColor.opacity(0.18) : .clear))
        .overlay(RoundedRectangle(cornerRadius: Corner.large).strokeBorder(picked == id ? Color.accentColor : .clear, lineWidth: 2))
        .contentShape(.rect(cornerRadius: Corner.large))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(picked == id ? [.isButton, .isSelected] : .isButton)
        .onTapGesture(count: 2) { use(id) }
        .onTapGesture { picked = id }
        .help("\(cover.candidate.imageURL.host() ?? "")")
    }

    private func search() async {
        defer { searching = false }
        let title = book.metadata.title.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return }
        let query = CoverQuery(title: DiscMatch.stripDisc(title), author: book.metadata.author, isbns: book.metadata.isbnList)
        covers = CoverSearch.ranked(await CoverSearch.fetch(await CoverSearch.find(query, with: providers)))
        picked = covers.first?.candidate.id
    }

    private var largest: Int { AppSettings.shared.largestPicture }

    private func chooseFile() {
        ArtworkWell.choosePicture { data in
            doc.setCoverArt(data)
            doc.status = StatusNote(text: "Cover from a picture of your own")
            dismiss()
        }
    }

    private func use(_ id: String?) {
        guard let cover = covers.first(where: { $0.candidate.id == id }) else { return }
        doc.setCoverArt(cover.data)
        doc.status = StatusNote(text: "Cover from \(cover.candidate.source)")
        dismiss()
    }
}
