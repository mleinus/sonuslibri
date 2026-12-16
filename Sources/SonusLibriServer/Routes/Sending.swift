import Foundation
import Hummingbird
import AudiobookCore
import AudiobookEngine
import PlatformTools
import ServerPlugins

extension EngineServer {
    struct SendTargets: Encodable {
        struct Target: Encodable {
            var id: String
            var name: String
        }
        var servers: [Target]
    }

    /// What an audiobook can be made with: the quality choices with their numbers, and the
    /// ways of splitting it into files. The page writes a choice's numbers back as they are.
    struct AudiobookChoices: Encodable {
        struct Numbers: Encodable {
            var encoder: AudioEncoder
            var dataRate: Int
            var channels: Int
            var sampleRate: Double
        }
        struct Preset: Encodable {
            var id: String
            var title: String
            var audio: Numbers?
        }
        struct Style: Encodable {
            var id: String
            var title: String
            var help: String
            /// Whether the number of parts is chosen with it.
            var counted: Bool
        }
        var presets: [Preset]
        var partStyles: [Style]

        static let all = AudiobookChoices(
            presets: QualityPreset.menuOrder.map { preset in
                Preset(id: preset.rawValue, title: preset.menuTitle, audio: preset.settings.map {
                    Numbers(encoder: $0.encoder, dataRate: $0.dataRate, channels: $0.channels, sampleRate: $0.sampleRate)
                })
            },
            partStyles: [PartStyle.betweenFiles, .betweenChapters, .equalLength, .perChapter].map {
                Style(id: $0.rawValue, title: $0.title, help: $0.explanation, counted: $0.usesPartCount)
            })
    }

    /// Sending audiobooks already made to a home server (Audiobookshelf, Plex, Jellyfin).
    func addSendingRoutes(to router: Router<ServerContext>) {
        router.get("/api/audiobook-choices") { _, _ in try json(AudiobookChoices.all) }
        // The servers whose settings are filled in, switched on for new audiobooks or not.
        router.get("/api/send") { _, _ in
            let servers = await MainActor.run { LibraryEngine.readyServers.map { SendTargets.Target(id: $0.id, name: $0.name) } }
            return try json(SendTargets(servers: servers))
        }
        // Whether the services are there is looked at again: a page opened, or somebody asks.
        // They are sent the keys kept for them, so a page without its password asks nothing.
        action(router, "/api/services/check") { asked in
            if asked.server.access.whyLocked == nil { await asked.engine.services.check() }
            return [:]
        }
        action(router, "/api/send") { asked in
            let wanted = try asked.ids("books")
            guard let target = Plugins.registry.plugin(id: try asked.string("server")) as? HomeServerTarget else {
                throw Asked.missing("There is no such server.")
            }
            if let missing = target.missing { throw Asked.cannot("\(target.name) isn't set up yet: Settings still needs \(missing).") }
            let ids = asked.engine.booksWithAudiobookFiles(Set(wanted))
            guard !ids.isEmpty else {
                throw Asked.cannot(wanted.count == 1 ? "This book has no audiobook yet: create it, then send it."
                                                     : "These books have no audiobook yet: create them, then send them.")
            }
            guard !asked.engine.busy else { throw Asked.cannot("Sending waits until the work under way is done: try again then.") }
            asked.engine.send(books: ids, to: target)
            return ["books": ids.map(\.uuidString)]
        }
    }
}
