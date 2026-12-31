import AppKit
import SwiftUI

/// Something the mail window can be told to do: one definition for the
/// command palette (⌘K) and the list's single keys, so both name it and
/// run it the same way (design principle 15).
struct MailCommand: Identifiable {
    let id: String
    let title: String
    /// Its key as the palette shows it ("E", "⇧⌘R"), if it has one.
    var keys: String?
    /// The single key that runs it in the thread list, if any.
    var listKey: String?
    /// Why it cannot run now; the palette greys it out and says so.
    var unavailable: String?
    let run: @MainActor () -> Void
}

extension AppModel {
    /// Every command, in the order the palette lists them with nothing
    /// typed: acting on the selected mail first, then going places.
    var mailCommands: [MailCommand] {
        let none = actionTargets.isEmpty ? "Select a conversation first" : nil
        let noReply = isArchive ? Self.cannotSendReason : replyTargetMessageID == nil ? "Open a conversation first" : nil
        let noSend = isArchive ? Self.cannotSendReason : nil
        var commands: [MailCommand] = [
            MailCommand(id: "reply", title: "Reply", keys: "R", listKey: "r", unavailable: noReply) { self.reply(all: false) },
            MailCommand(id: "reply-all", title: "Reply All", keys: "A", listKey: "a", unavailable: noReply) {
                self.reply(all: true)
            },
            MailCommand(id: "forward", title: "Forward", keys: "F", listKey: "f", unavailable: noReply) { self.forward() },
            MailCommand(id: "archive", title: "Archive", keys: "E", listKey: "e", unavailable: none) {
                self.archiveSelection()
            },
            MailCommand(id: "trash", title: "Move to Trash", keys: "#", listKey: "#", unavailable: none) {
                self.trashSelection()
            },
            MailCommand(id: "read", title: "Mark as Read or Unread", keys: "U", listKey: "u", unavailable: none) {
                self.toggleReadSelection()
            },
            MailCommand(id: "star", title: "Star or Unstar", keys: "S", listKey: "s", unavailable: none) {
                self.toggleStarSelection()
            },
            MailCommand(id: "junk", title: isSpamMailbox ? "Not Junk" : "Mark as Junk", keys: "!", listKey: "!",
                        unavailable: none ?? (canJunk ? nil : "Not for mail you sent")) { self.toggleJunkSelection() },
            MailCommand(id: "inbox", title: "Move to Inbox", unavailable: none) { self.moveSelectionToInbox() },
            MailCommand(id: "watch",
                        title: !actionTargets.isEmpty && actionTargets.allSatisfy(watched.contains)
                            ? "Stop Telling Me About Replies" : "Tell Me When They Reply",
                        unavailable: none) { Task { await self.toggleWatchSelection() } },
            MailCommand(id: "task", title: "New Task from Email…", keys: "T", listKey: "t", unavailable: none) {
                Task { await self.openTaskDialog() }
            },
            // While the notice asks why a conversation came back to the
            // Inbox: W puts the cursor in its field, so the reason is never
            // typed at the list (design review 2026-12, J09-1).
            MailCommand(id: "why", title: "Tell Kaluta Why", keys: "W", listKey: "w",
                        unavailable: reasonRequest == nil ? "Nothing is asking why just now" : nil) {
                self.reasonAsked += 1
            },
            // In a long conversation: on to the next message, or back,
            // opening it (out of its fold if it is in one).
            MailCommand(id: "next-message", title: "Next Message in the Conversation", keys: "N", listKey: "n",
                        unavailable: showsConversation ? nil : "Open a conversation first") {
                self.reader.stepMessage(by: 1)
            },
            MailCommand(id: "previous-message", title: "Previous Message in the Conversation", keys: "P", listKey: "p",
                        unavailable: showsConversation ? nil : "Open a conversation first") {
                self.reader.stepMessage(by: -1)
            },
            MailCommand(id: "contact", title: "Show Contact", unavailable: taskTarget == nil ? "Select a conversation first" : nil) {
                self.showContactOfSelection()
            },
            MailCommand(id: "contacts", title: "Go to Contacts") { self.openContacts() },
            MailCommand(id: "tasks", title: "Create Tasks…", keys: "⇧T", listKey: "T") {
                Task { await self.openBulkTasks() }
            },
            MailCommand(id: "new", title: "New Message", keys: "C", listKey: "c", unavailable: noSend) {
                self.compose(.new(to: nil))
            },
            MailCommand(id: "search", title: "Search Mail", keys: "/", listKey: "/") { self.focusSearch() },
            MailCommand(id: "check", title: "Check for New Mail", keys: "⇧⌘N") { self.core?.syncNow() },
            MailCommand(id: "undo", title: undo.undoTitle(in: openAccountID), keys: "⌘Z",
                        unavailable: undo.canUndo(in: openAccountID) ? nil : "Nothing to undo") { self.undoMailAction() },
            MailCommand(id: "agent", title: agent.isPresented ? "Hide Agent" : "Show Agent", keys: "⌥⌘I") {
                self.agent.isPresented.toggle()
            },
            // As View › Show/Hide Sidebar: the split view answers it.
            MailCommand(id: "sidebar", title: "Show or Hide the Sidebar", keys: "⌃⌘S") {
                NSApp.sendAction(#selector(NSSplitViewController.toggleSidebar(_:)), to: nil, from: nil)
            },
        ]
        // From a search of Sent: the conversations become a campaign (spec §14.17).
        commands.append(MailCommand(id: "make-campaign", title: "Make a Campaign from These…",
                                    unavailable: campaignUnavailable) { self.nameCampaign() })
        // A campaign started here: its people, its message, the review (step C8).
        commands.append(MailCommand(id: "campaign-new", title: "New Campaign…",
                                    unavailable: newCampaignUnavailable) { self.newCampaign() })
        // The campaigns' round (spec §14.17): shown once there is a campaign.
        if !campaigns.list.isEmpty {
            commands.append(MailCommand(id: "campaign-round", title: "Answer Campaign Replies",
                                        unavailable: campaignRoundUnavailable) {
                Task { await self.beginCampaignRound() }
            })
            // A follow-up to those who have not answered: reviewed first.
            commands.append(MailCommand(id: "campaign-follow-up", title: "Follow Up on This Campaign…",
                                        unavailable: campaignFollowUpUnavailable) {
                Task { await self.beginCampaignFollowUp() }
            })
            // Stop what has not gone (ADR 0006 line 6 as amended).
            commands.append(MailCommand(id: "campaign-stop", title: "Stop the Campaign Mail Not Yet Sent",
                                        unavailable: campaignStopUnavailable) {
                Task { await self.stopCampaignQueue() }
            })
        }
        if groupingOffered {
            commands.append(MailCommand(id: "group", title: isGrouped ? "Show the List by Date" : "Group the List by What Is Needed",
                                        keys: "G", listKey: "g", unavailable: groupingUnavailable) { self.toggleGrouping() })
        }
        // Only while workflows are on: off, the window never shows one.
        commands += (workflowsEnabled ? WorkflowKind.all : []).map { kind in
            // From the mail view: the window shows a workflow only on the
            // Dashboard's side (`showsWorkflows`), so go there first.
            MailCommand(id: "workflow-\(kind)", title: "Start \(kind.title)") {
                self.showStart()
                Task { await self.beginWorkflow(kind) }
            }
        }
        commands += snippetCommands(paletteSnippets)
        // Every place in the sidebar (ADR 0028 line 9: it hides when the
        // window is narrow). Choosing one leaves Today, as a click does.
        if workflowsEnabled {
            commands.append(MailCommand(id: "go-today", title: "Go to Today", keys: "⌘0") {
                self.workflowSession = nil
                self.showStart()
            })
        }
        commands += [
            MailCommand(id: "text-bigger", title: "Make Text Bigger", keys: "⌘+",
                        unavailable: textStep(bigger: true) == nil ? "The text is at its largest" : nil) { self.stepText(bigger: true) },
            MailCommand(id: "text-smaller", title: "Make Text Smaller", keys: "⌘−",
                        unavailable: textStep(bigger: false) == nil ? "The text is at its smallest" : nil) { self.stepText(bigger: false) },
            MailCommand(id: "text-actual", title: "Actual Text Size",
                        unavailable: textScale == 1 ? "The text is at its actual size" : nil) { self.textScale = 1 },
        ]
        // One list with the View menu (ADR 0025): the same places, the same keys.
        commands += MailCommands.pageShortcuts.map { page in
            MailCommand(id: "go-\(page.id)", title: "Go to \(page.title)", keys: page.keys) { self.chooseMailbox(page.id) }
        }
        commands += (mailboxes.systemMailboxes + mailboxes.labels).map { mailbox in
            MailCommand(id: "go-\(mailbox.id)", title: "Go to \(mailbox.name)",
                        keys: MailCommands.shortcut(for: mailbox.id)) { self.chooseMailbox(mailbox.id) }
        }
        return commands
    }

    /// The command a single key in the thread list runs, if any.
    func listCommand(for key: String) -> MailCommand? {
        mailCommands.first { $0.listKey == key }
    }

    /// ⌘K: the command palette, in the mail window (brought forward).
    func showPalette() {
        if let main = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") == true }),
           NSApp.keyWindow !== main {
            main.makeKeyAndOrderFront(nil)
        }
        paletteShown = true
        Task { paletteSnippets = (try? await core?.snippets()) ?? [] }
    }

    /// The palette's last row: what was typed, asked of Kaluta.
    func askFromPalette(_ text: String) {
        agent.isPresented = true
        Task { await askAgent(text) }
    }
}

/// What the palette lists for what is typed: commands whose names match,
/// best first, then "Ask Kaluta" with the text.
struct PaletteModel {
    enum Row: Identifiable {
        case command(MailCommand)
        case ask(String)

        var id: String {
            switch self {
            case let .command(command): command.id
            case .ask: "ask"
            }
        }

        var title: String {
            switch self {
            case let .command(command): command.title
            case let .ask(text): "Ask Kaluta: \(text)"
            }
        }

        var unavailable: String? {
            if case let .command(command) = self { command.unavailable } else { nil }
        }
    }

    let rows: [Row]

    init(commands: [MailCommand], query: String) {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            rows = commands.map(Row.command)
            return
        }
        let ranked = commands.enumerated().compactMap { index, command in
            Self.rank(command.title, query).map { (rank: $0, index: index, command: command) }
        }
        .sorted { ($0.rank, $0.index) < ($1.rank, $1.index) }
        rows = ranked.map { Row.command($0.command) } + [.ask(query)]
    }

    /// How well a name matches what is typed: 0 it starts with it, 1 one
    /// of its words does, 2 it contains it; nil it does not match.
    static func rank(_ title: String, _ query: String) -> Int? {
        let title = title.lowercased(), query = query.lowercased()
        if title.hasPrefix(query) { return 0 }
        if title.split(separator: " ").contains(where: { $0.hasPrefix(query) }) { return 1 }
        return title.contains(query) ? 2 : nil
    }

    /// The first row Return can take: the best command that can run, else
    /// asking Kaluta.
    var firstRunnable: Int {
        rows.firstIndex { $0.unavailable == nil } ?? 0
    }

    /// The row ↑ or ↓ moves to from `index`, staying inside the list.
    func moved(from index: Int, by delta: Int) -> Int {
        rows.isEmpty ? 0 : min(max(index + delta, 0), rows.count - 1)
    }
}
