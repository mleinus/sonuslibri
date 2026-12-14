import Foundation
import Observation
import NIOCore
import AudiobookCore

/// One thing told to the pages: its kind and its JSON.
package struct ServerEvent: Sendable {
    package var name: String
    package var data: Data

    /// As it goes down the line (Server-Sent Events). One with no name is a line only the
    /// connection sees, sent now and then so that nothing between closes it for being quiet.
    var wire: ByteBuffer {
        var buffer = ByteBuffer()
        if name.isEmpty {
            buffer.writeString(": still here\n\n")
        } else {
            buffer.writeString("event: \(name)\ndata: ")
            buffer.writeBytes(data)
            buffer.writeString("\n\n")
        }
        return buffer
    }
}

/// Keeps every open page up to date. It watches what the engine shows, and shortly after
/// something changed sends each page the parts that did: `library`, `activity`, `rips`,
/// `queue`, `status`, `alert`, `undo` as `{"revision": n, "<part>": …}`, and each changed book
/// as `book` with `{"revision", "id", "book", …}`. A new page is first sent `hello` with
/// everything. The engine never waits for a page: one that doesn't take what it is sent is
/// let go once `allowance` events wait for it, and connects again when it is back.
@MainActor
package final class EventHub {
    package static let allowance = 64
    /// How long changes are gathered before they are sent: a hundred edits in a row are one event.
    static let gathering = Duration.milliseconds(100)

    /// The engine's state now, and the whole of it as a new page gets it; nil once the server is gone.
    private let look: () -> Snapshot?
    private let state: (Int) -> StateView?
    private var waiting: [UUID: AsyncStream<ServerEvent>.Continuation] = [:]
    private var last: Snapshot?
    private var scheduled = false
    private var keeping: Task<Void, Never>?
    private var closed = false
    package private(set) var revision = 0

    init(look: @escaping () -> Snapshot?, state: @escaping (Int) -> StateView?) {
        self.look = look
        self.state = state
    }

    /// How many pages are being kept up to date.
    package var pages: Int { waiting.count }

    /// A new page's events, from `hello` on. The page is forgotten when it stops listening.
    package func subscribe() -> AsyncStream<ServerEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: ServerEvent.self, bufferingPolicy: .bufferingOldest(Self.allowance))
        guard !closed else {
            continuation.finish()
            return stream
        }
        let id = UUID()
        waiting[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in self?.waiting[id] = nil }
        }
        if last == nil { last = watched() }
        if let all = state(revision), let hello = try? Wire.encode(all) { continuation.yield(ServerEvent(name: "hello", data: hello)) }
        if keeping == nil { keepConnectionsOpen() }
        return stream
    }

    /// Takes the engine's state while noting what was read, to be told when any of it changes.
    private func watched() -> Snapshot? {
        withObservationTracking { look() } onChange: { [weak self] in
            Task { @MainActor in self?.changed() }
        }
    }

    private func changed() {
        guard !scheduled else { return }
        scheduled = true
        Task {
            try? await Task.sleep(for: Self.gathering)
            scheduled = false
            sendNow()
        }
    }

    /// The program is ending: every page's updates end now, and a page that opens meanwhile
    /// gets none. An open stream would otherwise keep the server from stopping.
    package func close() {
        closed = true
        keeping?.cancel()
        keeping = nil
        waiting.values.forEach { $0.finish() }
        waiting = [:]
    }

    /// Sends what changed since the last time, without waiting for more to gather.
    package func sendNow() {
        // With no page open nothing is watched; the next page starts from `hello`.
        guard !waiting.isEmpty else {
            // Whoever asked gets a revision of their own all the same.
            last = nil
            revision += 1
            return
        }
        guard let now = watched() else {
            waiting.values.forEach { $0.finish() }
            waiting = [:]
            return
        }
        let before = last
        last = now
        var events: [(name: String, value: Data, id: UUID?)] = []
        for (name, value) in now.slices.sorted(by: { $0.key < $1.key }) where before?.slices[name] != value {
            events.append((name, value, nil))
        }
        for (id, book) in now.books where before?.books[id] != book {
            if let value = try? Wire.encode(BookView(book)) { events.append(("book", value, id)) }
        }
        guard !events.isEmpty else { return }
        revision += 1
        for event in events {
            // {"revision": n, "<part>": <its JSON>}; a book's own fields beside its id.
            var data = Data("{\"revision\":\(revision),".utf8)
            if let id = event.id {
                data.append(Data("\"id\":\"\(id.uuidString)\",".utf8))
                data.append(event.value.dropFirst())
            } else {
                data.append(Data("\"\(event.name)\":".utf8))
                data.append(event.value)
                data.append(Data("}".utf8))
            }
            send(ServerEvent(name: event.name, data: data))
        }
    }

    /// Tells every page something that isn't state: a sound to play, a notice to show.
    func tell(_ name: String, _ value: [String: String]) {
        guard let data = try? Wire.encode(value) else { return }
        send(ServerEvent(name: name, data: data))
    }

    private func send(_ event: ServerEvent) {
        for (id, page) in waiting {
            if case .dropped = page.yield(event) {
                page.finish()
                waiting[id] = nil
            }
        }
    }

    private func keepConnectionsOpen() {
        keeping = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                guard let self, !self.waiting.isEmpty else {
                    self?.keeping = nil
                    return
                }
                self.send(ServerEvent(name: "", data: Data()))
            }
        }
    }
}
