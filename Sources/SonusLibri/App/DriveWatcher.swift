import AppKit
import Network
import AudiobookCore
import PlatformMac

/// The drive watcher: SonusLibri without its window (`--headless [--port N]`). It watches
/// the drive; every disc inserted is looked up, ripped into the library (the next disc of a set
/// into the same book) and ejected. A disc in the menu bar shows what it is doing, and a page on
/// this Mac only (http://127.0.0.1:8642) shows the same with its settings.
@MainActor
final class DriveWatcher: NSObject {
    static let shared = DriveWatcher()
    static var requested: Bool { CommandLine.arguments.contains("--headless") }
    static let defaultPort: UInt16 = 8642

    /// `--port N`, else 8642.
    let port: UInt16 = {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--port"), i + 1 < args.count, let n = UInt16(args[i + 1]), n > 0 else { return defaultPort }
        return n
    }()
    var address: String { "http://127.0.0.1:\(port)" }

    private var listener: NWListener?
    private var statusItem: NSStatusItem?
    private var stateItem: NSMenuItem?
    private var timer: Timer?
    private var log: [(date: Date, text: String)] = []
    private var lastSeen = ["", "", ""]
    /// Why the settings page isn't there, when it couldn't start.
    private(set) var problem: String?
    private var doc: LibraryDocument { DocumentRegistry.shared.library }

    func start() {
        let session = doc.cdImport
        session.unattended = true
        startServer()
        makeStatusItem()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated { DriveWatcher.shared.watch() }
        }
        note("Drive watcher started. Library: \((doc.library.root.path as NSString).abbreviatingWithTildeInPath)")
    }

    // MARK: Starting and stopping

    /// Starts another copy of the app (the drive watcher, or the app with its window) and quits
    /// this one. The new copy waits for this one to end before opening the library, which one
    /// copy at a time may write.
    static func relaunch(headless: Bool) {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        config.activates = !headless
        config.arguments = (headless ? ["--headless"] : []) + ["--wait-for", String(ProcessInfo.processInfo.processIdentifier)]
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) { _, error in
            let failure = error?.localizedDescription
            DispatchQueue.main.async {
                if let failure {
                    let alert = NSAlert()
                    alert.messageText = headless ? "The drive watcher couldn't start" : "SonusLibri couldn't start"
                    alert.informativeText = failure
                    alert.runModal()
                } else {
                    NSApp.terminate(nil)
                }
            }
        }
    }

    /// `--wait-for <pid>`: waits (up to 30 seconds) for the copy that started this one to end.
    nonisolated static func waitForEarlierCopy() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--wait-for"), i + 1 < args.count, let pid = pid_t(args[i + 1]) else { return }
        for _ in 0..<300 where kill(pid, 0) == 0 { usleep(100_000) }
    }

    // MARK: What it is doing

    private var lines: (first: String, second: String, fraction: Double?) {
        if doc.rips.count > 1 {
            return ("Ripping \(doc.rips.count) discs", doc.rips.map(\.step).joined(separator: " / "),
                    doc.rips.compactMap(\.fraction).min())
        }
        if let a = doc.running.first { return (a.title, a.step, a.fraction) }
        if let drive = doc.cdImport.driveLines { return (drive.0, drive.1, nil) }
        return ("Waiting for a disc", "Insert an audio CD: it is ripped into the library and ejected.", nil)
    }

    /// Notes what changed in the log and the menu bar, once a second.
    private func watch() {
        let now = [doc.running.map(\.title).joined(separator: " / "), doc.cdImport.errorText ?? "", doc.status?.text ?? ""]
        if now[0] != lastSeen[0], !now[0].isEmpty { note(now[0]) }
        if now[1] != lastSeen[1], !now[1].isEmpty { note(now[1]) }
        if now[2] != lastSeen[2], !now[2].isEmpty { note(now[2]) }
        lastSeen = now
        let l = lines
        let percent = l.fraction.map { " · \(Int(($0 * 100).rounded())) %" } ?? ""
        stateItem?.title = l.first + percent
        statusItem?.button?.toolTip = "SonusLibri drive watcher\n\(l.first)\n\(l.second)"
        statusItem?.button?.image = NSImage(systemSymbolName: doc.busy ? "opticaldisc.fill" : "opticaldisc",
                                            accessibilityDescription: "SonusLibri drive watcher")
    }

    private func note(_ text: String) {
        log.append((Date(), text))
        if log.count > 60 { log.removeFirst(log.count - 60) }
    }

    // MARK: Menu bar

    private func makeStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "opticaldisc", accessibilityDescription: "SonusLibri drive watcher")
        let menu = NSMenu()
        let state = NSMenuItem(title: "Waiting for a disc", action: nil, keyEquivalent: "")
        state.isEnabled = false
        menu.addItem(state)
        menu.addItem(.separator())
        for (title, action) in [("Open Settings Page", #selector(openPage)), ("Eject Disc", #selector(ejectDisc)),
                                ("Open SonusLibri", #selector(openApp)), ("Quit Drive Watcher", #selector(quit))] {
            let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
            entry.target = self
            menu.addItem(entry)
        }
        item.menu = menu
        statusItem = item
        stateItem = state
    }

    @objc private func openPage() {
        if let url = URL(string: address) { NSWorkspace.shared.open(url) }
    }

    @objc private func ejectDisc() { eject() }

    @objc private func openApp() { Self.relaunch(headless: false) }

    @objc private func quit() { NSApp.terminate(nil) }

    private func eject() {
        // The disc that isn't ripping (with two drives, the other may be).
        guard doc.activity == nil, let cd = Plugins.discReader.audioDiscs().first(where: { doc.rip(of: $0) == nil }) else { return }
        do { try Plugins.discReader.eject(cd) } catch { note("The disc couldn't be ejected: \(error.localizedDescription)") }
    }

    // MARK: Settings page

    private func startServer() {
        do {
            let parameters = NWParameters.tcp
            parameters.allowLocalEndpointReuse = true
            // This Mac only: the page changes settings and has no password.
            parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: port) ?? 8642)
            let listener = try NWListener(using: parameters)
            listener.newConnectionHandler = { connection in
                MainActor.assumeIsolated { DriveWatcher.shared.serve(connection) }
            }
            listener.stateUpdateHandler = { state in
                let failure: String? = if case .failed(let error) = state { error.localizedDescription } else { nil }
                MainActor.assumeIsolated {
                    if let failure {
                        DriveWatcher.shared.problem = "The settings page couldn't start on port \(DriveWatcher.shared.port): \(failure)"
                        DriveWatcher.shared.note(DriveWatcher.shared.problem ?? "")
                    }
                }
            }
            listener.start(queue: .main)
            self.listener = listener
        } catch {
            problem = "The settings page couldn't start: \(error.localizedDescription)"
            note(problem ?? "")
        }
    }

    private func serve(_ connection: NWConnection) {
        connection.start(queue: .main)
        receive(connection, buffer: Data())
    }

    private func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, done, error in
            let failed = error != nil
            MainActor.assumeIsolated {
                var buffer = buffer
                if let data { buffer.append(data) }
                if let request = WatcherRequest(buffer) {
                    DriveWatcher.shared.respond(to: request, on: connection)
                } else if done || failed || buffer.count > 1_000_000 {
                    connection.cancel()
                } else {
                    DriveWatcher.shared.receive(connection, buffer: buffer)
                }
            }
        }
    }

    /// Only pages served by this Mac's own address may ask: a request must be addressed to it (a
    /// web site using another host name can't reach in through the browser), and a change must be
    /// posted from the settings page itself (browsers say where a posted form comes from).
    static func allowed(_ request: WatcherRequest, port: UInt16) -> Bool {
        let own = ["127.0.0.1:\(port)", "localhost:\(port)"]
        guard own.contains(request.headers["host"] ?? "") else { return false }
        guard request.method == "POST" else { return true }
        guard let from = request.headers["origin"] ?? request.headers["referer"] else { return false }
        return own.contains { from == "http://\($0)" || from.hasPrefix("http://\($0)/") }
    }

    private func respond(to request: WatcherRequest, on connection: NWConnection) {
        guard Self.allowed(request, port: port) else {
            return send(connection, status: "403 Forbidden", type: "text/plain", body: Data("Forbidden".utf8))
        }
        switch (request.method, request.path) {
        case ("GET", "/"):
            send(connection, status: "200 OK", type: "text/html; charset=utf-8", body: Data(page().utf8))
        case ("GET", "/status.json"):
            send(connection, status: "200 OK", type: "application/json", body: statusJSON())
        case ("POST", "/settings"):
            apply(WatcherRequest.form(request.body))
            redirect(connection)
        case ("POST", "/eject"):
            eject()
            redirect(connection)
        case ("POST", "/quit"):
            send(connection, status: "200 OK", type: "text/html; charset=utf-8",
                 body: Data("<!doctype html><title>Stopped</title><p style=\"font:15px -apple-system\">The drive watcher has stopped.</p>".utf8))
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { NSApp.terminate(nil) }
        default:
            send(connection, status: "404 Not Found", type: "text/plain", body: Data("Not found".utf8))
        }
    }

    private func redirect(_ connection: NWConnection) {
        send(connection, status: "303 See Other", type: "text/plain", body: Data(), extra: "Location: /\r\n")
    }

    private func send(_ connection: NWConnection, status: String, type: String, body: Data, extra: String = "") {
        let head = "HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\nCache-Control: no-store\r\n"
            + "X-Frame-Options: DENY\r\n\(extra)Connection: close\r\n\r\n"
        connection.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in connection.cancel() })
    }

    /// The settings form: what CDs are ripped as, each mode's quality and lossless choice,
    /// ejecting and notifications.
    private func apply(_ form: [String: String]) {
        let s = AppSettings.shared
        if let mode = form["mode"].flatMap(RipMode.init(rawValue:)) { s.ripMode = mode }
        if let preset = form["audiobookQuality"].flatMap(QualityPreset.init(rawValue:)) {
            var audio = doc.data.importAudio
            audio.applyPreset(preset)
            doc.data.importAudio = audio
        }
        if let preset = form["musicQuality"].flatMap(QualityPreset.init(rawValue:)) {
            var audio = s.musicImportAudio
            audio.applyPreset(preset)
            s.musicImportAudio = audio
        }
        // Unticked boxes aren't sent: the form's own field says the whole form came.
        if form["form"] == "settings" {
            s.cdLossless = form["audiobookLossless"] != nil
            s.musicLossless = form["musicLossless"] != nil
            s.ejectAfterCD = form["eject"] != nil
            s.listenWhileRipping = form["listen"] != nil
            s.notifyAfterCD = form["notify"] != nil
            if s.notifyAfterCD { Notifier.shared.requestPermission() }
        }
        doc.cdImport.followSettings()
        note("Settings changed: ripping as \(s.ripMode.title.lowercased()).")
    }

    private func statusJSON() -> Data {
        let l = lines
        var object: [String: Any] = ["first": l.first, "second": l.second,
                                     "log": log.suffix(20).reversed().map { ["time": $0.date.formatted(date: .omitted, time: .standard), "text": $0.text] }]
        if let f = l.fraction { object["fraction"] = f }
        return (try? JSONSerialization.data(withJSONObject: object)) ?? Data("{}".utf8)
    }

    private func page() -> String {
        let s = AppSettings.shared
        let l = lines
        func escaped(_ text: String) -> String {
            text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
        }
        func options(_ selected: AudioSettings, match: Bool) -> String {
            let presets = (match ? [QualityPreset.source] : []) + QualityPreset.menuOrder.filter { $0 != .source && $0 != .custom }
            let current = selected.preset == .custom ? nil : selected.preset
            var html = current == nil ? "<option selected>Custom: \(escaped(selected.numbersSummary))</option>" : ""
            for p in presets {
                let title = p == .source ? "Match the Disc" : p.menuTitle
                html += "<option value=\"\(p.rawValue)\"\(p == current ? " selected" : "")>\(escaped(title))</option>"
            }
            return html
        }
        func checked(_ on: Bool) -> String { on ? " checked" : "" }
        let rows = log.suffix(20).reversed().map { "<li><time>\($0.date.formatted(date: .omitted, time: .standard))</time> \(escaped($0.text))</li>" }.joined()
        let books = doc.data.books.filter { !$0.chapters.isEmpty }
        let waiting = books.filter { $0.awaitsMoreDiscs }.map { book -> String in
            let progress = book.ripProgress.map { " · \(Int(($0 * 100).rounded())) %" } ?? ""
            let toGo = book.missingDiscs.isEmpty ? "" : " · still to go: \(CDRip.discList(book.missingDiscs))"
            return "<li>\(escaped(book.listTitle))\(progress)\(toGo)</li>"
        }.joined()
        return """
        <!doctype html>
        <html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
        <title>SonusLibri · Drive Watcher</title>
        <style>
        :root { color-scheme: light dark; --line: color-mix(in srgb, CanvasText 16%, transparent); --muted: color-mix(in srgb, CanvasText 60%, transparent); }
        body { font: 14px/1.45 -apple-system, BlinkMacSystemFont, sans-serif; max-width: 720px; margin: 32px auto; padding: 0 20px; }
        h1 { font-size: 20px; font-weight: 600; margin: 0 0 4px; }
        h2 { font-size: 13px; font-weight: 600; text-transform: uppercase; letter-spacing: .04em; color: var(--muted); margin: 28px 0 8px; }
        .muted { color: var(--muted); }
        section, form { border: 1px solid var(--line); border-radius: 6px; padding: 14px 16px; }
        #first { font-weight: 600; } #second { color: var(--muted); }
        progress { width: 100%; height: 6px; margin-top: 8px; }
        label { display: block; margin: 6px 0; } select { font: inherit; margin-left: 6px; }
        fieldset { border: 0; padding: 0; margin: 0 0 10px; } legend { font-weight: 600; margin-bottom: 4px; }
        button { font: inherit; padding: 4px 12px; border: 1px solid var(--line); border-radius: 5px; background: Canvas; color: CanvasText; }
        button:hover { background: color-mix(in srgb, CanvasText 6%, Canvas); }
        button:focus-visible, select:focus-visible, input:focus-visible { outline: 2px solid AccentColor; outline-offset: 1px; }
        ul { list-style: none; padding: 0; margin: 0; } li { padding: 3px 0; border-bottom: 1px solid var(--line); }
        li:last-child { border-bottom: 0; } time { font-variant-numeric: tabular-nums; color: var(--muted); margin-right: 6px; }
        .row { display: flex; gap: 8px; margin-top: 12px; }
        </style></head><body>
        <h1>Drive Watcher</h1>
        <p class="muted">Every audio CD inserted is looked up, ripped into the library and \(s.ejectAfterCD ? "ejected" : "left in the drive"). Library: \(escaped((doc.library.root.path as NSString).abbreviatingWithTildeInPath))</p>
        \(problem.map { "<p><strong>\(escaped($0))</strong></p>" } ?? "")
        <h2>Now</h2>
        <section aria-live="polite"><div id="first">\(escaped(l.first))</div><div id="second">\(escaped(l.second))</div>
        <progress id="progress" max="1" value="\(l.fraction ?? 0)"\(l.fraction == nil ? " hidden" : "")></progress>
        <div class="row"><form method="post" action="/eject" style="border:0;padding:0"><button>Eject Disc</button></form></div></section>
        \(waiting.isEmpty ? "" : "<h2>Sets waiting for discs</h2><section><ul>\(waiting)</ul></section>")
        <h2>Settings</h2>
        <form method="post" action="/settings"><input type="hidden" name="form" value="settings">
        <fieldset><legend>Rip discs as</legend>
        <label><input type="radio" name="mode" value="audiobook"\(checked(s.ripMode == .audiobook))> Audiobook: audiobook quality, CD sets from the catalogues</label>
        <label><input type="radio" name="mode" value="music"\(checked(s.ripMode == .music))> Music: music quality, one file per track</label></fieldset>
        <fieldset><legend>Audiobook discs</legend>
        <label>Quality<select name="audiobookQuality">\(options(doc.data.importAudio, match: true))</select></label>
        <label><input type="checkbox" name="audiobookLossless"\(checked(s.cdLossless))> Apple Lossless (an exact copy)</label>
        <label><input type="checkbox" name="listen"\(checked(s.listenWhileRipping))> Find chapters by listening to each disc once it's ripped</label></fieldset>
        <fieldset><legend>Music discs</legend>
        <label>Quality<select name="musicQuality">\(options(s.musicImportAudio, match: true))</select></label>
        <label><input type="checkbox" name="musicLossless"\(checked(s.musicLossless))> Apple Lossless (an exact copy)</label></fieldset>
        <fieldset><legend>When a disc is done</legend>
        <label><input type="checkbox" name="eject"\(checked(s.ejectAfterCD))> Eject it</label>
        <label><input type="checkbox" name="notify"\(checked(s.notifyAfterCD))> Show a notification</label></fieldset>
        <button>Save Settings</button></form>
        <h2>What happened</h2>
        <section><ul id="log">\(rows.isEmpty ? "<li class=\"muted\">Nothing yet.</li>" : rows)</ul></section>
        <div class="row"><form method="post" action="/quit" style="border:0;padding:0"><button>Stop Drive Watcher</button></form></div>
        <script>
        async function refresh() {
          try {
            const s = await (await fetch('/status.json', { cache: 'no-store' })).json();
            document.getElementById('first').textContent = s.first;
            document.getElementById('second').textContent = s.second;
            const p = document.getElementById('progress');
            p.hidden = s.fraction === undefined; if (s.fraction !== undefined) p.value = s.fraction;
            const log = document.getElementById('log');
            log.replaceChildren(...s.log.map(e => { const li = document.createElement('li'); const t = document.createElement('time');
              t.textContent = e.time; li.append(t, ' ' + e.text); return li; }));
          } catch (e) { document.getElementById('second').textContent = 'The drive watcher isn\\u2019t answering.'; }
        }
        setInterval(refresh, 3000);
        </script>
        </body></html>
        """
    }
}

/// One HTTP request to the settings page, once all of it has arrived.
struct WatcherRequest {
    var method: String
    var path: String
    var headers: [String: String]
    var body: Data

    /// Nil until the headers and the whole body (by Content-Length) are in.
    init?(_ data: Data) {
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let head = String(decoding: data[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        let first = head.first?.split(separator: " ") ?? []
        guard first.count >= 2 else { return nil }
        method = String(first[0]).uppercased()
        path = String(first[1].split(separator: "?").first ?? "/")
        var headers: [String: String] = [:]
        for line in head.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        self.headers = headers
        let length = min(Int(headers["content-length"] ?? "") ?? 0, 100_000)
        let rest = data[end.upperBound...]
        guard rest.count >= length else { return nil }
        body = Data(rest.prefix(length))
    }

    /// A posted form (application/x-www-form-urlencoded) as names and values.
    static func form(_ body: Data) -> [String: String] {
        var out: [String: String] = [:]
        for pair in String(decoding: body, as: UTF8.self).split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1).map {
                String($0).replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? String($0)
            }
            if let name = parts.first { out[name] = parts.count > 1 ? parts[1] : "" }
        }
        return out
    }
}
