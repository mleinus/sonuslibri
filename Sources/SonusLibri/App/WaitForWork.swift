import Foundation

/// Runs the async work of a command-line mode (`--self-test`, `--try-…`) to its end, turning the
/// main run loop meanwhile so work that reports back on the main actor keeps going. Gives up
/// after `timeout` seconds and returns `onTimeout`.
func waitForWork<T>(timeout: TimeInterval = .infinity, onTimeout: T? = nil, _ work: @escaping @MainActor () async -> T) -> T {
    var result: T?
    Task { result = await work() }
    let deadline = Date().addingTimeInterval(timeout)
    while result == nil, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    guard let result = result ?? onTimeout else { fatalError("waitForWork: no result and nothing to return on timeout") }
    return result
}
