import AVFoundation
import AudiobookCore

/// Reading audio files with AVFoundation: format, tags, cover, chapter marks, and listening
/// for mono recorded as stereo.
package enum MacAudioProbe {
    static func probe(_ url: URL) async throws -> ProbedAudio {
        let asset = AVURLAsset(url: url)
        let (duration, tracks, common, all) = try await asset.load(.duration, .tracks, .commonMetadata, .metadata)
        let audioTracks = tracks.filter { $0.mediaType == .audio }
        guard let track = audioTracks.first else { throw AudioProbeError.noAudio(url.lastPathComponent) }
        let (descs, rate) = try await track.load(.formatDescriptions, .estimatedDataRate)
        var formatID: UInt32 = 0, channels = 0, sampleRate = 0.0
        if let first = descs.first, let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(first)?.pointee {
            formatID = asbd.mFormatID
            channels = Int(asbd.mChannelsPerFrame)
            sampleRate = asbd.mSampleRate
        }
        var title: String?
        var artwork: Data?
        for item in common {
            if item.commonKey == .commonKeyTitle, title == nil { title = try? await item.load(.stringValue) }
            if item.commonKey == .commonKeyArtwork, artwork == nil { artwork = try? await item.load(.dataValue) }
        }
        func text(_ ids: [AVMetadataIdentifier]) async -> String? {
            for id in ids {
                for item in AVMetadataItem.metadataItems(from: all + common, filteredByIdentifier: id) {
                    if let s = try? await item.load(.stringValue)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
                        return s
                    }
                }
            }
            return nil
        }
        var tags = BookTags()
        tags.album = await text([.commonIdentifierAlbumName, .iTunesMetadataAlbum, .id3MetadataAlbumTitle])
        tags.artist = await text([.commonIdentifierArtist, .iTunesMetadataArtist, .id3MetadataLeadPerformer])
        tags.albumArtist = await text([.iTunesMetadataAlbumArtist, .id3MetadataBand])
        tags.composer = await text([.iTunesMetadataComposer, .id3MetadataComposer])
        // The long description first; "©des" is the short one as this app writes it.
        tags.description = await text([AVMetadataIdentifier(rawValue: "itsk/ldes"), .iTunesMetadataDescription,
                                       AVMetadataIdentifier(rawValue: "itsk/%A9des")])
        tags.copyright = await text([.iTunesMetadataCopyright, .id3MetadataCopyright])
        // Series: movement name/number (©mvn/©mvi, ID3 MVNM/MVIN), free-form SERIES /
        // SERIES-PART (MP4 or ID3 TXXX), then a grouping like "Series, Book 3".
        var userText: [String: String] = [:]
        for item in all where item.identifier == .id3MetadataUserText || item.identifier?.rawValue.hasPrefix("itlk/") == true {
            let extras = try? await item.load(.extraAttributes)
            let label = (extras?[.info] as? String)
                ?? item.identifier?.rawValue.components(separatedBy: ".").last ?? ""
            if let value = try? await item.load(.stringValue), !value.isEmpty { userText[label.uppercased()] = value }
        }
        let movement = await text([AVMetadataIdentifier(rawValue: "itsk/%A9mvn"), AVMetadataIdentifier(rawValue: "id3/MVNM")])
        let movementNumber = await text([AVMetadataIdentifier(rawValue: "itsk/%A9mvi"), AVMetadataIdentifier(rawValue: "id3/MVIN")])
        let movementCount = await text([AVMetadataIdentifier(rawValue: "itsk/%A9mvc")])
        if let name = movement ?? userText["SERIES"] {
            tags.series = name
            let number = BookTags.splitNumber(movementNumber ?? userText["SERIES-PART"] ?? "")
            tags.seriesPart = number.part
            tags.seriesTotal = movementCount ?? userText["SERIES-TOTAL"] ?? number.total
        } else if let group = await text([.iTunesMetadataGrouping, .id3MetadataContentGroupDescription]) {
            let parsed = BookTags.parseSeries(group)
            if parsed.part != nil { tags.series = parsed.name; tags.seriesPart = parsed.part; tags.seriesTotal = parsed.total }
        }
        if let g = await text([.iTunesMetadataUserGenre, .id3MetadataContentType, .quickTimeMetadataGenre]) {
            tags.genres = BookTags.usefulGenres(g)
        }
        if let y = await text([.id3MetadataYear, .id3MetadataRecordingTime, .iTunesMetadataReleaseDate, .commonIdentifierCreationDate]),
           let year = BookLookup.year(in: y) {
            tags.year = year
        }
        let languageTag = await text([.id3MetadataLanguage])
        var trackLanguage = (try? await track.load(.extendedLanguageTag)) ?? nil
        if trackLanguage == nil { trackLanguage = (try? await track.load(.languageCode)) ?? nil }
        tags.language = BookLanguage.code(from: userText["LANGUAGE"]) ?? BookLanguage.code(from: languageTag)
            ?? BookLanguage.code(from: trackLanguage)
        let seconds = duration.seconds.isFinite ? duration.seconds : 0
        let marks = await chapterMarks(asset, length: seconds)
        return ProbedAudio(title: title?.trimmingCharacters(in: .whitespacesAndNewlines),
                           duration: duration.seconds.isFinite ? duration.seconds : 0,
                           formatID: formatID, formatDescriptionCount: descs.count,
                           bitRate: Double(rate), channels: channels, sampleRate: sampleRate, artwork: artwork,
                           tags: tags, chapters: marks)
    }

    /// The file's chapter marks, in the person's language when the file has several.
    package static func chapterMarks(_ asset: AVURLAsset, length: Double) async -> [SourceChapter] {
        var groups = (try? await asset.loadChapterMetadataGroups(bestMatchingPreferredLanguages: Locale.preferredLanguages)) ?? []
        if groups.isEmpty, let locale = try? await asset.load(.availableChapterLocales).first {
            groups = (try? await asset.loadChapterMetadataGroups(withTitleLocale: locale, containingItemsWithCommonKeys: [])) ?? []
        }
        var marks: [SourceChapter] = []
        for (i, group) in groups.enumerated() {
            let start = group.timeRange.start.seconds, span = group.timeRange.duration.seconds
            guard start.isFinite, start < length else { continue }
            var name = ""
            for item in AVMetadataItem.metadataItems(from: group.items, filteredByIdentifier: .commonIdentifierTitle) {
                if let s = try? await item.load(.stringValue) { name = s.trimmingCharacters(in: .whitespacesAndNewlines); break }
            }
            let end = span.isFinite && span > 0 ? min(start + span, length) : length
            marks.append(SourceChapter(title: name.isEmpty ? "Chapter \(i + 1)" : name, start: max(0, start), duration: end - max(0, start)))
        }
        return marks.filter { $0.duration > PartPlanner.slack }
    }

    /// Whether a file's two channels carry different sound (true stereo) or the same sound
    /// (mono recorded as stereo, as on many spoken-word CDs). Listens to up to `seconds` from
    /// a quarter of the way in. nil when it can't tell (silence, unreadable).
    static func isTrueStereo(_ url: URL, seconds: Double) async -> Bool? {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first else { return nil }
        if let descriptions = try? await track.load(.formatDescriptions), let desc = descriptions.first,
           let basic = CMAudioFormatDescriptionGetStreamBasicDescription(desc)?.pointee, basic.mChannelsPerFrame < 2 {
            return false
        }
        let duration = (try? await asset.load(.duration).seconds) ?? 0
        let start = duration > seconds * 2 ? min(duration * 0.25, 600) : 0
        guard let (reader, output) = try? await MacAudioReader.start(url, from: start, seconds: seconds,
                                                                      settings: MacAudioReader.floatPCM(channels: 2)) else { return nil }
        return await Task.detached { () -> Bool? in
            // The output reads through its reader, so the reader is held until the reading is done.
            defer { withExtendedLifetime(reader) {} }
            var difference = 0.0, total = 0.0
            while let buffer = output.copyNextSampleBuffer() {
                guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
                let length = CMBlockBufferGetDataLength(block)
                var samples = [Float](repeating: 0, count: length / MemoryLayout<Float>.size)
                samples.withUnsafeMutableBytes { raw in
                    _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: raw.baseAddress!)
                }
                var i = 0
                while i + 1 < samples.count {
                    let l = Double(samples[i]), r = Double(samples[i + 1])
                    difference += (l - r) * (l - r)
                    total += l * l + r * r
                    i += 2
                }
            }
            guard total > 1e-6 else { return nil }
            // Channels within -30 dB of each other count as the same sound.
            return difference / total > 0.001
        }.value
    }
}
