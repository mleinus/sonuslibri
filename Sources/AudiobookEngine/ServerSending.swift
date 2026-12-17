import Foundation
import Observation
import AudiobookCore
import ServerPlugins

/// Sending audiobooks already made to a home server (Audiobookshelf, Plex, Jellyfin): books in
/// the library whose audiobook files are still where they were made, or audiobook files chosen
/// in the Finder. New audiobooks go by themselves to the servers switched on in Settings.
extension LibraryEngine {
    /// One audiobook to send: its files, details and cover.
    package nonisolated struct ServerItem: Sendable {
        package var title: String
        package var files: [URL]
        package var metadata: Metadata
        package var cover: Data?

        package init(title: String, files: [URL], metadata: Metadata, cover: Data?) {
            self.title = title
            self.files = files
            self.metadata = metadata
            self.cover = cover
        }
    }

    /// The home servers added in Settings → Services whose settings are filled in, switched on
    /// or not, in Settings' order.
    package static var readyServers: [HomeServerTarget] {
        _ = Plugins.shared.revision
        let added = Set(Plugins.addedServices.map(\.id))
        return Plugins.registry.plugins(HomeServerTarget.self).filter { $0.isReady && added.contains($0.id) }
    }

    /// The ready servers that get each new audiobook (their switch is on).
    package static var serversSentTo: [HomeServerTarget] { readyServers.filter { Plugins.shared.isOn($0) } }

    /// After new audiobooks went to the servers: with `removing`, the books that arrived
    /// (`sent`) leave the library as Remove takes them, audiobook and all, to the Trash when
    /// the app quits (Undo brings them back until then). Returns the books still here, whose
    /// working audio is then cleared or kept as usual.
    @discardableResult
    package func removeSent(sent: Set<UUID>, of books: [UUID], removing: Bool) -> [UUID] {
        guard removing, !sent.isEmpty else { return books }
        let titles = data.books.filter { sent.contains($0.id) }.map(\.displayTitle)
        removeBooks(sent, trashingAudiobooks: true)
        if !titles.isEmpty {
            status = StatusNote(text: "\(titles.count == 1 ? "“\(titles[0])” was" : "\(titles.count) books were") sent and removed; the files go to the Trash when you quit")
        }
        return books.filter { !sent.contains($0) }
    }

    /// What Settings → General says under the choice for sent books.
    package nonisolated static func sentNote(_ choice: AfterSending) -> String {
        switch choice {
        case .keep: return "A book that was sent stays in the library, with its audiobook on this Mac."
        case .remove: return "Once a new audiobook has reached every server it is sent to, the book leaves the library, and its audiobook and working audio go to the Trash when SonusLibri quits. Undo brings it back until then. A book that didn't arrive stays."
        }
    }

    /// What sending says it does: the server, and how many audiobooks when there are several.
    package nonisolated static func sendTitle(server: String, made: Int) -> String {
        made > 1 ? "Send \(made) Audiobooks to \(server)" : "Send to \(server)"
    }

    /// The toolbar's Send button, in words: what goes where, or why nothing can. `made` of
    /// the `selected` books have an audiobook to send.
    package nonisolated static func sendHelp(servers: [String], made: Int, selected: Int, busy: Bool) -> String {
        let place = servers.count == 1 ? servers[0] : "a server"
        if selected == 0 { return "Select a book to send its audiobook to \(place)" }
        if made == 0 {
            return selected == 1 ? "This book has no audiobook yet: create it, then send it to \(place)"
                                 : "These books have no audiobook yet: create them, then send them to \(place)"
        }
        if busy { return "Sending waits until the work under way is done" }
        if made < selected {
            return "Send \(made) of the \(selected) selected books to \(place): "
                + (selected - made == 1 ? "the other has no audiobook yet" : "the others have no audiobook yet")
        }
        return made == 1 ? "Send the selected audiobook to \(place)" : "Send the \(made) selected audiobooks to \(place)"
    }

    /// The books the toolbar's Send button is about: the open book, or the selected ones.
    package var booksSelectedToSend: Set<UUID> { showsQueue ? [] : openBookID.map { [$0] } ?? selectedBooks }

    /// The books among these whose audiobook files are all still where they were made.
    package func booksWithAudiobookFiles(_ ids: Set<UUID>) -> [UUID] {
        data.books.filter { ids.contains($0.id) && createdFilesInPlace($0) != nil }.map(\.id)
    }

    /// Sends the books' audiobook files, one book after another.
    package func send(books ids: [UUID], to target: HomeServerTarget) {
        let items: [ServerItem] = ids.compactMap { id in
            guard let book = data.books.first(where: { $0.id == id }), let files = createdFilesInPlace(book) else { return nil }
            return ServerItem(title: book.displayTitle, files: files, metadata: book.metadata,
                              cover: AudiobookCreator.coverJPEG(doc: self, name: book.coverArtName))
        }
        send(items, to: target)
    }

    /// Sends audiobook files, their details and cover read from their tags.
    /// Files with the same title and author (the parts of one book) go together.
    package func sendFiles(_ urls: [URL], to target: HomeServerTarget) {
        guard !urls.isEmpty else { return }
        status = StatusNote(text: "Reading the details of \(Format.counted(urls.count, "file"))…")
        Task {
            var items: [ServerItem] = []
            for url in urls.sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }) {
                let probed = try? await AudioProbe.probe(url)
                var metadata = Metadata()
                if let tags = probed?.tags { metadata.fillEmpty(from: tags) }
                if metadata.title.trimmingCharacters(in: .whitespaces).isEmpty {
                    metadata.title = probed?.title ?? url.deletingPathExtension().lastPathComponent
                }
                if let i = items.firstIndex(where: { $0.metadata.title == metadata.title && $0.metadata.author == metadata.author }) {
                    items[i].files.append(url)
                } else {
                    let title = metadata.title.trimmingCharacters(in: .whitespaces)
                    items.append(ServerItem(title: title, files: [url], metadata: metadata, cover: probed?.artwork))
                }
            }
            send(items, to: target)
        }
    }

    /// The question before audiobooks the server has already are replaced there, and its answers.
    package nonisolated static func replaceWords(_ titles: [String], on server: String) -> (title: String, message: String, replace: String, skip: String) {
        let lost = "Replacing writes over the files of the same name there, also the cover and details. It can't be undone."
        guard titles.count > 1 else {
            return ("“\(titles.first ?? "")” is already on \(server). Replace it?", lost, "Replace", "Don't Send")
        }
        let named = titles.prefix(5).map { "“\($0)”" }.joined(separator: ", ") + (titles.count > 5 ? " and \(titles.count - 5) more" : "")
        return ("\(titles.count) audiobooks are already on \(server). Replace them?", "\(named). \(lost)", "Replace All", "Skip Them")
    }

    /// Which of the books (by their place in the list) the server has already. The rest are
    /// sent, and so are all when the server can't be asked: sending then says why.
    private func alreadyThere(_ items: [ServerItem], on target: HomeServerTarget, _ activity: Activity) async -> Set<Int> {
        var there: Set<Int> = []
        for (i, item) in items.enumerated() where !activity.canceled {
            guard let place = try? await target.place(of: item.metadata) else { break }
            if place == .taken { there.insert(i) }
        }
        return there
    }

    /// Sends each audiobook in turn, with its own bar, and says how it went. What the server
    /// has already is asked about first, while the person is still there.
    package func send(_ items: [ServerItem], to target: HomeServerTarget) {
        guard !items.isEmpty else { return }
        guard !busy else {
            status = StatusNote(text: "Sending to \(target.name) waits until the work under way is done: try again then")
            return
        }
        let first = "Sending “\(items[0].title)” to \(target.name)"
        let activity = Activity(.sending, title: items.count == 1 ? first : "Sending \(items.count) audiobooks to \(target.name)")
        self.activity = activity
        Task {
            var sent = 0
            var failures: [String] = []
            let there = await alreadyThere(items, on: target, activity)
            var replacing = false
            if !there.isEmpty, !activity.canceled {
                activity.step = "Waiting for your answer"
                replacing = await front.askToReplace(there.sorted().map { items[$0].title }, on: target.name)
                activity.step = ""
            }
            let skipped = replacing ? 0 : there.count
            for (i, item) in items.enumerated() where !activity.canceled && (replacing || !there.contains(i)) {
                if items.count > 1 {
                    activity.begin("Sending “\(item.title)” to \(target.name)")
                    activity.step = "Book \(i + 1) of \(items.count)"
                }
                let replaces = there.contains(i)
                let job = Task.detached {
                    try await target.send(item.files, book: item.metadata, cover: item.cover, replacing: replaces) { fraction in
                        Task { @MainActor in activity.fraction = fraction }
                    }
                }
                let watcher = Task {
                    while !Task.isCancelled {
                        if activity.canceled { job.cancel() }
                        try? await Task.sleep(nanoseconds: 200_000_000)
                    }
                }
                do {
                    try await job.value
                    sent += 1
                } catch {
                    if !activity.canceled { failures.append("“\(item.title)”: \(error.localizedDescription)") }
                }
                watcher.cancel()
            }
            self.activity = nil
            let what = items.count == 1 ? "“\(items[0].title)”" : "\(sent) of \(items.count) audiobooks"
            if activity.canceled {
                status = StatusNote(text: "Sending to \(target.name) was stopped" + (sent > 0 ? ": \(Format.counted(sent, "audiobook")) sent" : ""))
            } else if failures.isEmpty, skipped > 0 {
                let left = items.count == 1 ? "\(what) wasn't sent: it's already on \(target.name)"
                                            : "\(Format.counted(skipped, "audiobook")) already there \(skipped == 1 ? "was" : "were") left as \(skipped == 1 ? "it is" : "they are")"
                status = StatusNote(text: items.count == 1 ? left : "Sent \(what) to \(target.name); \(left)")
            } else if failures.isEmpty {
                status = StatusNote(text: "Sent \(items.count == 1 ? what : Format.counted(sent, "audiobook")) to \(target.name)")
                if !front.isInFront, AppSettings.shared.notifySent {
                    front.notify(title: "Sent to \(target.name)", body: items.count == 1 ? "\(what) is on \(target.name)." : "\(Format.counted(sent, "audiobook")) are on \(target.name).")
                }
            } else {
                status = StatusNote(text: items.count == 1 ? "\(what) wasn't sent to \(target.name)" : "Sent \(what) to \(target.name)")
                let title = failures.count == 1 ? "\(target.name) didn't get an audiobook" : "\(target.name) didn't get \(failures.count) audiobooks"
                alert = WindowAlert(title: title, message: failures.joined(separator: "\n\n"))
                if !front.isInFront, AppSettings.shared.notifySent {
                    front.notify(title: title, body: "Open SonusLibri to see why.")
                }
            }
            startQueuedAudiobooks()
        }
    }
}
