import SwiftUI

/// A workflow over the whole window (spec §14.13): the header, progress,
/// one item at a time with its decision bar, and the end. Keys, buttons
/// and VoiceOver's actions all go through `WorkflowCommand`.
struct WorkflowHostView: View {
    @Environment(AppModel.self) private var model
    let session: WorkflowSession
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The item's scroll, for reading from the keyboard: ↑ ↓, Space and
    /// ⇧Space, Page Up and Down, Home and End.
    @State private var scroll = ScrollPosition()
    @State private var scrollGeometry: ScrollGeometry?

    var body: some View {
        let actions = model.workflowActions()
        VStack(spacing: 0) {
            // The campaigns' round goes back to where it was begun: Today, or a campaign's page.
            let back = model.home == .start ? WorkflowKind.triage.backTitle : session.kind.backTitle
            WorkflowHeader(kind: session.kind, progress: session.progress, backTitle: back,
                           pill: model.workflowPill(session),
                           keys: session.isFinished ? nil : { session.showsKeys = true }) {
                model.leaveWorkflow()
            }
            WorkflowProgress(kind: session.kind, decided: session.decided, total: session.total)
            // The sidebar's sync footer is out of sight here.
            if let since = model.staleMailSince, !session.isFinished {
                StaleMailNotice(checkedAt: since)
            }
            if let why = model.agentWaiting, !session.isFinished {
                AgentWaitingNotice(why: why)
            }
            HStack(spacing: 0) {
            // Tasks: today's set beside the task, done ones ticked.
            // Writing needs the room: the rail steps aside meanwhile.
            if [.tasks, .waiting, .reading, .teach, .followups].contains(session.kind), !session.isFinished, !session.showsReport,
               session.writer == nil {
                WorkflowRail(session: session)
            }
            Group {
                if session.isFinished {
                    WorkflowEndView(session: session)
                } else if session.kind == .reading, session.showsReport {
                    ReadingReportView(session: session)
                        .safeAreaInset(edge: .bottom, spacing: 0) { decisionBar(actions) }
                } else if let item = session.current {
                    ZStack {
                        ScrollViewReader { proxy in
                            ScrollView {
                                WorkflowItemView(session: session, item: item)
                                    .padding(.horizontal, Space.page)
                                    .padding(.vertical, Space.xxl)
                                    .frame(maxWidth: Self.readingWidth, alignment: .leading)
                                    .frame(maxWidth: .infinity)
                            }
                            .coordinateSpace(.named(ConversationLine.scrollSpace))
                            .scrollPosition($scroll)
                            .onScrollGeometryChange(for: ScrollGeometry.self, of: { $0 }) { _, g in scrollGeometry = g }
                            // Each writing step comes into view above the bar.
                            .onChange(of: [session.writer.map { "\($0.step)" }, session.taskForm.map { _ in "task" }]) { _, now in
                                guard now.contains(where: { $0 != nil }) else { return }
                                withAnimation(AppModel.itemMotion) {
                                    proxy.scrollTo(WorkflowWriteView.scrollID, anchor: .bottom)
                                }
                            }
                            // P and N: the message they open comes into view.
                            .onChange(of: session.answeringMessageID) { _, id in
                                guard let id, session.writer == nil else { return }
                                withAnimation(AppModel.itemMotion) {
                                    proxy.scrollTo(ConversationStack.rowID(id), anchor: Self.selectedAnchor)
                                }
                            }
                        }
                        .id(item.key)
                        .transition(itemTransition)
                    }
                    // The conversation's line, pinned once scrolled past, so its
                    // keys stay in view.
                    .overlay(alignment: .top) { pinnedConversationLine(item) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                    .safeAreaInset(edge: .bottom, spacing: 0) { decisionBar(actions) }
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .overlay(alignment: writing ? .top : .bottom) {
            // While writing, the notice keeps clear of the text: under the header.
            UndoNoticeView()
                .padding(writing ? .top : .bottom, writing ? Self.headerInset : session.isFinished ? Space.m : Self.noticeInset)
        }
        .background {
            // The start screen's card, grown into the window.
            ZStack {
                Color(nsColor: .windowBackgroundColor)
                Rectangle().fill(Tone.workflowGround(session.kind))
            }
            .workflowMorph(session.kind)
        }
        // Not while there is text to type: a focusable screen keeps SwiftUI
        // from handing the keyboard to the field inside it.
        .focusable(!session.isTyping)
        .focused($focused)
        .defaultFocus($focused, true)
        .focusEffectDisabled()
        // Taken a turn after appearing: focus set while a view appears
        // is lost to the one it replaces.
        .onAppear { Task { @MainActor in focused = true } }
        // Each item takes the keyboard back, whatever was clicked before,
        // and so does the item when its writing closes.
        // ⌫ reaches the screen as the Delete command, not as a key press:
        // Reject, Don't send.
        .onDeleteCommand {
            guard !Self.isEditingText, !session.isFinished else { return }
            Task { await model.performWorkflow(.reject) }
        }
        // Teach Kaluta's Edit… sheet closed: what it decided leaves the set.
        .onChange(of: model.guideSheet == nil) { _, closed in
            if closed, session.kind == .teach { Task { await model.teachEdited() } }
        }
        .onChange(of: session.current?.key) {
            focused = true
            scroll = ScrollPosition()
        }
        // Typing: the field takes the keys (the screen lets go); done, the
        // screen takes them back (Kaluta's answers' 1–3 and / are its).
        .onChange(of: session.isTyping) { _, typing in focused = !typing }
        .onKeyPress(phases: .down) { press in
            // Typing or dictating in a field: the keys are the text's, not
            // the workflow's (⌘Return still sends, from the field's own
            // shortcuts).
            if Self.isEditingText { return .ignored }
            // Reading the item from the keyboard, as in Mail.
            if !session.isFinished, !session.showsReport, let target = scrollTarget(press) {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) { scroll.scrollTo(y: target) }
                return .handled
            }
            guard let command = WorkflowCommand.command(key: press.key, characters: press.characters,
                                                        modifiers: press.modifiers) else { return .ignored }
            if session.isFinished {
                switch command {
                case .back: model.leaveWorkflow()
                case .primary: model.continueAfter(session)
                default: return .ignored
                }
                return .handled
            }
            Task { await model.performWorkflow(command) }
            return .handled
        }
        // ?: every key this screen answers.
        .sheet(isPresented: Binding(get: { session.showsKeys }, set: { session.showsKeys = $0 })) {
            WorkflowKeysView(groups: WorkflowKeys.groups(actions, writing: session.writer != nil,
                                                         loadImages: model.canLoadImagesOnScreen),
                             kind: session.kind) { session.showsKeys = false }
        }
        .accessibilityElement(children: .contain)
        .accessibilityActions {
            ForEach(actions) { action in
                Button(action.title) { Task { await model.performWorkflow(action.command) } } // no-help: VoiceOver action
            }
            Button(WorkflowCommand.whatsLeft.title(in: session.kind)) { // no-help: VoiceOver action
                Task { await model.performWorkflow(.whatsLeft) }
            }
            Button(WorkflowCommand.whereAmI.title(in: session.kind)) { // no-help: VoiceOver action
                Task { await model.performWorkflow(.whereAmI) }
            }
        }
    }

    /// Where P and N bring a message's header: a fifth of the way down.
    static let selectedAnchor = UnitPoint(x: 0.5, y: 0.2)

    @ViewBuilder
    private func pinnedConversationLine(_ item: WorkflowItem) -> some View {
        if session.showsConversation, session.conversationLinePassed, let id = model.threadID(of: item),
           let detail = session.threads[id] {
            let others = AppModel.otherMessages(detail, session.kind)
            let latest = AppModel.shownMessage(detail, session.kind)
            ConversationLine(session: session, messages: others,
                             earlierOnly: others.allSatisfy { $0.date <= latest?.date ?? .max })
                .padding(.horizontal, Space.xxxl)
                .padding(.vertical, Space.m)
                .background(Tone.workflowSurface)
                .overlay(alignment: .bottom) { InsetRule(inset: 0) }
                .padding(.horizontal, Space.page)
                .frame(maxWidth: Self.readingWidth)
                .frame(maxWidth: .infinity)
                .transition(.opacity)
        }
    }

    /// The decided item leaves by its verb's direction and the next rises
    /// (spec §14.13); Reduce Motion cross-fades.
    private var itemTransition: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(insertion: .offset(y: Self.rise).combined(with: .opacity),
                           removal: .offset(session.exit.offset).combined(with: .opacity))
    }

    private func decisionBar(_ actions: [WorkflowAction]) -> some View {
        let decisions = actions.filter { $0.shown && !$0.onEmail }
        let onEmail = actions.filter { $0.shown && $0.onEmail }
        // What acts on the email, apart and quieter, at the right: the
        // decisions never move, and line up with the card's left edge. The
        // pair may use the room right of the reading column for its names.
        // Short of room the bar gives up, in turn: that inset, the pair's
        // names (icons), the buttons' padding, and last its right end, which
        // scrolls. It never asks for a wider window: a bar that did grew the
        // window under the item being answered.
        let column = Self.readingWidth + Space.page * 2
        return ViewThatFits(in: .horizontal) {
            ColumnInset(column: Self.readingWidth) { bar(decisions, onEmail, icons: false, tight: false) }
            ColumnInset(column: Self.readingWidth) { bar(decisions, onEmail, icons: true, tight: false) }
            ColumnInset(column: Self.readingWidth) { bar(decisions, onEmail, icons: true, tight: true) }
            ScrollView(.horizontal) { bar(decisions, onEmail, icons: true, tight: true) }
                .scrollIndicators(.hidden)
        }
        .padding(.horizontal, Space.page)
        .padding(.vertical, Space.xl)
        .frame(maxWidth: column + Self.emailActionsRoom)
        .frame(maxWidth: .infinity)
    }

    /// Beyond the reading column, what the bar's email actions may take.
    static let emailActionsRoom: CGFloat = 360

    private func bar(_ decisions: [WorkflowAction], _ onEmail: [WorkflowAction], icons: Bool, tight: Bool) -> some View {
        HStack(spacing: tight ? Space.s : Space.m) {
            ForEach(decisions) { button($0, tight: tight) }
            Spacer(minLength: 0)
            if !onEmail.isEmpty {
                PaneDivider().frame(height: Space.xxl)
                ForEach(onEmail) { button($0, icon: icons ? Self.icon(for: $0.command) : nil, tight: tight) }
            }
        }
    }

    private func button(_ action: WorkflowAction, icon: String? = nil, tight: Bool = false) -> some View {
        WorkflowButton(title: action.title, key: action.command.keyLabel, style: action.style,
                       kind: session.kind, suggested: action.suggested, unavailable: action.unavailable,
                       compact: action.onEmail, tight: tight, icon: icon) {
            Task { await model.performWorkflow(action.command) }
        }
    }

    /// What acts on the email, as an icon when the bar is short of room.
    static func icon(for command: WorkflowCommand) -> String? {
        switch command {
        case .replyAll: "arrowshape.turn.up.left.2"
        case .forward: "arrowshape.turn.up.right"
        default: nil
        }
    }

    /// Where a reading key moves the item to (the top edge's offset), or
    /// nil for any other key: ↑ ↓ a line, Space and Page Down a page down,
    /// ⇧Space and Page Up a page up, Home and End the ends.
    private func scrollTarget(_ press: KeyPress) -> CGFloat? {
        guard let g = scrollGeometry else { return nil }
        let y = g.contentOffset.y
        let page = max(Self.line, g.visibleRect.height - Self.pageOverlap)
        let bottom = max(0, g.contentSize.height - g.containerSize.height + g.contentInsets.bottom)
        let plain = press.modifiers.isDisjoint(with: [.command, .control, .option])
        guard plain else { return nil }
        let target: CGFloat? = switch press.key {
        case .downArrow: y + Self.line
        case .upArrow: y - Self.line
        case .pageDown: y + page
        case .pageUp: y - page
        case .home: 0
        case .end: bottom
        case .space: press.modifiers.contains(.shift) ? y - page : y + page
        default: nil
        }
        return target.map { min(max(0, $0), bottom) }
    }

    /// One arrow press, and how much of a page stays in view on Space.
    static let line: CGFloat = 48
    static let pageOverlap: CGFloat = 64

    /// A text field or editor has the keyboard (its field editor is an
    /// editable text view first responder).
    static var isEditingText: Bool {
        // Text the user can only select (the email) does not count.
        (NSApp.keyWindow?.firstResponder as? NSTextView)?.isEditable == true
    }

    static let readingWidth: CGFloat = 900
    /// How far the next item rises from.
    static let rise: CGFloat = 36
    /// The undo notice clears the decision bar, or the header and progress.
    static let noticeInset: CGFloat = 84
    static let headerInset: CGFloat = 64

    private var writing: Bool { session.writer != nil || session.taskForm != nil }
}

/// Starts its content where a centred column of `column` points would
/// start, in whatever width it is given. The inset is never part of what
/// it needs: short of room it gives way to the content first.
struct ColumnInset: Layout {
    let column: CGFloat

    /// How far in the content starts: half the room beyond the column, but
    /// never so far that the content is left less than it needs.
    static func inset(width: CGFloat, column: CGFloat, needed: CGFloat) -> CGFloat {
        guard width.isFinite else { return 0 }
        return max(0, min((width - column) / 2, width - needed))
    }

    private func inset(_ width: CGFloat, _ subview: LayoutSubview, height: CGFloat?) -> CGFloat {
        let needed = subview.sizeThatFits(ProposedViewSize(width: 0, height: height)).width
        return Self.inset(width: width, column: column, needed: needed)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let subview = subviews.first else { return .zero }
        guard let width = proposal.width, width.isFinite else { return subview.sizeThatFits(proposal) }
        let inset = inset(width, subview, height: proposal.height)
        let size = subview.sizeThatFits(ProposedViewSize(width: width - inset, height: proposal.height))
        return CGSize(width: size.width + inset, height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let subview = subviews.first else { return }
        let inset = inset(bounds.width, subview, height: bounds.height)
        subview.place(at: CGPoint(x: bounds.minX + inset, y: bounds.minY), anchor: .topLeading,
                      proposal: ProposedViewSize(width: bounds.width - inset, height: bounds.height))
    }
}

/// The current item: a conversation (its sender, subject and latest
/// message at reading size) or a task above its email.
struct WorkflowItemView: View {
    @Environment(AppModel.self) private var model
    let session: WorkflowSession
    let item: WorkflowItem

    var body: some View {
        let threadID = model.threadID(of: item)
        let detail = threadID.flatMap { session.threads[$0] }
        VStack(alignment: .leading, spacing: Space.xxl) {
            if let task = model.task(of: item) {
                VStack(alignment: .leading, spacing: Space.s) {
                    HStack(spacing: Space.m) {
                        Text(task.category)
                            .font(TypeRole.workflowKey).fontWeight(.semibold)
                            .padding(.horizontal, Space.m).padding(.vertical, Space.hair)
                            .background(Tone.workflow(session.kind).opacity(0.14), in: Capsule())
                        Text(Self.due(task)).font(TypeRole.workflowContext).foregroundStyle(.secondary)
                    }
                    Text(task.title).font(TypeRole.workflowDisplay)
                    if !task.why.isEmpty {
                        Label(task.why, systemImage: "sparkle")
                            .font(TypeRole.workflowContext)
                            .foregroundStyle(.secondary)
                    }
                    TaskNoteView(session: session, item: item, task: task)
                    // Reminders and follow-ups added to it (spec §14.8).
                    if !task.linkedThreadIds.isEmpty {
                        let n = task.linkedThreadIds.count
                        Button("\(n) more email\(n == 1 ? "" : "s") on this task", systemImage: "envelope.badge") {
                            model.openThreads(task.linkedThreadIds)
                        }
                        .buttonStyle(.link)
                        .font(TypeRole.workflowContext)
                        .hoverHelp("Open the other emails added to this task")
                    }
                }
            }
            if session.kind == .agents {
                AgentItemView(session: session, item: item)
            }
            if session.kind == .teach {
                TeachItemView(session: session, item: item)
            }
            if session.kind == .followups {
                FollowUpItemView(session: session, item: item)
            }
            if session.kind == .reading, let bucket = session.bucket(of: item) {
                Text("\(bucket.title) · \(bucket.verb)")
                    .font(TypeRole.workflowKey).fontWeight(.semibold)
                    .padding(.horizontal, Space.m).padding(.vertical, Space.hair)
                    .background(Tone.workflow(session.kind).opacity(0.14), in: Capsule())
            }
            if session.kind == .waiting, let threadID, let wait = session.waits[threadID] {
                WaitingLine(wait: wait, kind: session.kind)
            }
            if session.kind == .campaign, let threadID, let reply = session.campaignReplies[threadID] {
                CampaignReplyLine(session: session, threadID: threadID, reply: reply)
            }
            if session.kind == .triage || session.kind == .replies, let threadID {
                if session.kind == .triage, let reminder = session.reminders[threadID],
                   let line = Self.reminderLine(reminder) {
                    Label(line, systemImage: "bell")
                        .font(TypeRole.workflowContext)
                        .foregroundStyle(.secondary)
                }
                TriageSuggestionLine(suggestion: session.suggestions[threadID],
                                     missing: TriageSuggestionLine.missing(
                                         looked: session.suggestionsLooked.contains(threadID),
                                         agentReady: model.agent.isProviderReady),
                                     task: session.kind == .triage ? model.openTask(onThread: threadID) : nil,
                                     kind: session.kind)
            }
            // The times Kaluta can offer, before the user replies (spec §14.9).
            if let threadID, let times = session.freeTimes[threadID], !times.slots.isEmpty {
                FreeTimesLine(slots: times.slots)
            }
            // A calendar invitation: answered on Google Calendar (spec §14.9).
            if let threadID, session.kind != .agents, session.kind != .teach {
                InviteBar(threadID: threadID)
                // A forwarding rule asks, or forwarded it (spec §14.15).
                ForwardRuleBar(threadID: threadID, inset: 0)
            }
            if session.kind == .triage || session.kind == .replies, let threadID,
               let written = session.writtenSince[threadID] {
                WrittenSinceLine(written: written,
                                 name: detail.flatMap { AppModel.shownMessage($0, session.kind)?.from }
                                     .map { $0.name?.isEmpty == false ? $0.name! : $0.email } ?? "them") {
                    model.openThreads([written.threadId])
                }
            }
            if let detail {
                VStack(alignment: .leading, spacing: Space.l) {
                    let latest = AppModel.shownMessage(detail, session.kind)
                    // The rest of the conversation, one line until opened (C).
                    let others = AppModel.otherMessages(detail, session.kind)
                    if [.triage, .replies, .tasks, .waiting, .campaign].contains(session.kind), !others.isEmpty {
                        ConversationStack(session: session, threadID: detail.thread.id, messages: others,
                                          earlierOnly: others.allSatisfy { $0.date <= latest?.date ?? .max })
                    }
                    // Stepping through earlier messages (P, N): the card's own email
                    // steps back until N returns to it.
                    VStack(alignment: .leading, spacing: Space.l) {
                        HStack(alignment: .firstTextBaseline, spacing: Space.l) {
                            Text(Self.contextLine(latest))
                                .foregroundStyle(.secondary)
                            // What kind of email it is (Triage): a newsletter, a receipt…
                            if let category = Self.categoryTitle(session.suggestions[detail.thread.id]) {
                                Text(category)
                                    .font(TypeRole.workflowKey).fontWeight(.semibold)
                                    .padding(.horizontal, Space.m).padding(.vertical, Space.hair)
                                    .background(Tone.workflow(session.kind).opacity(0.14), in: Capsule())
                                    .accessibilityLabel("Kind of email: \(category)")
                            }
                            Spacer(minLength: 0)
                            if session.rendered[detail.thread.id]?.hasRemoteImages == true,
                               !model.workflowImagesAllowed(detail.thread.id, session: session) {
                                Button { session.imagesLoaded.insert(detail.thread.id) } label: {
                                    HStack(spacing: Space.s) {
                                        Text("Load images")
                                        Keycap(key: "⇧⌘I")
                                    }
                                }
                                .buttonStyle(.link)
                                .hoverHelp("Show this email's pictures; loading them tells the sender it was opened (⇧⌘I)")
                            }
                            // Text no one was meant to see (spec §14.4): said, shown on request.
                            if let hidden = session.rendered[detail.thread.id]?.hidden {
                                let shown = session.hiddenTextShown.contains(detail.thread.id)
                                Button {
                                    withAnimation(AppModel.itemMotion) {
                                        if shown { session.hiddenTextShown.remove(detail.thread.id) }
                                        else { session.hiddenTextShown.insert(detail.thread.id) }
                                    }
                                } label: {
                                    Label(shown ? "Hide the hidden text" : "Hidden text", systemImage: "eye.slash")
                                }
                                .buttonStyle(.link)
                                .hoverHelp(HiddenTextNote.summary([hidden]))
                            }
                            // At the top, where a long email cannot push it out of view.
                            if [.triage, .replies, .tasks, .waiting, .campaign].contains(session.kind) {
                                Button { Task { await model.performWorkflow(.openInFull) } } label: {
                                    HStack(spacing: Space.s) {
                                        Text("Open the email")
                                        // Typing, the key types: the link alone.
                                        if !session.isTyping { Keycap(key: "O") }
                                    }
                                }
                                .buttonStyle(.link)
                                .hoverHelp(session.isTyping ? "Open the email in its own window, as it was sent"
                                           : "Open the email in its own window, as it was sent (O)")
                            }
                            // In every workflow with a conversation, for a Gmail account.
                            if model.gmailURL(threadID: detail.thread.id) != nil {
                                Button { Task { await model.performWorkflow(.openInGmail) } } label: {
                                    HStack(spacing: Space.s) {
                                        Text("Open in Gmail")
                                        if !session.isTyping { Keycap(key: "G") }
                                    }
                                }
                                .buttonStyle(.link)
                                .hoverHelp(session.isTyping ? "Open this conversation in Gmail in your browser"
                                           : "Open this conversation in Gmail in your browser (G)")
                            }
                        }
                        .font(TypeRole.workflowContext)
                        if let hidden = session.rendered[detail.thread.id]?.hidden,
                           session.hiddenTextShown.contains(detail.thread.id) {
                            HiddenTextNote(hidden: [hidden])
                        }
                        // Who else it went to: Reply all (A) reaches them too.
                        if let latest, let line = Self.recipientsLine(latest, own: model.ownAddresses) {
                            Text(line)
                                .font(TypeRole.workflowContext)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        if model.task(of: item) == nil {
                            Text(detail.thread.subject.isEmpty ? "(no subject)" : detail.thread.subject)
                                .font(TypeRole.workflowDisplay)
                        }
                        // Weekly reading: Kaluta's summary until it is opened in full.
                        // Triage: a long email's summary, the email itself under it.
                        let full = session.bodies[detail.thread.id] ?? latest?.snippet ?? ""
                        let summary = session.kind == .reading && !session.showsInFull
                            ? session.summaries[detail.thread.id]?.summary
                            : session.kind == .triage ? Self.triageSummary(session.suggestions[detail.thread.id], text: full)
                            : nil
                        if let summary {
                            Label("Kaluta's summary", systemImage: "sparkle")
                                .font(TypeRole.workflowContext).foregroundStyle(.secondary)
                            Text(summary)
                                .font(TypeRole.workflowContent)
                                .lineSpacing(Space.xs)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                        if summary == nil || session.kind == .triage {
                            if let html = session.rendered[detail.thread.id]?.html {
                                if summary != nil { InsetRule(inset: 0) }
                                // The email as it was sent: its own formatting, in
                                // the reader's locked-down web view.
                                WorkflowEmailBody(html: html,
                                                  allowRemote: model.workflowImagesAllowed(detail.thread.id, session: session),
                                                  inlineImages: session.inlineImages[detail.thread.id] ?? [:])
                            } else if summary == nil {
                                // What the email asks, marked where an answer is written.
                                Text(Self.asksAnswer(session.kind)
                                    ? WritingText.highlighted(full, questions: WritingText.questions(in: full),
                                                              tint: Tone.workflow(session.kind).opacity(0.16))
                                    : AttributedString(full))
                                    .font(TypeRole.workflowContent)
                                    .lineSpacing(Space.xs)
                                    .fixedSize(horizontal: false, vertical: true)
                                    // To copy from, for research or into the reply.
                                    .textSelection(.enabled)
                            }
                        }
                        // The email's own files: preview, open, drag or save.
                        if let files = latest?.attachments.filter({ !$0.isInline }), !files.isEmpty {
                            AttachmentStrip(attachments: files, inset: 0)
                        }
                    }
                    .opacity(model.answeringEarlier(session) == nil ? 1 : Self.dimmed)
                    .animation(AppModel.itemMotion, value: session.answeringMessageID)
                }
                .padding(Space.xxxl)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Tone.workflowSurface, in: RoundedRectangle(cornerRadius: Radius.panel))
                switch session.choosingTime {
                case .checkAgain:
                    TimeChoices(question: "Check again when?", choices: Self.checkAgainChoices())
                        .id(WorkflowWriteView.scrollID)
                case .checkAgainOn:
                    VStack(alignment: .leading, spacing: Space.l) {
                        Text("Check again on which day?")
                            .font(TypeRole.workflowHeading)
                        TypedTimeField(session: session, dayOnly: true)
                        DatePicker("Day to check again", selection: Binding(get: { session.remindDay },
                                                                           set: { session.remindDay = $0 }),
                                   in: AppModel.earliestReminderDay()..., displayedComponents: .date)
                            .datePickerStyle(.graphical)
                            .labelsHidden()
                            .hoverHelp("The day the conversation comes back to Waiting on others")
                    }
                    .id(WorkflowWriteView.scrollID)
                case .remind:
                    TimeChoices(question: "Remind you when?", choices: Self.remindChoices())
                        .id(WorkflowWriteView.scrollID)
                case .remindOn:
                    VStack(alignment: .leading, spacing: Space.l) {
                        Text("Remind you when?")
                            .font(TypeRole.workflowHeading)
                        TypedTimeField(session: session, dayOnly: false)
                        DatePicker("Day and time to be reminded", selection: Binding(get: { session.remindDay },
                                                                                     set: { session.remindDay = $0 }),
                                   in: Date.now..., displayedComponents: [.date, .hourAndMinute])
                            .datePickerStyle(.graphical)
                            .labelsHidden()
                            .hoverHelp("When the email comes back to Triage")
                    }
                    .id(WorkflowWriteView.scrollID)
                case .forwardMode, nil:
                    EmptyView()
                }
                if let writer = session.writer {
                    WorkflowWriteView(session: session, writer: writer)
                        .transition(.opacity)
                } else if let form = session.taskForm {
                    WorkflowTaskFormView(session: session, form: form)
                        .transition(.opacity)
                }
            } else if threadID != nil {
                ProgressView()
            }
        }
        // The invitation bar's (above), read while the item shows.
        .loadsInvite(session.kind == .agents || session.kind == .teach ? nil : threadID)
    }

    /// A long email's summary, from its triage suggestion; the text itself
    /// when it is short enough to read.
    /// *Check again*'s choices, one to a row: "1 Tomorrow", "2 In 3 days
    /// (Saturday 14 Nov)" … "5 Pick a date…".
    static func checkAgainChoices(now: Date = .now) -> [TimeChoice] {
        let days = AppModel.checkAgainTimes(now: now).enumerated().map {
            TimeChoice(key: "\($0.offset + 1)", title: $0.element.title,
                       detail: $0.element.phrase.lowercased() == $0.element.title.lowercased() ? "" : $0.element.phrase)
        }
        return days + [TimeChoice(key: "\(days.count + 1)", title: "Pick a date…", detail: "")]
    }

    /// *Remind me later*'s choices, one to a row: Gmail's Snooze choices,
    /// each with its time ("1 Later today, Sat 6:00 PM"), then "5 Pick
    /// date & time…" and "L No reminder", which leaves it in the Inbox.
    static func remindChoices(now: Date = .now) -> [TimeChoice] {
        let times = AppModel.reminderTimes(now: now).enumerated().map {
            TimeChoice(key: "\($0.offset + 1)", title: $0.element.title, detail: $0.element.detail)
        }
        return times + [TimeChoice(key: "\(times.count + 1)", title: "Pick date & time…", detail: ""),
                        TimeChoice(key: WorkflowCommand.later.keyLabel ?? "L", title: AppModel.noReminderTitle,
                                   detail: "stays in the Inbox")]
    }

    /// A reminder that brought the email back: "You asked to be reminded
    /// (Tuesday)". Nil while it is still to come.
    static func reminderLine(_ r: ReminderInfo, now: Date = .now) -> String? {
        let due = Date(timeIntervalSince1970: TimeInterval(r.remindAt) / 1000)
        guard due <= now else { return nil }
        let set = Date(timeIntervalSince1970: TimeInterval(r.setAt) / 1000)
        let when = Calendar.current.isDate(set, inSameDayAs: now) ? "earlier today"
            : set.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
        return "You asked to be reminded about this \(when)"
    }

    static func triageSummary(_ suggestion: TriageSuggestion?, text: String) -> String? {
        guard let summary = suggestion?.summary, !summary.isEmpty, text.count > longEmail else { return nil }
        return summary
    }

    /// The kind of email Kaluta found it to be, as the chip reads
    /// ("Newsletter"); nil for mail from a person.
    static func categoryTitle(_ suggestion: TriageSuggestion?) -> String? {
        guard let category = suggestion?.category, !category.isEmpty else { return nil }
        return category.prefix(1).uppercased() + category.dropFirst()
    }

    /// The card's email while an earlier message is the one answered.
    static let dimmed = 0.45

    /// Longer than this, an email with a summary shows the summary.
    static let longEmail = 800

    /// Workflows where the user answers the email: its questions are marked.
    static func asksAnswer(_ kind: WorkflowKind) -> Bool {
        kind == .replies || kind == .tasks || kind == .campaign
    }

    /// "To: Aniket Shah · Cc: Me"; nil when it went to the user alone.
    static func recipientsLine(_ m: MessageInfo, own: Set<String>) -> String? {
        func names(_ list: [AddressInfo]) -> String {
            list.map { own.contains($0.email.lowercased()) ? "Me" : ($0.name?.isEmpty == false ? $0.name! : $0.email) }
                .joined(separator: ", ")
        }
        let toOnlyMe = m.to.allSatisfy { own.contains($0.email.lowercased()) }
        guard !(toOnlyMe && m.cc.isEmpty) else { return nil }
        var parts = ["To: \(names(m.to))"]
        if !m.cc.isEmpty { parts.append("Cc: \(names(m.cc))") }
        return parts.joined(separator: " · ")
    }

    static func contextLine(_ m: MessageInfo?) -> String {
        guard let m else { return "" }
        // The user's own message (what they asked, in Waiting) is theirs.
        let who = m.isSentByMe ? "You wrote" : m.from.map { $0.name?.isEmpty == false ? $0.name! : $0.email } ?? ""
        let when = Date(timeIntervalSince1970: TimeInterval(m.date) / 1000)
        return "\(who) · \(when.formatted(date: .abbreviated, time: .shortened))"
    }

    /// "Due today", "Carried over from yesterday", "Carried over from
    /// Friday" (within the week), "Carried over from 3 Oct".
    static func due(_ task: TaskItem, now: Date = .now) -> String {
        guard let day = task.dueDay, let date = DueDay.date(day) else { return "No date" }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let days = calendar.dateComponents([.day], from: date, to: today).day ?? 0
        switch days {
        case ..<0: return "Due \(date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)))"
        case 0: return "Due today"
        case 1: return "Carried over from yesterday"
        case 2...6: return "Carried over from \(date.formatted(.dateTime.weekday(.wide)))"
        default: return "Carried over from \(date.formatted(.dateTime.day().month(.abbreviated)))"
        }
    }
}

/// Tasks' rail (spec §14.13): today's set, the task on screen marked,
/// finished ones ticked (those finished elsewhere too). What is left for
/// later in the week is the header's pill.
struct WorkflowRail: View {
    @Environment(AppModel.self) private var model
    let session: WorkflowSession

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xs) {
                ForEach(Array(sections.enumerated()), id: \.offset) { index, section in
                    Text(section.title).font(TypeRole.workflowKey).fontWeight(.semibold).foregroundStyle(.secondary)
                        .padding(.horizontal, Space.l)
                        .padding(.top, index == 0 ? 0 : Space.l)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(section.items, id: \.key) { item in
                        if clickable(item) {
                            Button { Task { await model.bringForward(item, session: session) } } label: {
                                row(item).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .hoverHelp("Work on this one now")
                        } else {
                            row(item)
                        }
                    }
                }
            }
            .padding(.vertical, Space.xl)
            .padding(.horizontal, Space.m)
        }
        .frame(width: Self.width)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(session.kind == .waiting ? "Waiting on others"
                            : session.kind == .teach ? "To decide" : "Today's tasks")
    }

    /// An undecided item other than the one on screen, while nothing is
    /// being written (a reply, a task, a note).
    private func clickable(_ item: WorkflowItem) -> Bool {
        item.decision == nil && item.key != session.current?.key && session.writer == nil && !session.isTyping
    }

    /// Tasks under their categories; one heading elsewhere.
    private var sections: [(title: String, items: [WorkflowItem])] {
        guard session.kind == .tasks else { return [(railTitle, railItems)] }
        return Self.sections(railItems, order: session.taskCategories) { item in
            item.taskId.flatMap { session.taskInfo[$0] }
        }
    }

    /// Tasks by category in the account's order (others after, by name;
    /// "Other" without a task), each by due day then as made. It holds
    /// still as the set is worked: a clicked or skipped task keeps its line.
    static func sections(_ items: [WorkflowItem], order: [String], task: (WorkflowItem) -> TaskItem?)
        -> [(title: String, items: [WorkflowItem])] {
        let known = Dictionary(order.enumerated().map { ($1.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
        let grouped = Dictionary(grouping: items) { task($0)?.category ?? "Other" }
        return grouped.keys
            .sorted { a, b in
                let (x, y) = (known[a.lowercased()] ?? .max, known[b.lowercased()] ?? .max)
                return x != y ? x < y : a.localizedStandardCompare(b) == .orderedAscending
            }
            .map { title in
                let lines = (grouped[title] ?? []).sorted { a, b in
                    let (x, y) = (task(a), task(b))
                    let (dx, dy) = (x?.dueDay ?? "", y?.dueDay ?? "")
                    return dx != dy ? dx < dy : (x?.id ?? 0) < (y?.id ?? 0)
                }
                return (title, lines)
            }
    }

    @ViewBuilder private func row(_ item: WorkflowItem) -> some View {
        if session.kind == .teach {
            let line = session.teachLines[item.key]
            WorkflowRailRow(title: line?.title ?? "Decided", detail: Self.teachDetail(line, item),
                            state: state(item), kind: session.kind)
        } else if session.kind == .reading, let id = item.threadId {
            WorkflowRailRow(title: session.summaries[id]?.line ?? session.threads[id]?.thread.subject
                                ?? session.readingSubject(id) ?? "…",
                            detail: Self.readingDetail(item), state: state(item), kind: session.kind)
        } else if session.kind == .followups {
            let meeting = item.meetingID.flatMap { session.meetings[$0] }
            WorkflowRailRow(title: meeting?.title ?? "…", detail: Self.followUpDetail(meeting, item),
                            state: state(item), kind: session.kind)
        } else if let id = item.taskId, let task = session.taskInfo[id] {
            WorkflowRailRow(title: task.title, detail: Self.detail(task, item), state: state(item),
                            kind: session.kind)
        } else if let id = item.threadId, let wait = session.waits[id] {
            WorkflowRailRow(title: wait.who.isEmpty ? "Someone" : wait.who, detail: Self.detail(wait, item),
                            state: state(item), kind: session.kind)
        }
    }

    /// Weekly reading lists the bucket on screen, one line each.
    private var railItems: [WorkflowItem] {
        guard session.kind == .reading, let current = session.current, let bucket = session.bucket(of: current) else {
            return session.items
        }
        return session.items.filter { session.bucket(of: $0)?.id == bucket.id }
    }

    private var railTitle: String {
        switch session.kind {
        case .waiting: "Waiting on"
        case .teach: "To decide"
        case .reading: session.current.flatMap(session.bucket(of:))?.title ?? "Reading"
        case .followups: "Meetings"
        default: "Today"
        }
    }

    /// Who it was with while it waits, then how it was decided.
    static func followUpDetail(_ meeting: MeetingFollowUp?, _ item: WorkflowItem) -> String {
        switch item.decision {
        case "sent": "Follow-up opened"
        case "none": "No follow-up"
        case "later": "Tomorrow"
        case .some: "Done"
        case nil: meeting.map { FollowUpItemView.with($0.people) } ?? ""
        }
    }

    /// Its kind while it waits, then how it was decided.
    static func teachDetail(_ line: TeachLine?, _ item: WorkflowItem) -> String {
        switch item.decision {
        case "accepted": "Accepted"
        case "rejected": "Rejected"
        // Edited and accepted here, or decided on its page.
        case "elsewhere": "Decided"
        case .some: "Done"
        case nil: line?.kind ?? ""
        }
    }

    static func readingDetail(_ item: WorkflowItem) -> String {
        switch item.decision {
        case "read": "Read"
        case "kept": "Kept for later"
        case "inbox": "Back in the Inbox"
        case "task": "Made a task"
        case .some: "Done"
        case nil: "Unread"
        }
    }

    private func state(_ item: WorkflowItem) -> WorkflowRailRow.State {
        if item.decision != nil { return .done }
        return item.key == session.current?.key ? .current : .waiting
    }

    static func detail(_ task: TaskItem, _ item: WorkflowItem) -> String {
        switch item.decision {
        case "elsewhere": "Done elsewhere"
        case "later": "Tomorrow"
        case .some: "Done"
        // The category is the heading above it.
        case nil: WorkflowItemView.due(task)
        }
    }

    /// A wait: how long, or how it ended ("Answered · off the list").
    static func detail(_ wait: WaitingInfo, _ item: WorkflowItem, now: Date = .now) -> String {
        switch item.decision {
        case "answered": "Answered · off the list"
        case "let_go": "Let go"
        case "later": "Check again later"
        case "nudged": "Nudged"
        case .some: "Done"
        case nil: wait.bounced ? "Bounced · \(WaitingLine.waited(wait, now: now))" : WaitingLine.waited(wait, now: now)
        }
    }

    static let width: CGFloat = 280
}

/// The task's note (spec §14.13): shown under its title, written in place
/// (M). Return keeps it, Esc leaves it as it was.
struct TaskNoteView: View {
    @Environment(AppModel.self) private var model
    let session: WorkflowSession
    let item: WorkflowItem
    let task: TaskItem
    @FocusState private var focused: Bool

    var body: some View {
        if let draft = session.noteDraft {
            TextField("A note for yourself", text: Binding(get: { draft }, set: { session.noteDraft = $0 }),
                      axis: .vertical)
                .lineLimit(1...8)
                .textFieldStyle(.plain)
                .font(TypeRole.workflowContext)
                .padding(Space.m)
                .background(Tone.workflowSurface, in: RoundedRectangle(cornerRadius: Radius.panel))
                .focused($focused)
                .onSubmit { Task { await model.saveNote(item, session: session) } }
                .onExitCommand { session.noteDraft = nil }
                .onAppear { Task { @MainActor in focused = true } }
                .accessibilityLabel("Note")
        } else {
            HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                if !task.notes.isEmpty {
                    Label(task.notes, systemImage: "note.text")
                        .font(TypeRole.workflowContext)
                        .textSelection(.enabled)
                        .accessibilityLabel("Note: \(task.notes)")
                }
                Button { Task { await model.performWorkflow(.note) } } label: {
                    HStack(spacing: Space.s) {
                        Text(task.notes.isEmpty ? "Add a note" : "Edit the note")
                        Keycap(key: "M")
                    }
                }
                .buttonStyle(.link)
                .hoverHelp(task.notes.isEmpty ? "Write a note on this task for yourself (M)" : "Change this task's note (M)")
            }
        }
    }
}

/// An Agents item (spec §14.13): a proposed send on its editable email
/// with the request that produced it, another proposed action, a code
/// from an agent mailbox shown large, or this morning's sorting run.
struct AgentItemView: View {
    @Environment(AppModel.self) private var model
    let session: WorkflowSession
    let item: WorkflowItem

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxl) {
            switch model.agentItem(item, in: session) {
            case let .action(_, tool, summary, draftID, request):
                if let request, !request.isEmpty {
                    Label("You asked: \(request)", systemImage: "text.bubble")
                        .font(TypeRole.workflowContext).foregroundStyle(.secondary).lineLimit(2)
                }
                Text(summary).font(TypeRole.workflowDisplay).fixedSize(horizontal: false, vertical: true)
                if AgentStore.isSend(tool), draftID != nil {
                    TextEditor(text: Binding(get: { session.agentDrafts[item.key] ?? "" },
                                             set: { session.agentDrafts[item.key] = $0 }))
                        .font(TypeRole.workflowContent)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: WorkflowWriteView.editorHeight)
                        .padding(Space.xl)
                        .background(Tone.workflowSurface, in: RoundedRectangle(cornerRadius: Radius.panel))
                        .accessibilityLabel("The email that will be sent")
                }
            case .elsewhere:
                Text("Waiting in another account's agent panel").font(TypeRole.workflowDisplay)
                Text("Open that account in Mail to decide it.").font(TypeRole.workflowContent).foregroundStyle(.secondary)
            case let .code(code):
                Text("\(code.from) · to \(code.mailbox)").font(TypeRole.workflowContext).foregroundStyle(.secondary)
                Text(code.subject).font(TypeRole.workflowContent)
                Text(Self.spaced(code.code))
                    .font(TypeRole.workflowCode)
                    .textSelection(.enabled)
                    .accessibilityLabel("Code \(code.code.map(String.init).joined(separator: " "))")
                if let expires = code.expiresAt {
                    let at = Date(timeIntervalSince1970: TimeInterval(expires) / 1000)
                    Text(at < .now ? "Expired" : "Expires at \(at.formatted(date: .omitted, time: .shortened))")
                        .font(TypeRole.workflowContext).foregroundStyle(.secondary)
                }
            case .run:
                Text("This morning's sorting run").font(TypeRole.workflowDisplay)
                if let run = session.agentRuns[item.key] {
                    let at = Date(timeIntervalSince1970: TimeInterval(run.startedAt) / 1000)
                    Text("At \(at.formatted(date: .omitted, time: .shortened)) it filed \(run.threadCount) conversation\(run.threadCount == 1 ? "" : "s").")
                        .font(TypeRole.workflowContent)
                    if let report = run.reportText?.split(separator: "\n").first {
                        Text(String(report)).font(TypeRole.workflowContext).foregroundStyle(.secondary)
                    }
                }
                Text("Keep what it filed, or undo the run to put it all back.")
                    .font(TypeRole.workflowContent).foregroundStyle(.secondary)
            case nil:
                Text("This is no longer waiting.").font(TypeRole.workflowContent).foregroundStyle(.secondary)
            }
        }
    }

    /// "482 913".
    static func spaced(_ code: String) -> String {
        guard code.count == 6 else { return code }
        return "\(code.prefix(3)) \(code.suffix(3))"
    }
}

/// Weekly reading's report (spec §14.13): what the routine sorted this
/// week, what is due today and how long it takes, a card per due bucket
/// with its verb, and the routine's settings and this morning's run.
struct ReadingReportView: View {
    @Environment(AppModel.self) private var model
    let session: WorkflowSession
    @State private var morningRun: RoutineRunInfo?

    var body: some View {
        let report = session.reading
        let due = report?.buckets.filter { $0.dueToday && !$0.threadIds.isEmpty } ?? []
        let count = due.reduce(0) { $0 + $1.threadIds.count }
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xxxl) {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text("\(report?.sortedThisWeek ?? 0) sorted this week").font(TypeRole.workflowHeadline)
                    Text(count == 0 ? "Nothing is due today."
                                    : "\(count) due today, about \(max(1, (count * 20 + 30) / 60)) min.")
                        .font(TypeRole.workflowContent).foregroundStyle(.secondary)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.cardWidth), spacing: Space.xl)], spacing: Space.xl) {
                    ForEach(due, id: \.id) { bucket in card(bucket) }
                }
                HStack(spacing: Space.l) {
                    Button("Routine settings…") { model.openRoutines?() }
                        .hoverHelp("Change the sorting routine: its buckets, their days and what it leaves alone")
                    if let run = morningRun {
                        Button("Undo this morning's run") { Task { await undoRun(run) } }
                            .hoverHelp("Put back what the routine sorted this morning")
                    }
                }
                .controlSize(.large)
            }
            .padding(Space.page)
            .frame(maxWidth: WorkflowHostView.readingWidth + Space.page * 2, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .task { morningRun = await model.morningRoutineRun() }
    }

    private func card(_ bucket: ReadingBucket) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(bucket.title).font(TypeRole.workflowHeading)
            Text("\(bucket.threadIds.count) · \(bucket.verb)").font(TypeRole.workflowContext).foregroundStyle(.secondary)
            ForEach(Array(bucket.threadIds.prefix(3).enumerated()), id: \.element) { i, id in
                // Kaluta's line once it is written, the subject until then.
                Text(session.summaries[id]?.line ?? (i < bucket.subjects.count ? bucket.subjects[i] : ""))
                    .font(TypeRole.workflowKey).lineLimit(1)
            }
        }
        .padding(Space.xxl)
        .frame(maxWidth: .infinity, minHeight: Self.cardHeight, alignment: .topLeading)
        .background(Tone.workflowSurface, in: RoundedRectangle(cornerRadius: Radius.panel))
        .accessibilityElement(children: .combine)
    }

    private func undoRun(_ run: RoutineRunInfo) async {
        guard let core = model.core, (try? await core.undoRoutineRun(run.runId)) != nil else { return }
        morningRun = nil
        await model.loadReading(session)
    }

    static let cardWidth: CGFloat = 260
    static let cardHeight: CGFloat = 130
}

/// Who a conversation waits on, for how long, and why Kaluta thinks an
/// answer is due (spec §14.13).
struct WaitingLine: View {
    let wait: WaitingInfo
    let kind: WorkflowKind

    var body: some View {
        HStack(spacing: Space.m) {
            Text("Waiting on \(wait.who.isEmpty ? "them" : wait.who) · \(Self.waited(wait))")
                .font(TypeRole.workflowKey).fontWeight(.semibold)
                .padding(.horizontal, Space.m).padding(.vertical, Space.hair)
                .background(Tone.workflow(kind).opacity(0.14), in: Capsule())
            if let standing = Self.standing(wait) {
                // What came back that is not an answer, and who has
                // answered when each person is waited on.
                Label(standing, systemImage: wait.bounced ? "exclamationmark.arrow.triangle.2.circlepath" : "checkmark")
                    .font(TypeRole.workflowContext)
                    .foregroundStyle(.secondary)
            } else if !wait.reason.isEmpty {
                Label(wait.reason, systemImage: "sparkle")
                    .font(TypeRole.workflowContext)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// What is known of the wait beyond its days: a delivery failure, and
    /// who has answered so far. Nil when there is neither.
    static func standing(_ wait: WaitingInfo) -> String? {
        var parts: [String] = []
        if wait.bounced { parts.append("A delivery failure came back") }
        if !wait.answeredBy.isEmpty {
            parts.append("\(wait.answeredBy.formatted(.list(type: .and))) answered")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// "9 days", "1 day", "today".
    static func waited(_ wait: WaitingInfo, now: Date = .now) -> String {
        let since = Date(timeIntervalSince1970: TimeInterval(wait.since) / 1000)
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: since),
                                                   to: Calendar.current.startOfDay(for: now)).day ?? 0
        return days <= 0 ? "today" : "\(days) day\(days == 1 ? "" : "s")"
    }
}

/// Kaluta's suggestion for a triage item (spec §14.13): what to do, the
/// time a quick reply takes, and why; and the conversation's task, if it
/// has one.
struct TriageSuggestionLine: View {
    let suggestion: TriageSuggestion?
    /// What to say when there is no suggestion; nil says nothing (it has
    /// not been looked up yet).
    var missing: String?
    let task: TaskItem?
    let kind: WorkflowKind

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            if let suggestion {
                HStack(spacing: Space.m) {
                    Text(Self.verb(suggestion, in: kind))
                        .font(TypeRole.workflowKey).fontWeight(.semibold)
                        .padding(.horizontal, Space.m).padding(.vertical, Space.hair)
                        .background(Tone.workflow(kind).opacity(0.14), in: Capsule())
                    if !suggestion.reason.isEmpty {
                        Label(suggestion.reason, systemImage: "sparkle")
                            .font(TypeRole.workflowContext)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Kaluta suggests: \(Self.verb(suggestion, in: kind)). \(suggestion.reason)")
            } else if let missing {
                // No suggestion is not the same as "nothing to do": say
                // which it is (UX review 2026-11, F8).
                Label(missing, systemImage: "sparkle")
                    .font(TypeRole.workflowContext)
                    .foregroundStyle(.secondary)
            }
            if let task {
                Label("Has a task: “\(task.title)”", systemImage: "checklist")
                    .font(TypeRole.workflowContext)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Why a conversation has no suggestion, once that is known: no agent
    /// is ready to make one, or Kaluta's background work has not reached
    /// it (it runs after sync, within a daily cap, spec §14.13).
    static func missing(looked: Bool, agentReady: Bool) -> String? {
        guard looked else { return nil }
        return agentReady ? "Kaluta has not looked at this one yet"
            : "No suggestion: no agent is ready (Settings › Agents)"
    }

    /// "3 answers ready" in Replies, where the decision is already made;
    /// else "Quick reply · about 20 seconds", "Make a task", "Archive", "Later".
    static func verb(_ s: TriageSuggestion, in kind: WorkflowKind) -> String {
        guard kind == .replies else { return verb(s) }
        let n = s.answers.count
        return n == 0 ? verb(s) : "\(n) answer\(n == 1 ? "" : "s") ready"
    }

    static func verb(_ s: TriageSuggestion) -> String {
        switch s.kind {
        case .quickReply:
            guard let seconds = s.seconds else { return "Quick reply" }
            return "Quick reply · about \(max(5, (Int(seconds) + 4) / 5 * 5)) seconds"
        case .task: return "Make a task"
        case .archive: return "Archive"
        case .leave: return "Later"
        }
    }
}

/// The end of a set: the ring, the score, the next workflow and back.
struct WorkflowEndView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let session: WorkflowSession

    var body: some View {
        let score = session.score
        let earned = (score?.decided ?? 0) > 0
        ScrollView {
            VStack(spacing: Space.xxxl) {
                CompletionRing(kind: session.kind, celebrating: earned, animated: earned)
                VStack(spacing: Space.s) {
                    Text(Self.headline(session, unchecked: unchecked)).font(TypeRole.workflowHeadline)
                    if let line = Self.subline(score) {
                        Text(line).font(TypeRole.workflowContent).foregroundStyle(.secondary)
                    }
                    // Where each campaign of the round stands now.
                    if session.kind == .campaign {
                        ForEach(model.campaignRoundLines(session), id: \.self) { line in
                            Text(line).font(TypeRole.workflowContent).foregroundStyle(.secondary)
                        }
                    }
                }
                .multilineTextAlignment(.center)
                if let score, !score.counts.isEmpty {
                    HStack(spacing: Space.l) {
                        ForEach(score.counts, id: \.decision) { c in
                            ScoreTile(figure: "\(c.count)", label: Self.words(c.decision, count: Int(c.count), kind: session.kind))
                        }
                    }
                }
                if let next = model.nextWorkflow(after: session.kind) {
                    WorkflowButton(title: model.nextTitle(next, after: session.kind), key: "Return", style: .primary,
                                   kind: next) {
                        model.continueAfter(session)
                    }
                }
                // The round goes back to where it was begun: a campaign's page, or Today.
                WorkflowButton(title: "Back to \(session.kind == .campaign && model.home != .start ? "the campaign" : "Today")", key: "Esc",
                               style: .quiet, kind: session.kind) {
                    model.leaveWorkflow()
                }
            }
            .padding(Space.page)
            .frame(maxWidth: Self.width)
            .frame(maxWidth: .infinity)
        }
        .accessibilityElement(children: .contain)
        .task {
            // The chord sounds as the ring closes and bursts.
            guard earned else { return }
            if !reduceMotion { try? await Task.sleep(for: .seconds(CompletionRing.closeSeconds)) }
            WorkflowSound.playChord(defaults: model.defaults)
        }
    }

    /// Waiting: the sent mail Kaluta has still to check.
    private var unchecked: Int {
        guard session.kind == .waiting else { return 0 }
        return Int(model.workflowOverview?.workflows.first { $0.kind == .waiting }?.later ?? 0)
    }

    static func headline(_ session: WorkflowSession, unchecked: Int = 0) -> String {
        // An empty set before Kaluta has looked says so.
        if session.total == 0, unchecked > 0 { return "Kaluta has not checked your sent mail yet." }
        guard session.total > 0 else { return "Nothing waiting here." }
        // Ended by skipping what was left: not everything is decided.
        if let left = leftForLater(session.score) { return left }
        switch session.kind {
        case .triage: return "Everything new is decided."
        case .tasks: return "Today's tasks are done."
        case .replies: return "Everyone has an answer."
        case .campaign: return "That's the round."
        case .waiting: return "Nobody is left hanging."
        case .reading: return "The reading is done."
        case .teach: return "Every proposal is decided."
        default: return "All done."
        }
    }

    /// The headline of a set ended with items skipped; nil when every item
    /// was decided.
    static func leftForLater(_ score: WorkflowScore?) -> String? {
        guard let score, score.items > score.decided else { return nil }
        let left = score.items - score.decided
        return "\(left) left for later."
    }

    static func subline(_ score: WorkflowScore?) -> String? {
        guard let score, score.decided > 0 else { return nil }
        let minutes = max(1, Int((score.millis + 30_000) / 60_000))
        return "\(score.decided) decided in about \(minutes) minute\(minutes == 1 ? "" : "s")."
    }

    static func words(_ decision: String, count: Int, kind: WorkflowKind = .tasks) -> String {
        switch decision {
        case "archive": "archived"
        case "reply": count == 1 ? "reply" : "replies"
        case "elsewhere": kind == .teach ? "edited or decided" : "done elsewhere"
        case "nudged": "nudged"
        case "let_go": "let go"
        case "answered": "answered meanwhile"
        case "read": "read"
        case "sent": "sent"
        case "declined": "not sent"
        case "drafted": "kept in Drafts"
        case "approved": "approved"
        case "copied": "codes copied"
        case "undone": "runs undone"
        case "kept": kind == .agents ? "runs kept" : "kept for later"
        case "inbox": "back to the Inbox"
        case "accepted": "accepted"
        case "rejected": "rejected"
        case "task": count == 1 ? "task made" : "tasks made"
        case "leave": "left in Inbox"
        case "remind": "to remind you about"
        case "done": "done"
        case "later": kind == .waiting ? "to check again" : "moved to tomorrow"
        default: decision
        }
    }

    static let width: CGFloat = 880
}

extension AppModel {
    /// This morning's sorting run, if one ran today and was not undone.
    func morningRoutineRun() async -> RoutineRunInfo? {
        guard let core, let routines = try? await core.routines() else { return nil }
        let start = Calendar.current.startOfDay(for: .now).timeIntervalSince1970 * 1000
        for r in routines {
            let runs = (try? await core.routineRuns(r.id, limit: 5)) ?? []
            if let run = runs.first(where: { Double($0.startedAt) >= start && $0.status == "succeeded" }) { return run }
        }
        return nil
    }

    /// The header's one pill: Tasks says what waits for later this week,
    /// Triage which group the conversation on screen is in.
    func workflowPill(_ session: WorkflowSession) -> String? {
        if session.kind == .triage { return session.groupLine }
        if session.kind == .agents {
            // What agent mailboxes sent on their own since the last look.
            let n = session.agentsWork?.sentOnTheirOwn.reduce(0) { $0 + Int($1.count) } ?? 0
            return n == 0 ? nil : "Agent mailboxes sent \(n) on their own"
        }
        guard session.kind == .tasks,
              let later = workflowOverview?.workflows.first(where: { $0.kind == .tasks })?.later, later > 0 else { return nil }
        return "\(later) more later this week"
    }

    /// The workflow after `kind` on the start screen that has anything in
    /// it; after Triage, the mail that arrived meanwhile comes first (spec
    /// §14.13, arrivals wait for the end).
    func nextWorkflow(after kind: WorkflowKind) -> WorkflowKind? {
        // The campaigns' round goes back to the campaign.
        guard let overview = workflowOverview, kind != .campaign else { return nil }
        if kind == .triage, arrivals(overview) > 0 { return .triage }
        let order = WorkflowKind.all
        let start = (order.firstIndex(of: kind) ?? 0) + 1
        return order[start...].first { k in overview.workflows.first { $0.kind == k }.map { $0.count > 0 } ?? false }
    }

    private func arrivals(_ overview: WorkflowOverview) -> Int {
        Int(overview.workflows.first { $0.kind == .triage }?.count ?? 0)
    }

    /// The end's Next button: "Next: Replies", or "Triage 3 that arrived".
    func nextTitle(_ next: WorkflowKind, after kind: WorkflowKind) -> String {
        guard next == kind, let overview = workflowOverview else { return "Next: \(next.title)" }
        return "Triage \(arrivals(overview)) that arrived"
    }

    /// Return at an end: the next workflow, else the start screen.
    func continueAfter(_ session: WorkflowSession) {
        // The round ends on the campaign's page, brought up to date.
        if session.kind == .campaign {
            leaveWorkflow()
            return
        }
        let next = nextWorkflow(after: session.kind)
        workflowSession = nil
        if let next { Task { await beginWorkflow(next) } } else { Task { await refreshWorkflowOverview() } }
    }
}

/// A workflow item's email with its own formatting: the reader's web view,
/// as tall as the email, so the workflow scrolls it with everything else.
struct WorkflowEmailBody: View {
    let html: String
    let allowRemote: Bool
    var inlineImages: [String: InlineImage] = [:]
    @Environment(\.colorScheme) private var colorScheme
    @State private var height: CGFloat = Self.startHeight
    /// Laid out once: until then the view keeps a small space and is
    /// unseen, so the card never shows a blank where the email will be.
    @State private var measured = false

    var body: some View {
        MessageWebView(html: EmailDocument.single(html, isDark: colorScheme == .dark), allowRemoteImages: allowRemote,
                       inlineImages: inlineImages,
                       onContentHeight: { size in
                           if measured {
                               if abs(size - height) > 1 { height = size }
                           } else {
                               withAnimation(AppModel.itemMotion) {
                                   height = size
                                   measured = true
                               }
                           }
                       })
            .frame(height: height)
            .opacity(measured ? 1 : 0)
            .accessibilityLabel("The email")
    }

    static let startHeight: CGFloat = 48
}

/// The user wrote to this sender since, in another conversation (spec
/// §14.13): "You wrote to Melissa Brown on Oct 5 · Re: ORCA Business …",
/// with that conversation a click away. They may have answered there.
/// "Kaluta can offer: Thu Oct 30, 2–2:30 pm · Fri Oct 31, 9–9:30 am":
/// free times from the calendar for an email that asks to meet.
struct FreeTimesLine: View {
    let slots: [CalendarSlot]

    var body: some View {
        Label(Self.words(slots), systemImage: "calendar")
            .lineLimit(1)
            .truncationMode(.tail)
            .font(TypeRole.workflowContext)
            .foregroundStyle(.secondary)
            .hoverHelp("Free times on your calendar; Reply offers them, and Hold these holds them")
    }

    /// The first three, as the reply would offer them.
    static func words(_ slots: [CalendarSlot]) -> String {
        "Kaluta can offer: " + slots.prefix(3).map(\.label).joined(separator: " · ")
    }
}

struct WrittenSinceLine: View {
    let written: WrittenSince
    let name: String
    let open: () -> Void

    var body: some View {
        HStack(spacing: Space.s) {
            Image(systemName: "arrowshape.turn.up.left")
            Text(Self.words(written, name: name))
                .lineLimit(1)
                .truncationMode(.tail)
            Button("Open it", action: open)
                .buttonStyle(.link)
                .hoverHelp("Open that conversation in its own window")
        }
        .font(TypeRole.workflowContext)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Open it", open)
    }

    /// "You wrote to Melissa Brown on Oct 5 · Actual AI - ORCA Business
    /// Passport …", "… and 2 more".
    static func words(_ w: WrittenSince, name: String, now: Date = .now) -> String {
        let at = Date(timeIntervalSince1970: TimeInterval(w.at) / 1000)
        let when = Calendar.current.isDate(at, inSameDayAs: now)
            ? "today at \(at.formatted(date: .omitted, time: .shortened))"
            : "on \(at.formatted(.dateTime.month(.abbreviated).day()))"
        let more = w.count > 1 ? " and \(w.count - 1) more" : ""
        let subject = w.subject.isEmpty ? "(no subject)" : w.subject
        return "You wrote to \(name) \(when) · \(subject)\(more)"
    }
}

/// One answer to "Remind you when?": its key, its name and its time.
struct TimeChoice: Equatable {
    let key: String
    let title: String
    let detail: String
}

/// A time question with its answers one to a row, each led by its key, so
/// they read as a list rather than a sentence. The keys answer; the rows
/// are not buttons (the decision bar's are).
struct TimeChoices: View {
    let question: String
    let choices: [TimeChoice]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text(question)
                .font(TypeRole.workflowHeading)
            ForEach(choices, id: \.key) { choice in
                HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                    Keycap(key: choice.key)
                    Text(choice.title)
                        .font(TypeRole.workflowContent)
                    if !choice.detail.isEmpty {
                        Text(choice.detail)
                            .font(TypeRole.workflowContent)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(choice.key): \(choice.title)" + (choice.detail.isEmpty ? "" : ", \(choice.detail)"))
            }
        }
    }
}

/// A time typed in words over a workflow's calendar ("friday 3pm", "in 3
/// days"): what it reads as shows on the calendar below, and Return takes
/// it. Esc goes back, as on the calendar.
struct TypedTimeField: View {
    @Environment(AppModel.self) private var model
    let session: WorkflowSession
    /// *Check again* takes a day; *Remind me* a day and a time.
    let dayOnly: Bool
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: Space.m) {
            TextField(dayOnly ? "Try: friday, in 3 days, Aug 7" : TimeInput.prompt, text: $text)
                .textFieldStyle(.roundedBorder)
                .font(TypeRole.workflowContext)
                .frame(maxWidth: 320)
                .focused($focused)
                .onChange(of: text) { _, typed in
                    guard let date = TimeInput.date(from: typed) else { return }
                    session.remindDay = dayOnly ? Calendar.current.startOfDay(for: date) : date
                }
                .onSubmit { Task { await model.performWorkflow(.primary) } }
                .onKeyPress(.escape) {
                    Task { await model.performWorkflow(.back) }
                    return .handled
                }
                .accessibilityLabel(dayOnly ? "The day, in words" : "The day and time, in words")
            if !text.trimmingCharacters(in: .whitespaces).isEmpty, TimeInput.date(from: text) == nil {
                Text("Not a time Kaluta can read")
                    .font(TypeRole.workflowKey)
                    .foregroundStyle(.secondary)
            }
        }
        .onAppear { focused = true }
    }
}
