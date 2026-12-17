import Foundation
import Observation
import AudiobookCore
import AudiobookEngine
import ServerClient

/// A CD drive on another computer: a SonusLibri server (Linux, Docker) whose drive this Mac
/// steers. The disc is ripped there and the book goes into the server's library, or, with
/// `ripHere`, comes over into this Mac's library after each disc and leaves the server once
/// all its discs are in (#204).
@MainActor @Observable
final class RemoteCD {
    static let shared = RemoteCD()

    static let tokenService = "remoteServer.token"
    private static let addressKey = "remoteServer.address"
    private static let chosenKey = "remoteServer.chosen"
    private static let usesDriveKey = "remoteServer.usesDrive"
    private static let ripHereKey = "remoteServer.ripHere"
    private static let bringingKey = "remoteServer.bringing"

    /// The server's address as typed in Settings.
    var address: String { didSet { Platform.settings.set(address, forKey: Self.addressKey) } }
    /// The token created in the server's Settings; empty only for a server that answers this Mac alone.
    var token: String { didSet { Platform.secrets.setSecret(token.isEmpty ? nil : token, for: Self.tokenService) } }
    /// Whether Import CD shows the server's drive or this Mac's.
    var chosen: Bool { didSet { Platform.settings.set(chosen, forKey: Self.chosenKey) } }
    /// Whether this Mac imports CDs with the server's drive at all. On unless it is unticked.
    var usesDrive: Bool { didSet { Platform.settings.set(usesDrive, forKey: Self.usesDriveKey) } }
    /// Whether the server's drive is offered in Import CD: it is wanted here, and the server
    /// hasn't said that it isn't shared.
    var offersDrive: Bool { server != nil && usesDrive && ServerSharing.shared.welcome?.drive != false }
    /// Whether discs ripped in the server's drive come over into this Mac's library.
    var ripHere: Bool { didSet { Platform.settings.set(ripHere, forKey: Self.ripHereKey) } }
    /// The server's books that come over here, by the server's id: this library's id for each,
    /// "" until it is here. Kept, so a book ripped while this Mac was away still comes over.
    private(set) var bringing: [String: String] { didSet { Platform.settings.set(bringing, forKey: Self.bringingKey) } }
    /// Discs imported from here to come over, until the server names their book.
    private var startedDiscs: Set<String> = []
    private var broughtAt: Int?
    private var isBringing = false
    /// What came over last, for the window.
    private(set) var brought: String?

    /// What the server last said; nil before it has answered.
    private(set) var state: RemoteState?
    /// Why the server can't be used, when it can't.
    private(set) var problem: String?
    /// What the server refused to do just now, in its words.
    var refusal: String?
    /// The server's question before importing a disc the book already has.
    var question: String?

    private init() {
        // Pictures show a made-up server, never the person's own.
        let pictured = DocumentRegistry.isForPictures
        address = pictured ? "server:8080" : Platform.settings.string(forKey: Self.addressKey) ?? ""
        // The self-test draws the window too; it leaves the person's token in the keychain.
        token = pictured ? "made-up" : DocumentRegistry.leavesServicesAlone ? "" : Platform.secrets.secret(for: Self.tokenService) ?? ""
        chosen = Platform.settings.bool(forKey: Self.chosenKey)
        usesDrive = Platform.settings.object(forKey: Self.usesDriveKey) as? Bool ?? true
        ripHere = Platform.settings.bool(forKey: Self.ripHereKey)
        bringing = Platform.settings.object(forKey: Self.bringingKey) as? [String: String] ?? [:]
    }

    var server: RemoteServer? { RemoteServer(address: address, token: token) }
    /// The server's name for the window: its host.
    var name: String { server?.base.host ?? "Server" }

    /// Asks the server what it knows now.
    func refresh() async {
        guard let server else {
            state = nil
            problem = RemoteServer.whyNot(address: address, token: token)
            return
        }
        do {
            let before = state
            state = try await server.state()
            problem = nil
            if let before, let state { tellFinished(before: before, now: state) }
            // A disc imported from here to come over: its book is known once it rips.
            for rip in state?.rips ?? [] {
                guard let key = rip.discKey, startedDiscs.contains(key), let book = rip.bookID else { continue }
                startedDiscs.remove(key)
                if bringing[book.uuidString] == nil { bringing[book.uuidString] = "" }
            }
        } catch let wrong as RemoteProblem {
            // Cut off for a moment, the window keeps what it last knew and says so.
            if wrong.status != 0 { state = nil }
            problem = wrong.words
        } catch {
            problem = error.localizedDescription
        }
    }

    /// Keeps asking while the window shows the server's drive, bringing over what is ready.
    /// Ends when its task is cancelled.
    func watch(into doc: LibraryEngine) async {
        watching += 1
        defer { watching -= 1 }
        while !Task.isCancelled {
            await refresh()
            // Files take a while to come over; the window keeps showing the server meanwhile.
            if !isBringing { Task { await bringOver(into: doc) } }
            try? await Task.sleep(for: .milliseconds(1500))
        }
    }

    /// While the library is open and books are still to come over, asks now and then even
    /// with Import CD closed, so a set ripped while the window was away still comes over.
    func keepBringing(into doc: LibraryEngine) async {
        while !Task.isCancelled {
            if watching == 0, !bringing.isEmpty || !startedDiscs.isEmpty {
                await refresh()
                await bringOver(into: doc)
            }
            try? await Task.sleep(for: .seconds(15))
        }
    }
    private var watching = 0

    /// A disc that was ripping in the server's drive and is done now, said in a notification
    /// as a disc done in this Mac's drive is (#202).
    private func tellFinished(before: RemoteState, now: RemoteState) {
        guard AppSettings.shared.notifyAfterCD else { return }
        for rip in before.rips where !rip.canceled && !now.rips.contains(where: { $0.title == rip.title && $0.discKey == rip.discKey }) {
            let book = now.books.first { $0.id == rip.bookID }?.title ?? ""
            let disc = rip.disc.map { "Disc \($0)" } ?? "A disc"
            let next = now.discs.lines?.first.map { $0 + "." } ?? ""
            let here = ripHere && rip.bookID.map { bringing[$0.uuidString] != nil } == true ? " It comes over to this Mac next." : ""
            Notifier.shared.post(title: book.isEmpty ? "\(disc) is imported on \(name)" : "\(disc) of “\(book)” is imported on \(name)",
                                 body: (next + here).trimmingCharacters(in: .whitespaces))
        }
    }

    /// Notes that the disc in the drive, about to be imported, comes over here.
    private func noteImport() {
        guard ripHere, let session = state?.discs.session else { return }
        if session.target != "new", UUID(uuidString: session.target) != nil {
            if bringing[session.target] == nil { bringing[session.target] = "" }
        } else {
            startedDiscs.insert(session.disc)
        }
    }

    /// Takes each book that comes over here once the server has no disc of it ripping: the
    /// files this library doesn't have yet are brought over, and a book with all its discs in
    /// is taken off the server. Asked again only when the server's state has changed.
    func bringOver(into doc: LibraryEngine) async {
        guard let server, let state, !isBringing else { return }
        guard !bringing.isEmpty, broughtAt != state.revision else { return }
        isBringing = true
        defer { isBringing = false }
        var settled = true
        for (serverKey, localKey) in bringing {
            guard let id = UUID(uuidString: serverKey), state.books.contains(where: { $0.id == id }) else {
                // Gone from the server: there is nothing more to bring.
                bringing[serverKey] = nil
                continue
            }
            if state.rips.contains(where: { $0.bookID == id }) { settled = false; continue }
            do {
                let book = try await server.book(id)
                brought = "Bringing \(book.metadata.title.isEmpty ? "the book" : "“\(book.metadata.title)”") to this Mac…"
                let here = try await doc.takeRemoteBook(book, existing: UUID(uuidString: localKey), audio: { file, url in
                    try await server.download("/api/files/\(file.id.uuidString)/original", to: url)
                }, cover: {
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                    defer { try? FileManager.default.removeItem(at: url) }
                    try await server.download("/api/books/\(id.uuidString)/cover", to: url)
                    return try Data(contentsOf: url)
                })
                bringing[serverKey] = here.uuidString
                let discs = book.importedDiscs.sorted()
                brought = "\(book.metadata.title.isEmpty ? "The book" : "“\(book.metadata.title)”")"
                    + (discs.count > 1 ? ", discs \(discs.map(String.init).joined(separator: ", ")), is" : " is") + " in this Mac's library."
                if RemoteCopy.isComplete(book, askingForMore: state.discs.set?.book == id) {
                    try await server.act("books/remove", ["ids": [serverKey]])
                    bringing[serverKey] = nil
                    if AppSettings.shared.notifyAfterCD {
                        Notifier.shared.post(title: "“\(book.metadata.title)” is in this Mac's library",
                                             body: "Every disc came over from \(name), and the book is off the server.")
                    }
                }
            } catch let wrong as RemoteProblem {
                refusal = "The disc couldn't be brought to this Mac: \(wrong.words)"
                settled = false
            } catch {
                refusal = "The disc couldn't be brought to this Mac: \(error.localizedDescription)"
                settled = false
            }
        }
        if settled { broughtAt = state.revision }
    }

    /// Does one thing on the server; a refusal is kept in its words.
    func send(_ what: String, _ body: [String: any Sendable] = [:]) async {
        guard let server else { return }
        refusal = nil
        var body = body
        if what == "discs/rip" {
            noteImport()
            body["mac"] = ServerSharing.shared.mac
        }
        do {
            try await server.act(what, body)
        } catch let wrong as RemoteProblem {
            refusal = wrong.words
        } catch {
            refusal = error.localizedDescription
        }
        await refresh()
    }

    /// Imports the disc in the server's drive, unless the server first has a question.
    func importDisc() async {
        guard let server else { return }
        refusal = nil
        noteImport()
        do {
            question = try await server.confirm(mac: ServerSharing.shared.mac)
        } catch let wrong as RemoteProblem {
            refusal = wrong.words
        } catch {
            refusal = error.localizedDescription
        }
        await refresh()
    }

    /// How the server is doing, for its icon in the toolbar; nil while none is set up.
    private(set) var standing: ServiceStatus?

    /// Asks the server whether it is there and lets this Mac in.
    func look() async {
        guard let server else {
            let problem = RemoteServer.whyNot(address: address, token: token)
            standing = problem.map {
                ServiceStatus(id: "sonuslibri", name: "SonusLibri Server", standing: .trouble, words: "Needs a look", detail: ServiceStatus.line($0))
            }
            return
        }
        let found = await server.standing(after: standing)
        // The address or token was changed meanwhile: the answer is about another server.
        if server == self.server { standing = found }
    }

    /// Keeps asking until its task is cancelled.
    func keepLooking() async {
        while !Task.isCancelled {
            await look()
            try? await Task.sleep(for: .seconds(15))
        }
    }

    /// A made-up standing for pictures of the window (`--demo-books services`).
    func picture(_ status: ServiceStatus) { standing = status }

    /// For Settings: whether the address and token reach a server, in words.
    func check() async -> String {
        await refresh()
        if let problem { return problem }
        guard let state else { return "Enter the server's address first." }
        return state.discs.session != nil ? "Connected. A disc is in the server's drive."
            : "Connected. \(state.books.count == 1 ? "1 book" : "\(state.books.count) books") in the server's library."
    }
}
