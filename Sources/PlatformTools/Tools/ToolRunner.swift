import Foundation
import Synchronization
import AudiobookCore

/// What a program left behind when it ended.
package struct ToolResult: Sendable {
    package var status: Int32
    /// Everything it wrote to its output (empty when the output was streamed).
    package var output: Data
    /// The last lines it wrote to its error output: where a tool says what went wrong.
    package var errorTail: String
}

package enum ToolFailure: LocalizedError {
    /// The program isn't installed, or isn't where Settings says.
    case missing(String)
    case failed(tool: String, status: Int32, message: String)

    package var errorDescription: String? {
        switch self {
        case .missing(let tool):
            let package = ["ffprobe": "ffmpeg", "whisper-cli": "whisper.cpp"][tool] ?? tool
            return "\(tool) wasn't found. Install it (on Debian or Ubuntu: apt install \(package)), or say where it is in Settings."
        case .failed(let tool, let status, let message):
            return message.isEmpty ? "\(tool) stopped with an error (\(status))." : "\(tool): \(message)"
        }
    }
}

/// Runs other programs (FFmpeg, whisper.cpp) and reads what they write. A program is always a
/// separate process: one that crashes or hangs can be stopped and can't take this one with it.
package enum ToolRunner {
    /// A pipe for talking to a program started here.
    package static func pipe() -> Pipe {
        Pipe()
    }

    /// How many lines of a program's error output are kept.
    static let tailLines = 20

    /// Runs the program to its end and returns all it wrote. Throws `WriterError.canceled` when
    /// `cancel` is set or the task is cancelled (the program is ended at once), and
    /// `ToolFailure.missing` when it can't be started. A program ending with an error status
    /// is not thrown: the caller reads `status` and `errorTail`.
    ///
    /// `source` is a file or pipe the program reads its input from (closed here once the
    /// program has it); `output` one its output goes to instead of coming back, as when one
    /// program's sound is fed straight to another.
    package static func run(_ tool: URL, _ arguments: [String], input: Data? = nil, source: FileHandle? = nil,
                            output destination: FileHandle? = nil, cancel: CancelFlag? = nil,
                            onErrorLine: (@Sendable (String) -> Void)? = nil) async throws -> ToolResult {
        var output = Data()
        var result = try await stream(tool, arguments, input: input, source: source, output: destination, cancel: cancel,
                                      onErrorLine: onErrorLine) { output.append($0) }
        result.output = output
        return result
    }

    /// Runs the program, giving what it writes to `take` piece by piece as it comes (decoded
    /// sound is far too much to hold). Whatever `take` throws ends the program and is thrown on.
    package static func stream(_ tool: URL, _ arguments: [String], input: Data? = nil, source: FileHandle? = nil,
                               output destination: FileHandle? = nil, cancel: CancelFlag? = nil,
                               onErrorLine: (@Sendable (String) -> Void)? = nil,
                               take: (Data) throws -> Void) async throws -> ToolResult {
        if cancel?.isSet == true || Task.isCancelled { try? source?.close(); throw WriterError.canceled }
        let out = pipe(), err = pipe(), into = pipe()
        let reads = source ?? (input == nil ? FileHandle.nullDevice : into.fileHandleForReading)
        let program = Spawned(tool, arguments, input: reads.fileDescriptor,
                              output: (destination ?? out.fileHandleForWriting).fileDescriptor, errors: err.fileHandleForWriting.fileDescriptor)
        // The program holds its own copies of its three ends: with these closed here, each
        // side learns at once when the other is gone.
        try? source?.close()
        try? into.fileHandleForReading.close()
        try? out.fileHandleForWriting.close()
        try? err.fileHandleForWriting.close()
        guard let program else {
            try? into.fileHandleForWriting.close()
            throw ToolFailure.missing(tool.lastPathComponent)
        }
        if input == nil { try? into.fileHandleForWriting.close() }
        // The error output is read on a thread of its own, so a program that says a lot there
        // never waits on a full pipe while its output is being read here.
        let tail = Mutex<[String]>([])
        let errorsRead = DispatchSemaphore(value: 0)
        let errorHandle = err.fileHandleForReading
        Thread.detachNewThread {
            var rest = Data()
            func keep(_ line: Data) {
                let text = String(decoding: line, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { return }
                tail.withLock { $0.append(text); if $0.count > tailLines { $0.removeFirst($0.count - tailLines) } }
                onErrorLine?(text)
            }
            while let piece = try? errorHandle.read(upToCount: 4096), !piece.isEmpty {
                rest.append(piece)
                // FFmpeg redraws its progress line with a carriage return: each is a line here.
                while let end = rest.firstIndex(where: { $0 == 0x0A || $0 == 0x0D }) {
                    keep(rest[rest.startIndex..<end])
                    rest = Data(rest[rest.index(after: end)...])
                }
            }
            keep(rest)
            errorsRead.signal()
        }
        if let input {
            let handle = into.fileHandleForWriting
            Thread.detachNewThread {
                try? handle.write(contentsOf: input)
                try? handle.close()
            }
        }
        // A stop request is looked for twenty times a second for as long as the program runs.
        let watching = Mutex(true)
        if let cancel {
            Thread.detachNewThread {
                while watching.withLock({ $0 }) {
                    if cancel.isSet { program.end(); return }
                    Thread.sleep(forTimeInterval: 0.05)
                }
            }
        }
        defer { watching.withLock { $0 = false } }
        // The output is read on a thread of its own too, never on one of Swift's shared
        // threads, which a waiting read would hold up for everything else. Each piece is handed
        // to this task and the thread waits until it is taken, so sound decoded faster than it
        // is used doesn't pile up in memory.
        let (pieces, feed) = AsyncStream<Data>.makeStream()
        let taken = DispatchSemaphore(value: 0)
        let abandoned = Mutex(false)
        let finished = Latch()
        let status = Mutex<Int32>(-1)
        let handle = out.fileHandleForReading
        Thread.detachNewThread {
            while let piece = try? handle.read(upToCount: 65_536), !piece.isEmpty {
                if abandoned.withLock({ $0 }) { continue }
                feed.yield(piece)
                taken.wait()
            }
            feed.finish()
            status.withLock { $0 = program.wait() }
            errorsRead.wait()
            finished.open()
        }
        var thrown: (any Error)?
        await withTaskCancellationHandler {
            do {
                for await piece in pieces {
                    try take(piece)
                    taken.signal()
                }
            } catch {
                thrown = error
            }
            // Stopped early (an error from `take`, or the task cancelled): the program is
            // ended and what it still writes is thrown away.
            if thrown != nil || Task.isCancelled {
                abandoned.withLock { $0 = true }
                program.end()
                taken.signal()
            }
            await finished.wait()
        } onCancel: {
            program.end()
        }
        if let thrown { throw thrown }
        if cancel?.isSet == true || Task.isCancelled { throw WriterError.canceled }
        return ToolResult(status: status.withLock { $0 }, output: Data(), errorTail: tail.withLock { $0.joined(separator: "\n") })
    }

    /// Something a thread opens once and a task can wait for, in either order.
    private final class Latch: Sendable {
        private let state = Mutex<(open: Bool, waiting: CheckedContinuation<Void, Never>?)>((false, nil))

        func open() {
            let waiting = state.withLock { state -> CheckedContinuation<Void, Never>? in
                state.open = true
                defer { state.waiting = nil }
                return state.waiting
            }
            waiting?.resume()
        }

        func wait() async {
            await withCheckedContinuation { continuation in
                let already = state.withLock { state -> Bool in
                    if state.open { return true }
                    state.waiting = continuation
                    return false
                }
                if already { continuation.resume() }
            }
        }
    }

    /// Runs a short job to its end without async (pictures are asked for from plain code):
    /// `input` goes to the program, all it writes comes back. Nil when it can't be started.
    package static func runBlocking(_ tool: URL, _ arguments: [String], input: Data? = nil) -> ToolResult? {
        let out = pipe(), err = pipe(), into = pipe()
        let program = Spawned(tool, arguments, input: (input == nil ? FileHandle.nullDevice : into.fileHandleForReading).fileDescriptor,
                              output: out.fileHandleForWriting.fileDescriptor, errors: err.fileHandleForWriting.fileDescriptor)
        try? into.fileHandleForReading.close()
        try? out.fileHandleForWriting.close()
        try? err.fileHandleForWriting.close()
        guard let program else { return nil }
        if input == nil { try? into.fileHandleForWriting.close() }
        let errors = Mutex(Data())
        let errorsRead = DispatchSemaphore(value: 0)
        let errorHandle = err.fileHandleForReading
        Thread.detachNewThread {
            let all = (try? errorHandle.readToEnd()) ?? nil
            errors.withLock { $0 = all ?? Data() }
            errorsRead.signal()
        }
        if let input {
            let handle = into.fileHandleForWriting
            Thread.detachNewThread {
                try? handle.write(contentsOf: input)
                try? handle.close()
            }
        }
        let output = ((try? out.fileHandleForReading.readToEnd()) ?? nil) ?? Data()
        let status = program.wait()
        errorsRead.wait()
        let lines = String(decoding: errors.withLock { $0 }, as: UTF8.self).split(whereSeparator: \.isNewline).suffix(tailLines)
        return ToolResult(status: status, output: output, errorTail: lines.joined(separator: "\n"))
    }
}
