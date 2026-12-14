import SwiftUI
import AppKit
import AudiobookCore
import PlatformMac

struct AudiobookOptionsSheet: View {
    let doc: LibraryDocument
    @Environment(\.dismiss) private var dismiss
    @ViewState private var options = AudiobookOptions()
    @ViewState private var showCustom = false
    @ViewState private var explainsParts = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Audiobook Options").font(.headline)
            Form {
                LabeledContent("Quality:") {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Picker("", selection: Binding(get: { options.audio.preset }, set: { choose($0) })) {
                                ForEach(QualityPreset.menuOrder) { Text(menuTitle($0)).tag($0) }
                            }
                            .labelsHidden()
                            .frame(width: 270)
                            // Shown ticked only when it applies: a quality the files aren't already
                            // in means they are encoded again, whatever the saved choice.
                            Toggle("Keep files as they are", isOn: Binding(get: { options.audio.passthrough && canJoin && !options.levels },
                                                                           set: { options.audio.passthrough = $0 }))
                                .disabled(!canJoin || options.levels)
                                .help(options.levels ? "Levelling the volume changes the sound, so the files are encoded again."
                                      : canJoin ? "Join the files without encoding them again: faster, and no quality is lost."
                                      : options.audio.preset == .source ? "Only possible when every file is the same kind of AAC audio already."
                                      : "The files aren't in this quality, so they are made into it. Same as Source can keep AAC files as they are.")
                        }
                        Text(qualityDetail)
                            .font(.detail)
                            .foregroundStyle(.secondaryText)
                        if options.audio.preset.isMono, doc.data.chapters.flatMap(\.files).contains(where: { $0.effectiveChannels >= 2 }) {
                            Text("The files are in stereo; this quality makes the book mono. Choose a Stereo quality to keep it.")
                                .font(.detail)
                                .foregroundStyle(.warningText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                LabeledContent("Volume:") {
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle("Level the volume", isOn: Binding(get: { options.levels }, set: { options.levelVolume = $0 }))
                            .help("Bring every disc and file to the same loudness (\(Int(Loudness.target)) LUFS, the loudest moment under \(Int(Loudness.ceiling)) dB), so the reader doesn't get louder or quieter between them.")
                        if let volumeDetail {
                            Text(volumeDetail)
                                .font(.detail)
                                .foregroundStyle(.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: 400, alignment: .leading)
                        }
                    }
                }
                Divider()
                Picker("Format:", selection: $options.format) {
                    ForEach(OutputFormat.allCases.reversed()) { Text($0.title).tag($0) }
                }
                Picker("Encoder:", selection: Binding(get: { options.audio.encoder }, set: { e in
                    options.audio.encoder = e
                    // A fixed quality with another encoder is a custom one.
                    if options.audio.preset.settings != nil { options.audio.preset = .custom }
                    if e == .heAAC { options.audio.dataRate = min(options.audio.dataRate, 80_000) }
                })) {
                    ForEach(AudioEncoder.allCases) { Text($0.title).tag($0) }
                }
                .frame(maxWidth: 220)
                Divider()
                LabeledContent("Long Books:") {
                    HStack {
                        Picker("Long Books", selection: $options.partStyle) {
                            ForEach(PartStyle.allCases) { Text($0.title).tag($0) }
                        }
                        .labelsHidden()
                        .fixedSize()
                        // How parts are cut and why a part has a longest length: there for whoever
                        // wants it, not in the way of choosing.
                        HelpLink { explainsParts = true }
                            .popover(isPresented: $explainsParts, arrowEdge: .trailing) {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(options.partStyle.explanation)
                                    if options.partStyle.usesPartCount { Text(longestPartNote) }
                                }
                                .font(.callout)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(width: 340, alignment: .leading)
                                .padding(14)
                            }
                    }
                }
                if options.partStyle.usesPartCount {
                    LabeledContent("Parts:") {
                        VStack(alignment: .leading, spacing: 4) {
                            if partRange.count > 1 {
                                PartCountSlider(value: Binding(get: { partsToMake }, set: { options.partCount = $0 }), range: partRange)
                                    .frame(width: 400, height: PartCountSlider.height)
                                    .help("Drag to the number of files to make the book into.")
                            }
                            HStack(alignment: .firstTextBaseline) {
                                Text(partCountNote)
                                    .font(.detail)
                                    .foregroundStyle(.secondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                                if options.partCount != nil {
                                    Button("Automatic") { options.partCount = nil }
                                        .controlSize(.small)
                                        .help("Let the book's length choose how many parts.")
                                }
                            }
                            .frame(maxWidth: 400, alignment: .leading)
                            if partRange.lowerBound > 1 {
                                Text("This book (\(Format.playTime(seconds: bookSeconds))) needs at least \(partRange.lowerBound) files: a part can be at most \(Format.playTime(seconds: longestPart)).")
                                    .font(.detail)
                                    .foregroundStyle(.secondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: 400, alignment: .leading)
                            }
                        }
                    }
                }
                LabeledContent("Files:", value: filesSummary)
            }
            .formStyle(.columns)
            HStack {
                HelpButton(topic: HelpTopic.sheet(.audiobookOptions))
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { doc.setAudiobookOptions(options); dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 620)
        .onAppear { options = doc.data.audiobookOptions }
        .sheet(isPresented: $showCustom) {
            AudioOptionsSheet(settings: $options.audio)
        }
    }

    /// What the chosen quality means for these files.
    private var qualityDetail: String {
        let files = doc.data.chapters.flatMap(\.files)
        if options.passesThrough(files) {
            return "Files are joined as they are, without re-encoding: \(AudioFile.formatLine(files))."
        }
        let r = options.audio.resolved(for: files)
        if options.audio.preset == .source {
            return files.isEmpty ? "Matches the files you add." : "Re-encoded to match the files: \(r.numbersSummary)."
        }
        return files.isEmpty ? "Made at \(r.numbersSummary)." : "Re-encoded to \(r.numbersSummary) (the files are \(AudioFile.formatLine(files)))."
    }

    /// What levelling does to this book.
    private var volumeDetail: String? {
        guard options.levels else { return nil }
        var line = "Every disc and file is brought to the same loudness, so the files are encoded again."
        let missing = doc.data.book.unmeasuredFiles.count
        if missing > 0 { line += " \(Format.counted(missing, "file")) will be measured first when the book is created." }
        return line
    }

    private var canJoin: Bool { options.audio.canJoinUnchanged(doc.data.chapters.flatMap(\.files)) }

    /// The menu's line for a quality: its bit rate and sample rate, and for Same as Source the
    /// numbers the book's files give.
    private func menuTitle(_ preset: QualityPreset) -> String {
        guard preset == .source else { return preset.menuTitle }
        let files = doc.data.chapters.flatMap(\.files)
        guard !files.isEmpty else { return preset.title }
        var source = options.audio
        source.applyPreset(.source)
        let r = source.resolved(for: files)
        return "\(preset.title) · \(r.dataRate / 1000) Kbps · \(AudioFile.kHz(r.sampleRate)) kHz"
    }

    /// The book's length in seconds, as the parts are planned from it.
    private var bookSeconds: Double { doc.data.chapters.reduce(0) { $0 + $1.duration } }

    /// The longest part every player can take at the chosen quality.
    private var longestPart: Double { options.maximumPartSeconds(for: doc.data.chapters) }

    /// The stops on the Parts slider: from the fewest parts players allow to as many as the book
    /// has room for at three hours each.
    private var partRange: ClosedRange<Int> {
        AudiobookOptions.fewestParts(seconds: bookSeconds, longest: longestPart)...AudiobookOptions.mostParts(seconds: bookSeconds, longest: longestPart)
    }

    /// How many parts the book is made into: the slider's count, or the automatic one.
    private var partsToMake: Int { options.partsToMake(seconds: bookSeconds, longest: longestPart) }

    /// What the automatic count would be for this book at this quality.
    private var automaticParts: Int {
        var automatic = options
        automatic.partCount = nil
        return automatic.partsToMake(seconds: bookSeconds, longest: longestPart)
    }

    /// Whether the count on the slider was chosen or follows the book's length.
    private var partCountNote: String {
        guard bookSeconds > 0 else { return "Add files to choose how many parts the book is made into." }
        if partRange.count == 1, partRange.lowerBound == 1 {
            return "A book under 6 hours stays one file: parts are at least 3 hours long."
        }
        if options.partCount != nil {
            return "Chosen for this book. Automatic would make \(automaticParts) \(automaticParts == 1 ? "file" : "files")."
        }
        return "Automatic, by the book's length: up to 14 hours makes one file, up to 25 two, 35 three, 50 four."
    }

    /// Why a part can't be longer than it is, and what that means for this book.
    private var longestPartNote: String {
        let rate = options.outputSampleRate(for: doc.data.chapters)
        let bits = options.outputBitRate(for: doc.data.chapters)
        let kbps = Int((bits / 1000).rounded())
        // Which limit holds: the sample count (sample rate) or 4 GB (bit rate).
        let bySize = AudiobookOptions.maximumPartSeconds(sampleRate: 1, bitRate: bits)
        let longestBytes = Int64(longestPart * bits / 8)
        var note = longestPart < bySize
            ? "At \(AudioFile.kHz(rate)) kHz a part can be at most \(Format.playTime(seconds: longestPart)), as many players count samples "
                + "in a 32-bit number; at \(kbps) Kbps that is about \(Format.bytes(longestBytes))."
            : "At \(kbps) Kbps a part can be at most \(Format.playTime(seconds: longestPart)), to stay under 4 GB."
        let fewest = partRange.lowerBound
        if fewest > 1 {
            note += " So this book (\(Format.playTime(seconds: bookSeconds))) needs at least \(fewest) files."
        }
        if rate > 32_000 {
            let longer = AudiobookOptions.maximumPartSeconds(sampleRate: 32_000, bitRate: 80_000)
            note += " A 32 kHz quality (Long Books) allows \(Format.playTime(seconds: longer))."
        }
        return note
    }

    /// The files the book will be made into, and how long they are.
    private var filesSummary: String {
        let parts = PartPlanner.plan(chapters: doc.data.chapters, options: options)
        guard let shortest = parts.map(\.duration).min(), let longest = parts.map(\.duration).max() else { return "0" }
        let size = Format.bytes(options.estimatedBytes(for: doc.data.chapters))
        var summary = parts.count == 1 ? "1, \(Format.playTime(seconds: longest)), about \(size)"
            : longest - shortest < 300 ? "\(parts.count), about \(Format.playTime(seconds: (shortest + longest) / 2)) each, about \(size) in all"
            : "\(parts.count), from \(Format.playTime(seconds: shortest)) to \(Format.playTime(seconds: longest)), about \(size) in all"
        let unit = options.partStyle == .betweenFiles ? "file" : "chapter"
        if options.partStyle.usesPartCount, parts.count < partsToMake {
            summary += " (there are only so many \(unit) ends to cut at; Equal Parts can make \(partsToMake))"
        } else if options.partStyle.usesPartCount, parts.count > partsToMake {
            summary += " (more than chosen: parts are cut where a \(unit) ends, and none can be longer than \(Format.playTime(seconds: longestPart)))"
        }
        return summary
    }

    private func choose(_ preset: QualityPreset) {
        if preset == .custom {
            showCustom = true
        } else {
            options.audio.applyPreset(preset)
        }
    }
}

/// Custom quality: data rate, channels and sample rate.
struct AudioOptionsSheet: View {
    @Binding var settings: AudioSettings
    @Environment(\.dismiss) private var dismiss
    @ViewState private var draft = AudioSettings()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Audio Options").font(.headline)
            Form {
                Picker("Data Rate:", selection: $draft.dataRate) {
                    ForEach(draft.encoder == .heAAC ? AudioSettings.heDataRatesKbps : AudioSettings.dataRatesKbps, id: \.self) {
                        Text("\($0) Kbps").tag($0 * 1000)
                    }
                }
                Picker("Channels:", selection: $draft.channels) {
                    Text("Stereo").tag(2)
                    Text("Mono").tag(1)
                }
                .pickerStyle(.radioGroup)
                Picker("Sample Rate:", selection: $draft.sampleRate) {
                    ForEach(AudioSettings.sampleRates, id: \.self) { Text("\(AudioFile.kHz($0)) kHz").tag($0) }
                }
            }
            .formStyle(.columns)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Use") {
                    draft.preset = .custom
                    draft.passthrough = false
                    settings = draft
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 300)
        .onAppear {
            draft = settings
            let rates = (draft.encoder == .heAAC ? AudioSettings.heDataRatesKbps : AudioSettings.dataRatesKbps).map { $0 * 1000 }
            if !rates.contains(draft.dataRate) { draft.dataRate = rates.min { abs($0 - draft.dataRate) < abs($1 - draft.dataRate) } ?? 64_000 }
            if !AudioSettings.sampleRates.contains(draft.sampleRate) { draft.sampleRate = 44_100 }
        }
    }
}

/// The Parts slider: it stops only at whole numbers, with a tick mark and its number under
/// each stop. AppKit's slider draws real tick marks and snaps to them, which SwiftUI's doesn't.
struct PartCountSlider: NSViewRepresentable {
    @Binding var value: Int
    var range: ClosedRange<Int>

    static let height: CGFloat = 44

    func makeNSView(context: Context) -> TickedSlider {
        let view = TickedSlider()
        view.slider.target = context.coordinator
        view.slider.action = #selector(Coordinator.moved(_:))
        return view
    }

    func updateNSView(_ view: TickedSlider, context: Context) {
        context.coordinator.parent = self
        view.show(range: range, value: value)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: TickedSlider, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 400, height: Self.height)
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject {
        var parent: PartCountSlider
        init(_ parent: PartCountSlider) { self.parent = parent }

        @objc func moved(_ sender: NSSlider) {
            let chosen = Int(sender.doubleValue.rounded())
            if chosen != parent.value { parent.value = chosen }
        }
    }
}

/// A slider with numbered tick marks under it.
final class TickedSlider: NSView {
    let slider = NSSlider(value: 1, minValue: 1, maxValue: 2, target: nil, action: nil)
    private var numbers: [NSTextField] = []
    private var range: ClosedRange<Int>?

    override init(frame: NSRect) {
        super.init(frame: frame)
        slider.tickMarkPosition = .below
        slider.allowsTickMarkValuesOnly = true
        slider.isContinuous = true
        slider.setAccessibilityLabel("Parts")
        addSubview(slider)
    }

    required init?(coder: NSCoder) { return nil }

    override var isFlipped: Bool { true }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: PartCountSlider.height) }

    /// Sets the stops (one per whole number in `range`) and the slider's position.
    func show(range: ClosedRange<Int>, value: Int) {
        if range != self.range {
            self.range = range
            slider.minValue = Double(range.lowerBound)
            slider.maxValue = Double(max(range.upperBound, range.lowerBound + 1))
            slider.numberOfTickMarks = max(range.count, 2)
            for label in numbers { label.removeFromSuperview() }
            numbers = range.map { n in
                let label = NSTextField(labelWithString: "\(n)")
                label.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
                label.textColor = .secondaryLabelColor
                label.alignment = .center
                addSubview(label)
                return label
            }
            needsLayout = true
        }
        slider.isEnabled = range.count > 1
        let clamped = min(max(value, range.lowerBound), range.upperBound)
        if Int(slider.doubleValue.rounded()) != clamped { slider.doubleValue = Double(clamped) }
        slider.setAccessibilityValueDescription("\(clamped) \(clamped == 1 ? "file" : "files")")
    }

    override func layout() {
        super.layout()
        slider.frame = NSRect(x: 0, y: 0, width: bounds.width, height: slider.intrinsicContentSize.height)
        // A long book has many stops: number every 2nd, 5th or 10th so the numbers never touch.
        let spacing = numbers.count > 1 ? tickMark(1).midX - tickMark(0).midX : .infinity
        let step = [1, 2, 5, 10, 20].first { CGFloat($0) * spacing >= 24 } ?? 50
        for (i, label) in numbers.enumerated() where i < slider.numberOfTickMarks {
            let tick = tickMark(i)
            let size = label.intrinsicContentSize
            label.frame = NSRect(x: tick.midX - size.width / 2 - 4, y: tick.maxY + 1, width: size.width + 8, height: size.height)
            label.isHidden = i % step != 0
        }
        needsDisplay = true
    }

    /// The | under each stop. The system's own tick marks are only small dots in this macOS
    /// version, too faint to show where the stops are.
    override func draw(_ dirtyRect: NSRect) {
        NSColor.tertiaryLabelColor.setFill()
        for i in 0..<min(numbers.count, slider.numberOfTickMarks) {
            backingAlignedRect(tickMark(i), options: .alignAllEdgesNearest).fill()
        }
    }

    /// Where stop `i`'s | goes: centred on the slider's own tick mark, just under the bar.
    private func tickMark(_ i: Int) -> NSRect {
        let tick = convert(slider.rectOfTickMark(at: i), from: slider)
        return NSRect(x: tick.midX - 0.5, y: tick.midY - 2, width: 1, height: 5)
    }
}
