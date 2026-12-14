import SwiftUI
import AudiobookCore
import PlatformMac

struct MoreInfoSheet: View {
    let doc: LibraryDocument
    @Environment(\.dismiss) private var dismiss
    @ViewState private var m = Metadata()
    @ViewState private var hasDate = false
    /// The ISBNs as typed, read when OK is clicked (nil until the field is changed).
    @ViewState private var isbnText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("More Info").font(.headline)
            Form {
                TextField("Narrated by:", text: $m.narratedBy)
                HStack {
                    Toggle("Date:", isOn: $hasDate)
                    DatePicker("", selection: Binding(get: { m.date ?? Date() }, set: { m.date = $0 }),
                               displayedComponents: .date)
                        .labelsHidden()
                        .accessibilityLabel("Date")
                        .disabled(!hasDate)
                }
                TextField("Copyright:", text: $m.copyright)
                TextField("ISBN:", text: Binding(get: { isbnText ?? m.isbnList.joined(separator: ", ") }, set: { isbnText = $0 }),
                          prompt: Text("From the back of the box"))
                    .help("The edition's ISBNs, separated by commas: Choose Cover finds covers by them. They aren't written to the audiobook.")
                LabeledContent("Description:") {
                    TextEditor(text: $m.description)
                        .frame(height: 96)
                        .scrollContentBackground(.hidden)
                        .padding(4)
                        .background(Color(nsColor: .textBackgroundColor), in: .rect(cornerRadius: Corner.small))
                        .overlay(RoundedRectangle(cornerRadius: Corner.small).strokeBorder(.separator))
                }
                if m.description.count > 255 {
                    Text("Books and Music show only the first 255 characters in their Description column; the full text is saved as the long description.")
                        .font(.caption)
                        .foregroundStyle(.secondaryText)
                }
                TextField("Comments:", text: $m.comments)
                LabeledContent("Lyrics:") {
                    TextEditor(text: $m.lyrics)
                        .frame(height: 96)
                        .scrollContentBackground(.hidden)
                        .padding(4)
                        .background(Color(nsColor: .textBackgroundColor), in: .rect(cornerRadius: Corner.small))
                        .overlay(RoundedRectangle(cornerRadius: Corner.small).strokeBorder(.separator))
                }
                TextField("Encoded by:", text: $m.encodedBy)
                TextField("Encoded with:", text: $m.encodedWith)
            }
            .formStyle(.columns)
            HStack {
                HelpButton(topic: HelpTopic.sheet(.moreInfo))
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    var updated = m
                    if !hasDate { updated.date = nil }
                    if let isbnText { updated.isbnList = isbnText.split(whereSeparator: { ",;\n".contains($0) }).map(String.init) }
                    doc.setMetadata { $0 = updated }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 540)
        .onAppear {
            m = doc.data.metadata
            hasDate = m.date != nil
        }
    }
}
