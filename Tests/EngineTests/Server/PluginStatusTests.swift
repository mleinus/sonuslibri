#if canImport(SonusLibriServer)
import Foundation
import Testing
import HummingbirdTesting
import AudiobookCore
import AudiobookEngine
import SonusLibriServer

/// A book tool that says how it is doing, and goes on until it is let go or stopped.
private struct TalkativeTool: BookTool {
    let id = "test.talkative", name = "Book Club Upload", summary = "Says how it is doing.", version = "1.0.0", author = "Tests"
    let section = SettingsSection.general
    let menuTitle = "Send to the Book Club"
    /// What it says, in order.
    var says: [(String, Double?)] = [("Sending part 3 of 8", 0.371)]
    let go = CancelFlag()

    func apply(to book: Book) async throws -> Book {
        for (text, fraction) in says { showStatus(text, fraction: fraction) }
        while !go.isSet { try await Task.sleep(for: .milliseconds(10)) }
        var book = book
        book.metadata.author = "Book Club"
        showStatus("Done")
        return book
    }
}

/// What a plugin shows in the status display while it works.
@MainActor @Suite(.serialized) struct PluginStatus {
    private static func plugins(_ client: any TestClientProtocol) async throws -> [[String: Any]] {
        try #require(try await client.ask(.get, "/api/state").json["plugins"] as? [[String: Any]])
    }

    private static func withTool(_ tool: TalkativeTool, _ body: @MainActor @Sendable (any TestClientProtocol, LibraryEngine, UUID) async throws -> Void) async throws {
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("The Lantern Road", to: engine)
            engine.selectedBooks = [id]
            engine.apply(tool)
            try await body(client, engine, id)
            tool.go.set()
            #expect(await FakePlatform.wait { engine.pluginWork.isEmpty })
        }
    }

    @Test func aPluginsLineShowsWhileItWorks() async throws {
        let tool = TalkativeTool()
        try await Self.withTool(tool) { client, engine, id in
            #expect(try await Self.plugins(client).isEmpty || !engine.pluginWork.isEmpty)
            #expect(await FakePlatform.wait { !engine.pluginWork.isEmpty })
            let shown = try #require(try await Self.plugins(client).first)
            #expect(shown["name"] as? String == "Book Club Upload" && shown["text"] as? String == "Sending part 3 of 8")
            #expect(shown["fraction"] as? Double == 0.37, "hundredths, as other work")
            tool.go.set()
            #expect(await FakePlatform.wait { engine.pluginWork.isEmpty })
            #expect(try await Self.plugins(client).isEmpty, "gone once it is done, whatever it said last")
            #expect(engine.data.books.first { $0.id == id }?.metadata.author == "Book Club")
        }
    }

    /// The last thing said is what shows, on one line, with a fraction a bar can have.
    @Test func whatAPluginSaysIsMadeFitToShow() async throws {
        try await Self.withTool(TalkativeTool(says: [("Starting", nil), ("Two\nlines  \(String(repeating: "x", count: 500))", 7)])) { _, engine, _ in
            #expect(await FakePlatform.wait { engine.pluginWork.first?.text.hasPrefix("Two") == true })
            let line = try #require(engine.pluginWork.first)
            #expect(line.text.hasPrefix("Two lines x") && line.text.count <= 120 && line.fraction == 1)
        }
        try await Self.withTool(TalkativeTool(says: [("Odd", .nan)])) { _, engine, _ in
            #expect(await FakePlatform.wait { !engine.pluginWork.isEmpty })
            #expect(engine.pluginWork.first?.fraction == nil)
        }
    }

    @Test func aPluginThatSaysNothingShowsNothing() async throws {
        try await Self.withTool(TalkativeTool(says: [])) { client, engine, _ in
            try await Task.sleep(for: .milliseconds(200))
            #expect(engine.pluginWork.isEmpty)
            #expect(try await Self.plugins(client).isEmpty)
        }
    }

    @Test func aPluginIsStoppedFromThePage() async throws {
        try await Self.withTool(TalkativeTool()) { client, engine, id in
            #expect(await FakePlatform.wait { !engine.pluginWork.isEmpty })
            let line = try #require(try await Self.plugins(client).first?["id"] as? String)
            let stopped = try await client.ask(.post, "/api/plugins/stop", json: ["id": line])
            #expect(stopped.status == .ok, "\(stopped.words)")
            #expect(await FakePlatform.wait { engine.pluginWork.isEmpty })
            #expect(engine.alert == nil, "stopping isn't something that went wrong")
            #expect(engine.data.books.first { $0.id == id }?.metadata.author != "Book Club")
            let gone = try await client.ask(.post, "/api/plugins/stop", json: ["id": line])
            #expect(gone.status == .notFound)
        }
    }

    /// A rip checker's words are the rip's step, for a disc in the drive and an earlier rip
    /// alike, and the step is as it was when the checker is done.
    @Test func aCheckersWordsAreTheRipsStep() async {
        let activity = Activity(.ripping, title: "Importing disc 2")
        activity.step = "Disc 2 · checking the rip"
        var during = ""
        let made = await activity.saying(TalkativeTool(), of: "Disc 2") {
            TalkativeTool().showStatus("Asking the list", fraction: 0.5)
            for _ in 0..<200 where activity.step.hasSuffix("the rip") { try? await Task.sleep(for: .milliseconds(5)) }
            during = activity.step
            return 7
        }
        #expect(made == 7)
        #expect(during == "Disc 2 · \(TalkativeTool().name): Asking the list")
        #expect(activity.step == "Disc 2 · checking the rip")
    }
}
#endif
