import SwiftUI

/// Every action a workflow offers (spec §14.13, *One command layer*). Each
/// is named once and has one implementation, which its key, its button,
/// VoiceOver's actions and, next, voice all call. The same verb has the
/// same key in every workflow.
enum WorkflowCommand: String, CaseIterable, Identifiable {
    /// Return (or Enter) outside an item: go on (start reading, make the
    /// task, write it). In an item Return is always Reply.
    case primary
    /// ⌘Return: send the email on screen.
    case send
    /// ⌥⌘Return: send and keep the conversation's task open.
    case sendKeepTask
    /// E: archive, done, let it go, read and next.
    case done
    /// T: make a task.
    case task
    /// L: later (leave in the Inbox, tomorrow, check again, keep).
    case later
    /// B (Gmail's Snooze): remind me later (Triage); then 1–3 pick when.
    case remind
    /// S: skip for now; the item moves to the end of the set.
    case skip
    /// Return (or Enter) and R in an item: reply, wherever there is one
    /// (a nudge is a reply). Return never does anything else in an item.
    case replyNow
    /// A: reply to everyone on the email (when anyone else is), as in the
    /// mail list.
    case replyAll
    /// O: open in full, or back to the summary (Weekly reading); show or
    /// hide the evidence (Teach Kaluta); the email in its own window, with
    /// its formatting (Triage).
    case openInFull
    /// C: the conversation's other messages, opened on the card above the
    /// email, or closed again (Triage, Replies, Tasks, Waiting on others).
    /// Where there is a code (Agents) C copies it.
    case conversation
    /// P and N: the conversation's previous or next message, opened on the
    /// card and answered by Reply (Gmail's keys). N past the last earlier
    /// message is the card's email again.
    case previousMessage, nextMessage
    /// F: forward the email (or the conversation's message opened on the
    /// card) in a composer.
    case forward
    /// W: edit before deciding (Teach Kaluta's rules).
    case edit
    /// G: the conversation in Gmail, in the browser (a Gmail account).
    case openInGmail
    /// ⌘.: drop what Kaluta wrote and go back to the item (writing).
    case discard
    /// I: back to the Inbox (Weekly reading).
    case backToInbox
    /// ⌘E: clear the bucket (Weekly reading): the rest of it read.
    case clearBucket
    /// C: copy the code (Agents).
    case copyCode
    /// ⌫: reject, don't send.
    case reject
    /// 1–3: pick one of Kaluta's answers.
    case pick1, pick2, pick3
    /// 4 and 5: *Remind me later*'s further times (next month, a day).
    case pick4, pick5
    /// Y, Q, D and X: the state a campaign's reply puts its person in
    /// (agreed, a question owed, declined, asked to stop); the same key
    /// again takes it back (the campaigns' round).
    case markAgreed, markQuestion, markDeclined, markStop
    /// /: tell Kaluta what to say.
    case tellKaluta
    /// ⇧Return: skip the question Kaluta asked (a [blank] stands for it).
    case skipQuestion
    /// A file to go with the email (the final screen).
    case attach
    /// Copy someone on the reply (⇧⌘C): the Cc line.
    case addCc
    /// Hold the times the email offers on the user's calendar (⇧⌘H).
    case holdTimes
    /// ⌘/ on the email Kaluta wrote: the keyboard goes to *Tell Kaluta
    /// what to change…*, so an instruction is never typed into the email.
    case tellChange
    /// M: write or change the task's note (Tasks).
    case note
    /// The words typed are the email, as written: no drafting.
    case ownWords
    /// ⌘G on *What do you want to say?*: Kaluta generates the email from
    /// what was typed, or, with nothing typed, the reply it finds likely;
    /// it may still ask. Never ⌘Return, which sends everywhere.
    case firstPass
    /// Esc: back one step; from an item, back to Mail.
    case back
    /// ?: every key the screen answers, grouped (as Gmail's ?).
    case showKeys
    /// Answers aloud and on screen what is left of the set.
    case whatsLeft
    /// Answers which workflow and item this is.
    case whereAmI

    var id: String { rawValue }

    /// The key as drawn on its control; nil for commands with no key.
    var keyLabel: String? {
        switch self {
        case .primary: "Return"
        case .send: "⌘Return"
        case .sendKeepTask: "⌥⌘Return"
        case .done: "E"
        case .task: "T"
        case .later: "L"
        case .remind: "B"
        case .skip: "S"
        case .replyNow: "Return"
        case .openInFull: "O"
        case .conversation: "C"
        case .forward: "F"
        case .previousMessage: "P"
        case .showKeys: "?"
        case .nextMessage: "N"
        case .replyAll: "A"
        case .edit: "W"
        case .openInGmail: "G"
        case .discard: "⌘."
        case .backToInbox: "I"
        case .clearBucket: "⌘E"
        case .copyCode: "C"
        case .reject: "⌫"
        case .pick1: "1"
        case .pick2: "2"
        case .pick3: "3"
        case .pick4: "4"
        case .pick5: "5"
        case .tellKaluta: "/"
        case .markAgreed: "Y"
        case .markQuestion: "Q"
        case .markDeclined: "D"
        case .markStop: "X"
        case .skipQuestion: "⇧Return"
        case .attach: "⇧⌘A"
        case .addCc: "⇧⌘C"
        case .holdTimes: "⇧⌘H"
        case .tellChange: "⌘/"
        case .note: "M"
        case .back: "Esc"
        // Where it is offered (the answers, *What do you want to say?*):
        // the words as written, to read before sending. Not ⌘Return,
        // which sends them.
        case .ownWords: "⇧⌘M"
        case .firstPass: "⌘G"
        case .whatsLeft, .whereAmI: nil
        }
    }

    /// The single-character keys, by character.
    private static let characters: [Character: WorkflowCommand] = [
        "e": .done, "t": .task, "l": .later, "b": .remind, "s": .skip, "r": .replyNow, "o": .openInFull, "w": .edit, "g": .openInGmail, "a": .replyAll,
        "f": .forward, "p": .previousMessage, "n": .nextMessage, "?": .showKeys,
        "i": .backToInbox, "c": .copyCode, "m": .note,
        "y": .markAgreed, "q": .markQuestion, "d": .markDeclined, "x": .markStop,
        "1": .pick1, "2": .pick2, "3": .pick3, "4": .pick4, "5": .pick5, "/": .tellKaluta,
    ]

    /// The command a key press means, if any. Single keys count only with
    /// no modifier held (as in the mail list, design system *Keys*).
    static func command(key: KeyEquivalent, characters: String, modifiers: EventModifiers) -> WorkflowCommand? {
        switch key {
        case .return, .enter:
            if modifiers.contains(.command) { return modifiers.contains(.option) ? .sendKeepTask : .send }
            if modifiers == .shift { return .skipQuestion }
            return modifiers.isEmpty ? .primary : nil
        case .delete, .deleteForward: return modifiers.isEmpty ? .reject : nil
        case .escape: return .back
        default: break
        }
        if modifiers == .command, characters.lowercased() == "e" { return .clearBucket }
        if modifiers == .command, characters.lowercased() == "g" { return .firstPass }
        if modifiers == .command, characters == "/" { return .tellChange }
        if modifiers == [.command, .shift], characters.lowercased() == "m" { return .ownWords }
        if modifiers == [.command, .shift], characters.lowercased() == "a" { return .attach }
        if modifiers == [.command, .shift], characters.lowercased() == "c" { return .addCc }
        if modifiers == [.command, .shift], characters.lowercased() == "h" { return .holdTimes }
        guard modifiers.isDisjoint(with: [.command, .control, .option]),
              let c = characters.lowercased().first, characters.count == 1 else { return nil }
        return Self.characters[c]
    }

    /// The command's name in `kind`: the label on its control, and what
    /// VoiceOver and voice call it. Workflows that name the primary action
    /// by the item (Reply, Make the task) pass their own title.
    func title(in kind: WorkflowKind) -> String {
        switch self {
        case .primary: "Continue"
        case .send: "Send"
        case .sendKeepTask: "Send, keep the task open"
        case .done:
            switch kind {
            case .triage, .replies: "Archive"
            case .campaign: "No answer needed"
            case .tasks, .agents: "Done"
            case .waiting: "Let it go"
            case .reading: "Read, next"
            case .teach: "Accept"
            case .followups: "No follow-up"
            }
        case .task: "Make a task"
        case .later:
            switch kind {
            case .triage: "Later"
            case .tasks: "Tomorrow"
            case .waiting: "Check again later"
            case .reading: "Keep for later"
            case .followups, .campaign: "Tomorrow"
            default: "Later"
            }
        case .remind: "Remind me later"
        case .skip: "Skip for now"
        case .replyNow: kind == .waiting ? "Nudge" : "Reply"
        case .openInFull:
            switch kind {
            case .teach: "Show the evidence"
            case .reading: "Open in full"
            default: "Open the email"
            }
        case .conversation: "Show the conversation"
        case .forward: "Forward"
        case .previousMessage: "Previous message"
        case .showKeys: "Show or hide these keys"
        case .nextMessage: "Next message"
        case .edit: "Edit…"
        case .openInGmail: "Open in Gmail"
        case .replyAll: "Reply all"
        case .discard: "Discard"
        case .backToInbox: "Back to the Inbox"
        case .clearBucket: "Clear the bucket"
        case .copyCode: "Copy the code"
        case .reject: kind == .agents ? "Don't send" : "Reject"
        case .pick1: "First answer"
        case .pick2: "Second answer"
        case .pick3: "Third answer"
        case .pick4: "Fourth choice"
        case .pick5: "Fifth choice"
        case .tellKaluta: "Tell Kaluta what to say"
        case .markAgreed: "Mark agreed"
        case .markQuestion: "Mark a question owed"
        case .markDeclined: "Mark declined"
        case .markStop: "Mark asked to stop"
        case .skipQuestion: "Skip the question"
        case .attach: "Attach a file"
        case .addCc: "Add Cc"
        case .holdTimes: "Hold these times"
        case .tellChange: "Tell Kaluta what to change"
        case .note: "Add a note"
        case .ownWords: "Write it myself"
        case .firstPass: "Generate the email"
        case .back: "Back"
        case .whatsLeft: "What's left?"
        case .whereAmI: "Where am I?"
        }
    }
}

/// A command as one item offers it: its title for this item, and how its
/// control looks in the decision bar.
struct WorkflowAction: Identifiable, Equatable {
    let command: WorkflowCommand
    let title: String
    var style: WorkflowButton.Style = .plain
    /// Shown as a control; hidden ones still answer their key and VoiceOver.
    var shown = true
    /// Kaluta suggests this one (Triage): marked on its control.
    var suggested = false
    /// What it acts on the email with (Reply all, Forward): a quieter
    /// group at the bar's right, apart from the decisions.
    var onEmail = false
    /// Offered but not possible for this email (greyed out, its key does
    /// nothing), and why: its place in the bar never moves.
    var unavailable: String?

    var id: String { command.id }
}

extension KeyEquivalent {
    /// The Enter key (the keypad's, or fn-Return): wherever Return acts,
    /// Enter acts the same.
    static let enter = KeyEquivalent("\u{3}")

    /// Return or Enter.
    var isReturn: Bool { self == .return || self == .enter }
}
