import Foundation
import Hummingbird
import HTTPTypes
import NIOCore
import ServiceLifecycle
import UnixSignals
import AudiobookCore
import PlatformTools
import AudiobookEngine

/// How the server is started: where it listens and the folders it works in.
/// A disc drive as the system lists it.
package struct DriveState: Encodable, Sendable {
    /// "/dev/sr0".
    package var device: String
    /// Maker and model, when the drive could be asked.
    package var name: String?
    package var canOpen: Bool { why == nil }
    /// Why the program can't use the drive, with what to do about it; nil when it can.
    package var why: String?

    package init(device: String, name: String?, why: String?) {
        self.device = device
        self.name = name
        self.why = why
    }

    enum CodingKeys: String, CodingKey { case device, name, canOpen, why }

    package func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(device, forKey: .device)
        try container.encode(name, forKey: .name)
        try container.encode(canOpen, forKey: .canOpen)
        try container.encode(why, forKey: .why)
    }
}

package struct ServerOptions: Sendable {
    /// The address listened on; "127.0.0.1" is this computer only.
    package var listen = "127.0.0.1"
    package var port = 8080
    /// Settings, secrets and logs.
    package var config: URL
    package var library: URL?
    package var audiobooks: URL?
    package var music: URL?
    /// The folders audio may be added from; the folder browser shows nothing else.
    package var sources: [URL] = []
    /// Whether the disc drives are watched and discs worked out as they go in.
    package var discs = true
    /// The drives as the system lists them, each with why it can't be used when it can't. Asks
    /// the drives, so it is called off the main thread.
    package var drives: @Sendable () -> [DriveState] = { [] }
    /// The sources (by path) the program must not write to, whatever the system would allow:
    /// `--source <folder>:ro`. A folder mounted read-only needs no such word.
    package var readOnlySources: Set<String> = []
    /// Where the server's own choices are kept (how the page is protected, whether setup is done).
    package var settings: any SettingsStore = Platform.settings
    package var secrets: any SecretsStore = Platform.secrets
    /// Where the speech models are kept, and what fetches one (`SpeechModels.download`).
    package var modelsFolder: @Sendable () -> URL = { WhisperLocal().folder }
    package var fetchModel: @Sendable (SpeechModel, URL, @escaping @Sendable (Double) -> Void, CancelFlag) async throws -> URL = {
        try await SpeechModels.download($0, into: $1, progress: $2, cancel: $3)
    }
    /// What listens for chapters on this computer; nil when nothing can.
    package var listensHere: @Sendable () -> (any SpeechRecogniser)? = { nil }
    /// The largest audio file a page may send, in bytes: a long book in one lossless file fits.
    package var largestAudioUpload = 8 << 30
    /// How many rounds a new password is hashed with.
    package var passwordRounds = Password.rounds
    /// The time, for counting how long wrong passwords wait.
    package var now: @Sendable () -> Date = { Date() }
    /// The address a request is judged by, from the one its connection reports: a test, with
    /// no network under it, gives its own.
    package var peer: @Sendable (String?) -> String? = { $0 }

    package init(config: URL) { self.config = config }

    /// Only programs on this computer can reach the server.
    package var isLocalOnly: Bool { ["127.0.0.1", "localhost", "::1"].contains(listen) }
}

package enum ServerInfo {
    package static let name = "SonusLibri"
    package static var version: String { AppVersion.shown }
    package static var system: String {
        #if os(Linux)
        "Linux"
        #elseif os(Windows)
        "Windows"
        #else
        "macOS"
        #endif
    }
}

/// An answer as JSON.
func json(_ value: some Encodable, status: HTTPResponse.Status = .ok) throws -> Response {
    return Response(status: status, headers: [.contentType: "application/json; charset=utf-8", .cacheControl: "no-store"],
                    body: .init(byteBuffer: ByteBuffer(bytes: try Wire.encode(value))))
}

/// Why something wasn't done, in words a page can show.
func refusal(_ status: HTTPResponse.Status, _ words: String) -> Response {
    (try? json(["error": words], status: status)) ?? Response(status: status)
}

/// Turns whatever went wrong further in into `{"error": "words"}` with a fitting status.
struct InWords<Context: RequestContext>: RouterMiddleware {
    func handle(_ request: Request, context: Context, next: (Request, Context) async throws -> Response) async throws -> Response {
        do {
            return try await next(request, context)
        } catch let error as HTTPError {
            let words: String
            switch error.status {
            case .notFound: words = error.body ?? "There is nothing at \(request.uri.path)."
            case .methodNotAllowed: words = error.body ?? "\(request.uri.path) can't be asked this way."
            default: words = error.body ?? "The request couldn't be answered (\(error.status.code))."
            }
            return refusal(error.status, words)
        } catch {
            return refusal(.internalServerError, error.localizedDescription)
        }
    }
}

/// The engine behind HTTP: the routes, who may ask, and the live updates every open page gets.
/// The engine lives on the main actor, and so does this; every route comes here to read or act.
@MainActor
package final class EngineServer {
    package let engine: LibraryEngine
    package let options: ServerOptions
    /// What pages' searches of the catalogues found.
    let found = FoundBooks()
    let downloads = ModelDownloads()
    package let access: Access
    /// The Macs that use this server, and the listening one of them lends it.
    package let mac: BorrowedMac
    let macs = MacsShown()
    package private(set) lazy var events = EventHub(look: { [weak self] in self?.snapshot() }, state: { [weak self] in self?.stateView(revision: $0) })

    /// What the engine asks, plays and announces, handed on to the pages.
    private(set) lazy var front = WebFrontEnd(server: self)

    package init(engine: LibraryEngine, options: ServerOptions) {
        self.engine = engine
        self.options = options
        access = Access(options: options)
        mac = BorrowedMac(settings: options.settings, books: engine.library.root, now: options.now)
        engine.frontEnd = front
    }

    package func application() -> some ApplicationProtocol {
        let access = access
        let router = Router(context: ServerContext.self)
        router.add(middleware: InWords())
        router.add(middleware: Gate(access: access))

        router.get("/") { _, _ in try Page.index() }
        router.get("/assets/{name}") { _, context in try Page.asset(context.parameters.get("name") ?? "") }
        router.get("/api/about") { request, _ in
            try json(About(name: ServerInfo.name, version: ServerInfo.version, system: ServerInfo.system,
                           setupDone: access.setupDone, access: access.name,
                           signedIn: access.knows(request)))
        }
        addAccessRoutes(to: router)
        addStateRoutes(to: router)
        addLibraryRoutes(to: router)
        addCreatingRoutes(to: router)
        addSendingRoutes(to: router)
        addAddingRoutes(to: router)
        addUploadRoutes(to: router)
        addMediaRoutes(to: router)
        addDiscRoutes(to: router)
        addFindingRoutes(to: router)
        addReviewRoutes(to: router)
        addCheckupRoutes(to: router)
        addSettingsRoutes(to: router)
        addSetupRoutes(to: router)
        addSharingRoutes(to: router)

        return Application(router: router, configuration: .init(address: .hostname(options.listen, port: options.port)))
    }
}

/// The server's routes over one engine, ready to run or to be asked in a test.
@MainActor
package func makeApplication(engine: LibraryEngine, options: ServerOptions) -> some ApplicationProtocol {
    EngineServer(engine: engine, options: options).application()
}

struct About: Encodable {
    var name: String
    var version: String
    var system: String
    var setupDone: Bool
    /// "local" (this computer only), "password", "open" (on the network without one, chosen
    /// on purpose) or "undecided" (on the network, the choice not yet made).
    var access: String
    /// With a password: whether this browser has signed in.
    var signedIn: Bool
}

/// Runs the server until the program is asked to stop.
@MainActor
package func runServer(engine: LibraryEngine, options: ServerOptions) async throws {
    let server = EngineServer(engine: engine, options: options)
    let mac = server.mac
    ChapterListener.install { mac.recogniser(here: options.listensHere()) }
    let application = server.application()
    // Services are stopped last one first: the work is wound up and the pages let go before
    // the HTTP server is asked to stop, which waits for every answer still being sent.
    let group = ServiceGroup(configuration: .init(
        services: [application, WindingUp(server: server), LettingGo(engine: engine), Watching(server: server), LookingForUpdates(server: server), LookingAtMacs(server: server)],
        gracefulShutdownSignals: [.sigterm, .sigint],
        logger: application.logger))
    do {
        try await group.run()
    } catch {
        await endWork(of: engine)
        throw error
    }
    await endWork(of: engine)
}

/// A removed book's audio, and the working audio cleared from a made book, is deleted once
/// the step is too old to take back: the program runs for months, so it can't wait for its
/// own end as the Mac app does.
private struct LettingGo: Service {
    let engine: LibraryEngine
    /// How long a removal can be taken back, in seconds.
    static let patience: TimeInterval = 600

    func run() async throws {
        await cancelWhenGracefulShutdown {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                await MainActor.run { engine.settleRemovals(olderThan: Self.patience) }
            }
        }
    }
}

/// Asks the services set up in Settings now and then whether they are there, while a page is
/// open to show it.
private struct Watching: Service {
    let server: EngineServer

    func run() async throws {
        await cancelWhenGracefulShutdown {
            await server.engine.services.watch { @MainActor in server.events.pages > 0 && server.access.whyLocked == nil }
        }
    }
}

/// Asks once a day whether there is a newer version, while a page is open to show it.
private struct LookingForUpdates: Service {
    let server: EngineServer

    func run() async throws {
        await cancelWhenGracefulShutdown {
            await server.engine.updates.watch { @MainActor in server.events.pages > 0 }
        }
    }
}

/// Notices when a Mac that uses the server comes or goes.
private struct LookingAtMacs: Service {
    let server: EngineServer

    func run() async throws {
        await cancelWhenGracefulShutdown {
            while !Task.isCancelled {
                await server.lookAtMacs()
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }
}

/// Waits for the program to be asked to stop, then ends what would hold the stop up.
private struct WindingUp: Service {
    let server: EngineServer

    func run() async throws {
        try? await gracefulShutdown()
        await server.stopping()
    }
}

extension EngineServer {
    /// The program is ending: pages' updates end at once (an open page would otherwise hold
    /// the server until the container is killed) and what runs is wound up as `endWork` says.
    package func stopping(within seconds: Double = 8) async {
        events.close()
        mac.close()
        await endWork(of: engine, within: seconds)
        // Nothing can be taken back after the program ends: what was removed goes now.
        await MainActor.run { if !engine.busy { engine.settleRemovals(olderThan: 0) } }
        // A container made anew has another name: a lock left behind would keep it out of
        // its own library until the lock grew old.
        // Work that didn't wind up in time may still be writing: the library then stays
        // marked as in use, and the mark grows old by itself.
        await MainActor.run { if !engine.busy { engine.library.releaseLock() } }
    }
}

/// The program is ending (the container is stopped): what runs is stopped as quitting stops
/// it on the Mac, so a disc being ripped keeps what is done and continues when the program is
/// back and the disc is in. Waits for the work to wind up, within the ten seconds a container
/// is given to stop.
@MainActor
package func endWork(of engine: LibraryEngine, within seconds: Double = 8) async {
    engine.quitting = true
    for running in engine.running { running.canceled = true }
    let until = Date().addingTimeInterval(seconds)
    while engine.busy, Date() < until { try? await Task.sleep(for: .milliseconds(50)) }
}
