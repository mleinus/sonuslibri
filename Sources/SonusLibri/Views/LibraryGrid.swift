import SwiftUI
import AudiobookCore

/// How the library shows its books: as cards with big covers, or as rows for those who would
/// rather have many books on screen.
/// The library as cards side by side, as many to a row as fit, in the order of the list's
/// headings (the card says what the heading would). A click selects a book and unfolds its
/// chapters under its row, another click folds them away; ⌘ and ⇧ add to the selection, a
/// double-click opens the book, the arrow keys move.
struct LibraryGrid: View {
    @Bindable var doc: LibraryDocument
    let groups: [BookGroup]

    @ViewState private var width: CGFloat = 0
    /// The grid's height, so the empty space under the last row can be clicked too.
    @ViewState private var height: CGFloat = 0
    /// The book whose chapters show under its row.
    @ViewState private var unfolded: UUID?
    @FocusState private var focused: Bool

    private static var spacing: CGFloat { 16 }
    private static var cardWidth: ClosedRange<CGFloat> { 168...220 }

    /// Cards per row, and how wide each is.
    private var fit: (columns: Int, card: CGFloat) {
        let room = max(width - Self.spacing, Self.cardWidth.lowerBound + Self.spacing)
        let columns = max(1, Int(room / (Self.cardWidth.lowerBound + Self.spacing)))
        return (columns, min(Self.cardWidth.upperBound, room / CGFloat(columns) - Self.spacing))
    }

    var body: some View {
        let books = groups.flatMap(\.books)
        let fit = fit
        let rows = stride(from: 0, to: books.count, by: fit.columns).map { Array(books[$0..<min($0 + fit.columns, books.count)]) }
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Self.spacing) {
                    ForEach(rows, id: \.first?.id) { row in
                        HStack(alignment: .top, spacing: Self.spacing) {
                            ForEach(row) { book in
                                BookCard(doc: doc, book: book, selected: doc.selectedBooks.contains(book.id), width: fit.card, unfolded: unfolded == book.id) {
                                    focused = true
                                    withAnimation(.snappy(duration: 0.25)) {
                                        unfolded = unfolded == book.id ? nil : book.id
                                        doc.selectedBooks = [book.id]
                                    }
                                }
                                    .frame(width: fit.card)
                                    .id(book.id)
                                    .onTapGesture { select(book.id) }
                                    .simultaneousGesture(TapGesture(count: 2).onEnded { doc.openBook(book.id) })
                                    .contextMenu {
                                        BookMenu(doc: doc, ids: doc.selectedBooks.contains(book.id) ? doc.selectedBooks : [book.id])
                                    }
                            }
                        }
                        if let i = row.firstIndex(where: { $0.id == unfolded }) {
                            BookChaptersPanel(doc: doc, book: row[i], width: max(0, width - 2 * Self.spacing),
                                              pointer: CGFloat(i) * (fit.card + Self.spacing) + fit.card / 2) {
                                withAnimation(.snappy(duration: 0.25)) { unfolded = nil }
                            }
                            .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
                        }
                    }
                }
                .padding(Self.spacing)
                .frame(maxWidth: .infinity, minHeight: height, alignment: .topLeading)
                // A click on the empty space between and under the cards deselects, as in the Finder.
                .background {
                    Color.clear.contentShape(.rect).onTapGesture {
                        focused = true
                        withAnimation(.snappy(duration: 0.25)) {
                            unfolded = nil
                            doc.deselectBooks()
                        }
                    }
                }
            }
            // Cards never show through the toolbar's buttons.
            .scrollEdgeEffectStyle(.hard, for: .top)
            .onGeometryChange(for: CGSize.self) { $0.size } action: {
                width = $0.width
                height = $0.height
            }
            .focusable()
            .focusEffectDisabled()
            .focused($focused)
            .onMoveCommand { direction in
                switch direction {
                case .left: move(by: -1, in: books, scroll)
                case .right: move(by: 1, in: books, scroll)
                case .up: move(by: -fit.columns, in: books, scroll)
                case .down: move(by: fit.columns, in: books, scroll)
                default: break
                }
            }
            .onKeyPress(.return) {
                guard doc.selectedBooks.count == 1, let id = doc.selectedBooks.first else { return .ignored }
                doc.openBook(id)
                return .handled
            }
            .onKeyPress(.space) {
                guard doc.selectedBooks.count == 1, let id = doc.selectedBooks.first else { return .ignored }
                withAnimation(.snappy(duration: 0.25)) { unfolded = unfolded == id ? nil : id }
                return .handled
            }
            .onDeleteCommand { if !doc.selectedBooks.isEmpty { doc.requestRemove = true } }
            // The picture of chapters waiting under a card shows the selected book's.
            .onAppear { if DemoBooks.mode == "chapters-waiting" { unfolded = doc.selectedBooks.first } }
        }
    }

    /// Which card's chapters show after a click selected a card: none when none did (a click
    /// only selects, so the grid stays still), else the selected card's.
    nonisolated static func unfolded(afterSelecting id: UUID, was: UUID?) -> UUID? { was == nil ? nil : id }

    /// A click selects the card alone; with ⌘ it joins or leaves the selection, with ⇧ every
    /// card from the last one selected to it joins. The chapters are unfolded by the card's
    /// chapters line or Space.
    private func select(_ id: UUID) {
        focused = true
        let keys = NSEvent.modifierFlags
        let order = groups.flatMap { $0.books.map(\.id) }
        withAnimation(.snappy(duration: 0.25)) {
            if keys.contains(.command) {
                doc.selectedBooks.formSymmetricDifference([id])
                unfolded = nil
            } else if keys.contains(.shift), let from = order.firstIndex(where: doc.selectedBooks.contains), let to = order.firstIndex(of: id) {
                doc.selectedBooks.formUnion(order[min(from, to)...max(from, to)])
                unfolded = nil
            } else {
                unfolded = Self.unfolded(afterSelecting: id, was: unfolded)
                doc.selectedBooks = [id]
            }
        }
    }

    private func move(by step: Int, in books: [Book], _ scroll: ScrollViewProxy) {
        guard !books.isEmpty else { return }
        let now = books.firstIndex { doc.selectedBooks.contains($0.id) } ?? 0
        let next = books[min(max(now + step, 0), books.count - 1)].id
        withAnimation(.snappy(duration: 0.2)) {
            doc.selectedBooks = [next]
            if unfolded != nil { unfolded = next }
            scroll.scrollTo(next)
        }
    }
}

/// A book's chapters, unfolded under its row of cards: where the chapters stand and what to
/// do about them, then every chapter (under its disc for a CD set) in as many columns as fit,
/// each with a button that listens from there. A small point shows which card it belongs to.
struct BookChaptersPanel: View {
    let doc: LibraryDocument
    let book: Book
    let width: CGFloat
    /// Where the card's middle is, from the panel's leading edge.
    let pointer: CGFloat
    let close: () -> Void

    private static var corner: CGFloat { 16 }

    var body: some View {
        let state = doc.chapterState(of: book)
        let lines = BookContents.lines(of: book)
        let columns = max(1, min(3, Int(width / 300), lines.count / 6 + 1))
        let perColumn = Int((Double(lines.count) / Double(columns)).rounded(.up))
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(book.displayTitle).font(.headline).lineLimit(1)
                    Label { Text(doc.chapterText(of: book)) } icon: { Image(systemName: state.symbol).foregroundStyle(state.tint) }
                        .font(.detail).foregroundStyle(.secondaryText).lineLimit(1)
                }
                Spacer(minLength: 8)
                if state == .toReview {
                    Button("Don't Use") { doc.dontUseChapters(inBook: book.id) }
                        .help("Put the chapters found away and leave the book as it is. Find Chapters brings them back.")
                    ChapterActionButton(doc: doc, book: book, action: .review)
                        .buttonStyle(.borderedProminent)
                } else {
                    if let action = state.action, action != .edit { ChapterActionButton(doc: doc, book: book, action: action) }
                    ChapterActionButton(doc: doc, book: book, action: .edit)
                }
                Button(action: close) { Image(systemName: "xmark") }
                    .buttonBorderShape(.circle)
                    .help("Hide the chapters")
                    .accessibilityLabel("Hide chapters")
            }
            .controlSize(.small)
            if lines.isEmpty {
                Text("No audio yet").font(.detail).foregroundStyle(.secondaryText)
            } else if state == .toReview {
                Divider()
                found
            } else {
                Divider()
                HStack(alignment: .top, spacing: 24) {
                    ForEach(0..<columns, id: \.self) { column in
                        VStack(spacing: 5) {
                            ForEach(lines[min(column * perColumn, lines.count)..<min((column + 1) * perColumn, lines.count)]) { line in
                                switch line {
                                case .disc(let disc, _):
                                    DiscRow(doc: doc, book: book, disc: disc, inset: 0)
                                case .chapter(let index, let chapter):
                                    ChapterRow(doc: doc, book: book, index: index, chapter: chapter, inset: 0)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .top)
                    }
                }
            }
        }
        .padding(16)
        .frame(width: width, alignment: .leading)
        .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: Self.corner))
        .overlay(RoundedRectangle(cornerRadius: Self.corner).strokeBorder(.separator))
        .overlay(alignment: .topLeading) {
            // The point towards the card, sitting on the panel's top edge.
            Rectangle()
                .fill(.quaternary.opacity(0.6))
                .frame(width: 14, height: 14)
                .rotationEffect(.degrees(45))
                .offset(x: pointer - 7, y: -7)
                .mask(alignment: .top) { Rectangle().frame(width: width, height: 7).offset(y: -7) }
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Chapters of \(book.displayTitle)")
    }

    /// The chapters found by analysing the book, which it gets with Use Chapters: each with
    /// where it starts, and what looks wrong in the count said first.
    @ViewBuilder private var found: some View {
        let marks = doc.chapterHearing.chapters(for: book)
        let notes = ChapterSpotter.gaps(in: doc.chapterHearing.headings(for: book) ?? [])
        let columns = max(1, min(3, Int(width / 300), marks.count / 6 + 1))
        let perColumn = max(1, Int((Double(marks.count) / Double(columns)).rounded(.up)))
        VStack(alignment: .leading, spacing: 10) {
            Text("\(Format.counted(marks.count, "chapter")) found by analysing the book. The book is still \(Format.counted(book.chapters.count, "file")) until they are used.")
                .font(.callout).foregroundStyle(.secondaryText)
            ForEach(notes, id: \.self) { note in
                Label(note, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(.warningText)
            }
            HStack(alignment: .top, spacing: 24) {
                ForEach(0..<columns, id: \.self) { column in
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(marks.enumerated()).filter { $0.offset / perColumn == column }, id: \.offset) { _, mark in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(Format.clock(mark.start)).monospacedDigit().foregroundStyle(.secondaryText)
                                    .frame(width: 62, alignment: .trailing)
                                Text(mark.title).lineLimit(1).truncationMode(.tail)
                                Spacer(minLength: 0)
                            }
                            .font(.callout)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            }
        }
    }
}

/// One book as a card: its cover across the top, then the title, who it is by, its chapters
/// and length, and a row of round buttons for what a finished audiobook needs. A button is
/// green when that part is done and grey when not, and a click goes to where it is put right.
struct BookCard: View {
    let doc: LibraryDocument
    let book: Book
    let selected: Bool
    let width: CGFloat
    var unfolded = false
    /// Shows or hides the book's chapters under its row of cards.
    var unfold: () -> Void = {}

    @ViewState private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static var corner: CGFloat { 16 }

    /// How much the card under the pointer grows, to say which book the pointer is on: 8%,
    /// which stays inside the gap to its neighbours. Not at all when motion is reduced; the
    /// deeper shadow says it then.
    nonisolated static func popOut(hovered: Bool, reduceMotion: Bool) -> CGFloat { hovered && !reduceMotion ? 1.08 : 1 }

    /// Whether the cover carries a Fetch Metadata button: only for a book that has no title or
    /// no author, and for which nothing is being found or waits in Review. A named book has
    /// the same way in its first round button, its checklist and the menu.
    nonisolated static func coverOffersFetch(_ details: Metadata, preparing: Bool, hasReview: Bool) -> Bool {
        let unnamed = details.title.trimmingCharacters(in: .whitespaces).isEmpty || details.author.trimmingCharacters(in: .whitespaces).isEmpty
        return unnamed && !preparing && !hasReview
    }

    /// The card's last line of text, longest first: what the book holds and how long it is,
    /// then without its discs, then the length alone. The card shows the longest that fits,
    /// so the length, which the line is for, is never the part cut off.
    nonisolated static func lengthLines(_ contents: [String], length: String) -> [String] {
        var lines: [String] = []
        for parts in [contents, Array(contents.suffix(1)), []] {
            let line = (parts + [length]).joined(separator: " · ")
            if !lines.contains(line) { lines.append(line) }
        }
        return lines
    }

    /// The longest of the lines that fits the room; the shortest when none does. Measured here
    /// rather than tried out in the layout (`ViewThatFits`), which every card in view paid for
    /// several times over whenever the grid changed width.
    nonisolated static func fitting(_ lines: [String], room: CGFloat) -> String {
        lines.first { ceil(($0 as NSString).size(withAttributes: [.font: lengthFont]).width) <= room } ?? lines[lines.count - 1]
    }
    /// `Font.detail` with digits of one width, as the line is drawn.
    nonisolated private static var lengthFont: NSFont {
        .monospacedDigitSystemFont(ofSize: NSFont.preferredFont(forTextStyle: .subheadline).pointSize, weight: .regular)
    }
    /// The card's margins, either side of its words.
    private static var margin: CGFloat { 12 }
    /// The chevron after the chapters line, with the gap before it.
    private static var chevron: CGFloat { 14 }

    var body: some View {
        VStack(spacing: 0) {
            CoverArt(doc.cover(of: book), corner: 0)
                .aspectRatio(1, contentMode: .fit)
                .overlay(alignment: .bottom) {
                    if let progress = book.ripProgress {
                        // How far the set is: a book shouldn't be made into an audiobook half-ripped.
                        ProgressView(value: progress)
                            .progressViewStyle(.linear)
                            .padding(8)
                            .background(.regularMaterial)
                            .help(book.discsRippedText ?? "")
                    } else if Self.coverOffersFetch(book.metadata, preparing: doc.isPreparing(book.id), hasReview: doc.hasReview(book)) {
                        // No title or author yet: the way to them, and to its cover and chapters.
                        Button {
                            if doc.focusBook(book.id) != nil { doc.requestedSheet = .findInfo }
                        } label: {
                            Label("Fetch Metadata", systemImage: "magnifyingglass")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        // A standard material under it, so it reads on any cover.
                        .background(.regularMaterial, in: .capsule)
                        .padding(8)
                        .help("Look the book up in the catalogues and choose which details, cover and chapters to use")
                    }
                }
            VStack(spacing: 2) {
                Text(book.displayTitle).font(.headline).lineLimit(1)
                Text(book.displayAuthor).font(.callout).lineLimit(1)
                    // "Unknown Author" in italics: a fainter grey would be too faint to read.
                    .foregroundStyle(.secondaryText)
                    .italic(book.metadata.author.isEmpty)
                // The series, or the reader when the library is by reader or there is no series.
                // The line is kept when it is empty, so the cards of a row are one height.
                let reader = book.metadata.narratedBy.isEmpty ? "" : "Read by \(book.metadata.narratedBy)"
                let series = book.metadata.seriesLine
                let second = doc.libraryGrouping == .readers || series.isEmpty ? (reader.isEmpty ? series : reader) : series
                Text(second.isEmpty ? " " : second).font(.detail).foregroundStyle(.secondaryText).lineLimit(1)
                    .accessibilityHidden(second.isEmpty)
                let lines = Self.lengthLines(doc.contentsParts(of: book), length: Format.clock(book.duration))
                let contents = lines[0]
                let line = Self.fitting(lines, room: width - 2 * Self.margin - (book.chapters.isEmpty ? 0 : Self.chevron))
                if book.chapters.isEmpty {
                    Text(line).monospacedDigit().lineLimit(1)
                        .font(.detail).foregroundStyle(.secondaryText)
                        .padding(.top, 2)
                        .accessibilityLabel(contents)
                } else {
                    // The chapters line is the disclosure: the card itself only selects.
                    Button(action: unfold) {
                        HStack(spacing: 3) {
                            Text(line).monospacedDigit().lineLimit(1)
                            Image(systemName: "chevron.down").imageScale(.small).rotationEffect(.degrees(unfolded ? 180 : 0))
                        }
                        .font(.detail).foregroundStyle(.secondaryText)
                        .padding(.horizontal, 6)
                        .clickTarget()
                    }
                    .buttonStyle(.plain)
                    // Its room to click reaches into the card's margin, so the words get the
                    // card's whole width: "136 chapters · 22:26:40" fits the narrowest card.
                    .padding(.horizontal, -6)
                    .help(unfolded ? "Hide the chapters (Space)" : "Show the chapters (Space)")
                    .accessibilityLabel(unfolded ? "Hide chapters" : "Show chapters")
                    .accessibilityValue(contents)
                }
                BookChecks(doc: doc, book: book)
                    .padding(.top, 10)
            }
            .padding(.horizontal, Self.margin)
            .padding(.top, 10)
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity)
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(.rect(cornerRadius: Self.corner))
        .overlay {
            RoundedRectangle(cornerRadius: Self.corner)
                .strokeBorder(selected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.separator), lineWidth: selected ? 3 : 1)
        }
        .shadow(color: .black.opacity(hovered ? 0.22 : 0.1), radius: hovered ? 10 : 4, y: hovered ? 4 : 2)
        .contentShape(.rect(cornerRadius: Self.corner))
        .onHover { hovered = $0 }
        .scaleEffect(Self.popOut(hovered: hovered, reduceMotion: reduceMotion))
        // Over its neighbours while it is the larger one.
        .zIndex(hovered ? 1 : 0)
        .animation(.snappy(duration: 0.2), value: hovered)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(book.displayTitle)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The four things a finished audiobook needs, as round buttons: title and author, cover,
/// chapters, and the audiobook itself.
struct BookChecks: View {
    let doc: LibraryDocument
    let book: Book

    var body: some View {
        let issues = doc.issues(of: book)
        let chapters = doc.chapterState(of: book)
        let named = [BookIssue.title, .author].filter(issues.contains)
        HStack(spacing: 8) {
            let lacking = book.metadata.incompleteDetails
            check("person.text.rectangle", done: named.isEmpty, partial: !lacking.isEmpty,
                  says: Self.detailsSaid(named: named, missing: lacking),
                  does: "Fetch Metadata looks the book up in the catalogues") {
                if doc.focusBook(book.id) != nil { doc.requestedSheet = .findInfo }
            }
            check("photo", done: book.coverArtName != nil,
                  says: book.coverArtName == nil ? "No cover" : "Cover",
                  does: "Choose Cover shows the covers found for the book") {
                if doc.focusBook(book.id) != nil { doc.requestedSheet = .chooseCover }
            }
            check(chapters.cardSymbol, done: chapters.isFound, waiting: chapters == .toReview, says: doc.chapterText(of: book), does: chapters.action?.does) {
                if let action = chapters.action { doc.perform(action, onBook: book.id) }
            }
            .disabled(chapters.action == nil)
            let made = made
            check("books.vertical", done: made.done, says: made.says, does: "Create Audiobook makes the book into an audiobook file") {
                doc.createAudiobooksAsking([book.id])
            }
            .disabled(doc.booksWithAudio([book.id]).isEmpty)
        }
        .controlSize(.regular)
    }

    private var made: (done: Bool, says: String) {
        let kind = book.audiobookOptions.format.fileExtension.uppercased()
        if doc.booksWaitingToBeCreated.contains(book.id) { return (false, "Waiting in the queue to be made into an \(kind)") }
        if let built = book.lastCreated {
            return book.createdState == .upToDate
                ? (true, "\(kind) made \(built.formatted(date: .abbreviated, time: .shortened))")
                : (false, book.changedLine ?? "Changed since the \(kind) was made")
        }
        return OriginalFiles.isAlreadyM4B(book) ? (true, "Already an M4B") : (false, "Not an \(kind) yet")
    }

    /// The small mark on a button's corner: a tick when its part is done, a dot when something
    /// waits for a yes. Colour alone doesn't say it to everyone.
    /// Done with something still to add (`partial`: a named book without its reader or year)
    /// has half a circle in place of the tick.
    nonisolated static func badge(done: Bool, waiting: Bool, partial: Bool = false) -> String? {
        done ? (partial ? "circle.lefthalf.filled" : "checkmark.circle.fill") : waiting ? "circle.fill" : nil
    }

    /// What the first button says: the title or author missing, else what is there and what
    /// would complete it.
    nonisolated static func detailsSaid(named: [BookIssue], missing: [BookField]) -> String {
        if !named.isEmpty { return "Missing: \(named.map(\.rawValue).joined(separator: ", "))" }
        let line = Metadata.detailsLine(missing: missing)
        return missing.isEmpty ? "Title and author, \(line.prefix(1).lowercased() + line.dropFirst())" : "Title and author. \(line)"
    }

    /// A round button, plain and not glass (glass is for the toolbar, above the books, not for
    /// the books themselves): green with a tick when its part is done, grey
    /// when not, and the accent colour with a dot when something found for it waits for a yes
    /// (`waiting`); orange is kept for what is missing.
    private func check(_ symbol: String, done: Bool, waiting: Bool = false, partial: Bool = false, says: String, does: String?, action: @escaping () -> Void) -> some View {
        let colour: Color? = done ? .green : waiting ? .accentColor : nil
        return Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(colour.map(AnyShapeStyle.init) ?? AnyShapeStyle(.secondary))
                .frame(width: 20, height: 20)
        }
        .buttonStyle(RoundCheckStyle())
        .overlay(alignment: .bottomTrailing) {
            if let badge = Self.badge(done: done, waiting: waiting, partial: partial), let colour {
                Image(systemName: badge)
                    .font(.system(size: done ? 10 : 7, weight: .bold))
                    // The tick is white on its colour; the half circle is drawn in the colour itself.
                    .symbolRenderingMode(done && partial ? .monochrome : .palette)
                    .foregroundStyle(done && partial ? AnyShapeStyle(colour) : AnyShapeStyle(.white), colour)
                    .background(Circle().fill(.background).padding(done ? 1 : 0))
                    .offset(x: 3, y: 3)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .help(does.map { "\(says). \($0)." } ?? says)
        .accessibilityLabel(says)
        .accessibilityValue(done ? (partial ? "Some missing" : "Done") : waiting ? "Waiting for you" : "Not done")
    }
}

/// The round buttons' look: the system's small bordered circle, drawn plainly. Four of the
/// system's own on every card took a third of the time the grid needs to be laid out.
private struct RoundCheckStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: 28, height: 28)
            .background(.quaternary.opacity(configuration.isPressed ? 1.6 : 0.8), in: .circle)
            .opacity(isEnabled ? 1 : 0.5)
            .contentShape([.interaction, .focusEffect], .circle)
    }
}

private extension ChapterState {
    var isFound: Bool {
        if case .found = self { return true }
        return false
    }

    var cardSymbol: String {
        switch self {
        case .listening: return "waveform"
        case .waitingToListen: return "clock"
        case .toReview: return "text.badge.checkmark"
        default: return "list.number"
        }
    }
}

private extension ChapterAction {
    var does: String {
        switch self {
        case .find: return "Find Chapters analyses the book for its chapter headings"
        case .review: return "Review shows what was found for the book, to use it"
        case .edit: return "Edit Chapters opens the book"
        }
    }
}
