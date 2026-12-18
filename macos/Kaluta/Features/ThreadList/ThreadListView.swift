import AppKit
import SwiftUI

/// The thread list, backed by `NSTableView` (spec §13 rule 2): fixed row
/// height, view reuse, and incremental inserts when a page is appended.
/// SwiftUI `List` re-diffs and re-lays-out on every change and cannot hold
/// 120 fps over tens of thousands of rows.
struct ThreadListView: NSViewRepresentable {
    @Environment(AppModel.self) private var model

    func makeCoordinator() -> Coordinator {
        Coordinator(model: model)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let table = ThreadTableView()
        table.model = model
        table.headerView = nil
        table.style = .inset
        // Headings scroll with their rows: a floating one is see-through
        // and the row under it reads through it (oagc-0y3a.12).
        table.floatsGroupRows = false
        table.rowHeight = ThreadRowView.Style.line.height
        table.usesAutomaticRowHeights = false
        table.intercellSpacing = NSSize(width: 0, height: 0)
        table.allowsMultipleSelection = true
        table.allowsEmptySelection = true
        table.backgroundColor = .clear
        let column = NSTableColumn(identifier: ThreadRowView.identifier)
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        table.target = context.coordinator
        table.doubleAction = #selector(Coordinator.openClicked(_:))
        // One window: a plain click opens the conversation in place.
        table.action = #selector(Coordinator.clicked(_:))
        table.setAccessibilityLabel("Threads")
        model.focus.register(table, as: .list)

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        context.coordinator.table = table
        // One window: the row follows the column's width (one line, or
        // two when it is narrow).
        scroll.contentView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(context.coordinator, selector: #selector(Coordinator.widthChanged(_:)),
                                               name: NSView.frameDidChangeNotification, object: scroll.contentView)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let store = model.threads
        context.coordinator.restyle()
        context.coordinator.retheme(model.theme)
        context.coordinator.rescale(model.textScale)
        context.coordinator.update(rows: model.displayRows, sections: model.groupSections, needs: model.rowNeeds,
                                   generation: store.generation,
                                   selected: model.selectedThreadIDs.union(model.selectedThreadID.map { [$0] } ?? []))
        // Tab from the sidebar: the keyboard comes here, on the first
        // message when none is selected (as clicking it would; it is shown
        // and, after a moment, marked read), else on the one selected.
        if context.coordinator.focusRequests != model.threadListFocusRequests {
            context.coordinator.focusRequests = model.threadListFocusRequests
            if let table = context.coordinator.table {
                DispatchQueue.main.async {
                    table.window?.makeFirstResponder(table)
                    if table.selectedRow < 0, table.numberOfRows > 0 {
                        table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
                        table.scrollRowToVisible(0)
                    }
                }
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        private let model: AppModel
        private var rows: [ThreadRow] = []
        private var needs: [String: ListGroup] = [:]
        private var generation = -1
        private var applyingSelection = false
        weak var table: NSTableView?
        var focusRequests: Int
        private(set) var style = ThreadRowView.Style.line

        private var theme = Theme.current
        private var scale = TextScale.current

        /// The look changed in Settings: rows take their fonts and rules
        /// from the tokens when they are made, so they are made again.
        /// ⌘+ or ⌘−: rows and headings are redrawn at the new size,
        /// keeping the selection.
        func rescale(_ new: CGFloat) {
            guard new != scale, let table else { return }
            scale = new
            let width = table.enclosingScrollView?.contentView.bounds.width ?? table.bounds.width
            style = ThreadRowView.Style.fitting(width: width)
            let selected = table.selectedRowIndexes
            applyingSelection = true
            table.rowHeight = style.height
            table.reloadData()
            table.selectRowIndexes(selected, byExtendingSelection: false)
            applyingSelection = false
            if let first = selected.first { table.scrollRowToVisible(first) }
        }

        func retheme(_ new: Theme) {
            guard new != theme else { return }
            theme = new
            table?.reloadData()
        }

        /// The column's width changed: rows take the layout that fits,
        /// keeping the selection.
        func restyle() {
            guard let table else { return }
            let width = table.enclosingScrollView?.contentView.bounds.width ?? table.bounds.width
            let fitting = ThreadRowView.Style.fitting(width: width)
            guard fitting != style else { return }
            style = fitting
            let selected = table.selectedRowIndexes
            applyingSelection = true
            table.rowHeight = fitting.height
            table.reloadData()
            table.selectRowIndexes(selected, byExtendingSelection: false)
            applyingSelection = false
            if let first = selected.first { table.scrollRowToVisible(first) }
        }

        @objc func widthChanged(_ note: Notification) { restyle() }

        init(model: AppModel) {
            self.model = model
            focusRequests = model.threadListFocusRequests
        }

        /// Grouped: the table's rows are headings and conversations. Each
        /// entry is a heading (nil) or an index into `rows`.
        private var layout: [Int?]?
        private var sections: [ListGroup.Section] = []

        /// The conversation at a table row; nil on a heading.
        func index(at tableRow: Int) -> Int? {
            guard let layout else { return rows.indices.contains(tableRow) ? tableRow : nil }
            return layout.indices.contains(tableRow) ? layout[tableRow] : nil
        }

        private func tableRow(of index: Int) -> Int {
            layout?.firstIndex(of: index) ?? index
        }

        private func heading(at tableRow: Int) -> ListGroup.Section? {
            guard let layout, layout.indices.contains(tableRow), layout[tableRow] == nil else { return nil }
            return sections[layout[..<tableRow].filter { $0 == nil }.count]
        }

        static func layout(for sections: [ListGroup.Section]) -> [Int?]? {
            guard !sections.isEmpty else { return nil }
            var out: [Int?] = []
            var next = 0
            for section in sections {
                out.append(nil)
                out += (next..<next + section.count).map { Optional($0) }
                next += section.count
            }
            return out
        }

        func update(rows newRows: [ThreadRow], sections newSections: [ListGroup.Section] = [],
                    needs newNeeds: [String: ListGroup] = [:], generation newGeneration: Int, selected: Set<String>) {
            guard let table else { return }
            // Kaluta's reading of the rows arrived or changed: their tags.
            if newNeeds != needs {
                needs = newNeeds
                if newSections == sections, newSections.isEmpty, newGeneration == generation, newRows == rows {
                    table.reloadData()
                }
            }
            if newSections != sections || !newSections.isEmpty {
                // Grouped, or just ungrouped: no incremental inserts.
                let changed = newSections != sections || newRows != rows || newGeneration != generation
                generation = newGeneration
                rows = newRows
                sections = newSections
                layout = Self.layout(for: newSections)
                if changed { table.reloadData() }
            } else if newGeneration != generation {
                generation = newGeneration
                rows = newRows
                table.reloadData()
            } else if newRows.count > rows.count, newRows.starts(with: rows, by: { $0.id == $1.id }) {
                let added = IndexSet(integersIn: rows.count..<newRows.count)
                rows = newRows
                table.insertRows(at: added, withAnimation: [])
            } else if newRows != rows {
                rows = newRows
                table.reloadData()
            }
            select(selected)
        }

        /// Make the table's selection match the model's, by thread id.
        private func select(_ ids: Set<String>) {
            guard let table else { return }
            let target = IndexSet(rows.indices.filter { ids.contains(rows[$0].id) }.map(tableRow(of:)))
            guard target != table.selectedRowIndexes else { return }
            applyingSelection = true
            table.selectRowIndexes(target, byExtendingSelection: false)
            if let first = target.first, target.count == 1 { table.scrollRowToVisible(first) }
            applyingSelection = false
        }

        /// A plain click on a row opens it in the list's place (a draft in
        /// a composer).
        @objc func clicked(_ sender: NSTableView) {
            guard let row = index(at: sender.clickedRow), sender.selectedRowIndexes.count == 1,
                  NSApp.currentEvent?.modifierFlags.intersection([.command, .shift, .control]).isEmpty ?? true else { return }
            model.openThreads([rows[row].id])
        }

        @objc func openClicked(_ sender: NSTableView) {
            guard let row = index(at: sender.clickedRow) else { return }
            model.openThreads([rows[row].id])
        }

        func numberOfRows(in tableView: NSTableView) -> Int {
            layout?.count ?? rows.count
        }

        func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool { heading(at: row) != nil }

        func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { index(at: row) != nil }

        func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
            heading(at: row) == nil ? style.height : GroupHeadingView.height
        }

        /// Rows drag out as thread ids, so a sidebar label can take them.
        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
            guard let row = index(at: row) else { return nil }
            return ThreadDrag.payload(for: rows[row].id) as NSString
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row tableRow: Int) -> NSView? {
            if let section = heading(at: tableRow) {
                let view = tableView.makeView(withIdentifier: GroupHeadingView.identifier, owner: nil) as? GroupHeadingView
                    ?? GroupHeadingView()
                view.configure(section)
                return view
            }
            guard let row = index(at: tableRow) else { return nil }
            let view = tableView.makeView(withIdentifier: ThreadRowView.identifier, owner: nil) as? ThreadRowView
                ?? ThreadRowView()
            let written = model.threads.mailboxID == "DRAFT" && model.kalutaWritten.contains(rows[row].id)
            let chips = ThreadRowView.chips(for: rows[row], labels: model.chipLabels, excluding: model.threads.mailboxID)
            let related = model.threads.related.contains(rows[row].id)
            // What it needs comes first: it says what G would sort it under.
            let need = needs[rows[row].id]?.chip.map { [$0] } ?? []
            view.configure(with: rows[row],
                           chips: need + (written ? [ThreadRowView.kalutaWrote] : []) + (related ? [ThreadRowView.related] : []) + chips,
                           me: model.ownAddresses,
                           markImportant: !(model.threads.mailboxID ?? "").split(separator: "+").contains("IMPORTANT"),
                           style: style)
            view.setAccessibilityCustomActions(accessibilityActions(for: rows[row]))
            model.threads.rowWillAppear(at: row)
            return view
        }

        /// VoiceOver's Actions rotor: what swipes and keys do (spec §14.3).
        func accessibilityActions(for row: ThreadRow) -> [NSAccessibilityCustomAction] {
            let id = row.id
            let act = { [weak self] (name: String, perform: @escaping @MainActor (AppModel) -> Void) in
                NSAccessibilityCustomAction(name: name) {
                    guard let model = self?.model else { return false }
                    model.selectedThreadIDs = []
                    model.selectedThreadID = id
                    perform(model)
                    return true
                }
            }
            return [
                act("Archive") { $0.archiveSelection() },
                act("Move to Trash") { $0.trashSelection() },
                act(row.unreadCount > 0 ? "Mark as Read" : "Mark as Unread") { $0.toggleReadSelection() },
                act(row.isStarred ? "Unstar" : "Star") { $0.toggleStarSelection() },
            ] + (model.canJunk ? [act(model.isSpamMailbox ? "Not Junk" : "Mark as Junk") { $0.toggleJunkSelection() }] : [])
              + (model.isArchive ? [] : [act("Reply") { $0.reply(all: false) }])
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !applyingSelection, let table else { return }
            let selected = table.selectedRowIndexes.compactMap { index(at: $0) }
            // One thread shows in the reader; multi-select is for bulk actions.
            model.selectedThreadIDs = selected.count > 1 ? Set(selected.map { rows[$0].id }) : []
            model.selectedThreadID = selected.count == 1 ? rows[selected.first!].id : nil
        }

        /// Swipe left to archive, right to toggle read (spec §14.3).
        func tableView(_ tableView: NSTableView, rowActionsForRow row: Int,
                       edge: NSTableView.RowActionEdge) -> [NSTableViewRowAction] {
            guard let row = index(at: row) else { return [] }
            let id = rows[row].id
            let model = self.model
            switch edge {
            case .trailing:
                let archive = NSTableViewRowAction(style: .destructive, title: "Archive") { _, _ in
                    model.selectedThreadIDs = []
                    model.selectedThreadID = id
                    model.archiveSelection()
                }
                archive.backgroundColor = .systemPurple
                return [archive]
            case .leading:
                let unread = rows[row].unreadCount > 0
                let toggle = NSTableViewRowAction(style: .regular, title: unread ? "Read" : "Unread") { _, _ in
                    model.selectedThreadIDs = []
                    model.selectedThreadID = id
                    model.toggleReadSelection()
                    tableView.rowActionsVisible = false
                }
                toggle.backgroundColor = .systemBlue
                return [toggle]
            @unknown default:
                return []
            }
        }
    }
}

/// A group's heading in a grouped list: its name as the pill its rows
/// carried before grouping, how many it holds, and what the group means.
final class GroupHeadingView: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("GroupHeading")
    /// Taller than a row: the heading is the largest text in the list.
    static var height: CGFloat { TextScale.scaled(60) }
    private let pill = NSImageView()
    private let title = NSTextField(labelWithString: "")

    override init(frame: NSRect) {
        super.init(frame: frame)
        identifier = Self.identifier
        addSubview(pill)
        addSubview(title)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    func configure(_ section: ListGroup.Section) {
        let group = section.group
        let chip = group.chip ?? ThreadRowView.Chip(path: group.title, color: nil)
        // The group's own name on the pill ("Read when you can"), larger
        // than a row's tag.
        pill.image = ThreadRowView.chipImage(ThreadRowView.Chip(path: group.title, color: chip.color, need: group.chip != nil),
                                             font: TypeRole.groupPill, height: 28)
        let text = NSMutableAttributedString(string: "\(section.count)", attributes: [
            .font: TextScale.scaled(TypeRole.groupCount), .foregroundColor: NSColor.labelColor,
        ])
        text.append(ThreadRowView.gap(TextScale.scaled(Space.l)))
        text.append(NSAttributedString(string: group.meaning, attributes: [
            .font: TextScale.scaled(TypeRole.groupMeaning), .foregroundColor: NSColor.secondaryLabelColor,
        ]))
        title.attributedStringValue = text
        setAccessibilityLabel("\(group.title), \(section.count). \(group.meaning)")
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let size = pill.image?.size ?? .zero
        // The pill starts where the senders it heads start.
        // A label's text starts a hair inside its frame; the pill's edge
        // meets the text, not the frame.
        let left = ThreadRowView.textInset + Space.hair
        pill.frame = NSRect(x: left, y: Space.m, width: size.width, height: size.height)
        let x = left + size.width + TextScale.scaled(Space.l)
        // The count and the meaning share the pill's centre line.
        let line = ceil(title.attributedStringValue.size().height)
        title.frame = NSRect(x: x, y: Space.m + floor((size.height - line) / 2), width: max(0, bounds.width - x - Space.l), height: line)
    }
}

/// The thread table, with Mail-style single-key shortcuts and a context
/// menu (spec §14.3). Keys act on the selection.
/// Thread ids on the drag pasteboard, as prefixed strings so a stray text
/// drag can never be mistaken for a thread.
enum ThreadDrag {
    static let prefix = "kaluta-thread:"

    static func payload(for threadID: String) -> String { prefix + threadID }

    static func threadIDs(in strings: [String]) -> [String] {
        strings.compactMap { $0.hasPrefix(prefix) ? String($0.dropFirst(prefix.count)) : nil }
    }
}

final class ThreadTableView: NSTableView {
    weak var model: AppModel?

    /// Shown with nothing holding the keyboard (Mail back from the start
    /// screen, or at launch): the list takes it, as in Mail, without
    /// selecting anything, so Esc and the list's keys work at once.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        DispatchQueue.main.async { [weak self] in self?.takeIdleKeyboard() }
        // One window: leaving Today swaps the toolbar, and the system then
        // puts the keyboard in the search field, a moment after the list
        // is shown (found in the real-window walk, oagc-0y3a.12).
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.takeIdleKeyboard() }
    }

    private func takeIdleKeyboard() {
        guard let window, window.attachedSheet == nil else { return }
        let responder = window.firstResponder
        let strayed = model.map { $0.searchText.isEmpty && $0.focus.region(of: responder) == .search } ?? false
        if Self.isIdle(responder, in: window) || strayed { window.makeFirstResponder(self) }
    }

    /// Nothing that takes keys has the keyboard: the window, its root
    /// view (where SwiftUI leaves it when the focused view goes), or a view
    /// no longer in it.
    static func isIdle(_ responder: NSResponder?, in window: NSWindow) -> Bool {
        guard let responder, responder !== window else { return true }
        guard let view = responder as? NSView else { return false }
        return view === window.contentView || view.window !== window
    }

    /// Gmail-style j/k: move the selection like the arrow keys.
    private func moveSelection(by delta: Int) {
        guard numberOfRows > 0 else { return }
        let current = selectedRow < 0 ? (delta > 0 ? -1 : numberOfRows) : selectedRow
        var next = min(max(current + delta, 0), numberOfRows - 1)
        // Over a group's heading to the conversation beyond it.
        let step = delta > 0 ? 1 : -1
        while (0..<numberOfRows).contains(next), delegate?.tableView?(self, shouldSelectRow: next) == false { next += step }
        guard (0..<numberOfRows).contains(next) else { return }
        selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
        scrollRowToVisible(next)
    }

    override func keyDown(with event: NSEvent) {
        guard let model, event.modifierFlags.intersection([.command, .control, .option]).isEmpty else {
            super.keyDown(with: event)
            return
        }
        // The commands with a single key: one definition with the palette.
        if let key = event.charactersIgnoringModifiers, let command = model.listCommand(for: key) {
            command.run()
            return
        }
        switch event.charactersIgnoringModifiers {
        case "l": showLabelMenu()
        case "b": showRemindPicker()
        case "j": moveSelection(by: 1)
        case "k": moveSelection(by: -1)
        default:
            if event.keyCode == 36 || event.keyCode == 76 { // return, enter: open, as in Apple Mail
                model.openThreads()
            } else if event.keyCode == 51 || event.keyCode == 117 { // delete, forward delete
                model.trashSelection()
            } else {
                super.keyDown(with: event)
            }
        }
    }

    /// Right-click acts on the clicked row, or the whole selection if the
    /// clicked row is part of it.
    override func menu(for event: NSEvent) -> NSMenu? {
        let row = self.row(at: convert(event.locationInWindow, from: nil))
        guard row >= 0, let model, delegate?.tableView?(self, shouldSelectRow: row) != false else { return nil }
        if !selectedRowIndexes.contains(row) {
            selectRowIndexes([row], byExtendingSelection: false)
        }
        let menu = NSMenu()
        menu.addItem(ActionItem("Archive", key: "e") { model.archiveSelection() })
        menu.addItem(ActionItem("Move to Inbox") { model.moveSelectionToInbox() })
        menu.addItem(.separator())
        menu.addItem(ActionItem("Mark as Read / Unread", key: "u") { model.toggleReadSelection() })
        menu.addItem(ActionItem("Star / Unstar", key: "s") { model.toggleStarSelection() })
        let labels = NSMenuItem(title: "Label", action: nil, keyEquivalent: "")
        labels.submenu = labelMenu()
        menu.addItem(labels)
        menu.addItem(ActionItem("Remind Me…", key: "b") { [weak self] in self?.showRemindPicker() })
        let watching = model.actionTargets.allSatisfy(model.watched.contains)
        menu.addItem(ActionItem(watching ? "Stop Telling Me About Replies" : "Tell Me When They Reply") {
            Task { await model.toggleWatchSelection() }
        })
        menu.addItem(.separator())
        menu.addItem(ActionItem("New Task from Email…", key: "t") { Task { await model.openTaskDialog() } })
        menu.addItem(ActionItem("Create Tasks…", key: "T") { Task { await model.openBulkTasks() } })
        menu.addItem(.separator())
        if model.canJunk {
            menu.addItem(ActionItem(model.isSpamMailbox ? "Not Junk" : "Mark as Junk", key: "!") { model.toggleJunkSelection() })
        }
        menu.addItem(ActionItem("Move to Trash", key: "\u{8}") { model.trashSelection() })
        return menu
    }

    /// The label tree as nested menus: a parent label opens a submenu whose
    /// first item is the parent itself (spec §14.3).
    private func labelMenu() -> NSMenu {
        let menu = NSMenu()
        guard let model else { return menu }
        let targets = Set(model.actionTargets)
        let picker = LabelPickerModel(labels: model.mailboxes.labels,
                                      targets: model.threads.rows.filter { targets.contains($0.id) }, filter: "")
        let states = Dictionary(uniqueKeysWithValues: picker.rows.map { ($0.node.path, $0.state) })
        func add(_ nodes: [LabelNode], to menu: NSMenu) {
            for node in nodes {
                let state = states[node.path] ?? .off
                let own: NSMenuItem? = node.mailbox?.labelId.map { id in
                    let item = ActionItem(node.children.isEmpty ? node.name : "\(node.name) (this label)") {
                        model.setLabel(id, applied: state != .on)
                    }
                    item.state = state
                    item.toolTip = node.path
                    return item
                }
                if node.children.isEmpty {
                    if let own { menu.addItem(own) }
                    continue
                }
                let parent = NSMenuItem(title: node.name, action: nil, keyEquivalent: "")
                let sub = NSMenu()
                if let own {
                    sub.addItem(own)
                    sub.addItem(.separator())
                }
                add(node.children, to: sub)
                parent.submenu = sub
                menu.addItem(parent)
            }
        }
        add(LabelTree.build(model.mailboxes.labels), to: menu)
        if menu.items.isEmpty {
            let empty = NSMenuItem(title: "No Labels", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        }
        menu.addItem(.separator())
        menu.addItem(ActionItem("New Label…") { [weak self] in self?.showLabelPicker() })
        return menu
    }

    private func showLabelMenu() {
        showLabelPicker()
    }

    /// The `b` popover (Gmail's Snooze key): when to be reminded of the
    /// selected conversations.
    private func showRemindPicker() {
        guard let model, !model.actionTargets.isEmpty else { return }
        let row = selectedRow >= 0 ? selectedRow : 0
        RemindPopover.show(relativeTo: numberOfRows > 0 ? rect(ofRow: row) : visibleRect, of: self, model: model)
    }

    /// The `l` popover: the label tree with a filter and "Create …".
    private func showLabelPicker() {
        guard let model else { return }
        let row = selectedRow >= 0 ? selectedRow : 0
        let rect = numberOfRows > 0 ? rect(ofRow: row) : visibleRect
        LabelPickerPopover.show(relativeTo: rect, of: self, model: model)
    }
}

/// A menu item that runs a closure.
final class ActionItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, key: String = "", handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
        if !key.isEmpty { keyEquivalent = key; keyEquivalentModifierMask = [] }
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func run() { handler() }
}
