import Foundation

/// What a Mac and a SonusLibri server tell each other about what they share. The side that has
/// something says whether it is shared and holds to it; the other side only learns of it.
/// The Mac does the asking: it knows the server's address, and the server needn't know the Mac's.
package enum Sharing {
    /// The Mac, every so often (`POST /api/mac/hello`): it is there, and what it lends.
    package struct Hello: Codable, Equatable, Sendable {
        /// The same each time, so that two Macs with one token are told apart.
        package var mac: String
        package var name: String
        package var version: String
        /// Its speech recognition; nil while it isn't shared.
        package var listening: Listening?

        package init(mac: String, name: String, version: String = AppVersion.shown, listening: Listening?) {
            self.mac = mac
            self.name = name
            self.version = version
            self.listening = listening
        }
    }

    package struct Listening: Codable, Equatable, Sendable {
        /// What it hears with (`SpeechRecogniser.hears`).
        package var hears: String
        package var languages: [Language]
        package var listeners: Int

        package init(hears: String, languages: [Language], listeners: Int) {
            self.hears = hears
            self.languages = languages
            self.listeners = listeners
        }
    }

    package struct Language: Codable, Equatable, Sendable {
        package var id: String
        package var name: String
        package var installed: Bool

        package init(_ language: SpeechLanguage) {
            id = language.id
            name = language.name
            installed = language.installed
        }

        package var spoken: SpeechLanguage { SpeechLanguage(locale: Locale(identifier: id), name: name, installed: installed) }
    }

    /// The server's answer: what it shares, and whether it wants the Mac's listening.
    package struct Welcome: Codable, Equatable, Sendable {
        package var drive: Bool
        package var driveInUse: Bool
        package var wantsListening: Bool

        package init(drive: Bool, driveInUse: Bool, wantsListening: Bool) {
            self.drive = drive
            self.driveInUse = driveInUse
            self.wantsListening = wantsListening
        }
    }

    /// Something to listen to (`POST /api/mac/next`); its sound is at `/api/mac/jobs/<id>/audio`.
    package struct Job: Codable, Equatable, Sendable {
        package var id: UUID
        /// The same for every job on the same file, so its sound is fetched once.
        package var file: String
        package var fileExtension: String
        package var name: String
        package var locale: String
        /// The stretch to hear, in seconds; nil for the whole file.
        package var start: Double?
        package var seconds: Double?
        /// Whether the stretch is heard on its own (`SpeechRecogniser.wordsAlone`).
        package var alone: Bool

        package init(id: UUID, file: String, fileExtension: String, name: String, locale: String, start: Double?, seconds: Double?, alone: Bool) {
            self.id = id
            self.file = file
            self.fileExtension = fileExtension
            self.name = name
            self.locale = locale
            self.start = start
            self.seconds = seconds
            self.alone = alone
        }
    }

    package struct Next: Codable, Sendable {
        package var job: Job?
        package init(job: Job?) { self.job = job }
    }

    /// Word from a job (`POST /api/mac/heard`): how far it has got, or how it ended. One with
    /// nothing in it only says that the Mac is still at it.
    package struct Report: Codable, Sendable {
        package enum End: String, Codable, Sendable {
            case heard
            /// The recogniser failed on the stretch; it is heard in shorter pieces.
            case missed
            case failed
        }
        package var mac: String
        package var job: UUID
        /// New words since the last report; with `end`, all of them.
        package var words: [HeardWord]
        package var upTo: Double?
        package var end: End?
        /// Why it failed, in words.
        package var reason: String?

        package init(mac: String, job: UUID, words: [HeardWord] = [], upTo: Double? = nil, end: End? = nil, reason: String? = nil) {
            self.mac = mac
            self.job = job
            self.words = words
            self.upTo = upTo
            self.end = end
            self.reason = reason
        }
    }

    package struct Wanted: Codable, Sendable {
        /// False when nobody waits for the job any more: the Mac can let go of it.
        package var wanted: Bool
        package init(wanted: Bool) { self.wanted = wanted }
    }
}
