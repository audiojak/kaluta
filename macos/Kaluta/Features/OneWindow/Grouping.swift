import SwiftUI

/// Grouping the list by what is needed (ADR 0028 line 6; design review
/// 2026-12, step B7): an option per mailbox, off by default, in the
/// one-column window. The groups come from the triage suggestions that
/// exist; a conversation Kaluta has not looked at is never put in one by
/// guesswork, and with no suggestions at all the list stays by date and
/// the control says why.
enum ListGroup: Int, CaseIterable, Equatable {
    /// Someone is waiting for the user's reply.
    case answer
    /// Something to decide or do that is not a reply: a task, or mail
    /// Kaluta suggests leaving in the Inbox.
    case decide
    /// Nothing is asked: read it and it can go.
    case read
    /// No suggestion yet.
    case unlooked

    var title: String {
        switch self {
        case .answer: "Answer"
        case .decide: "Decide"
        case .read: "Read when you can"
        case .unlooked: "Not looked at yet"
        }
    }

    /// What the group holds, after its name on the heading.
    var meaning: String {
        switch self {
        case .answer: "Someone is waiting for your reply"
        case .decide: "Something to decide or do"
        case .read: "Nothing is asked of you"
        case .unlooked: "Kaluta has not read these yet"
        }
    }

    /// The word on a row for what it needs, before the list is grouped:
    /// the group it would be in. Nothing for mail not looked at.
    var tag: String? {
        switch self {
        case .answer: "Answer"
        case .decide: "Decide"
        case .read: "Read"
        case .unlooked: nil
        }
    }

    /// The tag as a row's chip, in the group's colour.
    var chip: ThreadRowView.Chip? {
        guard let tag else { return nil }
        let color = switch self {
        case .answer: Tone.needAnswerHex
        case .decide: Tone.needDecideHex
        default: Tone.needReadHex
        }
        return ThreadRowView.Chip(path: tag, color: color, need: true)
    }

    /// The group a suggestion puts its conversation in. Needing a reply
    /// wins over the kind: a long answer is a task and still an answer.
    static func of(_ suggestion: TriageSuggestion?) -> ListGroup {
        guard let suggestion else { return .unlooked }
        if suggestion.needsReply || suggestion.kind == .quickReply { return .answer }
        switch suggestion.kind {
        case .task, .leave: return .decide
        case .archive: return .read
        case .quickReply: return .answer
        }
    }

    /// Rows in group order, each group keeping the order it had (newest
    /// first), and the groups that have rows with their counts.
    static func arrange<Row>(_ rows: [Row], group: (Row) -> ListGroup) -> (rows: [Row], sections: [Section]) {
        var byGroup: [ListGroup: [Row]] = [:]
        for row in rows { byGroup[group(row), default: []].append(row) }
        let present = allCases.filter { byGroup[$0] != nil }
        return (present.flatMap { byGroup[$0] ?? [] }, present.map { Section(group: $0, count: byGroup[$0]?.count ?? 0) })
    }

    struct Section: Equatable {
        let group: ListGroup
        let count: Int
    }

    /// Why the list cannot be grouped; nil when it can.
    static func unavailable(agentReady: Bool, suggestions: Int) -> String? {
        if suggestions > 0 { return nil }
        return agentReady ? "Kaluta has not looked at this mail yet" : "No agent is ready, so Kaluta has not looked at this mail"
    }
}

extension AppModel {
    static let groupedMailboxesKey = "groupedMailboxes"

    /// The mailbox on the page can be grouped at all: mail, in one window.
    var groupingOffered: Bool { isMailPage && threads.searchQuery == nil && !showsToday }

    /// Why G does nothing here now; nil when it groups.
    var groupingUnavailable: String? {
        let known = threads.rows.reduce(0) { $0 + (triageSuggestions[$1.id] == nil ? 0 : 1) }
        return ListGroup.unavailable(agentReady: agent.isProviderReady, suggestions: known)
    }

    /// The mailbox on the page is shown grouped.
    var isGrouped: Bool {
        guard groupingOffered, let id = selectedMailboxID, groupedMailboxes.contains(id) else { return false }
        return groupingUnavailable == nil
    }

    private var arranged: (rows: [ThreadRow], sections: [ListGroup.Section]) {
        guard isGrouped else { return (threads.rows, []) }
        let suggestions = triageSuggestions
        return ListGroup.arrange(threads.rows) { ListGroup.of(suggestions[$0.id]) }
    }

    /// What each row shown needs, as Kaluta read it, for the tag on its
    /// line. Empty when grouped: the headings say it then.
    var rowNeeds: [String: ListGroup] {
        guard groupingOffered, !isGrouped else { return [:] }
        var out: [String: ListGroup] = [:]
        for row in threads.rows {
            if let suggestion = triageSuggestions[row.id] { out[row.id] = ListGroup.of(suggestion) }
        }
        return out
    }

    /// The list's rows in the order shown: by group when grouped, else as
    /// the mailbox has them. J and K, the place bar and what is selected
    /// after an archive all follow this order.
    var displayRows: [ThreadRow] { arranged.rows }

    /// The groups shown, with their counts; empty when not grouped.
    var groupSections: [ListGroup.Section] { arranged.sections }

    /// The group of the selected conversation, for the place bar.
    var selectedGroup: ListGroup? {
        guard isGrouped, let id = selectedThreadID else { return nil }
        return ListGroup.of(triageSuggestions[id])
    }

    func restoreGrouping() {
        groupedMailboxes = Set(defaults.stringArray(forKey: Self.groupedMailboxesKey) ?? [])
    }

    /// G, or the header's button: group this mailbox, or put it back by
    /// date. Kept per mailbox.
    func toggleGrouping() {
        guard groupingOffered, groupingUnavailable == nil, let id = selectedMailboxID else { return }
        if groupedMailboxes.contains(id) { groupedMailboxes.remove(id) } else { groupedMailboxes.insert(id) }
        defaults.set(groupedMailboxes.sorted(), forKey: Self.groupedMailboxesKey)
    }

    /// Read the suggestions that exist for the rows loaded. Nothing is
    /// asked of an agent here: this only reads what triage already wrote.
    func loadTriageSuggestions() async {
        guard groupingOffered, let core else { return }
        // Triage ran again: read them afresh.
        if suggestionsRevision != workflowsRevision {
            suggestionsRevision = workflowsRevision
            suggestionsRead = []
        }
        // Set together, so the list is drawn again once, not per row.
        var found: [String: TriageSuggestion] = [:]
        for row in threads.rows where !suggestionsRead.contains(row.id) {
            suggestionsRead.insert(row.id)
            if let suggestion = try? await core.triageSuggestion(row.id) { found[row.id] = suggestion }
        }
        if !found.isEmpty { triageSuggestions.merge(found) { _, new in new } }
    }

}

/// The page header's one control that changes the list.
struct GroupingButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let reason = model.groupingUnavailable
        let grouped = model.isGrouped
        Button { model.toggleGrouping() } label: {
            HStack(spacing: Space.s) {
                // The state, not the next step: "Grouped" stays lit while it is on.
                if grouped { Image(systemName: "checkmark").accessibilityHidden(true) }
                Text(grouped ? "Grouped by what is needed" : "Group")
                Keycap(key: "G")
            }
            .padding(.horizontal, grouped ? Space.m : 0)
            .padding(.vertical, grouped ? Space.xs : 0)
            .background(grouped ? Color.accentColor.opacity(Tone.chipFillOpacity) : .clear, in: Capsule())
        }
        .buttonStyle(.plain)
        .font(TypeRole.meta)
        .foregroundStyle(grouped ? .primary : .secondary)
        .disabled(reason != nil)
        .hoverHelp(reason.map { "\($0), so the list stays by date" }
            ?? (grouped ? "Show the list by date again (G)" : "Group the list by what is needed: answer, decide, read (G)"))
        .accessibilityLabel(grouped ? "Show by date" : "Group by what is needed")
        .accessibilityHint(reason ?? "")
    }
}
