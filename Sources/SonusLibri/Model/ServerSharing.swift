import Foundation
import Observation
import AudiobookCore
import AudiobookEngine
import ServerClient

/// What this Mac and the SonusLibri server it uses lend each other. Each side decides for what
/// is its own: here, whether the server may have things heard by this Mac's speech recognition.
/// The Mac says hello every so often, learns what the server shares, and hears what it is asked to.
@MainActor @Observable
final class ServerSharing {
    static let shared = ServerSharing()

    private static let listeningKey = "sharing.listening"
    private static let macKey = "sharing.mac"

    /// Whether the server may listen to its books on this Mac. Off until it is ticked.
    var sharesListening: Bool { didSet { Platform.settings.set(sharesListening, forKey: Self.listeningKey) } }
    /// What the server said it shares; nil until it has (a server before 1.8 doesn't say).
    private(set) var welcome: Sharing.Welcome?
    /// The names of the files being heard for the server now.
    private(set) var hearing: [String] = []

    private init() {
        sharesListening = Platform.settings.bool(forKey: Self.listeningKey)
        if DocumentRegistry.isForPictures { welcome = Sharing.Welcome(drive: true, driveInUse: false, wantsListening: true) }
    }

    /// What the sharing depends on: when it changes, it starts anew.
    struct Terms: Equatable {
        var server: RemoteServer?
        var listening: Bool
    }
    var terms: Terms { Terms(server: RemoteCD.shared.server, listening: sharesListening) }

    /// The same id each time, so that a server tells two Macs with one token apart.
    private var mac: String {
        if let kept = Platform.settings.string(forKey: Self.macKey) { return kept }
        let new = UUID().uuidString
        Platform.settings.set(new, forKey: Self.macKey)
        return new
    }

    /// Keeps the server told, and hears what it asks for, until its task is cancelled.
    func run() async {
        welcome = nil
        guard let server = RemoteCD.shared.server else { return }
        Lender.clearLeftovers()
        let lender = Lender(server: server, mac: mac, name: Host.current().localizedName ?? "Mac")
        let listeners = sharesListening ? min(max(ChapterListener.recogniser?.listeners ?? 0, 0), 8) : 0
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.keepSayingHello(lender) }
            for _ in 0..<listeners { group.addTask { await self.keepHearing(lender) } }
        }
        await lender.close()
    }

    private func keepSayingHello(_ lender: Lender) async {
        while !Task.isCancelled {
            let said = try? await lender.hello(lending: sharesListening ? ChapterListener.recogniser : nil)
            guard !Task.isCancelled else { return }
            if welcome != said { welcome = said }
            try? await Task.sleep(for: .seconds(15))
        }
    }

    private func keepHearing(_ lender: Lender) async {
        while !Task.isCancelled {
            guard welcome?.wantsListening == true, let recogniser = ChapterListener.recogniser else {
                try? await Task.sleep(for: .seconds(1))
                continue
            }
            let job = Hearing()
            do {
                _ = try await lender.hearNext(with: recogniser) { name in
                    Task { @MainActor in job.begin(name, in: self) }
                }
            } catch {
                // The server is gone for now: the next hello tells when it is back.
                try? await Task.sleep(for: .seconds(5))
            }
            job.end(in: self)
        }
    }

    /// One file being heard: shown, and the Mac kept awake for it.
    private final class Hearing {
        private var name: String?
        private var activity: (any NSObjectProtocol)?
        private var ended = false

        func begin(_ name: String, in sharing: ServerSharing) {
            guard !ended else { return }
            self.name = name
            sharing.hearing.append(name)
            activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Listening to a book for the SonusLibri server")
        }

        func end(in sharing: ServerSharing) {
            ended = true
            if let name, let i = sharing.hearing.firstIndex(of: name) { sharing.hearing.remove(at: i) }
            if let activity { ProcessInfo.processInfo.endActivity(activity) }
        }
    }
}
