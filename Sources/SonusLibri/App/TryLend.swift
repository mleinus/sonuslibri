import Foundation
import AudiobookEngine
import ServerClient

/// `--try-lend <address> <jobs>`, with the server's token in SONUSLIBRI_TOKEN: lends this Mac's
/// listening to a server until it has heard that many files, saying what happens. The person's
/// own settings for a server are neither read nor changed.
enum TryLend {
    static func run(_ args: [String]) -> Int32 {
        guard let i = args.firstIndex(of: "--try-lend"), i + 2 < args.count, let jobs = Int(args[i + 2]),
              let server = RemoteServer(address: args[i + 1], token: ProcessInfo.processInfo.environment["SONUSLIBRI_TOKEN"] ?? "") else {
            print("Usage: --try-lend <address> <jobs>, with the token in SONUSLIBRI_TOKEN")
            return 2
        }
        return waitForWork { await lend(to: server, jobs: jobs) }
    }

    private static func lend(to server: RemoteServer, jobs: Int) async -> Int32 {
        guard let recogniser = ChapterListener.recogniser else {
            print("Nothing on this Mac can listen.")
            return 1
        }
        let lender = Lender(server: server, mac: "try-lend", name: "Trial Mac")
        var heard = 0
        do {
            while heard < jobs {
                let welcome = try await lender.hello(lending: recogniser)
                print("The server \(welcome.wantsListening ? "wants" : "doesn't want") this Mac's listening; its drive is \(welcome.drive ? "shared" : "not shared").")
                guard welcome.wantsListening else { break }
                if try await lender.hearNext(with: recogniser, told: { print("Hearing \($0.name)\($0.fraction.map { " · \(Int($0 * 100))%" } ?? "")") }) {
                    heard += 1
                    print("Heard \(heard) of \(jobs)")
                }
            }
        } catch {
            print(error.localizedDescription)
        }
        await lender.close()
        return heard == jobs ? 0 : 1
    }
}
