import SwiftUI
import Synchronization
import AudiobookCore
import AudiobookEngine
import MacPlugins

/// The Whisper models on this Mac, those being fetched, and the one chosen to listen with.
/// A fetch goes on when Settings is closed.
@Observable final class SpeechModelStore {
    static let shared = SpeechModelStore()

    /// The model files on this Mac.
    private(set) var downloaded: [String] = MacWhisper.downloaded
    /// How far each model being fetched has got, from 0 to 1.
    private(set) var fetching: [String: Double] = [:]
    /// Why a model couldn't be fetched or removed, until it is tried again.
    private(set) var failed: [String: String] = [:]
    @ObservationIgnored private var stops: [String: CancelFlag] = [:]

    /// The model listened with: a downloaded model's file, or "" for Apple's speech recognition.
    var choice: String {
        get {
            let file = chosenFile
            return downloaded.contains(file) ? file : ""
        }
        set {
            guard newValue != chosenFile else { return }
            chosenFile = newValue
            Platform.settings.set(newValue.isEmpty ? nil : newValue, forKey: MacWhisper.choiceKey)
            // The model that was in use isn't needed in memory any more.
            MacWhisper.letGo()
        }
    }
    private var chosenFile = Platform.settings.string(forKey: MacWhisper.choiceKey) ?? ""

    func refresh() { downloaded = MacWhisper.downloaded }

    /// Fetches a model. Once it is here it is listened with, unless another Whisper model already is.
    func download(_ model: SpeechModel) {
        guard fetching[model.file] == nil else { return }
        let stop = CancelFlag()
        stops[model.file] = stop
        fetching[model.file] = 0
        failed[model.file] = nil
        let folder = MacWhisper.folder, file = model.file
        // A fetch reports every piece that arrives; the page is told of each half percent.
        let shown = Mutex(-1.0)
        Task {
            do {
                try await SpeechModels.download(model, into: folder, progress: { fraction in
                    guard shown.withLock({ last in
                        guard fraction - last >= 0.005 else { return false }
                        last = fraction
                        return true
                    }) else { return }
                    Task { @MainActor in if self.fetching[file] != nil { self.fetching[file] = fraction } }
                }, cancel: stop)
                refresh()
                if choice.isEmpty { choice = file }
            } catch WriterError.canceled {
                // Stopped: nothing is left behind, and nothing needs saying.
            } catch {
                failed[file] = error.localizedDescription
            }
            fetching[file] = nil
            stops[file] = nil
        }
    }

    func stop(_ file: String) { stops[file]?.set() }

    /// Moves a model to the Trash; listening goes back to Apple's speech recognition if it was in use.
    func moveToTrash(_ file: String) {
        failed[file] = nil
        do {
            try FileManager.default.trashItem(at: MacWhisper.folder.appendingPathComponent(file), resultingItemURL: nil)
        } catch {
            failed[file] = "It couldn't be moved to the Trash: \(error.localizedDescription)"
        }
        if chosenFile == file { choice = "" }
        MacWhisper.letGo()
        refresh()
    }

    /// The languages the library's books are read in, as codes, with how many books each:
    /// most books first.
    static func bookLanguages() -> [(code: String, books: Int)] {
        var counts: [String: Int] = [:]
        for book in DocumentRegistry.shared.library.data.books where book.isListed {
            let code = SpeechModels.languageCode(book.metadata.language ?? "")
            if !code.isEmpty { counts[code, default: 0] += 1 }
        }
        return counts.map { ($0.key, $0.value) }.sorted { $0.books != $1.books ? $0.books > $1.books : $0.code < $1.code }
    }
}

/// Settings → AI Models: what listens for chapter headings and a book's opening, Apple's
/// speech recognition or a Whisper model, and fetching Whisper's models. Each model says which
/// languages it hears, against those the library's books are read in, before it is fetched.
struct AIModelsSettings: View {
    @ViewState private var store = SpeechModelStore.shared
    /// The languages Apple's speech recognition hears, once macOS has said.
    @ViewState private var appleLanguages: [SpeechLanguage] = []

    var body: some View {
        // Read as it is drawn: the library may still be opening when Settings first is.
        let books = SpeechModelStore.bookLanguages()
        Form {
            Section {
                Picker("Listen with", selection: $store.choice) {
                    Text("Apple Speech Recognition").tag("")
                    if !store.downloaded.isEmpty {
                        Divider()
                        ForEach(store.downloaded, id: \.self) { Text("Whisper \(MacWhisper.title(of: $0))").tag($0) }
                    }
                }
                HearsLine(hears: hears(store.choice), books: books)
            } header: {
                Text("Speech recognition")
            } footer: {
                Text(store.choice.isEmpty
                     ? "Listening finds chapter headings, and the title, author and reader said at a book's start. Everything is heard on this Mac. Apple Speech Recognition is part of macOS, which fetches a language the first time it is heard."
                     : "Listening finds chapter headings, and the title, author and reader said at a book's start. Everything is heard on this Mac.")
                    .font(.caption)
                    .foregroundStyle(.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Section {
                ForEach(SpeechModels.known) { model in
                    ModelRow(file: model.file, name: model.name, megabytes: model.megabytes, about: model.about,
                             model: model, store: store, books: books)
                }
                // A model put in the folder by hand is listed too, to choose or remove.
                ForEach(store.downloaded.filter { file in !SpeechModels.known.contains { $0.file == file } }, id: \.self) { file in
                    ModelRow(file: file, name: file, megabytes: nil, about: "Put in the models folder by hand.", model: nil, store: store, books: books)
                }
            } header: {
                Text("Whisper models")
            } footer: {
                HStack(alignment: .firstTextBaseline) {
                    Text("Whisper is OpenAI's open speech model, heard with whisper.cpp. Bigger models hear better and take longer. A model is fetched from whisper.cpp's page on Hugging Face only when you click Download.")
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 12)
                    if !store.downloaded.isEmpty {
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([MacWhisper.folder]) }
                            .buttonStyle(.link)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondaryText)
            }
        }
        .formStyle(.grouped)
        .task { appleLanguages = await MacSpeech().languages() }
        .onAppear { store.refresh() }
    }

    /// The languages a choice hears, by code.
    private func hears(_ choice: String) -> [String] {
        choice.isEmpty ? ChapterListener.codes(of: appleLanguages) : SpeechModels.languages(ofFile: choice)
    }
}

/// One Whisper model: its name, size and what it is good for, the languages it hears, and
/// Download, Stop or Move to Trash.
private struct ModelRow: View {
    let file: String
    let name: String
    let megabytes: Int?
    let about: String
    let model: SpeechModel?
    let store: SpeechModelStore
    let books: [(code: String, books: Int)]

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(name)
                    if let megabytes {
                        Text(Self.size(megabytes)).foregroundStyle(.secondaryText).monospacedDigit()
                    }
                    if store.choice == file {
                        Text("In Use").font(.caption.weight(.medium)).foregroundStyle(.secondaryText)
                    }
                }
                Text(about)
                    .font(.caption)
                    .foregroundStyle(.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                HearsLine(hears: SpeechModels.languages(ofFile: file), books: books)
                    .font(.caption)
                if let fraction = store.fetching[file] {
                    ProgressView(value: fraction)
                        .accessibilityLabel("Fetched so far")
                    if let megabytes {
                        Text("\(Self.size(Int(Double(megabytes) * fraction))) of \(Self.size(megabytes))")
                            .font(.caption)
                            .foregroundStyle(.secondaryText)
                            .monospacedDigit()
                    }
                }
                if let problem = store.failed[file] {
                    Label(problem, systemImage: "exclamationmark.triangle.fill")
                        .symbolRenderingMode(.multicolor)
                        .font(.caption)
                }
            }
            // All the width beside the button, so a longer description wraps where the others end.
            .frame(maxWidth: .infinity, alignment: .leading)
            if store.fetching[file] != nil {
                Button("Stop") { store.stop(file) }
            } else if store.downloaded.contains(file) {
                Button("Move to Trash") { store.moveToTrash(file) }
                    .help("Takes the model off this Mac; Download fetches it again")
            } else if let model {
                Button("Download") { store.download(model) }
                    .help("Fetches the model from whisper.cpp's page on Hugging Face")
            }
        }
        .padding(.vertical, 2)
    }

    /// "488 MB", "1.6 GB".
    static func size(_ megabytes: Int) -> String {
        megabytes >= 1000 ? String(format: "%.1f GB", Double(megabytes) / 1000) : "\(megabytes) MB"
    }
}

/// What a recogniser hears, said against the languages the library's books are read in, with
/// every language a click away: "Hears 100 languages, your books' English and Finnish among them".
private struct HearsLine: View {
    let hears: [String]
    let books: [(code: String, books: Int)]
    @ViewState private var showing = false

    var body: some View {
        let (heard, missed) = SpeechModels.compare(hears: hears, books: books.map(\.code))
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            if !missed.isEmpty {
                Image(systemName: "exclamationmark.triangle.fill").symbolRenderingMode(.multicolor).accessibilityHidden(true)
            } else if !heard.isEmpty {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityHidden(true)
            }
            Text(Self.sentence(hears: hears, heard: heard, missed: missed, books: books))
                .fixedSize(horizontal: false, vertical: true)
            if hears.count > 1 {
                Button("Show All") { showing = true }
                    .buttonStyle(.link)
                    .popover(isPresented: $showing, arrowEdge: .trailing) { LanguageList(codes: hears, books: books) }
            }
        }
    }

    static func sentence(hears: [String], heard: [String], missed: [String], books: [(code: String, books: Int)]) -> String {
        let all = hears.count == 1 ? "Hears \(SpeechModels.languageName(hears[0])) only" : "Hears \(hears.count) languages"
        if !missed.isEmpty {
            let count = books.filter { missed.contains($0.code) }.map(\.books).reduce(0, +)
            return "\(all), not \(ListFormatter.localizedString(byJoining: missed.map(SpeechModels.languageName))), which \(count == 1 ? "one of your books is" : "\(count) of your books are") read in"
        }
        if heard.isEmpty || hears.count == 1 { return all }
        return "\(all), your books' \(ListFormatter.localizedString(byJoining: heard.map(SpeechModels.languageName))) among them"
    }
}

/// Every language a recogniser hears, those the library's books are read in first.
private struct LanguageList: View {
    let codes: [String]
    let books: [(code: String, books: Int)]

    var body: some View {
        let mine = books.map(\.code).filter { code in codes.contains { SpeechModels.languageCode($0) == code } }
        let rest = codes.map(SpeechModels.languageCode).filter { !mine.contains($0) }
            .map { ($0, SpeechModels.languageName($0)) }
            .sorted { $0.1.localizedStandardCompare($1.1) == .orderedAscending }
        List {
            if !mine.isEmpty {
                Section("Your books' languages") {
                    ForEach(mine, id: \.self) { Text(SpeechModels.languageName($0)) }
                }
            }
            Section(mine.isEmpty ? "\(rest.count) languages" : "Also") {
                ForEach(rest, id: \.0) { Text($0.1) }
            }
        }
        .frame(width: 240, height: 320)
    }
}
