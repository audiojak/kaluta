import AppKit
import SwiftUI

/// One window (ADR 0028; design review 2026-12, step B4): behind a
/// setting, off by default, the mail window is a sidebar and one column.
/// A conversation opens in the list's place; Esc returns to the list with
/// the selection and scroll as they were (the list stays where it is,
/// under the conversation); J and K move to the next and previous
/// conversation, and a bar says where one is and who is next.
///
/// The open conversation is the list's selection, so every mail command
/// acts on it as it does on a selected row.
extension AppModel {
    static let oneWindowKey = "oneWindow"

    /// The window is a sidebar and one column.
    var oneWindow: Bool { oneWindowPreference }

    /// Settings › General › Window, read at launch and when it changes.
    /// `-KalutaOneWindow YES` turns it on for a snapshot (scratch data only).
    func restoreOneWindow() {
        oneWindowPreference = defaults.bool(forKey: Self.oneWindowKey) || CoreClient.demoOneWindow
        if !oneWindowPreference { conversationOpen = false }
    }

    /// The column shows mail: a mailbox or search results, not a page of
    /// its own (tasks, the guide, facts, contacts).
    var isMailPage: Bool { !isGuide && !isFacts && !isKnows && !isContacts && !isTaskList }

    /// A conversation is open in the list's place.
    var showsConversation: Bool { oneWindow && conversationOpen && selectedThreadID != nil && isMailPage }

    /// Return, or a click: the selected conversation takes the list's place.
    func openConversation() {
        guard oneWindow, isMailPage, selectedThreadID != nil, selectedThreadIDs.isEmpty else { return }
        conversationOpen = true
    }

    /// Esc: back to the list, as it was.
    func closeConversation() {
        guard conversationOpen else { return }
        conversationOpen = false
        focusThreadList()
    }

    /// J and K from an open conversation: the next or the one before,
    /// without going back to the list. At either end it stays.
    func stepConversation(by delta: Int) {
        let ids = threads.rows.map(\.id)
        guard let next = Place.step(from: selectedThreadID, by: delta, in: ids) else { return }
        selectedThreadIDs = []
        selectedThreadID = next
    }

    /// Where the open conversation is, for the bar above it.
    func place(title: String) -> Place? {
        guard showsConversation else { return nil }
        let rows = threads.rows
        return Place(title: title, ids: rows.map(\.id), selected: selectedThreadID) { index in
            ThreadRowView.senderLine(rows[index], me: self.ownAddresses)
        }
    }
}

/// What the bar over an open conversation says: where Esc goes back to,
/// which conversation this is, and who is next.
struct Place: Equatable {
    /// "Inbox": the list Esc returns to.
    let back: String
    /// "3 of 11"; nil when the conversation is no longer in the list.
    let position: String?
    /// Who the next conversation is with; nil at the end.
    let next: String?

    init?(title: String, ids: [String], selected: String?, name: (Int) -> String) {
        guard let selected else { return nil }
        back = title
        guard let index = ids.firstIndex(of: selected) else {
            position = nil
            next = nil
            return
        }
        position = "\(index + 1) of \(ids.count)"
        next = index + 1 < ids.count ? name(index + 1) : nil
    }

    /// The conversation `delta` rows on from `selected`; nil at an end, or
    /// when there is nowhere to go.
    static func step(from selected: String?, by delta: Int, in ids: [String]) -> String? {
        guard let selected, let index = ids.firstIndex(of: selected) else { return ids.first }
        let next = index + delta
        return ids.indices.contains(next) ? ids[next] : nil
    }
}

/// What a key does while a conversation is open in place and the reader
/// (or nothing) has the keyboard.
enum ConversationKey: Equatable {
    /// Esc: close what was opened.
    case close
    /// J, K: the next conversation, or the one before.
    case step(Int)
    /// A single-key command or picker of the list (E, U, S, R, L, B, ⌫ …):
    /// it acts on the open conversation, which is the selection.
    case list
    /// Anything else is the reader's: arrows, Space, Page Down scroll it.
    case reader

    static func action(keyCode: UInt16, characters: String?) -> ConversationKey {
        if keyCode == 53 { return .close }
        if keyCode == 51 || keyCode == 117 { return .list }
        guard let characters, characters.count == 1, let key = characters.first else { return .reader }
        switch key {
        case "j": return .step(1)
        case "k": return .step(-1)
        default: return key.isLetter || "#!/".contains(key) ? .list : .reader
        }
    }
}

extension FocusCycle {
    /// One window: the keys of an open conversation. True when `event`
    /// was one of them and has been dealt with.
    func conversationKey(_ event: NSEvent, model: AppModel) -> Bool {
        guard model.showsConversation, let window = event.window, window.attachedSheet == nil,
              window === (listView?.window ?? sidebarView?.window),
              event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        // Not while a field has the keyboard (the search, Ask Kaluta).
        let responder = window.firstResponder
        let place = region(of: responder)
        guard place == .reader || place == .list || ThreadTableView.isIdle(responder, in: window) else { return false }
        switch ConversationKey.action(keyCode: event.keyCode, characters: event.charactersIgnoringModifiers) {
        case .close:
            if model.agent.isPresented { model.agent.isPresented = false } else { model.closeConversation() }
        case let .step(delta):
            model.stepConversation(by: delta)
        case .list:
            guard let listView else { return false }
            listView.keyDown(with: event)
        case .reader:
            return false
        }
        return true
    }
}

/// The bar over a conversation open in place: *Esc Inbox*, *3 of 11*,
/// *Next: Emerson Silva*. It stands in for seeing the list.
struct PlaceBar: View {
    @Environment(AppModel.self) private var model
    let place: Place

    var body: some View {
        HStack(spacing: Space.m) {
            Button { model.closeConversation() } label: {
                HStack(spacing: Space.s) {
                    Keycap(key: "Esc")
                    Text(place.back)
                }
            }
            .buttonStyle(.plain)
            .hoverHelp("Back to \(place.back) (Esc)")
            .accessibilityLabel("Back to \(place.back)")
            if let position = place.position {
                Text(position).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer(minLength: Space.m)
            if let next = place.next {
                Button { model.stepConversation(by: 1) } label: {
                    HStack(spacing: Space.s) {
                        Text("Next: \(next)").lineLimit(1)
                        Keycap(key: "J")
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .hoverHelp("The next conversation (J); K goes back one")
                .accessibilityLabel("Next: \(next)")
            }
        }
        .font(TypeRole.meta)
        .padding(.horizontal, Space.xxl)
        .padding(.vertical, Space.m)
        .frame(maxWidth: Measure.reading + Space.xxl * 2)
        .frame(maxWidth: .infinity)
    }
}
