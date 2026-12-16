import Foundation
import Observation
import AudiobookCore
import ServerPlugins

/// Asks the services set up in Settings → Services now and then whether they are there, for
/// their icons in the toolbar.
@Observable
package final class ServiceWatch {
    /// The services that are set up, in Settings' order.
    package private(set) var statuses: [ServiceStatus] = []
    @ObservationIgnored private var checkedAt: Date?
    /// Tokens the person let the program read since it started, by service: the keychain isn't
    /// asked for them again. Never written anywhere.
    @ObservationIgnored private var tokens: [String: String] = [:]

    /// How long a service that answered is left alone, and one that didn't.
    package nonisolated static let patience: TimeInterval = 300
    package nonisolated static let patienceInTrouble: TimeInterval = 60

    /// Whether it is time to ask again.
    package var isDue: Bool {
        guard let checkedAt else { return true }
        let patience = statuses.allSatisfy { $0.standing == .up } ? Self.patience : Self.patienceInTrouble
        return Date().timeIntervalSince(checkedAt) >= patience
    }

    /// Asks every service that is set up, all at once. One no longer set up isn't shown any more.
    /// A check nobody asked for passes `asking: false`: a token the keychain wants to ask the
    /// person about is left for when they check themselves or send a book.
    package func check(asking: Bool = true) async {
        let targets = LibraryEngine.readyServers
        checkedAt = Date()
        statuses = targets.map { target in
            statuses.first { $0.id == target.id } ?? ServiceStatus(id: target.id, name: target.name)
        }
        await withTaskGroup(of: (status: ServiceStatus, token: String?).self) { group in
            for target in targets {
                let before = statuses.first { $0.id == target.id }?.lastSeen
                let known = tokens[target.id]
                group.addTask { await Self.ask(target, token: known, asking: asking, lastSeen: before) }
            }
            for await (status, token) in group {
                tokens[status.id] = status.standing == .up ? token : nil
                if let i = statuses.firstIndex(where: { $0.id == status.id }) { statuses[i] = status }
            }
        }
    }

    /// Keeps asking until its task is cancelled, while `wanted` says somebody looks.
    package func watch(while wanted: @MainActor @Sendable () -> Bool = { true }) async {
        while !Task.isCancelled {
            if wanted(), isDue { await check(asking: false) }
            try? await Task.sleep(for: .seconds(5))
        }
    }

    /// After a service's settings change: its token is read anew.
    package func forgetTokens() { tokens = [:] }

    /// Made-up services for pictures of the window.
    package func picture(_ made: [ServiceStatus]) { statuses = made }

    private nonisolated static func ask(_ target: HomeServerTarget, token known: String?, asking: Bool, lastSeen: Date?) async -> (status: ServiceStatus, token: String?) {
        var status = ServiceStatus(id: target.id, name: target.name, lastSeen: lastSeen)
        let token = target.address.isEmpty ? nil : known ?? HomeServerToken.read(target.server, asking: asking)
        if token == nil, !asking, !target.address.isEmpty, HomeServerToken.isSaved(target.server) {
            status.detail = "The keychain asks before its token is used. Click Check Now and allow it"
            return (status, nil)
        }
        do {
            let found = try await target.checkConnection(token: token)
            let connected = "Connected: "
            status.standing = found.ok ? .up : .trouble
            status.words = found.ok ? "Connected" : "Needs a look"
            status.detail = found.summary.hasPrefix(connected) ? ServiceStatus.line(String(found.summary.dropFirst(connected.count))) : found.summary
            status.lastSeen = Date()
        } catch let answered as MessageError {
            status.standing = .trouble
            status.words = ServiceStatus.line(answered.message)
        } catch {
            status.standing = .trouble
            status.words = "Not answering"
            status.answering = false
            status.detail = ServiceStatus.line(Web.why(error))
        }
        return (status, token)
    }
}
