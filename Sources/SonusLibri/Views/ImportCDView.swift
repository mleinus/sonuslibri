import SwiftUI
import AudiobookCore
import PlatformMac
import ServerClient

/// The small window ⏺ opens: the book the disc was found to be, every detail editable (a disc
/// nobody knows, or a set whose size isn't known, is simply typed in), and Import. Importing
/// closes it; the rip and the discs still to insert show in the status display.
struct ImportCDView: View {
    let doc: LibraryDocument
    @Bindable var session: CDImportSession
    @Environment(\.openSettings) private var openSettings
    @ViewState private var showOptions = false
    @Bindable private var remote = RemoteCD.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Discs are ripped as audiobooks only for now (owner, December 2026): the Audiobook /
            // Music switch (`session.music`) is left out.
            Text("Import CD").font(.headline)
            if remote.server != nil {
                // A server's drive beside this Mac's: the disc is ripped where the drive is.
                SegmentedBar("Drive", selection: $remote.chosen, options: [(false, "This Mac"), (true, remote.name)])
                    .help("This Mac: the disc in this Mac's drive, into this library. \(remote.name): the disc in the server's drive, into the server's library.")
                    .disabled(session.importing)
            }
            if remote.server != nil, remote.chosen {
                RemoteCDPanel(doc: doc) { doc.requestedSheet = nil }
            } else if session.cd == nil {
                waitingForDisc
            } else {
                // Scrolls when the sheet is taller than its window (Tracks & Quality open in a
                // short window), so Import stays in reach. Inset by the width of a focus ring,
                // which the scroll view would otherwise cut off at its edges.
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .top, spacing: 16) {
                            cover.frame(width: 128, height: 128)
                            fields
                        }
                        found
                        setDiscs
                        DisclosureGroup("Tracks & Quality", isExpanded: $showOptions) { options.padding(.top, 6) }
                    }
                    .padding(4)
                }
                .scrollBounceBehavior(.basedOnSize)
                .padding(-4)
            }
            if remote.server == nil || !remote.chosen { buttons }
        }
        .padding(20)
        .frame(width: 580)
        .fitsInSheetWindow()
        .alert(session.askAgainText, isPresented: $session.askAgain) {
            Button("Import Again") { session.rip() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Would you like to import it again?") }
        .onAppear {
            session.refresh()
            if AppSettings.shared.notifyAfterCD { Notifier.shared.requestPermission() }
            if let demo = DemoBooks.editionsDemo { session.demo(title: demo.title, author: demo.author) }
        }
    }

    // MARK: The book

    /// The cover the book gets: the edition's, else the book's own, else a disc.
    @ViewBuilder private var cover: some View {
        if let found = session.cover, let image = NSImage(data: found.data) {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                .help("Cover\(found.size.map { " \($0.width) × \($0.height)" } ?? "") from \(found.candidate.source)"
                      + (found.candidate.note.isEmpty ? "" : " (\(found.candidate.note))"))
        } else if let url = session.chosenEdition?.thumbnailURL {
            AsyncImage(url: url) { $0.resizable().aspectRatio(contentMode: .fit) } placeholder: { ProgressView() }
                .help(session.chosenEdition?.coverSize.map { "Cover \($0.width) × \($0.height) from \(session.chosenEdition?.source(of: .cover) ?? "")" } ?? "")
        } else if let image = doc.image(named: session.targetBook?.coverArtName) {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
        } else {
            RoundedRectangle(cornerRadius: Corner.small)
                .fill(.quaternary)
                .overlay(Image(systemName: "opticaldisc").font(.system(size: 42, weight: .light)).foregroundStyle(.secondaryText))
                .accessibilityHidden(true)
        }
    }

    private var fields: some View {
        Form {
            if !session.matches.isEmpty {
                // Always offered, so a disc the services name wrongly can be put right (or named
                // by hand); the choice is remembered for this disc.
                Picker("Disc information:", selection: $session.chosenByPerson) {
                    ForEach(session.matches) { Text($0.label).tag(UUID?.some($0.id)) }
                    Divider()
                    Text("Don't Use Disc Information").tag(UUID?.none)
                }
            }
            TextField(session.music ? "Album:" : "Title:", text: $session.title,
                      prompt: Text(session.music ? "The album's name" : "The book's title"))
            TextField(session.music ? "Artist:" : "Author:", text: $session.author,
                      prompt: Text(session.music ? "The artist" : "The book's author"))
            if !session.music {
                TextField("Read by:", text: $session.narrator, prompt: Text("The reader, when known"))
            }
            LabeledContent("Disc:") {
                HStack(spacing: 6) {
                    TextField("", value: number, format: .number, prompt: Text("1"))
                        .frame(width: 40)
                        .multilineTextAlignment(.trailing)
                    Stepper("", value: number, in: 1...999).labelsHidden()
                    Text("of").foregroundStyle(.secondaryText)
                    TextField("", text: $session.discCountText, prompt: Text("?"))
                        .frame(width: 40)
                        .multilineTextAlignment(.trailing)
                        .help("How many discs the set has; leave empty when you don't know")
                }
                .labelsHidden()
            }
            if !session.editions.isEmpty {
                Picker("Edition:", selection: $session.edition) {
                    if session.edition == nil { Text("Choose the set you have…").tag(String?.none) }
                    ForEach(session.editions) { Text(ImportCDView.editionLabel($0)).tag(String?.some($0.id)) }
                    Divider()
                    Text("Don't Use Library Details").tag(String?.some(CDImportSession.noEdition))
                }
            }
            Picker("Add to:", selection: $session.target) {
                Text("New Book").tag(CDImportSession.newBook)
                Divider()
                ForEach(doc.data.books.filter(\.isListed)) { book in
                    Text(book.listTitle).tag(book.id.uuidString)
                }
            }
        }
        .formStyle(.columns)
    }

    /// The disc's number, chosen by hand when it is changed.
    private var number: Binding<Int> {
        Binding(get: { session.disc }, set: { if $0 != session.disc { session.choose(disc: $0) } })
    }

    /// One line on what was found, or what is missing and how to fill it in.
    @ViewBuilder private var found: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let trying = session.trying {
                note("Looking the disc up on \(trying)…", progress: true)
            } else if session.toc == nil || session.checkingChannels && session.matches.isEmpty && session.attempts.isEmpty {
                note("Reading the disc…", progress: true)
            } else if let match = session.match {
                note("Recognised by \(match.service): \(match.album)\(match.artist.isEmpty ? "" : " — \(match.artist)")", symbol: "checkmark.circle", color: .green)
            } else if !session.matches.isEmpty {
                note("Disc information not used: the title, author and track names are yours to type.", symbol: "pencil.circle", color: .secondary)
            } else {
                HStack(spacing: 8) {
                    note("Not recognised by the lookup services: type the title and author above.", symbol: "questionmark.circle", color: .orange)
                    if !finders.isEmpty {
                        Button("Find CD Sets") { session.findEditions() }
                            .controlSize(.small)
                            .help("Look the book's CD sets up in \(finderNames)")
                            .disabled(session.title.trimmingCharacters(in: .whitespaces).isEmpty || session.findingEditions)
                    }
                }
            }
            if session.findingEditions {
                note("Looking for the book's CD sets in \(finderNames)…", progress: true)
            } else if session.editionUndecided {
                note("\(Set(session.editions.map(\.source)).sorted().joined(separator: " and ")) list \(session.editions.count) CD sets of this book: choose the one you have.",
                     symbol: "exclamationmark.circle", color: .orange)
            } else if let e = session.chosenEdition {
                note("\(ImportCDView.editionLabel(e))", symbol: "books.vertical", color: .secondary)
            } else if let editionNote = session.editionNote {
                note(editionNote, symbol: "info.circle", color: .secondary)
            }
            if session.discCount == nil, !session.working {
                note("Number of discs not known: type it if you know it, so the app can ask for the rest.", symbol: "number.circle", color: .secondary)
            }
            if let errorText = session.errorText {
                note(errorText, symbol: "exclamationmark.triangle", color: .red)
            }
        }
        .font(.callout)
    }

    private func note(_ text: String, symbol: String = "", color: Color = .secondary, progress: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if progress { ProgressView().controlSize(.small) } else { Image(systemName: symbol).foregroundStyle(color) }
            Text(text).foregroundStyle(color == .red ? .red : .primary).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The plugins that find a book's CD sets (Finna, …), by name.
    private var finders: [any EditionFinder] { Plugins.shared.enabled((any EditionFinder).self) }
    private var finderNames: String {
        let names = finders.map(\.name)
        return names.count > 1 ? names.dropLast().joined(separator: ", ") + " and " + names.last! : names.first ?? ""
    }

    // MARK: Tracks & Quality

    private var options: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                if session.matches.isEmpty && !session.attempts.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(session.attempts, id: \.self) { a in
                            Text("\(a.service): \(a.outcome)").font(.caption).foregroundStyle(.secondaryText).textSelection(.enabled)
                        }
                    }
                }
                Spacer(minLength: 0)
                Button("Look Up Again") { session.lookUp() }
                    .disabled(session.trying != nil || session.toc == nil)
                    .controlSize(.small)
                if session.matches.isEmpty && !session.attempts.isEmpty {
                    Button("Lookup Settings…") { openSettings() }.controlSize(.small)
                }
            }
            Table($session.tracks) {
                TableColumn("") { $t in Toggle("Import track \(t.number)", isOn: $t.include).labelsHidden() }.width(24)
                TableColumn("#") { $t in Text("\(t.number)").monospacedDigit() }.width(28)
                TableColumn("Tracks") { $t in TextField("Name of track \(t.number)", text: $t.name).labelsHidden() }
            }
            .frame(height: 140)
            Form {
                Picker("Import as:", selection: $session.asSingleFile) {
                    Text("A File per Track").tag(false)
                    Text("One File for the Disc").tag(true)
                }
                .pickerStyle(.radioGroup)
                .horizontalRadioGroupLayout()
                Picker("Format:", selection: Binding(get: { session.lossless }, set: { value in
                    session.lossless = value
                    if session.music { AppSettings.shared.musicLossless = value } else { AppSettings.shared.cdLossless = value }
                })) {
                    Text("AAC").tag(false)
                    Text("Apple Lossless").tag(true)
                }
                .frame(maxWidth: 240)
                if !session.lossless {
                    Picker("Quality:", selection: Binding(get: { session.settings.preset == .custom ? .mono : session.settings.preset },
                                                          set: { session.settings.applyPreset($0) })) {
                        Text("Match the Disc").tag(QualityPreset.source)
                        Divider()
                        ForEach(QualityPreset.menuOrder.filter { $0 != .custom && $0 != .source }) { Text($0.menuTitle).tag($0) }
                    }
                    .frame(maxWidth: 340)
                }
                Text(qualityText).font(.caption).foregroundStyle(.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                if !session.lossless && session.stereo == true && session.settings.preset.isMono {
                    Text("This disc is in stereo; this quality makes the book mono.").font(.caption).foregroundStyle(.warningText)
                }
            }
            .formStyle(.columns)
        }
    }

    /// The format the set's discs already in the book have, which Match the Disc keeps.
    private var setFormat: AudioSettings? {
        session.targetBook.flatMap { AudioSettings.matching($0.chapters.flatMap(\.files)) }
    }

    private var qualityText: String {
        let channels = session.checkingChannels ? "Checking whether the disc is stereo…"
            : session.stereo.map { $0 ? "This disc is in stereo." : "This disc is mono: both channels carry the same sound." } ?? ""
        let numbers = session.lossless
            ? "Apple Lossless: an exact copy of the disc, about 5 MB a minute."
            : (session.settings.preset != .source ? session.settings.summary
               : setFormat.map { "Like the set's other discs: \($0.numbersSummary)" }
               ?? session.settings.matchingDisc(stereo: session.stereo ?? true).numbersSummary)
        let place = "Kept in the library, \((doc.library.root.path as NSString).abbreviatingWithTildeInPath)."
        return [numbers, channels, place].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    // MARK: No disc

    /// No disc in the drive: what to insert, and whether it is imported by itself.
    private var waitingForDisc: some View {
        VStack(spacing: 8) {
            Image(systemName: "opticaldisc").font(.system(size: 40, weight: .light))
            let remaining = session.setRemaining
            Text(session.setBook == nil ? "Insert an Audio CD"
                 : remaining.count > 1 ? "Insert Another Disc of \(session.bookLabel)" : "Insert \(session.discLabel) of \(session.bookLabel)")
                .font(.title3)
            if remaining.count > 1 {
                Text("Still to go: \(CDRip.discList(remaining)), in any order.").font(.callout)
            }
            setDiscs
            ForEach(doc.waitingRips) { paused in
                HStack(spacing: 8) {
                    Text("\(paused.label) · \(paused.toContinue)").font(.callout)
                    Button("Throw Away") { doc.discardPausedRip(paused.discKey) }
                        .controlSize(.small)
                        .help(RipJournal.throwAwayHelp)
                }
            }
            if session.setBook != nil {
                Toggle("Import each disc of the set as soon as it's inserted", isOn: Binding(
                    get: { AppSettings.shared.continueDiscs }, set: { AppSettings.shared.continueDiscs = $0 }))
                    .controlSize(.small)
                Button("Stop Asking for Discs of This Book") { session.endSet() }
                    .controlSize(.small)
            }
            Text("Audiobook CDs are ordinary audio CDs. MP3 CDs are added like other audio files: drag the disc into the library.")
                .font(.caption)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(.secondaryText)
        .frame(maxWidth: .infinity, minHeight: 180)
    }

    // MARK: The discs of the set

    private var setDiscs: some View {
        let book = session.setBook.flatMap { id in doc.data.books.first { $0.id == id } } ?? (session.cd == nil ? nil : session.targetBook)
        let ripping = doc.reservedDiscs(of: book?.id)
        let now = session.cd == nil ? ripping : ripping.union([session.disc])
        let count = (session.cd == nil ? nil : session.discCount) ?? book?.discCount
        return DiscDotsRow(dots: DiscDots.row(count: count, done: Array((book?.importedDiscs ?? []).subtracting(now)), now: Array(now)),
                           choose: session.cd == nil || session.importing || session.working ? nil : { session.choose(disc: $0) })
            .frame(maxWidth: session.cd == nil ? 360 : .infinity)
    }

    // MARK: Buttons

    private var buttons: some View {
        HStack {
            HelpButton(topic: HelpTopic.sheet(.importCD))
            Button { if let cd = session.cd { try? Plugins.discReader.eject(cd) } } label: { Label("Eject", systemImage: "eject.fill").labelStyle(.iconOnly) }
                .help("Eject the disc")
                .disabled(session.cd == nil || session.importing)
            Toggle("Eject when done", isOn: Binding(get: { AppSettings.shared.ejectAfterCD },
                                                    set: { AppSettings.shared.ejectAfterCD = $0 }))
            Spacer()
            Button("Cancel", role: .cancel) { doc.requestedSheet = nil }
                .keyboardShortcut(.cancelAction)
            Button { session.confirm() } label: {
                Label("Import", systemImage: "record.circle.fill")
            }
            .keyboardShortcut(.defaultAction)
            .disabled(!session.canImport)
            .help(session.canImport ? "Rip the disc into the book; the window closes and the status display follows the rip"
                  : session.working ? "Still working the disc out…" : "Insert a disc, and choose the CD set if asked")
        }
    }

    /// "11 CDs, 13 h 41 min · Toivo Rinne · 2011 WSOY (Finna)". Readers past two are
    /// shortened ("Kalle Rautamo, Mauri Lehto and 15 others").
    static func editionLabel(_ e: BookResult) -> String {
        let publisher = e.copyright.replacingOccurrences(of: "℗", with: "").trimmingCharacters(in: .whitespaces)
        let readers = e.narrator.map { list -> String in
            let names = list.components(separatedBy: ", ")
            return names.count > 2 ? names.prefix(2).joined(separator: ", ") + " and \(names.count - 2) others" : list
        }
        return [e.edition, readers, publisher.isEmpty ? e.year.map(String.init) : publisher]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ") + " (\(e.source))"
    }
}
