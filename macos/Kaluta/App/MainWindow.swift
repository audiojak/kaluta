import SwiftUI

/// The three-column main window: mailboxes, threads, message (spec §14.3).
struct MainWindow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @State private var columnVisibility = NavigationSplitViewVisibility.all
    @FocusState private var searchFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var workflowSpace

    var body: some View {
        Group {
            switch model.accountState {
            case .noAccount, .signingIn:
                OnboardingView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            default:
                // Review mode (spec §14.10, §14.11) takes the whole window
                // until Done; the split view comes back as it was.
                if let mode = model.reviewMode {
                    ReviewModeView(mode: mode)
                } else if model.showsWorkflows {
                    // The start screen is home (spec §14.13); a workflow
                    // takes the whole window, as Review mode does.
                    Group {
                        if let session = model.workflowSession {
                            WorkflowHostView(session: session)
                                .transition(.opacity)
                        } else {
                            StartScreenView()
                                .transition(.opacity)
                        }
                    }
                    .environment(\.workflowMorph, workflowSpace)
                } else {
                    mailWindow
                        // Esc closes Kaluta's answer sheet when it is open,
                        // and nothing else (ADR 0028, step B3). Otherwise
                        // it goes to the start screen, as Esc there comes
                        // back here; not while typing (the search, Ask
                        // Claude), where Esc is the field's.
                        .onExitCommand {
                            if let key = NSApp.keyWindow, FocusCycle.popoverShown(over: key) { return }
                            switch Self.escape(sheetOpen: model.agent.isPresented, conversationOpen: model.showsConversation,
                                               workflows: model.workflowsEnabled && !model.oneWindow,
                                               typing: WorkflowHostView.isEditingText) {
                            case .closeSheet: model.agent.isPresented = false
                            case .closeConversation: model.closeConversation()
                            case .dashboard: model.showStart()
                            case .nothing: break
                            }
                        }
                }
            }
        }
        .focusedSceneValue(\.isMailWindow, true)
        // On every screen of this window (spec §17.1). The mail view's own
        // toolbar ends with it, so there it sits at the trailing end, by
        // the search; an item added here would land before the others.
        .toolbar {
            if !showsMailToolbar {
                ToolbarItem(placement: .primaryAction) { FeedbackToolbarMenu() }
            }
        }
        .sheet(item: Binding(get: { model.taskDraft }, set: { if $0 == nil { model.closeTaskDialog() } })) { draft in
            TaskDialog(draft: draft)
        }
        .sheet(item: Binding(get: { model.guideSheet }, set: { model.guideSheet = $0 })) { sheet in
            switch sheet {
            case .learn: LearnSheet()
            case let .edit(entry, category): GuideEntryEditor(entry: entry, category: category)
            case let .interview(only): InterviewSheet(only: only)
            case .change: ChangeGuideSheet()
            case .merge: MergeGuideSheet()
            case let .fact(f, category):
                FactEditor(fact: f, scope: f?.scope ?? .account, categories: model.facts.categories, category: category) {
                    model.guideSheet = nil
                }
            case .newFactCategory:
                NewFactCategorySheet(scope: .account) { model.guideSheet = nil }
            case .factCategories:
                FactCategoriesSheet(store: model.facts) { model.guideSheet = nil }
            case .analysisSettings:
                Dialog(title: "Learning Settings", width: Self.analysisSettingsWidth) {
                    // The grouped form insets itself: no padding of its own on top of the dialog's.
                    AnalysisSettingsView()
                        .frame(height: Self.analysisSettingsHeight)
                } buttons: {
                    Button("Done") { model.guideSheet = nil }
                        .keyboardShortcut(.defaultAction)
                        .hoverHelp("Close (Return)")
                }
            case let .proposal(p):
                GuideEntryEditor(proposal: p, check: p.entryId.flatMap { id in model.guide.entries.first { $0.id == id } }?.check)
            }
        }
        .sheet(item: Binding(get: { model.guidePrompt }, set: { model.guidePrompt = $0 })) { prompt in
            GuidePromptSheet(prompt: prompt)
        }
        .sheet(item: Binding(get: { model.bulkTasks }, set: { if $0 == nil { model.closeBulkTasks() } })) { draft in
            BulkTaskSheet(draft: draft)
        }
        .sheet(item: Binding(get: { model.importDraft }, set: { model.importDraft = $0 })) { draft in
            ImportMailboxSheet(draft: draft)
        }
        .sheet(item: Binding(get: { model.agentMailboxSheet }, set: { model.agentMailboxSheet = $0 })) { request in
            AgentMailboxSheet(request: request)
        }
        .sheet(item: Binding(get: { model.feedbackDraft }, set: { model.feedbackDraft = $0 })) { draft in
            FeedbackSheet(draft: draft)
        }
        .sheet(item: Binding(get: { model.runningImport.map(RunningImport.init) }, set: { if $0 == nil { model.runningImport = nil } })) { running in
            ImportProgressSheet(accountID: running.id)
                .interactiveDismissDisabled()
        }
        .task { if model.accountState == .starting { await model.start() } }
        .onAppear {
            model.focus.start(model: model)
            model.openComposer = { openWindow(id: "compose", value: $0) }
            model.openThreadWindow = { openWindow(id: "thread", value: $0) }
            model.openRoutines = { openWindow(id: "routines") }
            model.openSyncDebugger = { openWindow(id: "sync-debugger") }
            model.openCleanUp = { openWindow(id: "cleanup") }
            model.openAgentSettings = {
                model.settingsTab = .agents
                openSettings()
            }
            ToolbarToolTips.install(model: model)
        }
    }

    /// The three-column mail view, with its own toolbar, is on screen.
    private var showsMailToolbar: Bool {
        switch model.accountState {
        case .noAccount, .signingIn: false
        default: model.reviewMode == nil && !model.showsWorkflows
        }
    }

    /// The narrowest the reader gets. Nothing sits beside it any more
    /// (Kaluta's answers open over it), so the list and the sidebar give
    /// way first (design review 2026-12, step B3).
    static let readerMinWidth: CGFloat = 480

    /// What Esc does in the mail window.
    enum Escape: Equatable { case closeSheet, closeConversation, dashboard, nothing }

    /// Esc closes what was opened last: Kaluta's sheet, then a
    /// conversation open in place (one window); only then, and not from a
    /// field, does it go to the Dashboard.
    static func escape(sheetOpen: Bool, conversationOpen: Bool = false, workflows: Bool, typing: Bool) -> Escape {
        if sheetOpen { return .closeSheet }
        if typing { return .nothing }
        if conversationOpen { return .closeConversation }
        return workflows ? .dashboard : .nothing
    }

    /// One window (ADR 0028, behind Settings › General › Window): a
    /// sidebar and one column. The list stays where it is under an open
    /// conversation, so Esc finds its selection and scroll as they were.
    private var oneColumnWindow: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 180, ideal: 220)
        } detail: {
            VStack(spacing: 0) {
                page
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .bottom) {
                        if model.agent.isPresented {
                            AnswerSheet()
                                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                    .clipped()
                AgentPromptBar()
                    .frame(maxWidth: Measure.reading)
                    .padding(.horizontal, Space.xl)
                    .padding(.vertical, Space.l)
            }
            .frame(minWidth: Self.readerMinWidth)
            .themeGround(model.theme)
            .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: model.agent.isPresented)
            .toolbar {
                if model.showsToday {
                    ToolbarItem(placement: .primaryAction) { FeedbackToolbarMenu() }
                } else if model.showsConversation, model.pageOpensMail {
                    MessageToolbar()
                } else {
                    ListToolbar()
                }
            }
            // The page's header states the title and count.
            .toolbar(removing: .title)
        }
        // A conversation that left the list, or another place chosen:
        // nothing is open any more.
        .onChange(of: model.pageSelection) { _, selected in
            if selected == nil {
                model.conversationOpen = false
            } else if !model.isMailPage, Self.isClick(NSApp.currentEvent) {
                // A row chosen with the mouse opens, as in a mailbox;
                // the arrow keys only move, and Return opens.
                model.openConversation()
            }
        }
        // Narrow: the sidebar hides (⌃⌘S or the toolbar shows it).
        .background {
            GeometryReader { window in
                Color.clear.onChange(of: AppModel.hidesSidebar(width: window.size.width), initial: true) { _, hide in
                    columnVisibility = hide ? .detailOnly : .all
                }
            }
        }
        .onChange(of: model.selectedMailboxID) { model.conversationOpen = false }
        .onChange(of: model.threads.searchQuery) { model.conversationOpen = false }
        // Opened: the keyboard is the reader's, so arrows and Space scroll.
        .onChange(of: model.showsConversation) { _, open in
            guard model.pageOpensMail else { return }
            guard open else {
                // Tasks: the arrows are the list's again (a mailbox's own
                // table takes the keyboard itself).
                if !model.isMailPage { model.focus.leaveReader() }
                return
            }
            Task {
                try? await Task.sleep(for: .milliseconds(150))
                if model.showsConversation { model.focus.enterReader(model: model) }
            }
        }
    }

    /// The one column's page: a list with, over it, what was opened from
    /// it. A mailbox opens a conversation; tasks, the guide, facts and
    /// contacts open their own page the same way.
    @ViewBuilder private var page: some View {
        if model.showsToday {
            // Today, the first page in the sidebar (ADR 0028 line 5).
            StartScreenView()
                .environment(\.workflowMorph, workflowSpace)
        } else {
            listPage
        }
    }

    @ViewBuilder private var listPage: some View {
        let open = model.showsConversation
        ZStack {
            VStack(spacing: 0) {
                PageHeader(title: listTitle, count: Self.pageCount(subtitle: listSubtitle, total: pageTotal)) {
                    if model.groupingOffered { GroupingButton() }
                }
                content
            }
            // What triage already wrote for these rows, for grouping.
            .task(id: [model.threads.generation, model.threads.rows.count, model.workflowsRevision]) {
                await model.loadTriageSuggestions()
            }

            .opacity(open ? 0 : 1)
            .allowsHitTesting(!open)
            .accessibilityHidden(open)
            if open {
                VStack(spacing: 0) {
                    if let place = model.place(title: listTitle) { PlaceBar(place: place, reading: model.pageOpensMail) }
                    detail.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .background(Tone.ground(model.theme))
                .overlay(alignment: .bottom) { UndoNoticeView() }
            }
        }
    }

    /// A row was chosen with the mouse (not with the arrow keys).
    static func isClick(_ event: NSEvent?) -> Bool {
        event?.type == .leftMouseDown || event?.type == .leftMouseUp
    }

    /// How many conversations the mailbox holds, where it is known: not
    /// for a search or a filtered list, whose rows come a page at a time.
    private var pageTotal: Int? {
        guard model.isMailPage, model.threads.searchQuery == nil, model.listFilters.isEmpty else { return nil }
        if model.selectedMailboxID == "INBOX", let tab = model.activeInboxCategory,
           let counts = model.inboxCategoryTabs.first(where: { $0.id == tab }) {
            return Int(counts.totalCount)
        }
        if model.threads.hasMore { return selectedMailbox.map { Int($0.totalCount) } }
        return model.threads.rows.count
    }

    /// What a page's header says beside its title: the subtitle the
    /// window had ("Primary · 94 unread"), and for a list of mail that
    /// says nothing of its size, how many conversations it holds, so
    /// every list page states a count.
    static func pageCount(subtitle: String, total: Int?) -> String {
        guard let total, !subtitle.contains("unread") else { return subtitle }
        let size = total == 0 ? "No conversations" : total == 1 ? "1 conversation" : "\(total.formatted()) conversations"
        return subtitle.isEmpty ? size : "\(size) · \(subtitle)"
    }

    private var mailWindow: some View {
        Group {
            if model.oneWindow { oneColumnWindow } else { threeColumnWindow }
        }
        .navigationTitle(listTitle)
        .navigationSubtitle(listSubtitle)
        // macOS 26: no toolbar background or separator line; content runs
        // under the toolbar with the system's soft scroll-edge effect, so no
        // line stops short at the floating sidebar's edge.
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .searchable(text: Bindable(model).searchText, placement: .toolbar, prompt: "Search mail")
        // Typing `tag:` offers the account's contact tags (spec §8).
        .searchSuggestions {
            TagSuggestions(groups: TagCompletion.groups(for: model.searchText, tags: model.contacts.tags))
        }
        .searchFocused($searchFocused)
        .onChange(of: model.searchFocusRequests) { searchFocused = true }
    }

    private var threeColumnWindow: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 180, ideal: 220)
        } content: {
            content
                .navigationSplitViewColumnWidth(min: 300, ideal: 380, max: 560)
                .toolbar { ListToolbar() }
        } detail: {
            // No second content column (ADR 0028 line 7): Kaluta's answer
            // opens over the lower part of this one as a sheet, and the
            // reader is never narrowed. The prompt keeps its strip under
            // the reader, so a thread ends above it instead of scrolling
            // beneath it (the reader's web view does not take a safe-area
            // inset, so a floating capsule covered the messages), and a
            // follow-up is typed just under the answer.
            VStack(spacing: 0) {
                detail
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .bottom) {
                        if model.agent.isPresented {
                            AnswerSheet()
                                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                    .clipped()
                AgentPromptBar()
                    .frame(maxWidth: Measure.reading)
                    .padding(.horizontal, Space.xl)
                    .padding(.vertical, Space.l)
            }
            // The reader is where mail is read: it keeps a readable
            // width, so the list and the sidebar give way before it
            // (UX review 2026-11, F1).
            .frame(minWidth: Self.readerMinWidth)
            .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: model.agent.isPresented)
            .toolbar { MessageToolbar() }
        }
    }

    private var selectedMailbox: MailboxInfo? {
        model.mailboxes.mailboxes.first { $0.id == model.selectedMailboxID }
    }

    /// The list column's title, as Mail shows it: the mailbox's name.
    private var listTitle: String {
        if model.showsToday { return "Today" }
        if model.threads.searchQuery != nil { return "Search Results" }
        if model.isTaskList { return "Tasks" }
        if model.isGuide { return "Writing Guide" }
        if model.isFacts { return "Facts" }
        if model.isKnows { return "What Kaluta Knows" }
        if model.isContacts { return "Contacts" }
        return selectedMailbox.map { LabelTree.leafName($0.name) } ?? "Kaluta"
    }

    /// Under the title: "12 unread · Important only"; sync status is in
    /// the sidebar's footer.
    private var listSubtitle: String {
        var parts: [String] = []
        if model.isGuide {
            let accepted = model.guide.acceptedCount
            parts.append(accepted == 1 ? "1 entry" : "\(accepted.formatted()) entries")
            let waiting = model.analysis.rulesWaiting
            if waiting > 0 { parts.append("\(waiting.formatted()) waiting") }
            if let learned = model.guideLearnedLine { parts.append(learned) }
            return parts.joined(separator: " · ")
        }
        if model.isFacts {
            let count = model.facts.facts.filter { $0.status == .accepted }.count
            parts.append(count == 1 ? "1 fact" : "\(count.formatted()) facts")
            let waiting = model.analysis.factProposals.count
            if waiting > 0 { parts.append("\(waiting.formatted()) waiting") }
            if let reviewed = model.reviewedLine { parts.append(reviewed) }
            return parts.joined(separator: " · ")
        }
        if model.isContacts {
            let count = model.contacts.list.count
            parts.append(count == 1 ? "1 contact" : "\(count.formatted()) contacts")
            if model.contacts.held > 0 { parts.append("\(model.contacts.held.formatted()) to review") }
            return parts.joined(separator: " · ")
        }
        if model.isTaskList {
            if model.tasks.showsDone { return "Done" }
            if model.tasks.openCount > 0 { parts.append("\(model.tasks.openCount.formatted()) open") }
            if model.tasks.dueCount > 0 { parts.append("\(model.tasks.dueCount.formatted()) due") }
            return parts.joined(separator: " · ")
        }
        if model.threads.searchQuery == nil, model.selectedMailboxID == "INBOX", let tab = model.activeInboxCategory,
           let counts = model.inboxCategoryTabs.first(where: { $0.id == tab }) {
            // As Mail puts it: "Primary · 667 unread".
            parts.append(InboxCategories.title(tab))
            if counts.unreadCount > 0 { parts.append("\(counts.unreadCount.formatted()) unread") }
        } else if model.threads.searchQuery == nil, let mailbox = selectedMailbox, mailbox.unreadCount > 0 {
            parts.append("\(mailbox.unreadCount.formatted()) unread")
        }
        if model.selectedMailboxID == "INBOX", model.threads.searchQuery == nil, model.inboxImportantOnly {
            parts.append("Important only")
        }
        if model.selectedMailboxID == "INBOX", model.threads.searchQuery == nil, model.hiddenTaskLabel != nil {
            parts.append("Tasks hidden")
        }
        if !model.listFilters.isEmpty {
            parts.append("Filtered: " + ListFilter.ordered(model.listFilters).map(\.title).joined(separator: ", "))
        }
        if model.isArchive { parts.append("Imported mailbox · cannot send") }
        if model.isAgentMailbox { parts.append("Agent mailbox") }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private var content: some View {
        switch model.accountState {
        case .starting:
            ProgressView().controlSize(.small)
        case .noAccount, .signingIn:
            EmptyView()
        case let .failed(message):
            ContentUnavailableView("Something Went Wrong", systemImage: "exclamationmark.triangle", description: Text(message))
        case .open:
            // A GeometryReader takes whatever height it is given and asks
            // for next to none: the split view takes the column's ideal
            // size as the window's minimum, and a List's ideal height is
            // its whole content, which pushed the window past the bottom
            // of the screen on the Writing Guide and Facts pages (and held
            // the Inbox window at 1,200 points).
            GeometryReader { _ in
                openColumn
            }
        }
    }

    @ViewBuilder private var openColumn: some View {
            VStack(spacing: 0) {
                if model.needsReauthentication {
                    SignInNotice().padding(Space.l)
                }
                if let failed = model.failedSends.first {
                    FailedSendBanner(draft: failed, more: model.failedSends.count - 1)
                }
                if let limits = model.unverifiedAgentLimits, !model.isGuide, !model.isFacts {
                    AgentLimitsBanner(text: limits)
                }
                if !model.unknownSearchTags.isEmpty, model.threads.searchQuery != nil {
                    Label("No tag named \(model.unknownSearchTags.map { "“\($0)”" }.joined(separator: ", ")). Type tag: to see your tags.",
                          systemImage: "tag.slash")
                        .font(TypeRole.meta)
                        .foregroundStyle(.secondary)
                        .padding(Space.m)
                }
                if let error = model.threads.searchError {
                    Label(error, systemImage: "exclamationmark.magnifyingglass")
                        .font(TypeRole.meta)
                        .foregroundStyle(.secondary)
                        .padding(Space.m)
                }
                if model.threads.isSearchingServer {
                    HStack(spacing: Space.s) {
                        ProgressView().controlSize(.small)
                        Text("Also searching Gmail for older mail…")
                    }
                    .font(TypeRole.meta)
                    .foregroundStyle(.secondary)
                    .padding(Space.m)
                }
                if model.showsGuideBanner, model.isGuide || model.selectedMailboxID == "INBOX" {
                    GuideInviteBanner()
                }
                if model.isGuide {
                    GuideView()
                } else if model.isFacts {
                    FactsList(store: model.facts)
                } else if model.isKnows {
                    KnowledgeView()
                } else if model.isContacts {
                    ContactsList(store: model.contacts)
                } else if model.isTaskList {
                    TaskListView()
                } else {
                    ThreadListArea()
                }
            }
            // Fill the column, so the header stays at the top when the list
            // is empty (it floated to the middle with a short VStack).
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .overlay(alignment: .bottom) { UndoNoticeView() }
            .background { PaletteHost() }
            // No drawn rule under the header: the column runs beneath the
            // floating sidebar, and a full-width rule showed through its
            // glass (oagc-0cw). The bar sits in the column's safe area.
            .columnHeader { listHeader }
    }

    /// The row under the title: the Inbox's category tabs, as Mail shows
    /// them, and a tip when there is one; nothing elsewhere. Filter and
    /// View Options are in the title bar (`ListToolbar`).
    @ViewBuilder private var listHeader: some View {
        VStack(spacing: 0) {
            categoryTabs
            taskTabs
            ScheduledStrip()
            if model.isGuide { GuideActivityStrip() }
            if model.isGuide { ReviewBand(mode: .rules) }
            if model.isFacts { ReviewBand(mode: .facts, takesReturn: model.facts.selected == nil) }
            if let tip = model.currentTip {
                TipCard(systemImage: tip.systemImage, title: tip.title, text: tip.text, action: tip.action,
                        actionHelp: tip.actionHelp, dismiss: tip.dismiss,
                        onAction: { model.finishTip(tip, accept: true) },
                        onDismiss: { model.finishTip(tip, accept: false) })
                    .padding(.horizontal, Space.l)
                    .padding(.bottom, Space.m)
            }
        }
    }

    /// The task list's Open and Done, as the Inbox's category tabs.
    @ViewBuilder private var taskTabs: some View {
        if model.isTaskList {
            ListHeaderBar {
                CapsuleTabs(tabs: [
                    CapsuleTabs.Tab(id: "open", title: "Open", symbol: "circle", count: model.tasks.openCount),
                    CapsuleTabs.Tab(id: "done", title: "Done", symbol: "checkmark.circle"),
                ], selection: Binding(get: { model.tasks.showsDone ? "done" : "open" },
                                      set: { model.tasks.showsDone = $0 == "done" }), countNoun: "open")
                .accessibilityLabel("Show")
            }
        }
    }

    @ViewBuilder private var categoryTabs: some View {
        if !model.inboxCategoryTabs.isEmpty, model.selectedMailboxID == "INBOX", model.threads.searchQuery == nil {
            ListHeaderBar {
                CapsuleTabs(tabs: model.inboxCategoryTabs.map {
                    CapsuleTabs.Tab(id: $0.id, title: InboxCategories.title($0.id),
                                    symbol: InboxCategories.symbol($0.id), count: Int($0.unreadCount))
                }, selection: Binding(get: { model.activeInboxCategory },
                                      set: { if let id = $0 { model.inboxCategory = id } }))
                .accessibilityLabel("Categories")
            }
        }
    }

    @ViewBuilder private var detail: some View {
        if model.isGuide {
            GuideDetailView()
        } else if model.isFacts {
            FactsDetailView()
        } else if model.isKnows {
            ContentUnavailableView("Choose One to Open It", systemImage: "brain",
                                   description: Text("Facts open in Facts, writing guide entries in the Writing Guide."))
        } else if model.isContacts {
            ContactPageView()
        } else if model.selectedThreadID != nil {
            ThreadReaderView()
        } else {
            ContentUnavailableView("No Message Selected", systemImage: "envelope.open")
        }
    }

    private static let analysisSettingsWidth: CGFloat = 560
    private static let analysisSettingsHeight: CGFloat = 640
}

/// A message the provider would not send: why, and the draft to fix it.
struct FailedSendBanner: View {
    @Environment(AppModel.self) private var model
    let draft: DraftInfo
    let more: Int

    var body: some View {
        let subject = draft.subject.isEmpty ? "(no subject)" : draft.subject
        let others = more > 0 ? " (and \(more) more)" : ""
        Banner("“\(subject)” wasn't sent\(others): \(draft.error ?? "it was refused"). It is back in Drafts.",
               systemImage: "exclamationmark.triangle", intent: .attention) {
            Button("Open Draft") { model.compose(.draft(id: draft.id)) }
                .hoverHelp("Open the message to change it and send it again")
        }
    }
}

/// The message list. The table stays when the list is empty, under the
/// empty message: its single-key shortcuts (c for a new message) still work
/// in an empty mailbox, such as a new agent mailbox.
struct ThreadListArea: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ThreadListView()
            .overlay {
                if model.threads.rows.isEmpty {
                    Group {
                        if model.threads.searchQuery != nil {
                            ContentUnavailableView.search(text: model.searchText)
                        } else {
                            ContentUnavailableView("No Conversations", systemImage: "tray")
                        }
                    }
                    .allowsHitTesting(false)
                }
            }
    }
}

private struct RunningImport: Identifiable {
    let id: String
}
