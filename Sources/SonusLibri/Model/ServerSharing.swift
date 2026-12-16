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
    /// The files being heard for the server now, the longest at it first.
    private(set) var lent: [Lent] = []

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

    /// For pictures: as if the Mac were listening for the server.
    func picture(_ lent: [Lent]) { self.lent = lent }

    /// The same id each time, so that a server tells two Macs with one token apart.
    var mac: String {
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
                _ = try await lender.hearNext(with: recogniser) { progress in
                    Task { @MainActor in job.heard(progress, in: self) }
                }
            } catch {
                // The server is gone for now: the next hello tells when it is back.
                try? await Task.sleep(for: .seconds(5))
            }
            job.end(in: self)
        }
    }

    /// A file being heard for the server.
    struct Lent: Equatable, Identifiable {
        /// The same for every stretch of the file.
        let id: String
        var name: String
        /// 0…1; nil when the file's length isn't known.
        var fraction: Double?
        /// How many of its stretches are being heard now.
        var users = 0
    }

    /// How long a file still shows once nothing of it is being heard: the next stretch of it is
    /// asked for in a moment, and the line doesn't come and go between the two.
    private static let lingering = Duration.seconds(3)

    /// One stretch of `progress.file` begins to be heard.
    func begin(_ progress: Lender.Progress) {
        if !lent.contains(where: { $0.id == progress.file }) { lent.append(Lent(id: progress.file, name: progress.name)) }
        if let i = lent.firstIndex(where: { $0.id == progress.file }) { lent[i].users += 1 }
        advance(progress)
    }

    /// Several stretches of a file are heard at once: the bar shows the furthest and never goes back.
    func advance(_ progress: Lender.Progress) {
        guard let fraction = progress.fraction, let i = lent.firstIndex(where: { $0.id == progress.file }) else { return }
        let hundredth = (fraction * 100).rounded() / 100
        if hundredth > lent[i].fraction ?? -1 { lent[i].fraction = hundredth }
    }

    func end(_ file: String, lingering: Duration = ServerSharing.lingering) {
        guard let i = lent.firstIndex(where: { $0.id == file }) else { return }
        lent[i].users -= 1
        Task {
            try? await Task.sleep(for: lingering)
            lent.removeAll { $0.id == file && $0.users <= 0 }
        }
    }

    /// One stretch being heard: shown, and the Mac kept awake for it.
    private final class Hearing {
        private var file: String?
        private var activity: (any NSObjectProtocol)?
        private var ended = false

        func heard(_ progress: Lender.Progress, in sharing: ServerSharing) {
            guard !ended else { return }
            guard file == nil else { return sharing.advance(progress) }
            file = progress.file
            sharing.begin(progress)
            activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Listening to a book for the SonusLibri server")
        }

        func end(in sharing: ServerSharing) {
            ended = true
            if let file { sharing.end(file) }
            if let activity { ProcessInfo.processInfo.endActivity(activity) }
        }
    }
}
