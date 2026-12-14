import Foundation

/// A program started directly with the system's `posix_spawn` and waited for by the thread
/// that asks. Foundation's `Process` is not used: on Linux it notices children ending through
/// one shared signal watcher, and when two programs were started in the same instant it was
/// seen to miss one's end and wait for ever.
final class Spawned: @unchecked Sendable {
    let pid: pid_t
    private let lock = NSLock()
    private var ended = false
    private var ending = false

    /// A write into a program that has gone must come back as an error, not end this program.
    private static let ignoringBrokenPipes: Void = { signal(SIGPIPE, SIG_IGN) }()

    /// Starts the program with these three as its input, output and error output; every other
    /// open file of this program is closed in it. Nil when it can't be started.
    init?(_ tool: URL, _ arguments: [String], input: Int32, output: Int32, errors: Int32) {
        _ = Self.ignoringBrokenPipes
        guard FileManager.default.isExecutableFile(atPath: tool.path) else { return nil }
        #if canImport(Darwin)
        var actions: posix_spawn_file_actions_t?
        var attributes: posix_spawnattr_t?
        #else
        var actions = posix_spawn_file_actions_t()
        var attributes = posix_spawnattr_t()
        #endif
        posix_spawn_file_actions_init(&actions)
        posix_spawnattr_init(&attributes)
        defer {
            posix_spawn_file_actions_destroy(&actions)
            posix_spawnattr_destroy(&attributes)
        }
        posix_spawn_file_actions_adddup2(&actions, input, 0)
        posix_spawn_file_actions_adddup2(&actions, output, 1)
        posix_spawn_file_actions_adddup2(&actions, errors, 2)
        // The program leads a group of its own, so that whatever it starts (a script's
        // programs) can be ended with it.
        posix_spawnattr_setpgroup(&attributes, 0)
        // A program that kept another's pipe open would keep its reader waiting.
        #if canImport(Darwin)
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETPGROUP))
        #else
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETPGROUP))
        posix_spawn_file_actions_addclosefrom_np(&actions, 3)
        #endif
        let argv: [UnsafeMutablePointer<CChar>?] = ([tool.path] + arguments).map { strdup($0) } + [nil]
        let envp: [UnsafeMutablePointer<CChar>?] = ProcessInfo.processInfo.environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer {
            argv.forEach { free($0) }
            envp.forEach { free($0) }
        }
        var started: pid_t = 0
        guard posix_spawn(&started, tool.path, &actions, &attributes, argv, envp) == 0 else { return nil }
        pid = started
    }

    /// Waits for the program to end and returns its exit status (the signal's number when a
    /// signal ended it). Called once, from one thread.
    func wait() -> Int32 {
        var raw: Int32 = 0
        var result: pid_t
        repeat { result = waitpid(pid, &raw, 0) } while result == -1 && errno == EINTR
        lock.withLock { ended = true }
        guard result == pid else { return -1 }
        let signal = raw & 0x7F
        return signal == 0 ? (raw >> 8) & 0xFF : signal
    }

    /// Asks the program and everything it started to stop, and a quarter of a second later
    /// makes them (a script's programs hold its output open, so whoever reads it would wait
    /// for them): a program started
    /// where the stop signal is ignored (as under some container runtimes, which children
    /// inherit) would otherwise run on to its end.
    func end() {
        let first = lock.withLock { () -> Bool in
            guard !ending, !ended else { return false }
            ending = true
            kill(-pid, SIGTERM)
            return true
        }
        guard first else { return }
        Thread.detachNewThread { [self] in
            Thread.sleep(forTimeInterval: 0.25)
            // The group is there for as long as any of it runs, the script itself or not.
            kill(-pid, SIGKILL)
        }
    }
}
