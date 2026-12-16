import Foundation
import Observation
import Synchronization
import AudiobookCore

/// A plugin at work that has said what it is doing (`showStatus`), for the status display.
@MainActor @Observable
package final class PluginWork: Identifiable {
    package nonisolated let id = UUID()
    package let name: String
    package fileprivate(set) var text = ""
    package fileprivate(set) var fraction: Double?
    /// Stop was pressed; the plugin ends when it next looks.
    package private(set) var canceled = false
    @ObservationIgnored fileprivate var stopping: () -> Void = {}

    /// For pictures and tests, with what it says already said.
    package init(name: String, text: String = "", fraction: Double? = nil) {
        self.name = name
        self.text = text
        self.fraction = fraction
    }

    package func stop() {
        canceled = true
        stopping()
    }
}

/// The newest thing a plugin said, until it is shown or the plugin is done.
private nonisolated final class LastWord: Sendable {
    private let state = Mutex((word: (text: String, fraction: Double?)?.none, closed: false))

    func put(_ text: String, _ fraction: Double?) { state.withLock { if !$0.closed { $0.word = (text, fraction) } } }

    func take() -> (text: String, fraction: Double?)? {
        state.withLock { state in
            defer { state.word = nil }
            return state.word
        }
    }

    func close() { state.withLock { $0 = (nil, true) } }
}

/// Does a plugin's work, giving what the plugin says of it (`showStatus`) to `show`; nothing
/// comes once the work is done. The newest word is taken when the main thread gets to it, so
/// that two said at once can't end up the wrong way round.
@MainActor
func hearing<Made>(_ show: @escaping @MainActor (String, Double?) -> Void, during work: @MainActor () async throws -> Made) async rethrows -> Made {
    let said = LastWord()
    defer { said.close() }
    return try await PluginLine.$show.withValue({ text, fraction in
        said.put(text, fraction)
        Task { @MainActor in if let word = said.take() { show(word.text, word.fraction) } }
    }, operation: { try await work() })
}

extension Activity {
    /// Does a plugin's part of this activity; what the plugin says of it is the step meanwhile.
    package func saying<Made>(_ plugin: any AudiobookPlugin, of label: String, _ work: @MainActor () async -> Made) async -> Made {
        let before = step
        defer { step = before }
        return await hearing({ text, _ in self.step = "\(label) · \(plugin.name): \(text)" }, during: work)
    }
}

extension LibraryEngine {
    /// Does a plugin's work, with a line in the status display from when the plugin first says
    /// something until it is done. Throws `CancellationError` when the person stopped it.
    func atWork<Made: Sendable>(_ plugin: any AudiobookPlugin, _ work: @escaping @Sendable () async throws -> Made) async throws -> Made {
        let line = PluginWork(name: plugin.name)
        let task = Task {
            try await hearing({ text, fraction in
                (line.text, line.fraction) = (text, fraction)
                if !self.pluginWork.contains(where: { $0 === line }) { self.pluginWork.append(line) }
            }, during: work)
        }
        line.stopping = { task.cancel() }
        defer { pluginWork.removeAll { $0 === line } }
        do {
            return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
        } catch where line.canceled {
            throw CancellationError()
        }
    }
}
