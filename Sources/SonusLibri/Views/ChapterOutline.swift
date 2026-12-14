import SwiftUI
import AppKit
import AudiobookCore
import PlatformMac

/// Books' audio in an outline with Name and Length columns: chapters and their files, under a
/// row per book when several are shown or a book has CDs in it. Chapters
/// imported from a CD set are grouped under a row per disc (Book → Disc → Track); selecting
/// or dragging a disc row works on its tracks. Supports multiple selection
/// (within one book, which becomes the selected book), double-click renaming, dragging books,
/// chapters and files to reorder or move them between books and chapters, and dropping audio
/// from the Finder onto a book or, between books, as new books.
struct ChapterOutline: NSViewRepresentable {
    let doc: LibraryDocument
    /// Only this book (opened from the library), its discs, chapters and files as the top rows.
    var onlyBook: UUID? = nil

    func makeCoordinator() -> Coordinator { Coordinator(doc: doc) }

    func makeNSView(context: Context) -> NSScrollView {
        let outline = KeyOutlineView()
        outline.coordinator = context.coordinator
        outline.headerView = NSTableHeaderView()
        // No stripes: under a short book they run on down the pane like rows still loading.
        outline.usesAlternatingRowBackgroundColors = false
        outline.allowsMultipleSelection = true
        outline.style = .inset
        outline.rowSizeStyle = .default
        outline.autosaveExpandedItems = false
        outline.indentationPerLevel = 18

        let name = NSTableColumn(identifier: .init("name"))
        name.title = "Name"
        name.minWidth = 160
        name.resizingMask = .autoresizingMask
        let length = NSTableColumn(identifier: .init("length"))
        length.title = "Length"
        length.width = 90
        length.minWidth = 70
        length.maxWidth = 140
        outline.addTableColumn(name)
        outline.addTableColumn(length)
        outline.outlineTableColumn = name
        outline.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle

        outline.dataSource = context.coordinator
        outline.delegate = context.coordinator
        outline.registerForDraggedTypes([Coordinator.internalType, .fileURL])
        outline.setDraggingSourceOperationMask([.move], forLocal: true)
        outline.setDraggingSourceOperationMask([.copy], forLocal: false)
        outline.target = context.coordinator
        outline.doubleAction = #selector(Coordinator.doubleClicked(_:))

        let scroll = NSScrollView()
        scroll.documentView = outline
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        context.coordinator.outline = outline
        return scroll
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        context.coordinator.doc = doc
        if let onlyBook {
            context.coordinator.reload(books: doc.data.books.filter { $0.id == onlyBook }, showsBooks: false, selection: doc.selection)
            return
        }
        let hasDiscs = doc.data.books.contains { $0.chapters.contains { $0.disc != nil } }
        context.coordinator.reload(books: doc.data.books, showsBooks: doc.data.hasManyBooks || hasDiscs, selection: doc.selection)
    }

    final class KeyOutlineView: NSOutlineView {
        weak var coordinator: Coordinator?
        override func keyDown(with event: NSEvent) {
            if event.keyCode == 51 || event.keyCode == 117 { // delete / forward delete
                MainActor.assumeIsolated { coordinator?.doc.requestRemove = !(coordinator?.doc.selection.isEmpty ?? true) }
            } else {
                super.keyDown(with: event)
            }
        }
    }

    /// Reference wrappers so NSOutlineView can track items by identity across reloads.
    final class BookItem: NSObject { var id: UUID; init(_ id: UUID) { self.id = id } }
    final class ChapterItem: NSObject { var id: UUID; init(_ id: UUID) { self.id = id } }
    final class FileItem: NSObject { var id: UUID; var chapter: UUID; init(_ id: UUID, _ chapter: UUID) { self.id = id; self.chapter = chapter } }
    /// One disc of a CD set: a run of a book's chapters that came from the same disc. Not
    /// stored; it is worked out from the chapters' disc numbers on each reload.
    final class DiscItem: NSObject {
        let key: String, book: UUID, disc: Int
        var chapters: [UUID] = []
        init(key: String, book: UUID, disc: Int) { self.key = key; self.book = book; self.disc = disc }
    }

    @MainActor
    final class Coordinator: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate, NSTextFieldDelegate {
        static let internalType = NSPasteboard.PasteboardType("local.sonuslibri.rows")
        var doc: LibraryDocument
        weak var outline: NSOutlineView?
        private var books: [Book] = []
        private var showsBooks = false
        private var bookItems: [UUID: BookItem] = [:]
        private var chapterItems: [UUID: ChapterItem] = [:]
        private var fileItems: [UUID: FileItem] = [:]
        private var discItems: [String: DiscItem] = [:]
        /// Each book's rows under it: its chapters, with CD chapters gathered in disc rows.
        private var layout: [UUID: [AnyObject]] = [:]
        private var syncingSelection = false

        init(doc: LibraryDocument) { self.doc = doc }

        /// With one book shown without a book row, its rows are the top rows, as before books.
        private var rootChildren: [AnyObject] { books.first.flatMap { layout[$0.id] } ?? [] }

        /// Groups each book's consecutive chapters from the same disc into a disc row. A disc
        /// whose chapters were dragged apart shows as two rows, so the list always follows
        /// the book's real order.
        private func buildLayout() {
            var fresh: [String: DiscItem] = [:]
            layout = [:]
            for b in books {
                var children: [AnyObject] = []
                var runs: [Int: Int] = [:]
                var current: DiscItem?
                for ch in b.chapters {
                    guard let disc = ch.disc else {
                        current = nil
                        children.append(chapterItem(ch.id))
                        continue
                    }
                    if let current, current.disc == disc { current.chapters.append(ch.id); continue }
                    let run = runs[disc, default: 0]
                    runs[disc] = run + 1
                    let key = "\(b.id.uuidString)/\(disc)/\(run)"
                    let item = discItems[key] ?? DiscItem(key: key, book: b.id, disc: disc)
                    item.chapters = [ch.id]
                    fresh[key] = item
                    children.append(item)
                    current = item
                }
                layout[b.id] = children
            }
            discItems = fresh
        }

        func reload(books newBooks: [Book], showsBooks newShowsBooks: Bool, selection: Set<UUID>) {
            guard let outline else { return }
            if newBooks != books || newShowsBooks != showsBooks {
                let isFirstLoad = books.allSatisfy { $0.chapters.isEmpty }
                let modeChanged = newShowsBooks != showsBooks
                let previousBooks = Set(books.map(\.id))
                let previousChapters = Set(books.flatMap { $0.chapters.map(\.id) })
                let previousDiscs = Set(discItems.keys)
                books = newBooks
                showsBooks = newShowsBooks
                let bookIDs = Set(newBooks.map(\.id)), chapterIDs = Set(newBooks.flatMap { $0.chapters.map(\.id) })
                bookItems = bookItems.filter { bookIDs.contains($0.key) }
                chapterItems = chapterItems.filter { chapterIDs.contains($0.key) }
                buildLayout()
                outline.reloadData()
                if showsBooks {
                    for b in newBooks where isFirstLoad || modeChanged || !previousBooks.contains(b.id) {
                        outline.expandItem(bookItem(b.id))
                    }
                }
                for b in newBooks {
                    for case let d as DiscItem in layout[b.id] ?? [] where isFirstLoad || modeChanged || !previousDiscs.contains(d.key) {
                        outline.expandItem(d)
                    }
                }
                for b in newBooks {
                    for ch in b.chapters where ch.files.count > 1 && (isFirstLoad || !previousChapters.contains(ch.id)) {
                        outline.expandItem(chapterItem(ch.id))
                    }
                }
            }
            syncingSelection = true
            var rows = IndexSet()
            for id in selection {
                let item: Any? = bookItems[id] ?? chapterItems[id] ?? fileItems[id]
                let row = outline.row(forItem: item)
                if row >= 0 { rows.insert(row) }
            }
            // A disc row shows as selected while all its tracks are.
            for d in discItems.values where !d.chapters.isEmpty && d.chapters.allSatisfy(selection.contains) {
                let row = outline.row(forItem: d)
                if row >= 0 { rows.insert(row) }
            }
            if rows != outline.selectedRowIndexes {
                outline.selectRowIndexes(rows, byExtendingSelection: false)
                // A disc opened from the library (or tracks just ripped) comes into view.
                if let first = rows.first { outline.scrollRowToVisible(first) }
            }
            syncingSelection = false
        }

        private func bookItem(_ id: UUID) -> BookItem {
            if let item = bookItems[id] { return item }
            let item = BookItem(id); bookItems[id] = item; return item
        }

        private func chapterItem(_ id: UUID) -> ChapterItem {
            if let item = chapterItems[id] { return item }
            let item = ChapterItem(id); chapterItems[id] = item; return item
        }

        private func fileItem(_ id: UUID, _ chapter: UUID) -> FileItem {
            if let item = fileItems[id], item.chapter == chapter { return item }
            let item = FileItem(id, chapter); fileItems[id] = item; return item
        }

        private func book(_ id: UUID) -> Book? { books.first { $0.id == id } }
        private func chapter(_ id: UUID) -> Chapter? {
            for b in books { if let ch = b.chapters.first(where: { $0.id == id }) { return ch } }
            return nil
        }
        private func bookIndex(ofChapter id: UUID) -> Int? { books.firstIndex { $0.chapters.contains { $0.id == id } } }

        /// The book a row belongs to.
        private func bookIndex(of item: Any?) -> Int? {
            if let b = item as? BookItem { return books.firstIndex { $0.id == b.id } }
            if let d = item as? DiscItem { return books.firstIndex { $0.id == d.book } }
            if let c = item as? ChapterItem { return bookIndex(ofChapter: c.id) }
            if let f = item as? FileItem { return bookIndex(ofChapter: f.chapter) }
            return nil
        }

        private func id(of item: Any?) -> UUID? {
            (item as? BookItem)?.id ?? (item as? ChapterItem)?.id ?? (item as? FileItem)?.id
        }

        // MARK: Data source

        func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
            if item == nil { return showsBooks ? books.count : rootChildren.count }
            if let b = item as? BookItem { return layout[b.id]?.count ?? 0 }
            if let d = item as? DiscItem { return d.chapters.count }
            if let c = item as? ChapterItem { return chapter(c.id)?.files.count ?? 0 }
            return 0
        }

        func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
            if let b = item as? BookItem, let children = layout[b.id] { return children[index] }
            if let d = item as? DiscItem { return chapterItem(d.chapters[index]) }
            if let c = item as? ChapterItem, let ch = chapter(c.id) { return fileItem(ch.files[index].id, ch.id) }
            return showsBooks ? bookItem(books[index].id) : rootChildren[index]
        }

        func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
            item is BookItem || item is DiscItem || item is ChapterItem
        }

        // MARK: Cells

        func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
            let isName = tableColumn?.identifier.rawValue == "name"
            let id = NSUserInterfaceItemIdentifier(isName ? "nameCell" : "lengthCell")
            let cell = (outlineView.makeView(withIdentifier: id, owner: self) as? NSTableCellView) ?? makeCell(id, withImage: isName)
            var text = "", length = 0.0, symbol = "bookmark.fill"
            var editable = false, isBook = false, isDisc = false
            var tint: NSColor = item is FileItem ? .secondaryLabelColor : .controlAccentColor
            var tip: String?
            if let b = item as? BookItem, let bk = book(b.id) {
                text = bk.listTitle; length = bk.duration; symbol = "book.closed.fill"; isBook = true
                if bk.chapters.isEmpty { text += " (drop files here)" }
            } else if let d = item as? DiscItem {
                text = CDRip.discName(d.disc, of: book(d.book)?.discCount); symbol = "opticaldisc"; isDisc = true
                length = d.chapters.compactMap { chapter($0)?.duration }.reduce(0, +)
                // The disc's traffic light: how its rip checks went.
                if let check = book(d.book)?.check(ofDisc: d.disc) {
                    symbol = "opticaldisc.fill"
                    tint = check.level.color
                    tip = check.summary
                }
            } else if let c = item as? ChapterItem, let ch = chapter(c.id) {
                text = ch.name; length = ch.duration; editable = true
                symbol = ch.artName != nil ? "photo.on.rectangle" : "bookmark.fill"
            } else if let f = item as? FileItem, let ch = chapter(f.chapter), let file = ch.files.first(where: { $0.id == f.id }) {
                text = file.name; length = file.duration; symbol = "doc.richtext"; editable = true
            }
            let size = NSFont.systemFontSize
            if isName {
                cell.textField?.stringValue = text
                cell.textField?.isEditable = editable
                cell.textField?.delegate = self
                cell.textField?.font = .systemFont(ofSize: size, weight: isBook ? .bold : isDisc ? .semibold : .regular)
                cell.imageView?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
                cell.imageView?.contentTintColor = tint
                cell.toolTip = tip
            } else {
                cell.textField?.stringValue = Format.clock(length)
                cell.textField?.font = .monospacedDigitSystemFont(ofSize: size, weight: isBook || isDisc ? .semibold : .regular)
            }
            return cell
        }

        private func makeCell(_ id: NSUserInterfaceItemIdentifier, withImage: Bool) -> NSTableCellView {
            let cell = NSTableCellView()
            cell.identifier = id
            let field = NSTextField(labelWithString: "")
            field.lineBreakMode = .byTruncatingTail
            field.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(field)
            cell.textField = field
            if withImage {
                let image = NSImageView()
                image.translatesAutoresizingMaskIntoConstraints = false
                cell.addSubview(image)
                cell.imageView = image
                NSLayoutConstraint.activate([
                    image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                    image.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                    image.widthAnchor.constraint(equalToConstant: 16),
                    field.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 6),
                    field.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
                    field.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
                ])
            } else {
                field.alignment = .right
                field.textColor = .secondaryLabelColor
                NSLayoutConstraint.activate([
                    field.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                    field.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
                    field.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
                ])
            }
            return cell
        }

        /// Keeps the selection inside one book (the one clicked, else the first selected) and
        /// makes that book the selected one.
        func outlineViewSelectionDidChange(_ notification: Notification) {
            guard !syncingSelection, let outline else { return }
            let rows = outline.selectedRowIndexes
            guard !rows.isEmpty else {
                if !doc.selection.isEmpty { doc.selection = [] }
                return
            }
            let anchorRow = rows.contains(outline.clickedRow) ? outline.clickedRow : rows.first ?? 0
            let bookIndex = bookIndex(of: outline.item(atRow: anchorRow)) ?? 0
            var ids = Set<UUID>(), kept = IndexSet()
            for row in rows {
                let item = outline.item(atRow: row)
                guard (self.bookIndex(of: item) ?? 0) == bookIndex else { continue }
                if let d = item as? DiscItem {
                    // A disc row stands for its tracks, unless some of them are picked one by one.
                    let picked = d.chapters.contains { id in
                        chapterItems[id].map { outline.row(forItem: $0) }.map { $0 >= 0 && rows.contains($0) } ?? false
                    }
                    if !picked { ids.formUnion(d.chapters) }
                    kept.insert(row)
                } else if let id = id(of: item) {
                    ids.insert(id); kept.insert(row)
                }
            }
            if kept != rows {
                syncingSelection = true
                outline.selectRowIndexes(kept, byExtendingSelection: false)
                syncingSelection = false
            }
            if showsBooks { doc.selectBook(bookIndex) }
            if ids != doc.selection { doc.selection = ids }
        }

        @objc func doubleClicked(_ sender: NSOutlineView) {
            let row = sender.clickedRow
            guard row >= 0 else { return }
            if let b = sender.item(atRow: row) as? BookItem {
                // A book's name comes from its details, edited in the side panel.
                if let i = books.firstIndex(where: { $0.id == b.id }) { doc.selectBook(i) }
                doc.showBookPanel = true
                return
            }
            if let d = sender.item(atRow: row) as? DiscItem {
                if sender.isItemExpanded(d) { sender.collapseItem(d) } else { sender.expandItem(d) }
                return
            }
            guard let cell = sender.view(atColumn: 0, row: row, makeIfNecessary: false) as? NSTableCellView else { return }
            sender.window?.makeFirstResponder(cell.textField)
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            guard let field = obj.object as? NSTextField, let outline else { return }
            let row = outline.row(for: field)
            guard row >= 0 else { return }
            let name = field.stringValue.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { reloadRow(row); return }
            if let c = outline.item(atRow: row) as? ChapterItem { doc.renameChapter(c.id, to: name) }
            if let f = outline.item(atRow: row) as? FileItem { doc.renameFile(f.id, to: name) }
            // Return/Tab moves on to edit the next chapter's name.
            if let movement = obj.userInfo?["NSTextMovement"] as? Int,
               movement == NSTextMovement.return.rawValue || movement == NSTextMovement.tab.rawValue {
                var next = row + 1
                while next < outline.numberOfRows, outline.item(atRow: next) is BookItem || outline.item(atRow: next) is DiscItem {
                    next += 1
                }
                if next < outline.numberOfRows {
                    DispatchQueue.main.async {
                        outline.selectRowIndexes([next], byExtendingSelection: false)
                        if let cell = outline.view(atColumn: 0, row: next, makeIfNecessary: true) as? NSTableCellView {
                            outline.window?.makeFirstResponder(cell.textField)
                        }
                    }
                }
            }
        }

        private func reloadRow(_ row: Int) {
            outline?.reloadData(forRowIndexes: [row], columnIndexes: [0])
        }

        // MARK: Drag and drop

        func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> NSPasteboardWriting? {
            let pb = NSPasteboardItem()
            if let b = item as? BookItem { pb.setString("b:" + b.id.uuidString, forType: Self.internalType) }
            if let d = item as? DiscItem { pb.setString("d:" + d.chapters.map(\.uuidString).joined(separator: ","), forType: Self.internalType) }
            if let c = item as? ChapterItem { pb.setString("c:" + c.id.uuidString, forType: Self.internalType) }
            if let f = item as? FileItem { pb.setString("f:" + f.id.uuidString, forType: Self.internalType) }
            return pb
        }

        /// The book and chapter position a drop at `index` among `item`'s rows stands for. Rows
        /// and chapters differ once disc rows gather chapters, so positions are counted in
        /// chapters. A nil position means the book's end; a drop onto a disc row goes after
        /// its last track.
        private func chapterPlace(_ item: Any?, _ index: Int) -> (book: UUID, at: Int?)? {
            if let d = item as? DiscItem, let bk = book(d.book) {
                let first = bk.chapters.firstIndex { $0.id == d.chapters.first } ?? bk.chapters.count
                return (bk.id, first + (index < 0 ? d.chapters.count : min(index, d.chapters.count)))
            }
            guard let bookID = (item as? BookItem)?.id ?? (showsBooks ? nil : books.first?.id) else { return nil }
            guard index >= 0 else { return (bookID, nil) }
            let before = (layout[bookID] ?? []).prefix(index).reduce(0) { $0 + (($1 as? DiscItem)?.chapters.count ?? 1) }
            return (bookID, before)
        }

        /// Retargets a drop on a chapter or file to just after that chapter, among its rows.
        private func dropAfterChapter(_ outlineView: NSOutlineView, _ chapterID: UUID) -> Bool {
            if let d = discItems.values.first(where: { $0.chapters.contains(chapterID) }),
               let i = d.chapters.firstIndex(of: chapterID) {
                outlineView.setDropItem(d, dropChildIndex: i + 1)
                return true
            }
            guard let b = bookIndex(ofChapter: chapterID),
                  let i = layout[books[b].id]?.firstIndex(where: { ($0 as? ChapterItem)?.id == chapterID }) else { return false }
            outlineView.setDropItem(showsBooks ? bookItem(books[b].id) : nil, dropChildIndex: i + 1)
            return true
        }

        func outlineView(_ outlineView: NSOutlineView, validateDrop info: NSDraggingInfo,
                         proposedItem item: Any?, proposedChildIndex index: Int) -> NSDragOperation {
            let refs = internalRefs(info)
            if refs.isEmpty {
                // Finder drop: onto a book or disc, after a chapter, or (between books) as new books.
                guard info.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: nil) else { return [] }
                if let c = item as? ChapterItem { return dropAfterChapter(outlineView, c.id) ? .copy : [] }
                if let f = item as? FileItem { return dropAfterChapter(outlineView, f.chapter) ? .copy : [] }
                return .copy
            }
            if refs.contains(where: { $0.hasPrefix("b:") }) {
                // Books only move between books.
                guard showsBooks else { return [] }
                let bookID = (item as? BookItem)?.id ?? (item as? DiscItem)?.book
                if let bookID, let i = books.firstIndex(where: { $0.id == bookID }) {
                    outlineView.setDropItem(nil, dropChildIndex: i + 1)
                    return .move
                }
                return item == nil && index != NSOutlineViewDropOnItemIndex ? .move : []
            }
            if refs.contains(where: { $0.hasPrefix("c:") }) {
                // Chapters go into a book: on it or a disc (at its end) or between chapters.
                if let c = item as? ChapterItem { return dropAfterChapter(outlineView, c.id) ? .move : [] }
                if let f = item as? FileItem { return dropAfterChapter(outlineView, f.chapter) ? .move : [] }
                if item is BookItem || item is DiscItem { return .move }
                return !showsBooks && index != NSOutlineViewDropOnItemIndex ? .move : []
            }
            // Files go into a chapter (on it or between its files), or become a new chapter
            // between chapters.
            if item is ChapterItem { return .move }
            if let f = item as? FileItem, let ch = chapter(f.chapter), let fi = ch.files.firstIndex(where: { $0.id == f.id }) {
                outlineView.setDropItem(chapterItem(f.chapter), dropChildIndex: fi + 1)
                return .move
            }
            if item is BookItem || item is DiscItem { return .move }
            return !showsBooks && item == nil && index != NSOutlineViewDropOnItemIndex ? .move : []
        }

        func outlineView(_ outlineView: NSOutlineView, acceptDrop info: NSDraggingInfo, item: Any?, childIndex index: Int) -> Bool {
            let refs = internalRefs(info)
            let position = index < 0 ? nil : index
            if refs.isEmpty {
                let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] ?? []
                guard !urls.isEmpty else { return false }
                if item is BookItem || item is DiscItem, let place = chapterPlace(item, index) {
                    doc.addFiles(urls, at: place.at, into: .book(place.book))
                } else if showsBooks && books.count > 1 {
                    doc.addFiles(urls, into: .newBooks)
                } else if showsBooks, let only = books.first {
                    // One book shown with its discs: the space around it still belongs to it.
                    doc.addFiles(urls, into: .book(only.id))
                } else {
                    doc.addFiles(urls, at: chapterPlace(nil, index)?.at)
                }
                return true
            }
            if refs.contains(where: { $0.hasPrefix("b:") }) {
                let bookIDs = refs.compactMap { $0.hasPrefix("b:") ? UUID(uuidString: String($0.dropFirst(2))) : nil }
                doc.moveBooks(bookIDs, to: position ?? books.count)
                return true
            }
            if refs.contains(where: { $0.hasPrefix("c:") }) {
                guard let place = chapterPlace(item, index) else { return false }
                let chapterIDs = refs.compactMap { $0.hasPrefix("c:") ? UUID(uuidString: String($0.dropFirst(2))) : nil }
                doc.moveChapters(chapterIDs, toBook: place.book, at: place.at)
                return true
            }
            let ids = refs.compactMap { UUID(uuidString: String($0.dropFirst(2))) }
            if let c = item as? ChapterItem {
                doc.moveFiles(ids, toChapter: c.id, at: position)
                return true
            }
            if let place = chapterPlace(item, index) {
                doc.moveFilesToNewChapter(ids, inBook: place.book, at: place.at)
                return true
            }
            return false
        }

        /// The dragged rows; a disc row counts as its chapters.
        private func internalRefs(_ info: NSDraggingInfo) -> [String] {
            (info.draggingPasteboard.pasteboardItems ?? []).compactMap { $0.string(forType: Self.internalType) }
                .flatMap { ref -> [String] in
                    guard ref.hasPrefix("d:") else { return [ref] }
                    return ref.dropFirst(2).split(separator: ",").map { "c:" + $0 }
                }
        }
    }
}
