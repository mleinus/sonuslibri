#if canImport(SonusLibriServer)
import Foundation
import Testing
import HTTPTypes
import HummingbirdTesting
import AudiobookCore
import AudiobookEngine
@testable import SonusLibriServer

/// The password, signing in and out, and what a forgotten password costs.
@MainActor @Suite struct SigningIn {
    static func hex(_ bytes: [UInt8]) -> String { bytes.map { String(format: "%02x", $0) }.joined() }

    /// The session cookie an answer sets, as a browser would send it back.
    static func cookie(_ answer: TestResponse) -> String? {
        guard let set = answer.headers[.setCookie], let pair = set.split(separator: ";").first else { return nil }
        return String(pair)
    }

    @Test func sha256AndPBKDF2MatchKnownVectors() {
        #expect(Self.hex(SHA256.hash(Array("abc".utf8))) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        #expect(Self.hex(SHA256.hash([])) == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        #expect(Self.hex(SHA256.hash(Array("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".utf8)))
                == "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
        // A million "a"s crosses many blocks.
        #expect(Self.hex(SHA256.hash([UInt8](repeating: 0x61, count: 1_000_000))) == "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0")
        #expect(Self.hex(SHA256.hmac(key: Array("key".utf8), Array("The quick brown fox jumps over the lazy dog".utf8)))
                == "f7bc83f430538424b13298e6aa6fb143ef4d59a14946175997479dbc2d1a3cd8")
        let password = Array("password".utf8), salt = Array("salt".utf8)
        #expect(Self.hex(SHA256.pbkdf2(password: password, salt: salt, rounds: 1, bytes: 32)) == "120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b")
        #expect(Self.hex(SHA256.pbkdf2(password: password, salt: salt, rounds: 2, bytes: 32)) == "ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43")
        #expect(Self.hex(SHA256.pbkdf2(password: password, salt: salt, rounds: 4096, bytes: 32)) == "c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a")
        // More than one block of output, and a key longer than a block.
        #expect(Self.hex(SHA256.pbkdf2(password: Array("passwordPASSWORDpassword".utf8), salt: Array("saltSALTsaltSALTsaltSALTsaltSALTsalt".utf8), rounds: 4096, bytes: 40))
                == "348c89dbcbd32b2f32d814b8116e84cf2b17347ebc1800181c4e2a1fb8dd53e1c635518c7dac47e9")
    }

    @Test func aPasswordIsKeptHashedAndKnownAgain() async throws {
        let kept = Password.hashed("oikea hevonen akku niitti", rounds: 1000)
        #expect(kept.hasPrefix("pbkdf2-sha256$1000$") && !kept.contains("hevonen"))
        #expect(Password.matches("oikea hevonen akku niitti", kept) && !Password.matches("oikea hevonen akku niitt", kept))
        #expect(Password.hashed("oikea hevonen akku niitti", rounds: 1000) != kept, "each its own salt")
        #expect(!Password.matches("x", "") && !Password.matches("x", "pbkdf2-sha256$0$00$00") && !Password.matches("x", "pbkdf2-sha256$99999999999$00$00"))
    }

    @Test func signInThenActThenSignOut() async throws {
        try await TestServer.withServer(listen: "0.0.0.0") { client, server in
            let short = try await client.ask(.post, "/api/setup/access", json: ["choice": "password", "password": "lyhyt"])
            #expect(short.status == .badRequest && !short.words.isEmpty)
            let chosen = try await client.ask(.post, "/api/setup/access", json: ["choice": "password", "password": "hyvin pitkä salasana"])
            #expect(chosen.status == .ok, "\(chosen.words)")
            // Whoever set the password is signed in with it.
            let first = try #require(Self.cookie(chosen))
            #expect(chosen.headers[.setCookie]?.contains("HttpOnly") == true && chosen.headers[.setCookie]?.contains("SameSite=Strict") == true)
            let about = try await client.ask(.get, "/api/about")
            #expect(about.json["access"] as? String == "password" && about.json["signedIn"] as? Bool == false)
            let mine = try await client.ask(.get, "/api/about", cookie: first)
            #expect(mine.json["signedIn"] as? Bool == true)
            #expect(server.options.secrets.secret(for: Password.service)?.contains("pitkä") == false, "kept hashed")

            let stranger = try await client.ask(.get, "/api/state")
            #expect(stranger.status == .unauthorized)
            // The password can't be set anew by someone who isn't signed in.
            let again = try await client.ask(.post, "/api/setup/access", json: ["choice": "password", "password": "jonkun muun salasana"])
            let opened = try await client.ask(.post, "/api/setup/access", json: ["choice": "open"])
            #expect(again.status == .unauthorized && opened.status == .unauthorized)

            let wrong = try await client.ask(.post, "/api/session", json: ["password": "väärä salasana"])
            #expect(wrong.status == .unauthorized && wrong.headers[.setCookie] == nil && !wrong.words.isEmpty)
            let right = try await client.ask(.post, "/api/session", json: ["password": "hyvin pitkä salasana"])
            #expect(right.status == .ok, "\(right.words)")
            let cookie = try #require(Self.cookie(right))
            #expect(cookie != first, "each sign-in its own session")
            let state = try await client.ask(.get, "/api/state", cookie: cookie)
            #expect(state.status == .ok)

            // The password is changed by someone signed in; the other sessions end.
            let changed = try await client.ask(.post, "/api/setup/access", cookie: cookie, json: ["choice": "password", "password": "uusi pitkä salasana"])
            #expect(changed.status == .ok, "\(changed.words)")
            let old = try await client.ask(.get, "/api/state", cookie: first)
            let kept = try await client.ask(.get, "/api/state", cookie: cookie)
            #expect(old.status == .unauthorized && kept.status == .ok)

            let out = try await client.ask(.delete, "/api/session", cookie: cookie)
            #expect(out.status == .ok && out.headers[.setCookie]?.contains("Max-Age=0") == true)
            let after = try await client.ask(.get, "/api/state", cookie: cookie)
            #expect(after.status == .unauthorized)
            let oldPassword = try await client.ask(.post, "/api/session", json: ["password": "hyvin pitkä salasana"])
            #expect(oldPassword.status == .unauthorized)
        }
    }

    @Test func wrongPasswordsSlowDown() async throws {
        let clock = TestClock()
        try await TestServer.withServer(listen: "0.0.0.0", clock: clock) { client, server in
            let chosen = try await client.ask(.post, "/api/setup/access", json: ["choice": "password", "password": "hyvin pitkä salasana"])
            #expect(chosen.status == .ok)
            for _ in 1...5 {
                let wrong = try await client.ask(.post, "/api/session", json: ["password": "arvaus"])
                #expect(wrong.status == .unauthorized)
            }
            // Now even the right one waits.
            let held = try await client.ask(.post, "/api/session", json: ["password": "hyvin pitkä salasana"])
            #expect(held.status == .tooManyRequests && held.headers[.retryAfter] != nil && held.words.contains("minute"))
            clock.advance(by: 59)
            let still = try await client.ask(.post, "/api/session", json: ["password": "hyvin pitkä salasana"])
            #expect(still.status == .tooManyRequests)
            clock.advance(by: 2)
            let right = try await client.ask(.post, "/api/session", json: ["password": "hyvin pitkä salasana"])
            #expect(right.status == .ok, "\(right.words)")
            // A sign-in that worked forgets the wrong ones before it.
            for _ in 1...4 { _ = try await client.ask(.post, "/api/session", json: ["password": "arvaus"]) }
            let fine = try await client.ask(.post, "/api/session", json: ["password": "hyvin pitkä salasana"])
            #expect(fine.status == .ok)
        }
    }

    @Test func aTryIsCountedBeforeItIsChecked() {
        let tries = Tries(), now = Date(timeIntervalSince1970: 1_800_000_000)
        // Five at once, none answered yet: the sixth isn't let in to be checked beside them.
        for _ in 1...5 { #expect(tries.begin("192.168.1.7", now: now) == nil) }
        #expect(tries.begin("192.168.1.7", now: now) == 60)
        #expect(tries.begin("192.168.1.8", now: now) == nil, "another address is its own")
        // One of the five turning out right doesn't lift the wait the rest earned.
        tries.right("192.168.1.7")
        #expect(tries.begin("192.168.1.7", now: now.addingTimeInterval(30)) == 30)
        #expect(tries.begin("192.168.1.7", now: now.addingTimeInterval(61)) == nil)
    }

    @Test func addressesOfOneNetworkCountAsOne() {
        #expect(Tries.group("2001:db8:12:34:aaaa:bbbb:cccc:dddd") == Tries.group("2001:db8:12:34::1"))
        #expect(Tries.group("2001:db8:12:35::1") != Tries.group("2001:db8:12:34::1"))
        #expect(Tries.group("::1") == Tries.group("0:0:0:0:0:0:0:1") && Tries.group("192.168.1.7") == "192.168.1.7")
        // An IPv4 address written as an IPv6 one is that IPv4 address, and a zone is no part of an address.
        #expect(Tries.group("::ffff:192.168.1.7") == "192.168.1.7" && Tries.group("::FFFF:c0a8:107") == "192.168.1.7")
        #expect(Tries.group("::ffff:192.168.1.8") != Tries.group("::ffff:192.168.1.7"))
        #expect(Tries.group("fe80::1%eth0") == Tries.group("fe80::2%eth1") && Tries.group("192.168.1.7%eth0") == "192.168.1.7")
        #expect(Tries.group("not an address") == "not an address" && Tries.group("1:2:3") == "1:2:3")
        let tries = Tries(), now = Date(timeIntervalSince1970: 1_800_000_000)
        for last in 1...5 { #expect(tries.begin("2001:db8:12:34::\(last)", now: now) == nil) }
        #expect(tries.begin("2001:db8:12:34:ffff::9", now: now) != nil)
    }

    @Test func triesFromElsewhereLockNobodyElseOut() {
        let tries = Tries(), now = Date(timeIntervalSince1970: 1_800_000_000)
        // However many guess from other addresses, the person at their own isn't made to wait.
        for index in 0..<2_000 { _ = tries.begin("10.0.\(index / 200).\(index % 200)", now: now) }
        #expect(tries.begin("192.168.1.7", now: now) == nil)
        // Counts in use aren't thrown away to make room.
        let crowded = Tries()
        for _ in 1...4 { _ = crowded.begin("192.168.1.7", now: now) }
        for index in 0..<12_000 { _ = crowded.begin("172.16.\(index / 250).\(index % 250)", now: now.addingTimeInterval(120 + Double(index) * 0.001)) }
        #expect(crowded.begin("192.168.1.7", now: now.addingTimeInterval(140)) == nil)
        #expect(crowded.begin("192.168.1.7", now: now.addingTimeInterval(141)) != nil, "the four before are still counted")
    }

    @Test func withoutAPasswordIsChosenOnPurpose() async throws {
        try await TestServer.withServer(listen: "0.0.0.0") { client, server in
            let before = try await client.ask(.get, "/api/state")
            #expect(before.status == .forbidden, "nothing but setup until the choice is made")
            let odd = try await client.ask(.post, "/api/setup/access", json: ["choice": "whatever"])
            #expect(odd.status == .badRequest)
            let open = try await client.ask(.post, "/api/setup/access", json: ["choice": "open"])
            #expect(open.status == .ok && open.cookie != nil, "the page that chose gets in: \(open.words)")
            let after = try await client.ask(.get, "/api/state")
            let about = try await client.ask(.get, "/api/about")
            #expect(after.status == .unauthorized && about.json["access"] as? String == "open" && about.json["signedIn"] as? Bool == false)
            // The page gets in by being opened: whatever it sends, no password is asked.
            let pass = try await client.ask(.post, "/api/session", json: ["password": "mikä tahansa"])
            let cookie = try #require(pass.cookie)
            let state = try await client.ask(.get, "/api/state", cookie: cookie)
            #expect(pass.status == .ok && state.status == .ok)
        }
    }

    /// Without a password anyone on the network reaches the page, so the page can't be where a
    /// password is first set: whoever set it would be let into everything the lock keeps shut.
    @Test func aPageOpenToAllCannotBeGivenAPasswordFromThePage() async throws {
        try await TestServer.withServer(listen: "0.0.0.0") { client, server in
            _ = try await client.ask(.post, "/api/setup/access", json: ["choice": "open"])
            let pass = try await client.pass()
            let taken = try await client.ask(.post, "/api/setup/access", cookie: pass, json: ["choice": "password", "password": "vieraan salasana"])
            #expect(taken.status == .conflict && taken.headers[.setCookie] == nil, "\(taken.status)")
            #expect(taken.words.contains("reset-password"), "says how the owner sets one: \(taken.words)")
            #expect(server.access.choice == .open && server.options.secrets.secret(for: Password.service) == nil)
            #expect(server.access.whyLocked != nil, "what needs a password stays locked")
            // Choosing the same again changes nothing and is no error.
            let again = try await client.ask(.post, "/api/setup/access", cookie: pass, json: ["choice": "open"])
            #expect(again.status == .ok)
        }
        // On this computer only there is nobody else to keep out.
        try await TestServer.withServer { client, server in
            _ = try await client.ask(.post, "/api/setup/access", json: ["choice": "open"])
            let own = try await client.ask(.post, "/api/setup/access", json: ["choice": "password", "password": "oma salasana"])
            #expect(own.status == .ok, "\(own.words)")
        }
    }

    /// The program being stopped ends every page's updates at once: a page left open would
    /// otherwise hold the server until the container is killed, with the rip not wound up.
    @Test func stoppingEndsEveryPagesUpdatesAndWindsWorkUp() async throws {
        try await TestServer.withServer { _, server in
            let (one, two) = (server.events.subscribe(), server.events.subscribe())
            #expect(server.events.pages == 2)
            await server.stopping(within: 0.5)
            #expect(server.engine.quitting)
            var left = 0
            for await event in one where event.name != "hello" { left += 1 }
            for await event in two where event.name != "hello" { left += 1 }
            #expect(left == 0 && server.events.pages == 0, "both ended instead of waiting for more")
            var late = 0
            for await _ in server.events.subscribe() { late += 1 }
            #expect(late == 0, "a page opening while the program ends is told nothing and let go")
        }
    }

    /// Another program (the Mac app) uses the server with a token made in Settings.
    @Test func aTokenLetsAnotherProgramIn() async throws {
        try await TestServer.withServer(listen: "0.0.0.0") { client, server in
            let chosen = try await client.ask(.post, "/api/setup/access", json: ["choice": "password", "password": "hyvin pitkä salasana"])
            let cookie = try #require(Self.cookie(chosen))
            let none = try await client.ask(.get, "/api/access/token", cookie: cookie)
            #expect(none.status == .ok && none.json["exists"] as? Bool == false)
            let unasked = try await client.ask(.post, "/api/access/token")
            #expect(unasked.status == .unauthorized, "only someone signed in makes one")

            let made = try await client.ask(.post, "/api/access/token", cookie: cookie)
            let token = try #require(made.json["token"] as? String)
            #expect(made.status == .ok && token.count >= 40)
            #expect(server.options.secrets.secret(for: ProgramToken.service)?.contains(token) == false, "kept hashed")
            let has = try await client.ask(.get, "/api/access/token", cookie: cookie)
            #expect(has.json["exists"] as? Bool == true && has.json["token"] == nil, "shown once only")

            let state = try await client.ask(.get, "/api/state", bearer: token)
            let about = try await client.ask(.get, "/api/about", bearer: token)
            let wrong = try await client.ask(.get, "/api/state", bearer: String(token.dropLast()) + "0x")
            let empty = try await client.ask(.get, "/api/state", bearer: "")
            #expect(state.status == .ok && about.json["signedIn"] as? Bool == true)
            #expect(wrong.status == .unauthorized && empty.status == .unauthorized)
            // A token is for using the server, not for handing out more of itself.
            let more = try await client.ask(.post, "/api/access/token", bearer: token)
            let gone = try await client.ask(.delete, "/api/access/token", bearer: token)
            #expect(more.status == .forbidden && gone.status == .forbidden)

            // Nor for changing who gets in, or what the server runs and where it sends things.
            let password = try await client.ask(.post, "/api/setup/access", json: ["choice": "password", "password": "ohjelman oma salasana"], bearer: token)
            let open = try await client.ask(.post, "/api/setup/access", json: ["choice": "open"], bearer: token)
            let setting = try await client.ask(.put, "/api/settings/ejectAfterCD", json: ["value": false], bearer: token)
            let plugin = try await client.ask(.put, "/api/plugins/whatever/on", json: ["value": true], bearer: token)
            let folders = try await client.ask(.post, "/api/setup/folders", json: [:], bearer: token)
            #expect([password, open, setting, plugin, folders].allSatisfy { $0.status == .forbidden }, "\([password, open, setting, plugin, folders].map(\.status.code))")
            // However the path is written.
            for path in ["/api//setup/access", "//api/setup/access", "/api/setup//access", "/api/%73etup/access", "/API/setup/access", "/api/setup/access/"] {
                let sly = try await client.ask(.post, path, json: ["choice": "open"], bearer: token)
                #expect(sly.status == .forbidden || sly.status == .notFound, "\(path): \(sly.status.code)")
            }
            let slySetting = try await client.ask(.put, "/api//settings/ejectAfterCD", json: ["value": false], bearer: token)
            #expect(slySetting.status == .forbidden || slySetting.status == .notFound)
            let still = try await client.ask(.get, "/api/state", cookie: cookie)
            #expect(server.access.choice == .password && still.status == .ok, "the person is still in")
            let read = try await client.ask(.get, "/api/settings", bearer: token)
            #expect(read.status == .ok, "reading the settings is using the server")

            // A new one replaces the old.
            let second = try await client.ask(.post, "/api/access/token", cookie: cookie)
            let newer = try #require(second.json["token"] as? String)
            let old = try await client.ask(.get, "/api/state", bearer: token)
            let new = try await client.ask(.get, "/api/state", bearer: newer)
            #expect(newer != token && old.status == .unauthorized && new.status == .ok)

            let revoked = try await client.ask(.delete, "/api/access/token", cookie: cookie)
            let after = try await client.ask(.get, "/api/state", bearer: newer)
            #expect(revoked.status == .ok && after.status == .unauthorized)
        }
    }

    /// Whoever changes the password means to shut everyone else out, programs too.
    @Test func aNewPasswordOrNoneEndsTheToken() async throws {
        try await TestServer.withServer(listen: "0.0.0.0") { client, server in
            let chosen = try await client.ask(.post, "/api/setup/access", json: ["choice": "password", "password": "hyvin pitkä salasana"])
            let cookie = try #require(Self.cookie(chosen))
            let token = try #require(try await client.ask(.post, "/api/access/token", cookie: cookie).json["token"] as? String)
            _ = try await client.ask(.post, "/api/setup/access", cookie: cookie, json: ["choice": "password", "password": "toinen pitkä salasana"])
            let after = try await client.ask(.get, "/api/state", bearer: token)
            #expect(after.status == .unauthorized)
            let again = try #require(try await client.ask(.post, "/api/access/token", cookie: cookie).json["token"] as? String)
            #expect(Password.reset(settings: server.options.settings, secrets: server.options.secrets))
            #expect(server.options.secrets.secret(for: ProgramToken.service) == nil, "\(again.count)")
        }
        // Taking the password away ends it too: the open page creates a new one.
        try await TestServer.withServer(listen: "0.0.0.0") { client, _ in
            let chosen = try await client.ask(.post, "/api/setup/access", json: ["choice": "password", "password": "hyvin pitkä salasana"])
            let cookie = try #require(Self.cookie(chosen))
            let token = try #require(try await client.ask(.post, "/api/access/token", cookie: cookie).json["token"] as? String)
            let opened = try await client.ask(.post, "/api/setup/access", cookie: cookie, json: ["choice": "open"])
            let after = try await client.ask(.get, "/api/state", bearer: token)
            #expect(opened.status == .ok && after.status == .unauthorized, "\(opened.words)")
        }
    }

    /// Without a password the page is open to the home network, but another program still
    /// needs the token: the page gets in by being opened, a program by the token.
    @Test func withoutAPasswordProgramsStillNeedTheToken() async throws {
        try await TestServer.withServer(listen: "0.0.0.0", access: "open") { client, _ in
            let program = try await client.ask(.get, "/api/state")
            let guessed = try await client.ask(.get, "/api/state", bearer: "whatever")
            #expect(program.status == .unauthorized && program.words.contains("token"), "\(program.words)")
            #expect(guessed.status == .unauthorized)

            let pass = try await client.pass()
            let kept = try await client.ask(.get, "/api/access/token", cookie: pass)
            #expect(kept.json["exists"] as? Bool == false && kept.json["why"] == nil, "\(kept.json)")
            let made = try await client.ask(.post, "/api/access/token", cookie: pass)
            let token = try #require(made.json["token"] as? String)
            let state = try await client.ask(.get, "/api/state", bearer: token)
            let about = try await client.ask(.get, "/api/about", bearer: token)
            #expect(state.status == .ok && about.json["signedIn"] as? Bool == true)

            // The token is for using the server, as with a password: not for handing out more
            // of itself, changing who gets in, or seeing who was turned away.
            let more = try await client.ask(.post, "/api/access/token", bearer: token)
            let networks = try await client.ask(.put, "/api/settings/access.networks", json: ["value": ["0.0.0.0/0"]], bearer: token)
            let seen = try await client.ask(.get, "/api/access/turned-away", bearer: token)
            let open = try await client.ask(.post, "/api/setup/access", json: ["choice": "open"], bearer: token)
            #expect([more, networks, seen, open].allSatisfy { $0.status == .forbidden }, "\([more, networks, seen, open].map(\.status.code))")

            // A new one replaces the old.
            let newer = try #require(try await client.ask(.post, "/api/access/token", cookie: pass).json["token"] as? String)
            let old = try await client.ask(.get, "/api/state", bearer: token)
            let new = try await client.ask(.get, "/api/state", bearer: newer)
            #expect(old.status == .unauthorized && new.status == .ok)
        }
        // Reached from this computer only, there is nobody to keep out and nothing to make.
        try await TestServer.withServer(access: "open") { client, _ in
            let state = try await client.ask(.get, "/api/state")
            let asked = try await client.ask(.get, "/api/access/token")
            #expect(state.status == .ok && asked.json["why"] as? String != nil)
        }
    }

    @Test func resetPasswordClearsIt() async throws {
        try await TestServer.withServer(listen: "0.0.0.0") { client, server in
            let chosen = try await client.ask(.post, "/api/setup/access", json: ["choice": "password", "password": "unohtuva salasana"])
            let cookie = try #require(Self.cookie(chosen))
            // What `sonuslibri reset-password` does, on the stores the server keeps its choices in.
            #expect(Password.reset(settings: server.options.settings, secrets: server.options.secrets))
            #expect(server.options.secrets.secret(for: Password.service) == nil)
            let about = try await client.ask(.get, "/api/about")
            #expect(about.json["access"] as? String == "undecided", "setup asks again how the page is protected")
            let old = try await client.ask(.get, "/api/state", cookie: cookie)
            #expect(old.status == .forbidden)
            #expect(!Password.reset(settings: server.options.settings, secrets: server.options.secrets), "nothing to clear the second time")
        }
    }

    /// `sonuslibri reset-password` run in the container beside the server is another program:
    /// it clears the password file, but the settings the server read at its start still say
    /// "password". Setup asks again all the same, and nobody is shut out.
    @Test func aPasswordClearedBesideTheRunningServerLetsSetupAskAgain() async throws {
        try await TestServer.withServer(listen: "0.0.0.0") { client, server in
            let chosen = try await client.ask(.post, "/api/setup/access", json: ["choice": "password", "password": "unohtuva salasana"])
            let cookie = try #require(Self.cookie(chosen))
            server.options.secrets.setSecret(nil, for: Password.service)
            let about = try await client.ask(.get, "/api/about")
            #expect(about.json["access"] as? String == "undecided", "setup asks again how the page is protected")
            #expect(try await client.ask(.get, "/api/state", cookie: cookie).status == .forbidden)
            let again = try await client.ask(.post, "/api/setup/access", json: ["choice": "password", "password": "uusi pitkä salasana"])
            #expect(again.status == .ok)
            let signedIn = try await client.ask(.post, "/api/session", json: ["password": "uusi pitkä salasana"])
            #expect(signedIn.status == .ok, "the new password signs in")
            #expect(try await client.ask(.get, "/api/state", cookie: cookie).status == .unauthorized, "the session from before the reset has ended")
        }
    }
}

/// A clock a test moves by hand.
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var time = Date(timeIntervalSince1970: 1_800_000_000)
    var now: Date { lock.withLock { time } }
    func advance(by seconds: Double) { lock.withLock { time += seconds } }
}
#endif
