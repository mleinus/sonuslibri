import Foundation
import AudiobookCore
import ServerClient

/// `--try-remote-cd <address> [token]`: asks a SonusLibri server what is in its drive, as
/// Import CD does with a server's drive, and prints it. Changes nothing on the server.
@MainActor
enum TryRemoteCD {
    static func run(_ args: [String]) -> Int32 {
        guard let i = args.firstIndex(of: "--try-remote-cd"), args.count > i + 1 else {
            print("usage: --try-remote-cd <address> [token]")
            return 2
        }
        let token = args.count > i + 2 ? args[i + 2] : ""
        guard let server = RemoteServer(address: args[i + 1], token: token) else {
            print(RemoteServer.whyNot(address: args[i + 1], token: token) ?? "No address.")
            return 1
        }
        let answer: Result<RemoteState, RemoteProblem> = waitForWork {
            do {
                return .success(try await server.state())
            } catch let wrong as RemoteProblem {
                return .failure(wrong)
            } catch {
                return .failure(RemoteProblem(status: 0, words: error.localizedDescription))
            }
        }
        switch answer {
        case .failure(let wrong):
            print("\(server.base.absoluteString): \(wrong.words)")
            return 1
        case .success(let state):
            print("\(server.base.absoluteString): \(state.books.count) book(s)")
            for rip in state.rips { print("ripping: \(rip.title) · \(rip.step)") }
            if let session = state.discs.session {
                print("in the drive: \(session.disc), \(session.tracks.count) tracks · “\(session.title)” by \(session.author) · disc \(session.number) of \(session.discCount.isEmpty ? "?" : session.discCount)")
                print("can import: \(session.canImport)\(session.error.map { " · \($0)" } ?? "")")
            } else {
                print("no disc: \(state.discs.lines?.joined(separator: " · ") ?? "nothing said")")
            }
            let dots = state.discs.set.map { DiscDots.row(count: $0.count, done: $0.done, now: $0.ripping) }
                ?? state.discs.session.map { DiscDots.row(count: Int($0.discCount), done: [], now: [$0.number]) } ?? []
            if !dots.isEmpty { print("discs: " + dots.map { "\($0.number)\($0.state == .done ? "✓" : $0.state == .now ? "•" : "")" }.joined(separator: " ")) }
            return 0
        }
    }
}
