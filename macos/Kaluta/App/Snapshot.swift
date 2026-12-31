import AppKit
import SwiftUI
import WebKit
import os

/// Headless UI verification without Screen Recording permission: launched
/// with `-KalutaSnapshot /path.png`, the app renders its own main window
/// to a PNG and quits. Always pair it with `-KalutaDataDirectory <tmp>`
/// and `-KalutaDemo YES` so no real account is opened (see
/// scripts/snapshot.sh). Options (all user defaults, so also launch args):
///   -KalutaSnapshotDelay <seconds>     wait before capturing (default 3)
///   -KalutaSnapshotSelectFirst YES     select the first thread first
///   -KalutaSnapshotMailbox <id>        switch mailbox first
///   -KalutaSnapshotFollowUp <part>     a campaign's follow-up or first message under review:
///                                       people (a first message's), text, drafts or parts
///   -KalutaSnapshotSelectIndex <n>     select row n instead
///   -KalutaSnapshotAppearance dark|light
///   -KalutaSnapshotSearch <query>      type a search first
///   -KalutaSnapshotCompose new|reply|forward   open a composer and
///                                       capture it instead
///   -KalutaSnapshotAgentPrompt <text>  ask the agent first (use with
///                                       -KalutaFakeAgents YES)
///   -KalutaSnapshotProposal <summary>  show a sample approval card
///   -KalutaSnapshotWidth <points>      resize the main window first
///   -KalutaSnapshotHeight <points>     and make it this tall (a long page, whole)
///   -KalutaSnapshotArchive YES         archive the selection first (shows
///                                       the undo notice)
///   -KalutaSnapshotAgentPanel YES      open the empty agent column and
///                                       focus the prompt (suggestions)
///   -KalutaSnapshotRoutine <runner>    open the Routines window (creating
///                                       a routine if there is none) and
///                                       capture it
///   -KalutaSnapshotSyncDebugger YES    open the Sync Debugger and capture it
///   -KalutaSnapshotCleanUp <view>      open Clean Up on a view (sender,
///                                       people, subject, mailingList, time,
///                                       social, promotions, size) with its
///                                       largest group ticked, and capture it
///   -KalutaSnapshotCleanUpScope all    …on All Mail instead of the Inbox
///   -KalutaSnapshotCleanUpProgress YES …with a month of sample history on
///                                       the progress card
///   -KalutaSnapshotCleanUpCard YES     …capturing the progress card alone (the
///                                       sidebar's glass hides it)
///   -KalutaSnapshotCleanUpUnsubscribe one|all  …and ask to unsubscribe from
///                                       the largest group or every group (the
///                                       confirmation; never confirmed)
///   -KalutaSnapshotCleanUpArchive YES  …and archive the ticked group (the
///                                       undo notice)
///   -KalutaSnapshotCleanUpLoad loading|ask  …showing every header loading
///                                       (the band) or the question asked
///                                       without IMAP (the sheet), sample
///                                       numbers: the demo has no sync window
///   -KalutaSnapshotGuide category|decisions  run a learning pass with the
///                                       fake agent on the demo mailbox, accept
///                                       some proposals, and show the Writing
///                                       Guide (a category, or the decisions)
///   -KalutaSnapshotGuidePrompt banner|invite|ready  the writing guide's
///                                       invitation banner, or a prompt sheet
///   -KalutaSnapshotAgentMailbox create|agentmail|path|add|switcher|pane|verify|banner|agentmail-banner|domain|domain-ready|two
///                                       the Create an Agent Mailbox sheet (its
///                                       service step; AgentMail's email step;
///                                       with a service account: add or new, and
///                                       the add step), the switcher's sections
///                                       (printed to stderr) and the service-account
///                                       settings (a window of their own), or a
///                                       new mailbox (fake service) with its
///                                       verify sheet, its limits banner (or an
///                                       AgentMail one's), its
///                                       own-domain sheet, or a second agent on
///                                       the same service account (spec §7.9)
///   -KalutaSnapshotRulesServer sheet|status|error|facts|connect-connector|connect-token|connect-nourl|agents|reports
///                                       a new agent mailbox (fake service) with
///                                       a guide and facts: the Publish to a
///                                       Rules Server sheet with its list, its
///                                       Settings row publishing (sample status,
///                                       no server contacted) or failing, or its
///                                       Facts with the Share switch; Connect a
///                                       Cloud Agent with a sample connect code
///                                       or token, or for a server without a
///                                       public URL; or the row's cloud agents
///                                       (sample answers, spec §10.6)
///   -KalutaSnapshotTaskList YES        add demo tasks, show the task list
///                                       and select the first task
///   -KalutaSnapshotTask YES            open the task dialog on the selected
///                                       thread (use -KalutaFakeAgents YES)
///                                       and capture the sheet
///   -KalutaSnapshotFeedback bug|idea   open Report a Bug… or Suggest a Feature…
///                                       filled in, and capture the sheet (use
///                                       -KalutaSnapshotMode report);
///                                       -KalutaSnapshotFeedbackCover YES covers
///                                       part of its picture
///                                       -KalutaSnapshotFeedbackHideText NO leaves
///                                       its text showing;
///                                       -KalutaSnapshotFeedbackPicture <path>
///                                       also writes the picture as it would be sent
///   -KalutaSnapshotOpen YES             opens the selection in the list's
///                                       place (ADR 0028)
///   -KalutaSnapshotMessageKeys ppn     with -KalutaSnapshotOpen: press N and P
///                                       in the open conversation, in that order
///   -KalutaSnapshotTextSteps 2         ⌘+ pressed twice before the picture
///                                       ("m1": ⌘− once)
///   -KalutaSnapshotCommandHeld YES     the sidebar as it is while ⌘ is held
///   -KalutaSnapshotReader <path>       also write the reader's page (its web
///                                       view's own picture) and print where it
///                                       is scrolled to and what is open
///   -KalutaSnapshotNeeds YES           wait for the demo's triage suggestions,
///                                       so rows carry their Answer, Decide and
///                                       Read tags
///   -KalutaSnapshotMode pdf            draw through AppKit's PDF (print) path
///   -KalutaSnapshotMode report         capture as Report a Bug… does (the
///                                       window server's picture of this window)
///   -KalutaSnapshotMode layer          render the CALayer tree instead
///                                       (catches layer-only SwiftUI content)
@MainActor
enum Snapshot {
    private static let logger = Logger(subsystem: "org.kaluta.Kaluta", category: "snapshot")

    /// A snapshot run: no prompts that would cover what is captured.
    static var isRequested: Bool { UserDefaults.standard.string(forKey: "KalutaSnapshot") != nil }

    /// The walk's pictures (scripts/shots/walk.sh), where the script's
    /// shell may not picture the screen: with `-KalutaWalkShots DIR` on
    /// the demo, the app writes its own visible windows to
    /// `DIR/NAME-<n>.png`, front first, then `DIR/NAME.done`, each time
    /// the notification `org.kaluta.walk.shot` names a picture. The
    /// folder is fixed at launch and the name is cut to letters, digits
    /// and hyphens, so a notification cannot write anywhere else.
    /// `-KalutaWalkMailbox <id>` shows that place first.
    private static var walkObserver: NSObjectProtocol?

    static func walkShotsIfRequested(delegate: AppDelegate) {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: "KalutaDemo"), let folder = defaults.string(forKey: "KalutaWalkShots") else { return }
        let directory = URL(filePath: folder, directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // -KalutaWalkMailbox <id>: the walk starts at a place no key or
        // name reaches (a campaign's page), once the demo is seeded.
        if let mailbox = defaults.string(forKey: "KalutaWalkMailbox") {
            Task { @MainActor in
                for _ in 0 ..< 300 where !isOpen(delegate.model?.accountState) {
                    try? await Task.sleep(for: .milliseconds(100))
                }
                // The demo's campaign is seeded just after the account opens.
                try? await Task.sleep(for: .seconds(3))
                delegate.model?.chooseMailbox(mailbox)
            }
        }
        walkObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("org.kaluta.walk.shot"), object: nil, queue: .main
        ) { note in
            let name = String((note.object as? String ?? "").filter { $0.isLetter || $0.isNumber || $0 == "-" }.prefix(80))
            guard !name.isEmpty else { return }
            Task { @MainActor in
                let front = NSApp.keyWindow?.windowNumber
                let windows = NSApp.windows
                    .filter { $0.isVisible && $0.frame.width > 1 }
                    .sorted { ($0.windowNumber == front ? 0 : 1, $0.windowNumber) < ($1.windowNumber == front ? 0 : 1, $1.windowNumber) }
                var count = 0
                for window in windows {
                    var image: CGImage?
                    do {
                        image = try await WindowCapture.composited(window)
                    } catch {
                        // The picture then misses what only the window server draws.
                        FileHandle.standardError.write(Data("walk shot \(name): drawn, not composited (\(error)); frame \(window.frame)\n".utf8))
                        image = WindowCapture.drawn(window)
                    }
                    guard let image, let png = WindowCapture.png(image) else { continue }
                    count += 1
                    try? png.write(to: directory.appending(path: "\(name)-\(count).png"))
                }
                try? Data("\(count)\n".utf8).write(to: directory.appending(path: "\(name).done"))
            }
        }
    }

    static func scheduleIfRequested(delegate: AppDelegate) {
        let defaults = UserDefaults.standard
        walkShotsIfRequested(delegate: delegate)
        guard let path = defaults.string(forKey: "KalutaSnapshot") else { return }
        let delay = defaults.object(forKey: "KalutaSnapshotDelay") as? Double
            ?? Double(defaults.string(forKey: "KalutaSnapshotDelay") ?? "") ?? 3
        switch defaults.string(forKey: "KalutaSnapshotAppearance") {
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        default: break
        }
        Task { @MainActor in
            // A slow start (a cold build, a busy machine): wait for the
            // app's model rather than capture a window without one.
            for _ in 0..<300 where !Self.isOpen(delegate.model?.accountState) {
                try? await Task.sleep(for: .milliseconds(100))
            }
            // Some AppKit animations (split view items) only run in the
            // active app.
            NSApp.activate()
            let width = Double(defaults.string(forKey: "KalutaSnapshotWidth") ?? "")
            let height = Double(defaults.string(forKey: "KalutaSnapshotHeight") ?? "")
            if width != nil || height != nil,
               let main = NSApp.windows.first(where: { $0.isVisible && !($0 is NSPanel) }) {
                var frame = main.frame
                if let width { frame.size.width = width }
                // Taller from the top edge down, so the title bar stays put.
                if let height {
                    frame.origin.y += frame.size.height - height
                    frame.size.height = height
                }
                // Never saved into the user's preferences.
                AppDelegate.forgetWindowState(main)
                main.setFrame(frame, display: true)
            }
            try? await Task.sleep(for: .seconds(delay / 2))
            if let mailbox = defaults.string(forKey: "KalutaSnapshotMailbox") {
                // From Today too (the workflow demo starts there).
                delegate.model?.chooseMailbox(mailbox)
                try? await Task.sleep(for: .milliseconds(500))
            }
            if let query = defaults.string(forKey: "KalutaSnapshotSearch") {
                delegate.model?.searchText = query
                try? await Task.sleep(for: .milliseconds(500))
            }
            if let rows = delegate.model?.threads.rows, !rows.isEmpty {
                if let index = Int(defaults.string(forKey: "KalutaSnapshotSelectIndex") ?? ""), rows.indices.contains(index) {
                    delegate.model?.selectedThreadID = rows[index].id
                } else if defaults.bool(forKey: "KalutaSnapshotSelectFirst") {
                    delegate.model?.selectedThreadID = rows[0].id
                }
            }
            // The rows' tags for what they need: wait for the demo's triage
            // job to have written its suggestions.
            if defaults.bool(forKey: "KalutaSnapshotNeeds"), let model = delegate.model {
                for _ in 0..<80 {
                    model.suggestionsRead = []
                    await model.loadTriageSuggestions()
                    if model.groupingUnavailable == nil { break }
                    try? await Task.sleep(for: .milliseconds(500))
                }
                try? await Task.sleep(for: .milliseconds(300))
            }
            // ⌘+ pressed this many times ("2"), or ⌘− ("m1": a value may
            // not start with a minus).
            if let model = delegate.model, let steps = defaults.string(forKey: "KalutaSnapshotTextSteps") {
                model.textScale = 1
                let smaller = steps.hasPrefix("m")
                for _ in 0..<(Int(steps.drop { $0 == "m" }) ?? 0) { model.stepText(bigger: !smaller) }
            }
            // The sidebar as it is while ⌘ is held.
            if defaults.bool(forKey: "KalutaSnapshotCommandHeld") { delegate.model?.shortcutHints.showNow() }
            // One window: the mailbox grouped by what is needed.
            if defaults.bool(forKey: "KalutaSnapshotGrouped"), let model = delegate.model {
                model.showMail()
                try? await Task.sleep(for: .milliseconds(300))
                // The demo's triage job writes its suggestions in its own time.
                for _ in 0..<80 {
                    model.suggestionsRead = []
                    await model.loadTriageSuggestions()
                    if model.groupingUnavailable == nil { break }
                    try? await Task.sleep(for: .milliseconds(500))
                }
                model.toggleGrouping()
                try? await Task.sleep(for: .milliseconds(300))
            }
            // The selection, open in the list's place.
            if defaults.bool(forKey: "KalutaSnapshotOpen") {
                delegate.model?.openConversation()
                try? await Task.sleep(for: .milliseconds(300))
            }
            // The keys N and P, pressed in turn in the open conversation
            // ("ppn": back two messages, on one).
            if let keys = defaults.string(forKey: "KalutaSnapshotMessageKeys") {
                try? await Task.sleep(for: .milliseconds(1200))
                for key in keys.lowercased() where "np".contains(key) {
                    delegate.model?.listCommand(for: String(key))?.run()
                    try? await Task.sleep(for: .milliseconds(300))
                }
            }
            if defaults.bool(forKey: "KalutaSnapshotAgentPanel"), let model = delegate.model {
                await model.agent.loadProviders()
                model.agent.isPresented = true
                try? await Task.sleep(for: .milliseconds(300))
                model.focusAgentPrompt()
                try? await Task.sleep(for: .milliseconds(500))
            }
            if defaults.bool(forKey: "KalutaSnapshotArchive"), let model = delegate.model {
                model.undo.runsClock = false
                model.archiveSelection()
                try? await Task.sleep(for: .milliseconds(500))
            }
            if let prompt = defaults.string(forKey: "KalutaSnapshotAgentPrompt"), let model = delegate.model {
                await model.agent.loadProviders()
                await model.askAgent(prompt)
                try? await Task.sleep(for: .milliseconds(800))
                // A sample approval card: the scripted agent cannot call tools.
                if let summary = defaults.string(forKey: "KalutaSnapshotProposal"), let session = model.agent.sessionID {
                    await model.agent.apply(sessionID: session, events: [
                        .actionProposed(actionId: 1, tool: "mail_send", summary: summary, draftId: 1),
                    ])
                }
            }
            var window: NSWindow?
            if let runner = defaults.string(forKey: "KalutaSnapshotRoutine"), let model = delegate.model {
                if model.routines.routines.isEmpty {
                    await model.routines.create(runner: RoutineRunner(rawValue: runner) ?? .claudeCloud)
                }
                model.openRoutines?()
                try? await Task.sleep(for: .milliseconds(800))
                window = NSApp.windows.last { $0.isVisible && ($0.identifier?.rawValue.hasPrefix("routines") ?? false) }
            }
            if defaults.bool(forKey: "KalutaSnapshotSyncDebugger"), let model = delegate.model {
                model.openSyncDebugger?()
                try? await Task.sleep(for: .milliseconds(1500))
                window = NSApp.windows.last { $0.isVisible && ($0.identifier?.rawValue.hasPrefix("sync-debugger") ?? false) }
            }
            if let view = defaults.string(forKey: "KalutaSnapshotCleanUp"), let model = delegate.model {
                model.openCleanUp?()
                try? await Task.sleep(for: .milliseconds(800))
                let store = model.cleanUp
                store.view = CleanUpViewKind(rawValue: view) ?? .sender
                if defaults.string(forKey: "KalutaSnapshotCleanUpScope") == "all" { store.scope = .allMail }
                await store.open(accountID: model.openAccountID)
                if let largest = store.groups.first {
                    store.setTicked(true, keys: [largest.key])
                    await store.refreshMessages()
                }
                // A month of history for the progress card: the demo has
                // none, so sample counts falling to today's Inbox.
                if defaults.bool(forKey: "KalutaSnapshotCleanUpProgress"), let core = model.core,
                   let account = model.openAccountID, let now = store.progress?.now {
                    let start = Double(now) * 2.6
                    let counts = (0..<30).map { day -> UInt64 in
                        let t = Double(day) / 29
                        let wobble = Double((day * 37) % 11) - 5
                        return UInt64(max(Double(now) + 37, start - (start - Double(now) - 37) * (1 - pow(1 - t, 2)) + wobble * 4))
                    }
                    try? await core.debugSeedInboxHistory(accountID: account, counts: counts, baseline: counts[0] + 140)
                    await store.loadProgress()
                }
                if defaults.bool(forKey: "KalutaSnapshotCleanUpArchive") {
                    model.undo.runsClock = false
                    await store.apply(.archive)
                }
                // The confirmation only: nothing is ever confirmed here (the
                // demo's addresses are not to be contacted).
                let unsubscribe = defaults.string(forKey: "KalutaSnapshotCleanUpUnsubscribe")
                if let unsubscribe {
                    if unsubscribe == "all" { store.setTicked(true, keys: store.groups.map(\.key)) }
                    await store.refreshMessages()
                    store.askUnsubscribe()
                }
                let load = defaults.string(forKey: "KalutaSnapshotCleanUpLoad")
                if load == "loading" {
                    store.headerLoad = CleanUpHeaderLoad(total: 43_118, remaining: 31_406, widened: true)
                } else if load == "ask", let account = model.openAccountID {
                    store.loadQuestion = CleanUpLoadQuestion(accountID: account, messages: 38_412, seconds: 9_219)
                }
                try? await Task.sleep(for: .milliseconds(1200))
                window = NSApp.windows.last { $0.isVisible && ($0.identifier?.rawValue.hasPrefix("cleanup") ?? false) }
                // The sidebar's glass hides the card from self-snapshots:
                // the left column's foot in a window of its own.
                if defaults.bool(forKey: "KalutaSnapshotCleanUpCard") {
                    window = cleanUpCardWindow(model)
                    try? await Task.sleep(for: .milliseconds(500))
                }
                if load == "ask" || unsubscribe != nil, let sheet = NSApp.windows.first(where: { $0.isSheet && $0.isVisible }) {
                    window = sheet
                }
            }
            if let guide = defaults.string(forKey: "KalutaSnapshotGuide"), let model = delegate.model, let core = model.core {
                await model.agent.loadProviders()
                _ = try? await core.startGuideRun(GuideRunRequest(kind: .latest, count: 40,
                                                                  filter: GuideSampleFilter(excludePeople: [], excludeLabels: []),
                                                                  focus: nil, agent: model.agent.providerID))
                for _ in 0..<100 where (try? await core.guideProgress())?.run?.status != .done {
                    try? await Task.sleep(for: .milliseconds(100))
                }
                let decisions = (try? await core.guideDecisions()) ?? []
                if guide != "decisions" {
                    for entry in decisions.prefix(2) {
                        _ = try? await core.applyGuideEdits([.decide(id: entry.id, status: .accepted)], reason: "snapshot")
                    }
                }
                model.selectedMailboxID = AppModel.guideMailboxID
                model.guideProgress = try? await core.guideProgress()
                await model.guide.load()
                if guide == "decisions" {
                    await model.analysis.load()
                    model.openProposedRules(learning: true)
                } else if guide == "analysis" {
                    // A day of reviews: proposals from edited AI drafts (spec §14.10).
                    try? await core.debugSeedAnalysis()
                    model.analysisProgress = try? await core.analysisProgress()
                    await model.analysis.load()
                    model.openProposedRules()
                    model.analysis.selection = model.analysis.proposals.first.map(AnalysisStore.tag)
                } else if guide == "facts" || guide == "facts-proposed" {
                    // Facts (spec §14.11): a few of each kind, one global.
                    func fact(_ c: String, _ l: String, _ v: String, _ u: FactUse = .free) -> FactEdit {
                        .add(fields: FactFields(category: c, label: l, value: v, use: u, asOf: nil), status: .accepted,
                             source: .you)
                    }
                    let made = try? await core.applyFactEdits([
                        fact("identity", "Preferred name", "Jo"), fact("identity", "Pronouns", "they/them"),
                        fact("availability", "Time zone", "Pacific"),
                        fact("availability", "Calendar link", "https://cal.example.com/jo"),
                        fact("people", "Sam Rivera", "My assistant", .ask), fact("work", "Occupation or role", "Founder"),
                        fact("contact", "Mailing address", "1 Main St", .never),
                    ], reason: "snapshot")
                    if let id = made?.facts.first(where: { $0.label == "Time zone" })?.id {
                        _ = try? await core.makeFactGlobal(id)
                    }
                    model.analysisProgress = try? await core.analysisProgress()
                    if guide == "facts-proposed" {
                        // Proposed facts, reviewed in the detail (spec §14.11).
                        try? await core.debugSeedFactProposals()
                        await model.analysis.load()
                        model.openFacts(proposed: true)
                        await model.facts.load()
                    } else {
                        model.openFacts()
                        await model.facts.load()
                        model.facts.selection = model.facts.facts.first { $0.label == "Calendar link" }.map(FactsStore.tag)
                    }
                } else {
                    model.showGuideCategory("A1")
                }
                try? await Task.sleep(for: .milliseconds(800))
            }
            // The writing guide's own prompts (spec §14.9): banner, invite, ready.
            if let prompt = defaults.string(forKey: "KalutaSnapshotGuidePrompt"), let model = delegate.model {
                switch prompt {
                case "banner": model.guideBannerAccount = model.openAccountID
                case "invite": model.guidePrompt = .firstRun
                default:
                    if let account = model.openAccountID {
                        model.undo.show(AppModel.guideReadyNotice(decisions: 12), accountID: account, offersUndo: false)
                    }
                }
                try? await Task.sleep(for: .milliseconds(800))
                if prompt != "banner", let sheet = NSApp.windows.first(where: { $0.isSheet && $0.isVisible }) {
                    window = sheet
                }
            }
            if let agent = defaults.string(forKey: "KalutaSnapshotAgentMailbox"), let model = delegate.model,
               let core = model.core {
                if agent == "create" {
                    model.beginAgentMailbox()
                } else if agent == "agentmail" {
                    // A new AgentMail service account: the email is asked first.
                    model.beginAgentMailbox()
                    try? await Task.sleep(for: .milliseconds(300))
                    model.agentMailboxFlow?.choose(.agentMail)
                    model.agentMailboxFlow?.name = "Research Scout"
                    if model.agentMailboxFlow?.humanEmail.isEmpty == true {
                        model.agentMailboxFlow?.humanEmail = "you@example.com"
                    }
                } else if agent == "agentmail-banner", CoreClient.usesFakeAgentMail,
                          let created = try? await model.createAgentMailbox(service: .agentMail, name: "Research Scout",
                                                                           humanEmail: "you@example.com") {
                    // AgentMail's banner: the core's words, not a plan's numbers.
                    try? core.deliverToAgentMailbox(created.accountId, from: "Ada Lovelace <ada@example.com>",
                                                    subject: "Your library card",
                                                    body: "Welcome! Your card number is on the attached sheet.")
                } else if ["path", "add", "switcher", "pane"].contains(agent), CoreClient.usesFakeAgentMail,
                          let scout = try? await model.createAgentMailbox(name: "Research Scout") {
                    // A service account to add to (ADR 0015).
                    if agent == "switcher" || agent == "pane" {
                        _ = try? await model.addAgent(to: scout.accountId, name: "Writer")
                        _ = try? await model.createAgentMailbox(service: .agentMail, name: "Clerk",
                                                                humanEmail: "you@example.com")
                        await model.switchAccount(to: scout.accountId)
                    }
                    if agent == "path" || agent == "add" {
                        model.beginAgentMailbox()
                        try? await Task.sleep(for: .milliseconds(300))
                        model.agentMailboxFlow?.choose(.primitive)
                        if agent == "add", let flow = model.agentMailboxFlow, let target = flow.existing(.primitive).first {
                            flow.add(to: target)
                            flow.name = "Writer"
                        }
                    }
                    if agent == "switcher" {
                        // AppKit menus do not snapshot: the sections as text.
                        for group in model.accountMenuGroups {
                            let names = group.accounts.map { $0.displayName ?? $0.email }.joined(separator: ", ")
                            FileHandle.standardError.write(Data("switcher section \(group.title ?? "(own)"): \(names)\n".utf8))
                        }
                    }
                    if agent == "pane" {
                        window = Self.serviceAccountWindow(model)
                    }
                } else if CoreClient.usesFakeAgentMail,
                          let created = try? await model.createAgentMailbox(name: "Research Scout") {
                    try? core.deliverToAgentMailbox(created.accountId, from: "Ada Lovelace <ada@example.com>",
                                                    subject: "Your library card",
                                                    body: "Welcome! Your card number is on the attached sheet.")
                    try? core.deliverToAgentMailbox(created.accountId, from: "Northwind Labs <hello@northwind.example>",
                                                    subject: "Confirm your sign-up",
                                                    body: "Click to confirm the account for research-scout.")
                    if agent == "verify" { model.beginAgentVerification(created.accountId) }
                    // Two agents on one service account (ADR 0015): the first's
                    // account id is the service account's.
                    if agent == "two",
                       let writer = try? await core.addAgent(toServiceAccount: created.accountId, name: "Writer") {
                        try? core.deliverToAgentMailbox(writer.accountId, from: "Grace Hopper <grace@example.com>",
                                                        subject: "Draft for review",
                                                        body: "Could you tighten the second paragraph?")
                        await model.reloadAccounts()
                    }
                    if agent == "domain" || agent == "domain-ready" {
                        let added = try? await core.addAgentDomain(created.accountId, domain: "agents.example.com")
                        if agent == "domain-ready", let added {
                            _ = try? await core.checkAgentDomain(created.accountId, domainID: added.id)
                        }
                        model.beginAgentDomain(created.accountId)
                    }
                }
                try? await Task.sleep(for: .milliseconds(1200))
                if !["banner", "agentmail-banner", "switcher", "pane"].contains(agent),
                   let sheet = NSApp.windows.first(where: { $0.isSheet && $0.isVisible }) {
                    window = sheet
                }
            }
            if let rules = defaults.string(forKey: "KalutaSnapshotRulesServer"), let model = delegate.model,
               let core = model.core, CoreClient.usesFakeAgentMail,
               let created = try? await model.createAgentMailbox(name: "Research Scout") {
                let id = created.accountId
                await model.switchAccount(to: id)
                await Self.seedRules(core)
                switch rules {
                case "sheet":
                    window = Self.rulesSheetWindow(model, accountID: id)
                case "connect-connector", "connect-token", "connect-nourl":
                    let calls = SnapshotRulesAgentCalls(oauth: rules != "connect-nourl")
                    let flow = CloudAgentFlow(accountID: id, address: created.address, calls: calls)
                    await flow.load()
                    flow.name = rules == "connect-token" ? "Nightly digest script" : "Weekly outreach routine"
                    if rules != "connect-nourl" {
                        flow.route = rules == "connect-token" ? .token : .connector
                        await flow.mint()
                    }
                    let sheet = ConnectCloudAgentSheet(flow: flow)
                        .background(Color(nsColor: .windowBackgroundColor))
                    window = Self.hostingWindow(sheet, width: ConnectCloudAgentSheet.width, height: nil)
                case "reports":
                    let list = CloudReportList(accountID: id, calls: SnapshotRulesAgentCalls(oauth: true))
                    await list.load()
                    let sheet = CloudReportsSheet(list: list).background(Color(nsColor: .windowBackgroundColor))
                    window = Self.hostingWindow(sheet, width: CloudReportsSheet.width, height: nil)
                case "agents":
                    model.rulesAgentCallsOverride = SnapshotRulesAgentCalls(oauth: true)
                    let minutesAgo = Int64(Date().addingTimeInterval(-3 * 60).timeIntervalSince1970 * 1000)
                    try? core.debugSetRulesPublication(id, serverURL: "https://rules.example.com", version: 12,
                                                       publishedAt: minutesAgo, error: nil)
                    await model.reloadAccounts()
                    window = Self.rulesRowWindow(model, accountID: id, height: 430)
                case "facts":
                    model.openFacts()
                    await model.facts.load()
                    // The detail's scroll view does not self-snapshot in the
                    // main window: the chosen fact's detail on its own.
                    if let fact = model.facts.facts.first(where: { $0.label == "Calendar link" }) {
                        let detail = FactDetail(fact: fact, store: model.facts, onEdit: { _ in })
                            .background(Color(nsColor: .windowBackgroundColor))
                            .environment(model)
                        window = Self.hostingWindow(detail, width: 560, height: 360)
                    }
                default:
                    let minutesAgo = Int64(Date().addingTimeInterval(-3 * 60).timeIntervalSince1970 * 1000)
                    try? core.debugSetRulesPublication(
                        id, serverURL: "https://rules.example.com", version: 12, publishedAt: minutesAgo,
                        error: rules == "error" ? "rules.example.com no longer accepts this Mac's publisher token for research-scout@demo.primitive.email. The server's operator can forget the mailbox (kaluta-rules forget-mailbox); then publish again." : nil)
                    await model.reloadAccounts()
                    window = Self.rulesRowWindow(model, accountID: id)
                }
                try? await Task.sleep(for: .milliseconds(1200))
                // The sheet's list loads after it opens: fit the window to it.
                if rules == "sheet" || rules.hasPrefix("connect-"), let shown = window, let content = shown.contentView {
                    shown.setContentSize(NSSize(width: shown.frame.width, height: content.fittingSize.height))
                    try? await Task.sleep(for: .milliseconds(300))
                }
            }
            // A contact's page (spec §14.16): `page` with notes and tags the
            // user added, `ask` as it is the first time, before learning
            // about contacts has been turned on or declined.
            if let contacts = defaults.string(forKey: "KalutaSnapshotContacts"), let model = delegate.model,
               let core = model.core, await model.contacts.open(email: "reese.okafor@acme.example") == nil,
               let contact = model.contacts.contact {
                if contacts != "ask" {
                    try? await core.contactLearningWasAsked()
                    let note = { (kind: ContactFactKind, label: String, value: String, owedBy: ContactParty?) in
                        ContactEdit.add(personId: contact.personId, fields: ContactFactFields(
                            kind: kind, label: label, value: value, class: kind == .fact ? .role : .other, owedBy: owedBy,
                            due: nil, use: .free, asOf: nil))
                    }
                    _ = try? await core.applyContactEdits([
                        note(.topic, "Renewal pricing for 2027", "Waiting on their numbers", nil),
                        note(.commitment, "Send the revised contract", "Promised for Friday", .you),
                        note(.commitment, "Sign the order form", "Once legal has read it", .them),
                        note(.fact, "Role", "VP of Engineering at Acme", nil),
                        .addTag(personId: contact.personId, tagId: "rel.customer"),
                        .addTag(personId: contact.personId, tagId: "role.vp"),
                        .addTag(personId: contact.personId, tagId: "role.engineering"),
                    ], reason: "snapshot")
                }
                await model.contacts.load()
                model.openContacts()
                let ground = Color(nsColor: .windowBackgroundColor)
                switch contacts {
                case "list":
                    window = Self.hostingWindow(ContactsList(store: model.contacts).background(ground).environment(model),
                                                width: 340, height: 300)
                case "addtag":
                    window = Self.hostingWindow(AddTagSheet().background(ground).environment(model), width: 470, height: nil)
                case "tags":
                    window = Self.hostingWindow(ContactTagsSheet().background(ground).environment(model), width: 520, height: nil)
                case "pastmail":
                    window = Self.hostingWindow(PastMailSheet().background(ground).environment(model), width: 460, height: nil)
                case "dive":
                    window = Self.hostingWindow(ContactDiveSheet().background(ground).environment(model), width: 460, height: nil)
                case "fact":
                    window = Self.hostingWindow(ContactFactEditor(item: nil).background(ground).environment(model),
                                                width: 460, height: nil)
                case "agentsettings":
                    window = Self.hostingWindow(AgentSettings().background(ground).environment(model),
                                                width: 620, height: 560)
                case "newtask":
                    let draft = TaskDraft(categories: ["Reply", "Decide", "Review", "Pay"])
                    draft.title = "Renew the passport"
                    window = Self.hostingWindow(TaskDialog(draft: draft).background(ground).environment(model),
                                                width: 480, height: nil)
                case "learning":
                    window = Self.hostingWindow(AnalysisSettingsView().background(ground).environment(model),
                                                width: 560, height: 760)
                case "settings":
                    let form = Form { ContactLearningSettings() }.formStyle(.grouped)
                    window = Self.hostingWindow(form.background(ground).environment(model), width: 560, height: 420)
                default:
                    let page = ContactPageView().background(ground).environment(model)
                    window = Self.hostingWindow(page, width: 720, height: contacts == "page" ? 620 : 420)
                }
                try? await Task.sleep(for: .milliseconds(1200))
            }
            if defaults.bool(forKey: "KalutaSnapshotTaskList"), let model = delegate.model {
                await model.seedDemoTasks()
                model.selectedMailboxID = AppModel.tasksMailboxID
                try? await Task.sleep(for: .milliseconds(500))
                model.selectTask(model.tasks.sections().first?.tasks.first?.id)
                try? await Task.sleep(for: .milliseconds(800))
            }
            if defaults.bool(forKey: "KalutaSnapshotTask"), let model = delegate.model {
                await model.agent.loadProviders()
                try? await Task.sleep(for: .milliseconds(300))
                await model.openTaskDialog()
                try? await Task.sleep(for: .milliseconds(1200))
                window = NSApp.windows.first { $0.isVisible && $0.sheetParent != nil }
                FileHandle.standardError.write(Data("snapshot task sheet: \(window != nil)\n".utf8))
            }
            if let compose = defaults.string(forKey: "KalutaSnapshotCompose"), let model = delegate.model {
                try? await Task.sleep(for: .milliseconds(500))
                switch compose {
                case "reply": model.reply(all: true)
                case "forward": model.forward()
                default: model.compose(.new(to: nil))
                }
                try? await Task.sleep(for: .milliseconds(500))
                // The app may not be active when launched from a script, so
                // there is no key window; find the composer by its scene id.
                window = NSApp.windows.last { $0.isVisible && ($0.identifier?.rawValue.hasPrefix("compose") ?? false) }
                FileHandle.standardError.write(Data("snapshot composer window: \(window != nil)\n".utf8))
            }
            // A workflow by name (triage, replies, tasks, waiting…), with
            // -KalutaDemoWorkflows YES; the Dashboard needs only that.
            let workflows: [String: WorkflowKind] = ["triage": .triage, "replies": .replies, "tasks": .tasks,
                                                     "waiting": .waiting, "reading": .reading, "teach": .teach,
                                                     "campaign": .campaign]
            // -KalutaSnapshotStaleMail <hours>: as if mail was last checked
            // that long ago (the Dashboard's and a workflow's notice).
            if defaults.object(forKey: "KalutaSnapshotStaleMail") != nil, let model = delegate.model {
                model.showStaleMail(since: Date(timeIntervalSinceNow: -defaults.double(forKey: "KalutaSnapshotStaleMail") * 3_600))
            }
            // -KalutaSnapshotFollowUp text|drafts|parts: a campaign's follow-up
            // under review at that part (with -KalutaSnapshotMailbox @campaign:1).
            if let stage = defaults.string(forKey: "KalutaSnapshotFollowUp"), let model = delegate.model {
                await model.campaignsChanged()
                await model.snapshotCampaignFollowUp(stage: stage)
            }
            if let kind = defaults.string(forKey: "KalutaSnapshotWorkflow").flatMap({ workflows[$0] }),
               let model = delegate.model {
                // Awaited: its set is fixed when this returns, and the
                // snapshot's own delay (below) lets the item draw.
                await model.beginWorkflow(kind)
                // -KalutaSnapshotAgentWaiting YES: as if the agent's sign-in
                // had expired (the workflow's notice).
                if defaults.bool(forKey: "KalutaSnapshotAgentWaiting") {
                    model.agentWaitingShown = "Claude could not be checked (Failed to authenticate: OAuth session expired and could not be refreshed). Connect Claude Code or Codex in Settings › Agents to learn from your mail."
                }
                // -KalutaSnapshotWorkflowSay <words>: Reply, on *What do
                // you want to say?*, with these words typed ("" for none).
                if let words = defaults.string(forKey: "KalutaSnapshotWorkflowSay") {
                    await model.performWorkflow(.replyNow)
                    if model.workflowSession?.writer?.step == .choose { await model.performWorkflow(.tellKaluta) }
                    model.workflowSession?.writer?.field = words
                    // -KalutaSnapshotWorkflowAttach <path>: a file with them.
                    if let file = defaults.string(forKey: "KalutaSnapshotWorkflowAttach") {
                        model.workflowSession?.writer?.attach([URL(filePath: file)])
                    }
                    // -KalutaSnapshotWorkflowCc <name>: the Cc line open,
                    // with one person copied and this being typed.
                    if let typed = defaults.string(forKey: "KalutaSnapshotWorkflowCc") {
                        await model.performWorkflow(.addCc)
                        model.workflowSession?.writer?.addCc(AddressInfo(name: "Jenn Park", email: "jenn@example.com"))
                        model.workflowSession?.writer?.ccText = typed
                    }
                }
            }
            if let kind = defaults.string(forKey: "KalutaSnapshotFeedback").flatMap(FeedbackKind.init(rawValue:)),
               let model = delegate.model {
                // The message has to be on screen to be in the picture.
                try? await Task.sleep(for: .seconds(delay / 2))
                await model.openFeedback(kind)
                if let draft = model.feedbackDraft {
                    draft.title = kind == .bug ? "The list jumps when I archive" : "Snooze until Monday"
                    draft.details = kind == .bug
                        ? "I archived the second conversation and the list scrolled back to the top."
                        : "A way to hide a conversation until the start of next week."
                    if defaults.string(forKey: "KalutaSnapshotFeedbackHideText") == "NO" { draft.hideText = false }
                    await draft.findText()
                    if defaults.bool(forKey: "KalutaSnapshotFeedbackCover") {
                        draft.covers = [CGRect(x: 0.52, y: 0.08, width: 0.44, height: 0.5)]
                    }
                }
                if let out = defaults.string(forKey: "KalutaSnapshotFeedbackPicture"),
                   let sent = model.feedbackDraft?.pictureToSend {
                    try? WindowCapture.png(sent)?.write(to: URL(filePath: out))
                    FileHandle.standardError.write(Data("snapshot feedback text areas: \(model.feedbackDraft?.textAreas?.count ?? -1)\n".utf8))
                }
                try? await Task.sleep(for: .milliseconds(800))
                window = NSApp.windows.last { $0.isVisible && $0.sheetParent != nil }
            }
            try? await Task.sleep(for: .seconds(delay / 2))
            if let model = delegate.model {
                FileHandle.standardError.write(Data("snapshot state: \(model.accountState) rows=\(model.threads.rows.count) agent=\(model.agent.isPresented)/\(model.agent.entries.count)/\(model.agent.providers.count)\n".utf8))
            } else {
                FileHandle.standardError.write(Data("snapshot state: no model\n".utf8))
            }
            if defaults.bool(forKey: "KalutaSnapshotDumpViews"), let root = (window ?? NSApp.windows.first)?.contentView?.superview {
                if let w = window ?? NSApp.windows.first {
                    let line = "window frame=\(w.frame.integral) contentMinSize=\(w.contentMinSize) contentMaxSize=\(w.contentMaxSize) screen=\(w.screen?.visibleFrame.integral ?? .zero)\n"
                    FileHandle.standardError.write(Data(line.utf8))
                }
                dump(root, depth: 0)
                for item in (window ?? NSApp.windows.first)?.toolbar?.items ?? [] {
                    let line = "toolbar item \(item.itemIdentifier.rawValue) label=\"\(item.label)\" toolTip=\(item.toolTip.map { "\"\($0)\"" } ?? "nil")\n"
                    FileHandle.standardError.write(Data(line.utf8))
                }
            }
            // The reader's page, which no window capture here shows: the
            // web view's own picture, and where it stands.
            if let readerPath = defaults.string(forKey: "KalutaSnapshotReader"),
               let web = delegate.model?.focus.readerView as? WKWebView {
                let state = try? await web.evaluateJavaScript("""
                    JSON.stringify({ y: Math.round(window.scrollY), height: window.innerHeight,
                      folds: Array.prototype.map.call(document.querySelectorAll('details.fold'), function (f) { return f.open; }),
                      open: Array.prototype.filter.call(document.querySelectorAll('details.msg'), function (m) { return m.open; })
                        .map(function (m) { return m.id; }),
                      current: (document.querySelector('details.msg.clicked') || {}).id || null })
                    """, in: nil, contentWorld: .defaultClient)
                FileHandle.standardError.write(Data("snapshot reader: \(state ?? "none")\n".utf8))
                if let image = try? await web.takeSnapshot(configuration: nil),
                   let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff) {
                    try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(filePath: readerPath))
                }
            }
            if defaults.string(forKey: "KalutaSnapshotMode") == "report",
               let target = window ?? NSApp.windows.first(where: { $0.isVisible && !($0 is NSPanel) }) {
                // What Report a Bug… would attach (spec §17.1).
                do {
                    let image = try await WindowCapture.composited(target)
                    try WindowCapture.png(image)?.write(to: URL(filePath: path))
                    FileHandle.standardError.write(Data("snapshot report capture: \(image.width)x\(image.height)\n".utf8))
                } catch {
                    FileHandle.standardError.write(Data("snapshot report capture failed: \(error)\n".utf8))
                }
            } else {
                capture(window, to: URL(filePath: path))
            }
            // Left open to look at (a scratch demo run only, like every snapshot).
            if defaults.bool(forKey: "KalutaSnapshotStay") { return }
            // A sheet left open keeps the app from quitting.
            delegate.model?.closeTaskDialog()
            delegate.model?.guidePrompt = nil
            delegate.model?.agentMailboxSheet = nil
            delegate.model?.feedbackDraft = nil
            delegate.model?.cleanUp.loadQuestion = nil
            delegate.model?.cleanUp.unsubscribeQuestion = nil
            delegate.model?.campaigns.followUp = nil
            for sheet in NSApp.windows where sheet.sheetParent != nil { sheet.sheetParent?.endSheet(sheet) }
            try? await Task.sleep(for: .milliseconds(200))
            NSApp.terminate(nil)
        }
    }

    /// Settings › Accounts' service-account sections, in a window of their own
    /// (the Settings scene cannot be opened from here).
    private static func serviceAccountWindow(_ model: AppModel) -> NSWindow {
        let form = Form {
            ForEach(model.serviceAccounts, id: \.id) { service in
                Section {
                    ServiceAccountPane(service: service)
                    ForEach(service.agentAccountIds.compactMap { id in model.accounts.first { $0.id == id } }, id: \.id) {
                        AccountRow(account: $0, onRemove: {})
                    }
                } header: {
                    Text(AppModel.serviceAccountTitle(service))
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 640, height: 900)
        .environment(model)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 900), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: form)
        window.makeKeyAndOrderFront(nil)
        return window
    }

    /// An agent mailbox's guide and facts, for the rules-server snapshots.
    private static func seedRules(_ core: CoreClient) async {
        func rule(_ statement: String, _ kind: GuideKind = .rule, scope: GuideScope = GuideScope(groups: [], people: [], messageTypes: [], languages: []),
                  check: GuideCheck? = nil) -> GuideEdit {
            .add(fields: GuideEntryFields(category: "B6", kind: kind, statement: statement, scope: scope, check: check),
                 status: .accepted, source: .you, origin: nil)
        }
        _ = try? await core.applyGuideEdits([
            rule("Never say “circle back”", check: GuideCheck(kind: .bannedPhrase, value: "circle back")),
            rule("Sign off as Research Scout, never with the user's name"),
            rule("Be formal and brief with customers", .guideline,
                 scope: GuideScope(groups: ["Customers"], people: [], messageTypes: [], languages: [])),
            rule("Call her Annie", .guideline,
                 scope: GuideScope(groups: [], people: ["ann@acme.example"], messageTypes: [], languages: [])),
        ], reason: "snapshot")
        _ = try? await core.saveAudienceGroup(AudienceGroup(id: 0, name: "Customers", status: .confirmed, description: "",
                                                             members: ["@acme.example", "bea@globex.example"]))
        func fact(_ c: String, _ l: String, _ v: String, _ u: FactUse = .free) -> FactEdit {
            .add(fields: FactFields(category: c, label: l, value: v, use: u, asOf: nil), status: .accepted, source: .you)
        }
        _ = try? await core.applyFactEdits([
            fact("work", "Occupation or role", "Research assistant"),
            fact("availability", "Calendar link", "https://cal.example.com/scout"),
            fact("people", "Sam Rivera", "The user's assistant", .ask),
            fact("contact", "Mailing address", "1 Main St", .never),
        ], reason: "snapshot")
    }

    /// The publish sheet in a window of its own (the Settings scene, which
    /// presents it, cannot be opened from here).
    private static func rulesSheetWindow(_ model: AppModel, accountID: String) -> NSWindow {
        let root = PublishRulesSheet(accountID: accountID, name: "Research Scout")
            .background(Color(nsColor: .windowBackgroundColor))
            .environment(model)
        return hostingWindow(root, width: PublishRulesSheet.width, height: nil)
    }

    /// The agent's Settings › Accounts row, with its Rules server line.
    private static func rulesRowWindow(_ model: AppModel, accountID: String, height: CGFloat = 420) -> NSWindow {
        let form = Form {
            Section {
                if let account = model.accounts.first(where: { $0.id == accountID }) {
                    AccountRow(account: account, onRemove: {})
                }
            } header: {
                Text("Research Scout")
            }
        }
        .formStyle(.grouped)
        .environment(model)
        return hostingWindow(form, width: 640, height: height)
    }

    /// `root` in a window of its own; with no height, as tall as it needs.
    private static func hostingWindow(_ root: some View, width: CGFloat, height: CGFloat?) -> NSWindow {
        let hosting = NSHostingView(rootView: root.frame(width: width, height: height, alignment: .top))
        let size = NSSize(width: width, height: height ?? hosting.fittingSize.height)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        window.makeKeyAndOrderFront(nil)
        return window
    }

    /// Clean Up's left column foot (the progress card) at the column's
    /// width, in a window of its own.
    private static func cleanUpCardWindow(_ model: AppModel) -> NSWindow {
        let size = NSSize(width: 210, height: 300)
        let root = VStack(spacing: 0) {
            Spacer(minLength: 0)
            CleanUpSidebarFooter()
        }
        .frame(width: size.width, height: size.height)
        .background(Color(nsColor: .windowBackgroundColor))
        .environment(model)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: root)
        window.makeKeyAndOrderFront(nil)
        return window
    }

    private static func isOpen(_ state: AppModel.AccountState?) -> Bool {
        if case .open = state { return true }
        return false
    }

    /// Debugging layouts: the view tree with frames, to stderr.
    private static func dump(_ view: NSView, depth: Int) {
        guard depth < 14 else { return }
        var detail = ""
        if let table = view as? NSTableView { detail = " rows=\(table.numberOfRows)" }
        if let outline = view as? NSOutlineView {
            let expanded = (0..<outline.numberOfRows).filter { outline.isItemExpanded(outline.item(atRow: $0)) }
            detail += " expandedRows=\(expanded)"
        }
        if let text = view as? NSTextField, !text.stringValue.isEmpty { detail = " \"\(text.stringValue)\"" }
        if let tip = view.toolTip { detail += " toolTip=\"\(tip)\"" }
        // The view's own minimum (Auto Layout fitting size): what can make
        // the window grow past the screen.
        let fit = view.fittingSize
        if fit.width > 0 || fit.height > 0 { detail += " fit=\(Int(fit.width))x\(Int(fit.height))" }
        let line = String(repeating: "  ", count: depth) + "\(type(of: view)) \(view.frame.integral) hidden=\(view.isHidden)\(detail)\n"
        FileHandle.standardError.write(Data(line.utf8))
        for sub in view.subviews { dump(sub, depth: depth + 1) }
    }

    private static func capture(_ preferred: NSWindow?, to url: URL) {
        guard let window = preferred ?? NSApp.windows.first(where: { $0.isVisible && !($0 is NSPanel) }),
              let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)
        else {
            logger.error("no window to snapshot")
            return
        }
        if UserDefaults.standard.string(forKey: "KalutaSnapshotMode") == "pdf" {
            // AppKit's print path draws some SwiftUI content that bitmap
            // caching misses on macOS 26.
            let pdf = view.dataWithPDF(inside: view.bounds)
            guard let image = NSImage(data: pdf),
                  let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
                  let png = bitmap.representation(using: .png, properties: [:]) else { return }
            try? png.write(to: url)
            return
        }
        if UserDefaults.standard.string(forKey: "KalutaSnapshotMode") == "layer",
           let layer = view.layer, let context = NSGraphicsContext(bitmapImageRep: rep) {
            context.cgContext.scaleBy(x: CGFloat(rep.pixelsWide) / view.bounds.width,
                                      y: CGFloat(rep.pixelsHigh) / view.bounds.height)
            layer.render(in: context.cgContext)
        } else {
            view.cacheDisplay(in: view.bounds, to: rep)
        }
        guard let png = rep.representation(using: .png, properties: [:]) else { return }
        do {
            try png.write(to: url)
            logger.info("snapshot written to \(url.path, privacy: .public)")
        } catch {
            logger.error("snapshot failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}

/// Sample answers for Connect a Cloud Agent… and the cloud agents' list in
/// snapshots: no server is contacted, nothing is minted.
final class SnapshotRulesAgentCalls: RulesAgentCalls, @unchecked Sendable {
    let oauth: Bool

    init(oauth: Bool) { self.oauth = oauth }

    private static func millis(_ secondsFromNow: TimeInterval) -> Int64 {
        Int64(Date().addingTimeInterval(secondsFromNow).timeIntervalSince1970 * 1000)
    }

    func rulesConnectInfo(_ accountID: String) async throws(CoreClientError) -> RulesConnectInfo {
        RulesConnectInfo(baseUrl: "https://rules.example.com", mcpUrl: "https://rules.example.com/mcp", oauth: oauth)
    }

    func rulesConnectCodeMint(_ accountID: String, name: String) async throws(CoreClientError) -> RulesConnectCode {
        RulesConnectCode(code: "K7QXA-MNPR8", name: name, expiresAt: Self.millis(9 * 60 + 42))
    }

    func rulesAgentTokenMint(_ accountID: String, name: String) async throws(CoreClientError) -> RulesAgentToken {
        RulesAgentToken(id: "3f9c2a71d04be5c6", name: name,
                        token: "oagc_agt_3f9c2a71d04be5c6_Xq8vT2mLr5NwKc4HbZ9pYdE1sGfJ7uAa")
    }

    func rulesAgents(_ accountID: String) async throws(CoreClientError) -> [RulesAgent] {
        [
            RulesAgent(id: "a1", name: "Weekly outreach routine", kind: .connector, clientName: "Claude",
                       createdAt: Self.millis(-2 * 86_400), revokedAt: nil, lastUsedAt: Self.millis(-3_600)),
            RulesAgent(id: "a2", name: "Nightly digest script", kind: .token, clientName: nil,
                       createdAt: Self.millis(-5 * 86_400), revokedAt: nil, lastUsedAt: nil),
        ]
    }

    func rulesAgentRevoke(_ accountID: String, agentID: String) async throws(CoreClientError) {}

    func rulesReports(_ accountID: String, limit: UInt32) async throws(CoreClientError) -> [CloudReportInfo] {
        [
            CloudReportInfo(id: 3, agentName: "Weekly outreach routine", agentKind: .connector, to: ["ann@acme.com"],
                            subject: "Following up on Thursday", sentAt: Self.millis(-2 * 3_600),
                            guideCheck: ["Uses “circle back”, which your rules ban"], checkedVersion: 12,
                            matched: .messageId, messageId: "out-3", recorded: true),
            CloudReportInfo(id: 2, agentName: "Nightly digest script", agentKind: .token, to: ["team@acme.com"],
                            subject: "Digest for Tuesday", sentAt: Self.millis(-20 * 3_600), guideCheck: [],
                            checkedVersion: 12, matched: .recipientAndSubject, messageId: "out-2", recorded: true),
            CloudReportInfo(id: 1, agentName: "Weekly outreach routine", agentKind: .connector,
                            to: ["bea@globex.com"], subject: "A quick introduction", sentAt: Self.millis(-30 * 3_600),
                            guideCheck: [], checkedVersion: 11, matched: .notSeen, messageId: nil, recorded: true),
        ]
    }

    func rulesReportCount(_ accountID: String, since: Int64) async throws(CoreClientError) -> UInt32 { 3 }
}

/// Launch arguments for walks and pictures of the campaign queue:
///   -KalutaCampaignCap <n>        the day's cap (low, to show a delay)
///   -KalutaCampaignWindow NO      no send window, whatever the hour
extension CampaignsStore {
    static var launchCap: UInt32? {
        let args = UserDefaults.standard
        return args.object(forKey: "KalutaCampaignCap") == nil ? nil : UInt32(clamping: args.integer(forKey: "KalutaCampaignCap"))
    }

    static var launchWindow: Bool? {
        let args = UserDefaults.standard
        return args.object(forKey: "KalutaCampaignWindow") == nil ? nil : args.bool(forKey: "KalutaCampaignWindow")
    }
}
