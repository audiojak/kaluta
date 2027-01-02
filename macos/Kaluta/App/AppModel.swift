import AppKit
import Foundation
import Network
import Observation
import os
import UniformTypeIdentifiers

/// App-wide state: the core, the open account, and what is selected.
/// Routes core events to the stores that care (spec §14.2).
@MainActor
@Observable
final class AppModel {
    enum AccountState: Equatable {
        case starting
        case noAccount
        case signingIn
        case open(accountID: String)
        case failed(String)
    }

    /// The most messages seen waiting in the current sync, for the
    /// sidebar's progress bar; reset when sync goes idle.
    private(set) var syncTotal: UInt32 = 0

    /// How far the current download has got, 0…1.
    var syncProgress: Double {
        guard case let .syncing(pending, headers) = syncDisplay, syncTotal > 0 else { return 0 }
        return 1 - Double(pending + headers) / Double(syncTotal)
    }

    /// The Clean Up window's title: "Clean Up — you@example.com".
    var cleanUpTitle: String {
        guard let id = openAccountID else { return "Clean Up" }
        if id == Self.demoAccountID { return "Clean Up — Demo Mailbox" }
        let account = accounts.first { $0.id == id }
        return "Clean Up — " + (account?.email ?? accountEmail ?? "Mailbox")
    }

    /// Clean Up cleans the open account; not an imported mailbox, which
    /// is read-only.
    var canCleanUp: Bool { isMailOpen && !isArchive }

    /// The sidebar's heading for the open account's own mailboxes.
    var accountSectionTitle: String {
        if openAccountID == Self.demoAccountID { return "Demo Mailbox" }
        let account = accounts.first { $0.id == openAccountID }
        return account.map { $0.displayName ?? $0.email } ?? accountEmail ?? "Mailboxes"
    }

    enum SyncDisplay: Equatable {
        /// `headers`: messages waiting for headers only (tiered download).
        /// `message`: why, in the provider's words, for the footer.
        /// `checking`: a round for new mail that has taken a while (a
        /// catch-up after the app was closed), with nothing yet to download.
        case idle, checking, syncing(pending: UInt32, headers: UInt32 = 0), offline(message: String? = nil),
             error(message: String? = nil)
    }

    /// A round for new mail shows only once it has taken this long, so the
    /// footer does not flash at every quick check.
    static let checkingDelay: Duration = .seconds(2)
    @ObservationIgnored private var checkingTask: Task<Void, Never>?

    /// Until when the provider asked that nothing be sent (a rate limit),
    /// for the footer's countdown; nil when it has not.
    private(set) var syncPausedUntil: Date?

    /// The conversations whose drafts Kaluta wrote, not sent yet: marked
    /// in the Drafts list.
    var kalutaWritten: Set<String> = []
    /// Vectors for search by meaning, computed on the Mac.
    @ObservationIgnored lazy var indexer: EmbeddingIndexer? = core.map { EmbeddingIndexer(core: $0) }
    /// Conversations watched for an answer (reply-landed alerts).
    var watched: Set<String> = []
    /// The undo notice asks why a routine's conversation came back to the
    /// Inbox (Correct it once): which notice, proposal and conversation.
    struct ReasonRequest: Equatable {
        let noticeID: UUID
        let proposalID: Int64
        let threadID: String
    }
    var reasonRequest: ReasonRequest?
    /// How many times *Tell Kaluta Why* (W) asked for the notice's field.
    var reasonAsked = 0
    /// The command palette (⌘K) is showing.
    var paletteShown = false
    /// The snippets the palette offers as new messages, read as it opens.
    var paletteSnippets: [SnippetInfo] = []
    /// Drafts to be sent later, in every open account, soonest first.
    var scheduledSends: [ScheduledSendInfo] = []
    /// The wait for the next scheduled send's time.
    @ObservationIgnored var scheduledWait: Task<Void, Never>?
    /// Asks what to do with a scheduled send found long after its time.
    @ObservationIgnored var overduePrompt: (ScheduledSendInfo) async -> OverdueChoice = AppModel.askAboutOverdue

    static let demoAccountID = "demo"
    static let demoThreadCount: UInt32 = 2_000

    private(set) var accountState: AccountState = .starting

    /// The Inbox shows only threads Gmail marked Important (a per-account
    /// switch at the top of the Inbox list).
    var inboxImportantOnly: Bool {
        get { inboxImportantOnlyLoaded }
        set {
            guard newValue != inboxImportantOnlyLoaded else { return }
            inboxImportantOnlyLoaded = newValue
            if let id = openAccountID { defaults.set(newValue, forKey: Self.importantOnlyKey(id)) }
            relist()
        }
    }

    private var inboxImportantOnlyLoaded = false

    static func importantOnlyKey(_ accountID: String) -> String { "inboxImportantOnly.\(accountID)" }

    /// The Inbox leaves out threads with an open task (they carry the
    /// account's `Task` label; spec §14.8, §14.3), remembered per account.
    var inboxHidesTasks: Bool {
        get { inboxHidesTasksLoaded }
        set {
            guard newValue != inboxHidesTasksLoaded else { return }
            inboxHidesTasksLoaded = newValue
            if let id = openAccountID { defaults.set(newValue, forKey: Self.hideTasksKey(id)) }
            relist()
        }
    }

    private var inboxHidesTasksLoaded = false
    /// The open account's `Task` label, once it has one.
    var taskLabelID: String?

    static func hideTasksKey(_ accountID: String) -> String { "inboxHideTasks.\(accountID)" }

    /// The narrowing that hides emails with tasks, when on and possible.
    var hiddenTaskLabel: String? { inboxHidesTasks ? taskLabelID : nil }

    /// The open account's addresses, aliases included: rows show other
    /// people, and "Me" only when it is just you.
    private(set) var ownAddresses: Set<String> = []

    /// Every Inbox category with its counts, narrowed like the list
    /// (Important only); the tabs are `InboxCategories.visible` of these.
    private(set) var inboxCategoryCounts: [InboxCategory] = []

    /// The Inbox's category tabs are on (per account; on by default).
    var showCategories: Bool {
        get { showCategoriesLoaded }
        set {
            guard newValue != showCategoriesLoaded else { return }
            showCategoriesLoaded = newValue
            if let id = openAccountID { defaults.set(newValue, forKey: Self.showCategoriesKey(id)) }
            relist()
        }
    }

    private var showCategoriesLoaded = true

    /// The category tab the user chose (per account); the list shows it
    /// while it has mail, otherwise Primary.
    var inboxCategory: String {
        get { inboxCategoryLoaded }
        set {
            guard newValue != inboxCategoryLoaded else { return }
            inboxCategoryLoaded = newValue
            if let id = openAccountID { defaults.set(newValue, forKey: Self.inboxCategoryKey(id)) }
            relist()
        }
    }

    private var inboxCategoryLoaded = InboxCategories.primary
    @ObservationIgnored private var categoryGeneration = 0

    static func showCategoriesKey(_ accountID: String) -> String { "inboxShowCategories.\(accountID)" }
    static let dismissedTipsKey = "dismissedTips"

    /// Tips the user acted on or put away; they never come back.
    private(set) var dismissedTips: Set<String> = []

    /// The tip over the Inbox now, if any.
    var currentTip: Tip? {
        Tip.next(dismissed: dismissedTips, context: Tip.Context(
            inInbox: selectedMailboxID == "INBOX",
            searching: threads.searchQuery != nil,
            categoriesAvailable: inboxCategoryCounts.contains { $0.id != InboxCategories.primary && $0.totalCount > 0 },
            categoriesShown: showCategories,
            importantOnly: inboxImportantOnly,
            agentShown: agent.isPresented,
            importantAvailable: !isAgentMailbox,
            inboxCount: Int(mailboxes.mailboxes.first { $0.kind == .inbox }?.totalCount ?? 0),
            cleanUpAvailable: !isArchive,
            workflowsAvailable: workflowsOfferable))
    }

    /// Clean Up opened: its Inbox tip has done its work and never shows.
    func cleanUpOpened() {
        guard !dismissedTips.contains(Tip.cleanUp.rawValue) else { return }
        dismissedTips.insert(Tip.cleanUp.rawValue)
        defaults.set(Array(dismissedTips).sorted(), forKey: Self.dismissedTipsKey)
    }

    /// Act on a tip (`accept`) or put it away; either way it is done.
    func finishTip(_ tip: Tip, accept: Bool) {
        switch (tip, accept) {
        case (.categories, false): showCategories = false
        case (.importantOnly, true): inboxImportantOnly = true
        case (.agent, true):
            agent.isPresented = true
            focusAgentPrompt()
        case (.cleanUp, true): openCleanUp?()
        case (.workflows, true): turnOnWorkflows()
        default: break
        }
        dismissedTips.insert(tip.rawValue)
        defaults.set(Array(dismissedTips).sorted(), forKey: Self.dismissedTipsKey)
    }
    static func inboxCategoryKey(_ accountID: String) -> String { "inboxCategory.\(accountID)" }

    /// The tabs above the Inbox list; empty when categories are off or
    /// the account has none.
    var inboxCategoryTabs: [InboxCategory] {
        showCategories ? InboxCategories.visible(inboxCategoryCounts) : []
    }

    /// The tab the Inbox list is narrowed to, if any.
    var activeInboxCategory: String? {
        InboxCategories.active(chosen: inboxCategory, visible: inboxCategoryTabs)
    }

    /// What the thread list shows: the selected mailbox; in the Inbox,
    /// narrowed to Important when that switch is on and to the category
    /// tab when there are tabs (`INBOX+IMPORTANT+CATEGORY_SOCIAL`).
    var listMailboxID: String? {
        guard let id = selectedMailboxID, id != Self.tasksMailboxID, id != Self.guideMailboxID,
              id != Self.factsMailboxID, id != Self.knowsMailboxID, id != Self.contactsMailboxID,
              Self.campaignID(mailbox: id) == nil else { return nil }
        var parts = [id]
        if id == "INBOX" {
            if inboxImportantOnly { parts.append("IMPORTANT") }
            if let hidden = hiddenTaskLabel { parts.append("!" + hidden) }
            if let category = activeInboxCategory { parts.append(category) }
        }
        parts += ListFilter.ordered(listFilters).map(\.rawValue)
        return parts.joined(separator: "+")
    }

    /// The list filters (spec §14.3 amendment, filters): per window, kept
    /// across mailboxes, not remembered between launches.
    var listFilters: Set<ListFilter> = [] {
        didSet { if listFilters != oldValue { relist() } }
    }

    /// Run the search, or with nothing typed go back to the listing as it
    /// is now: filters or tabs may have changed during the search.
    private func searchChanged() {
        let query = filteredSearch
        let typed = searchText
        if typed.lowercased().contains("tag:"), let core {
            Task {
                let unknown = (try? await core.unknownSearchTags(typed)) ?? []
                // Only the answer for what the field says now. A tag still
                // being typed is not unknown while some tag could complete it.
                if typed == searchText {
                    unknownSearchTags = TagCompletion.stillCompleting(typed, tags: contacts.tags) ? [] : unknown
                }
            }
        } else {
            unknownSearchTags = []
        }
        guard query.isEmpty else { threads.search(query); return }
        threads.search("")
        if case .open = accountState, let id = listMailboxID, threads.searchQuery != nil || id != threads.mailboxID {
            Task { await threads.show(mailboxID: id) }
        }
    }

    /// The search as the store runs it: the typed query plus the filters'
    /// operators. Empty when nothing is typed (the filters then narrow the
    /// mailbox instead).
    var filteredSearch: String {
        let typed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return "" }
        let filters = ListFilter.ordered(listFilters).map(\.searchOperator)
        // Grouped, so `a OR b` is filtered as a whole (AND binds tighter).
        return filters.isEmpty ? typed : (["(\(typed))"] + filters).joined(separator: " ")
    }

    /// Show the list again after the Inbox's narrowing changed; the
    /// selection goes, as when choosing another mailbox.
    private func relist() {
        selectedThreadID = nil
        selectedThreadIDs = []
        guard case .open = accountState else { return }
        Task {
            await reloadInboxCategories()
            if !filteredSearch.isEmpty {
                threads.search(filteredSearch)
            } else if let id = listMailboxID, id != threads.mailboxID || threads.searchQuery != nil {
                await threads.show(mailboxID: id)
            }
        }
    }

    /// Re-count the Inbox's categories. Returns whether the list's
    /// narrowing changed as a result (a tab emptied or appeared).
    @discardableResult
    func reloadInboxCategories() async -> Bool {
        guard let core, case .open = accountState else { return false }
        categoryGeneration += 1
        let generation = categoryGeneration
        let before = listMailboxID
        let counts = (try? await core.inboxCategories(importantOnly: inboxImportantOnly, hiddenLabel: hiddenTaskLabel)) ?? []
        // A newer reload (the switch toggled again) wins.
        guard generation == categoryGeneration else { return false }
        inboxCategoryCounts = counts
        return listMailboxID != before
    }

    /// The open account's id, if any (demo included).
    var openAccountID: String? {
        if case .open(let id) = accountState { return id }
        return nil
    }
    private(set) var syncDisplay: SyncDisplay = .idle {
        didSet {
            switch syncDisplay {
            case let .syncing(pending, headers): syncTotal = max(syncTotal, pending + headers)
            default: syncTotal = 0
            }
        }
    }
    /// How the open account's backfill downloads bodies ("imap", "rest",
    /// "imap-refused"), for the sidebar's sync line.
    private(set) var backfillTransport: String?
    /// Why the account is on the Gmail API when it should be on IMAP (it
    /// failed, or was refused); nil otherwise. A quiet line in the sync
    /// footer (maintainer decision 3, docs/plans/imap-first-sync.md).
    private(set) var transportNote: String?

    /// Show `.checking` if the round is still going after `checkingDelay`.
    private func showCheckingSoon() {
        guard checkingTask == nil else { return }
        checkingTask = Task { [weak self] in
            try? await Task.sleep(for: Self.checkingDelay)
            guard !Task.isCancelled, let self else { return }
            self.checkingTask = nil
            if self.syncDisplay == .idle { self.syncDisplay = .checking }
        }
    }

    /// Who asked sync to wait, for the footer.
    var pausingService: String {
        guard let id = openAccountID, let core, core.isAgent(id) else { return "Gmail" }
        return "the mail service"
    }

    private func cancelChecking() {
        checkingTask?.cancel()
        checkingTask = nil
    }

    static func transportNote(_ d: SyncDiagnostics) -> String? {
        guard d.syncing else { return nil }
        if d.backfill.transport == "imap-refused" { return "IMAP was refused for this account" }
        if d.breakerOpenUntil != nil { return "IMAP paused after errors" }
        return nil
    }
    @ObservationIgnored private var transportCheckedAt: Date = .distantPast
    /// When mail was last checked, while that is long enough ago that what
    /// is shown may be out of date (`StaleMailNotice`); nil otherwise.
    private(set) var staleMailSince: Date?
    @ObservationIgnored private var staleMailTask: Task<Void, Never>?
    /// A round for new mail usually ends within this: the notice waits, so
    /// it does not flash each time the Mac wakes.
    static let staleMailDelay: Duration = .seconds(3)

    /// Show or clear the stale-mail notice for when mail was last checked.
    private func noteMailChecked(_ checkedAt: Date?, confirmed: Bool = false) {
        guard StaleMailNotice.isStale(checkedAt: checkedAt, now: .now), let checkedAt else {
            staleMailTask?.cancel()
            staleMailTask = nil
            if staleMailSince != nil { staleMailSince = nil }
            return
        }
        if staleMailSince != nil || confirmed {
            if staleMailSince != checkedAt { staleMailSince = checkedAt }
            return
        }
        guard staleMailTask == nil, let core, let id = openAccountID else { return }
        staleMailTask = Task { [weak self] in
            try? await Task.sleep(for: Self.staleMailDelay)
            guard !Task.isCancelled else { return }
            let diagnostics = await core.syncDiagnostics(id)
            guard !Task.isCancelled, let self, self.openAccountID == id else { return }
            self.staleMailTask = nil
            self.noteMailChecked(Self.date(ms: diagnostics.lastChecked), confirmed: true)
        }
    }

    private static func date(ms: Int64?) -> Date? {
        ms.map { Date(timeIntervalSince1970: TimeInterval($0) / 1_000) }
    }

    /// For snapshots and tests: as if mail was last checked then.
    func showStaleMail(since: Date?) {
        staleMailSince = since
    }
    /// Set when Google rejected the stored credentials; shows a banner.
    private(set) var needsReauthentication = false
    /// Accounts other than the open one whose sign-in was refused since
    /// launch: marked in the account menu until shown (`oagc-8ssu`).
    private(set) var signInNeededAccounts: Set<String> = []
    /// Why a sign-in is needed, so Settings can say what happened.
    enum ReauthenticationReason { case googleRejected, savedSignInUnavailable }
    private(set) var reauthenticationReason: ReauthenticationReason?
    /// Why the last sign-in attempt failed, for the onboarding screen.
    private(set) var signInError: String?
    private(set) var accountEmail: String?
    var selectedMailboxID: String? = "INBOX" {
        didSet { if selectedMailboxID != oldValue { mailboxChanged() } }
    }
    var selectedThreadID: String?
    /// The toolbar search field's text.
    var searchText = "" {
        didSet { if searchText != oldValue { searchChanged() } }
    }
    /// The names the search's `tag:` operators ask for that are not tags
    /// (spec §8): the list says so.
    private(set) var unknownSearchTags: [String] = []
    /// Every selected thread; actions apply to all of them.
    var selectedThreadIDs: Set<String> = []
    /// Failed changes that were undone, shown as a banner.
    private(set) var failedChanges: UInt32 = 0
    /// The changes on their way to the provider, and those given up: the
    /// sidebar's queue (spec §7.4, the queue).
    private(set) var queuedChanges: [QueuedChange] = []
    /// Invitations in conversations, by thread id, as last read (spec
    /// §14.9), and the conversation whose answer is on its way.
    private(set) var invites: [String: CalendarInvite] = [:]
    private(set) var inviteWorking: String?
    /// Messages the provider would not send, back in Drafts with why: the
    /// list column's banner.
    private(set) var failedSends: [DraftInfo] = []

    /// Opens a composer window; set by the main window, which has SwiftUI's
    /// `openWindow` action.
    @ObservationIgnored var openComposer: ((ComposeRequest) -> Void)?
    /// Opens a thread in a window of its own; set by the main window.
    @ObservationIgnored var openThreadWindow: ((ThreadWindowRequest) -> Void)?
    /// Opens the Routines window; set by the main window.
    @ObservationIgnored var openRoutines: (() -> Void)?
    @ObservationIgnored var openSyncDebugger: (() -> Void)?
    /// Opens the Clean Up window; set by the main window.
    @ObservationIgnored var openCleanUp: (() -> Void)?

    let notifier: NewMailNotifier
    let mailboxes: MailboxStore
    let threads: ThreadListStore
    let reader: ReaderStore
    /// One agent panel per account, kept once opened so a conversation on
    /// one account carries on while the window shows another (spec §7.7).
    private var agentStores: [String: AgentStore] = [:]
    private let fallbackAgent: AgentStore
    var agent: AgentStore { openAccountID.flatMap { agentStores[$0] } ?? fallbackAgent }
    /// Imports by archive account, latest status (spec §7.8).
    private(set) var imports: [String: ImportStatus] = [:]
    /// The import being set up (the sheet), then the one running (the
    /// progress sheet).
    var importDraft: ImportDraft?
    var runningImport: String?
    /// Create an Agent Mailbox, or verify one, while its sheet is open
    /// (spec §7.9).
    var agentMailboxSheet: AgentMailboxRequest?
    /// Report a Bug… or Suggest a Feature…, while its sheet is open
    /// (spec §17.1).
    var feedbackDraft: FeedbackDraft?
    /// Review mode (spec §14.10, §14.11): deciding in the whole window.
    var reviewMode: ReviewMode?
    /// Teach Kaluta's routine changes and its current item (spec §14.13).
    var routineProposals: [RoutineProposalInfo] = []
    /// Forwarding rules (spec §14.15): what Kaluta proposes, the rules, and
    /// a count that moves when a rule, a suggestion or a mark changes.
    var forwardRuleProposals: [ForwardRuleProposalInfo] = []
    var forwardRules: [ForwardRuleInfo] = []
    var forwardRulesRevision = 0
    /// A forwarding rule being edited from Teach Kaluta.
    var forwardRuleSheet: ForwardRuleSheet?
    /// What the window shows when no review is open (spec §14.13): the start
    /// screen (home) or the mail view.
    var home: WorkflowHome = .start
    /// The workflow being worked through, over the whole window.
    var workflowSession: WorkflowSession? {
        // Kaluta's background jobs wait while a workflow is on screen.
        didSet { core?.setWorkflowOpen(workflowSession != nil) }
    }
    /// The start screen's counts, estimates and Done today.
    var workflowOverview: WorkflowOverview?
    /// The week on Today: figures over time (ADR 0029).
    var weekFigures: WeekFigures?
    /// Why Kaluta's background work is waiting for an agent, when it is
    /// (`AgentWaitingNotice`).
    var agentWaiting: String? { agentWaitingShown ?? workflowOverview?.agentWaiting }
    /// For snapshots: shown whatever the core says.
    var agentWaitingShown: String?
    /// The Dashboard's catch-up line: what came in since the user last looked.
    var catchUp: CatchUp?
    /// Briefs for the next day's meetings (meeting prep).
    var meetingBriefs: [MeetingBrief] = []
    /// The Dashboard's *Tidy the Inbox* card (spec §14.12, on the
    /// Dashboard), and the suggestion being archived.
    var inboxTidy: InboxTidy?
    var tidyWorking: String?
    /// What the mode opened on, decided ones included, until Done.
    var reviewItems: [ReviewItem] = []
    /// How each decided item went, by tag; an item back in the stores
    /// (Undo) waits again whatever this says.
    var reviewOutcomes: [String: ReviewItem.Outcome] = [:]
    /// Service accounts (spec §7.9, ADR 0015) with their agents, in the
    /// accounts' order.
    var serviceAccounts: [ServiceAccountSummary] = []
    /// Service accounts' plans as the service last reported them, by
    /// service account: its agents share one.
    var servicePlans: [String: AgentMailboxPlan] = [:]
    /// Service accounts whose plan was read (or is being read) this run.
    @ObservationIgnored var fetchedServicePlans: Set<String> = []
    /// The steps of Create an Agent Mailbox while its sheet is open.
    var agentMailboxFlow: AgentMailboxFlow?
    /// Tests: record what the create sheet asks of the core.
    @ObservationIgnored var agentMailboxCallsOverride: (any AgentMailboxCalls)?
    /// Tests and snapshots: what Connect a Cloud Agent… asks of the core
    /// (spec §10.6), recorded or answered with samples.
    @ObservationIgnored var rulesAgentCallsOverride: (any RulesAgentCalls)?
    /// The task dialog, while open (spec §14.8).
    var taskDraft: TaskDraft?
    /// The bulk sheet (`⇧T`), while open.
    var bulkTasks: BulkTaskDraft?
    /// The Settings tab to show when Settings next opens.
    var settingsTab: SettingsTab = .general
    /// The user's accounts in their order, with Inbox unread counts.
    private(set) var accounts: [AccountSummary] = []
    /// Where each account's window was (mailbox, thread), restored on switch.
    @ObservationIgnored private var placeByAccount: [String: (mailbox: String?, thread: String?)] = [:]
    let routines: RoutinesStore
    /// The task list (spec §14.8).
    let tasks: TaskListStore
    /// The writing guide (spec §14.9).
    let guide: GuideStore
    /// The proposals waiting (spec §14.10): rules in the Writing Guide, facts in Facts.
    let analysis: AnalysisStore
    /// The open account's facts, with the global ones (spec §14.11).
    let facts: FactsStore
    /// The open account's contacts and what is known about them (spec §14.16).
    let contacts: ContactsStore
    /// The open account's campaigns (spec §14.17).
    let campaigns: CampaignsStore
    /// Undo for the user's mail actions, one stack per account (spec §14.6a).
    let undo: MailUndo
    /// The Clean Up window's state (spec §14.12).
    let cleanUp: CleanUpStore
    let core: CoreClient?

    private let logger = Logger(subsystem: "org.kaluta.Kaluta", category: "app")
    /// The event loop, observers and network monitor, ended with the model.
    @ObservationIgnored private let subscriptions = Subscriptions()
    var signInSession: String?

    /// The app's preferences; tests pass a throwaway suite so they never
    /// touch the real app's (the test host *is* the app).
    @ObservationIgnored let defaults: UserDefaults

    /// `defaults` defaults to the app's preferences, which are a throwaway
    /// suite under tests and scratch runs (`CoreClient.appDefaults`).
    init(core: CoreClient?, defaults: UserDefaults = CoreClient.appDefaults()) {
        self.core = core
        self.defaults = defaults
        accountEmail = defaults.string(forKey: "accountEmail")
        dismissedTips = Set(defaults.stringArray(forKey: Self.dismissedTipsKey) ?? [])
        undoSendSeconds = (defaults.object(forKey: Self.undoSendKey) as? Int).map { UInt32(clamping: $0) } ?? 10
        mailboxes = MailboxStore(core: core)
        threads = ThreadListStore(core: core)
        reader = ReaderStore(core: core, defaults: defaults)
        notifier = NewMailNotifier(defaults: defaults)
        fallbackAgent = AgentStore(core: core, defaults: defaults)
        routines = RoutinesStore(core: core)
        tasks = TaskListStore(core: core)
        guide = GuideStore(core: core)
        analysis = AnalysisStore(core: core)
        facts = FactsStore(core: core)
        contacts = ContactsStore(core: core)
        campaigns = CampaignsStore(core: core)
        undo = MailUndo(core: core)
        cleanUp = CleanUpStore(core: core, undo: undo)
        cleanUp.openComposer = { [weak self] in self?.compose($0) }
        undo.onError = { [weak self] message in
            self?.logger.error("undo failed: \(message, privacy: .private)")
            Task { await self?.threads.refresh() }
        }
    }

    /// Open the remembered account, or the demo when asked for on launch.
    func start(openDemo: Bool? = nil) async {
        let openDemo = openDemo ?? (defaults.bool(forKey: "KalutaDemo") || CoreClient.demoWorkflows)
        restoreHome()
        theme = Theme.current
        textScale = TextScale.step(nearest: defaults.double(forKey: TextScale.key))
        restoreGrouping()
        openOnToday()
        guard let core else {
            accountState = .failed("The core failed to start. See ~/Library/Logs/Kaluta/core.log.")
            return
        }
        listenForEvents(from: core)
        applyAgentPolicy()
        applyAgentModels()
        core.setSendDelay(seconds: undoSendSeconds)
        notifier.openThread = { [weak self] thread, account in
            guard let self else { return }
            Task { await self.reveal(threadID: thread, in: account) }
        }
        notifier.openGuideDecisions = { [weak self] account in
            guard let self else { return }
            Task {
                if let account, account != self.openAccountID { await self.switchAccount(to: account) }
                self.openGuideDecisionsNow()
            }
        }
        notifier.replyInThread = { [weak self] thread, account in
            Task { await self?.replyFromNotification(threadID: thread, accountID: account) }
        }
        notifier.remindTomorrow = { [weak self] thread, account in
            Task { await self?.remindTomorrow(threadID: thread, accountID: account) }
        }
        notifier.openSignIn = { [weak self] account in
            guard let self, let account, account != self.openAccountID,
                  self.accounts.contains(where: { $0.id == account }) else { return }
            Task { await self.switchAccount(to: account) }
        }
        notifier.openAnalysis = { [weak self] account in
            guard let self else { return }
            Task {
                if let account, account != self.openAccountID { await self.switchAccount(to: account) }
                await self.analysis.load()
                // The page with something new: rules first.
                if self.analysis.unseenRules || !self.analysis.unseenFacts {
                    self.openProposedRules()
                } else {
                    self.openFacts(proposed: true)
                }
            }
        }
        notifier.install()
        if openDemo {
            await openDemoMailbox()
        } else if let id = defaults.string(forKey: "accountID") {
            await open(accountID: id)
        } else if let first = try? await core.accounts().first {
            // No remembered choice (a fresh preference file): the first account.
            defaults.set(first.id, forKey: "accountID")
            await open(accountID: first.id)
        } else {
            accountState = .noAccount
        }
        // Search by meaning: its matches after the others, and the index
        // filled in the background (not in tests, which ask for it).
        threads.meaning = { [weak self] query in await self?.indexer?.related(to: query) ?? [] }
        if !CoreClient.isRunningTests { indexer?.start() }
        // Anything scheduled to send while Kaluta was not running.
        await sendDueScheduled()
        // A campaign's queue goes on where it was (spec §14.17).
        await runCampaignQueue()
        await loadWatched()
    }

    /// Which Drafts rows to mark as written by Kaluta.
    func loadKalutaWritten() async {
        kalutaWritten = (try? await core?.kalutaWrittenThreads()) ?? []
    }

    /// The writing guide, in the mail window (from a composer's "your
    /// writing guide" link).
    func showWritingGuide() {
        if let main = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") == true }) {
            main.makeKeyAndOrderFront(nil)
        }
        selectedMailboxID = Self.guideMailboxID
    }

    func openDemoMailbox() async {
        guard let core else { return }
        do {
            try await core.openAccount(Self.demoAccountID)
            let inbox = try await core.mailboxes().first { $0.kind == .inbox }
            let fresh = (inbox?.totalCount ?? 0) == 0
            if fresh, CoreClient.demoWorkflows {
                try await core.seedWorkflowDemo(threads: Self.demoThreadCount)
            } else if fresh {
                try await core.seedDemoMailbox(threads: Self.demoThreadCount)
            }
            await open(accountID: Self.demoAccountID)
            if CoreClient.demoWorkflows {
                await prepareDemoWorkflows(fresh: fresh)
            }
        } catch {
            accountState = .failed(error.message)
        }
    }

    // MARK: Sign-in

    /// Sign in to Gmail: again as the open account, or (`adding`) as a new
    /// one, in which case Google shows its account chooser and a cancelled
    /// sign-in returns to the account that was open (spec §7.7).
    /// Full mail access is asked for by default: IMAP is the default
    /// transport (docs/plans/imap-first-sync.md).
    func signIn(with client: GoogleClientConfiguration, adding: Bool = false, fullAccess: Bool = true) async {
        guard let core, client.isUsable else { return }
        let previous = openAccountID
        accountBeforeSignIn = previous
        if adding, let previous { placeByAccount[previous] = (selectedMailboxID, selectedThreadID) }
        signInError = nil
        accountState = .signingIn
        do {
            let start = try await core.beginGmailSignIn(clientID: client.clientID, clientSecret: client.clientSecret,
                                                        loginHint: adding ? nil : accountEmail,
                                                        fullAccess: fullAccess)
            signInSession = start.sessionID
            NSWorkspace.shared.open(start.authorizationURL)
            let account = try await core.completeGmailSignIn(start.sessionID)
            signInSession = nil
            defaults.set(account.accountID, forKey: "accountID")
            defaults.set(account.email, forKey: "accountEmail")
            accountEmail = account.email
            needsReauthentication = false
            reauthenticationReason = nil
            // Sync starts again below: what stopped it no longer holds.
            if case .error = syncDisplay { syncDisplay = .idle }
            if adding {
                selectedThreadIDs = []
                selectedThreadID = nil
                selectedMailboxIDSilently("INBOX")
            }
            await open(accountID: account.accountID)
        } catch {
            signInSession = nil
            if error.kind == .cancelled {
                // cancelSignIn already put the window back.
                return
            }
            logger.error("sign-in failed: \(error.message, privacy: .private)")
            signInError = error.message
            // Adding an account and giving up leaves the open one as it was.
            if let previous {
                accountState = .open(accountID: previous)
            } else {
                accountState = .noAccount
            }
        }
    }

    /// Sign an account in again, which grants the full mail access IMAP
    /// needs (an account signed in before IMAP became the default).
    func signInAgainForIMAP(_ accountID: String) async {
        await switchAccount(to: accountID)
        await signIn(with: .effective())
    }

    /// Add another Gmail account (the avatar menu's Add Account…).
    func addAccount() async {
        await signIn(with: .effective(), adding: true)
    }

    /// Stop waiting for the browser. Adding an account returns to the one
    /// that was open; otherwise back to onboarding.
    func cancelSignIn() {
        if let session = signInSession { core?.cancelGmailSignIn(session) }
        signInSession = nil
        if let previous = accountBeforeSignIn {
            accountState = .open(accountID: previous)
        } else {
            accountState = .noAccount
        }
    }

    func signOut() async {
        guard let core, case let .open(accountID) = accountState else { return }
        try? await core.signOut(accountID)
        defaults.removeObject(forKey: "accountID")
        selectedThreadID = nil
        accountState = .noAccount
    }

    // MARK: Account

    private func open(accountID: String, startingSync: Bool = true) async {
        guard let core else { return }
        do {
            try await core.openAccount(accountID)
            if agentStores[accountID] == nil {
                let store = makeAgentStore(core: core, accountID: accountID)
                agentStores[accountID] = store
                // Which agents are ready, found now: the agent bar says
                // "Looking for Claude…" until it knows, and the workflows
                // are offered once one is (spec §14.13).
                Task { await store.loadProviders() }
            }
            accountState = .open(accountID: accountID)
            await mailboxes.reload()
            await reloadAccounts()
            inboxImportantOnlyLoaded = defaults.bool(forKey: Self.importantOnlyKey(accountID))
            inboxHidesTasksLoaded = defaults.bool(forKey: Self.hideTasksKey(accountID))
            taskLabelID = try? await core.taskLabelID()
            showCategoriesLoaded = defaults.object(forKey: Self.showCategoriesKey(accountID)) as? Bool ?? true
            inboxCategoryLoaded = defaults.string(forKey: Self.inboxCategoryKey(accountID)) ?? InboxCategories.primary
            await reloadInboxCategories()
            ownAddresses = await core.ownAddresses()
            reader.ownAddresses = ownAddresses
            await threads.show(mailboxID: listMailboxID ?? "INBOX")
            await tasks.load()
            // A learning run the app quit in the middle of carries on
            // (spec §14.9); a paused one waits for the user.
            guideProgress = try? await core.guideProgress()
            if guideProgress?.run?.status == .running { _ = try? await core.resumeGuideRun() }
            analysisProgress = try? await core.analysisProgress()
            analysisDaily = (try? await core.analysisSettings())?.dailyReview ?? true
            await analysis.load()
            // This account's facts, not the last one's (ids overlap).
            facts.selection = nil
            factsRevision += 1
            await facts.load()
            // Nor the last account's contacts: they are per account.
            contacts.reset()
            await contacts.load()
            campaigns.reset()
            await campaigns.load()
            await checkGuideInvite()
            if let summary = accounts.first(where: { $0.id == accountID }) {
                accountEmail = summary.email
                defaults.set(summary.email, forKey: "accountEmail")
            }
            needsReauthentication = false
            reauthenticationReason = nil
            backfillTransport = nil
            syncPausedUntil = nil
            noteMailChecked(nil)
            cancelChecking()
            if core.isAgent(accountID) { Task { await refreshAgentPlan(accountID) } }
            await refreshFailedSends()
            await refreshQueuedChanges()
            // An imported mailbox has no server and no sign-in (spec §7.8).
            if accountID != Self.demoAccountID, !core.isArchive(accountID) {
                // A Keychain that will not hand over the sign-in (for example
                // after an unsigned rebuild) means "sign in again", not silence.
                let hasCredentials: Bool
                do {
                    hasCredentials = try core.accountHasCredentials(accountID)
                } catch {
                    logger.warning("stored sign-in unreadable: \(error.message, privacy: .public)")
                    hasCredentials = false
                }
                if hasCredentials {
                    if startingSync {
                        try core.startSync()
                        // The other accounts sync behind this one (spec §7.7).
                        Task { _ = try? await core.startAllSync() }
                    }
                    observeLifecycle()
                } else {
                    needsReauthentication = true
                    reauthenticationReason = .savedSignInUnavailable
                }
            }
        } catch {
            logger.error("opening account failed: \(error.message, privacy: .private)")
            accountState = .failed(error.message)
        }
    }

    // MARK: Menus

    var isMailOpen: Bool {
        if case .open = accountState { return true }
        return false
    }

    /// Bumped to move focus to the toolbar search field.
    private(set) var searchFocusRequests = 0

    func focusSearch() {
        searchFocusRequests += 1
    }

    /// Bumped to put the keyboard in the thread list (Tab from the sidebar),
    /// so the arrows move between messages.
    private(set) var threadListFocusRequests = 0

    func focusThreadList() {
        threadListFocusRequests += 1
    }

    /// The main window's Tab loop (spec §14.3).
    @ObservationIgnored let focus = FocusCycle()
    /// The sidebar's shortcuts, shown while ⌘ is held.
    @ObservationIgnored let shortcutHints = ShortcutHints()

    /// A message is shown in the reader, so it is a stop in the Tab loop.
    var readerShown: Bool {
        pageOpensMail && showsConversation
    }

    /// Bumped when routines change, so their views reload.
    private(set) var routinesRevision = 0
    /// Bumped when a task was added, changed or removed (spec §14.8).
    private(set) var tasksRevision = 0
    /// Bumped when a workflow set starts, changes or finishes (spec §14.13).
    private(set) var workflowsRevision = 0
    /// Settings › General › Workflows, kept here so views follow it.
    var workflowsPreference = false
    /// Settings › General › Window: the look. Views read it so a change
    /// in Settings redraws them; tokens read `Theme.current`.
    var theme = Theme.standard
    /// The mail list's and reader's text size (⌘+ and ⌘−), kept.
    var textScale: CGFloat = 1 {
        didSet {
            TextScale.current = textScale
            if textScale != oldValue { defaults.set(Double(textScale), forKey: TextScale.key) }
        }
    }
    /// One window: a conversation is open in the list's place.
    var conversationOpen = false
    /// Mailboxes shown grouped by what is needed (ADR 0028 line 6).
    var groupedMailboxes: Set<String> = []
    /// The triage suggestions read for the rows loaded, by thread.
    var triageSuggestions: [String: TriageSuggestion] = [:]
    @ObservationIgnored var suggestionsRead: Set<String> = []
    @ObservationIgnored var suggestionsRevision = -1
    /// Bumped when the Inbox changes, so the start screen recounts.
    private(set) var inboxRevision = 0
    /// Bumped when the writing guide changed (spec §14.9).
    private(set) var guideRevision = 0
    /// The learning run's progress and the decisions waiting (spec §14.9).
    var guideProgress: GuideProgress?
    /// The daily review's state for the open account (spec §14.10).
    var analysisProgress: AnalysisProgress?
    /// Why the last Analysis action failed, shown in its header.
    var analysisError: String?
    /// Bumped when facts change (spec §14.11); views showing them reload.
    private(set) var factsRevision = 0
    /// Bumped when an agent mailbox's publishing to a rules server moved on
    /// (spec §10.6); its status line reloads.
    private(set) var rulesRevision = 0
    /// Whether the open account reviews daily (for the header's wording).
    var analysisDaily = true
    /// Accounts with Analysis proposals not seen yet: the account menu's dots.
    var unseenAnalysisAccounts: Set<String> = []
    /// A sheet of the Writing Guide section, while open.
    var guideSheet: GuideSheet?
    /// Why the last guide action failed, shown in the section.
    var guideError: String?
    /// The invitation to a first run, or decisions waiting after one.
    var guidePrompt: GuidePrompt?
    /// The account whose invitation was put off: its banner shows until a
    /// run starts or it is dismissed.
    var guideBannerAccount: String?
    @ObservationIgnored var guideInviteChecked: Set<String> = []
    /// How long a thread shows before it is marked read, so passing over
    /// threads with j/k or the arrows does not mark each one (tests shorten
    /// it).
    @ObservationIgnored var readDelay: Duration = .milliseconds(800)
    @ObservationIgnored private var readOnShow: Task<Void, Never>?
    /// Opens Settings on the Agents tab (set by the window).
    @ObservationIgnored var openAgentSettings: (() -> Void)?

    // MARK: Agent

    static let agentApprovalKey = "agentApproveTools"

    /// Push the user's approval choices to the core (they live in defaults).
    func applyAgentPolicy() {
        let tools = defaults.stringArray(forKey: Self.agentApprovalKey) ?? []
        do {
            try core?.setAgentPolicy(tools)
        } catch {
            logger.error("agent policy rejected: \(error.message, privacy: .private)")
        }
    }

    /// Where each agent's model choice is kept (Settings › Agents).
    static func agentModelKey(_ provider: String) -> String { "agentModel.\(provider)" }

    /// The model chosen for `provider`; nil: its CLI's own setting.
    func agentModel(for provider: String) -> String? {
        defaults.string(forKey: Self.agentModelKey(provider)).flatMap { $0.isEmpty ? nil : $0 }
    }

    func setAgentModel(_ model: String?, for provider: String) {
        defaults.set(model, forKey: Self.agentModelKey(provider))
        core?.setAgentModel(provider: provider, model: model)
    }

    /// Where each agent's quick-task model choice is kept.
    static func agentQuickModelKey(_ provider: String) -> String { "agentQuickModel.\(provider)" }

    /// The model chosen for `provider`'s quick tasks: a model, "same" for
    /// the one other work uses, or nil for Kaluta's pick.
    func agentQuickModel(for provider: String) -> String? {
        defaults.string(forKey: Self.agentQuickModelKey(provider)).flatMap { $0.isEmpty ? nil : $0 }
    }

    func setAgentQuickModel(_ model: String?, for provider: String) {
        defaults.set(model, forKey: Self.agentQuickModelKey(provider))
        core?.setAgentQuickModel(provider: provider, model: model)
    }

    /// Push each agent's chosen model to the core (they live in defaults).
    func applyAgentModels() {
        for provider in ["claude-code", "codex"] {
            core?.setAgentModel(provider: provider, model: agentModel(for: provider))
            core?.setAgentQuickModel(provider: provider, model: agentQuickModel(for: provider))
        }
    }

    /// Bumped to move focus to the agent prompt (⌘K).
    private(set) var agentFocusRequests = 0

    /// ⌘K from any window: the mail window comes forward first. As it
    /// becomes key, AppKit gives the keyboard back to whatever had it there
    /// (the message list), so the prompt's turn comes just after that.
    func focusAgentPrompt() {
        if let main = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") == true }),
           let key = NSApp.keyWindow, key !== main {
            main.makeKeyAndOrderFront(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(150)) { [weak self] in
                self?.agentFocusRequests += 1
            }
            return
        }
        agentFocusRequests += 1
    }

    /// Ask the agent, with references to what the user is looking at.
    func askAgent(_ prompt: String) async {
        let context = promptContext
        if let id = openAccountID {
            RecentPrompts(defaults: defaults).record(prompt, for: id)
            recentPromptsRevision += 1
        }
        await agent.send(prompt, context: context)
    }

    /// What the user is looking at, as references (spec §9.7): the list on
    /// screen is the context, and a selection narrows it.
    var promptContext: PromptContextInfo {
        let targets = actionTargets
        let visible = targets.isEmpty && listDescription != nil
            ? Array(threads.rows.prefix(Self.maxVisibleInPrompt).map(\.id)) : []
        return PromptContextInfo(mailboxId: selectedMailboxID, listDescription: listDescription,
                                 visibleThreadIds: visible, selectedThreadIds: targets, searchQuery: threads.searchQuery)
    }

    /// The most rows a prompt names; the description carries the total.
    static let maxVisibleInPrompt = 100

    /// One line on what the thread list shows, for the agent: "Inbox ›
    /// Primary · 34 conversations · Important only". Nil for the Tasks,
    /// Writing Guide and Facts pages, which show no mail list.
    var listDescription: String? {
        let searching = threads.searchQuery != nil
        guard searching || listMailboxID != nil else { return nil }
        var parts: [String] = []
        if searching {
            parts.append("Search results")
        } else {
            var name = mailboxes.mailboxes.first { $0.id == selectedMailboxID }.map { LabelTree.leafName($0.name) }
                ?? "Mailbox"
            if selectedMailboxID == "INBOX", let tab = activeInboxCategory { name += " › " + InboxCategories.title(tab) }
            parts.append(name)
        }
        let count = threads.rows.count
        var conversations = count == 1 ? "1 conversation" : "\(count.formatted()) conversations"
        if threads.hasMore { conversations += " loaded so far" }
        parts.append(conversations)
        if !searching, selectedMailboxID == "INBOX" {
            if inboxImportantOnly { parts.append("Important only") }
            if hiddenTaskLabel != nil { parts.append("Tasks hidden") }
        }
        if !listFilters.isEmpty { parts.append(ListFilter.ordered(listFilters).map(\.title).joined(separator: ", ")) }
        return parts.joined(separator: " · ")
    }

    // MARK: Agent suggestions (spec §14.6b)

    /// The prompt capsule's text, shared so a suggestion can fill it.
    var agentPromptDraft = ""
    /// Bumped when recent prompts change, so chips recompute.
    private(set) var recentPromptsRevision = 0

    /// What is on screen, for the suggestions.
    var suggestionContext: SuggestionContext {
        let targets = actionTargets
        let mailbox = mailboxes.mailboxes.first { $0.id == selectedMailboxID }
        let attachment = targets.count == 1 && reader.detail?.thread.id == targets.first && !reader.attachments.isEmpty
        return SuggestionContext(selectedCount: targets.count, mailboxID: selectedMailboxID,
                                 unreadInMailbox: Int(mailbox?.unreadCount ?? 0), searchQuery: threads.searchQuery,
                                 hasAttachment: attachment, canDraft: !isArchive)
    }

    /// Up to four chips over the empty prompt field.
    var agentChips: [AgentSuggestion] {
        _ = recentPromptsRevision
        let recent = openAccountID.map { RecentPrompts(defaults: defaults).prompts(for: $0) } ?? []
        return AgentSuggestions.chips(for: suggestionContext, recent: recent, day: AgentSuggestions.today())
    }

    /// A suggestion was chosen: send it, or put it in the field when it
    /// needs the user's words.
    /// Put an example in the prompt for the user to send or change (the
    /// agent column's examples).
    func fillPrompt(_ suggestion: AgentSuggestion) {
        agentPromptDraft = suggestion.fillText
        focusAgentPrompt()
    }

    func choose(_ suggestion: AgentSuggestion) {
        if suggestion.fillsOnly {
            agentPromptDraft = suggestion.fillText
            focusAgentPrompt()
        } else {
            agentPromptDraft = ""
            Task { await askAgent(suggestion.text) }
        }
    }

    /// Settings › Agents › Clear Suggestions History.
    func clearSuggestionHistory() {
        RecentPrompts(defaults: defaults).clear(accounts.map(\.id) + [openAccountID].compactMap { $0 })
        recentPromptsRevision += 1
    }

    // MARK: Notifications

    /// The Dock badge: Inbox unread across every account, or the open
    /// mailbox's when there are no accounts (the demo).
    func updateBadge() {
        let current = mailboxes.mailboxes.first { $0.kind == .inbox }?.unreadCount ?? 0
        let others = accounts.filter { $0.id != openAccountID }.reduce(UInt32(0)) { $0 + $1.inboxUnread }
        notifier.updateBadge(inboxUnread: current + others)
    }

    // MARK: Accounts

    func reloadAccounts() async {
        guard let core else { return }
        if let fresh = try? await core.accounts(), fresh != accounts { accounts = fresh }
        // Agents came or went: their service accounts too.
        let agents = Set(accounts.filter { $0.kind == .agent }.map(\.id))
        if agents != Set(serviceAccounts.flatMap(\.agentAccountIds)) { await reloadServiceAccounts() }
        updateBadge()
    }

    /// Show another account (spec §7.7). Its sync is already running in the
    /// background; the window re-binds to its store, and returns to where
    /// that account was last left. Open composers keep their own account.
    func switchAccount(to accountID: String) async {
        guard accountID != openAccountID, core != nil else { return }
        if let current = openAccountID {
            placeByAccount[current] = (selectedMailboxID, selectedThreadID)
        }
        defaults.set(accountID, forKey: "accountID")
        // Its own notice says it from here on.
        signInNeededAccounts.remove(accountID)
        let place = placeByAccount[accountID]
        selectedThreadIDs = []
        selectedThreadID = nil
        searchText = ""
        selectedMailboxIDSilently(place?.mailbox ?? "INBOX")
        await open(accountID: accountID, startingSync: false)
        // The index is the open account's: start on this one's backlog.
        if !CoreClient.isRunningTests { indexer?.start() }
        await loadWatched()
        routinesRevision += 1
        if let thread = place?.thread, threads.rows.contains(where: { $0.id == thread }) {
            selectedThreadID = thread
        }
    }

    // MARK: Import (spec §7.8)

    /// Accounts › Create an Account from an Archived Mailbox…: pick an .mbox
    /// file or a folder of them.
    func beginImport() async {
        let panel = NSOpenPanel()
        panel.title = "Create an Account from an Archived Mailbox"
        panel.message = "Choose an .mbox file, or a folder of them (for example from Google Takeout)."
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [UTType(filenameExtension: "mbox") ?? .data, .folder]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        await prepareImport(path: url.path)
    }

    /// Look at the mailbox and open the import sheet with suggestions.
    func prepareImport(path: String) async {
        guard let core else { return }
        do {
            let scan = try await core.scanMailbox(path)
            importDraft = ImportDraft(path: path, scan: scan, name: scan.suggestedName,
                                      addresses: scan.suggestedAddress ?? "")
        } catch {
            importDraft = ImportDraft(path: path, scan: nil, name: "", addresses: "", error: error.message)
        }
    }

    /// Start the import the sheet describes; the progress sheet follows it
    /// and the new account opens when it is done.
    func confirmImport() async {
        guard let core, let draft = importDraft, draft.scan != nil else { return }
        do {
            let id = try await core.startImport(path: draft.path, name: draft.name, myAddresses: draft.addressList)
            importDraft = nil
            runningImport = id
        } catch {
            importDraft?.error = error.message
        }
    }

    func cancelRunningImport() {
        guard let id = runningImport else { return }
        core?.cancelImport(id)
    }

    /// Close the progress sheet; show the imported account if it has mail.
    func finishImport(show: Bool) async {
        guard let id = runningImport else { return }
        runningImport = nil
        if show { await switchAccount(to: id) }
    }

    /// Re-read the backfill transport at most every few seconds.
    private func refreshTransport(force: Bool = false) {
        // While mail is out of date every status change is read, so the
        // notice goes as soon as a round goes through.
        guard let core, let id = openAccountID,
              force || staleMailSince != nil || Date().timeIntervalSince(transportCheckedAt) > 5 else { return }
        transportCheckedAt = Date()
        Task {
            let diagnostics = await core.syncDiagnostics(id)
            guard openAccountID == id else { return }
            if backfillTransport != diagnostics.backfill.transport { backfillTransport = diagnostics.backfill.transport }
            let note = Self.transportNote(diagnostics)
            if transportNote != note { transportNote = note }
            noteMailChecked(Self.date(ms: diagnostics.lastChecked))
        }
    }

    /// Tag notifications with their account; the label only matters when
    /// the user has more than one.
    func notificationTag(for accountID: String?) -> NewMailNotifier.AccountTag? {
        guard let accountID else { return nil }
        let label = accounts.count > 1 ? accounts.first { $0.id == accountID }.map { $0.displayName ?? $0.email } : nil
        return .init(id: accountID, label: label)
    }

    /// Remove an account from this Mac (Settings). If it is on screen, the
    /// next account opens; with none left, onboarding.
    func removeAccount(_ accountID: String) async {
        guard let core else { return }
        // Its agent session ends with it, before its store goes.
        agentStores[accountID]?.newConversation()
        do {
            try await core.removeAccount(accountID)
        } catch {
            logger.error("removing an account failed: \(error.message, privacy: .private)")
            return
        }
        agentStores[accountID] = nil
        placeByAccount[accountID] = nil
        let wasOpen = openAccountID == accountID
        await reloadAccounts()
        guard wasOpen else { return }
        if let next = accounts.first {
            accountState = .starting
            await switchAccount(to: next.id)
        } else {
            defaults.removeObject(forKey: "accountID")
            defaults.removeObject(forKey: "accountEmail")
            accountEmail = nil
            selectedThreadID = nil
            accountState = .noAccount
        }
    }

    /// Switch to the account at `position` in the switcher, as its sections
    /// show them (⌃1–⌃9).
    func switchAccount(position: Int) async {
        let shown = accountMenuGroups.flatMap(\.accounts)
        guard shown.indices.contains(position) else { return }
        await switchAccount(to: shown[position].id)
    }

    /// Show a thread from a notification: switch to its account if need
    /// be, then to the Inbox, and select it.
    func reveal(threadID: String, in accountID: String?) async {
        if let accountID, accountID != openAccountID, accounts.contains(where: { $0.id == accountID }) {
            await switchAccount(to: accountID)
        }
        reveal(threadID: threadID)
    }

    /// Show a thread from a notification: switch to the Inbox, and to its
    /// category tab, and select it.
    func reveal(threadID: String) {
        if selectedMailboxID != "INBOX" { selectedMailboxID = "INBOX" }
        listFilters = []
        searchText = ""
        selectedThreadIDs = []
        selectedThreadID = threadID
        guard let core else { return }
        Task {
            guard let labels = try? await core.thread(threadID)?.thread.labelIds else { return }
            // Hidden by Important only: show the whole Inbox.
            if inboxImportantOnly, !labels.contains("IMPORTANT") { inboxImportantOnly = false }
            // New mail may be the first in its tab: count before choosing.
            await reloadInboxCategories()
            let tab = InboxCategories.category(of: labels, in: inboxCategoryCounts.map(\.id))
            if !inboxCategoryTabs.isEmpty, tab != activeInboxCategory { inboxCategory = tab }
            // Changing the narrowing clears the selection; this one is the point.
            selectedThreadID = threadID
        }
    }


    // MARK: Compose

    /// The message Reply and Forward act on: the one clicked in the thread
    /// being read, else the latest that is not a draft.
    var replyTargetMessageID: String? {
        guard let detail = reader.detail, detail.thread.id == selectedThreadID else { return nil }
        return reader.replyTargetMessageID
    }

    /// Load Remote Images (⇧⌘I) has something to load: the workflow's
    /// email on screen, or the conversation in the reader.
    var canLoadImagesOnScreen: Bool {
        if showsWorkflows {
            guard let session = workflowSession, let id = session.current.flatMap(threadID(of:)) else { return false }
            return session.rendered[id]?.hasRemoteImages == true && !workflowImagesAllowed(id, session: session)
        }
        return reader.hasRemoteImages && !reader.allowsRemoteImages
    }

    func loadImagesOnScreen() {
        if showsWorkflows {
            guard let session = workflowSession, let id = session.current.flatMap(threadID(of:)) else { return }
            session.imagesLoaded.insert(id)
        } else {
            reader.loadRemoteImagesForThread()
        }
    }

    /// The account on screen is an imported mailbox (spec §7.8): it cannot
    /// compose, reply, forward or send. The core refuses too; this keeps
    /// the commands from being offered.
    var isArchive: Bool {
        accounts.first { $0.id == openAccountID }?.kind == .archive
    }

    /// Read which sends failed (drafts back with an error).
    func refreshFailedSends() async {
        let failed = ((try? await core?.drafts()) ?? []).filter { $0.status == .failed }
        if failed.map(\.id) != failedSends.map(\.id) || failed.map(\.error) != failedSends.map(\.error) {
            failedSends = failed
        }
    }

    /// The account on screen is an agent's mailbox (spec §7.9).
    var isAgentMailbox: Bool {
        accounts.first { $0.id == openAccountID }?.kind == .agent
    }

    /// The conversation in Gmail on the web, in the open Gmail account: the
    /// email exactly as Gmail shows it. Nil for other kinds of mailbox.
    func gmailURL(threadID: String) -> URL? {
        guard accounts.first(where: { $0.id == openAccountID })?.kind == .gmail, let email = accountEmail,
              var url = URLComponents(string: "https://mail.google.com/mail/u/") else { return nil }
        url.queryItems = [URLQueryItem(name: "authuser", value: email)]
        url.fragment = "all/\(threadID)"
        return url.url
    }

    func openInGmail(threadID: String) {
        if let url = gmailURL(threadID: threadID) { NSWorkspace.shared.open(url) }
    }

    static let cannotSendReason = "This is an imported mailbox; it cannot send mail."

    func compose(_ request: ComposeRequest) {
        guard !isArchive else { return }
        openComposer?(request)
    }

    /// In the task list, the reply answers the selected task: sending it
    /// completes the task (spec §14.8).
    func reply(all: Bool) {
        guard let id = replyTargetMessageID else { return }
        compose(.reply(messageID: id, all: all, task: answeringTaskID))
    }

    func forward() {
        guard let id = replyTargetMessageID else { return }
        compose(.forward(messageID: id, task: answeringTaskID))
    }

    // MARK: Actions on the selection

    /// The threads an action applies to: the multi-selection, else the one
    /// being read.
    var actionTargets: [String] {
        if !selectedThreadIDs.isEmpty { return threads.rows.map(\.id).filter(selectedThreadIDs.contains) }
        return selectedThreadID.map { [$0] } ?? []
    }

    /// Archive (or trash): rows leave at once and the next row is selected.
    func archiveSelection() {
        removeFromList(.archive) { core, ids in try await core.archive(ids) }
    }

    func trashSelection() {
        removeFromList(.trash) { core, ids in try await core.trash(ids) }
    }

    /// The Spam mailbox is on screen: the junk action is Not Junk there.
    var isSpamMailbox: Bool { selectedMailboxID == "SPAM" && threads.searchQuery == nil }

    /// Junk is for received mail: not offered in Sent or Drafts.
    var canJunk: Bool { !["SENT", "DRAFT"].contains(selectedMailboxID ?? "") }

    /// Mark as Junk, or Not Junk in Spam (spec §14.3 amendment, junk).
    func toggleJunkSelection() {
        guard canJunk else { return }
        if isSpamMailbox {
            removeFromList(.notJunk) { core, ids in try await core.notJunk(ids) }
        } else {
            removeFromList(.junk) { core, ids in try await core.markJunk(ids) }
        }
    }

    func moveSelectionToInbox() {
        let ids = actionTargets
        guard let core, !ids.isEmpty else { return }
        // One conversation a routine filed: back to the Inbox, and Kaluta
        // proposes a change to the routine (spec §14.13 amendment 2026-11-18).
        if ids.count == 1, let row = threads.rows.first(where: { $0.id == ids[0] }),
           row.labelIds.contains(where: { chipLabels[$0]?.routine == true }) {
            if selectedMailboxID != "INBOX" { dropFromList(ids) }
            Task { await correctRoutine(threadID: ids[0]) }
            return
        }
        if selectedMailboxID != "INBOX" { dropFromList(ids) }
        Task { await perform(UndoableAction(kind: .moveToInbox, count: ids.count)) { try await core.moveToInbox(ids) } }
    }

    /// A thread was shown (spec §14.4): with unread mail in it, it is marked
    /// read, in Gmail too, once it has been in view for `readDelay`. In the
    /// main window it must still be the selection then; a thread window is
    /// looked at as it opens. No undo notice: "u" marks it unread again.
    func threadShown(_ threadID: String, hasUnread: Bool, inMainWindow: Bool) {
        if inMainWindow { readOnShow?.cancel() }
        guard hasUnread, let core else { return }
        let delay = readDelay
        let task = Task { [weak self] in
            if inMainWindow {
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled, let self, self.selectedThreadID == threadID, self.selectedThreadIDs.count <= 1
                else { return }
            }
            self?.threads.optimisticallyUpdate([threadID]) { $0.unreadCount = 0 }
            _ = try? await core.setRead([threadID], true)
        }
        if inMainWindow { readOnShow = task }
    }

    /// Toggle read: if any target is unread, mark all read; else all unread.
    func toggleReadSelection() {
        let ids = actionTargets
        guard let core, !ids.isEmpty else { return }
        let anyUnread = threads.rows.contains { ids.contains($0.id) && $0.unreadCount > 0 }
        threads.optimisticallyUpdate(Set(ids)) { $0.unreadCount = anyUnread ? 0 : max($0.unreadCount, 1) }
        let action = UndoableAction(kind: anyUnread ? .read : .unread, count: ids.count)
        Task { await perform(action) { try await core.setRead(ids, anyUnread) } }
    }

    func toggleStarSelection() {
        let ids = actionTargets
        guard let core, !ids.isEmpty else { return }
        let allStarred = threads.rows.filter { ids.contains($0.id) }.allSatisfy(\.isStarred)
        threads.optimisticallyUpdate(Set(ids)) { $0.isStarred = !allStarred }
        if selectedMailboxID == "STARRED", allStarred { dropFromList(ids) }
        let action = UndoableAction(kind: allStarred ? .unstar : .star, count: ids.count)
        Task { await perform(action) { try await core.setStarred(ids, !allStarred) } }
    }

    func setLabel(_ labelID: String, applied: Bool) {
        let ids = actionTargets
        guard let core, !ids.isEmpty else { return }
        if !applied, selectedMailboxID == labelID { dropFromList(ids) }
        let name = labelName(labelID)
        let action = UndoableAction(kind: applied ? .label(name) : .unlabel(name), count: ids.count)
        Task {
            await perform(action) {
                try await core.modifyLabels(ids, add: applied ? [labelID] : [], remove: applied ? [] : [labelID])
            }
        }
    }

    /// A label's last path segment, for the notice.
    private func labelName(_ labelID: String) -> String {
        mailboxes.mailboxes.first { $0.labelId == labelID }.map { LabelTree.leafName($0.name) } ?? "label"
    }

    // MARK: Undo (spec §14.6a)

    static let undoSendKey = "undoSendSeconds"
    static let undoSendChoices: [UInt32] = [0, 5, 10, 20, 30]

    /// Settings › General › Undo send: how long a send waits (0 = off).
    var undoSendSeconds: UInt32 = 10 {
        didSet {
            defaults.set(Int(undoSendSeconds), forKey: Self.undoSendKey)
            core?.setSendDelay(seconds: undoSendSeconds)
        }
    }

    /// A composer sent a message that is held: offer to take it back.
    /// Open a thread's draft in a composer (the Drafts mailbox: Edit
    /// Draft, a double-click or Return). A draft written elsewhere becomes
    /// a local draft the first time, attachments included; saving it
    /// updates the same draft on Gmail.
    /// Open threads in windows of their own (Return or double-click in the
    /// list); a draft opens in the composer instead. At most ten at once.
    func openThreads(_ ids: [String]? = nil) {
        guard let account = openAccountID else { return }
        let chosen = ids ?? (selectedThreadIDs.isEmpty ? selectedThreadID.map { [$0] } ?? [] : Array(selectedThreadIDs))
        let drafts = Set(threads.rows.filter { $0.labelIds.contains("DRAFT") }.map(\.id))
        // One conversation opens in the list's place (ADR 0028), not in
        // a window of its own. Not from a workflow, which has the
        // window: there the list is not on screen.
        if workflowSession == nil, isMailPage, chosen.count == 1, !drafts.contains(chosen[0]), selectedMailboxID != "DRAFT" {
            selectedThreadIDs = []
            selectedThreadID = chosen[0]
            openConversation()
            return
        }
        for id in chosen.prefix(10) {
            if drafts.contains(id) || selectedMailboxID == "DRAFT" {
                editDraft(threadID: id)
            } else {
                openThreadWindow?(ThreadWindowRequest(accountID: account, threadID: id))
            }
        }
    }

    func editDraft(threadID: String? = nil) {
        guard let core, let threadID = threadID ?? selectedThreadID, let account = openAccountID else { return }
        Task {
            guard let detail = try? await core.thread(threadID),
                  let message = detail.messages.last(where: \.isDraft) else { return }
            do {
                let draft = try await core.openDraft(message.id, in: account)
                compose(.draft(id: draft.id))
            } catch let error as CoreClientError {
                logger.error("open draft failed: \(error.message, privacy: .private)")
                undo.show("Couldn't open the draft: \(error.message)", accountID: account, offersUndo: false)
            } catch {}
        }
    }

    /// "Sent to Ana", "Sent to Ana and Ben", "Sent to Ana, Ben and 3 others".
    static func sentNotice(to names: [String]) -> String {
        switch names.count {
        case 0: "Sent"
        case 1: "Sent to \(names[0])"
        case 2: "Sent to \(names[0]) and \(names[1])"
        default: "Sent to \(names[0]), \(names[1]) and \(names.count - 2) other\(names.count == 3 ? "" : "s")"
        }
    }

    /// An account's agent panel; an approved send it holds can be taken
    /// back from its card (spec §14.6a), reopening the draft for review.
    private func makeAgentStore(core: CoreClient, accountID: String) -> AgentStore {
        let store = AgentStore(core: core, defaults: defaults)
        store.heldUntil = { draftID in await core.sendHeldUntil(draftID, in: accountID) }
        store.takeBack = { [weak self, weak store] draftID in
            guard await core.cancelSend(draftID, in: accountID) else { return false }
            guard let self else { return true }
            if accountID != self.openAccountID { await self.switchAccount(to: accountID) }
            self.compose(.review(draftID: draftID, agent: AgentStore.assistantName))
            return true
        }
        return store
    }

    /// A message was sent (or is held for Undo Send). Sent with *Send and
    /// finish the task*, its task is done, with Undo (spec §14.13).
    /// With `archiveThreadID` (*Send and Archive*) the conversation it
    /// answers is read and archived, as a reply sent from a workflow is;
    /// taking the send back, or ⌘Z, brings it back to the Inbox.
    /// A send that is not held says whom it went to (`recipients`, names
    /// else addresses): a held one shows Undo Send instead.
    func messageSent(heldDraftID: Int64?, taskID: Int64?, finishTask: Bool, archiveThreadID: String? = nil,
                     recipients: [String] = [], accountID: String) async {
        // Not held and nothing else to say it: the receipt (design review
        // 2026-12, J05-1 and J11-4). An archive or a finished task below
        // says its own.
        if heldDraftID == nil, archiveThreadID == nil, !recipients.isEmpty {
            undo.show(Self.sentNotice(to: recipients), accountID: accountID, offersUndo: false)
        }
        var unarchive: (@MainActor () async -> Void)?
        if let thread = archiveThreadID, let core, accountID == openAccountID {
            let read = try? await core.setRead([thread], true)
            if let token = try? await core.archive([thread]) {
                unarchive = {
                    _ = try? await core.undo(token)
                    if let read { _ = try? await core.undo(read) }
                }
                // Not held (Undo Send is off): the archive is its own step.
                if heldDraftID == nil, let unarchive {
                    undo.record(accountID: accountID, actionName: "Archive", noticeText: "Sent and archived",
                                undo: unarchive,
                                redo: {
                                    if let read { _ = try? await core.redo(read) }
                                    _ = try? await core.redo(token)
                                })
                }
            }
        }
        if let heldDraftID {
            sendHeld(draftID: heldDraftID, accountID: accountID, taskID: finishTask ? taskID : nil, alsoUndo: unarchive)
        }
        guard finishTask, let taskID, let core,
              let task = try? await core.listTasks(includeDone: true).first(where: { $0.id == taskID }), !task.done,
              (try? await core.setTaskDone(task.id, true)) != nil
        else { return }
        await tasks.load()
        // While a send is held, its Undo Send notice stays on screen; ⌘Z
        // still reopens the task first.
        undo.record(accountID: accountID, actionName: "Complete Task",
                    noticeText: "Task done: “\(task.title)”", showNotice: heldDraftID == nil,
                    undo: { _ = try? await core.setTaskDone(task.id, false) },
                    redo: { _ = try? await core.setTaskDone(task.id, true) })
    }

    func sendHeld(draftID: Int64, accountID: String, taskID: Int64? = nil,
                  alsoUndo: (@MainActor () async -> Void)? = nil) {
        guard let core else { return }
        undo.recordSend(accountID: accountID, holdFor: .seconds(Int(undoSendSeconds))) { [weak self] in
            guard let self else { return }
            if await core.cancelSend(draftID, in: accountID) {
                // Taken back: its task is not done after all, and its
                // conversation is back in the Inbox.
                if let taskID { _ = try? await core.setTaskDone(taskID, false) }
                await alsoUndo?()
                if accountID != self.openAccountID { await self.switchAccount(to: accountID) }
                // Sending it again still answers the task.
                self.compose(.draft(id: draftID, task: taskID))
            } else {
                self.undo.show("Already sent", accountID: accountID, offersUndo: false)
            }
        }
    }

    /// Undo the open account's last mail action (the notice's button, and
    /// ⌘Z when no text is being edited).
    func undoMailAction() {
        undo.undo(in: openAccountID)
    }

    func redoMailAction() {
        undo.redo(in: openAccountID)
    }

    /// Whether ⌘Z belongs to text being edited: a text view is first
    /// responder in the key window (a field, the composer), or the key
    /// window is not the mail window.
    static func textOwnsUndo() -> Bool {
        guard let window = NSApp.keyWindow else { return false }
        return window.firstResponder is NSText || window.firstResponder is NSTextView
    }

    /// Edit › Undo: text keeps its own undo while it is being edited.
    func undoCommand(mailWindowKey: Bool) {
        if Self.textOwnsUndo() || !mailWindowKey {
            NSApp.sendAction(Selector(("undo:")), to: nil, from: nil)
        } else {
            undoMailAction()
        }
    }

    func redoCommand(mailWindowKey: Bool) {
        if Self.textOwnsUndo() || !mailWindowKey {
            NSApp.sendAction(Selector(("redo:")), to: nil, from: nil)
        } else {
            redoMailAction()
        }
    }

    /// User labels by id, for the chips on thread rows.
    var chipLabels: [String: ThreadRowView.Chip] {
        var chips = model_chipLabels(mailboxes)
        let buckets = Self.routineBucketColors(routines.routines)
        for (id, chip) in chips {
            if let color = buckets[chip.path.lowercased()] {
                chips[id] = ThreadRowView.Chip(path: chip.path, color: color, routine: true)
            }
        }
        return chips
    }

    /// Each routine bucket's label path (lowercased) and its colour as hex.
    static func routineBucketColors(_ routines: [RoutineInfo]) -> [String: String] {
        var out: [String: String] = [:]
        for routine in routines where routine.enabled {
            guard let definition = try? RoutineDefinition.decode(routine.definitionJson) else { continue }
            let parent = definition.parentLabel.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
            for bucket in definition.buckets {
                let path = parent.isEmpty ? bucket.labelName : "\(parent)/\(bucket.labelName)"
                out[path.lowercased()] = RoutineEditorColors.hex(bucket.color)
            }
        }
        return out
    }

    /// Create a label (a `/` path creates missing parents) and apply it to
    /// the threads the next action targets. Returns an error message to
    /// show, or nil on success.
    func createLabel(path: String, applyToTargets: Bool = true) async -> String? {
        guard let core else { return "Kaluta is not ready." }
        let ids = actionTargets
        do {
            let label = try await core.createLabel(path)
            await mailboxes.reload()
            if applyToTargets, !ids.isEmpty {
                if let token = try await core.modifyLabels(ids, add: [label.id], remove: []) {
                    undo.record(token, UndoableAction(kind: .label(LabelTree.leafName(label.name)), count: ids.count))
                }
                await mailboxes.reload()
                await threads.refresh()
            }
            return nil
        } catch {
            return error.message
        }
    }

    /// Label threads dropped on a sidebar label (they need not be selected).
    func addLabel(_ labelID: String, toThreads ids: [String]) {
        guard let core, !ids.isEmpty else { return }
        let action = UndoableAction(kind: .label(labelName(labelID)), count: ids.count)
        Task { await perform(action) { try await core.modifyLabels(ids, add: [labelID], remove: []) } }
    }

    func dismissFailedChanges() {
        guard let core else { return }
        Task { try? await core.clearFailedChanges() }
    }

    /// Read the conversation's invitation, if it has one.
    func loadInvite(_ threadID: String) async {
        guard let core else { return }
        let invite = try? await core.calendarInvite(threadID: threadID)
        if invites[threadID] != invite { invites[threadID] = invite }
    }

    /// *Connect Calendar…* on an invitation: Google's consent in the
    /// browser, then the invitation is read again and can be answered.
    func connectCalendarForInvite(_ threadID: String) async {
        guard let accountID = openAccountID, inviteWorking == nil else { return }
        inviteWorking = threadID
        defer { inviteWorking = nil }
        if let problem = await connectCalendar() {
            undo.show(problem, accountID: accountID, offersUndo: false)
        }
        await loadInvite(threadID)
    }

    /// Accept, Maybe or Decline on the user's Google Calendar.
    func respondToInvite(_ threadID: String, _ response: InviteResponse) async {
        guard let core, let accountID = openAccountID, inviteWorking == nil else { return }
        inviteWorking = threadID
        defer { inviteWorking = nil }
        do {
            let invite = try await core.respondToInvite(threadID: threadID, response: response)
            invites[threadID] = invite
            undo.show(InviteBar.notice(invite), accountID: accountID, offersUndo: false)
        } catch {
            undo.show(error.message, accountID: accountID, offersUndo: false)
            await loadInvite(threadID)
        }
    }

    /// Read the queue of changes again.
    func refreshQueuedChanges() async {
        guard let core else { return }
        let changes = (try? await core.queuedChanges()) ?? []
        if changes != queuedChanges { queuedChanges = changes }
    }

    /// Try the failed change `id` again (all of them when nil); changes
    /// waiting on a retry go now.
    func retryQueuedChanges(_ id: Int64?) async {
        guard let core else { return }
        do {
            try await core.retryQueuedChanges(id: id)
        } catch {
            logger.error("retrying queued changes failed: \(error.message, privacy: .private)")
        }
        await refreshQueuedChanges()
    }

    /// Dismiss failed changes the user has seen (all when `id` is nil).
    func dismissQueuedChanges(_ id: Int64?) async {
        guard let core else { return }
        let ids = id.map { [$0] } ?? queuedChanges.filter { $0.state == .failed }.map(\.id)
        for id in ids { try? await core.dismissQueuedChange(id: id) }
        await refreshQueuedChanges()
    }

    private func removeFromList(
        _ kind: UndoableAction.Kind,
        action: @escaping @Sendable (CoreClient, [String]) async throws -> UndoToken?
    ) {
        let ids = actionTargets
        guard let core, !ids.isEmpty else { return }
        dropFromList(ids)
        Task { await perform(UndoableAction(kind: kind, count: ids.count)) { try await action(core, ids) } }
    }

    /// Remove rows and move the selection to the row after the last one
    /// removed, like Mail.
    private func dropFromList(_ ids: [String]) {
        let removed = Set(ids)
        // In the order shown: grouped, the next row is the next in its group.
        let rows = displayRows
        let lastIndex = rows.lastIndex { removed.contains($0.id) } ?? 0
        let next = rows[(lastIndex + 1)...].first { !removed.contains($0.id) }
            ?? rows[..<lastIndex].last { !removed.contains($0.id) }
        threads.optimisticallyRemove(removed)
        selectedThreadIDs = []
        selectedThreadID = next?.id
    }

    /// Run an action; if it changed anything, put it on the undo stack and
    /// acknowledge it.
    func perform(_ action: UndoableAction, _ body: () async throws -> UndoToken?) async {
        do {
            if let token = try await body() { undo.record(token, action) }
        } catch {
            logger.error("action failed: \(String(describing: error), privacy: .private)")
            // The store was not changed; bring the list back in line.
            await threads.refresh()
        }
    }

    /// Poll faster while active; sync at once on activation, wake from
    /// sleep, and when the network comes back (spec §7.4).
    private func observeLifecycle() {
        guard subscriptions.observers.isEmpty, let core else { return }
        let center = NotificationCenter.default
        let workspace = NSWorkspace.shared.notificationCenter
        // Weakly: the notification centres and the monitor outlive the
        // model, and must not keep its core (and stores) open after it.
        subscriptions.observers.append((center, center.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak core] _ in
            core?.setAppActive(true)
        }))
        subscriptions.observers.append((center, center.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak core] _ in
            core?.setAppActive(false)
        }))
        subscriptions.observers.append((workspace, workspace.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak core, weak self] _ in
            core?.syncNow()
            // A scheduled send's time may have passed while asleep.
            Task { @MainActor in
                await self?.sendDueScheduled()
                await self?.runCampaignQueue()
            }
        }))
        subscriptions.network.pathUpdateHandler = { [weak core] path in
            if path.status == .satisfied { core?.syncNow() }
        }
        subscriptions.network.start(queue: DispatchQueue(label: "org.kaluta.Kaluta.network"))
    }

    /// Set the mailbox without loading it (a switch loads the new account's).
    private func selectedMailboxIDSilently(_ id: String) {
        suppressMailboxChange = true
        selectedMailboxID = id
        suppressMailboxChange = false
    }

    @ObservationIgnored private var suppressMailboxChange = false
    /// The account open when a sign-in began, to return to on cancel.
    @ObservationIgnored private var accountBeforeSignIn: String?
    @ObservationIgnored private var accountsReload: Task<Void, Never>?

    private func scheduleAccountsReload() {
        guard accountsReload == nil else { return }
        accountsReload = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            await self?.reloadAccounts()
            self?.accountsReload = nil
        }
    }

    private func mailboxChanged() {
        if suppressMailboxChange { return }
        selectedThreadID = nil
        selectedThreadIDs = []
        searchText = ""

        if isTaskList { Task { await tasks.load() } }
        if isContacts { Task { await contacts.load() } }
        // By the place chosen, not by what the column shows: a search
        // being left is still set at this moment.
        campaigns.closePage()
        if let id = Self.campaignID(mailbox: selectedMailboxID) { Task { await campaigns.loadPage(id) } }
        if selectedMailboxID == "DRAFT" { Task { await loadKalutaWritten() } }
        if isGuide { Task { await guide.load(); await proposalsShown(.rules) } }
        if isFacts { Task { await proposalsShown(.facts) } }
        guard case .open = accountState, let id = listMailboxID else { return }
        Task { await threads.show(mailboxID: id) }
    }

    /// The loop holds the stream, not the core: holding the core kept every
    /// `CoreClient` (and its open stores) alive for good, since its stream
    /// ends only when the core goes away (oagc-4rrl). It ends with the model.
    private func listenForEvents(from core: CoreClient) {
        let events = core.events
        subscriptions.events = Task { [weak self] in
            for await tagged in events {
                guard let self else { return }
                await self.handle(tagged)
            }
        }
    }

    /// Events for the account on screen, or app-wide ones, update the
    /// window. Another account's events only announce new mail; its
    /// counts are read when the avatar menu opens (spec §7.7).
    func isForWindow(_ tagged: CoreClientEvent.Tagged) -> Bool {
        guard let account = tagged.accountID else { return true }
        return account == openAccountID
    }

    /// Agent sessions that report somewhere other than the agent panel (a
    /// composer's writing help), by session id.
    @ObservationIgnored var agentSinks: [String: @MainActor ([AgentEventInfo]) async -> Void] = [:]

    /// One core event (internal so tests can feed events).
    func handle(_ tagged: CoreClientEvent.Tagged) async {
        if case let .agent(sessionID, events) = tagged.event, let sink = agentSinks[sessionID] {
            await sink(events)
            return
        }
        // An agent outside the app asks here, wherever the user is (spec §10.1).
        if case let .agent(sessionID, events) = tagged.event, AgentStore.isOutside(sessionID) {
            await agent.applyOutside(events)
            return
        }
        // An agent session reports to its own account's panel, shown or not.
        if case let .agent(sessionID, events) = tagged.event, let account = tagged.accountID,
           let store = agentStores[account] {
            await store.apply(sessionID: sessionID, events: events)
            return
        }
        // Any agent mailbox's: its Settings row shows the status.
        if tagged.event == .rulesPublicationChanged {
            rulesRevision += 1
            return
        }
        guard isForWindow(tagged) else {
            switch tagged.event {
            case let .newMail(mail):
                notifier.announce(mail, account: notificationTag(for: tagged.accountID))
                await reloadAccounts()
            case let .importProgress(status):
                imports[tagged.accountID ?? ""] = status
                if status.done { await reloadAccounts() }
            case .threadsChanged:
                // Another account's counts moved: refresh the menu and Dock
                // at most every few seconds rather than on every batch.
                scheduleAccountsReload()
            case let .analysisProgress(progress):
                // Another account's review finished: its menu dot, and the
                // notification if the user wants one.
                if progress.run?.status == .done { await analysisReviewed(accountID: tagged.accountID) }
            case .analysisChanged:
                await refreshAnalysisDots()
            case let .error(error) where error.kind == .auth:
                // Another account's sign-in was refused: nothing on screen
                // says so, so its menu row is marked and the user is told.
                if let id = tagged.accountID, signInNeededAccounts.insert(id).inserted {
                    notifier.announceSignInNeeded(email: accounts.first { $0.id == id }?.email, accountID: id,
                                                  onScreen: false)
                }
            default:
                break
            }
            return
        }
        let event = tagged.event
        switch event {
        case let .threadsChanged(mailboxID, hint):
            if mailboxID == "INBOX" { inboxRevision &+= 1 }
            await mailboxes.reload()
            updateBadge()
            cleanUp.mailChanged()
            if mailboxID == "DRAFT" { await refreshFailedSends() }
            // A category tab may have gained its first thread or lost its
            // last: then the Inbox shows another narrowing.
            if selectedMailboxID == "INBOX", mailboxID == "INBOX" || mailboxID.hasPrefix("CATEGORY_"),
               await reloadInboxCategories(), threads.searchQuery == nil, let id = listMailboxID {
                await threads.show(mailboxID: id)
            } else if mailboxID == threads.mailboxID || threads.searchQuery != nil {
                await threads.apply(hint)
            } else if let shown = threads.mailboxID, shown.split(separator: "+").contains(Substring(mailboxID)) {
                // A narrowed view (INBOX+IMPORTANT): a change to either
                // label may move a thread in or out; re-query it.
                await threads.apply(ThreadChangeHint(invalidate: true))
            }
            // A thread shown with headers only gets its bodies: show them.
            if reader.isWaitingForBodies, let shown = reader.threadID,
               hint.invalidate || hint.updated.contains(shown) {
                await reader.reload()
            } else if let shown = reader.threadID,
                      hint.invalidate || hint.updated.contains(shown) || hint.inserted.contains(shown) {
                // A reply just sent, or one that arrived, joins the
                // conversation being read.
                await reader.refresh()
            }
        case let .error(error):
            logger.error("core error: \(error.message, privacy: .private)")
            if error.kind == .auth {
                // Told once, when it happens, unless the window's own
                // notice is in front of the user.
                if !needsReauthentication {
                    notifier.announceSignInNeeded(email: accountEmail, accountID: openAccountID,
                                                  onScreen: notifier.isAppActive())
                }
                needsReauthentication = true
                reauthenticationReason = .googleRejected
            }
        case let .syncStatus(state, pending, headers, message):
            refreshTransport()
            if state == .checking {
                // A download already showing stays; otherwise say so if the
                // round takes a while.
                if syncDisplay == .idle { showCheckingSoon() }
                break
            }
            cleanUp.syncChanged(pending: pending, headers: headers, accountID: tagged.accountID)
            cancelChecking()
            switch state {
            case .idle:
                syncDisplay = .idle
                await checkGuideInvite()
            case .bootstrapping, .syncing, .checking:
                syncDisplay = pending + headers > 0 || state == .bootstrapping
                    ? .syncing(pending: pending, headers: headers) : .idle
            case .offline: syncDisplay = .offline(message: message)
            case .error: syncDisplay = .error(message: message)
            }
        case let .syncPaused(until):
            syncPausedUntil = until
        case let .outboxStatus(pending, failed):
            failedChanges = failed
            if tagged.accountID == nil || tagged.accountID == openAccountID {
                if pending + failed > 0 || !queuedChanges.isEmpty { await refreshQueuedChanges() }
            }
            cleanUp.outboxChanged(pending: pending, accountID: tagged.accountID)
            await refreshFailedSends()
        case let .newMail(mail):
            notifier.announce(mail, account: notificationTag(for: tagged.accountID))
            await announceReplies(mail, accountID: tagged.accountID)
        case let .agent(sessionID, events):
            await agent.apply(sessionID: sessionID, events: events)
        case .routinesChanged:
            routinesRevision += 1
        case .guideChanged:
            guideRevision += 1
            await guide.load()
            // Learning decisions are counted with the proposed rules.
            await analysis.load()
        case let .guideProgress(progress):
            let finished = guideProgress?.run?.status == .running && progress.run?.status == .done
            guideProgress = progress
            if finished {
                await guide.load()
                let waiting = Int(progress.decisionsTotal) - Int(progress.decisionsDone)
                // A run Kaluta started itself says nothing: its decisions
                // wait in Teach Kaluta (spec §14.9, amended 2026-12-01).
                let asked = progress.run?.automatic != true
                if asked { notifier.announceGuide(decisions: waiting, accountID: tagged.accountID) }
                // Its decisions wait in the Writing Guide's Proposed section.
                analysisProgress = try? await core?.analysisProgress()
                await analysis.load()
                // Said, never asked: the decisions wait in Teach Kaluta and
                // the Writing Guide, and nothing opens over the user's work.
                if asked, waiting > 0, guideSheet == nil, !isGuide, let account = tagged.accountID ?? openAccountID {
                    undo.show(Self.guideReadyNotice(decisions: waiting), accountID: account, offersUndo: false)
                }
            }
        case let .analysisProgress(progress):
            let finished = analysisProgress?.run?.status == .running && progress.run?.status == .done
            analysisProgress = progress
            if finished {
                // Counted before anything is marked seen.
                await analysis.load()
                await analysisReviewed(accountID: tagged.accountID)
                await analysisChanged()
            }
        case .analysisChanged:
            await analysisChanged()
        case .contactsChanged:
            await contactsChanged()
        case .campaignsChanged:
            await campaignsChanged()
        case .factsChanged:
            factsRevision += 1
            await facts.load()
            // Undoing a fact decision puts its proposal back in Facts.
            await analysisChanged()
        case .rulesPublicationChanged:
            break // above, for every account
        case .workflowsChanged:
            workflowsRevision += 1
        case .forwardRulesChanged:
            forwardRulesRevision += 1
            await loadForwardRules()
        case .tasksChanged:
            tasksRevision += 1
            await tasks.load()
            // The first task made the label: the Inbox can now hide by it.
            let label = try? await core?.taskLabelID()
            if label != taskLabelID {
                taskLabelID = label
                if inboxHidesTasks { relist() }
            }
        case let .importProgress(status):
            imports[tagged.accountID ?? ""] = status
            if status.done {
                await mailboxes.reload()
                await threads.refresh()
                await reloadAccounts()
            }
        }
    }
}

@MainActor
private func model_chipLabels(_ mailboxes: MailboxStore) -> [String: ThreadRowView.Chip] {
    mailboxes.labels.reduce(into: [:]) { acc, m in
        guard let id = m.labelId else { return }
        acc[id] = ThreadRowView.Chip(path: m.name, color: mailboxes.labelColors[id])
    }
}

/// What a model subscribed to: its event loop, notification observers and
/// network monitor. A main-actor class's deinit cannot reach its own
/// state, so this holder's does the unsubscribing when the model goes away
/// (tests make hundreds of models; each kept its core's stores open before,
/// oagc-4rrl).
private final class Subscriptions {
    var events: Task<Void, Never>?
    var observers: [(NotificationCenter, NSObjectProtocol)] = []
    let network = NWPathMonitor()

    deinit {
        events?.cancel()
        for (center, token) in observers { center.removeObserver(token) }
        network.cancel()
    }
}
