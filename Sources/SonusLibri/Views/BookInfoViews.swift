import SwiftUI
import AudiobookCore
import PlatformMac

/// Lays out tags left to right, wrapping onto new lines.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for i in row.items {
                let size = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: bounds.minY + row.y + (row.height - size.height) / 2),
                                  proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }

    private struct Row { var items: [Int] = []; var y: CGFloat = 0; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = [Row()]
        for i in subviews.indices {
            let size = subviews[i].sizeThatFits(.unspecified)
            var row = rows[rows.count - 1]
            if !row.items.isEmpty && row.width + spacing + size.width > width {
                let y = row.y + row.height + spacing
                rows.append(Row(items: [], y: y))
                row = rows[rows.count - 1]
            }
            row.width += (row.items.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.items.append(i)
            rows[rows.count - 1] = row
        }
        return rows
    }
}

/// Genres shown as removable tags, with a field and a menu of common genres to add more.
struct GenreTagsField: View {
    @Binding var genres: [String]
    /// Genres offered while typing: the library's own, then the common ones.
    var suggestions: [String] = Metadata.suggestedGenres
    @ViewState private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !genres.isEmpty {
                FlowLayout {
                    ForEach(genres, id: \.self) { genre in
                        HStack(spacing: 0) {
                            Text(genre)
                            Button {
                                genres.removeAll { $0 == genre }
                            } label: {
                                Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).clickTarget()
                            }
                            .buttonStyle(.plain)
                            .help("Remove \(genre)")
                            .accessibilityLabel("Remove \(genre)")
                        }
                        .font(.callout)
                        .padding(.leading, 7)
                        .background(RoundedRectangle(cornerRadius: Corner.small).fill(Color.accentColor.opacity(0.14)))
                        .overlay(RoundedRectangle(cornerRadius: Corner.small).strokeBorder(Color.accentColor.opacity(0.35)))
                    }
                }
            }
            TextField("Add a genre", text: $draft, prompt: Text("Add a genre"))
                .labelsHidden()
                .textInputSuggestions {
                    ForEach(SuggestingField.matches(for: draft, in: suggestions.filter { s in
                        !genres.contains { $0.caseInsensitiveCompare(s) == .orderedSame }
                    }), id: \.self) { Text($0).textInputCompletion($0) }
                }
                .onSubmit(add)
                .help("Type a genre and press Return; genres the library already has are offered as you type")
        }
    }

    private func add() {
        let parts = draft.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        for p in parts where !genres.contains(where: { $0.caseInsensitiveCompare(p) == .orderedSame }) { genres.append(p) }
        draft = ""
    }
}

/// Searches public book catalogues. Pick one or more books (from any catalogue) and choose,
/// detail by detail, which one to copy from; every choice names its catalogue.
struct FindBookInfoSheet: View {
    let doc: LibraryDocument
    /// Fetch Chapters, from Edit Chapters: only the catalogues with chapter lists are searched,
    /// one book is picked at a time, and only its chapters are used.
    var chaptersOnly = false
    @Environment(\.dismiss) private var dismiss
    @ViewState private var query = ""
    @ViewState private var results: [BookResult] = []
    @ViewState private var problems: [String] = []
    @ViewState private var searching = false
    @ViewState private var searched = false
    @ViewState private var picked = Set<String>()
    /// The same book in catalogues the last click left unticked: nothing they have is missing
    /// from the open book. One is ticked after all if its full details turn out to fill a gap.
    @ViewState private var leftOut: [String] = []
    @ViewState private var full: [String: BookResult] = [:]
    @ViewState private var loading = Set<String>()
    @ViewState private var recordingFor: [String: String] = [:]
    @ViewState private var chapterLists: [String: [SourceChapter]] = [:]
    @ViewState private var loadingChapters = Set<String>()
    /// The result whose chapter list is shown beside the book's (Compare with Your Chapters).
    @ViewState private var comparing: String?
    /// Per detail: the result id to copy from, `keep` to leave it, `all` to merge every
    /// selected book's genres. Details without a choice use `defaultChoice`.
    @ViewState private var choice: [BookField: String] = [:]
    /// Whether the chosen list's times cut the book and whether its names name the chapters, as
    /// ticked; nil follows `chapterSuggestion`.
    @ViewState private var useTimesChoice: Bool?
    @ViewState private var useNamesChoice: Bool?
    @ViewState private var applying = false
    @ViewState private var errorText: String?
    @Bindable private var settings = AppSettings.shared

    private static let keep = "keep", all = "all"

    /// Why the same book in these catalogues wasn't ticked with the one clicked.
    static func leftOutNote(_ sources: [String]) -> String {
        let names = sourceNames(sources)
        return sources.count == 1
            ? "\(names) has this book too, with nothing yours is missing; tick it to use it anyway."
            : "\(names) have this book too, with nothing yours is missing; tick one to use it anyway."
    }

    /// The catalogues menu's title: how many of them are searched.
    nonisolated static func cataloguesLabel(on: Int, of all: Int) -> String {
        on == 0 ? "No Catalogue" : on == all ? "All Catalogues" : "\(on) of \(all) Catalogues"
    }

    /// The catalogues the sheet offers: in Fetch Chapters, those with chapter lists.
    private var providers: [any BookInfoProvider] {
        Plugins.shared.enabled((any BookInfoProvider).self).filter { !chaptersOnly || $0.offers.contains(.chapters) }
    }

    /// The catalogues a search asks: those offered and ticked in the menu.
    private var searchedProviders: [any BookInfoProvider] {
        providers.filter { settings.searches($0).wrappedValue }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(chaptersOnly ? "Fetch Chapters" : "Fetch Metadata").font(.headline)
            Text(chaptersOnly
                 ? "Only the words you search for are sent. Pick a book to see its chapters beside yours, then use its times, its names or both."
                 : "Only the words you search for are sent. Clicking a book also ticks the same book in the other catalogues that have details this book lacks; tick or untick books to choose what is combined.")
                .font(.detail)
                .foregroundStyle(.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                TextField("Title and author", text: $query)
                    .accessibilityLabel("Search for, title and author")
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { Task { await search() } }
                // The catalogues searched, in one menu: five ticks in a row left the search
                // field under a line of names.
                Menu(Self.cataloguesLabel(on: searchedProviders.count, of: providers.count)) {
                    ForEach(providers, id: \.id) { provider in
                        Toggle(provider.name, isOn: settings.searches(provider))
                    }
                    Divider()
                    SettingsLink { Text("Preferred Sources…") }
                }
                .fixedSize()
                .help("Which catalogues are searched, and which one each detail is taken from by default")
                Button("Search") { Task { await search() } }
                    .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty || searching || searchedProviders.isEmpty)
            }
            HStack(alignment: .top, spacing: 12) {
                resultList.frame(width: Self.listWidth(chosen: !picked.isEmpty))
                detail.frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .frame(height: 430)
            if let errorText {
                Label(errorText, systemImage: "exclamationmark.triangle.fill")
                    .symbolRenderingMode(.multicolor)
                    .font(.callout)
            }
            HStack {
                HelpButton(topic: HelpTopic.sheet(chaptersOnly ? .fetchChapters : .findInfo))
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                if chaptersOnly {
                    Button("Use Chapters") { useChapters() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(chosenMarks == nil || applying)
                        .help("Changes the book's chapters as ticked: their times, their names or both")
                } else {
                    detailButtons
                }
            }
        }
        .padding(20)
        .frame(width: 860)
        .onAppear {
            let m = doc.data.metadata
            query = doc.findInfoQuery ?? [m.title, m.author].filter { !$0.isEmpty }.joined(separator: " ")
            doc.findInfoQuery = nil
            if !query.isEmpty { Task { await search() } }
        }
    }

    @ViewBuilder private var detailButtons: some View {
                Button("Fill Missing Only") { Task { await apply(missingOnly: true) } }
                    .disabled(selected.isEmpty || applying || !fillsMissing)
                    .help(fillsMissing ? "Fills in only what the book has nothing for yet (\(missingToFill.map(\.rawValue).sorted().joined(separator: ", "))). Details it already has, and its chapters, stay as they are."
                          : "The chosen books have nothing the book doesn't have already")
                Button("Use Chosen Details") { Task { await apply() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(selected.isEmpty || applying || !loadingChapters.isEmpty)
                    .help("Replaces the book's details with the chosen ones")
    }

    /// The details the book lacks that the chosen books have.
    private var missingToFill: [BookField] {
        doc.data.metadata.missingDetails(hasCover: doc.data.coverArtName != nil).filter { resolved($0) != nil }
    }

    private var fillsMissing: Bool { !missingToFill.isEmpty }

    /// The selected books in list order, with their full details once loaded.
    /// The list's width: most of the sheet until a book is chosen, so long titles show whole;
    /// then it makes room for what can be copied.
    nonisolated static func listWidth(chosen: Bool) -> CGFloat { chosen ? 300 : 520 }

    private var selected: [BookResult] {
        results.filter { picked.contains($0.id) }.map { full[$0.id] ?? $0 }
    }

    private var resultList: some View {
        Group {
            if searching {
                ProgressView("Searching…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if results.isEmpty {
                ContentUnavailableView {
                    Label(searchedProviders.isEmpty ? "No Catalogue Chosen" : searched ? "No Books Found" : "Search the Catalogues",
                          systemImage: "magnifyingglass")
                } description: {
                    Text(providers.isEmpty ? "No catalogue that is switched on has chapter lists. Turn AudioSilo or Audible on in Settings → Metadata."
                         : searchedProviders.isEmpty ? "Turn on at least one catalogue to search."
                         : searched ? "Check the spelling, or try the title alone." : "Type a title and author, then Search.")
                    ForEach(problems, id: \.self) { Text($0).font(.detail) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(RoundedRectangle(cornerRadius: Corner.small).strokeBorder(.separator))
            } else {
                List(results, selection: Binding(get: { picked }, set: { clicked($0) })) { r in
                    HStack(spacing: 8) {
                        // Fetch Chapters uses one book's list at a time: the row picked, no ticks.
                        if !chaptersOnly {
                            Toggle("Use the details of \(r.title) from \(r.source)", isOn: Binding(
                                get: { picked.contains(r.id) },
                                set: { on in
                                    var ids = picked
                                    if on { ids.insert(r.id) } else { ids.remove(r.id) }
                                    select(ids)
                                }))
                                .toggleStyle(.checkbox)
                                .labelsHidden()
                                .help(picked.contains(r.id) ? "Don't use this book's details" : "Also use this book's details")
                        }
                        AsyncImage(url: r.thumbnailURL) { image in
                            image.resizable().aspectRatio(contentMode: .fit)
                        } placeholder: {
                            RoundedRectangle(cornerRadius: Corner.small).fill(.quaternary)
                        }
                        .frame(width: 36, height: 36)
                        // The title has the row's width, on two lines when it needs them; the
                        // catalogue's name goes under it, where it can't cut the title short.
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.title).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                            Text([r.author, r.edition ?? "", r.narrator.map { "read by \($0)" } ?? "", r.seriesLine,
                                  r.year.map(String.init) ?? "", r.language.map(BookLanguage.name) ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.detail)
                                .foregroundStyle(.secondaryText)
                                .lineLimit(1)
                            SourceBadge(source: r.source)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 2)
                    .tag(r.id)
                }
                .listStyle(.bordered)
            }
        }
    }

    /// A plain click on one book also ticks the same book in the other catalogues that have
    /// something the open book is missing, so their details can be combined; ⌘-click and the
    /// tick boxes change the set freely.
    private func clicked(_ ids: Set<String>) {
        if chaptersOnly {
            // One book's list at a time: the one clicked last.
            select((ids.subtracting(picked).first ?? ids.first).map { [$0] } ?? [])
            return
        }
        guard ids.count == 1, let id = ids.first, let book = results.first(where: { $0.id == id }),
              !NSEvent.modifierFlags.contains(.command), !NSEvent.modifierFlags.contains(.shift) else {
            select(ids)
            return
        }
        let missing = doc.lacking(doc.data.book)
        let same = BookMatch.sameBook(as: full[id] ?? book, in: results.map { full[$0.id] ?? $0 }, lacking: missing)
        select(Set(same.ticked.map(\.id)))
        leftOut = same.others.map(\.id)
        // A search answer can leave out what the catalogue's book has (AudioSilo's readers and
        // chapters come with the book itself): each one left out is looked at whole, and ticked
        // if it fills a gap after all, unless the ticks were changed by hand meanwhile.
        for other in same.others {
            Task {
                guard let details = await load(other, quietly: true), details.fills(missing), leftOut.contains(other.id) else { return }
                leftOut.removeAll { $0 == other.id }
                picked.insert(other.id)
            }
        }
    }

    /// The book and, from each other catalogue, the first result that is the same book.
    static func sameBook(as book: BookResult, in results: [BookResult]) -> [BookResult] {
        BookMatch.sameBook(as: book, in: results)
    }

    @ViewBuilder private var detail: some View {
        if selected.isEmpty {
            ContentUnavailableView("No Book Chosen", systemImage: "book",
                                   description: Text(chaptersOnly ? "Pick a book to see its chapters beside yours." : "Pick a book to see what can be copied."))
        } else if chaptersOnly {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if !loading.isEmpty { ProgressView("Loading details…").controlSize(.small) }
                    chapterOptions
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 6)
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(selected.count > 1
                         ? "Combining \(selected.count) books from \(Self.sourceNames(selected.map(\.source))). Each detail below shows where it comes from; pick another source in its menu."
                         : "Details from \(selected[0].source). Tick more books on the left to combine catalogues.")
                        .font(.detail)
                        .foregroundStyle(.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    let unticked = results.filter { leftOut.contains($0.id) }
                    if !unticked.isEmpty {
                        Text(Self.leftOutNote(unticked.map(\.source)))
                            .font(.detail)
                            .foregroundStyle(.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 8) {
                        ForEach(BookField.allCases.filter { $0 != .chapters }) { field in
                            GridRow {
                                Text("\(field.rawValue):").gridColumnAlignment(.trailing)
                                fieldPicker(field)
                            }
                        }
                    }
                    if let id = resolved(.cover), let url = (selected.first { $0.id == id })?.thumbnailURL {
                        AsyncImage(url: url) { $0.resizable().aspectRatio(contentMode: .fit) } placeholder: { ProgressView() }
                            .frame(width: 90, height: 90)
                    }
                    if !loading.isEmpty {
                        ProgressView("Loading details…").controlSize(.small)
                    }
                    Divider()
                    chapterOptions
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 6)
            }
        }
    }

    /// A menu of "Keep current" and every selected book that has this detail, each named
    /// with its catalogue, followed by the chosen value.
    private func fieldPicker(_ field: BookField) -> some View {
        let candidates = selected.filter { value(field, $0) != nil }
        let current = resolved(field) ?? Self.keep
        return VStack(alignment: .leading, spacing: 3) {
            Picker("", selection: Binding(get: { current }, set: { choice[field] = $0 })) {
                Text(doc.data.detailValue(field).isEmpty ? "Leave empty" : "Keep current").tag(Self.keep)
                if field == .genres && candidates.count > 1 {
                    Text("All selected books combined").tag(Self.all)
                }
                ForEach(candidates) { r in Text("\(r.source): \(short(value(field, r) ?? ""))").tag(r.id) }
            }
            .labelsHidden()
            .disabled(candidates.isEmpty)
            if let text = chosenValue(field), field == .description {
                Text(text).font(.detail).foregroundStyle(.secondaryText).lineLimit(4)
            }
        }
    }

    @ViewBuilder private var chapterOptions: some View {
        let books = selected.filter { !$0.recordings.isEmpty }
        let ours = ChapterComparison.timeline(doc.data.chapters)
        if books.isEmpty {
            if !ours.isEmpty { ChapterTimelineBar(ours: ours) }
            let lists = Plugins.shared.enabled((any BookInfoProvider).self).filter { $0.offers.contains(.chapters) }.map(\.name)
            Text(chaptersOnly && loading.isEmpty ? "\(selected[0].source) has no recording of this book with a chapter list."
                 : lists.isEmpty ? "No catalogue that is switched on has chapter names and times."
                 : "Chapter names and times come from \(ListFormatter.localizedString(byJoining: lists)); select a book found there to use them.")
                .font(.detail)
                .foregroundStyle(.secondaryText)
        } else {
            let source = resolved(.chapters)
            if !chaptersOnly {
                Picker("Chapters:", selection: Binding(get: { source ?? Self.keep }, set: { choice[.chapters] = $0 })) {
                    Text("Keep current").tag(Self.keep)
                    ForEach(books) { r in Text("\(r.source): \(r.title)").tag(r.id) }
                }
            }
            if source == nil, !ours.isEmpty { ChapterTimelineBar(ours: ours) }
            if source == nil, choice[.chapters] == nil,
               let other = books.first(where: { chapterSuggestion($0) == .keep && chapterCount(of: $0) > 0 }) {
                Text("\(other.source)'s list has \(chapterCount(of: other)) chapters and the book has \(doc.data.chapters.count), "
                     + "so the book's own chapters are kept. Choose \(other.source) above to replace them with its list.")
                    .font(.detail)
                    .foregroundStyle(.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let id = source, let book = books.first(where: { $0.id == id }) {
                Picker("Recording:", selection: Binding(get: { recordingFor[id] }, set: { rec in
                    recordingFor[id] = rec
                    Task { await loadChapters(for: book) }
                })) {
                    ForEach(book.recordings) { Text($0.label).tag(String?.some($0.id)) }
                }
                let list = chapters(for: book)
                if loadingChapters.contains(id) {
                    ProgressView("Loading chapters…").controlSize(.small)
                } else if list.isEmpty {
                    Text("This recording has no chapter list.").font(.detail).foregroundStyle(.secondaryText)
                } else {
                    HStack(alignment: .center, spacing: 12) {
                        ChapterTimelineBar(ours: ours, theirs: list, source: book.source)
                        // Side by side with the book's chapters: names, starts, and how far apart.
                        Button("Compare Chapter Names…") { comparing = id }
                            .controlSize(.small)
                            .disabled(doc.data.chapters.isEmpty)
                            .help("See \(book.source)'s chapter names beside yours, with where each starts and how far apart they are")
                            .popover(isPresented: Binding(get: { comparing == id }, set: { if !$0 { comparing = nil } }), arrowEdge: .trailing) {
                                BookChapterComparison(doc: doc, theirs: list, source: book.source, inOrder: !useTimes(for: book))
                            }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle("Use times from \(book.source)", isOn: Binding(get: { useTimes(for: book) }, set: { useTimesChoice = $0 }))
                            .help("Cut the book into chapters where \(book.source)'s list says they start")
                        Toggle("Use names from \(book.source)", isOn: Binding(get: { useNames(for: book) }, set: { useNamesChoice = $0 }))
                            .help(useTimes(for: book)
                                  ? "Name the chapters as \(book.source)'s list does"
                                  : "Put \(book.source)'s names on your chapters in order, keeping your times")
                    }
                    .toggleStyle(.checkbox)
                    Text(chapterNote(list, times: useTimes(for: book), names: useNames(for: book)))
                        .font(.detail)
                        .foregroundStyle(.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func chapterNote(_ list: [SourceChapter], times: Bool, names: Bool) -> String {
        let book = doc.data.duration
        let recording = list.last.map { $0.start + $0.duration } ?? 0
        if !times && !names { return "Your chapters stay as they are." }
        if !times {
            return list.count == doc.data.chapters.count
                ? "Your \(doc.data.chapters.count) chapters keep their times and get these names, in order."
                : "You have \(doc.data.chapters.count) chapters and the list has \(list.count); names are used in order as far as they go."
        }
        if book <= 0 { return "Add the files first: the book is split into chapters at the listed times." }
        let lengths = "This recording is \(Format.longDuration(recording)); your files are \(Format.longDuration(book))."
        let naming = names ? "" : (list.count == doc.data.chapters.count ? " Your chapter names stay, in order." : " The chapters are numbered.")
        if abs(book - recording) <= max(30, recording * 0.01) {
            return "\(list.count) chapters. The book is split at their times, cutting files where a chapter starts inside one." + naming + " " + lengths
        }
        return lengths + " The lengths differ, so chapter breaks may land in the wrong places; pick another recording or use names only."
    }

    // MARK: Values

    private func value(_ field: BookField, _ r: BookResult) -> String? {
        let text: String
        switch field {
        case .title: text = r.title
        case .author: text = r.author
        case .narrator: text = narrator(r) ?? ""
        case .series: text = r.seriesLine
        case .genres: text = r.genres.joined(separator: ", ")
        case .year: text = r.year.map(String.init) ?? ""
        case .language: text = r.language.map(BookLanguage.name) ?? ""
        case .description: text = r.description
        case .cover: text = r.coverURL == nil ? "" : "Cover picture"
        case .chapters: text = r.recordings.isEmpty ? "" : "Chapters"
        }
        return text.isEmpty ? nil : text
    }

    private func short(_ s: String) -> String {
        let line = s.replacingOccurrences(of: "\n", with: " ")
        return line.count > 60 ? String(line.prefix(60)) + "…" : line
    }

    private func narrator(_ r: BookResult) -> String? {
        if let rec = r.recordings.first(where: { $0.id == recordingFor[r.id] }), !rec.narrators.isEmpty {
            return rec.narrators.joined(separator: ", ")
        }
        return r.narrator
    }

    /// The chosen source for a detail: the pick made here, else the preferred catalogue from
    /// Settings, else the built-in default (AudioSilo for the narrator and chapters, Apple
    /// Books' large picture for the cover), and otherwise the first selected book that has it.
    private func resolved(_ field: BookField) -> String? {
        let offered = selected.filter { value(field, $0) != nil }
        if let c = choice[field] {
            if c == Self.keep { return nil }
            if c == Self.all { return offered.count > 1 ? c : offered.first?.id }
            if offered.contains(where: { $0.id == c }) { return c }
        }
        // A chapter list that would replace the book's own chapters with a different number of
        // them is only used when chosen.
        let candidates = field == .chapters ? offered.filter { chapterSuggestion($0) != .keep } : offered
        let preferred = (settings.preferredSources[field.rawValue].map { [$0] } ?? [])
            + BookLookup.preferred(field, among: Plugins.catalogues).map(\.rawValue)
        for source in preferred { if let r = candidates.first(where: { $0.source == source }) { return r.id } }
        // Genres from several catalogues are merged unless one is chosen.
        if field == .genres && candidates.count > 1 { return Self.all }
        return candidates.first?.id
    }

    private func chosenValue(_ field: BookField) -> String? {
        guard let id = resolved(field), let r = selected.first(where: { $0.id == id }) else { return nil }
        return value(field, r)
    }

    private func chapters(for book: BookResult) -> [SourceChapter] {
        guard let rec = recordingFor[book.id] else { return [] }
        return chapterLists["\(book.id)/\(rec)"] ?? []
    }

    /// How many chapters the result's chosen recording has: its list once loaded, else the
    /// count the catalogue gives for it.
    private func chapterCount(of book: BookResult) -> Int {
        let list = chapters(for: book)
        if !list.isEmpty { return list.count }
        return book.recordings.first { $0.id == recordingFor[book.id] }?.chapterCount ?? 0
    }

    /// What the result's chapter list does to the open book unless something else is chosen.
    private func chapterSuggestion(_ book: BookResult) -> CatalogueChapters {
        let existing: CatalogueChapters.Existing
        switch doc.chapterState(of: doc.data.book) {
        case .found: existing = .real
        case .perFile: existing = .perFile
        default: existing = .tracks
        }
        return CatalogueChapters.suggested(listCount: chapterCount(of: book), chapterCount: doc.data.chapters.count, existing: existing)
    }

    /// Whether the result's chapter list cuts the book at its times (not when it only renames).
    private func useTimes(for book: BookResult) -> Bool {
        useTimesChoice ?? (chapterSuggestion(book) != .rename)
    }

    /// Whether the result's chapter names are used.
    private func useNames(for book: BookResult) -> Bool {
        useNamesChoice ?? true
    }

    /// The marks applied from a result's list: its times and names as ticked. Its times with the
    /// book's own names keeps those names in order when the counts agree, otherwise numbers
    /// the chapters; neither leaves the chapters alone.
    private func appliedMarks(_ list: [SourceChapter], for book: BookResult) -> (marks: [SourceChapter], namesOnly: Bool)? {
        switch (useTimes(for: book), useNames(for: book)) {
        case (false, false): return nil
        case (false, true): return (list, true)
        case (true, true): return (list, false)
        case (true, false):
            let own = doc.data.chapters.map(\.name)
            let renamed = list.enumerated().map { i, mark in
                SourceChapter(title: own.count == list.count ? own[i] : "Chapter \(i + 1)", start: mark.start, duration: mark.duration)
            }
            return (renamed, false)
        }
    }

    // MARK: Loading

    private func search() async {
        searching = true
        picked = []
        choice = [:]
        errorText = nil
        let found = await BookLookup.search(query, in: searchedProviders)
        results = found.results
        problems = found.problems
        // Names written properly, kept for putting misheard ones right later.
        doc.rememberNames(in: found.results)
        searching = false
        searched = true
    }

    private func select(_ ids: Set<String>) {
        picked = ids
        leftOut = []
        // Picking the book is choosing its list, whatever its number of chapters.
        if chaptersOnly { choice[.chapters] = ids.first }
        errorText = nil
        for r in results where ids.contains(r.id) { Task { await load(r) } }
    }

    /// A result's full details and its recording's chapter list, loaded once. A book ticked
    /// says when they can't be loaded; one only looked at `quietly` (left out by a click)
    /// stays unticked, and says so if it is ticked later and still can't be loaded.
    @discardableResult private func load(_ r: BookResult, quietly: Bool = false) async -> BookResult? {
        if let known = full[r.id] {
            await loadChapters(for: known)
            return known
        }
        guard !loading.contains(r.id) else { return nil }
        loading.insert(r.id)
        let details: BookResult
        do {
            details = try await Plugins.catalogue(named: r.source)?.details(for: r) ?? r
        } catch {
            loading.remove(r.id)
            if !quietly { errorText = "More details from \(r.source) couldn't be loaded: \(error.localizedDescription)" }
            return nil
        }
        full[r.id] = details
        if recordingFor[r.id] == nil, let best = BookLookup.bestRecording(details.recordings, bookSeconds: doc.data.duration) {
            recordingFor[r.id] = best.id
        }
        loading.remove(r.id)
        await loadChapters(for: details)
        return details
    }

    private func loadChapters(for book: BookResult) async {
        guard let rec = recordingFor[book.id], let catalogue = Plugins.catalogue(named: book.source) else { return }
        let key = "\(book.id)/\(rec)"
        guard chapterLists[key] == nil, !loadingChapters.contains(book.id) else { return }
        loadingChapters.insert(book.id)
        defer { loadingChapters.remove(book.id) }
        do {
            chapterLists[key] = try await catalogue.chapters(for: book, recording: rec)
        } catch {
            errorText = "The chapter list couldn't be loaded: \(error.localizedDescription)"
        }
    }

    // MARK: Applying

    /// Uses the chosen details. With `missingOnly`, only the details the book has nothing for
    /// are filled; what it has, and its chapters, are left as they are.
    private func apply(missingOnly: Bool = false) async {
        let books = selected
        let missing = doc.data.metadata.missingDetails(hasCover: doc.data.coverArtName != nil)
        func book(_ field: BookField) -> BookResult? {
            if missingOnly, !missing.contains(field) { return nil }
            guard let id = resolved(field) else { return nil }
            return books.first { $0.id == id }
        }
        applying = true
        defer { applying = false }
        var sources: [BookField: String] = [:]
        // The cover is downloaded first: when it can't be, nothing is changed.
        var cover: Data?
        if let r = book(.cover), let url = r.coverURL {
            do {
                cover = try await Web.picture(from: url, service: r.source)
                sources[.cover] = r.source
            } catch {
                errorText = "The cover from \(r.source) couldn't be downloaded: \(error.localizedDescription)"
                return
            }
        }
        let combineGenres = resolved(.genres) == Self.all
        let wantsGenres = !missingOnly || missing.contains(.genres)
        let genreBooks = !wantsGenres ? [] : combineGenres ? books.filter { !$0.genres.isEmpty } : book(.genres).map { [$0] } ?? []
        var m = doc.data.metadata
        do {
            if let r = book(.title) { m.title = r.title; sources[.title] = r.source }
            if let r = book(.author) { m.author = r.author; sources[.author] = r.source }
            if let r = book(.narrator), let reader = narrator(r) { m.narratedBy = reader; sources[.narrator] = r.source }
            if let r = book(.series), m.takeSeries(of: r, onlyMissing: missingOnly) { sources[.series] = r.source }
            if !genreBooks.isEmpty {
                m.genres = m.realGenres + genreBooks.flatMap(\.genres)
                sources[.genres] = Self.sourceNames(genreBooks.map(\.source))
            }
            if let r = book(.year), let year = r.year {
                m.year = year
                sources[.year] = r.source
            }
            if let r = book(.language), let language = r.language { m.language = language; sources[.language] = r.source }
            if let r = book(.description) { m.description = r.description; sources[.description] = r.source }
            if m.copyright.isEmpty, let r = books.first(where: { !$0.copyright.isEmpty }) { m.copyright = r.copyright }
            // The edition the cover and title came from: its ISBNs find covers later.
            for r in [book(.cover), book(.title)].compactMap({ $0 }) { m.addISBNs(of: r) }
        }
        var marks: (marks: [SourceChapter], namesOnly: Bool)?
        if let r = book(.chapters), !doc.data.chapters.isEmpty {
            let list = chapters(for: r)
            if !list.isEmpty, let applied = appliedMarks(list, for: r) {
                marks = applied
                sources[.chapters] = r.source
            }
        }
        doc.useFoundDetails(cover: cover, metadata: m, chapters: marks, sources: sources)
        dismiss()
    }

    /// The chapters Use Chapters would give the book: the picked book's list, with its times,
    /// its names or both as ticked. nil until a list is loaded, or when the book has no
    /// chapters to change.
    private var chosenMarks: (marks: [SourceChapter], namesOnly: Bool)? {
        guard let id = resolved(.chapters), let r = selected.first(where: { $0.id == id }), !doc.data.chapters.isEmpty else { return nil }
        let list = chapters(for: r)
        return list.isEmpty ? nil : appliedMarks(list, for: r)
    }

    /// Fetch Chapters' Use Chapters: the book's chapters as ticked, its details left alone.
    private func useChapters() {
        guard let marks = chosenMarks, let id = resolved(.chapters), let r = selected.first(where: { $0.id == id }) else { return }
        doc.useFoundDetails(cover: nil, metadata: doc.data.metadata, chapters: marks, sources: [.chapters: r.source])
        dismiss()
    }

    /// "AudioSilo and Open Library" for details merged from several catalogues.
    static func sourceNames(_ names: [String]) -> String {
        var unique: [String] = []
        for n in names where !unique.contains(n) { unique.append(n) }
        return ListFormatter.localizedString(byJoining: unique)
    }
}

/// Settings → Metadata: the catalogues book details come from, each with its switch and its
/// own settings under it, what is done with added books and when finding chapters, and which
/// catalogue each detail is taken from.
struct BookInfoSettings: View {
    @Bindable private var s = AppSettings.shared
    private var catalogues: [any BookInfoProvider] { Plugins.shared.enabled((any BookInfoProvider).self) }

    var body: some View {
        Form {
            PluginSwitches(section: .bookInfo, title: "Catalogues",
                           note: "A catalogue that is off is never asked, by Fetch Metadata or when a set of CDs is looked up. Fetch Metadata's catalogue menu picks which of the others a search asks.")
            Section("When books are added") {
                Toggle(isOn: $s.fillFromFileTags) {
                    Self.label("Fill empty details from the files' own tags",
                               "Album becomes the title, artist the author, composer the narrator, plus genre and year. Nothing you typed is replaced.")
                }
                Toggle(isOn: $s.prepareAddedBooks) {
                    Self.label("Prepare added books automatically",
                               "A book added from files is analysed in the background: first its opening, to recognise it, then the whole book for its chapters. Nothing is filled in until you review it.")
                }
                .help("Off, nothing runs until Find Chapters is asked.")
            }
            Section {
                Toggle(isOn: $s.listenAfterPauses) {
                    Self.label("Listen only after long pauses",
                               "A chapter heading is said after a pause, so only the start of each file and a short while after each pause of 2 seconds or more is heard. This takes a fraction of the time. Turn it off to hear every file whole, should a book's headings be missed.")
                }
                Toggle(isOn: $s.detectBookDetails) {
                    Self.label("Detect the title, author and reader from the start of a book",
                               "What the reader says at the start is offered in the book's review.")
                }
                Toggle(isOn: $s.checkHeardNames) {
                    Self.label("Also look the book up in the catalogues",
                               "Only the title is sent, so the book, the names' spelling and its chapter names can be offered as they are written there.")
                }
                .disabled(!s.detectBookDetails)
                .padding(.leading, 20)
            } header: {
                Text("Finding chapters")
            } footer: {
                Text("Names are always compared with those of your own books and those seen in the catalogues before.")
                    .font(.caption)
                    .foregroundStyle(.secondaryText)
            }
            Section {
                ForEach(BookField.allCases) { field in
                    Picker(field.rawValue, selection: Binding(
                        get: { s.preferredSources[field.rawValue] ?? "" },
                        set: { value in
                            var map = s.preferredSources
                            map[field.rawValue] = value.isEmpty ? nil : value
                            s.preferredSources = map
                        })) {
                        Text("Automatic").tag("")
                        ForEach(catalogues.filter { $0.offers.contains(field) }, id: \.id) {
                            Text($0.catalogue.rawValue).tag($0.catalogue.rawValue)
                        }
                    }
                }
            } header: {
                Text("Take each detail from")
            } footer: {
                Text("Used when the chosen catalogue is among the books you select; otherwise the next one that has the detail is used. You can still change any detail in Fetch Metadata.")
                    .font(.caption)
                    .foregroundStyle(.secondaryText)
            }
        }
        .formStyle(.grouped)
    }

    /// A switch's words: what it does, and under it, how.
    private static func label(_ title: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(note).font(.caption).foregroundStyle(.secondaryText).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A small label naming a result's catalogue.
struct SourceBadge: View {
    let source: String

    var body: some View {
        Text(source)
            .font(.caption2.weight(.medium))
            .foregroundStyle(.secondaryText)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .overlay(RoundedRectangle(cornerRadius: Corner.small).strokeBorder(Color(nsColor: .separatorColor)))
            .fixedSize()
    }
}
