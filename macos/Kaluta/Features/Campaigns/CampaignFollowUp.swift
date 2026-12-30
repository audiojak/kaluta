import Foundation

/// A campaign's follow-up (ADR 0027 lines 1, 2, 4 and 5; spec §14.17): to
/// the people with no answer yet, reviewed before anyone is queued. The
/// review has three parts, in order: the text, five whole drafts, then
/// each person's part with the queueing at its foot.
enum CampaignFollowUpStage: Int, CaseIterable {
    case text, drafts, parts

    var title: String {
        switch self {
        case .text: "The text"
        case .drafts: "Whole drafts"
        case .parts: "Each person's part"
        }
    }

    /// Where a review is taken up: at the first part still to do.
    static func start(for followUp: CampaignFollowUp) -> CampaignFollowUpStage {
        if !followUp.approved { return .text }
        return followUp.read < followUp.mustRead ? .drafts : .parts
    }
}

extension CampaignFollowUp: @retroactive Identifiable {}

extension CampaignFollowUp {
    /// The people it would go to.
    var going: [CampaignFollowUpPerson] { people.filter { !$0.leftOut } }

    /// The next whole draft to read, while more must be read.
    var nextToRead: CampaignFollowUpPerson? {
        read < mustRead ? going.first { !$0.read } : nil
    }

    var ordinal: String { step == 1 ? "First" : "Second" }

    /// "Follow up with 5 people".
    var title: String {
        let n = going.count
        return n == 1 ? "Follow up with 1 person" : "Follow up with \(n.formatted()) people"
    }
}

extension CampaignsStore {
    /// The page's button for a follow-up that is due.
    nonisolated static func followUpTitle(_ due: CampaignFollowUpDue) -> String {
        due.people == 1 ? "Follow Up with 1 Person…" : "Follow Up with \(due.people.formatted()) People…"
    }

    /// Under it: why these people, and what the button does not do.
    nonisolated static func followUpReason(_ due: CampaignFollowUpDue) -> String {
        let who = due.people == 1 ? "1 person has" : "\(due.people.formatted()) people have"
        let which = due.step == 1 ? "first" : "second"
        return "\(who) not answered in \(due.days.formatted()) days. This is the \(which) of at most two follow-ups, and you review it before anyone is written to."
    }

    /// How the latest queued follow-up stands, each count with what it is.
    nonisolated static func followUpProgress(_ p: CampaignFollowUpProgress) -> String {
        let which = "\(p.step == 1 ? "First" : "Second") follow-up: "
        var parts: [String] = []
        if p.sent > 0 { parts.append("\(p.sent.formatted()) sent") }
        if p.waiting > 0 { parts.append("\(p.waiting.formatted()) queued" + (p.sent == 0 ? ", none sent yet" : "")) }
        if p.answered > 0 { parts.append("\(p.answered.formatted()) left out because they answered") }
        if p.stopped > 0 { parts.append("\(p.stopped.formatted()) left out because they asked to stop") }
        if p.unchecked > 0 { parts.append("\(p.unchecked.formatted()) not sent because Kaluta could not check for an answer") }
        return which + (parts.isEmpty ? "nobody was written to" : parts.joined(separator: " · "))
    }

    /// What queueing did, said once on the page.
    nonisolated static func followUpQueued(_ done: CampaignFollowUpQueued) -> String {
        var line = (done.queued == 1 ? "Queued for 1 person." : "Queued for \(done.queued.formatted()) people.")
            + " They are not held for Undo Send: Undo (⌘Z) stops those not yet sent."
        if done.answered > 0 {
            line += done.answered == 1 ? " 1 answered while you were reviewing and was left out."
                : " \(done.answered.formatted()) answered while you were reviewing and were left out."
        }
        return line
    }
}

extension AppModel {
    /// Why *Follow Up on This Campaign* cannot run now; nil when it can.
    var campaignFollowUpUnavailable: String? {
        guard isCampaign, let page = campaigns.page else { return "Open a campaign first" }
        if !page.campaign.running { return "This campaign has ended" }
        if page.followUpOpen || page.followUpDue != nil { return nil }
        return "Nobody is due a follow-up: it waits five days without an answer, and there are at most two"
    }

    /// Start reviewing the follow-up that is due, or go on with the one
    /// under review. Nobody is queued or written to.
    func beginCampaignFollowUp() async {
        guard campaignFollowUpUnavailable == nil, let core, let id = campaigns.page?.campaign.id else { return }
        do {
            campaigns.followUpNote = nil
            campaigns.followUp = try await core.campaignFollowUpBegin(id)
        } catch {
            campaigns.followUpNote = error.message
        }
    }

    /// Change the follow-up under review and show it as it now stands.
    /// Returns what went wrong, if anything.
    @discardableResult
    func changeCampaignFollowUp(
        _ change: (CoreClient, Int64) async throws(CoreClientError) -> CampaignFollowUp
    ) async -> String? {
        guard let core, let id = campaigns.followUp?.id else { return nil }
        do {
            let changed = try await change(core, id)
            // Closed meanwhile: it stays closed.
            if campaigns.followUp?.id == id { campaigns.followUp = changed }
            return nil
        } catch {
            return error.message
        }
    }

    /// Queue the reviewed follow-up. The core refuses it until the review
    /// is complete, and says what is missing.
    func queueCampaignFollowUp() async -> String? {
        guard let core, let id = campaigns.followUp?.id else { return nil }
        do {
            let done = try await core.campaignFollowUpQueue(id)
            campaigns.followUp = nil
            campaigns.followUpNote = CampaignsStore.followUpQueued(done)
            await campaignsChanged()
            // Paced sends are not held for Undo Send; Undo stops what has
            // not gone (ADR 0006 line 6). Queueing again needs a new review.
            if done.queued > 0, let accountID = openAccountID {
                undo.record(accountID: accountID, actionName: "Queue Follow-Up", noticeText: "Queued", showNotice: false,
                            undo: { [weak self] in await self?.stopCampaignQueue() },
                            redo: { [weak self] in
                                self?.campaigns.followUpNote = "A stopped follow-up is reviewed again before it is queued."
                            })
            }
            await runCampaignQueue()
            return nil
        } catch {
            return error.message
        }
    }

    /// Drop the follow-up under review. Nobody was queued.
    func discardCampaignFollowUp() async {
        guard let core, let id = campaigns.followUp?.id else { return }
        try? await core.campaignFollowUpDiscard(id)
        campaigns.followUp = nil
        await campaignsChanged()
    }

    /// For pictures of the review (`-KalutaSnapshotFollowUp text|drafts|parts`,
    /// the demo only): open it at that part.
    func snapshotCampaignFollowUp(stage: String) async {
        await beginCampaignFollowUp()
        guard stage != "text" else { return }
        await changeCampaignFollowUp { core, id throws(CoreClientError) in try await core.campaignFollowUpApprove(id) }
        guard stage == "parts", let people = campaigns.followUp?.going else { return }
        for person in people.prefix(Int(campaigns.followUp?.mustRead ?? 0)) {
            await changeCampaignFollowUp { core, id throws(CoreClientError) in
                try await core.campaignFollowUpRead(id, email: person.email)
            }
        }
    }

    /// Close the review: it is kept, and gone on with from the page.
    func closeCampaignFollowUp() {
        campaigns.followUp = nil
        Task { await campaignsChanged() }
    }
}
