import Foundation
import AudiobookCore

/// MusicBrainz and CDDB servers (gnudb, freedb), asked in the order listed in Settings → CDs
/// until one knows the disc. The list is this plugin's setting, drawn by the app's
/// DiscLookupSettings view.
package struct DiscDatabasesPlugin: DiscInfoProvider {
    package init() {}
    package let id = "disc-databases"
    package let name = "Disc Databases"
    package let summary = "Names a disc and its tracks from MusicBrainz and CDDB servers such as gnudb and freedb."
    package let version = "1.0.0"
    package let author = PluginAuthor.app
    package let section = SettingsSection.cds
    package var settings: [PluginSetting] {
        [PluginSetting(key: "services", title: "Lookup services", kind: .custom, storageKey: "discServices")]
    }

    /// The services as set in Settings, or the defaults.
    package var services: [DiscService] {
        stored.decoded([DiscService].self, "services") ?? DiscService.defaults
    }

    package func setServices(_ list: [DiscService]) { stored.set(encoded: list, "services") }

    package func lookUp(_ toc: DiscTOC, trying: @escaping @Sendable (String) async -> Void) async -> DiscLookupResult {
        let found = await DiscLookup.lookup(toc, services: services, trying: trying)
        return DiscLookupResult(matches: found.matches, attempts: found.attempts)
    }
}

/// After a disc is ripped, checks that each track's file is as long as the disc's table of
/// contents says the track is, so a track that was cut short (a read error the drive gave up
/// on) is reported instead of going unnoticed.
package struct TrackLengthCheck: RipChecker {
    package init() {}
    package let id = "track-length-check"
    package let name = "Track Length Check"
    package let summary = "Checks that each ripped track is as long as the disc says, and tells you when one is cut short."
    package let version = "1.0.0"
    package let author = PluginAuthor.app
    package let section = SettingsSection.cds

    /// Allowed difference: the encoder's priming and the last frame's rounding stay well
    /// under this; a skipped stretch of a scratched disc doesn't.
    package static let tolerance = 1.0

    package func check(_ disc: RippedDisc) async -> RipReport {
        guard let toc = disc.toc else { return RipReport() }
        let problems = disc.tracks.compactMap { track -> RipProblem? in
            guard track.file != nil, let expected = toc.seconds(ofTrack: track.number) else { return nil }
            let difference = track.duration - expected
            guard abs(difference) > Self.tolerance else { return nil }
            let amount = Format.clock(abs(difference))
            return RipProblem(track: track.number, message: difference < 0
                ? "Track \(track.number) is \(amount) shorter than on the disc: part of it may not have been read. Clean the disc and import it again."
                : "Track \(track.number) is \(amount) longer than on the disc.", severe: difference < 0,
                short: "\(amount) \(difference < 0 ? "shorter" : "longer") than on the disc")
        }
        return RipReport(problems: problems)
    }

}
