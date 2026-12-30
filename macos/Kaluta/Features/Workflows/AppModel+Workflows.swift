import os
import SwiftUI

private let workflowLog = Logger(subsystem: "org.kaluta.Kaluta", category: "workflows")

/// Workflows (spec §14.13): the start screen as home, and a workflow over
/// the whole window. Until each workflow's own screens land (plan
/// `docs/plans/workflows.md`), an item shows its email or task and the
/// commands act with what the app already does: archive, reply, make a
/// task, finish a task.
extension AppModel {
    /// Workflows are a preview until Triage lands: on in the workflow
    /// demo, else by Settings › General.
    static let workflowsEnabledKey = "workflowsEnabled"
    /// Triage starts with what matters most (spec §14.13); off by default.
    static let triageByPriorityKey = "triageByPriority"

    /// Triage puts what matters most first unless the user turned it off
    /// (spec §14.13 amendment 2026-11-19: on by default).
    var triageByPriority: Bool { defaults.object(forKey: Self.triageByPriorityKey) as? Bool ?? true }
    /// Which of start screen and mail showed last, and on which day.
    static let workflowHomeKey = "workflowHome"

    var workflowsEnabled: Bool { CoreClient.demoWorkflows || workflowsPreference }

    /// A workflow has the window. The start screen does not take it
    /// (ADR 0028 line 5): it is Today, a page in the column.
    var showsWorkflows: Bool {
        guard let session = workflowSession else { return false }
        // The campaigns' round is started from a campaign's page, in Mail.
        return session.kind == .campaign || workflowsEnabled && home == .start
    }

    /// Today, the first page in the sidebar, is in the column.
    var showsToday: Bool { workflowsEnabled && home == .start && workflowSession == nil }

    /// At launch: the start screen, unless the user chose Mail earlier
    /// today (spec §14.13: remembered for the rest of the day).
    func restoreHome(now: Date = .now) {
        workflowsPreference = defaults.bool(forKey: Self.workflowsEnabledKey)
        // Kaluta's background jobs run only while workflows are on.
        core?.setWorkflowJobsOn(workflowsEnabled)
        core?.setTriageByPriority(triageByPriority)
        let saved = defaults.string(forKey: Self.workflowHomeKey)?.split(separator: "@").map(String.init) ?? []
        if saved.count == 2, saved[1] == DueDay.string(now), let home = WorkflowHome(rawValue: saved[0]) {
            self.home = home
        } else {
            home = .start
        }
    }

    private func rememberHome() {
        defaults.set("\(home.rawValue)@\(DueDay.string(.now))", forKey: Self.workflowHomeKey)
    }

    /// The workflows can be offered (spec §14.13): an agent is ready, they
    /// are off, and this is a mailbox of the user's own.
    var workflowsOfferable: Bool {
        !workflowsEnabled && agent.isProviderReady && !isArchive && !isAgentMailbox
    }

    /// The offer's Turn On: workflows on, and the start screen now.
    func turnOnWorkflows() {
        defaults.set(true, forKey: Self.workflowsEnabledKey)
        workflowsSettingChanged()
        showStart()
    }

    /// Settings › General › Workflows changed.
    func workflowsSettingChanged() {
        workflowsPreference = defaults.bool(forKey: Self.workflowsEnabledKey)
        core?.setWorkflowJobsOn(workflowsEnabled)
        core?.setTriageByPriority(triageByPriority)
        Task { await refreshWorkflowOverview() }
    }

    /// M, View › Mail: the mail view; any workflow stays where it was.
    func showMail() {
        home = .mail
        rememberHome()
    }

    /// View › Dashboard, and back from a workflow's end.
    func showStart() {
        home = .start
        rememberHome()
        Task { await refreshWorkflowOverview() }
    }

    func refreshWorkflowOverview() async {
        guard let core else { return }
        workflowOverview = try? await core.workflowOverview()
        // Also keeps the record: the day's first look opens its row.
        weekFigures = try? await core.weekFigures()
        catchUp = try? await core.catchUp()
        meetingBriefs = (try? await core.meetingBriefs()) ?? []
        for brief in meetingBriefs { notifier.scheduleBrief(brief, accountID: openAccountID) }
        await refreshInboxTidy()
    }

    /// The Dashboard's Inbox card, for the open account.
    func refreshInboxTidy() async {
        guard let core, let accountID = openAccountID else {
            inboxTidy = nil
            return
        }
        let tidy = try? await core.inboxTidy(accountID: accountID)
        if tidy != inboxTidy { inboxTidy = tidy }
    }

    /// Archive one of the card's suggestions: one undoable action, as in
    /// Clean Up.
    func archiveTidy(_ suggestion: TidySuggestion) async {
        guard let core, let accountID = openAccountID, tidyWorking == nil else { return }
        tidyWorking = suggestion.title
        defer { tidyWorking = nil }
        do {
            let result = try await core.cleanupApply(accountID: accountID, view: suggestion.view, scope: .inbox,
                                                     keys: suggestion.keys, action: .archive)
            if let token = result.undo {
                undo.record(accountID: accountID, actionName: result.actionName, noticeText: result.description,
                            undo: { [weak self] in await self?.replayTidy { try await core.undo(token) } },
                            redo: { [weak self] in await self?.replayTidy { try await core.redo(token) } })
            } else {
                undo.show(result.description, accountID: accountID, offersUndo: false)
            }
        } catch {
            let message = (error as? CoreClientError)?.message ?? error.localizedDescription
            workflowLog.error("tidying the Inbox failed: \(message, privacy: .private)")
            undo.show(message, accountID: accountID, offersUndo: false)
        }
        await refreshWorkflowOverview()
    }

    private func replayTidy(_ step: () async throws -> Void) async {
        do {
            try await step()
        } catch {
            workflowLog.error("undoing a tidy failed: \(error.localizedDescription, privacy: .private)")
        }
        await refreshWorkflowOverview()
    }

    /// Start (or resume) a workflow.
    func beginWorkflow(_ kind: WorkflowKind) async {
        guard let core else { return }
        // Teach Kaluta's proposals, before the set is matched to them.
        if kind == .teach { await loadTeach() }
        do {
            let set = try await core.startWorkflow(kind)
            let session = WorkflowSession(set: set)
            // Tasks shows them; Triage says which conversations have one.
            if kind == .tasks || kind == .triage { await tasks.load() }
            // The card grows into the window (spec §14.13); the first
            // item loads behind it.
            if kind == .tasks { await loadTaskInfo(session) }
            if kind == .waiting { await loadWaits(session) }
            if kind == .agents { await loadAgentsWork(session) }
            if kind == .teach { noteTeachLines(session) }
            if kind == .reading {
                await loadReading(session)
                // The report first, unless the set was already begun today.
                session.showsReport = session.decided == 0
            }
            withAnimation(Self.workflowMotion) { workflowSession = session }
            await prepareCurrentItem()
            if session.current == nil { await finishWorkflow() }
        } catch {
            workflowLog.error("workflow: \(error.message, privacy: .public)")
        }
    }

    /// Start → workflow and back (about 350 ms); Reduce Motion cross-fades.
    static var workflowMotion: Animation {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.35)
    }

    /// Item → item (about 200 ms).
    static let itemMotion = Animation.snappy(duration: 0.2)

    /// Back to the start screen; the set stays open to resume today.
    func leaveWorkflow() {
        if workflowSession?.kind == .agents { Task { try? await core?.markAgentsLooked() } }
        if workflowSession?.kind == .campaign { Task { await campaignsChanged() } }
        withAnimation(Self.workflowMotion) { workflowSession = nil }
        Task { await refreshWorkflowOverview() }
    }

    /// Load what the current item shows: its conversation and the text
    /// of the latest message from someone else.
    func prepareCurrentItem() async {
        guard let session = workflowSession, let item = session.current else { return }
        await prepare(item, in: session)
    }

    private func prepare(_ item: WorkflowItem, in session: WorkflowSession) async {
        if session.kind == .teach {
            await prepareTeach(item)
            return
        }
        if session.kind == .followups {
            await loadMeetings(session)
            return
        }
        guard let core, let threadID = threadID(of: item) else { return }
        // Kaluta's suggestion, with the answers it wrote ahead (Triage,
        // Replies, and a task's reply).
        if session.kind == .campaign {
            session.campaignReplies[threadID] = (try? await core.campaignReply(threadID)) ?? nil
        }
        if [.triage, .replies, .tasks, .campaign].contains(session.kind), session.suggestions[threadID] == nil {
            if let suggestion = try? await core.triageSuggestion(threadID) {
                session.suggestions[threadID] = suggestion
            }
            session.suggestionsLooked.insert(threadID)
        }
        // Answered elsewhere? Looked up each time the item comes up.
        if session.kind == .triage || session.kind == .replies {
            session.writtenSince[threadID] = await core.writtenSince(threadID)
        }
        // A forwarding rule that asks (spec §14.15): looked up each time.
        if session.kind == .triage {
            session.forwardSuggestions[threadID] = (try? await core.forwardSuggestion(threadID)) ?? nil
        }
        // Back from *Remind me later*?
        if session.kind == .triage {
            session.reminders[threadID] = try? await core.reminder(threadID)
        }
        if session.threads[threadID] == nil, let detail = try? await core.thread(threadID) {
            session.threads[threadID] = detail
            if let latest = Self.shownMessage(detail, session.kind), let body = try? await core.renderedBody(latest.id),
               let html = body.html {
                session.rendered[threadID] = body
                if let from = latest.from?.email {
                    session.knownSenders.formUnion(await core.knownSenders([from]))
                }
                // Pictures pasted into the email come with it (cid:). One not
                // fetched yet (just after launch, before mail can download)
                // is asked for again a few times while the item is up.
                if html.contains("kaluta-cid:") {
                    session.inlineImages[threadID] = await ReaderStore.inlineImages(of: latest, core: core)
                    let expected = ReaderStore.inlineImageCount(of: latest)
                    if (session.inlineImages[threadID]?.count ?? 0) < expected {
                        Task { [weak self] in
                            for delay in [2, 5, 15] {
                                try? await Task.sleep(for: .seconds(delay))
                                guard let core = self?.core, session.current.flatMap({ self?.threadID(of: $0) }) == threadID
                                else { return }
                                let loaded = await ReaderStore.inlineImages(of: latest, core: core)
                                if loaded.count > (session.inlineImages[threadID]?.count ?? 0) {
                                    session.inlineImages[threadID] = loaded
                                }
                                if loaded.count >= expected { return }
                            }
                        }
                    }
                }
                // Cleaned by an older sanitizer: fetched and cleaned again,
                // then shown as it was sent.
                Task { [weak self] in
                    guard let core = self?.core, await core.refreshStaleBodies(threadID) > 0,
                          let fresh = try? await core.renderedBody(latest.id) else { return }
                    session.rendered[threadID] = fresh
                }
                session.bodies[threadID] = Self.readingText(ComposerAssistant.plainText(fromHTML: html))
            }
        }
        // An email that asks to meet: the free times Kaluta can offer, once
        // (spec §14.9). Nothing when the calendar is not connected.
        if [.triage, .replies, .campaign].contains(session.kind), session.freeTimes[threadID] == nil,
           WritingText.asksToMeet(session.bodies[threadID] ?? session.threads[threadID]?.thread.snippet ?? "") {
            let connected = (try? await core.calendarStatus())?.connected == true
            let found = connected ? try? await core.calendarFreeSlots() : nil
            session.freeTimes[threadID] = found ?? CalendarSlots(timeZone: "", slots: [])
        }
    }

    /// A workflow's email shows its remote images: loaded here, or always
    /// for its sender (the reader's setting). Another message of the
    /// conversation goes by its own sender.
    func workflowImagesAllowed(_ threadID: String, session: WorkflowSession, message: MessageInfo? = nil) -> Bool {
        if session.imagesLoaded.contains(threadID) { return true }
        let latest = message ?? session.threads[threadID].flatMap { Self.shownMessage($0, session.kind) }
        guard let sender = latest?.from?.email.lowercased() else { return false }
        return ReaderStore.imagesAllowed(for: [sender], known: session.knownSenders, defaults: defaults)
    }

    /// Plain text for reading at content size: paragraphs apart, the
    /// quoted history left out (from Gmail's "On … wrote:", or Outlook's
    /// "From: / Sent: / To:" block, "-----Original Message-----" or rule
    /// of underscores).
    static func readingText(_ text: String) -> String {
        var lines: [String] = []
        let all = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        for (i, trimmed) in all.enumerated() {
            if trimmed.hasPrefix("On "), trimmed.hasSuffix("wrote:") { break }
            if isQuoteHeader(all, at: i) { break }
            if trimmed.hasPrefix(">") { continue }
            lines.append(trimmed)
        }
        // The ellipsis a mail app leaves where it folded the history.
        while let last = lines.last, last.isEmpty || ["...", "…", "•••"].contains(last) { lines.removeLast() }
        // A greeting line and a sign-off stay tight; paragraphs get air.
        let paragraphs = lines.split(separator: "", omittingEmptySubsequences: true).map { $0.joined(separator: "\n") }
        let joined = paragraphs.count > 1 ? paragraphs.joined(separator: "\n\n") : lines.filter { !$0.isEmpty }.joined(separator: "\n\n")
        return joined.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Where an Outlook-style quote starts: "-----Original Message-----", a
    /// rule of underscores, or a "From:" line with "Sent:" or "Date:" and
    /// "To:" or "Subject:" in the few lines after it.
    private static func isQuoteHeader(_ lines: [String], at i: Int) -> Bool {
        let line = lines[i]
        if line.range(of: "Original Message", options: .caseInsensitive) != nil, line.hasPrefix("-") { return true }
        if line.count >= 10, line.allSatisfy({ $0 == "_" }) { return true }
        guard line.hasPrefix("From:") else { return false }
        let next = lines[(i + 1)..<min(i + 5, lines.count)]
        let has = { (field: String) in next.contains { $0.hasPrefix(field) } }
        return (has("Sent:") || has("Date:")) && (has("To:") || has("Subject:"))
    }

    /// The conversation an item is about.
    func threadID(of item: WorkflowItem) -> String? {
        if let id = item.threadId { return id }
        if let task = item.taskId { return tasks.tasks.first { $0.id == task }?.threadId }
        return nil
    }

    func task(of item: WorkflowItem) -> TaskItem? {
        item.taskId.flatMap { id in tasks.tasks.first { $0.id == id } ?? workflowSession?.taskInfo[id] }
    }

    /// The set's tasks, finished ones too, for the rail.
    func loadTaskInfo(_ session: WorkflowSession) async {
        guard let core, let all = try? await core.listTasks(includeDone: true) else { return }
        let ids = Set(session.items.compactMap(\.taskId))
        session.taskInfo = Dictionary(all.filter { ids.contains($0.id) }.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        if let order = try? await core.taskCategories() { session.taskCategories = order }
    }

    /// The message an item shows: in Waiting on others the user's own (what
    /// they asked), elsewhere the latest from someone else.
    static func shownMessage(_ detail: ThreadDetail, _ kind: WorkflowKind) -> MessageInfo? {
        kind == .waiting ? detail.messages.last { !$0.isDraft } : latestReceived(detail)
    }

    /// The conversation's messages besides the one the item shows, oldest
    /// first; drafts are left out.
    static func otherMessages(_ detail: ThreadDetail, _ kind: WorkflowKind) -> [MessageInfo] {
        let shown = shownMessage(detail, kind)?.id
        return detail.messages.filter { !$0.isDraft && $0.id != shown }
    }

    /// P and N: one message earlier or later in the conversation, opened
    /// alone and answered by Reply; past the last, the card's email again.
    func stepConversation(by delta: Int, item: WorkflowItem, session: WorkflowSession) async {
        guard let id = threadID(of: item), let detail = session.threads[id] else { return }
        let others = Self.otherMessages(detail, session.kind)
        guard !others.isEmpty else { return }
        let position = session.answeringMessageID.flatMap { a in others.firstIndex { $0.id == a } }
        guard let to = Self.steppedIndex(position, by: delta, count: others.count) else {
            withAnimation(Self.itemMotion) {
                session.openMessages = []
                session.showsConversation = false
            }
            return
        }
        withAnimation(Self.itemMotion) {
            session.showsConversation = true
            session.openMessages = []
        }
        await toggleConversationMessage(others[to], session: session)
    }

    /// Where P (-1) or N (+1) goes among `count` messages, the card's email
    /// after them (`nil`, also where it starts); never before the first.
    static func steppedIndex(_ position: Int?, by delta: Int, count: Int) -> Int? {
        let to = min(max((position ?? count) + delta, 0), count)
        return to == count ? nil : to
    }

    /// What a reply answers: the conversation's message opened on the card
    /// last, else the card's email.
    func answeringMessage(_ detail: ThreadDetail, session: WorkflowSession) -> MessageInfo? {
        if let id = session.answeringMessageID, let m = detail.messages.first(where: { $0.id == id && !$0.isDraft }) {
            return m
        }
        return Self.shownMessage(detail, session.kind)
    }

    /// The earlier message being answered, when it is not the card's email.
    func answeringEarlier(_ session: WorkflowSession) -> MessageInfo? {
        guard let id = session.current.flatMap(threadID(of:)), let detail = session.threads[id],
              let m = answeringMessage(detail, session: session),
              m.id != Self.shownMessage(detail, session.kind)?.id else { return nil }
        return m
    }

    /// Who a reply to `m` goes to, by first name: "Jordan" for Jordan
    /// Timmermann's email; for the user's own, the first it went to.
    static func firstName(_ m: MessageInfo, own: Set<String>) -> String {
        guard let to = replyRecipients(m, all: false, own: own).first else { return "them" }
        guard let name = to.name, !name.isEmpty else { return to.email }
        return String(name.split(separator: " ").first ?? Substring(name))
    }

    /// Open or close one of the conversation's messages on the card; its
    /// body and inline images load the first time. The one opened last is
    /// what Reply, Reply all and Forward answer.
    func toggleConversationMessage(_ message: MessageInfo, session: WorkflowSession) async {
        if session.openMessages.remove(message.id) != nil {
            if session.answeringMessageID == message.id { session.answeringMessageID = nil }
            return
        }
        session.openMessages.insert(message.id)
        session.answeringMessageID = message.id
        guard let core, session.messageBodies[message.id] == nil,
              let body = try? await core.renderedBody(message.id) else { return }
        session.messageBodies[message.id] = body
        if body.html?.contains("kaluta-cid:") == true {
            session.messageImages[message.id] = await ReaderStore.inlineImages(of: message, core: core)
        }
        if let from = message.from?.email {
            session.knownSenders.formUnion(await core.knownSenders([from]))
        }
    }

    /// The Agents set's codes, and the text of each proposed send.
    func loadAgentsWork(_ session: WorkflowSession) async {
        guard let core else { return }
        session.agentsWork = try? await core.agentsWork()
        for item in session.items where item.key.hasPrefix("action:") && session.agentDrafts[item.key] == nil {
            guard let id = Int64(item.key.dropFirst("action:".count)),
                  let info = agent.proposalInfo(id), let draftID = info.draftID,
                  let draft = try? await core.draft(draftID) else { continue }
            let (reply, quote) = Self.splitQuote(ComposerAssistant.plainText(fromHTML: draft.bodyHtml))
            session.agentDrafts[item.key] = reply
            session.agentDraftReplies[item.key] = reply
            session.agentDraftQuotes[item.key] = quote
        }
        for item in session.items where item.key.hasPrefix("run:") {
            let parts = item.key.dropFirst("run:".count).split(separator: "/")
            guard parts.count == 2, let run = Int64(parts[1]),
                  let runs = try? await core.routineRuns(String(parts[0]), limit: 5) else { continue }
            session.agentRuns[item.key] = runs.first { $0.runId == run }
        }
    }

    /// A draft's text split at the quoted original ("On … wrote:", or the
    /// first "> " line): the reply above to edit, the quote below to keep.
    static func splitQuote(_ text: String) -> (reply: String, quote: String) {
        let lines = text.components(separatedBy: .newlines)
        let at = lines.firstIndex { line in
            let t = line.trimmingCharacters(in: .whitespaces)
            return (t.hasPrefix("On ") && t.hasSuffix("wrote:")) || t.hasPrefix(">")
        }
        guard let at else { return (text.trimmingCharacters(in: .whitespacesAndNewlines), "") }
        return (lines[..<at].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines),
                lines[at...].joined(separator: "\n"))
    }

    /// What an Agents item is.
    enum AgentItem {
        case action(id: Int64, tool: String, summary: String, draftID: Int64?, request: String?)
        /// A proposal another account's panel holds.
        case elsewhere
        case code(AgentCode)
        case run(routine: String, run: Int64)
    }

    func agentItem(_ item: WorkflowItem, in session: WorkflowSession) -> AgentItem? {
        let key = item.key
        if key.hasPrefix("action:"), let id = Int64(key.dropFirst("action:".count)) {
            guard let info = agent.proposalInfo(id) else { return .elsewhere }
            return .action(id: id, tool: info.tool, summary: info.summary, draftID: info.draftID, request: info.request)
        }
        if key.hasPrefix("code:") {
            let rest = key.dropFirst("code:".count)
            return session.agentsWork?.codes.first { "\($0.accountId)/\($0.messageId)" == rest }.map { .code($0) }
        }
        if key.hasPrefix("run:") {
            let parts = key.dropFirst("run:".count).split(separator: "/")
            if parts.count == 2, let run = Int64(parts[1]) { return .run(routine: String(parts[0]), run: run) }
        }
        return nil
    }

    /// Weekly reading's report and Kaluta's summaries of the set.
    func loadReading(_ session: WorkflowSession) async {
        guard let core else { return }
        session.reading = try? await core.readingReport()
        let ids = session.items.compactMap(\.threadId)
        for s in (try? await core.readingSummaries(ids)) ?? [] { session.summaries[s.threadId] = s }
    }

    /// Every wait in a Waiting set, for the rail and the items.
    func loadWaits(_ session: WorkflowSession) async {
        guard let core else { return }
        for id in session.items.compactMap(\.threadId) {
            if let info = try? await core.waitingInfo(id) { session.waits[id] = info }
        }
    }

    /// The conversation's latest message from someone else.
    static func latestReceived(_ detail: ThreadDetail) -> MessageInfo? {
        detail.messages.last { !$0.isSentByMe && !$0.isDraft } ?? detail.messages.last { !$0.isDraft }
    }

    // MARK: Commands

    /// What the current item offers, in the decision bar's order.
    func workflowActions() -> [WorkflowAction] {
        guard let session = workflowSession, session.current != nil else { return [] }
        let kind = session.kind
        // Answering an earlier message of the conversation: Reply says whose.
        let answering = session.writer == nil ? answeringEarlier(session) : nil
        // Answers written ahead: Reply says how many are ready.
        let ready = answering == nil ? readyAnswers(session).count : 0
        func a(_ c: WorkflowCommand, _ style: WorkflowButton.Style = .plain, _ title: String? = nil) -> WorkflowAction {
            let named = c == .replyNow ? answering.map { "Reply to \(Self.firstName($0, own: ownAddresses))" }
                ?? (ready > 0 ? Self.readyTitle(ready) : nil) : nil
            return WorkflowAction(command: c, title: title ?? named ?? c.title(in: kind), style: style)
        }
        if let writer = session.writer { return writingActions(writer, a) }
        if session.kind == .reading, session.showsReport {
            return [a(.primary, .primary, "Start reading")]
        }
        switch session.choosingTime {
        case .checkAgain:
            return zip(Self.reminderPicks, Self.checkAgainTimes()).map { a($0, .plain, $1.title) }
                + [a(.pick5, .plain, "Pick a date…"), a(.back, .quiet, "Cancel")]
        case .checkAgainOn:
            return [a(.primary, .primary, "Check again \(Self.checkAgainTime(on: session.remindDay).title)"),
                    a(.back, .quiet, "Cancel")]
        case .remind:
            return zip(Self.reminderPicks, Self.reminderTimes()).map { a($0, .plain, $1.title) }
                + [a(.pick5, .plain, "Pick date & time…"), a(.later, .plain, Self.noReminderTitle),
                   a(.back, .quiet, "Cancel")]
        case .remindOn:
            return [a(.primary, .primary, "Remind me \(Self.reminderTime(at: session.remindDay).title)"),
                    a(.back, .quiet, "Cancel")]
        case .forwardMode:
            return [a(.pick1, .plain, ForwardMode.automatic.title), a(.pick2, .plain, ForwardMode.askEachTime.title),
                    a(.back, .quiet, "Cancel")]
        case nil:
            break
        }
        if session.confirmingStop != nil {
            return [a(.primary, .primary, "Mark asked to stop"), a(.back, .quiet, "Cancel")]
        }
        if let form = session.taskForm {
            return [a(.primary, .primary, form.isExisting ? "Save the task" : "Make the task"), a(.back, .quiet, "Cancel")]
        }
        if session.noteDraft != nil {
            return [a(.primary, .primary, "Save the note"), a(.back, .quiet, "Cancel")]
        }
        switch kind {
        case .triage:
            return triageActions(session, a)
        case .replies:
            return [a(.replyNow, .primary), a(.task), a(.done), a(.skip, .quiet)]
                + emailLinks(session, a, opens: true)
        case .campaign:
            // The person's state has its keys on the card, above the email.
            let marks = Self.campaignMarks.map { mark -> WorkflowAction in
                var action = a(mark.command, .plain, nil)
                action.shown = false
                return action
            }
            return [a(.replyNow, .primary), a(.done), a(.later), a(.skip, .quiet)] + marks
                + emailLinks(session, a, opens: true)
        case .tasks:
            let replies: Bool = {
                guard let item = session.current, let task = task(of: item) else { return false }
                return task.action != .noEmail
            }()
            // M answers its key; its link is beside the note.
            var note = a(.note)
            note.shown = false
            return (replies ? [a(.replyNow, .primary)] : [])
                + [a(.done, replies ? .plain : .primary), a(.later), a(.skip, .quiet), note]
                + emailLinks(session, a, opens: true)
        case .waiting:
            return [a(.replyNow, .primary), a(.done), a(.later, .plain, "Check again"), a(.skip, .quiet)]
                + emailLinks(session, a, opens: true)
        case .agents:
            switch session.current.flatMap({ agentItem($0, in: session) }) {
            case let .action(_, tool, _, draftID, _) where AgentStore.isSend(tool) && draftID != nil:
                return [a(.send, .primary, "Send"), a(.reject, .plain, "Don't send"), a(.later, .plain, "Save as a draft"),
                        a(.skip, .quiet)]
            case .action:
                // E, as Teach Kaluta's Accept: Return is only ever Reply.
                return [a(.done, .primary, "Approve"), a(.reject, .plain, "Don't"), a(.skip, .quiet)]
            case .code:
                return [a(.copyCode, .primary), a(.done, .plain, "Done"), a(.skip, .quiet)]
            case .run:
                return [a(.done, .primary, "Keep"), a(.reject, .plain, "Undo the run"), a(.skip, .quiet)]
            case .elsewhere, nil:
                return [a(.done, .primary, "Done"), a(.skip, .quiet)]
            }
        case .teach:
            return teachActions(session, a)
        case .followups:
            return followUpActions(session, a)
        case .reading:
            // T and S answer their keys without a button: the bar fits.
            var task = a(.task)
            task.shown = false
            var skip = a(.skip, .quiet)
            skip.shown = false
            // O is Open in full here; G still opens it in Gmail.
            return [a(.done, .primary), a(.openInFull, .plain, session.showsInFull ? "Show the summary" : nil),
                    a(.later), a(.backToInbox), a(.clearBucket, .quiet), task, skip] + emailLinks(session, a, opens: false)
        default:
            return [a(.done, .primary), a(.skip, .quiet)]
        }
    }

    /// Hold the times the reply offers (spec §14.9, ⇧⌘H), undoably: one
    /// undo releases them all.
    func holdTimes(_ writer: WorkflowWriter, session: WorkflowSession) async {
        let subject = session.threads[writer.threadID]?.thread.subject ?? ""
        let title = subject.replacingOccurrences(of: #"^((re|fwd?):\s*)+"#, with: "", options: [.regularExpression, .caseInsensitive])
        let made = await writer.holdOffered(title: title.isEmpty ? "Meeting" : title, model: self)
        guard !made.isEmpty, let accountID = openAccountID else { return }
        let count = made.count
        let notice = count == 1 ? "Held 1 time on your calendar" : "Held \(count) times on your calendar"
        undo.record(accountID: accountID, actionName: "Hold These Times", noticeText: notice,
                    undo: { [weak self] in
                        guard let self else { return }
                        await writer.releaseHeld(model: self)
                    },
                    redo: { [weak self] in
                        guard let self, let core = self.core else { return }
                        var again: [CalendarHoldInfo] = []
                        for h in made {
                            let minutes = UInt32(max(15, (h.endMs - h.startMs) / 60_000))
                            if let x = try? await core.calendarHold(startMs: h.startMs, minutes: minutes,
                                                                    title: title.isEmpty ? "Meeting" : title,
                                                                    threadID: writer.threadID) {
                                again.append(x)
                            }
                        }
                        writer.setHeld(again)
                    })
    }

    /// The current item's answers written ahead (spec §14.13): Triage,
    /// Replies and Tasks; Waiting has its nudges.
    func readyAnswers(_ session: WorkflowSession) -> [TriageAnswer] {
        guard [.triage, .replies, .tasks, .campaign].contains(session.kind),
              let id = session.current.flatMap(threadID(of:)) else { return [] }
        return session.suggestions[id]?.answers ?? []
    }

    /// Reply's title with answers ready: "Reply · 3 answers ready".
    static func readyTitle(_ count: Int) -> String {
        "Reply · \(count) \(count == 1 ? "answer" : "answers") ready"
    }

    /// Triage (spec §14.13): the same buttons in the same order for every
    /// conversation, Reply (Return) first; Kaluta's suggestion is marked on
    /// its own button, and taken with that button's key.
    private func triageActions(_ session: WorkflowSession,
                               _ a: (WorkflowCommand, WorkflowButton.Style, String?) -> WorkflowAction) -> [WorkflowAction] {
        let suggested = session.current.flatMap(threadID(of:)).flatMap { session.suggestions[$0] }
        // A forwarding rule the user accepted comes before Kaluta's guess:
        // its forward is the suggestion, on Forward (F).
        let forwarding = session.current.flatMap(threadID(of:)).flatMap { session.forwardSuggestions[$0] }
        let mark = forwarding != nil ? WorkflowCommand.forward : suggested.map(Self.triageCommand)
        // The three ways to answer lead the bar, in words: Reply, Reply all
        // (greyed out with no one else on the email) and Forward.
        let links = emailLinks(session, a, opens: true)
        let answers = links.filter(\.onEmail).map { link in
            var link = link
            link.onEmail = false
            link.style = .plain
            return link
        }
        let all = [a(.replyNow, .primary, nil)] + answers
            + [a(.task, .plain, nil), a(.done, .plain, nil), a(.later, .plain, nil), a(.skip, .quiet, nil)]
            + links.filter { !$0.onEmail }
        return all.map { action in
            var action = action
            if action.command == .forward, let forwarding {
                let onEmail = action.onEmail
                action = WorkflowAction(command: .forward, title: "Forward to \(forwarding.recipient)", style: action.style)
                action.onEmail = onEmail
            }
            action.suggested = action.command == mark
            return action
        }
    }

    /// The keys behind the email's links (spec §14.13): O opens it in its
    /// own window where O means nothing else, G in Gmail in a Gmail account.
    /// Links on the email, not buttons in the bar.
    private func emailLinks(_ session: WorkflowSession,
                            _ a: (WorkflowCommand, WorkflowButton.Style, String?) -> WorkflowAction,
                            opens: Bool) -> [WorkflowAction] {
        guard let id = session.current.flatMap(threadID(of:)) else { return [] }
        var out: [WorkflowAction] = []
        if opens {
            var open = a(.openInFull, .plain, "Open the email")
            open.shown = false
            out.append(open)
            // On the email, at the bar's right: Reply all (greyed out with
            // no one else on it) and Forward.
            out.append(replyAllAction(session, a))
            var forward = a(.forward, .quiet, nil)
            forward.onEmail = true
            out.append(forward)
            // The rest of the conversation, on the card (C), message by message (P, N).
            if let detail = session.threads[id], !Self.otherMessages(detail, session.kind).isEmpty {
                for command in [WorkflowCommand.conversation, .previousMessage, .nextMessage] {
                    var action = a(command, .plain, nil)
                    action.shown = false
                    out.append(action)
                }
            }
        }
        if gmailURL(threadID: id) != nil {
            var gmail = a(.openInGmail, .plain, nil)
            gmail.shown = false
            out.append(gmail)
        }
        return out
    }

    /// Reply all (A), on the email: greyed out unless it has anyone besides
    /// the user and its sender, so its place never moves.
    private func replyAllAction(_ session: WorkflowSession,
                                _ a: (WorkflowCommand, WorkflowButton.Style, String?) -> WorkflowAction) -> WorkflowAction {
        var action = a(.replyAll, .quiet, nil)
        action.onEmail = true
        let offered = session.current.flatMap(threadID(of:)).flatMap { session.threads[$0] }
            .flatMap { answeringMessage($0, session: session) }
            .map { ReaderStore.offersReplyAll($0, own: ownAddresses) } ?? false
        if !offered { action.unavailable = "No one else is on this email" }
        return action
    }

    /// Everyone on a message but its sender and the user (to and cc).
    static func others(on message: MessageInfo, own: Set<String>) -> [AddressInfo] {
        let sender = message.from?.email.lowercased()
        var seen = Set<String>()
        return (message.to + message.cc).filter { address in
            let email = address.email.lowercased()
            return email != sender && !own.contains(email) && seen.insert(email).inserted
        }
    }

    /// Who a reply goes to: the sender, and with Reply all everyone else on it.
    static func replyRecipients(_ message: MessageInfo, all: Bool, own: Set<String>) -> [AddressInfo] {
        let sender = message.isSentByMe ? message.to : (message.from.map { [$0] } ?? [])
        return sender + (all ? others(on: message, own: own) : [])
    }

    /// The command that takes a triage suggestion.
    static func triageCommand(_ suggestion: TriageSuggestion) -> WorkflowCommand {
        switch suggestion.kind {
        case .quickReply: .replyNow
        case .task: .task
        case .archive: .done
        case .leave: .later
        }
    }

    /// While Kaluta writes the item's answer: the step's own actions.
    private func writingActions(_ writer: WorkflowWriter,
                                _ a: (WorkflowCommand, WorkflowButton.Style, String?) -> WorkflowAction) -> [WorkflowAction] {
        switch writer.step {
        case .choose:
            let picks: [WorkflowCommand] = [.pick1, .pick2, .pick3]
            return picks.prefix(writer.answers.count).map { var x = a($0, .plain, nil); x.shown = false; return x }
                // The answers' own row says "None of these? Tell Kaluta…".
                + [{ var x = a(.tellKaluta, .plain, nil); x.shown = false; return x }(),
                   a(.ownWords, .plain, "Write it myself"), a(.back, .quiet, "Cancel")]
        case .say:
            // Kaluta drafts from what the user said; or their words go as
            // written. ⌘. discards here too, as Cancel does.
            var discard = a(.discard, .quiet, nil)
            discard.shown = false
            // From the answers, Esc goes back to them.
            let back = a(.back, .quiet, writer.answers.isEmpty ? "Cancel" : "Back to the answers")
            // ⌘Return sends, here as everywhere: the words typed go as
            // they are (spec §14.13, amended 2026-11-13). With nothing
            // typed there is nothing to send, and the button says so.
            let typed = !writer.field.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let generates = !writer.ownWordsOnly && agent.isProviderReady
            var send = a(.send, typed || !generates ? .primary : .plain,
                         writer.taskID == nil ? "Send" : "Send and finish the task")
            if !typed { send.unavailable = "Type or dictate your reply first" }
            var keep = a(.sendKeepTask, .plain, nil)
            keep.shown = false
            if !typed { keep.unavailable = send.unavailable }
            let sends = writer.taskID == nil ? [send] : [send, keep]
            // Attach is the paperclip in the field; its key still answers.
            var attach = a(.attach, .plain, nil)
            attach.shown = false
            // Add Cc is the link on the To line; its key still answers.
            var addCc = a(.addCc, .plain, nil)
            addCc.shown = false
            guard generates else { return sends + [attach, addCc, back, discard] }
            // 1–3 say an answer the email takes (hidden: the chips show them).
            let starters = zip([WorkflowCommand.pick1, .pick2, .pick3], writer.starters).map { command, starter in
                var x = a(command, .plain, "Say “\(starter)”"); x.shown = false; return x
            }
            // Return is a new line in the field; ⌘G generates: from what
            // was typed, or, with nothing typed, the likely reply.
            let write = a(.firstPass, typed ? .plain : .primary, typed ? "Generate the email from this" : "Generate a reply")
            return sends + [write, attach, addCc] + starters + [back, discard]
        case .asking:
            // Return answers (the last answer writes); ⇧Return skips; 1–3
            // pick an answer offered; Esc goes to the question before.
            var discard = a(.discard, .quiet, nil)
            discard.shown = false
            let picks: [WorkflowCommand] = [.pick1, .pick2, .pick3]
            let choices = picks.prefix(writer.question?.choices.count ?? 0).map { var x = a($0, .plain, nil); x.shown = false; return x }
            let last = writer.onLastQuestion
            return [a(.primary, .primary, last ? "Write it with Kaluta" : "Next")] + choices
                + [a(.skipQuestion, .plain, last ? "Skip and write" : "Skip"),
                   a(.back, .quiet, writer.questionIndex > 0 ? "Back" : "Back to my words"), discard]
        case .final:
            let send = writer.taskID == nil ? [a(.send, .primary, "Send")]
                : [a(.send, .primary, "Send and finish the task"), a(.sendKeepTask, .plain, nil)]
            // Esc goes back a step; Discard drops the email, back to the item.
            // Attach is the paperclip by the email; its key still answers.
            var attach = a(.attach, .plain, nil)
            attach.shown = false
            // The times offered are held from the line under the email.
            var hold = a(.holdTimes, .plain, nil)
            hold.shown = false
            let holds = writer.offeredSlots.isEmpty || !writer.held.isEmpty ? [] : [hold]
            // Add Cc is the link on the To line; its key still answers.
            var addCc = a(.addCc, .plain, nil)
            addCc.shown = false
            // Tell Kaluta what to change is the field under the email; its
            // key still answers, from inside the email too.
            var change = a(.tellChange, .plain, nil)
            change.shown = false
            let changes = agent.isProviderReady ? [change] : []
            return send + [a(.back, .quiet, "Change what I said"), attach, addCc] + changes + holds + [a(.discard, .quiet, nil)]
        case .forward:
            // Return in the note sends too; ⌘. drops it.
            var send = a(.primary, .primary, "Send")
            send.shown = false
            var discard = a(.discard, .quiet, nil)
            discard.shown = false
            return [a(.send, .primary, "Send"), send, a(.back, .quiet, "Cancel"), discard]
        case .writing, .sending:
            return []
        }
    }

    /// Leave the writing for the item. Words typed, or an email written,
    /// are not thrown away without a way back: a notice offers Undo, and
    /// ⌘Z puts the writing back as it was (design review 2026-12, J10-1:
    /// one Esc too many lost a half-written reply).
    private func dropWriting(_ writer: WorkflowWriter, session: WorkflowSession) {
        session.writer = nil
        guard writer.hasWords, let account = openAccountID else { return }
        let item = session.current?.key
        undo.record(accountID: account, actionName: "Discard Reply", noticeText: "Reply discarded",
                    undo: { [weak session] in
                        // Back on the same item only: elsewhere it would
                        // answer the wrong email.
                        guard let session, session.writer == nil, session.current?.key == item else { return }
                        session.writer = writer
                    },
                    redo: { [weak session] in
                        guard let session, session.writer === writer else { return }
                        session.writer = nil
                    })
    }

    /// A writing step's command.
    private func performWriting(_ command: WorkflowCommand, _ writer: WorkflowWriter, item: WorkflowItem,
                                session: WorkflowSession) async {
        switch (writer.step, command) {
        case (.choose, .pick1): writer.pick(0)
        case (.choose, .pick2): writer.pick(1)
        case (.choose, .pick3): writer.pick(2)
        case (.choose, .tellKaluta): writer.tellKaluta()
        case (.choose, .ownWords): writer.writeMyself()
        case (.say, .back):
            if !writer.backToAnswers() { dropWriting(writer, session: session) }
        case (.choose, .back), (.forward, .back), (_, .discard):
            dropWriting(writer, session: session)
        case (.forward, .send), (.forward, .primary):
            guard await writer.sendForward(model: self) else { return }
            let names = writer.recipients.map { $0.name?.isEmpty == false ? $0.name! : $0.email }.joined(separator: ", ")
            session.writer = nil
            // A held send shows Undo Send; otherwise say it went.
            if !writer.sentHeld, let account = openAccountID {
                undo.show("Forwarded to \(names)", accountID: account, offersUndo: false)
            }
        case (.say, .primary):
            await writer.write(model: self)
        case (.asking, .primary):
            if writer.answerQuestion() { await writer.writeWithAnswers(model: self) }
        case (.asking, .skipQuestion):
            if writer.skipQuestion() { await writer.writeWithAnswers(model: self) }
        case (.asking, .pick1), (.asking, .pick2), (.asking, .pick3):
            let index = [WorkflowCommand.pick1, .pick2, .pick3].firstIndex(of: command) ?? 0
            if writer.pickChoice(index) { await writer.writeWithAnswers(model: self) }
        case (.asking, .back):
            writer.backFromAsking()
        case (.say, .firstPass):
            await writer.firstPass(model: self)
        case (.say, .send), (.say, .sendKeepTask):
            // The words typed are the email, and it goes.
            await writer.write(model: self, asWritten: true)
            guard writer.step == .final else { return }
            await sendWritten(command, writer, item: item, session: session)
        case (.say, .pick1): await writer.pickStarter(0, model: self)
        case (.say, .pick2): await writer.pickStarter(1, model: self)
        case (.say, .pick3): await writer.pickStarter(2, model: self)
        case (.final, .back):
            writer.changeWhatISaid()
        case (.say, .attach), (.final, .attach):
            writer.choosingFiles = true
        case (.say, .addCc), (.final, .addCc):
            writer.askForCc()
        case (.final, .tellChange):
            writer.askForChange()
        case (.final, .holdTimes):
            await holdTimes(writer, session: session)
        case (.final, .send), (.final, .sendKeepTask):
            await sendWritten(command, writer, item: item, session: session)
        default:
            break
        }
    }

    /// Send the email on screen (⌘Return; ⌥⌘Return keeps its task open)
    /// and decide the item by it.
    private func sendWritten(_ command: WorkflowCommand, _ writer: WorkflowWriter, item: WorkflowItem,
                             session: WorkflowSession) async {
        let keep = command == .sendKeepTask
        guard await writer.send(model: self, keepTask: keep) else { return }
        if session.kind == .waiting {
            // The nudge went: the wait starts again.
            try? await core?.restartWaiting(writer.threadID)
            await decide(item, "nudged", session: session, notice: nil)
            return
        }
        let finished = writer.taskID != nil && !keep
        // An answered conversation has been read, whatever Gmail was told
        // when it arrived. Triage and Replies: send and archive. Tasks: a
        // finished task's email goes out of the Inbox with it (spec §14.13).
        let read = try? await core?.setRead([writer.threadID], true)
        let archives = [.triage, .replies, .campaign].contains(session.kind) || (session.kind == .tasks && finished)
        let token = archives ? try? await core?.archive([writer.threadID]) : nil
        // A held send shows Undo Send; one that went at once says so here,
        // as the mail window does, with the archive's Undo (J03-1).
        let receipt = writer.sentHeld || finished ? nil : (archives ? "Sent and archived" : "Sent")
        await decide(item, finished ? "done" : "reply", session: session, notice: receipt,
                     undoMail: { [core] in
                         if let token { _ = try? await core?.undo(token) }
                         if let read { _ = try? await core?.undo(read) }
                     },
                     redoMail: { [core] in
                         if let read { _ = try? await core?.redo(read) }
                         if let token { _ = try? await core?.redo(token) }
                     })
    }

    /// One implementation per command, whatever called it (spec §14.13).
    func performWorkflow(_ command: WorkflowCommand) async {
        guard let session = workflowSession else { return }
        switch command {
        case .showKeys:
            session.showsKeys.toggle()
            return
        case .back where session.showsKeys:
            session.showsKeys = false
            return
        case .back where session.confirmingStop != nil:
            session.confirmingStop = nil
            return
        case .back where session.showsConversation && session.writer == nil && session.taskForm == nil
            && session.choosingTime == nil:
            // Esc closes the conversation first; the next Esc leaves.
            withAnimation(Self.itemMotion) { session.showsConversation = false }
            return
        case .back where session.writer == nil && session.taskForm == nil && session.noteDraft == nil
            && session.choosingTime == nil:
            leaveWorkflow()
            return
        case .whatsLeft:
            announce(session.whatsLeft(secondsPerItem: secondsPerItem(session.kind)))
            return
        case .whereAmI:
            announce(whereAmI(session))
            return
        // The card's links stay while writing or making a task: they work
        // there too (the keys type meanwhile).
        case .openInGmail where session.writer != nil || session.taskForm != nil:
            if let item = session.current, let id = threadID(of: item) { openInGmail(threadID: id) }
            return
        case .openInFull where (session.writer != nil || session.taskForm != nil)
            && [.triage, .replies, .tasks, .waiting, .campaign].contains(session.kind):
            if let item = session.current, let id = threadID(of: item) { openThreads([id]) }
            return
        default:
            break
        }
        // A greyed-out action's key does nothing.
        let actions = workflowActions().filter { $0.unavailable == nil }.map(\.command)
        // Return in an item is Reply, and nothing where there is none. C
        // copies a code where there is one, and is the conversation elsewhere.
        let command = command == .primary && !actions.contains(.primary) ? WorkflowCommand.replyNow
            : command == .copyCode && !actions.contains(.copyCode) ? .conversation
            // B (Gmail's Snooze key) is Later (L) where Later asks when.
            : command == .remind && !actions.contains(.remind) && actions.contains(.later)
                && session.kind == .triage ? .later
            : command
        guard let item = session.current, actions.contains(command) else { return }
        if let writer = session.writer {
            await performWriting(command, writer, item: item, session: session)
            return
        }
        if session.kind == .reading, session.showsReport {
            withAnimation(Self.itemMotion) { session.showsReport = false }
            return
        }
        if session.choosingTime == .forwardMode {
            session.choosingTime = nil
            if command == .pick1 || command == .pick2 {
                await acceptForward(item, mode: command == .pick1 ? .automatic : .askEachTime, session: session)
            }
            return
        }
        if session.choosingTime == .remind {
            session.choosingTime = nil
            if command == .pick5 {
                // A day on a calendar and a time: tomorrow at 8 AM, to start from.
                session.remindDay = Self.firstReminderMoment()
                session.choosingTime = .remindOn
            } else if command == .later {
                // No reminder: it stays in the Inbox and Triage is done with it.
                await decide(item, "leave", session: session, notice: "Left in the Inbox")
            } else if let index = Self.reminderPicks.firstIndex(of: command) {
                await remindLater(item, at: Self.reminderTimes()[index], session: session)
            }
            return
        }
        if session.choosingTime == .remindOn {
            session.choosingTime = nil
            if command == .primary {
                await remindLater(item, at: Self.reminderTime(at: session.remindDay), session: session)
            }
            return
        }
        if session.choosingTime == .checkAgain {
            session.choosingTime = nil
            if command == .pick5 {
                session.remindDay = Self.earliestReminderDay()
                session.choosingTime = .checkAgainOn
            } else if let index = Self.reminderPicks.firstIndex(of: command) {
                await checkAgain(item, on: Self.checkAgainTimes()[index], session: session)
            }
            return
        }
        if session.choosingTime == .checkAgainOn {
            session.choosingTime = nil
            if command == .primary {
                await checkAgain(item, on: Self.checkAgainTime(on: session.remindDay), session: session)
            }
            return
        }
        if let form = session.taskForm {
            if command == .back {
                form.draft.matcher.stop()
                session.taskForm = nil
            } else {
                await makeTask(form, item: item, session: session)
            }
            return
        }
        if session.noteDraft != nil {
            if command == .back { session.noteDraft = nil } else { await saveNote(item, session: session) }
            return
        }
        if let asked = session.confirmingStop {
            session.confirmingStop = nil
            if command == .primary { await markCampaignReply(asked, state: "asked_to_stop", session: session) }
            return
        }
        switch (session.kind, command) {
        case (.campaign, .markAgreed), (.campaign, .markQuestion), (.campaign, .markDeclined), (.campaign, .markStop):
            if let id = threadID(of: item), let mark = Self.campaignMarks.first(where: { $0.command == command }) {
                await chooseCampaignMark(mark.state, threadID: id, session: session)
            }
        case (.campaign, .done):
            await campaignNeedsNoAnswer(item, session: session)
        case (.campaign, .later):
            await decide(item, "later", session: session, notice: "Tomorrow")
        case (.triage, .task):
            await openTaskForm(item, session: session)
        case (.triage, .openInFull), (.replies, .openInFull), (.tasks, .openInFull), (.waiting, .openInFull),
             (.campaign, .openInFull):
            if let id = threadID(of: item) { openThreads([id]) }
        case (_, .openInGmail):
            if let id = threadID(of: item) { openInGmail(threadID: id) }
        case (_, .conversation):
            withAnimation(Self.itemMotion) { session.showsConversation.toggle() }
        case (_, .skip):
            // The only item left: there is nothing to go on to, so the set
            // ends with it undecided (spec §14.13).
            if session.onLastItem {
                await finishWorkflow()
                return
            }
            session.exit = .up
            if let core, let set = try? await core.skipWorkflowItem(set: session.workflowSet.id, key: item.key) {
                await show(set, in: session)
            }
        case (.triage, .done), (.replies, .done):
            await archiveCurrent(item, session: session)
        case (.triage, .later), (.triage, .remind):
            session.choosingTime = .remind
        case (.triage, .replyNow), (.replies, .replyNow), (.tasks, .replyNow), (.waiting, .replyNow),
             (.campaign, .replyNow):
            startWriting(item, session: session)
        case (_, .replyAll):
            startWriting(item, session: session, all: true)
        case (_, .previousMessage):
            await stepConversation(by: -1, item: item, session: session)
        case (_, .nextMessage):
            await stepConversation(by: 1, item: item, session: session)
        case (_, .forward):
            // A forwarding rule's suggestion is taken as it stands; without
            // one, Forward opens the composer.
            if session.kind == .triage, let id = threadID(of: item), let suggestion = session.forwardSuggestions[id] {
                session.forwardSuggestions[id] = nil
                await takeForwardSuggestion(suggestion)
            } else {
                startForwarding(item, session: session)
            }
        case (.replies, .task):
            if let id = threadID(of: item), let row = session.threads[id]?.thread {
                await openTaskDialog(for: row)
            }
        case (.tasks, .done):
            await finishTask(item, session: session)
        case (.tasks, .later):
            await moveTaskToTomorrow(item, session: session)
        case (.tasks, .note):
            if let task = task(of: item) { session.noteDraft = task.notes }
        case (.agents, _):
            await performAgents(command, item: item, session: session)
        case (.teach, _):
            await performTeach(command, item: item, session: session)
        case (.followups, _):
            await performFollowUp(command, item: item, session: session)
        case (.reading, .openInFull):
            session.showsInFull.toggle()
        case (.reading, .done):
            await markRead([item], session: session, notice: nil)
        case (.reading, .later):
            await decide(item, "kept", session: session, notice: "Kept for later")
        case (.reading, .backToInbox):
            await sendBackToInbox(item, session: session)
        case (.reading, .task):
            await openTaskForm(item, session: session)
        case (.reading, .clearBucket):
            let bucket = session.bucket(of: item)
            let rest = session.items.filter { $0.decision == nil && session.bucket(of: $0)?.id == bucket?.id }
            await markRead(rest, session: session, notice: "Cleared \(bucket?.title ?? "the bucket")")
        case (.waiting, .done):
            await letGo(item, session: session)
        case (.waiting, .later):
            session.choosingTime = .checkAgain
        default:
            await decide(item, "done", session: session, notice: nil)
        }
    }

    /// A task made from the task dialog for the current conversation.
    func workflowTaskMade(threadID: String) async {
        guard let session = workflowSession, let item = session.current, self.threadID(of: item) == threadID else { return }
        await decide(item, "task", session: session, notice: nil)
    }

    // MARK: Deciding

    /// `decide`, for workflows kept in files of their own.
    func decideWorkflowItem(_ item: WorkflowItem, _ decision: String, session: WorkflowSession, notice: String?,
                            undoMail: (@MainActor () async -> Void)? = nil,
                            redoMail: (@MainActor () async -> Void)? = nil) async {
        await decide(item, decision, session: session, notice: notice, undoMail: undoMail, redoMail: redoMail)
    }

    /// The set as stored now, what was decided elsewhere meanwhile left.
    func refreshWorkflow() async {
        guard let session = workflowSession else { return }
        await reloadWorkflow(session.workflowSet.id)
    }

    /// Record a decision and move on; ⌘Z undoes it (and `undoMail`, the
    /// mail change it made), putting the item back in the set.
    func decide(_ item: WorkflowItem, _ decision: String, session: WorkflowSession, notice: String?,
                undoMail: (@MainActor () async -> Void)? = nil, redoMail: (@MainActor () async -> Void)? = nil) async {
        guard let core, let accountID = openAccountID else { return }
        let setID = session.workflowSet.id
        let millis = session.elapsedMillis
        session.exit = .of(decision)
        do {
            try await core.decideWorkflowItem(set: setID, key: item.key, decision: decision, millis: millis)
        } catch {
            workflowLog.error("workflow decision: \(error.message, privacy: .public)")
            return
        }
        undo.record(accountID: accountID, actionName: notice ?? "Decision", noticeText: notice ?? "",
                    showNotice: notice != nil,
                    undo: { [weak self] in
                        await undoMail?()
                        _ = try? await core.undoWorkflowDecision(set: setID, key: item.key)
                        await self?.reloadWorkflow(setID)
                    },
                    redo: { [weak self] in
                        await redoMail?()
                        try? await core.decideWorkflowItem(set: setID, key: item.key, decision: decision, millis: millis)
                        await self?.reloadWorkflow(setID)
                    })
        await reloadWorkflow(setID)
    }

    /// The set as stored now; the end once nothing is left.
    private func reloadWorkflow(_ setID: Int64) async {
        guard let session = workflowSession, session.workflowSet.id == setID, let core,
              let set = try? await core.startWorkflow(session.kind), set.id == setID else { return }
        session.score = nil
        if session.kind == .tasks { await loadTaskInfo(session) }
        if session.kind == .waiting { await loadWaits(session) }
        await show(set, in: session)
        if session.current == nil { await finishWorkflow() }
    }

    /// The set after a change: the next item's conversation loaded first,
    /// then the decided item leaves and the next rises (spec §14.13).
    /// Clicked in the rail: an undecided item comes up next. Not while a
    /// reply, a task or a note is written; the current item stays then.
    func bringForward(_ item: WorkflowItem, session: WorkflowSession) async {
        guard item.decision == nil, item.key != session.current?.key,
              !session.isTyping, session.writer == nil, let core,
              let set = try? await core.bringWorkflowItemForward(set: session.workflowSet.id, key: item.key)
        else { return }
        session.exit = .up
        await show(set, in: session)
    }

    private func show(_ set: WorkflowSet, in session: WorkflowSession) async {
        if let next = set.items.first(where: { $0.decision == nil }) { await prepare(next, in: session) }
        withAnimation(Self.itemMotion) { session.replace(set) }
    }

    private func finishWorkflow() async {
        guard let session = workflowSession, let core else { return }
        if session.total == 0 {
            session.score = WorkflowScore(kind: session.kind, decided: 0, items: 0, millis: 0, counts: [])
            return
        }
        let score = try? await core.finishWorkflow(set: session.workflowSet.id)
        withAnimation(Self.itemMotion) { session.score = score }
        await refreshWorkflowOverview()
    }

    private func archiveCurrent(_ item: WorkflowItem, session: WorkflowSession) async {
        guard let core, let id = threadID(of: item) else { return }
        let token = try? await core.archive([id])
        let subject = session.threads[id]?.thread.subject ?? ""
        await decide(item, "archive", session: session, notice: subject.isEmpty ? "Archived" : "Archived “\(subject)”",
                     undoMail: { if let token { _ = try? await core.undo(token) } },
                     redoMail: { if let token { _ = try? await core.redo(token) } })
    }

    /// Forward (F): whom to and a note, under the email; the item stays
    /// for its decision once it has gone (spec §14.13).
    private func startForwarding(_ item: WorkflowItem, session: WorkflowSession) {
        guard let id = threadID(of: item), let detail = session.threads[id],
              let message = answeringMessage(detail, session: session) else { return }
        session.writer = WorkflowWriter(threadID: id, messageID: message.id, replyAll: false, taskID: nil, email: "",
                                        forwarding: true)
    }

    /// Reply: *What do you want to say?* under the email (spec §14.13).
    private func startWriting(_ item: WorkflowItem, session: WorkflowSession, all: Bool = false) {
        guard let id = threadID(of: item), let detail = session.threads[id],
              let message = answeringMessage(detail, session: session) else { return }
        // An earlier message of the conversation, opened on the card.
        let earlier = message.id != Self.shownMessage(detail, session.kind)?.id
        // The item's task, else the conversation's: Send offers to finish it.
        let task = session.kind == .waiting ? nil : self.task(of: item) ?? openTask(onThread: id)
        // Kaluta's answers written ahead: one per option (Triage, Replies,
        // Tasks), or the follow-ups (Waiting).
        let written = session.kind == .waiting ? session.waits[id]?.nudges : session.suggestions[id]?.answers
        let answers = written?.map { WorkflowWriter.Answer(label: $0.label, text: $0.text) } ?? []
        // Written for the conversation's latest message: not for a task
        // that answers an earlier one.
        let forTask = task?.messageId.map { $0 == message.id } ?? true
        let byWriter = session.kind != .waiting && session.suggestions[id]?.answersByWriter == true
        let email = earlier
            ? session.messageBodies[message.id]?.html.map { Self.readingText(ComposerAssistant.plainText(fromHTML: $0)) }
            : session.bodies[id]
        let writer = WorkflowWriter(threadID: id, messageID: earlier ? message.id : task?.messageId ?? message.id,
                                    replyAll: all || (!earlier && task?.action == .replyAll), taskID: task?.id,
                                    email: email ?? message.snippet, answers: earlier || !forTask ? [] : answers,
                                    answersByWriter: byWriter)
        // The card's free times: what an answer written ahead offers, held from the email.
        if !earlier, let times = session.freeTimes[id], !times.slots.isEmpty { writer.useSlots(times) }
        session.writer = writer
        if !agent.isProviderReady { Task { await agent.loadProviders() } }
    }

    /// An Agents item's command (spec §14.13).
    private func performAgents(_ command: WorkflowCommand, item: WorkflowItem, session: WorkflowSession) async {
        guard let core else { return }
        switch (agentItem(item, in: session), command) {
        case let (.action(id, _, _, draftID?, _), .send):
            // The email as edited here is what goes (spec §10.4).
            // Only an edited reply is saved; the quote below it goes as it was.
            if let text = session.agentDrafts[item.key], text != session.agentDraftReplies[item.key],
               var draft = try? await core.draft(draftID) {
                let quote = session.agentDraftQuotes[item.key] ?? ""
                let whole = quote.isEmpty ? text : text + "\n\n" + quote
                draft.bodyHtml = ComposerHTML.html(from: NSAttributedString(string: whole,
                                                                             attributes: [.font: ComposerHTML.bodyFont]))
                _ = try? await core.saveDraft(draft)
            }
            agent.resolve(id, approve: true)
            await decide(item, "sent", session: session, notice: nil)
        case let (.action(id, _, _, _, _), .done):
            agent.resolve(id, approve: true)
            await decide(item, "approved", session: session, notice: nil)
        case let (.action(id, _, _, _, _), .reject):
            agent.resolve(id, approve: false)
            await decide(item, "declined", session: session, notice: "Not sent")
        case let (.action(id, _, _, _, _), .later):
            // Declined, the draft stays in Drafts.
            agent.resolve(id, approve: false)
            await decide(item, "drafted", session: session, notice: "Kept in Drafts")
        case let (.code(code), .copyCode):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(code.code, forType: .string)
            await decide(item, "copied", session: session, notice: "Copied \(code.code)")
        case let (.run(_, run), .reject):
            guard (try? await core.undoRoutineRun(run)) != nil else { return }
            await decide(item, "undone", session: session, notice: "This morning's run is undone")
        case (.run, .done):
            await decide(item, "kept", session: session, notice: nil)
        default:
            await decide(item, "done", session: session, notice: nil)
        }
    }

    /// Read, next (E) and Clear the bucket (⌘E): the mail is marked read
    /// and keeps the routine's label (spec §14.13); ⌘Z undoes all of it.
    private func markRead(_ items: [WorkflowItem], session: WorkflowSession, notice: String?) async {
        guard let core, let accountID = openAccountID, let first = items.first else { return }
        let ids = items.compactMap(\.threadId)
        let token = try? await core.setRead(ids, true)
        let setID = session.workflowSet.id
        let millis = session.elapsedMillis
        session.exit = .left
        for item in items {
            try? await core.decideWorkflowItem(set: setID, key: item.key, decision: "read",
                                               millis: item.key == first.key ? millis : 0)
        }
        undo.record(accountID: accountID, actionName: notice ?? "Read", noticeText: notice ?? "",
                    showNotice: notice != nil,
                    undo: { [weak self] in
                        if let token { _ = try? await core.undo(token) }
                        for item in items { _ = try? await core.undoWorkflowDecision(set: setID, key: item.key) }
                        await self?.reloadWorkflow(setID)
                    },
                    redo: { [weak self] in
                        if let token { _ = try? await core.redo(token) }
                        for item in items {
                            try? await core.decideWorkflowItem(set: setID, key: item.key, decision: "read", millis: 0)
                        }
                        await self?.reloadWorkflow(setID)
                    })
        await reloadWorkflow(setID)
    }

    /// Back to the Inbox (I): out of the bucket, and Kaluta proposes leaving
    /// such mail alone, to accept in Teach Kaluta (spec §14.13).
    private func sendBackToInbox(_ item: WorkflowItem, session: WorkflowSession) async {
        guard let core, let id = threadID(of: item), let back = try? await core.backToInbox(id) else { return }
        let notice = back.proposalId == nil ? "Back in the Inbox"
            : "Back in the Inbox. Kaluta proposes a change to the routine in Teach Kaluta"
        await decide(item, "inbox", session: session, notice: notice,
                     undoMail: {
                         if let token = back.undo { _ = try? await core.undo(token) }
                         if let proposal = back.proposalId { try? await core.withdrawRoutineEvidence(proposal, threadID: id) }
                     },
                     redoMail: { if let token = back.undo { _ = try? await core.redo(token) } })
    }

    /// *Let it go* (E): the wait ends and Kaluta's label comes off; ⌘Z
    /// puts both back.
    private func letGo(_ item: WorkflowItem, session: WorkflowSession) async {
        guard let core, let id = threadID(of: item), (try? await core.letGoWaiting(id)) != nil else { return }
        let who = session.waits[id]?.who ?? ""
        await decide(item, "let_go", session: session, notice: who.isEmpty ? "Let it go" : "No longer waiting on \(who)",
                     undoMail: { try? await core.resumeWaiting(id) },
                     redoMail: { try? await core.letGoWaiting(id) })
    }

    /// *Check again* (L, then 1–5): hidden until the day chosen.
    private func checkAgain(_ item: WorkflowItem, on time: ReminderTime, session: WorkflowSession) async {
        let day = time.date
        guard let core, let id = threadID(of: item),
              (try? await core.checkWaitingAgain(id, until: day)) != nil else { return }
        await decide(item, "later", session: session, notice: "Check again \(time.phrase)",
                     undoMail: { try? await core.checkWaitingAgain(id, until: nil) },
                     redoMail: { try? await core.checkWaitingAgain(id, until: day) })
    }

    /// *Remind me later* (B, then 1–5): out of Triage until then, the
    /// email left in the Inbox; ⌘Z puts the reminder back as it was.
    private func remindLater(_ item: WorkflowItem, at time: ReminderTime, session: WorkflowSession) async {
        guard let core, let id = threadID(of: item) else { return }
        // The reminder it had before (none, mostly): `try?` would flatten
        // that into a failure.
        let before: ReminderInfo?
        do {
            before = try await core.remindLater(id, at: time.date)
        } catch {
            workflowLog.error("remind later: \(error.message, privacy: .public)")
            return
        }
        await decide(item, "remind", session: session, notice: "Back in Triage \(time.phrase)",
                     undoMail: { try? await core.restoreReminder(id, before) },
                     redoMail: { _ = try? await core.remindLater(id, at: time.date) })
    }

    /// Remind (`b` in the mail window): the selected conversations come
    /// back to the top of Triage at `time`, or when someone writes in them.
    /// They stay where they are meanwhile; ⌘Z takes the reminders back.
    func remindSelection(_ time: ReminderTime) async {
        let ids = actionTargets
        guard let core, let accountID = openAccountID, !ids.isEmpty else { return }
        var before: [(String, ReminderInfo?)] = []
        for id in ids {
            do {
                before.append((id, try await core.remindLater(id, at: time.date)))
            } catch {
                workflowLog.error("remind: \(error.message, privacy: .public)")
            }
        }
        guard !before.isEmpty else { return }
        let set = before
        undo.record(accountID: accountID, actionName: "Remind Me",
                    noticeText: Self.remindNotice(count: set.count, phrase: time.phrase),
                    undo: { for (id, was) in set { try? await core.restoreReminder(id, was) } },
                    redo: { for (id, _) in set { _ = try? await core.remindLater(id, at: time.date) } })
    }

    /// When a reminder comes due, as a date.
    static func date(of reminder: ReminderInfo) -> Date {
        Date(timeIntervalSince1970: TimeInterval(reminder.remindAt) / 1000)
    }

    /// "Back in Triage tomorrow", "3 conversations back in Triage tomorrow".
    static func remindNotice(count: Int, phrase: String) -> String {
        count == 1 ? "Back in Triage \(phrase)" : "\(count.formatted()) conversations back in Triage \(phrase)"
    }

    /// A time to be reminded at: its button, and the notice's words.
    struct ReminderTime: Equatable {
        let title: String
        let phrase: String
        let date: Date
        /// The time beside the title, as Gmail shows it: "Sat 6:00 PM".
        var detail = ""
    }

    /// *Later*'s last choice (L again): no reminder, the email stays in the
    /// Inbox and Triage does not ask about it again.
    static let noReminderTitle = "No reminder"

    /// The keys of *Remind me later*'s times, in their order; 5 is *Pick
    /// date & time…* (*Pick a date…* for *Check again*).
    static let reminderPicks: [WorkflowCommand] = [.pick1, .pick2, .pick3, .pick4]

    /// The first day *Pick a date…* offers: tomorrow.
    static func earliestReminderDay(now: Date = .now, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
    }

    /// *Pick date & time…* starts at tomorrow, 8 AM.
    static func firstReminderMoment(now: Date = .now, calendar: Calendar = .current) -> Date {
        let day = earliestReminderDay(now: now, calendar: calendar)
        return calendar.date(bySettingHour: 8, minute: 0, second: 0, of: day) ?? day
    }

    /// A chosen day and time's reminder; one already past is tomorrow at
    /// 8 AM.
    static func reminderTime(at moment: Date, now: Date = .now, calendar: Calendar = .current) -> ReminderTime {
        let date = moment > now ? moment : firstReminderMoment(now: now, calendar: calendar)
        var style = Date.FormatStyle.dateTime.weekday(.wide).month(.wide).day()
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        if !calendar.isDate(date, equalTo: now, toGranularity: .year) { style = style.year() }
        var clock = Date.FormatStyle(date: .omitted, time: .shortened)
        clock.calendar = calendar
        clock.timeZone = calendar.timeZone
        let words = "\(date.formatted(style)) at \(date.formatted(clock))"
        return ReminderTime(title: "on \(words)", phrase: words, date: date)
    }

    /// A chosen day's reminder: 8 AM that day, never before tomorrow.
    static func reminderTime(on day: Date, now: Date = .now, calendar: Calendar = .current) -> ReminderTime {
        let chosen = max(calendar.startOfDay(for: day), earliestReminderDay(now: now, calendar: calendar))
        let date = calendar.date(bySettingHour: 8, minute: 0, second: 0, of: chosen) ?? chosen
        var style = Date.FormatStyle.dateTime.weekday(.wide).month(.wide).day()
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        if !calendar.isDate(date, equalTo: now, toGranularity: .year) { style = style.year() }
        let words = date.formatted(style)
        return ReminderTime(title: "on \(words)",
                            phrase: "\(words) at \(date.formatted(date: .omitted, time: .shortened))", date: date)
    }

    /// *Check again*'s days (Waiting on others), on the same keys as
    /// *Remind me later*'s times: tomorrow, in three days, in a week, the
    /// same day next month; 5 is *Pick a date…*. The conversation comes
    /// back at the start of the day.
    static func checkAgainTimes(now: Date = .now, calendar: Calendar = .current) -> [ReminderTime] {
        let today = calendar.startOfDay(for: now)
        let day = { (component: Calendar.Component, value: Int) in
            calendar.date(byAdding: component, value: value, to: today) ?? now
        }
        let named = { (title: String, date: Date) in
            ReminderTime(title: title, phrase: checkAgainTime(on: date, now: now, calendar: calendar).phrase, date: date)
        }
        return [
            ReminderTime(title: "Tomorrow", phrase: "tomorrow", date: day(.day, 1)),
            named("In 3 days", day(.day, 3)),
            named("Next week", day(.day, 7)),
            named("Next month", day(.month, 1)),
        ]
    }

    /// A chosen day to check again: the start of that day, never before
    /// tomorrow.
    static func checkAgainTime(on day: Date, now: Date = .now, calendar: Calendar = .current) -> ReminderTime {
        let chosen = max(calendar.startOfDay(for: day), earliestReminderDay(now: now, calendar: calendar))
        var style = Date.FormatStyle.dateTime.weekday(.wide).day().month(.abbreviated)
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        if !calendar.isDate(chosen, equalTo: now, toGranularity: .year) { style = style.year() }
        let words = chosen.formatted(style)
        return ReminderTime(title: "on \(words)", phrase: words, date: chosen)
    }

    /// *Remind me later*'s times, as Gmail's Snooze names them: later today
    /// (6 PM; three hours on once that is under an hour away), tomorrow at
    /// 8 AM, next week (Monday at 8 AM; a week on when tomorrow is Monday)
    /// and the weekend (the next Saturday after today at 8 AM: *This
    /// weekend* on a weekday, *Next weekend* on one).
    static func reminderTimes(now: Date = .now, calendar: Calendar = .current) -> [ReminderTime] {
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? now
        let morning = calendar.date(bySettingHour: 8, minute: 0, second: 0, of: tomorrow) ?? tomorrow
        let monday = calendar.nextDate(after: tomorrow, matching: DateComponents(hour: 8, weekday: 2),
                                       matchingPolicy: .nextTime) ?? morning
        let week = calendar.isDate(monday, inSameDayAs: tomorrow)
            ? calendar.date(byAdding: .day, value: 7, to: monday) ?? monday : monday
        let saturday = calendar.nextDate(after: tomorrow.addingTimeInterval(-1),
                                         matching: DateComponents(hour: 8, weekday: 7),
                                         matchingPolicy: .nextTime) ?? week
        let six = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: today) ?? now
        let later = now < six.addingTimeInterval(-3600) ? six : now.addingTimeInterval(3 * 3600)
        var clockStyle = Date.FormatStyle(date: .omitted, time: .shortened)
        clockStyle.calendar = calendar
        clockStyle.timeZone = calendar.timeZone
        var dayStyle = Date.FormatStyle.dateTime.weekday(.wide)
        dayStyle.calendar = calendar
        dayStyle.timeZone = calendar.timeZone
        var shortStyle = Date.FormatStyle.dateTime.weekday(.abbreviated).hour().minute()
        shortStyle.calendar = calendar
        shortStyle.timeZone = calendar.timeZone
        let clock = { (d: Date) in d.formatted(clockStyle) }
        let time = { (title: String, phrase: String, date: Date) in
            ReminderTime(title: title, phrase: phrase, date: date, detail: date.formatted(shortStyle))
        }
        let weekday = { (d: Date) in "\(d.formatted(dayStyle)) at \(clock(d))" }
        return [
            time("Later today", "\(calendar.isDate(later, inSameDayAs: now) ? "today" : "tomorrow") at \(clock(later))",
                 later),
            time("Tomorrow", "tomorrow at \(clock(morning))", morning),
            time("Next week", weekday(week), week),
            time(calendar.isDateInWeekend(now) ? "Next weekend" : "This weekend",
                 calendar.isDate(saturday, inSameDayAs: tomorrow) ? "tomorrow at \(clock(saturday))" : weekday(saturday),
                 saturday),
        ]
    }

    /// The conversation's open task, if it has one: the task made from it,
    /// or one it was added to (spec §14.8).
    func openTask(onThread threadID: String) -> TaskItem? {
        tasks.tasks.first { !$0.done && ($0.threadId == threadID || $0.linkedThreadIds.contains(threadID)) }
    }

    /// T in Triage: the task on the item's screen, filled in from Kaluta's
    /// suggestion; a conversation that has one shows it rather than making
    /// a second (spec §14.13).
    private func openTaskForm(_ item: WorkflowItem, session: WorkflowSession) async {
        guard let core, let id = threadID(of: item), let detail = session.threads[id] else { return }
        let categories = (try? await core.taskCategories()) ?? []
        if let existing = openTask(onThread: id) {
            session.taskForm = WorkflowTaskForm(draft: TaskDraft(editing: existing, categories: categories))
            return
        }
        let draft = TaskDraft(threadID: id, subject: detail.thread.subject.isEmpty ? "(no subject)" : detail.thread.subject,
                              sender: Self.latestReceived(detail)?.from.map { $0.name ?? $0.email } ?? "",
                              categories: categories)
        session.taskForm = WorkflowTaskForm(draft: draft)
        // Meanwhile, a task it may belong to (spec §14.8): never waited for.
        Task { await draft.matcher.run(threadID: id, core: core) }
        if let suggested = session.suggestions[id]?.task {
            draft.apply(suggested)
        } else if TaskSuggester.canAsk(self) {
            await draft.suggester.run(threadIDs: [id], model: self)
        }
    }

    /// Return on the task: make it (or save the conversation's), archive
    /// the email if ticked, and move on; ⌘Z takes all of it back.
    private func makeTask(_ form: WorkflowTaskForm, item: WorkflowItem, session: WorkflowSession) async {
        let draft = form.draft
        guard draft.canAdd, let core else { return }
        var made: [TaskItem] = []
        if let task = draft.editing {
            if let error = await update(task, to: draft.edit, actionName: "Edit Task", notice: "Changed “\(draft.title)”") {
                draft.error = error
                return
            }
        } else {
            do {
                made = try await core.createTasks([draft.newTask])
            } catch {
                draft.error = error.message
                return
            }
        }
        draft.suggester.cancel()
        draft.matcher.stop()
        await tasks.load()
        let token = form.archiveEmail ? try? await core.archive([draft.threadID]) : nil
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        await decide(item, "task", session: session, notice: made.isEmpty ? "Saved “\(title)”" : "Task: “\(title)”",
                     undoMail: {
                         if let token { _ = try? await core.undo(token) }
                         for t in made { _ = try? await core.deleteTask(t.id) }
                     },
                     redoMail: {
                         for t in made { _ = try? await core.restoreTask(t) }
                         if let token { _ = try? await core.redo(token) }
                     })
    }

    /// The email added to a task it belongs to (spec §14.8) instead of
    /// making one: archived if ticked, and on; ⌘Z takes all of it back.
    func addToTask(_ match: TaskMatch, form: WorkflowTaskForm, item: WorkflowItem, session: WorkflowSession) async {
        guard let core, session.taskForm === form else { return }
        let (taskID, threadID) = (match.task.id, form.draft.threadID)
        do {
            _ = try await core.addThreadToTask(taskID, threadID: threadID)
        } catch {
            form.draft.error = error.message
            return
        }
        form.draft.suggester.cancel()
        form.draft.matcher.stop()
        await tasks.load()
        let token = form.archiveEmail ? try? await core.archive([threadID]) : nil
        await decide(item, "task", session: session, notice: "Added to “\(match.task.title)”",
                     undoMail: {
                         if let token { _ = try? await core.undo(token) }
                         _ = try? await core.removeThreadFromTask(taskID, threadID: threadID)
                     },
                     redoMail: {
                         _ = try? await core.addThreadToTask(taskID, threadID: threadID)
                         if let token { _ = try? await core.redo(token) }
                     })
    }

    private func finishTask(_ item: WorkflowItem, session: WorkflowSession) async {
        guard let core, let task = task(of: item) else { return }
        guard (try? await core.setTaskDone(task.id, true)) != nil else { return }
        await tasks.load()
        await decide(item, "done", session: session, notice: "Done: “\(task.title)”",
                     undoMail: { _ = try? await core.setTaskDone(task.id, false) },
                     redoMail: { _ = try? await core.setTaskDone(task.id, true) })
    }

    /// Keep the note being written on the task (spec §14.13); ⌘Z puts the
    /// old one back. The task stays on screen.
    func saveNote(_ item: WorkflowItem, session: WorkflowSession) async {
        guard let core, let draft = session.noteDraft, let task = task(of: item) else { return }
        session.noteDraft = nil
        let notes = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard notes != task.notes else { return }
        let edit = TaskEdit(title: task.title, notes: notes, category: task.category, dueDay: task.dueDay,
                            action: task.action)
        let before = TaskEdit(title: task.title, notes: task.notes, category: task.category, dueDay: task.dueDay,
                              action: task.action)
        guard (try? await core.updateTask(task.id, edit)) != nil else { return }
        await tasks.load()
        await loadTaskInfo(session)
        guard let accountID = openAccountID else { return }
        let reload = { [weak self] in
            guard let self else { return }
            await self.tasks.load()
            if let session = self.workflowSession { await self.loadTaskInfo(session) }
        }
        undo.record(accountID: accountID, actionName: "Note", noticeText: notes.isEmpty ? "Note removed" : "Note saved",
                    undo: { _ = try? await core.updateTask(task.id, before); await reload() },
                    redo: { _ = try? await core.updateTask(task.id, edit); await reload() })
    }

    private func moveTaskToTomorrow(_ item: WorkflowItem, session: WorkflowSession) async {
        guard let core, let task = task(of: item),
              let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: .now) else { return }
        let edit = TaskEdit(title: task.title, notes: task.notes, category: task.category,
                            dueDay: DueDay.string(tomorrow), action: task.action)
        let before = TaskEdit(title: task.title, notes: task.notes, category: task.category,
                              dueDay: task.dueDay, action: task.action)
        guard (try? await core.updateTask(task.id, edit)) != nil else { return }
        await tasks.load()
        await decide(item, "later", session: session, notice: "Moved to tomorrow: “\(task.title)”",
                     undoMail: { _ = try? await core.updateTask(task.id, before) },
                     redoMail: { _ = try? await core.updateTask(task.id, edit) })
    }

    // MARK: Spoken answers

    private func secondsPerItem(_ kind: WorkflowKind) -> Int {
        guard let summary = workflowOverview?.workflows.first(where: { $0.kind == kind }), summary.count > 0 else {
            return [.replies, .tasks, .campaign].contains(kind) ? 120 : 30
        }
        return Int(summary.estimateSecs / summary.count)
    }

    private func whereAmI(_ session: WorkflowSession) -> String {
        guard let item = session.current else { return "\(session.kind.title), finished." }
        if let task = task(of: item) { return "\(session.kind.title), \(session.progress): \(task.title)." }
        if let id = threadID(of: item), let detail = session.threads[id] {
            let from = Self.latestReceived(detail)?.from.map { $0.name ?? $0.email } ?? ""
            let group = session.groupLine.map { ", \($0)" } ?? ""
            return "\(session.kind.title), \(session.progress)\(group): \(detail.thread.subject), from \(from)."
        }
        return "\(session.kind.title), \(session.progress)."
    }

    private func announce(_ text: String) {
        AccessibilityNotification.Announcement(text).post()
        undo.show(text, accountID: openAccountID ?? "")
    }
}
