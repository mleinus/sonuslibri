import SwiftUI
import UniformTypeIdentifiers
import AudiobookCore
import PlatformMac

/// Square drop area for cover or chapter art. Drag an image in (a scan, a photo), double-click
/// to choose one, paste one, or select it and press Delete to clear it. Large pictures are
/// scaled down as they are kept (PictureSize).
struct ArtworkWell: View {
    var image: NSImage?
    var placeholder: String
    var showsReflection = false
    var onChange: (Data?) -> Void
    /// Audio files, folders or playlists dropped here go to the book instead.
    var onOtherFiles: (([URL]) -> Void)? = nil
    /// Offered in the context menu: choosing among the covers the plugins find.
    var onChoose: (() -> Void)? = nil

    @ViewState private var targeted = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            well
            if showsReflection, let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .scaleEffect(x: 1, y: -1)
                    .frame(maxHeight: 50, alignment: .top)
                    .clipped()
                    .mask(LinearGradient(colors: [.black.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom))
                    .accessibilityHidden(true)
            }
        }
    }

    private var well: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Corner.large)
                .fill(Color(nsColor: .controlBackgroundColor))
            RoundedRectangle(cornerRadius: Corner.large)
                .strokeBorder(targeted || (focused && image != nil) ? Color.accentColor : Color(nsColor: .separatorColor),
                              style: StrokeStyle(lineWidth: targeted ? 2 : 1, dash: image == nil ? [5, 4] : []))
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .padding(4)
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "photo")
                        .font(.system(size: 26, weight: .light))
                    Text(placeholder)
                        .font(.caption)
                        .multilineTextAlignment(.center)
                }
                .foregroundStyle(.secondaryText)
                .padding(8)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .contentShape(Rectangle())
        .focusable()
        .focused($focused)
        .onKeyPress(.delete) { onChange(nil); return .handled }
        .onKeyPress(.deleteForward) { onChange(nil); return .handled }
        .onTapGesture(count: 2) { choose() }
        .onTapGesture { focused = true }
        .contextMenu {
            if let onChoose { Button("Choose Cover…") { onChoose() } }
            Button("Choose Image…") { choose() }
            Button("Paste") {
                if let data = NSPasteboard.general.data(forType: .tiff) ?? NSPasteboard.general.data(forType: .png) { onChange(data) }
            }
            Button("Delete", role: .destructive) { onChange(nil) }.disabled(image == nil)
        }
        .onDrop(of: [.image, .fileURL], isTargeted: $targeted) { providers in
            load(providers)
        }
        .help("Drag a picture here (a scan or a photo), double-click to choose a file, or right-click to paste one")
        // One element, said once: the words drawn in the empty well are its value, not a
        // second thing to stop on.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(image == nil ? "No cover. \(placeholder.replacingOccurrences(of: "\n", with: " "))" : "Cover")
        .accessibilityAddTraits(.isImage)
    }

    private func choose() { Self.choosePicture { onChange($0) } }

    /// Asks for a picture file; opened after the menu that asked for it has let go of the
    /// keyboard (see FolderPanel).
    static func choosePicture(_ chosen: @escaping (Data) -> Void) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.message = "Choose a picture: a scan, a photo or a downloaded cover"
        FolderPanel.present(panel) { url in
            if let data = try? Data(contentsOf: url), NSImage(data: data) != nil { chosen(data) }
        }
    }

    private func load(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            LibraryWindow.loadURLs(providers) { urls in
                if let url = urls.first, let data = try? Data(contentsOf: url), NSImage(data: data) != nil {
                    onChange(data)
                } else if let onOtherFiles, !AudioProbe.expand(urls).isEmpty {
                    onOtherFiles(urls)
                }
            }
            return true
        }
        provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
            guard let data else { return }
            DispatchQueue.main.async { onChange(data) }
        }
        return true
    }
}
