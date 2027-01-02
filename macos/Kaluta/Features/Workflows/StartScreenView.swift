import SwiftUI

/// Today, the start screen (spec §14.13; a page in the column, ADR 0028):
/// the day in one line, the next job as a large card (Return), the other
/// jobs in a row on their numbers, Done today, then the week (ADR 0029),
/// and the Inbox on M.
struct StartScreenView: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focused: Bool

    var body: some View {
        let overview = model.workflowOverview
        let next = overview.flatMap(Self.next)
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xxxl) {
                // Nothing new arrives until this is fixed: said first.
                if model.needsReauthentication {
                    SignInNotice()
                } else if let since = model.staleMailSince {
                    // What is waiting below may already be dealt with.
                    StaleMailNotice(checkedAt: since)
                        .clipShape(RoundedRectangle(cornerRadius: Radius.panel))
                }
                if let why = model.agentWaiting {
                    AgentWaitingNotice(why: why)
                        .clipShape(RoundedRectangle(cornerRadius: Radius.panel))
                }
                header(overview)
                if let overview, let next,
                   let summary = overview.workflows.first(where: { $0.kind == next }) {
                    NextWorkflowCard(summary: summary) { start(next) }
                } else if overview != nil {
                    Text("Nothing is waiting. New mail will be here for triage.")
                        .font(TypeRole.workflowContent)
                        .foregroundStyle(.secondary)
                }
                if let overview {
                    // The other jobs in one row, two a row when narrow.
                    let others = Self.jobs(overview).filter { $0.kind != next }
                    RowGrid(count: others.count, minimum: Self.cardMinimum) {
                        ForEach(others, id: \.kind) { summary in
                            WorkflowCard(summary: summary) { start(summary.kind) }
                        }
                    }
                    footer(overview)
                    // The campaigns that are running; none, no section.
                    let running = CampaignsStore.cards(model.campaigns.list)
                    if !running.isEmpty {
                        CampaignCardsSection(campaigns: running)
                    }
                    // How it is going, before the chore that can wait.
                    if let week = model.weekFigures {
                        WeekSection(week: week)
                    }
                    if let tidy = model.inboxTidy, !tidy.suggestions.isEmpty {
                        InboxTidyCard(tidy: tidy)
                    }
                }
            }
            .padding(Space.page)
            .frame(maxWidth: Self.width, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .bottom) { UndoNoticeView() }
        .focusable()
        .focused($focused)
        .defaultFocus($focused, true)
        .focusEffectDisabled()
        // Taken a turn after appearing: focus set while a view appears
        // is lost to the one it replaces.
        .onAppear { Task { @MainActor in focused = true } }
        // Leaving the Dashboard: the next catch-up counts from now.
        .onDisappear { Task { try? await model.core?.markLooked() } }
        .task(id: [model.workflowsRevision, model.tasksRevision, model.inboxRevision, model.guideRevision,
                   model.factsRevision]) {
            // Counts settle as mail, tasks and proposals change: at most
            // once a second.
            try? await Task.sleep(for: .milliseconds(300))
            await model.refreshWorkflowOverview()
            await model.campaigns.load()
        }
        .onKeyPress(phases: .down) { press in
            guard press.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
            if press.key.isReturn, let next {
                start(next)
                return .handled
            }
            // Esc closes what was opened and never moves between places
            // (ADR 0028 line 4): here it does nothing.
            if press.key == .escape { return .ignored }
            switch press.characters.lowercased() {
            case "m":
                model.showInbox()
                return .handled
            // Follow-ups (8) only while Granola is connected (spec §14.14).
            case let c where Int(c).map { (1...WorkflowKind.all.count).contains($0) } == true:
                let kind = WorkflowKind.all[Int(c)! - 1]
                guard overview?.workflows.contains(where: { $0.kind == kind }) == true else { return .ignored }
                start(kind)
                return .handled
            default:
                return .ignored
            }
        }
        .accessibilityAction(named: "Open Mail") { model.showMail() }
    }

    private func start(_ kind: WorkflowKind) {
        Task { await model.beginWorkflow(kind) }
    }

    private func header(_ overview: WorkflowOverview?) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            // Read as one; the lines under it that act are reached on their own.
            VStack(alignment: .leading, spacing: Space.s) {
                Text(Date.now, format: .dateTime.weekday(.wide).day().month(.wide).hour().minute())
                    .font(TypeRole.workflowContext)
                    .foregroundStyle(.secondary)
                Text(Self.headline(overview))
                    .font(TypeRole.workflowHeadline)
                if let brief = model.meetingBriefs.first {
                    MeetingBriefLine(brief: brief)
                }
            }
            .accessibilityElement(children: .combine)
            if let catchUp = model.catchUp, let line = Self.catchUpLine(catchUp) {
                Button { start(.triage) } label: {
                    Text(line).font(TypeRole.workflowContent)
                }
                .buttonStyle(.link)
                .hoverHelp("Start Triage with what came in")
            }
            // Replies to the running campaigns: counted above, answered in the round.
            if let overview, let line = CampaignsStore.waitingLine(
                Self.campaignReplies(overview), campaigns: model.campaigns.list.filter { $0.running && $0.toAnswer > 0 }.count) {
                Button { start(.campaign) } label: {
                    Text(line).font(TypeRole.workflowContent)
                }
                .buttonStyle(.link)
                .hoverHelp("Answer the replies to your campaigns, one at a time")
            }
            if let next = overview.flatMap(Self.next) {
                Text(next == .triage ? "Start with what's new: answer what takes 30 seconds, make tasks of the rest."
                                     : "Start with \(next == .campaign ? "the replies to your campaigns" : next.title.lowercased()).")
                    .font(TypeRole.workflowContent)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func footer(_ overview: WorkflowOverview) -> some View {
        HStack(spacing: Space.l) {
            Text(Self.doneToday(overview)).foregroundStyle(.secondary)
            // Changes that have not reached Gmail (spec §7.4, the queue):
            // the sidebar is not on screen here.
            QueueStatusFooter().fixedSize()
            Spacer(minLength: Space.l)
            Text(Self.keysHint(overview)).foregroundStyle(.secondary)
            Button("Open Mail", systemImage: "tray") { model.showMail() }
                .buttonStyle(.link)
                .hoverHelp("Open the mailboxes (M goes to the Inbox)")
        }
        .font(TypeRole.workflowContext)
    }

    /// The day's jobs: every workflow but the two that are places in the
    /// sidebar (Agents, Teach Kaluta).
    static func jobs(_ overview: WorkflowOverview) -> [WorkflowSummary] {
        overview.workflows.filter(\.kind.isJob)
    }

    /// The first job with anything in it; the campaigns' round when no
    /// job has (spec §14.17, step C9).
    static func next(_ overview: WorkflowOverview) -> WorkflowKind? {
        jobs(overview).first { $0.count > 0 }?.kind ?? (campaignReplies(overview) > 0 ? .campaign : nil)
    }

    /// Replies owed across the running campaigns: the round's next set.
    static func campaignReplies(_ overview: WorkflowOverview) -> Int {
        Int(overview.workflows.first { $0.kind == .campaign }?.count ?? 0)
    }

    /// "Return starts · 1–5 chooses"; Follow-ups keeps its own number.
    static func keysHint(_ overview: WorkflowOverview) -> String {
        let numbers = jobs(overview).map(\.kind.number).sorted()
        guard let first = numbers.first, let last = numbers.last else { return "" }
        let run = numbers.prefix { $0 - first == numbers.firstIndex(of: $0) }
        var keys = run.count > 1 ? "\(first)–\(run.last ?? first)" : "\(first)"
        if run.count < numbers.count { keys += " and \(last)" }
        return "Return starts · \(keys) chooses"
    }

    static func headline(_ overview: WorkflowOverview?) -> String {
        guard let overview else { return "Today" }
        // The day's jobs and the replies to the campaigns.
        let mail = overview.workflows.filter { $0.kind.isJob || $0.kind == .campaign }
        let minutes = (mail.reduce(0) { $0 + Int($1.estimateSecs) } + 30) / 60
        if next(overview) == nil { return "You're all caught up." }
        return minutes < 1 ? "A minute or two of mail today." : "About \(minutes) minutes of mail today."
    }

    /// "18 new since 9:00 · 3 need you"; nil when nothing came in.
    static func catchUpLine(_ c: CatchUp, now: Date = .now, calendar: Calendar = .current) -> String? {
        guard c.new > 0 else { return nil }
        let since = CoreClient.date(c.since)
        let when = calendar.isDate(since, inSameDayAs: now)
            ? since.formatted(date: .omitted, time: .shortened)
            : since.formatted(.dateTime.weekday(.wide).hour().minute())
        let needs = c.needsYou > 0 ? " · \(c.needsYou) need\(c.needsYou == 1 ? "s" : "") you" : ""
        return "\(c.new) new since \(when)\(needs)"
    }

    static func doneToday(_ overview: WorkflowOverview) -> String {
        let sets = overview.doneToday.reduce(0) { $0 + Int($1.setsFinished) }
        let decided = overview.doneToday.reduce(0) { $0 + Int($1.decisions) }
        guard decided > 0 else { return "Nothing done yet today." }
        // What it took, once it is a minute.
        let minutes = (overview.doneToday.reduce(0) { $0 + Int($1.spentSecs) } + 30) / 60
        return "Done today: \(sets) set\(sets == 1 ? "" : "s") · \(decided) decided"
            + (minutes > 0 ? " · \(minutes) min" : "")
    }

    static let width: CGFloat = 1040
    static let cardMinimum: CGFloat = 176
}

/// The next workflow, large, in its colour.
private struct NextWorkflowCard: View {
    let summary: WorkflowSummary
    let start: () -> Void

    var body: some View {
        Button(action: start) { label }
        .buttonStyle(.plain)
        .hoverHelp("\(summary.kind.startTitle) (Return)")
        .accessibilityLabel("Next: \(summary.kind.startTitle). \(WorkflowCard.detail(summary))"
                            + (summary.kind == .triage ? TriageCardText.spoken(summary) : ""))
    }

    private var label: some View {
        HStack(spacing: Space.xxl) {
            VStack(alignment: .leading, spacing: Space.s) {
                Text("NEXT").font(TypeRole.workflowKey).fontWeight(.semibold).opacity(0.85)
                Text(summary.kind.startTitle).font(TypeRole.workflowDisplay)
                Text(WorkflowCard.detail(summary)).font(TypeRole.workflowContent).opacity(0.92)
                if summary.kind == .triage, let from = TriageCardText.from(summary) {
                    // Who the user knows among the senders (spec §14.13).
                    Text(from).font(TypeRole.workflowContext).opacity(0.92)
                        .lineLimit(2)
                    if !summary.worth.isEmpty { worthALook }
                } else if !summary.preview.isEmpty {
                    HStack(spacing: Space.s) {
                        ForEach(summary.preview.prefix(4), id: \.self) { name in
                            Text(Self.initials(name))
                                .font(TypeRole.workflowKey).fontWeight(.semibold)
                                .frame(width: Self.avatar, height: Self.avatar)
                                .background(.white.opacity(0.22), in: Circle())
                        }
                        if summary.count > 4 {
                            Text("+\(summary.count - 4)")
                                .font(TypeRole.workflowKey).fontWeight(.semibold)
                                .padding(.horizontal, Space.m)
                                .frame(height: Self.avatar)
                                .background(.white.opacity(0.22), in: Capsule())
                        }
                    }
                    .accessibilityHidden(true)
                }
            }
            Spacer(minLength: Space.l)
            VStack(spacing: Space.s) {
                Image(systemName: "return")
                    .font(TypeRole.workflowDisplay)
                    .foregroundStyle(Tone.workflow(summary.kind))
                    .frame(width: Self.returnBadge, height: Self.returnBadge)
                    .background(.white, in: Circle())
                Text("Return").font(TypeRole.workflowKey).fontWeight(.semibold)
            }
            .accessibilityHidden(true)
        }
        .foregroundStyle(.white)
        .padding(Space.xxxl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: Self.radius).fill(Tone.workflow(summary.kind)).workflowMorph(summary.kind)
        }
        .contentShape(RoundedRectangle(cornerRadius: Self.radius))
    }

    /// Up to three conversations worth a look first, and why.
    private var worthALook: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("WORTH A LOOK").font(TypeRole.workflowKey).fontWeight(.semibold).opacity(0.85)
            ForEach(summary.worth, id: \.threadId) { w in
                (Text(w.name).fontWeight(.semibold)
                    + Text(" — \(w.subject.isEmpty ? "(no subject)" : w.subject)")
                    + Text(TriageCardText.reasons(w.reasons).map { " · \($0)" } ?? "").italic())
                    .font(TypeRole.workflowContext)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .padding(.top, Space.s)
    }

    static func initials(_ name: String) -> String {
        let parts = name.split(separator: " ").prefix(2)
        return parts.compactMap(\.first).map { String($0).uppercased() }.joined()
    }

    static let avatar: CGFloat = 34
    static let returnBadge: CGFloat = 72
    static let radius: CGFloat = 20
}

/// Another workflow, with its count and key.
struct WorkflowCard: View {
    let summary: WorkflowSummary
    let start: () -> Void

    var body: some View {
        let empty = summary.count == 0
        Button(action: start) {
            VStack(alignment: .leading, spacing: Space.s) {
                // Four to a row: the name on one line, its key below with
                // the estimate, so "Waiting on others" is not cut or wrapped.
                HStack(spacing: Space.m) {
                    Circle().fill(Tone.workflow(summary.kind).opacity(empty ? Tone.quietMarkOpacity : 1))
                        .frame(width: Space.l, height: Space.l)
                    // Five to a row has room for "Waiting", not "Waiting on others".
                    ViewThatFits(in: .horizontal) {
                        Text(summary.kind.title)
                        Text(summary.kind.shortTitle)
                    }
                    .font(TypeRole.workflowControl)
                    .lineLimit(1)
                    .foregroundStyle(empty ? .secondary : .primary)
                }
                // Nothing in it: quiet, still readable ("Not checked yet" is news).
                Text(Self.detail(summary)).font(TypeRole.workflowContext)
                    .foregroundStyle(empty ? .secondary : .primary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                    Text(Self.estimate(summary)).font(TypeRole.workflowKey).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Keycap(key: "\(summary.kind.number)")
                }
            }
            .padding(Space.xxl)
            .frame(maxWidth: .infinity, minHeight: Self.height, alignment: .topLeading)
            .background {
                RoundedRectangle(cornerRadius: Radius.panel).fill(Tone.workflowSurface).workflowMorph(summary.kind)
            }
            .contentShape(RoundedRectangle(cornerRadius: Radius.panel))
            // Disabled, but not drawn so: that dimming left about 1.5:1.
            .environment(\.isEnabled, true)
        }
        .buttonStyle(QuietWhenDisabledButtonStyle())
        .disabled(empty && summary.kind != .teach && summary.kind != .agents)
        .hoverHelp("\(summary.kind.title) (\(summary.kind.number))")
        .accessibilityLabel("\(summary.kind.title). \(Self.detail(summary))")
    }

    static func detail(_ s: WorkflowSummary) -> String {
        let n = Int(s.count)
        // Reminders still to come (Triage's *Remind me later*).
        let reminders = s.kind == .triage && s.later > 0
            ? " · \(s.later) reminder\(s.later == 1 ? "" : "s") to come" : ""
        // Waiting: sent mail Kaluta has still to look at. Until it has,
        // nothing found is not nothing waiting.
        let unchecked = s.kind == .waiting && s.later > 0
            ? "\(s.later) sent email\(s.later == 1 ? "" : "s") still to check" : nil
        if n == 0, let unchecked { return "Not checked yet · " + unchecked }
        if n == 0 { return "Nothing waiting" + reminders }
        switch s.kind {
        case .triage: return "\(n) new conversation\(n == 1 ? "" : "s")" + reminders
        case .replies: return "\(n) waiting on your answer"
        case .tasks: return "\(n) for today" + (s.later > 0 ? " · \(s.later) later this week" : "")
        case .waiting: return "\(n) with no answer" + (unchecked.map { " · " + $0 } ?? "")
        case .reading: return "\(n) due today"
        case .agents: return "\(n) waiting on you"
        case .teach: return "\(n) to decide"
        case .followups: return "\(n) meeting\(n == 1 ? "" : "s") to follow up"
        case .campaign: return "\(n) repl\(n == 1 ? "y" : "ies") to answer"
        }
    }

    static func estimate(_ s: WorkflowSummary) -> String {
        guard s.count > 0 else { return s.inProgress ? "Finished for now" : " " }
        let minutes = max(1, (Int(s.estimateSecs) + 30) / 60)
        return (s.inProgress ? "In progress · " : "") + "about \(minutes) min"
    }

    static let height: CGFloat = 120
}

/// The Triage card's words (spec §14.13): who the user knows among the
/// senders, and why a conversation is worth a look.
enum TriageCardText {
    /// "From Eric Koziol, Sam Rivera and 2 others you know · 17 from others".
    static func from(_ s: WorkflowSummary) -> String? {
        guard !s.people.isEmpty else {
            return s.fromOthers > 0 ? "From no one you write to yet" : nil
        }
        var names = s.people.joined(separator: ", ")
        if s.peopleMore > 0 {
            names += " and \(s.peopleMore) other\(s.peopleMore == 1 ? "" : "s") you know"
        } else if s.people.count > 1, let last = s.people.last {
            names = s.people.dropLast().joined(separator: ", ") + " and " + last
        }
        let others = s.fromOthers > 0 ? " · \(s.fromOthers) from others" : ""
        return "From \(names)\(others)"
    }

    /// "answers you · due Friday".
    static func reasons(_ reasons: [WorthReason], now: Date = .now) -> String? {
        let words = reasons.map { r -> String in
            switch r {
            case .answersYou: "answers you"
            case .asksYou: "asks you something"
            case let .due(day): "due \(dueWords(day, now: now))"
            case .toYouAlone: "to you alone"
            case .starred: "starred"
            }
        }
        return words.isEmpty ? nil : words.joined(separator: " · ")
    }

    /// "today", "tomorrow", "Friday" within the week, else "16 Oct".
    static func dueWords(_ day: String, now: Date) -> String {
        guard let date = DueDay.date(day) else { return day }
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: date).day ?? 0
        switch days {
        case ..<0: return "\(date.formatted(.dateTime.day().month(.abbreviated))), overdue"
        case 0: return "today"
        case 1: return "tomorrow"
        case 2...6: return date.formatted(.dateTime.weekday(.wide))
        default: return date.formatted(.dateTime.day().month(.abbreviated))
        }
    }

    /// The card's names and list, for VoiceOver.
    static func spoken(_ s: WorkflowSummary) -> String {
        var out = from(s).map { ". \($0)" } ?? ""
        for w in s.worth {
            out += ". Worth a look: \(w.name), \(w.subject)" + (reasons(w.reasons).map { ", \($0)" } ?? "")
        }
        return out
    }
}

/// The next meeting with its brief (meeting prep): one line on the
/// Dashboard, opening to the brief.
struct MeetingBriefLine: View {
    let brief: MeetingBrief
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Button { open.toggle() } label: {
                Label(Self.line(brief), systemImage: "person.2")
                    .font(TypeRole.workflowContent)
            }
            .buttonStyle(.link)
            .hoverHelp(open ? "Hide the brief" : "Show what Kaluta found in your mail about this meeting")
            if open {
                Text(brief.brief)
                    .font(TypeRole.workflowContext)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// "Next: Pricing call with Reese at 10:00 AM · brief ready".
    static func line(_ brief: MeetingBrief, now: Date = .now) -> String {
        let at = CoreClient.date(brief.meetingAt)
        let when = Calendar.current.isDate(at, inSameDayAs: now)
            ? at.formatted(date: .omitted, time: .shortened)
            : "tomorrow at " + at.formatted(date: .omitted, time: .shortened)
        return "Next: \(brief.title) at \(when) · brief ready".replacingOccurrences(of: "at tomorrow at", with: "tomorrow at")
    }
}

/// Cards in one row when they fit at `minimum` wide each, else two rows,
/// else a column: never a row with one card left over beside a gap.
struct RowGrid<Content: View>: View {
    let count: Int
    let minimum: CGFloat
    @ViewBuilder let content: Content
    @State private var width: CGFloat = 0

    var body: some View {
        // The columns carry no minimum of their own: with one, a row too
        // wide for the page stretches the grid, the stretched width is
        // what gets measured, and the row is then judged to fit.
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.xl,
                                                     alignment: .topLeading),
                                 count: Self.columns(count: count, minimum: minimum, width: width)),
                  alignment: .leading, spacing: Space.xl) { content }
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    /// All in a row, else two rows, else a column. Before the width is
    /// known, all in a row.
    static func columns(count: Int, minimum: CGFloat, width: CGFloat) -> Int {
        let fits = { (n: Int) in CGFloat(n) * minimum + CGFloat(n - 1) * Space.xl <= width }
        guard count > 1, width > 0, !fits(count) else { return max(1, count) }
        let half = (count + 1) / 2
        return fits(half) ? half : 1
    }
}

// MARK: - This week (ADR 0029)

/// The week's words (ADR 0029): counts before rates, every rate with its
/// base, the comparison in words, and nothing that reads as a score.
enum WeekText {
    /// A rate is shown only on a base of at least this many.
    static let rateBase = 20
    /// The week is shown once this many days are kept.
    static let daysNeeded = 7

    static func minutes(_ secs: Int) -> Int { (secs + 30) / 60 }

    static func spent(_ days: [DayFigure]) -> Int { minutes(days.reduce(0) { $0 + Int($1.spentSecs) }) }

    /// "9 fewer than the week before"; nil with no week before to go on.
    static func against(_ now: Int, _ before: Int, kept: Bool) -> String {
        guard kept else { return "No week before to compare with yet" }
        if now == before { return "The same as the week before" }
        return "\(abs(now - before)) \(now < before ? "fewer" : "more") than the week before"
    }

    /// "12 carried into this week", and that cleared is worked out from
    /// the Inbox's change (ADR 0029: approximate, and said to be).
    static func carried(_ n: Int) -> String {
        "\(n) carried into this week\nCleared is a rough count"
    }

    /// "Oldest is 3 days"; under a day, "Oldest is from today".
    static func oldest(_ secs: Int64?) -> String {
        guard let secs else { return "No one is waiting on you" }
        let days = Int(secs / 86_400)
        return days < 1 ? "The oldest is from today" : "The oldest is \(days) day\(days == 1 ? "" : "s") old"
    }

    /// The figure and its base: "84%" and "of 61 decisions", or the two
    /// counts when the base is too small for a rate.
    static func taken(_ taken: Int, of base: Int) -> (figure: String, base: String) {
        guard base > 0 else { return ("None yet", "No Triage decision had a suggestion this week") }
        guard base >= rateBase else {
            return ("\(taken) of \(base)", "decision\(base == 1 ? "" : "s"): too few for a rate")
        }
        return ("\(percent(taken, of: base))%", "of \(base) decisions")
    }

    static func percent(_ part: Int, of whole: Int) -> Int {
        whole > 0 ? Int((Double(part) / Double(whole) * 100).rounded()) : 0
    }

    /// "7 of 9 drafts sent as written"; nil when none were sent.
    static func drafts(_ asWritten: Int, of drafts: Int) -> String? {
        drafts > 0 ? "\(asWritten) of \(drafts) draft\(drafts == 1 ? "" : "s") sent as written" : nil
    }

    /// What Triage calls each kind of decision.
    static func decision(_ kind: String) -> String {
        switch kind {
        case "reply": "answer"
        case "task": "make a task"
        case "archive": "archive"
        case "leave": "leave"
        default: kind
        }
    }

    /// A day's key (`YYYY-MM-DD`) as the start of that local day.
    static func date(_ day: String) -> Date? {
        try? Date.ISO8601FormatStyle(timeZone: .current).year().month().day().parse(day)
    }

    /// "M", "T": under a bar.
    static func initial(_ day: String) -> String {
        date(day).map { $0.formatted(.dateTime.weekday(.narrow)) } ?? ""
    }

    /// "Monday, 15 Dec".
    static func long(_ day: String) -> String {
        date(day).map { $0.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)) } ?? day
    }
}

/// *This week* on Today: four figures, each opening the list it counts.
/// Drawn only once seven days are kept; a day the app was not opened is
/// a gap in each chart.
struct WeekSection: View {
    @Environment(AppModel.self) private var model
    let week: WeekFigures
    @State private var showsDays = false
    @State private var showsDecided = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            HStack(alignment: .firstTextBaseline, spacing: Space.l) {
                Text("This week").font(TypeRole.workflowHeading)
                Text("The last seven days, against the seven before")
                    .font(TypeRole.workflowContext)
                    .foregroundStyle(.secondary)
            }
            // In line with the tiles' own text, as a card's heading is.
            .padding(.leading, Space.xxl)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if Int(week.daysKept) < WeekText.daysNeeded {
                Text("Kaluta will show your week here after a few days.")
                    .font(TypeRole.workflowContext)
                    .foregroundStyle(.secondary)
                    .padding(.leading, Space.xxl)
            } else {
                RowGrid(count: 4, minimum: Self.tileMinimum) {
                    minutes
                    cleared
                    owed
                    taken
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    static var tileMinimum: CGFloat { 190 }

    private var minutes: some View {
        let now = WeekText.spent(week.days), before = WeekText.spent(week.before)
        return WeekTile(title: "Minutes of mail", figure: "\(now)",
                        detail: WeekText.against(now, before, kept: week.before.contains(where: \.kept)),
                        legend: "Pale: the week before",
                        help: "Show each day: what it took, and what Kaluta said it would") {
            showsDays = true
        } chart: {
            WeekBars(front: week.days.map { $0.kept ? Double($0.spentSecs) : nil },
                     behind: week.before.map { $0.kept ? Double($0.spentSecs) : nil },
                     days: week.days.map(\.day), tint: Tone.workflow(.triage))
        }
        .popover(isPresented: $showsDays, arrowEdge: .bottom) { WeekDaysList(days: week.days) }
    }

    private var cleared: some View {
        let came = week.days.reduce(0) { $0 + Int($1.arrived) }
        let went = week.days.reduce(0) { $0 + Int($1.cleared) }
        return WeekTile(title: "Cleared, of new", figure: "\(went) of \(came)",
                        detail: WeekText.carried(Int(week.carried)),
                        legend: "Pale: what came that day",
                        help: "Open the Inbox: what is new and what was carried") {
            model.showInbox()
        } chart: {
            // What came, and in front of it what was cleared.
            WeekBars(front: week.days.map { $0.kept ? Double($0.cleared) : nil },
                     behind: week.days.map { $0.kept ? Double($0.arrived) : nil },
                     days: week.days.map(\.day), tint: Tone.workflow(.tasks))
        }
    }

    private var owed: some View {
        WeekTile(title: "Replies owed", figure: "\(week.owed)", detail: WeekText.oldest(week.oldestOwedSecs),
                 help: "Open Replies: the people waiting on your answer") {
            Task { await model.beginWorkflow(.replies) }
        } chart: {
            WeekBars(front: week.days.map { $0.kept ? Double($0.owed) : nil }, behind: [],
                     days: week.days.map(\.day), tint: Tone.workflow(.replies))
        }
    }

    private var taken: some View {
        let words = WeekText.taken(Int(week.taken), of: Int(week.takenOf))
        let drafts = WeekText.drafts(Int(week.asWritten), of: Int(week.drafts))
        return WeekTile(title: "Suggestions taken", figure: words.figure,
                        detail: [words.base, drafts].compactMap { $0 }.joined(separator: "\n"),
                        help: "Show the decisions this counts: what Kaluta suggested and what you chose") {
            showsDecided = true
        } chart: {
            WeekShare(part: Int(week.taken), whole: Int(week.takenOf), tint: Tone.workflow(.teach))
        }
        .popover(isPresented: $showsDecided, arrowEdge: .bottom) {
            // The list reads its own rows: rows handed in from this view's
            // state arrive empty, because nothing else here reads them.
            WeekDecidedList { [core = model.core] in (try? await core?.weekDecided()) ?? [] }
        }
    }
}

/// One figure of the week: what it is, the number, a line of words, and a
/// small chart. The whole tile opens the list it counts (ADR 0029 line 5).
private struct WeekTile<Chart: View>: View {
    let title: String
    let figure: String
    let detail: String
    /// What the chart's quieter marks are, when it has any.
    var legend: String?
    let help: String
    let open: () -> Void
    @ViewBuilder let chart: Chart

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: Space.s) {
                Text(title).font(TypeRole.workflowContext).foregroundStyle(.secondary)
                Text(figure).font(TypeRole.workflowWeekFigure).lineLimit(1)
                Text(detail).font(TypeRole.workflowKey).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Space.s)
                if let legend {
                    Text(legend).font(TypeRole.fine).foregroundStyle(.secondary)
                }
                chart.accessibilityHidden(true)
            }
            .padding(Space.xxl)
            .frame(maxWidth: .infinity, minHeight: Self.height, alignment: .topLeading)
            .background(Tone.workflowSurface, in: RoundedRectangle(cornerRadius: Radius.panel))
            .contentShape(RoundedRectangle(cornerRadius: Radius.panel))
        }
        .buttonStyle(.plain)
        .hoverHelp(help)
        .accessibilityLabel("\(title): \(figure). \(detail.replacingOccurrences(of: "\n", with: ". "))")
        .accessibilityHint(help)
    }

    static var height: CGFloat { 204 }
}

/// Seven bars, a day each, the oldest first, with the day's initial
/// under it. `behind` is drawn quieter behind `front` on the same scale.
/// A day with no figure (the app was not opened) has no bar.
private struct WeekBars: View {
    let front: [Double?]
    let behind: [Double?]
    let days: [String]
    let tint: Color

    var body: some View {
        let top = max((front + behind).compactMap { $0 }.max() ?? 0, 1)
        HStack(alignment: .bottom, spacing: Space.s) {
            ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                VStack(spacing: Space.xs) {
                    ZStack(alignment: .bottom) {
                        Color.clear
                        if index < behind.count, let value = behind[index] {
                            bar(value / top).fill(tint.opacity(Self.behindOpacity))
                        }
                        if let value = front[index] {
                            bar(value / top).fill(tint)
                        } else {
                            // Not opened: a mark on the floor, not a zero.
                            Capsule().fill(.quaternary).frame(width: Space.s, height: Space.hair)
                        }
                    }
                    .frame(height: Self.height)
                    Text(WeekText.initial(day)).font(TypeRole.fine).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func bar(_ share: Double) -> some Shape {
        WeekBar(share: max(0, min(1, share)))
    }

    static var height: CGFloat { 48 }
    static var behindOpacity: Double { 0.28 }
}

/// A bar that fills `share` of its frame's height from the floor, never
/// less than a hairline so a zero day still shows it was a day.
private struct WeekBar: Shape {
    let share: Double

    func path(in rect: CGRect) -> Path {
        let height = max(Space.hair, rect.height * share)
        let bar = CGRect(x: rect.minX, y: rect.maxY - height, width: rect.width, height: height)
        return Path(roundedRect: bar, cornerRadius: min(Space.xs, height / 2))
    }
}

/// A share of a whole as one bar: counts, not a dial.
private struct WeekShare: View {
    let part: Int
    let whole: Int
    let tint: Color

    var body: some View {
        VStack(spacing: Space.xs) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(tint.opacity(WeekBars.behindOpacity))
                    if whole > 0 {
                        Capsule().fill(tint).frame(width: geo.size.width * Double(part) / Double(whole))
                    }
                }
            }
            .frame(height: Space.m)
            HStack {
                Text("\(part) taken").font(TypeRole.fine).foregroundStyle(.secondary)
                Spacer(minLength: Space.s)
                Text("\(max(0, whole - part)) changed").font(TypeRole.fine).foregroundStyle(.secondary)
            }
        }
    }
}

/// The days behind *Minutes of mail*: what each took and what Kaluta
/// said it would, so the estimate can be checked.
private struct WeekDaysList: View {
    let days: [DayFigure]

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: Space.xl, verticalSpacing: Space.s) {
            GridRow {
                Text("Day")
                Text("It took").gridColumnAlignment(.trailing)
                Text("Kaluta said").gridColumnAlignment(.trailing)
            }
            .font(TypeRole.groupLabel)
            .foregroundStyle(.secondary)
            ForEach(days.reversed(), id: \.day) { day in
                GridRow {
                    Text(WeekText.long(day.day))
                    if day.kept {
                        Text("\(WeekText.minutes(Int(day.spentSecs))) min")
                        Text("\(WeekText.minutes(Int(day.estimateSecs))) min").foregroundStyle(.secondary)
                    } else {
                        Text("Not opened").foregroundStyle(.secondary).gridCellColumns(2)
                    }
                }
                .font(TypeRole.numeric)
            }
        }
        .padding(Space.xl)
    }
}

/// The decisions behind *Kaluta's suggestion taken*, newest first.
private struct WeekDecidedList: View {
    let load: () async -> [SuggestionDecided]
    /// Nil until read.
    @State private var decided: [SuggestionDecided]?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Space.m) {
                if decided?.isEmpty == true {
                    Text("No decisions in the last seven days").font(TypeRole.body).foregroundStyle(.secondary)
                }
                ForEach(decided ?? [], id: \.threadId) { d in
                    VStack(alignment: .leading, spacing: Space.hair) {
                        Text(d.subject.isEmpty ? "(no subject)" : d.subject).font(TypeRole.body).lineLimit(1)
                        Text(Self.line(d)).font(TypeRole.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            .padding(Space.xl)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: Self.width, height: Self.height)
        .task { decided = await load() }
    }

    /// "taylor@example.com · Kaluta said archive, and you did".
    static func line(_ d: SuggestionDecided) -> String {
        let said = WeekText.decision(d.suggested)
        return d.suggested == d.decided
            ? "\(d.sender) · Kaluta said \(said), and you did"
            : "\(d.sender) · Kaluta said \(said); you chose to \(WeekText.decision(d.decided))"
    }

    static var width: CGFloat { 420 }
    static var height: CGFloat { 360 }
}
