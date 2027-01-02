import OSLog
import SwiftUI

private let campaignLog = Logger(subsystem: "org.kaluta.Kaluta", category: "campaigns")

/// The campaigns' round (ADR 0027 line 11, spec §14.17, step C5): the
/// day's replies to the running campaigns, one at a time from a set fixed
/// on entry. It is a workflow (§14.13): each reply is answered on its own
/// editable screen, and the keys Y, Q, D and X say where the reply puts
/// its person.
extension AppModel {
    /// A state the user gives a person in the round, and its key.
    struct CampaignMark: Equatable {
        let state: String
        let command: WorkflowCommand
        /// On its control.
        let title: String
    }

    nonisolated static let campaignMarks: [CampaignMark] = [
        .init(state: "agreed", command: .markAgreed, title: "Agreed"),
        .init(state: "question", command: .markQuestion, title: "A question owed"),
        .init(state: "declined", command: .markDeclined, title: "Declined"),
        .init(state: "asked_to_stop", command: .markStop, title: "Asked to stop"),
    ]

    /// Replies owed across the running campaigns: the round's next set.
    var campaignRepliesOwed: Int { campaigns.list.filter(\.running).reduce(0) { $0 + Int($1.toAnswer) } }

    /// Why the round cannot start now; nil when it can.
    var campaignRoundUnavailable: String? {
        if campaigns.list.isEmpty { return "There is no campaign yet" }
        return campaignRepliesOwed == 0 ? "No campaign has a reply to answer" : nil
    }

    /// Start the round: the whole window, until its end or Esc.
    func beginCampaignRound() async {
        guard campaignRoundUnavailable == nil else { return }
        await beginWorkflow(.campaign)
    }

    /// A state's key was pressed for the reply on screen: it is given, or
    /// with the same key again taken back. Asked to stop is confirmed first.
    func chooseCampaignMark(_ state: String, threadID: String, session: WorkflowSession) async {
        guard let reply = session.campaignReplies[threadID] else { return }
        let given = reply.byUser && reply.state == state
        if state == "asked_to_stop", !given {
            session.confirmingStop = threadID
            return
        }
        await markCampaignReply(threadID, state: given ? nil : state, session: session)
    }

    /// Give the reply's person a state (`nil`: hand it back to follow the mail).
    func markCampaignReply(_ threadID: String, state: String?, session: WorkflowSession) async {
        guard let core, let reply = session.campaignReplies[threadID] else { return }
        do {
            try await core.campaignSetState(reply.campaignId, email: reply.email, state: state)
            session.campaignReplies[threadID] = try await core.campaignReply(threadID)
        } catch {
            // The card still shows the state as it is.
            campaignLog.error("campaign state: \(error.message, privacy: .public)")
        }
    }

    /// E in the round: the reply needs no answer. Its conversation leaves
    /// the Inbox and its person is owed nothing until they write again.
    func campaignNeedsNoAnswer(_ item: WorkflowItem, session: WorkflowSession) async {
        guard let core, let id = threadID(of: item) else { return }
        let token = try? await core.archive([id])
        await decide(item, "done", session: session, notice: "No answer needed",
                     undoMail: { if let token { _ = try? await core.undo(token) } },
                     redoMail: { if let token { _ = try? await core.redo(token) } })
    }

    /// The end of the round, a line a campaign it touched: "Design
    /// partners: 3 of 10 agreed · 5 still to hear from".
    func campaignRoundLines(_ session: WorkflowSession) -> [String] {
        let touched = Set(session.campaignReplies.values.map(\.campaignId))
        return campaigns.list.filter { touched.contains($0.id) }.map { Self.campaignRoundLine($0, alone: touched.count == 1) }
    }

    nonisolated static func campaignRoundLine(_ campaign: Campaign, alone: Bool) -> String {
        let agreed = CampaignsStore.count(campaign, ["agreed"])
        let silent = CampaignsStore.count(campaign, ["no_answer"])
        var parts: [String] = []
        if let aim = campaign.aimCount {
            parts.append("\(agreed.formatted()) of \(aim.formatted()) agreed")
        } else if agreed > 0 {
            parts.append("\(agreed.formatted()) agreed")
        }
        if campaign.toAnswer > 0 { parts.append("\(campaign.toAnswer.formatted()) still to answer") }
        parts.append(silent == 0 ? "everyone has answered" : "\(silent.formatted()) still to hear from")
        let line = parts.joined(separator: " · ")
        return alone ? line.prefix(1).uppercased() + line.dropFirst() : "\(campaign.name): \(line)"
    }
}

/// On a round's card, above the email: the campaign and the person, the
/// state the reply leaves them in, and the keys that say otherwise.
struct CampaignReplyLine: View {
    @Environment(AppModel.self) private var model
    let session: WorkflowSession
    let threadID: String
    let reply: CampaignReply

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(spacing: Space.m) {
                Text(reply.campaign)
                    .font(TypeRole.workflowKey).fontWeight(.semibold)
                    .padding(.horizontal, Space.m).padding(.vertical, Space.hair)
                    .background(Tone.workflow(session.kind).opacity(0.14), in: Capsule())
                Text(Self.standing(reply))
                    .font(TypeRole.workflowContext)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            if let reading = Self.reading(reply), session.confirmingStop != threadID {
                Text(reading)
                    .font(TypeRole.workflowContext)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if session.confirmingStop == threadID {
                Text("No campaign will write to \(reply.name) again. You can take this back on the campaign's page.")
                    .font(TypeRole.workflowContext)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(spacing: Space.s) {
                    ForEach(AppModel.campaignMarks, id: \.state) { mark in
                        WorkflowButton(title: mark.title, key: mark.command.keyLabel,
                                       style: reply.byUser && reply.state == mark.state ? .primary : .plain,
                                       kind: session.kind, suggested: !reply.byUser && reply.proposed == mark.state,
                                       compact: true) {
                            Task { await model.performWorkflow(mark.command) }
                        }
                        .hoverHelp(Self.help(mark, reply: reply))
                    }
                }
            }
        }
    }

    /// "Ines Bergstrom · to answer", "· agreed, as you said", or, for a
    /// state Kaluta read from the reply, "· agreed, as Kaluta reads it".
    static func standing(_ reply: CampaignReply) -> String {
        let state = CampaignsStore.title(reply.state).lowercased()
        let whose = reply.byUser ? ", as you said" : reply.proposed == reply.state ? ", as Kaluta reads it" : ""
        return "\(reply.name) · \(state)\(whose)"
    }

    /// What Kaluta read the reply as, and the key that says so or
    /// otherwise; nil when it has not read it or the user has said.
    /// Asked to stop is never set by a reading: the line asks.
    static func reading(_ reply: CampaignReply) -> String? {
        guard !reply.byUser, let proposed = reply.proposed,
              let mark = AppModel.campaignMarks.first(where: { $0.state == proposed }) else { return nil }
        let why = reply.reason.isEmpty ? "" : " \(reply.reason)"
        let key = mark.command.keyLabel ?? ""
        if proposed == "asked_to_stop" {
            return "Kaluta reads this as asking you to stop.\(why) \(key) confirms it; nothing is set until you do."
        }
        return "Kaluta’s reading.\(why) \(key) makes it yours; another key says otherwise."
    }

    static func help(_ mark: AppModel.CampaignMark, reply: CampaignReply) -> String {
        let key = mark.command.keyLabel ?? ""
        if reply.byUser, reply.state == mark.state {
            return "Take “\(mark.title.lowercased())” back: the state follows the mail again (\(key))"
        }
        if reply.proposed == mark.state {
            return "Kaluta reads the reply as “\(mark.title.lowercased())”: confirm it for \(reply.name) (\(key))"
        }
        return "Put \(reply.name) in “\(mark.title.lowercased())” (\(key))"
    }
}
