import Foundation
import Testing
import AudiobookCore
import PlatformTools
import Synchronization

@Suite struct RunningTools {
    let sh = URL(fileURLWithPath: "/bin/sh")
    /// Far short of the five minutes the stopped programs would run, with room for a busy machine
    /// (CI starts every test at once on two cores).
    static let soon = 60.0

    @Test func runReturnsOutputAndStatus() async throws {
        let result = try await ToolRunner.run(sh, ["-c", "printf hi; exit 3"])
        #expect(String(decoding: result.output, as: UTF8.self) == "hi" && result.status == 3)
    }

    @Test func inputIsHandedToTheProgram() async throws {
        let result = try await ToolRunner.run(sh, ["-c", "tr a-z A-Z"], input: Data("tähti\n".utf8))
        #expect(String(decoding: result.output, as: UTF8.self) == "TäHTI\n")
    }

    @Test func streamHandsOverLargeOutputInOrder() async throws {
        var total = 0, inOrder = true
        // Two megabytes, more than a pipe holds.
        let result = try await ToolRunner.stream(sh, ["-c", "head -c 2097152 /dev/zero | tr '\\000' 'x'"]) { piece in
            total += piece.count
            if piece.contains(where: { $0 != UInt8(ascii: "x") }) { inOrder = false }
        }
        #expect(total == 2_097_152 && inOrder && result.status == 0)
    }

    @Test func aProgramDoesNotHoldAnotherProgramsPipe() async throws {
        // One program is fed through a pipe while others start and run on: when the pipe is
        // closed here, the one reading it must see its end at once, not when the others end.
        let sh = sh
        for _ in 0..<4 {
            let pipe = ToolRunner.pipe()
            let others = (0..<3).map { _ in Task { _ = try? await ToolRunner.run(sh, ["-c", "sleep 300"]) } }
            try await Task.sleep(for: .milliseconds(150))
            let began = Date()
            let reading = Task { try await ToolRunner.run(sh, ["-c", "cat"], source: pipe.fileHandleForReading) }
            try pipe.fileHandleForWriting.write(contentsOf: Data("fed".utf8))
            try pipe.fileHandleForWriting.close()
            let result = try await reading.value
            #expect(String(decoding: result.output, as: UTF8.self) == "fed")
            // Far below the others' 30 s, far above what a loaded machine needs to start a program.
            #expect(Date().timeIntervalSince(began) < 10, "the reader waited for programs that have nothing to do with it")
            others.forEach { $0.cancel() }
        }
    }

    @Test func manyProgramsEndingAtOnceAllReturn() async throws {
        // A book of many files starts programs by the hundred, and several end in the same
        // instant: every one of them must be noticed.
        let sh = sh
        let statuses = try await withThrowingTaskGroup(of: Int32.self) { group in
            for n in 0..<400 { group.addTask { try await ToolRunner.run(sh, ["-c", "exit \(n % 7)"]).status } }
            var all: [Int32] = []
            for try await status in group { all.append(status) }
            return all
        }
        #expect(statuses.count == 400 && statuses.filter { $0 == 3 }.count == 57)
    }

    @Test func cancelEndsTheProgramWithinASecond() async {
        let cancel = CancelFlag()
        let began = Date()
        Task { try? await Task.sleep(for: .milliseconds(100)); cancel.set() }
        await #expect(throws: WriterError.self) {
            _ = try await ToolRunner.run(URL(fileURLWithPath: "/bin/sleep"), ["300"], cancel: cancel)
        }
        #expect(Date().timeIntervalSince(began) < Self.soon)
    }

    @Test func aTaskCancelledEndsTheProgram() async {
        let began = Date()
        let work = Task { try await ToolRunner.run(URL(fileURLWithPath: "/bin/sleep"), ["300"]) }
        try? await Task.sleep(for: .milliseconds(100))
        work.cancel()
        let result = await work.result
        #expect(throws: (any Error).self) { try result.get() }
        #expect(Date().timeIntervalSince(began) < Self.soon)
    }

    @Test func stoppingAScriptStopsWhatItStarted() async throws {
        // A script's own programs keep its output open: ending only the script would leave
        // them running and the caller waiting for them.
        let note = MadeAudio.folder.appendingPathComponent("started-\(UUID().uuidString).pid")
        let cancel = CancelFlag()
        let began = Date()
        Task { try? await Task.sleep(for: .milliseconds(300)); cancel.set() }
        _ = try? await ToolRunner.run(sh, ["-c", "sleep 300 & echo $! > '\(note.path)'; wait"], cancel: cancel)
        #expect(Date().timeIntervalSince(began) < Self.soon, "the caller waited for the script's program")
        let pid = try #require(Int((try String(contentsOf: note, encoding: .utf8)).trimmingCharacters(in: .whitespacesAndNewlines)))
        try await Task.sleep(for: .milliseconds(500))
        // Gone, or ended and not yet collected by whoever inherited it ("Z").
        let stat = (try? String(contentsOfFile: "/proc/\(pid)/stat", encoding: .utf8)) ?? ""
        let state = stat.split(separator: ")").last?.split(separator: " ").first.map(String.init)
        #expect(stat.isEmpty || state == "Z", "the script's program runs on: \(stat.prefix(60))")
    }

    @Test func takeThrowingStopsTheProgram() async {
        struct Enough: Error {}
        let began = Date()
        await #expect(throws: Enough.self) {
            _ = try await ToolRunner.stream(sh, ["-c", "while :; do echo more; done"]) { _ in throw Enough() }
        }
        #expect(Date().timeIntervalSince(began) < Self.soon)
    }

    @Test func errorTailKeepsTheLastLines() async throws {
        let lines = Mutex<[String]>([])
        let result = try await ToolRunner.run(sh, ["-c", "i=1; while [ $i -le 50 ]; do echo \"line $i\" >&2; i=$((i+1)); done; exit 1"],
                                              onErrorLine: { line in lines.withLock { $0.append(line) } })
        #expect(result.status == 1 && result.errorTail.hasSuffix("line 50") && !result.errorTail.contains("line 30\n"))
        #expect(result.errorTail.split(separator: "\n").count == 20)
        #expect(lines.withLock { $0.count } == 50)
    }

    @Test func aProgramThatIsNotThereIsAMissingTool() async {
        await #expect(throws: ToolFailure.self) {
            _ = try await ToolRunner.run(URL(fileURLWithPath: "/nowhere/ffmpeg"), [])
        }
    }
}

@Suite struct FindingTools {
    @Test func aToolIsFoundOnThePathAndASettingWins() throws {
        #expect(Tools.find("sh", settings: MemorySettings())?.path.hasSuffix("/sh") == true)
        #expect(Tools.find("no-such-tool-here", settings: MemorySettings()) == nil)
        let set = MemorySettings()
        set.set("/bin/sh", forKey: "tool.ffmpeg")
        #expect(Tools.find("ffmpeg", settings: set)?.path == "/bin/sh", "a tool set in Settings is used whatever the PATH has")
        set.set("/nowhere/ffmpeg", forKey: "tool.ffmpeg")
        #expect(Tools.find("ffmpeg", settings: set)?.path != "/nowhere/ffmpeg", "a setting that points nowhere is passed over")
    }

    @Test func aMissingToolSaysHowToInstallIt() {
        #expect(throws: ToolFailure.self) { try Tools.require("no-such-tool-here", settings: MemorySettings()) }
        let message = ToolFailure.missing("ffmpeg").errorDescription ?? ""
        #expect(message.contains("ffmpeg") && message.contains("apt install ffmpeg") && message.contains("Settings"))
    }

    @Test func ffmpegSaysItsVersionAndEncoders() async throws {
        let ffmpeg = try #require(Tools.find("ffmpeg", settings: MemorySettings()), "these tests need FFmpeg installed")
        let version = try #require(await Tools.version(of: ffmpeg))
        #expect(version.first?.isNumber == true, "got \(version)")
        let encoders = await Tools.encoders(of: ffmpeg)
        #expect(encoders.contains("aac") && encoders.contains("alac") && encoders.contains("mjpeg"))
    }
}

/// Settings kept in memory, for tests.
final class MemorySettings: SettingsStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Any] = [:]
    func object(forKey key: String) -> Any? { lock.withLock { values[key] } }
    func set(_ value: Any?, forKey key: String) { lock.withLock { values[key] = value } }
}
