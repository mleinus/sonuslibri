import Foundation
import Observation
import AudiobookCore

/// Asks GitHub once a day whether there is a newer version, for the notice at the foot of the
/// sidebar. Settings → General turns it off. A check that fails says nothing: nobody asked for it.
@Observable
package final class UpdateWatch {
    /// How long until the next check, after one that was answered and after one that wasn't.
    package nonisolated static let patience: TimeInterval = 24 * 3600
    package nonisolated static let patienceInTrouble: TimeInterval = 3600

    private var found: NewerVersion?
    @ObservationIgnored private var nextCheck = Date.distantPast
    private let settings: AppSettings
    @ObservationIgnored private let ask: @Sendable () async throws -> Data

    package init(settings: AppSettings = .shared,
                 ask: @escaping @Sendable () async throws -> Data = {
                     try await Web.data(from: NewerVersion.latest, service: "GitHub", accept: "application/vnd.github+json")
                 }) {
        self.settings = settings
        self.ask = ask
    }

    /// The newer version there is; nil when there is none, or when checking is turned off.
    package var newer: NewerVersion? { settings.checkForUpdates ? found : nil }

    /// Asks, when checking is on and it is time to.
    package func checkIfDue(now: Date = Date()) async {
        guard settings.checkForUpdates, now >= nextCheck else { return }
        nextCheck = now.addingTimeInterval(Self.patienceInTrouble)
        guard let answer = try? await ask() else { return }
        nextCheck = now.addingTimeInterval(Self.patience)
        found = NewerVersion(release: answer)
    }

    /// Keeps checking until its task is cancelled, while `wanted` says somebody looks.
    package func watch(while wanted: @MainActor @Sendable () -> Bool = { true }) async {
        while !Task.isCancelled {
            if wanted() { await checkIfDue() }
            try? await Task.sleep(for: .seconds(5))
        }
    }

    /// A made-up version for pictures of the window.
    package func picture(_ made: NewerVersion) { found = made }
}
