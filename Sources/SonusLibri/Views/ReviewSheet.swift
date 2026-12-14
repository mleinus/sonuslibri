import SwiftUI
import AudiobookCore

/// Review: what preparing a book found for it, in one look. Its title and author to type
/// over, the book the catalogues gave for it, its cover, what else would be filled in, and its
/// chapters compared with the catalogue's recording. Return uses what is shown and goes on to
/// the next book waiting (one Undo takes a book's review back); Skip leaves a book waiting.
/// Nothing was filled in before this, and only what the book has nothing for is filled in now,
/// except the title and author typed here.
struct ReviewSheet: View {
    let doc: LibraryDocument
    @Environment(\.dismiss) private var dismiss
    @ViewState private var title = ""
    @ViewState private var author = ""
    /// What the fields held when the catalogues were last searched.
    @ViewState private var searched = (title: "", author: "")
    /// What to do about the chapters, when the person chose; else the first that applies.
    @ViewState private var choice: ReviewChapterChoice?
    @ViewState private var unfolded = false
    @ViewState private var searching = false
    @ViewState private var using = false
    /// The last search couldn't reach the catalogues: the match shown is from before it.
    @ViewState private var unreachable = false
    /// The book the fields were loaded for.
    @ViewState private var loaded: UUID?

    private var book: Book? { doc.review?.current.flatMap { id in doc.data.books.first { $0.id == id } } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let book, let session = doc.review {
                content(book, session)
            } else {
                ContentUnavailableView("No Books Are Waiting", systemImage: "waveform",
                                       description: Text("Books you add are prepared by themselves and wait here when they are ready. Find Chapters prepares the selected books."))
                    .frame(height: 260)
                HStack {
                    HelpButton(topic: HelpTopic.sheet(.review))
                    Spacer()
                    Button("Close", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                }
            }
        }
        .padding(20)
        .frame(width: 680)
        .onAppear { load() }
        .onChange(of: doc.review?.current) { load() }
    }

    // MARK: What is shown

    /// What the review of a book works from, read afresh as the catalogues answer.
    private struct Shown {
        var match: BookResult?
        var opening: HeardOpening?
        var list: CatalogueChapterList?
        /// Every heading heard; nil while a file isn't analysed.
        var headings: [HeardChapter]?
        /// How many chapters the headings make, as they would be used.
        var found: Int
        var concerns: [String]
        var options: [ReviewChapterChoice]
    }

    private func shown(_ book: Book) -> Shown {
        let found = doc.prepared(book)
        let hearing = doc.chapterHearing
        let all = book.headingsSetAside == true ? [] : ChapterSpotter.heardInBook(book.chapters)?.headings
        let marks = (all?.isEmpty ?? true) ? 0 : hearing.chapters(for: book).count
        let list = doc.suggestedChapters(for: book)
        let concerns = marks > 0 ? ChapterSpotter.gaps(in: hearing.headings(for: book) ?? []) : []
        return Shown(match: found.notThisBook == true ? nil : found.suggested, opening: doc.detectedOpening(of: book), list: list,
                     headings: book.headingsSetAside == true ? [] : all, found: marks, concerns: concerns,
                     options: ReviewChapters.choices(headings: marks, listCount: list?.marks.count, chapterCount: book.chapters.count,
                                                     existing: doc.existingChapters(of: book), concerns: !concerns.isEmpty))
    }

    private func load() {
        guard let book, loaded != book.id else { return }
        loaded = book.id
        let fields = doc.reviewFields(for: book)
        title = fields.title
        author = fields.author
        searched = fields
        if let typed = doc.review?.typed, typed.book == book.id, typed.title == fields.title, typed.author == fields.author,
           typed.searched.count == 2 {
            searched = (typed.searched[0], typed.searched[1])
        }
        doc.review?.typed = nil
        choice = nil
        unfolded = false
        searching = false
        using = false
        unreachable = false
    }

    private var fieldsChanged: Bool {
        func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespaces) }
        return trimmed(title) != trimmed(searched.title) || trimmed(author) != trimmed(searched.author)
    }

    @ViewBuilder
    private func content(_ book: Book, _ session: ReviewSession) -> some View {
        let shown = shown(book)
        let busy = using || searching
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("Review").font(.title2).fontWeight(.semibold)
            if session.books.count > 1 {
                Text("book \(session.index + 1) of \(session.books.count)").font(.title3).foregroundStyle(.secondaryText).monospacedDigit()
            }
        }
        HStack(alignment: .top, spacing: 16) {
            VStack(spacing: 6) {
                cover(book, shown.match)
                Button("Other Covers…") { detour(.chooseCover, book) }
                    .buttonStyle(.linkTarget)
                    .font(.callout)
                    .help("Choose Cover: search for this book's cover, or pick a picture file. You come back here afterwards.")
            }
            VStack(alignment: .leading, spacing: 8) {
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 8, verticalSpacing: 8) {
                    GridRow {
                        Text("Title:").gridColumnAlignment(.trailing)
                        TextField("Title", text: $title, prompt: Text("Title")).labelsHidden().accessibilityLabel("Title")
                    }
                    GridRow {
                        Text("Author:")
                        HStack(spacing: 8) {
                            TextField("Author", text: $author, prompt: Text("Author")).labelsHidden().accessibilityLabel("Author")
                            if fieldsChanged {
                                Button("Search Again") { search(book) }.keyboardShortcut(.defaultAction).disabled(busy)
                                    .help("Search the catalogues for this title and author")
                            } else {
                                Button("Search Again") { search(book) }.disabled(busy || title.trimmingCharacters(in: .whitespaces).isEmpty)
                                    .help("Search the catalogues for this title and author")
                            }
                        }
                    }
                }
                .textFieldStyle(.roundedBorder)
                matchLine(book, shown)
                if let said = shown.opening?.said, !said.isEmpty {
                    Text("Detected in the audio: “\(said)”").font(.callout).foregroundStyle(.secondaryText).lineLimit(1).truncationMode(.tail)
                        .help("What the Mac heard at the start of the book: “\(said)”")
                }
                let fills = willFill(book, shown)
                if !fills.isEmpty {
                    Text("Will also fill in: \(fills.joined(separator: " · "))").font(.callout).foregroundStyle(.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        Divider()
        chapters(book, shown)
        HStack {
            HelpButton(topic: HelpTopic.sheet(.review))
            Button("Skip") { doc.advanceReview(from: book.id, filled: false) }.disabled(busy)
                .help("Leave this book waiting, as it is, and go on to the next")
            Spacer()
            if shown.match != nil {
                Button("Not This Book") { doc.setSuggestedBookAside(inBook: book.id) }.disabled(busy)
                    .help("The catalogues' book isn't this one: put it away. The title and author stay as typed, to search again or to use without a match.")
            }
            let last = session.index >= session.books.count - 1
            if fieldsChanged {
                Button(last ? "Use" : "Use and Next") { use(book, shown) }.disabled(busy)
                    .help("Give the book what is shown here. Undo takes it back.")
            } else {
                Button(last ? "Use" : "Use and Next") { use(book, shown) }.keyboardShortcut(.defaultAction).disabled(busy)
                    .help("Give the book what is shown here. Undo takes it back.")
            }
        }
        .background { Button("Close") { dismiss() }.keyboardShortcut(.cancelAction).hidden() }
    }

    /// The book's own cover, else the match's, which Use fills in.
    @ViewBuilder
    private func cover(_ book: Book, _ match: BookResult?) -> some View {
        if book.coverArtName == nil, let url = match?.thumbnailURL ?? match?.coverURL {
            AsyncImage(url: url) { image in
                image.resizable().aspectRatio(contentMode: .fit)
            } placeholder: {
                CoverArt(doc.cover(of: book), corner: Corner.small)
            }
            .frame(width: 120, height: 120)
            .clipShape(.rect(cornerRadius: Corner.small))
            .accessibilityLabel("The cover from \(match?.source ?? "the catalogue")")
        } else {
            CoverArt(doc.cover(of: book), corner: Corner.small).frame(width: 120, height: 120)
        }
    }

    /// The book the catalogues gave: where it is from, its series and the book's number in it,
    /// its year; and its own spelling of the title and author when the fields differ.
    @ViewBuilder
    private func matchLine(_ book: Book, _ shown: Shown) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if searching || doc.isLookingUp(book.id) {
                ProgressView().controlSize(.small)
                Text("Searching the catalogues…").foregroundStyle(.secondaryText)
            } else if unreachable {
                Label(shown.match.map { "Couldn't reach the catalogues. Still: \(Self.describe($0))" } ?? "Couldn't reach the catalogues",
                      systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.warningText).lineLimit(1).truncationMode(.tail)
                    .help("The search didn't get through, so nothing changed. Check the connection and Search Again.")
            } else if let match = shown.match {
                Text("Match: \(Self.describe(match))").lineLimit(1).truncationMode(.tail)
            } else {
                Text("No match in the catalogues").foregroundStyle(.secondaryText)
            }
            Spacer(minLength: 8)
            Button("Other Matches…") { detour(.findInfo, book) }
                .buttonStyle(.linkTarget)
                .help("Fetch Metadata: see everything the catalogues have for this title and author, and choose from it. You come back here afterwards.")
        }
        .font(.callout)
        if let match = shown.match, !searching {
            let written = (title: BookSuggestion.bookTitle(match.title), author: BookSuggestion.bookAuthor(match.author))
            let differs = (!title.isEmpty && title != written.title) || (!author.isEmpty && !written.author.isEmpty && author != written.author)
            if differs {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(match.source) writes it “\(written.title)”\(written.author.isEmpty ? "" : " by \(written.author)")")
                        .foregroundStyle(.secondaryText).lineLimit(1).truncationMode(.tail)
                    Button("Use This Spelling") {
                        title = written.title
                        if !written.author.isEmpty { author = written.author }
                        searched = (title, author)
                    }
                    .buttonStyle(.linkTarget)
                    .help("Put the catalogue's title and author in the fields")
                }
                .font(.callout)
            }
        }
    }

    /// "AudioSilo · The Foundry, Book 1 · 2021".
    static func describe(_ match: BookResult) -> String {
        var parts = [match.source]
        if let series = match.series, !series.trimmingCharacters(in: .whitespaces).isEmpty {
            let number = match.seriesNumber?.trimmingCharacters(in: .whitespaces) ?? ""
            parts.append(number.isEmpty ? series : "\(series), Book \(number)")
        }
        if let year = match.year { parts.append(String(year)) }
        return parts.joined(separator: " · ")
    }

    /// The details Use would fill in besides the title and author: what the book has nothing
    /// for and the match (or, without one, what was heard) has.
    private func willFill(_ book: Book, _ shown: Shown) -> [String] {
        var metadata = book.metadata
        if !title.isEmpty { metadata.title = title }
        if !author.isEmpty { metadata.author = author }
        guard let match = shown.match else {
            guard let fill = shown.opening?.filling(metadata) else { return [] }
            return (fill.narrators.isEmpty ? [] : ["Read by"]) + (fill.edition == nil ? [] : ["Edition"])
        }
        let sources = metadata.fill(from: match, heard: shown.opening ?? HeardOpening())
        let names: [(BookField, String)] = [(.narrator, "Read by"), (.series, "Series and number"), (.genres, "Genres"), (.year, "Year"),
                                            (.language, "Language"), (.description, "Description")]
        return names.filter { sources[$0.0] != nil }.map(\.1) + (book.coverArtName == nil && match.coverURL != nil ? ["Cover"] : [])
            + (book.discCountToFill(from: match).map { [Self.fillName(discs: $0)] } ?? [])
    }

    /// How the review names the CD set's number of discs among what it fills in.
    nonisolated static func fillName(discs: Int) -> String { "\(discs) discs in the set" }

    // MARK: Chapters

    /// The book's chapters beside the catalogue's recording, and what to use.
    @ViewBuilder
    private func chapters(_ book: Book, _ shown: Shown) -> some View {
        let chosen = choice.flatMap { shown.options.contains($0) ? $0 : nil } ?? shown.options.first ?? .keep
        VStack(alignment: .leading, spacing: 8) {
            Text("Chapters").font(.headline)
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 8, verticalSpacing: 4) {
                GridRow {
                    Text("This book:").foregroundStyle(.secondaryText).gridColumnAlignment(.trailing)
                    Text(ownLine(book, shown)).monospacedDigit()
                }
                if let list = shown.list {
                    GridRow {
                        Text("\(list.source):").foregroundStyle(.secondaryText)
                        HStack(spacing: 0) {
                            let note = list.seconds.map { ReviewChapters.lengthNote(bookSeconds: book.duration, recordingSeconds: $0) }
                            Text((list.seconds.map { "\(Format.playTime(seconds: $0)) · " } ?? "") + Format.counted(list.marks.count, "chapter"))
                            if let note {
                                Text(" · ")
                                Text(note.text).foregroundStyle(note.same ? AnyShapeStyle(.primary) : AnyShapeStyle(Color.warningText))
                            }
                        }
                        .monospacedDigit()
                        .help(list.recording)
                    }
                }
            }
            .font(.callout)
            ForEach(shown.concerns, id: \.self) { concern in
                Label(concern, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.warningText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if shown.headings == nil, let missed = doc.chapterHearing.missed[book.id] {
                Label("\(Format.counted(missed.count, "file")) couldn't be analysed (\(missed.reason))",
                      systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.warningText)
            }
            HStack(spacing: 8) {
                Picker("Use:", selection: Binding(get: { chosen }, set: { choice = $0 })) {
                    ForEach(shown.options, id: \.self) { option in
                        Text(option.title(source: shown.list?.source, headings: shown.found, listCount: shown.list?.marks.count ?? 0)).tag(option)
                    }
                }
                .fixedSize()
                .disabled(shown.options.count < 2)
                Spacer(minLength: 8)
                // Headings with a warning stay unfolded: they are what there is to check.
                if shown.found > 0, shown.concerns.isEmpty {
                    Button(unfolded ? "Show Fewer" : "Check and Change…") {
                        withAnimation(.snappy(duration: 0.25)) { unfolded.toggle() }
                    }
                    .buttonStyle(.linkTarget)
                    .help("Show every heading found with what the reader said there, to leave some out or rename them before using them")
                }
                Menu {
                    if shown.headings == nil {
                        Button("Analyse the Rest") { again(book, everything: false) }
                    }
                    Button("Analyse Again") { again(book, everything: true) }
                    Button("Find Chapters from Pauses…") { detour(.pauses, book) }
                    if shown.found > 0 {
                        Divider()
                        Button("Don't Use These Chapters") {
                            doc.dontUseChapters(inBook: book.id)
                            doc.advanceReview(from: book.id, filled: false)
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle").clickTarget()
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Analyse the book again, find chapters at its pauses, or put the chapters found away")
                .accessibilityLabel("More about the chapters")
            }
            if shown.found > 0, unfolded || !shown.concerns.isEmpty, let headings = shown.headings {
                ScrollView {
                    HeadingList(doc: doc, book: book.id, headings: headings).padding(.trailing, 4)
                }
                .frame(maxHeight: 220)
                if ChapterSpotter.hasSpokenTitles(headings) {
                    Toggle("Name chapters with the titles the reader says (“Chapter 1: Reenlisting”)", isOn: Binding(
                        get: { doc.chapterHearing.spokenTitles }, set: { doc.chapterHearing.spokenTitles = $0 }))
                        .font(.callout)
                        .help("Untick when the words after the numbers are the start of the text rather than titles: chapters are then just “Chapter 2”.")
                }
            }
        }
    }

    /// "2 h 20 min · 2 chapters, one per file · 14 chapters found by analysing".
    private func ownLine(_ book: Book, _ shown: Shown) -> String {
        [Format.playTime(seconds: book.duration), book.chapterState().text,
         ReviewChapters.heardNote(found: shown.found, analysed: shown.headings != nil, putAway: book.headingsSetAside == true)]
            .joined(separator: " · ")
    }

    // MARK: What the buttons do

    private func search(_ book: Book) {
        searching = true
        unreachable = false
        let asked = (title: title, author: author)
        Task {
            let outcome = await doc.searchAgain(title: asked.title, author: asked.author, inBook: book.id)
            guard loaded == book.id else { return }
            searching = false
            // Not searched for, when the catalogues couldn't be reached: Search Again stays the Return key.
            if outcome == .unreachable { unreachable = true } else { searched = asked }
            choice = nil
        }
    }

    private func use(_ book: Book, _ shown: Shown) {
        using = true
        let chosen = choice.flatMap { shown.options.contains($0) ? $0 : nil } ?? shown.options.first ?? .keep
        let use = ReviewUse(title: title, author: author, match: shown.match, chapters: chosen)
        Task {
            let filled = await doc.useReview(use, inBook: book.id)
            using = false
            doc.advanceReview(from: book.id, filled: filled)
        }
    }

    /// The book is analysed again (every file, or those that couldn't be), and leaves the walk
    /// until it is ready once more.
    private func again(_ book: Book, everything: Bool) {
        doc.chapterHearing.findChapters(inBooks: [book.id], again: everything)
        doc.advanceReview(from: book.id, filled: false)
    }

    /// Fetch Metadata, Choose Cover or Find Chapters from Pauses for this book; closing it
    /// comes back to the book's review, which shows what was chosen there.
    private func detour(_ sheet: WindowSheet, _ book: Book) {
        guard doc.focusBook(book.id) != nil else { return }
        if sheet == .findInfo {
            doc.findInfoQuery = [title, author].map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
        }
        doc.keepTyped(title: title, author: author, searched: searched, inBook: book.id)
        doc.reviewReturn = book.id
        doc.requestedSheet = sheet
    }
}
