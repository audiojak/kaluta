import AppKit
import SwiftUI

/// One window (ADR 0028; design review 2026-12, steps B4 to B9): the
/// mail window is a sidebar and one column.
/// A conversation opens in the list's place; Esc returns to the list with
/// the selection and scroll as they were (the list stays where it is,
/// under the conversation); J and K move to the next and previous
/// conversation, and a bar says where one is and who is next.
///
/// The open conversation is the list's selection, so every mail command
/// acts on it as it does on a selected row.
extension AppModel {
    /// The window opens on Today (ADR 0028 line 5), whichever of Today
    /// and Mail showed last.
    func openOnToday() {
        home = .start
    }

    /// A place chosen in the sidebar: Today gives way to it, also when it
    /// is the mailbox that was selected before.
    func chooseMailbox(_ id: String?) {
        guard let id else { return }
        selectedMailboxID = id
        if showsToday { showMail() }
    }

    /// The sidebar's shortcuts (⌘1 Inbox … ⌃⌘K) work wherever its rows
    /// can be clicked: on Today too, which they leave as a click does.
    /// They stand down inside a workflow set and in review, which have
    /// their own keys, and on a task form, where ⌘1–⌘3 pick a task.
    var placeKeysWork: Bool { !showsWorkflows && reviewMode == nil && taskDraft == nil }

    /// ⌘+ and ⌘−: the list's and reader's text one step bigger or
    /// smaller; nil when it is already at that end.
    func textStep(bigger: Bool) -> CGFloat? { TextScale.step(from: textScale, bigger: bigger) }

    func stepText(bigger: Bool) {
        if let next = textStep(bigger: bigger) { textScale = next }
    }

    /// M: the Inbox, from Today or anywhere.
    func showInbox() {
        selectedMailboxID = "INBOX"
        showMail()
    }

    /// The column shows mail: a mailbox or search results, not a page of
    /// its own (tasks, the guide, facts, contacts).
    var isMailPage: Bool { !isGuide && !isFacts && !isKnows && !isContacts && !isTaskList && !isCampaign }

    /// What is selected on the page in the column, whatever the page
    /// lists: a conversation, a task, a guide category, a fact, a contact.
    /// What Kaluta Knows has nothing of its own to open (its rows open in
    /// Facts and the Writing Guide).
    var pageSelection: String? {
        if isKnows { return nil }
        if isGuide { return guide.selectedCategory }
        if isFacts { return facts.selection }
        if isContacts { return contacts.selection }
        if isTaskList { return tasks.selectedID.map { String($0) } }
        if isCampaign { return campaigns.selection }
        return selectedThreadID
    }

    /// The page lists mail, tasks or a campaign's people: what opens from
    /// it is a conversation.
    var pageOpensMail: Bool { isMailPage || isTaskList || isCampaign }

    /// What is selected is open in the list's place: a conversation, or
    /// on another page its own (a category's entries, a fact, a contact).
    var showsConversation: Bool { conversationOpen && pageSelection != nil && !showsToday }

    /// Return, or a click: what is selected takes the list's place.
    func openConversation() {
        guard pageSelection != nil, !isMailPage || selectedThreadIDs.isEmpty else { return }
        conversationOpen = true
    }

    /// At this width and narrower the sidebar hides; ⌃⌘S or the toolbar
    /// button shows it, and the palette reaches every place in it.
    static let sidebarHidesAt: CGFloat = 900
    static func hidesSidebar(width: CGFloat) -> Bool { width <= sidebarHidesAt }

    /// Esc: back to the list, as it was.
    func closeConversation() {
        guard conversationOpen else { return }
        conversationOpen = false
        if isMailPage { focusThreadList() }
    }

    /// J and K from an open conversation: the next or the one before,
    /// without going back to the list. At either end it stays.
    func stepConversation(by delta: Int) {
        guard isMailPage else { return }
        let ids = displayRows.map(\.id)
        guard let next = Place.step(from: selectedThreadID, by: delta, in: ids) else { return }
        selectedThreadIDs = []
        selectedThreadID = next
    }

    /// Where the open conversation is, for the bar above it.
    func place(title: String) -> Place? {
        guard showsConversation else { return nil }
        // Other pages say only where Esc goes back to.
        let rows = isMailPage ? displayRows : []
        // Grouped: the bar says which group one is in.
        let title = selectedGroup.map { "\(title) · \($0.title)" } ?? title
        return Place(title: title, ids: rows.map(\.id), selected: pageSelection) { index in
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
    /// A popover is up over `window`, or is itself the window asked about.
    static func popoverShown(over window: NSWindow) -> Bool {
        func isPopover(_ w: NSWindow) -> Bool { w.isVisible && w.className.contains("Popover") }
        return isPopover(window) || (window.childWindows ?? []).contains(where: isPopover)
            || NSApp.keyWindow.map { $0 !== window && isPopover($0) } == true
    }

    /// The list's keys that act on the page, not on a selected
    /// conversation: G groups it, C writes a message, / searches. They
    /// work from the sidebar too, where a click on a mailbox leaves the
    /// keyboard. E, #, R and the rest stay the list's own: they act on
    /// the selection, which the sidebar does not show as the keyboard's.
    static func isPageKey(_ characters: String?) -> Bool {
        guard let characters, characters.count == 1 else { return false }
        return "gc/".contains(characters)
    }

    /// A page key pressed with the keyboard in the sidebar. True when
    /// `event` was one and the list has been given it.
    func pageKeyFromSidebar(_ event: NSEvent, model: AppModel) -> Bool {
        guard model.isMailPage, !model.showsConversation, !model.showsToday,
              let window = event.window, window.attachedSheet == nil,
              window === (listView?.window ?? sidebarView?.window), !Self.popoverShown(over: window),
              event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
              Self.isPageKey(event.charactersIgnoringModifiers),
              // Not while a label is being renamed there.
              !(window.firstResponder is NSText), region(of: window.firstResponder) == .sidebar,
              let listView else { return false }
        listView.keyDown(with: event)
        return true
    }

    /// M on Today goes to the Inbox wherever the keyboard is (the
    /// sidebar, after a click on Today), not only when Today has it.
    func inboxKeyFromToday(_ event: NSEvent, model: AppModel) -> Bool {
        guard model.showsToday, event.charactersIgnoringModifiers?.lowercased() == "m",
              event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
              let window = event.window, window.attachedSheet == nil,
              window === (listView?.window ?? sidebarView?.window), !Self.popoverShown(over: window),
              !(window.firstResponder is NSText), region(of: window.firstResponder) != .search else { return false }
        model.showInbox()
        return true
    }

    /// ⌘+ (and ⌘=, the same key without Shift) and ⌘− in the mail
    /// window, as in a browser.
    func textSizeKey(_ event: NSEvent, model: AppModel) -> Bool {
        guard event.modifierFlags.intersection([.command, .control, .option]) == .command,
              let key = event.charactersIgnoringModifiers, ["+", "=", "-"].contains(key),
              let window = event.window, window === (listView?.window ?? sidebarView?.window) else { return false }
        model.stepText(bigger: key != "-")
        return true
    }

    /// One window: the keys of an open conversation. True when `event`
    /// was one of them and has been dealt with.
    func conversationKey(_ event: NSEvent, model: AppModel) -> Bool {
        // A picker over the window (labels, a reminder) has the keys:
        // its Esc closes it, not the conversation under it.
        if let window = event.window, Self.popoverShown(over: window) { return false }
        if opensPageItem(event, model: model) { return true }
        guard model.showsConversation, let window = event.window, window.attachedSheet == nil,
              window === (listView?.window ?? sidebarView?.window),
              event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        // Not while a field has the keyboard (the search, Ask Kaluta).
        let responder = window.firstResponder
        let place = region(of: responder)
        guard place == .reader || place == .list || ThreadTableView.isIdle(responder, in: window) else { return false }
        let action = ConversationKey.action(keyCode: event.keyCode, characters: event.charactersIgnoringModifiers)
        // On a page that is not mail only Esc is the window's; the rest
        // are the open page's own.
        guard model.isMailPage || action == .close else { return false }
        switch action {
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

extension FocusCycle {
    /// A page that is not a mailbox (tasks, the guide, facts,
    /// contacts): Return opens what is selected in the list's place. A
    /// mailbox's own table does this for mail.
    func opensPageItem(_ event: NSEvent, model: AppModel) -> Bool {
        guard !model.isMailPage, !model.conversationOpen, model.pageSelection != nil,
              event.keyCode == 36 || event.keyCode == 76,
              event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
              let window = event.window, window.attachedSheet == nil,
              window === (listView?.window ?? sidebarView?.window),
              // Not from a field: Return there is the field's.
              !(window.firstResponder is NSText) else { return false }
        model.openConversation()
        return true
    }
}

/// The bar over a conversation open in place: *Esc Inbox*, *3 of 11*,
/// *Next: Emerson Silva*. It stands in for seeing the list.
struct PlaceBar: View {
    @Environment(AppModel.self) private var model
    let place: Place
    /// Over a conversation the bar keeps to the reading column; over
    /// another page it starts where the page does.
    var reading = true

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
        .padding(.horizontal, reading ? Space.xxl : Space.xl)
        .padding(.vertical, Space.m)
        .frame(maxWidth: reading ? Measure.reading + Space.xxl * 2 : .infinity)
        .frame(maxWidth: .infinity)
    }
}
