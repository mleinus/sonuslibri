import SwiftUI
import AudiobookCore
import AudiobookEngine

/// The services set up in Settings as small symbols in the toolbar: the colour says how each
/// is doing, and a click tells the rest. The shape changes with the colour, for eyes that
/// don't tell the colours apart.
struct ServiceIcons: View {
    let doc: LibraryDocument
    private var remote: RemoteCD { .shared }

    var body: some View {
        if let server = remote.standing {
            ServiceIcon(status: telling(server), symbol: "shippingbox") { await remote.look() }
        }
        ForEach(doc.services.statuses) { status in
            ServiceIcon(status: status, symbol: "book.closed") { await doc.services.check() }
        }
    }

    /// The server's standing, with what this Mac is doing for it just now.
    private func telling(_ server: ServiceStatus) -> ServiceStatus {
        guard server.standing == .up, let file = ServerSharing.shared.lent.first?.name else { return server }
        var server = server
        server.detail = "This Mac is listening to “\(file)” for it"
        return server
    }
}

private struct ServiceIcon: View {
    let status: ServiceStatus
    let symbol: String
    let check: () async -> Void
    @ViewState private var shown = false
    @ViewState private var checking = false
    @AppStorage("settingsTab") private var tab = "General"
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Button { shown.toggle() } label: {
            Label { Text(status.name) } icon: {
                Image(systemName: symbol)
                    .foregroundStyle(colour)
                    .overlay { if status.standing == .away { Slash().stroke(colour, style: StrokeStyle(lineWidth: 1.5, lineCap: .round)) } }
                    .overlay(alignment: .bottomTrailing) {
                        if status.standing == .trouble {
                            Image(systemName: "exclamationmark.circle.fill")
                                .font(.system(size: 9, weight: .bold))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, .red)
                                .offset(x: 4, y: 3)
                        }
                    }
            }
        }
        .help("\(status.name): \(status.said())")
        .accessibilityLabel(status.name)
        .accessibilityValue(status.said())
        .popover(isPresented: $shown, arrowEdge: .bottom) { details }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(status.name).font(.headline)
            Text(status.said()).foregroundStyle(colour)
            if !status.detail.isEmpty {
                Text(status.detail + ".").font(.callout).foregroundStyle(.secondaryText).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button(checking ? "Checking…" : "Check Now") {
                    checking = true
                    Task { await check(); checking = false }
                }
                .disabled(checking)
                Button("Settings…") { shown = false; tab = "Services"; openSettings() }
            }
            .controlSize(.small)
            .padding(.top, 6)
        }
        .padding(14)
        .frame(width: 270, alignment: .leading)
    }

    private var colour: Color {
        switch status.standing {
        case .up: .green
        case .trouble: .red
        case .away, .checking: .secondary
        }
    }

    /// A line across a symbol, as the system's crossed-out symbols have.
    private nonisolated struct Slash: Shape {
        func path(in rect: CGRect) -> Path {
            Path { $0.move(to: CGPoint(x: rect.minX, y: rect.minY)); $0.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY)) }
        }
    }
}
