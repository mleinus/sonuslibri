import SwiftUI
import AudiobookCore

/// A folder or file name pattern in Settings (#213). What is typed is kept when Return is
/// pressed or the field is left, and only when it can be used; otherwise what is wrong shows
/// under it and the kept pattern stays in use. Tags are added from a menu rather than typed.
struct NamePatternField: View {
    let title: String
    @Binding var pattern: String
    let standard: String
    let forFiles: Bool
    @ViewState private var draft = ""
    @ViewState private var problem: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack(spacing: 6) {
                TextField(title, text: $draft, prompt: Text(standard))
                    .focused($focused)
                    .onSubmit(keep)
                Menu {
                    ForEach(NamePattern.tags, id: \.tag) { tag in
                        Button(tag.name) {
                            draft += tag.tag
                            keep()
                        }
                    }
                    Divider()
                    Button("Use the Standard Names") {
                        draft = ""
                        keep()
                    }
                    .disabled(pattern.isEmpty)
                } label: {
                    Label("Add Tag", systemImage: "plus")
                }
                .labelStyle(.iconOnly)
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Add a tag to \(title.lowercased())")
            }
            if let problem {
                Text(problem)
                    .font(.caption)
                    .foregroundStyle(.problemText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { draft = pattern }
        .onChange(of: focused) { _, now in if !now { keep() } }
        .onChange(of: pattern) { _, now in if !focused { draft = now } }
    }

    private func keep() {
        let written = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        problem = NamePattern.problem(in: written, forFiles: forFiles)
        if problem == nil, written != pattern { pattern = written }
    }
}
