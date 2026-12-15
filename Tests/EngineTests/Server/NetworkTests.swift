#if canImport(SonusLibriServer)
import Foundation
import Testing
import HTTPTypes
import HummingbirdTesting
import AudiobookCore
@testable import SonusLibriServer

/// Who reaches the server at all: the home network, and the networks approved in Settings.
@MainActor @Suite struct Reaching {
    @Test func homeAddressesAreKnownByTheirRanges() {
        for home in ["192.168.1.20", "10.0.0.5", "172.16.0.1", "172.31.255.254", "127.0.0.1", "169.254.10.2",
                     "::1", "fd12:3456::1", "FE80::1%en0", "::ffff:192.168.1.7"] {
            #expect(Networks.isHome(home), "\(home)")
        }
        for away in ["172.32.0.1", "100.101.4.7", "8.8.8.8", "2001:db8::1", "::ffff:8.8.8.8", "", "nonsense", "192.168.1", "192.168.1.300"] {
            #expect(!Networks.isHome(away), "\(away)")
        }
    }

    @Test func aNetworkIsAnAddressOrARange() throws {
        let vpn = try #require(NetworkRange("100.64.0.0/10"))
        #expect(vpn.contains("100.101.4.7") && vpn.contains("100.127.255.255") && !vpn.contains("100.128.0.1"))
        #expect(vpn.contains("::ffff:100.101.4.7"), "an IPv4 address written the IPv6 way")
        let one = try #require(NetworkRange(" 100.101.4.7 "))
        #expect(one.contains("100.101.4.7") && !one.contains("100.101.4.8") && one.written == "100.101.4.7")
        let six = try #require(NetworkRange("2001:DB8::/32"))
        #expect(six.contains("2001:db8:1::5") && !six.contains("2001:db9::1") && six.written == "2001:db8::/32")
        #expect(NetworkRange("0.0.0.0/0")?.contains("8.8.8.8") == true, "every address, if someone means it")
        for wrong in ["", "100.64.0.0/33", "100.64.0.0/", "1.2.3", "1.2.3.4/x", "1.2.3.4/+8", "abc", "2001:db8::/129", "300.1.1.1", "1:2:3", "1::2::3"] {
            #expect(NetworkRange(wrong) == nil, "\(wrong)")
        }
    }

    /// Without a password anyone at home can open the page, so which other networks get in
    /// isn't theirs to change. The names the page answers to are: they count only without a
    /// password, and let in nobody from outside.
    @Test func withoutAPasswordNoOtherNetworkIsLetIn() async throws {
        try await TestServer.withServer(listen: "0.0.0.0", access: "open") { client, _ in
            let pass = try await client.pass()
            let networks = try await client.ask(.put, "/api/settings/access.networks", cookie: pass, json: ["value": ["0.0.0.0/0"]])
            #expect(networks.status == .forbidden && networks.words.contains("password"), "\(networks.status) \(networks.words)")
            let names = try await client.ask(.put, "/api/settings/access.hostNames", cookie: pass, json: ["value": ["books.example.org"]])
            #expect(names.status == .ok, "\(names.words)")
            let listed = try await client.ask(.get, "/api/settings", cookie: pass)
            let access = (listed.json["sections"] as? [[String: Any]])?.first { $0["id"] as? String == "access" }
            let settings = (access?["groups"] as? [[String: Any]])?.flatMap { $0["settings"] as? [[String: Any]] ?? [] } ?? []
            let shown = try #require(settings.first { $0["key"] as? String == "access.networks" })
            #expect(shown["locked"] as? Bool == true && (shown["value"] as? [String])?.isEmpty == true, "\(shown)")
        }
    }

    @Test func onlyTheHomeNetworkAndApprovedOnesGetIn() async throws {
        let peer = TestPeer("100.101.4.7")
        try await TestServer.withServer(listen: "0.0.0.0", access: "password", peer: peer) { client, _ in
            let page = try await client.ask(.get, "/")
            let about = try await client.ask(.get, "/api/about")
            #expect(page.status == .forbidden && about.status == .forbidden)
            #expect(about.words.contains("Approve"), "says where it is let in: \(about.words)")

            peer.address = "192.168.1.20"
            let signedIn = try await client.ask(.post, "/api/session", json: ["password": "testien salasana"])
            let pass = try #require(signedIn.cookie)
            let seen = try await client.ask(.get, "/api/access/turned-away", cookie: pass)
            let list = try #require(seen.json["turnedAway"] as? [[String: Any]])
            #expect(list.count == 1 && list.first?["address"] as? String == "100.101.4.7", "\(list)")
            #expect(list.first?["times"] as? Int == 1, "the page and what it asks for at once are one visit")
            #expect(list.first?["last"] as? String != nil)

            let wrong = try await client.ask(.put, "/api/settings/access.networks", cookie: pass, json: ["value": ["100.64.0.0/33"]])
            #expect(wrong.status == .badRequest && wrong.words.contains("100.64.0.0/33"), "\(wrong.words)")
            let approved = try await client.ask(.put, "/api/settings/access.networks", cookie: pass, json: ["value": ["100.101.4.7"]])
            #expect(approved.status == .ok, "\(approved.words)")
            let listed = try await client.ask(.get, "/api/settings", cookie: pass)
            let access = (listed.json["sections"] as? [[String: Any]])?.first { $0["id"] as? String == "access" }
            let settings = (access?["groups"] as? [[String: Any]])?.flatMap { $0["settings"] as? [[String: Any]] ?? [] } ?? []
            #expect(settings.first { $0["key"] as? String == "access.networks" }?["value"] as? [String] == ["100.101.4.7"])
            let after = try await client.ask(.get, "/api/access/turned-away", cookie: pass)
            #expect((after.json["turnedAway"] as? [[String: Any]])?.isEmpty == true, "an approved one isn't listed")

            peer.address = "100.101.4.7"
            let now = try await client.ask(.get, "/api/about")
            #expect(now.status == .ok)
            peer.address = "100.101.4.8"
            let next = try await client.ask(.get, "/api/about")
            #expect(next.status == .forbidden, "only the address approved")
        }
        // The network comes before the password.
        let stranger = TestPeer("8.8.8.8")
        try await TestServer.withServer(listen: "0.0.0.0", access: "password", peer: stranger) { client, _ in
            let signIn = try await client.ask(.post, "/api/session", json: ["password": "testien salasana"])
            #expect(signIn.status == .forbidden && signIn.cookie == nil)
        }
    }

    /// The server keeps only the last few it turned away, the newest first.
    @Test func theTurnedAwayAreFewAndNewestFirst() {
        let away = TurnedAway(), start = Date(timeIntervalSince1970: 1_800_000_000)
        for index in 0..<30 { away.note("100.101.4.\(index)", at: start.addingTimeInterval(Double(index))) }
        away.note("100.101.4.25", at: start.addingTimeInterval(100))
        away.note("::ffff:100.101.4.25", at: start.addingTimeInterval(101))
        away.note(nil, at: start.addingTimeInterval(102))
        away.note("unknown", at: start.addingTimeInterval(103))
        let listed = away.listed { $0 == "100.101.4.29" }
        #expect(listed.count == TurnedAway.kept - 1, "\(listed.map(\.address))")
        #expect(listed.first?.address == "100.101.4.25" && listed.first?.times == 2, "a returning one comes first again, a visit once")
        #expect(!listed.contains { ["100.101.4.29", "100.101.4.0", "unknown"].contains($0.address) }, "the oldest made room")
    }

    /// A server only this computer reaches judges no network: nothing else can ask it.
    @Test func aServerOnThisComputerOnlyJudgesNoNetwork() async throws {
        try await TestServer.withServer(peer: TestPeer("100.101.4.7")) { client, _ in
            let state = try await client.ask(.get, "/api/state")
            #expect(state.status == .ok)
        }
    }
}
#endif
