import Foundation

/// Campaigns (ADR 0027, spec §14.17): each is a place in the sidebar; its
/// page lists the people by state, and a person opens their conversation
/// in the list's place. A campaign is made from a search of Sent.
extension AppModel {
    /// A campaign's place in the sidebar: the prefix and the campaign's id.
    static let campaignMailboxPrefix = "@campaign:"

    static func campaignMailboxID(_ id: Int64) -> String { campaignMailboxPrefix + String(id) }

    static func campaignID(mailbox id: String?) -> Int64? {
        guard let id, id.hasPrefix(campaignMailboxPrefix) else { return nil }
        return Int64(id.dropFirst(campaignMailboxPrefix.count))
    }

    /// The campaign whose page the column shows (and not search results).
    var openCampaignID: Int64? {
        threads.searchQuery == nil ? Self.campaignID(mailbox: selectedMailboxID) : nil
    }

    var isCampaign: Bool { openCampaignID != nil }

    /// Choose a person: the reader shows their conversation.
    func selectCampaignPerson(_ email: String?) {
        campaigns.selection = email
        selectedThreadIDs = []
        selectedThreadID = email.flatMap { email in campaigns.page?.people.first { $0.email == email } }?.threadId
    }

    func campaignsChanged() async {
        await campaigns.load()
        if let id = openCampaignID { await campaigns.loadPage(id) }
    }

    /// Call a campaign something else. Returns what went wrong, if anything.
    func renameCampaign(_ id: Int64, to name: String) async -> String? {
        guard let core else { return "No account is open" }
        do {
            try await core.campaignRename(id, name: name)
            campaigns.renaming = nil
            await campaignsChanged()
            return nil
        } catch {
            return error.message
        }
    }

    /// End a campaign, or set it running again; its people keep their states.
    func setCampaign(_ id: Int64, running: Bool) async {
        guard let core, let accountID = openAccountID else { return }
        do {
            try await core.campaignSetRunning(id, running: running)
        } catch {
            undo.show(error.message, accountID: accountID, offersUndo: false)
        }
        await campaignsChanged()
    }

    /// Remove a campaign from Kaluta, once the user has said so; its page,
    /// if it was the one open, gives way to Today.
    func removeCampaign(_ id: Int64) async {
        guard let core, let accountID = openAccountID else { return }
        campaigns.removing = nil
        do {
            try await core.campaignRemove(id)
        } catch {
            undo.show(error.message, accountID: accountID, offersUndo: false)
            return
        }
        if Self.campaignID(mailbox: selectedMailboxID) == id {
            campaigns.closePage()
            chooseMailbox("INBOX")
            showStart()
        }
        await campaigns.load()
    }

    /// Whether a search is of sent mail: it has `in:sent`, not negated.
    nonisolated static func searchesSent(_ query: String) -> Bool {
        query.lowercased()
            .split(whereSeparator: { $0.isWhitespace || $0 == "(" || $0 == ")" })
            .contains { $0 == "in:sent" }
    }

    /// Why *Make a Campaign from These* cannot run now; nil when it can.
    var campaignUnavailable: String? {
        guard isMailPage, let query = threads.searchQuery else { return "Search your sent mail first: in:sent and what you wrote" }
        if !Self.searchesSent(query) { return "Add in:sent to the search: a campaign is made of what you sent" }
        if threads.rows.isEmpty { return "The search found nothing" }
        return nil
    }

    /// Ask what to call the campaign the search would make.
    func nameCampaign() {
        guard campaignUnavailable == nil, let query = threads.searchQuery else { return }
        campaigns.naming = .init(query: query, found: threads.rows.count, more: threads.hasMore)
    }

    /// Make the campaign and show its page. Returns what went wrong, if anything.
    func makeCampaign(named name: String, from query: String) async -> String? {
        guard let core else { return "No account is open" }
        do {
            let made = try await core.campaignAdopt(name: name, query: query)
            campaigns.naming = nil
            await campaigns.load()
            chooseMailbox(Self.campaignMailboxID(made.campaign.id))
            return nil
        } catch {
            return error.message
        }
    }
}
