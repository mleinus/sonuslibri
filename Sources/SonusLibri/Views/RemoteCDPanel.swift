import SwiftUI
import AudiobookCore
import ServerClient

/// One dot for each disc of a set: a check on green for those in the book, the accent on the
/// one in the drive or being read, a plain number on those still to come. With `choose`, a disc
/// still to come is a button that says the disc in the drive is that one.
struct DiscDotsRow: View {
    let dots: [(number: Int, state: DiscDots.State)]
    var choose: ((Int) -> Void)?

    var body: some View {
        if dots.count > 1 {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 24, maximum: 24), spacing: 6)], alignment: .leading, spacing: 6) {
                ForEach(dots, id: \.number) { dot in
                    let words = dot.state == .now ? "this one" : dot.state == .done ? "imported" : "still to come"
                    if let choose, dot.state == .todo {
                        ChoosableDisc(number: dot.number) { choose(dot.number) }
                    } else {
                        ZStack {
                            Circle().fill(dot.state == .now ? AnyShapeStyle(Color.accentColor) : dot.state == .done ? AnyShapeStyle(Color.green) : AnyShapeStyle(.quaternary))
                            if dot.state == .done {
                                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                            } else {
                                Text("\(dot.number)").font(.system(size: 11, weight: dot.state == .now ? .bold : .regular).monospacedDigit())
                                    .foregroundStyle(dot.state == .now ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                            }
                        }
                        .frame(width: 24, height: 24)
                        .help("Disc \(dot.number): \(words)")
                        .accessibilityElement()
                        .accessibilityLabel("Disc \(dot.number), \(words)")
                    }
                }
            }
        }
    }
}

/// A disc still to come, as a button: it takes the accent under the pointer.
private struct ChoosableDisc: View {
    let number: Int
    let choose: () -> Void
    @ViewState private var pointed = false

    var body: some View {
        Button(action: choose) {
            Text("\(number)").font(.system(size: 11).monospacedDigit())
                .foregroundStyle(pointed ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .frame(width: 24, height: 24)
                .background(Circle().fill(pointed ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { pointed = $0 }
        .help("The disc in the drive is disc \(number)")
        .accessibilityLabel("The disc in the drive is disc \(number)")
    }
}

/// Import CD with a server's drive: what the disc there is, every detail editable, Import,
/// and how the rip is going. The same steps as with this Mac's drive; the book is made on
/// the server.
struct RemoteCDPanel: View {
    let doc: LibraryDocument
    let close: () -> Void
    @Bindable private var remote = RemoteCD.shared
    @Environment(\.openSettings) private var openSettings

    private enum Field: Hashable { case title, author, narrator, count }
    @FocusState private var focused: Field?
    @ViewState private var title = ""
    @ViewState private var author = ""
    @ViewState private var narrator = ""
    @ViewState private var count = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let state = remote.state {
                ForEach(state.rips, id: \.title) { rip in ripping(rip) }
                if let session = state.discs.session, !session.importing {
                    fields(session, books: state.books)
                } else if state.rips.isEmpty {
                    waiting(state.discs)
                }
                DiscDotsRow(dots: state.discs.row, choose: state.discs.canChoose ? { number in
                    Task { await remote.send("discs/session", ["disc": number]) }
                } : nil)
                ForEach(state.discs.waiting, id: \.key) { paused in
                    HStack(spacing: 8) {
                        Text("\(paused.label) · \(paused.progress)").font(.callout).foregroundStyle(.secondaryText)
                        Button("Throw Away") { Task { await remote.send("rips/\(paused.key)/discard") } }.controlSize(.small)
                    }
                }
                if state.discs.set != nil {
                    Button("Stop Asking for Discs of This Book") { Task { await remote.send("discs/end-set") } }.controlSize(.small)
                }
            } else if remote.problem == nil {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Asking \(remote.name)…") }
                    .frame(maxWidth: .infinity, minHeight: 120)
            }
            if let brought = remote.brought {
                Label(brought, systemImage: "arrow.down.circle")
                    .font(.callout)
                    .foregroundStyle(.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let words = remote.problem ?? remote.refusal ?? remote.state?.discs.session?.error {
                Label(words, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            buttons
        }
        .task { await remote.watch(into: doc) }
        .onChange(of: remote.state?.discs.session) { _, session in take(session) }
        .onChange(of: focused) { old, _ in if let old { commit(old) } }
        .alert(remote.question ?? "", isPresented: Binding(get: { remote.question != nil }, set: { if !$0 { remote.question = nil } })) {
            Button("Import Again") { Task { await remote.send("discs/rip") } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Would you like to import it again?") }
    }

    /// The server's values go into the fields, except the one being typed in.
    private func take(_ session: RemoteState.Session?) {
        guard let session else { return }
        if focused != .title { title = session.title }
        if focused != .author { author = session.author }
        if focused != .narrator { narrator = session.narrator }
        if focused != .count { count = session.discCount }
    }

    /// What a field's typing changes on the server; nil when it is as the server has it.
    private func change(_ field: Field) -> [String: any Sendable]? {
        guard let session = remote.state?.discs.session else { return nil }
        return switch field {
        case .title: title == session.title ? nil : ["title": title]
        case .author: author == session.author ? nil : ["author": author]
        case .narrator: narrator == session.narrator ? nil : ["narrator": narrator]
        case .count: count == session.discCount ? nil : ["discCount": count]
        }
    }

    private func commit(_ field: Field) {
        if let change = change(field) { Task { await remote.send("discs/session", change) } }
    }


    private func ripping(_ rip: RemoteState.Rip) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(rip.title).font(.headline)
            ProgressView(value: rip.fraction ?? 0)
            HStack {
                Text([rip.step, rip.timeLeft ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")).font(.callout).foregroundStyle(.secondaryText)
                Spacer()
                if let key = rip.discKey {
                    Button(rip.canceled ? "Stopping…" : "Stop") { Task { await remote.send("rips/\(key)/stop") } }
                        .disabled(rip.canceled)
                        .help("Stop reading this disc; what is read is kept and continues when the disc goes in again")
                }
            }
        }
    }

    private func fields(_ session: RemoteState.Session, books: [RemoteState.Book]) -> some View {
        Form {
            if !session.matches.isEmpty {
                Picker("Disc information:", selection: Binding(get: { session.chosen }, set: { chosen in
                    Task { await remote.send("discs/session", ["chosen": chosen ?? NSNull()]) }
                })) {
                    ForEach(session.matches) { match in
                        Text([match.album, match.artist, match.year ?? ""].filter { !$0.isEmpty }.joined(separator: " — ") + " (\(match.service))").tag(String?.some(match.id))
                    }
                    Divider()
                    Text("Don't Use Disc Information").tag(String?.none)
                }
            }
            Picker("Goes into:", selection: Binding(get: { session.target }, set: { target in
                Task { await remote.send("discs/session", ["target": target]) }
            })) {
                Text("A New Book").tag("new")
                // The server may hold an empty book of its own for the disc: listed, so the choice shows.
                ForEach(books.filter { !$0.title.isEmpty || $0.id.uuidString == session.target }) { book in
                    Text(book.title.isEmpty ? "A New Book" : book.title).tag(book.id.uuidString)
                }
            }
            TextField("Title:", text: $title, prompt: Text("The book's title")).focused($focused, equals: .title)
            TextField("Author:", text: $author, prompt: Text("The book's author")).focused($focused, equals: .author)
            TextField("Read by:", text: $narrator, prompt: Text("The reader, when known")).focused($focused, equals: .narrator)
            LabeledContent("Disc:") {
                HStack(spacing: 6) {
                    Text("\(session.number)").monospacedDigit().frame(minWidth: 24, alignment: .trailing)
                    Stepper("Disc number", value: Binding(get: { session.number }, set: { number in
                        Task { await remote.send("discs/session", ["disc": number]) }
                    }), in: 1...999).labelsHidden()
                    Text("of").foregroundStyle(.secondaryText)
                    TextField("", text: $count, prompt: Text("?"))
                        .frame(width: 40)
                        .multilineTextAlignment(.trailing)
                        .focused($focused, equals: .count)
                        .help("How many discs the set has; leave empty when you don't know")
                }
            }
            LabeledContent("On the disc:") {
                let included = session.tracks.filter(\.include).count
                Text(session.working ? "Looking the disc up…" : "\(included) of \(session.tracks.count) tracks · \(session.disc)")
                    .foregroundStyle(.secondaryText)
            }
        }
        .onSubmit { if let focused { commit(focused) } }
        .onAppear { take(session) }
    }

    private func waiting(_ discs: RemoteState.Discs) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "opticaldisc").font(.system(size: 40, weight: .light))
            Text(discs.lines?.first ?? "Insert an Audio CD in \(remote.name)’s Drive").font(.title3)
            Text(discs.lines?.dropFirst().first ?? "It shows up here by itself. The book is made in the server's library.").font(.callout)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(.secondaryText)
        .frame(maxWidth: .infinity, minHeight: 150)
    }

    private var buttons: some View {
        let session = remote.state?.discs.session
        return HStack {
            Button { Task { await remote.send("discs/eject") } } label: { Label("Eject", systemImage: "eject.fill").labelStyle(.iconOnly) }
                .help("Eject the disc in the server's drive")
                .disabled(session == nil || session?.importing == true)
            Button("Re-check") { Task { await remote.send("discs/recheck") } }
                .help("Have the server look at its drive again, and the disc in it up again")
                .disabled(remote.state == nil)
            if remote.state == nil, remote.problem != nil {
                Button("Open Settings…") { close(); openSettings() }
            }
            Spacer()
            Button("Close", role: .cancel) { close() }
                .keyboardShortcut(.cancelAction)
            Button {
                // What is typed and not yet sent goes first, so Import imports what the window shows.
                let typed = focused.flatMap(change)
                Task {
                    if let typed { await remote.send("discs/session", typed) }
                    if remote.refusal == nil { await remote.importDisc() }
                }
            } label: {
                Label("Import", systemImage: "record.circle.fill")
            }
            .keyboardShortcut(.defaultAction)
            .disabled(session?.canImport != true || session?.importing == true)
            .help("Rip the disc on \(remote.name) into its library; this window follows the rip")
        }
    }
}
