import SwiftUI

/// Mailboxes and labels with unread badges (spec §14.3).
struct SidebarView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @State private var expansion = LabelExpansion()
    /// Lines a routine's activity up under its name, past the icon.
    private static let activityIndent: CGFloat = 26

    var body: some View {
        @Bindable var model = model
        // Only where the shortcuts would do something.
        let hints = model.shortcutHints.shown && model.placeKeysWork
        // Laid out like Mail: Favorites, then the account's own mailboxes
        // with its labels under them, then Routines; sync status at the
        // foot. The account switcher sits in the sidebar's title bar.
        // One window: on Today no mailbox is the place, and choosing one
        // (also the one selected before) leaves Today.
        List(selection: Binding(get: { model.showsToday ? nil : model.selectedMailboxID },
                                set: { model.chooseMailbox($0) })) {
            Section("Favorites") {
                // Home, while the workflows are on (spec §14.13): the
                // Today is a click away from any mailbox.
                if model.workflowsEnabled {
                    Button { model.showStart() } label: {
                        Label {
                            HStack(spacing: Space.s) {
                                VStack(alignment: .leading, spacing: Space.hair) {
                                    Text("Today")
                                    // A set left part done: the mail window
                                    // says so (design review 2026-12, J10-2).
                                    if let open = Self.openWorkflow(model.workflowSession) {
                                        Text(open)
                                            .font(TypeRole.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                        } icon: {
                            Image(systemName: "square.grid.2x2")
                        }
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(TodayRowBackground(shown: model.showsToday))
                    .accessibilityAddTraits(model.showsToday ? .isSelected : [])
                    .hoverHelp(Self.openWorkflow(model.workflowSession).map { "Back to \($0) (⌘0)" }
                        ?? "Today: the day's workflows and what is waiting (⌘0)")
                    // As a badge, so it lines up with the mailboxes' own.
                    .badge(model.shortcutHints.shown ? Text("⌘0") : nil)
                }
                ForEach(model.mailboxes.favorites, id: \.id) { mailbox in
                    MailboxRow(mailbox: mailbox)
                        .background(FocusRegionProbe(cycle: model.focus, region: .sidebar))
                }
                // Tasks made from email (spec §14.8); the badge counts those
                // due today or overdue.
                Label("Tasks", systemImage: "checklist")
                    .badge(Self.badge(AppModel.tasksMailboxID, count: model.tasks.dueCount, hints: hints))
                    .tag(AppModel.tasksMailboxID)
                    .hoverHelp("Tasks you made from email, by when they are due")
                // The writing guide AI drafts follow (spec §14.9): the badge
                // counts proposed rules, the dot says one is new (§14.10).
                Label {
                    HStack(spacing: Space.s) {
                        Text("Writing Guide")
                        if model.analysis.unseenRules, !model.isGuide { NewDot() }
                    }
                } icon: {
                    Image(systemName: "text.book.closed")
                }
                .badge(Self.badge(AppModel.guideMailboxID, count: model.analysis.rulesWaiting, hints: hints))
                .tag(AppModel.guideMailboxID)
                .hoverHelp("The rules and style your AI drafts follow, and the rules proposed for it")
                // Facts AI drafts may use (spec §14.11), with those proposed.
                Label {
                    HStack(spacing: Space.s) {
                        Text("Facts")
                        if model.analysis.unseenFacts, !model.isFacts { NewDot() }
                    }
                } icon: {
                    Image(systemName: "person.text.rectangle")
                }
                .badge(Self.badge(AppModel.factsMailboxID, count: model.analysis.factProposals.count, hints: hints))
                .tag(AppModel.factsMailboxID)
                .hoverHelp("Facts about you that AI drafts may use, and the facts proposed from your mail")
                // The people the user corresponds with (spec §14.16); the
                // badge counts what is held for review.
                Label("Contacts", systemImage: "person.2")
                    .badge(Self.badge(AppModel.contactsMailboxID, count: model.contacts.held, hints: hints))
                    .tag(AppModel.contactsMailboxID)
                    .hoverHelp("What you know about the people you write to: what is open between you, who owes whom what, and their tags")
                // Facts and guide entries in one list (spec §14.11 amendment 2026-11-18).
                Label("What Kaluta Knows", systemImage: "brain")
                    .badge(Self.badge(AppModel.knowsMailboxID, count: 0, hints: hints))
                    .tag(AppModel.knowsMailboxID)
                    .hoverHelp("Everything AI drafts rely on, facts and writing guide together, and whom each is for")
                // Places, not jobs with a card on Today (design review
                // 2026-12): each opens its workflow; the badge is what waits.
                if model.workflowsEnabled {
                    ForEach([WorkflowKind.teach, .agents], id: \.self) { kind in
                        Button { Task { await model.beginWorkflow(kind) } } label: {
                            Label(kind.title, systemImage: kind == .teach ? "graduationcap" : "person.crop.rectangle.stack")
                        }
                        .buttonStyle(.plain)
                        .badge(Self.waiting(kind, in: model.workflowOverview))
                        .hoverHelp(kind == .teach ? "What Kaluta proposes to learn, for you to decide"
                                                  : "What your agents are waiting on you for")
                    }
                }
            }
            // Each campaign is a place (spec §14.17); the badge is the
            // replies to answer. No campaign, no section.
            if !model.campaigns.list.isEmpty {
                Section("Campaigns") {
                    ForEach(model.campaigns.list, id: \.id) { campaign in
                        Label(campaign.name, systemImage: "point.3.connected.trianglepath.dotted")
                            .foregroundStyle(campaign.running ? .primary : .secondary)
                            .badge(Int(campaign.toAnswer))
                            .tag(AppModel.campaignMailboxID(campaign.id))
                            .hoverHelp("\(campaign.name): \(CampaignsStore.subtitle(campaign))")
                            .contextMenu { CampaignActions(campaign: campaign) }
                    }
                }
            }
            Section(model.accountSectionTitle) {
                ForEach(model.mailboxes.accountMailboxes, id: \.id) { mailbox in
                    MailboxRow(mailbox: mailbox)
                }
                ForEach(LabelTree.build(model.mailboxes.labels)) { node in
                    LabelTreeRow(node: node, expansion: expansion)
                }
            }
            // Routines open their own window rather than a mailbox (spec §11.5).
            Section("Routines") {
                ForEach(model.routines.routines, id: \.id) { routine in
                    Button {
                        model.routines.selectedID = routine.id
                        openWindow(id: "routines")
                    } label: {
                        VStack(alignment: .leading, spacing: Space.hair) {
                            Label(routine.name, systemImage: routine.enabled ? "clock.arrow.2.circlepath" : "pause.circle")
                            Text(RoutinesStore.activity(model.routines.latestRuns[routine.id]))
                                .font(TypeRole.caption)
                                .foregroundStyle(.secondary)
                                .padding(.leading, Self.activityIndent)
                        }
                    }
                    .hoverHelp("Open \(routine.name) in the Routines window")
                    .buttonStyle(.plain)
                }
                Button {
                    openWindow(id: "routines")
                } label: {
                    Label(model.routines.routines.isEmpty ? "Set Up a Routine…" : "Manage Routines…", systemImage: "plus.circle")
                        .foregroundStyle(.secondary)
                }
                .hoverHelp("Open the Routines window")
                .buttonStyle(.plain)
            }
        }
        .task { await model.routines.load() }

        .task(id: model.openAccountID) { expansion.load(account: model.openAccountID) }
        .onChange(of: model.routinesRevision) { Task { await model.routines.load() } }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // On a bar of its own, as in Mail: the folders scroll under it,
            // never through its text.
            SidebarFooter()
        }
        .toolbar {
            ToolbarItem(placement: .automatic) {
                AccountMenuButton()
            }
        }
    }

    /// "Tasks · 2 of 3 · a reply unfinished": the set left part done, if any.
    /// The shortcut that goes to a mailbox, as the View menu has it
    /// (⌘1 Inbox … ⌘6 Trash); nil for a place without one.
    static func shortcut(for mailboxID: String) -> String? { MailCommands.shortcut(for: mailboxID) }

    /// A row's badge: its count; while ⌘ is held, its shortcut instead.
    static func badge(_ id: String, count: Int, hints: Bool) -> Text? {
        if hints, let keys = shortcut(for: id) { return Text(keys) }
        return count > 0 ? Text(count, format: .number) : nil
    }

    /// What waits in a workflow that is a place in the sidebar.
    static func waiting(_ kind: WorkflowKind, in overview: WorkflowOverview?) -> Text? {
        let count = overview?.workflows.first { $0.kind == kind }?.count ?? 0
        return count > 0 ? Text(Int(count), format: .number) : nil
    }

    static func openWorkflow(_ session: WorkflowSession?) -> String? {
        guard let session, !session.isFinished, session.total > 0 else { return nil }
        return openWorkflow(title: session.kind.title, decided: session.decided, total: session.total,
                            writing: session.writer?.hasWords ?? false)
    }

    static func openWorkflow(title: String, decided: Int, total: Int, writing: Bool) -> String {
        "\(title) · \(min(decided + 1, total)) of \(total)" + (writing ? " · a reply unfinished" : "")
    }
}

/// Which label paths are expanded, remembered per account.
@MainActor
@Observable
final class LabelExpansion {
    private(set) var expanded: Set<String> = []
    private var key: String?
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = CoreClient.appDefaults()) {
        self.defaults = defaults
    }

    func load(account: String?) {
        key = account.map { "sidebar.expandedLabels.\($0)" }
        expanded = Set(key.flatMap { defaults.stringArray(forKey: $0) } ?? [])
    }

    func binding(_ path: String) -> Binding<Bool> {
        Binding(get: { self.expanded.contains(path) }, set: { self.set(path, $0) })
    }

    func set(_ path: String, _ open: Bool) {
        if open { expanded.insert(path) } else { expanded.remove(path) }
        if let key { defaults.set(expanded.sorted(), forKey: key) }
    }
}

/// One label (or prefix-only group) and, when expanded, its children.
private struct LabelTreeRow: View {
    @Environment(AppModel.self) private var model
    let node: LabelNode
    let expansion: LabelExpansion

    var body: some View {
        if node.children.isEmpty {
            row
        } else {
            DisclosureGroup(isExpanded: expansion.binding(node.path)) {
                ForEach(node.children) { child in
                    LabelTreeRow(node: child, expansion: expansion)
                }
            } label: {
                row
            }
        }
    }

    @ViewBuilder private var row: some View {
        let collapsed = !node.children.isEmpty && !expansion.expanded.contains(node.path)
        if let mailbox = node.mailbox {
            MailboxRow(mailbox: mailbox, title: node.name,
                       tint: mailbox.labelId.flatMap { model.mailboxes.labelColors[$0] }.flatMap(Color.init(hex:)),
                       unreadOverride: collapsed ? node.totalUnread : nil)
                .dropDestination(for: String.self) { items, _ in
                    let ids = ThreadDrag.threadIDs(in: items)
                    guard let labelID = mailbox.labelId, !ids.isEmpty else { return false }
                    model.addLabel(labelID, toThreads: ids)
                    return true
                }
                .accessibilityHint(node.depth > 0 ? "Inside \(node.path.split(separator: "/").dropLast().joined(separator: ", "))" : "")
        } else {
            Label(node.name, systemImage: "folder")
                .foregroundStyle(.secondary)
                .badge(collapsed ? node.totalUnread : 0)
                .selectionDisabled()
                .accessibilityHint("Group of labels")
        }
    }
}

private struct MailboxRow: View {
    @Environment(AppModel.self) private var model
    let mailbox: MailboxInfo
    var title: String?
    var tint: Color?
    /// Shown instead of the mailbox's own unread count (a collapsed parent).
    var unreadOverride: Int?

    var body: some View {
        Label {
            Text(title ?? mailbox.name)
        } icon: {
            // Gmail's label colors are chosen to read on light and dark.
            Image(systemName: tint == nil ? mailbox.kind.symbolName : "tag.fill")
                .foregroundStyle(tint ?? .secondary)
        }
            .badge(badge)
            .tag(mailbox.id)
    }

    /// The count; while ⌘ is held, the mailbox's shortcut in its place.
    private var badge: Text? {
        SidebarView.badge(mailbox.id, count: badgeCount, hints: model.shortcutHints.shown && model.placeKeysWork && title == nil)
    }

    /// Unread for most mailboxes; Drafts shows its total like Mail does.
    private var badgeCount: Int {
        if let unreadOverride { return unreadOverride }
        return switch mailbox.kind {
        case .drafts: Int(mailbox.totalCount)
        case .sent, .archive, .trash, .spam: 0
        default: Int(mailbox.unreadCount)
        }
    }
}

extension Color {
    /// `#rrggbb` → Color.
    init?(hex: String) {
        let h = hex.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard h.count == 6, let v = UInt32(h, radix: 16) else { return nil }
        self.init(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }
}

extension MailboxKind {
    var symbolName: String {
        switch self {
        case .inbox: "tray"
        case .starred: "star"
        case .important: "exclamationmark.circle"
        case .sent: "paperplane"
        case .drafts: "doc"
        case .archive: "archivebox"
        case .spam: "xmark.bin"
        case .trash: "trash"
        case .label: "tag"
        }
    }
}

/// The sidebar's footer: the learning run and the sync status, on the bar
/// material with a hairline above, shown only when either has something
/// to say.
private struct SidebarFooter: View {
    var body: some View {
        VStack(spacing: 0) {
            GuideRunFooter()
            QueueStatusFooter()
            SyncStatusView()
        }
        .background {
            // Sized by the content: nothing to say, no bar.
            Rectangle().fill(.bar)
                .overlay(alignment: .top) { InsetRule(inset: 0) }
        }
    }
}

/// One window: Today's row in the sidebar, marked as the place shown the
/// way the list marks a selected mailbox.
private struct TodayRowBackground: View {
    let shown: Bool

    var body: some View {
        if shown {
            RoundedRectangle(cornerRadius: Radius.control)
                .fill(.quaternary)
                .padding(.horizontal, Space.s)
        }
    }
}
