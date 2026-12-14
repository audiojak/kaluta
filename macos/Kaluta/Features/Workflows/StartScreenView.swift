import SwiftUI

/// The start screen, the *Dashboard* (spec §14.13): the day in one line, the
/// next workflow as a large card (Return), the others on 1–8, Done today,
/// and the mail view on Esc or M.
struct StartScreenView: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focused: Bool

    var body: some View {
        let overview = model.workflowOverview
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
                if let overview, let next = overview.next,
                   let summary = overview.workflows.first(where: { $0.kind == next }) {
                    NextWorkflowCard(summary: summary) { start(next) }
                } else if overview != nil {
                    Text("Nothing is waiting. New mail will be here for triage.")
                        .font(TypeRole.workflowContent)
                        .foregroundStyle(.secondary)
                }
                if let overview {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: Self.cardMinimum), spacing: Space.xl),
                                             count: 3),
                              alignment: .leading, spacing: Space.xl) {
                        ForEach(overview.workflows.filter { $0.kind != overview.next }, id: \.kind) { summary in
                            WorkflowCard(summary: summary) { start(summary.kind) }
                        }
                    }
                    if let tidy = model.inboxTidy, !tidy.suggestions.isEmpty {
                        InboxTidyCard(tidy: tidy)
                    }
                    footer(overview)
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
        }
        .onKeyPress(phases: .down) { press in
            guard press.modifiers.isDisjoint(with: [.command, .control, .option]) else { return .ignored }
            if press.key.isReturn, let next = overview?.next {
                start(next)
                return .handled
            }
            if press.key == .escape {
                // One window: Esc closes what was opened and never moves
                // between places (ADR 0028 line 4).
                guard !model.oneWindow else { return .ignored }
                model.showMail()
                return .handled
            }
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
            Text(Date.now, format: .dateTime.weekday(.wide).day().month(.wide).hour().minute())
                .font(TypeRole.workflowContext)
                .foregroundStyle(.secondary)
            Text(Self.headline(overview))
                .font(TypeRole.workflowHeadline)
            if let brief = model.meetingBriefs.first {
                MeetingBriefLine(brief: brief)
            }
            if let catchUp = model.catchUp, let line = Self.catchUpLine(catchUp) {
                Button { start(.triage) } label: {
                    Text(line).font(TypeRole.workflowContent)
                }
                .buttonStyle(.link)
                .hoverHelp("Start Triage with what came in")
            }
            if let next = overview?.next {
                Text(next == .triage ? "Start with what's new: answer what takes 30 seconds, make tasks of the rest."
                                     : "Start with \(next.title.lowercased()).")
                    .font(TypeRole.workflowContent)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func footer(_ overview: WorkflowOverview) -> some View {
        HStack(spacing: Space.l) {
            Text(Self.doneToday(overview)).foregroundStyle(.secondary)
            // Changes that have not reached Gmail (spec §7.4, the queue):
            // the sidebar is not on screen here.
            QueueStatusFooter().fixedSize()
            Spacer(minLength: Space.l)
            Text("Return starts · 1–\(overview.workflows.count) chooses").foregroundStyle(.secondary)
            Button("Open Mail", systemImage: "tray") { model.showMail() }
                .buttonStyle(.link)
                .hoverHelp("Open the mailboxes (Esc or M)")
        }
        .font(TypeRole.workflowContext)
    }

    static func headline(_ overview: WorkflowOverview?) -> String {
        guard let overview else { return "Dashboard" }
        let minutes = (Int(overview.estimateSecs) + 30) / 60
        if overview.next == nil { return "You're all caught up." }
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
        return "Done today: \(sets) set\(sets == 1 ? "" : "s") · \(decided) decided"
    }

    static let width: CGFloat = 1040
    static let cardMinimum: CGFloat = 220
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
                HStack(spacing: Space.m) {
                    Circle().fill(Tone.workflow(summary.kind)).frame(width: Space.l, height: Space.l)
                    Text(summary.kind.title).font(TypeRole.workflowHeading)
                    Spacer(minLength: 0)
                    Keycap(key: "\(summary.kind.number)")
                }
                Text(Self.detail(summary)).font(TypeRole.workflowContext).foregroundStyle(.primary)
                Text(Self.estimate(summary)).font(TypeRole.workflowKey).foregroundStyle(.secondary)
            }
            .padding(Space.xxl)
            .frame(maxWidth: .infinity, minHeight: Self.height, alignment: .topLeading)
            .background {
                RoundedRectangle(cornerRadius: Radius.panel).fill(Tone.workflowSurface).workflowMorph(summary.kind)
            }
            .opacity(empty ? 0.6 : 1)
            .contentShape(RoundedRectangle(cornerRadius: Radius.panel))
        }
        .buttonStyle(.plain)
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
