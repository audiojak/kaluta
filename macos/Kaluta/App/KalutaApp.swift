import SwiftUI
import os

@main
struct KalutaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel(core: KalutaApp.makeCore(), defaults: KalutaApp.defaults)
    @State private var updater = Updater()

    /// A test host or scratch run (demo data, throwaway preferences).
    static var isolated: Bool { CoreClient.isRunningTests || CoreClient.isScratchRun }

    init() {
        // Before any scene exists (see NSWindow.refuseFrameAutosave).
        if CoreClient.isRunningTests || CoreClient.isScratchRun { NSWindow.refuseFrameAutosave() }
    }

    var body: some Scene {
        WindowGroup("Kaluta", id: "main") {
            MainWindow()
                .environment(model)
                .onAppear { appDelegate.model = model }
        }
        .defaultSize(width: 1200, height: 760)
        // Test and scratch runs share the app's saved window state with
        // the user's own Kaluta: a scratch run that closed its window made
        // the next launch open with none. They neither save nor restore it.
        .restorationBehavior(Self.isolated ? .disabled : .automatic)
        // Restored state with no mail window (it was closed before quitting,
        // or only a message window was open) launched the app windowless.
        .defaultLaunchBehavior(.presented)
        .commands {
            MailCommands(model: model)
            // View › Show/Hide Sidebar (⌃⌘S): without it the shortcut the
            // narrow window relies on did nothing (oagc-0y3a.15).
            SidebarCommands()
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { updater.checkForUpdates() }
                    .disabled(!updater.canCheckForUpdates)
            }
            CommandGroup(after: .appSettings) {
                AccountsCommands(model: model)
            }
        }

        WindowGroup("New Message", id: "compose", for: ComposeRequest.self) { $request in
            if let request {
                ComposerView(request: request)
                    .environment(model)
            }
        }
        .defaultSize(width: 760, height: 760)
        .commandsRemoved()

        WindowGroup("Message", id: "thread", for: ThreadWindowRequest.self) { $request in
            if let request {
                ThreadWindow(request: request)
                    .environment(model)
            }
        }
        .defaultSize(width: 760, height: 680)
        .commandsRemoved()

        Window("Keyboard Shortcuts", id: "shortcuts") {
            KeyboardShortcutsView()
        }
        .windowResizability(.contentSize)

        Window("Routines", id: "routines") {
            RoutinesWindow()
                .environment(model)
        }
        .defaultSize(width: 980, height: 720)

        // Clean Up (spec §14.12): the open account's mail in bulk.
        Window("Clean Up", id: "cleanup") {
            CleanUpWindow()
                .environment(model)
        }
        .defaultSize(width: 1180, height: 760)

        // Listed in the Window menu; kept for diagnosing sync (decision 4).
        Window("Sync Debugger", id: "sync-debugger") {
            SyncDebuggerView()
                .environment(model)
        }
        .defaultSize(width: 900, height: 720)

        Settings {
            SettingsView()
                .environment(model)
                .environment(updater)
        }
    }

    /// The app's preferences; a throwaway suite when hosting tests, so the
    /// remembered account is never read or changed by a test run.
    private static let defaults: UserDefaults = CoreClient.appDefaults()

    private static func makeCore() -> CoreClient? {
        do {
            // Snapshots and automation point the app at a throwaway data
            // directory (`-KalutaDataDirectory /tmp/x`) so they can never
            // open, or start syncing, the user's real accounts.
            // Hosting unit tests, the app itself must never open the user's
            // accounts, read their Keychain items or start a real sync: it
            // gets a fresh scratch directory like any snapshot run.
            let scratch = CoreClient.isRunningTests
                ? CoreClient.testScratchRoot.appending(path: "test-host-\(UUID().uuidString)").path
                : nil
            if let override = scratch ?? UserDefaults.standard.string(forKey: "KalutaDataDirectory"), !override.isEmpty {
                let dir = URL(filePath: override, directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                return try CoreClient(dataDirectory: dir, logDirectory: dir.appending(path: "Logs"),
                                      secrets: CoreClient.defaultSecrets())
            }
            // The first launch takes over what OpenAGC left (ADR 0017); a
            // development build has nothing of OpenAGC's to take.
            guard CoreClient.devBuild || OpenAGCMigration.runAtLaunch() else { exit(0) }
            return try CoreClient(dataDirectory: CoreClient.defaultDataDirectory(),
                                  logDirectory: CoreClient.defaultLogDirectory())
        } catch {
            Logger(subsystem: "org.kaluta.Kaluta", category: "app")
                .fault("core failed to start: \(String(describing: error), privacy: .public)")
            return nil
        }
    }
}

/// Menu commands for mail (spec §14.6). Reply and Forward act on the
/// thread being read.
struct MailCommands: Commands {
    let model: AppModel
    /// Set only while the main window is key, so a shortcut typed in a
    /// composer (⌘⌫ deletes to line start there) never acts on the
    /// selection behind it.
    @FocusedValue(\.isMailWindow) private var isMailWindow
    /// Set while the Clean Up window is key: ⌘Z undoes its actions too.
    @FocusedValue(\.isCleanUpWindow) private var isCleanUpWindow
    /// Set while a message window is key: Reply and Forward answer it.
    @FocusedValue(\.messageWindowReader) private var windowReader
    @Environment(\.openWindow) private var openWindow

    private var mailKey: Bool { isMailWindow == true && model.isMailOpen }
    /// Edit › Undo acts on the open account's mail actions here.
    private var undoKey: Bool { mailKey || (isCleanUpWindow == true && model.isMailOpen) }
    /// The mail view is on screen: not the start screen, a workflow or
    /// Review mode, whose own keys act on their items, never on the list
    /// behind them.
    private var mailShown: Bool { mailKey && !model.showsWorkflows && !model.showsToday && model.reviewMode == nil }
    private var noTargets: Bool { !mailShown || model.actionTargets.isEmpty }
    /// The message Reply and Forward act on: in a message window, its own
    /// conversation's; else the one being read in the mail window.
    private var replyTarget: String? {
        if let windowReader { return model.isMailOpen ? windowReader.replyTargetMessageID : nil }
        return mailShown ? model.replyTargetMessageID : nil
    }
    private var noReplyTarget: Bool { replyTarget == nil }

    /// A reply from a message window answers no task: only the task list's does.
    private func reply(all: Bool) {
        guard let id = replyTarget else { return }
        model.compose(.reply(messageID: id, all: all, task: windowReader == nil ? model.answeringTaskID : nil))
    }

    private func forward() {
        guard let id = replyTarget else { return }
        model.compose(.forward(messageID: id, task: windowReader == nil ? model.answeringTaskID : nil))
    }

    /// The sheet belongs to the mail window: that comes forward (or back)
    /// first, and its picture is taken before the sheet covers it.
    private func report(_ kind: FeedbackKind) {
        if let main = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") == true }) {
            main.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: "main")
        }
        Task { await model.openFeedback(kind) }
    }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Message") { model.compose(.new(to: nil)) }
                .keyboardShortcut("n")
                .disabled(model.isArchive)
                .hoverHelp(model.isArchive ? AppModel.cannotSendReason : "")
        }
        // Mail actions undo per account; text being edited keeps its own
        // undo (spec §14.6a).
        CommandGroup(replacing: .undoRedo) {
            Button(undoKey ? model.undo.undoTitle(in: model.openAccountID) : "Undo") {
                model.undoCommand(mailWindowKey: undoKey)
            }
            .keyboardShortcut("z")
            Button(undoKey ? model.undo.redoTitle(in: model.openAccountID) : "Redo") {
                model.redoCommand(mailWindowKey: undoKey)
            }
            .keyboardShortcut("z", modifiers: [.command, .shift])
        }
        CommandGroup(after: .textEditing) {
            Button("Search Mail") { model.focusSearch() }
                .keyboardShortcut("f")
                .disabled(!mailKey)
        }
        CommandGroup(replacing: .help) {
            Button("Keyboard Shortcuts") { openWindow(id: "shortcuts") }
                .keyboardShortcut("/", modifiers: [.command, .shift])
            Link("Kaluta on GitHub", destination: URL(string: "https://github.com/audiojak/kaluta")!)
            Divider() // menu
            // An email from the open account, read before it is sent (spec §17.1).
            Button("Report a Bug…") { report(.bug) }
                .keyboardShortcut("b", modifiers: [.command, .option])
            Button("Suggest a Feature…") { report(.idea) }
                .keyboardShortcut("b", modifiers: [.command, .option, .shift])
        }
        CommandGroup(after: .windowList) {
            // As Mail's Message Viewer: the mail window back after closing it.
            Button("Mail") {
                if let main = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") == true }) {
                    main.makeKeyAndOrderFront(nil)
                } else {
                    openWindow(id: "main")
                }
            }
            // ⌘0 is View › Dashboard's while the mail window has the
            // keyboard and workflows are on (spec §14.13); here it brings
            // the window back, which matters only when it does not.
            .keyboardShortcut(model.workflowsEnabled && mailKey ? nil : KeyboardShortcut("0"))
            Button("Routines") { openWindow(id: "routines") }
                .keyboardShortcut("r", modifiers: [.command, .option])
        }
        CommandGroup(before: .sidebar) {
            if model.workflowsEnabled {
                // The Dashboard and the mail view (spec §14.13).
                Button("Today") { model.workflowSession = nil; model.showStart() }
                    .keyboardShortcut("0")
                    .disabled(!mailKey || model.showsToday || model.showsWorkflows && model.workflowSession == nil)
                Button("Mail") { model.showMail() }
                    .keyboardShortcut("0", modifiers: [.command, .option])
                    .disabled(!mailKey || !(model.showsWorkflows || model.showsToday))
                Divider() // menu
            }
            // From Today too, which they leave as a click on the row does;
            // on a task form ⌘1–⌘3 add the email to a task it may belong
            // to (spec §14.8).
            ForEach(Array(Self.mailboxShortcuts.enumerated()), id: \.offset) { index, item in
                Button(item.title) { model.chooseMailbox(item.id) }
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))))
                    .disabled(!mailKey || !model.placeKeysWork)
                    .hoverHelp("Go to \(item.title) (⌘\(index + 1))")
            }
            Divider() // menu
            // The sidebar's other places, in its order.
            ForEach(Self.pageShortcuts, id: \.id) { page in
                Button(page.title) { model.chooseMailbox(page.id) }
                    .keyboardShortcut(page.key, modifiers: page.modifiers)
                    .disabled(!mailKey || !model.placeKeysWork)
                    .hoverHelp("Go to \(page.title) (\(page.keys))")
            }
            Divider() // menu
            // The list's and the reader's text, as in a browser.
            Button("Make Text Bigger") { model.stepText(bigger: true) }
                .keyboardShortcut("+")
                .disabled(!mailKey || model.textStep(bigger: true) == nil)
                .hoverHelp("Make the mail list's and the message's text bigger (⌘+)")
            Button("Make Text Smaller") { model.stepText(bigger: false) }
                .keyboardShortcut("-")
                .disabled(!mailKey || model.textStep(bigger: false) == nil)
                .hoverHelp("Make the mail list's and the message's text smaller (⌘−)")
            Button("Actual Text Size") { model.textScale = 1 }
                .disabled(!mailKey || model.textScale == 1)
                .hoverHelp("Put the mail list's and the message's text back to its usual size")
            Divider() // menu
            Button("Check for New Mail") { model.core?.syncNow() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(!mailKey)
            Divider() // menu
        }
        // As Mail's Mailbox menu; Clean Up has no shortcut (used rarely).
        CommandMenu("Mailbox") {
            Button("Clean Up Mailbox…") { openWindow(id: "cleanup") }
                .disabled(!model.canCleanUp)
        }
        CommandMenu("Message") {
            Button("Reply") { reply(all: false) }
                .keyboardShortcut("r")
                .disabled(noReplyTarget || model.isArchive)
                .hoverHelp(model.isArchive ? AppModel.cannotSendReason : "")
            Button("Reply All") { reply(all: true) }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(noReplyTarget || model.isArchive)
                .hoverHelp(model.isArchive ? AppModel.cannotSendReason : "")
            Button("Forward") { forward() }
                .keyboardShortcut("f", modifiers: [.command, .shift])
                .disabled(noReplyTarget || model.isArchive)
                .hoverHelp(model.isArchive ? AppModel.cannotSendReason : "")
            Divider() // menu
            // N and P in an open conversation (single keys are the
            // list's, so the menu shows none: they would take typing).
            Button("Next Message in the Conversation") { model.reader.stepMessage(by: 1) }
                .disabled(!model.showsConversation)
                .hoverHelp(model.showsConversation ? "Open the message after the one being read (N)" : "Open a conversation first")
            Button("Previous Message in the Conversation") { model.reader.stepMessage(by: -1) }
                .disabled(!model.showsConversation)
                .hoverHelp(model.showsConversation ? "Open the message before the one being read (P)" : "Open a conversation first")
            Divider() // menu
            Button("Archive") { model.archiveSelection() }
                .keyboardShortcut("a", modifiers: [.command, .control])
                .disabled(noTargets)
            Button("Move to Inbox") { model.moveSelectionToInbox() }
                .keyboardShortcut("i", modifiers: [.command, .control])
                .disabled(noTargets || model.selectedMailboxID == "INBOX")
            // The selected conversation in Gmail, in the browser (⇧⌘O; a
            // message window's toolbar has the same).
            Button("Open in Gmail") { model.selectedThreadID.map { model.openInGmail(threadID: $0) } }
                .keyboardShortcut("o", modifiers: [.command, .shift])
                .disabled(!mailShown || model.selectedThreadID.flatMap { model.gmailURL(threadID: $0) } == nil)
            Button("Move to Trash") { model.trashSelection() }
                // ⌫ is a workflow's Reject or Don't send there: a disabled
                // item would still take the key.
                .keyboardShortcut(mailShown ? KeyboardShortcut(.delete) : nil)
                .disabled(noTargets)
            Button(model.isSpamMailbox ? "Not Junk" : "Mark as Junk") { model.toggleJunkSelection() }
                .keyboardShortcut("j", modifiers: [.command, .shift])
                .disabled(noTargets || !model.canJunk)
            Divider() // menu
            Button("Mark as Read or Unread") { model.toggleReadSelection() }
                .keyboardShortcut("u", modifiers: [.command, .shift])
                .disabled(noTargets)
            Button("Star or Unstar") { model.toggleStarSelection() }
                .keyboardShortcut("l", modifiers: [.command, .shift])
                .disabled(noTargets)
            Divider() // menu
            Button("New Task from Email…") { Task { await model.openTaskDialog() } }
                .disabled(!mailKey || model.taskTarget == nil)
            // The reason field in the notice that asks why (W in the list).
            Button("Tell Kaluta Why") { model.reasonAsked += 1 }
                .disabled(!mailKey || model.reasonRequest == nil)
            Button("Create Tasks…") { Task { await model.openBulkTasks() } }
                .disabled(!mailKey || model.isTaskList || model.threads.rows.isEmpty)
            // From a search of Sent (spec §14.17): it reads, and sends nothing.
            Button("Make a Campaign from These…") { model.nameCampaign() }
                .disabled(!mailKey || model.campaignUnavailable != nil)
            // One ask to many, started here: reviewed before anything is sent.
            Button("New Campaign…") { model.newCampaign() }
                .disabled(!mailKey || model.newCampaignUnavailable != nil)
            // The campaigns' round: the day's replies, one at a time.
            Button("Answer Campaign Replies") { Task { await model.beginCampaignRound() } }
                .disabled(!mailKey || model.campaignRoundUnavailable != nil)
            // To those with no answer yet: reviewed before anyone is written to.
            Button("Follow Up on This Campaign…") { Task { await model.beginCampaignFollowUp() } }
                .disabled(!mailKey || model.campaignFollowUpUnavailable != nil)
            Button("Stop the Campaign Mail Not Yet Sent") { Task { await model.stopCampaignQueue() } }
                .disabled(!mailKey || model.campaignStopUnavailable != nil)
            // The page of the person the conversation is with (spec §14.16).
            Button("Show Contact") { model.showContactOfSelection() }
                .disabled(!mailKey || model.taskTarget == nil)
            Divider() // menu
            // From every window, not only the mail window: it comes forward.
            // ⌘K: every command by name; what matches none is asked of the agent.
            Button("Command Palette…") { model.showPalette() }
                .keyboardShortcut("k")
                .disabled(!model.isMailOpen)
            Button("Ask \(AgentStore.assistantName)…") { model.focusAgentPrompt() }
                .keyboardShortcut("k", modifiers: [.command, .option])
                .disabled(!model.isMailOpen)
            Button(model.agent.isPresented ? "Hide Agent" : "Show Agent") { model.agent.isPresented.toggle() }
                .keyboardShortcut("i", modifiers: [.command, .option])
                .disabled(!mailKey)
            Divider() // menu
            // The reader's conversation, or a workflow's email.
            Button("Load Remote Images") { model.loadImagesOnScreen() }
                .keyboardShortcut("i", modifiers: [.command, .shift])
                .disabled(!mailKey || !model.canLoadImagesOnScreen)
        }
        TextFormattingCommands()
    }

    /// `⌘1`… in the View menu, in sidebar order.
    static let mailboxShortcuts: [(title: String, id: String)] = [
        ("Inbox", "INBOX"), ("Starred", "STARRED"), ("Sent", "SENT"),
        ("Drafts", "DRAFT"), ("Archive", "@archive"), ("Trash", "TRASH"),
    ]

    /// A sidebar place that is not a mailbox, and the keys that go to it.
    struct PageShortcut {
        let title: String
        let id: String
        let key: KeyEquivalent
        let modifiers: EventModifiers
        /// As the menu and the sidebar show it.
        let keys: String
    }

    /// The digits left after the mailboxes, in sidebar order; then a
    /// letter with ⌃⌘ for the two that the digits do not reach.
    static let pageShortcuts: [PageShortcut] = [
        .init(title: "Tasks", id: AppModel.tasksMailboxID, key: "7", modifiers: .command, keys: "⌘7"),
        .init(title: "Writing Guide", id: AppModel.guideMailboxID, key: "8", modifiers: .command, keys: "⌘8"),
        .init(title: "Facts", id: AppModel.factsMailboxID, key: "9", modifiers: .command, keys: "⌘9"),
        .init(title: "Contacts", id: AppModel.contactsMailboxID, key: "c", modifiers: [.control, .command], keys: "⌃⌘C"),
        .init(title: "What Kaluta Knows", id: AppModel.knowsMailboxID, key: "k", modifiers: [.control, .command], keys: "⌃⌘K"),
    ]

    /// The keys that go to a sidebar place, mailbox or page; nil without.
    static func shortcut(for id: String) -> String? {
        if let index = mailboxShortcuts.firstIndex(where: { $0.id == id }) { return "⌘\(index + 1)" }
        return pageShortcuts.first { $0.id == id }?.keys
    }
}

extension FocusedValues {
    /// True in the main mail window's scene.
    @Entry var isMailWindow: Bool?
}

/// Kaluta › Accounts: the avatar menu's items, with ⌃1–⌃9 (spec §7.7).
struct AccountsCommands: View {
    let model: AppModel
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Menu("Accounts") {
            AccountMenuItems(openSettings: { openSettings() })
                .environment(model)
        }
    }
}
