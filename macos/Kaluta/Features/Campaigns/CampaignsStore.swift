import Foundation
import Observation

/// Campaigns as the app shows them (ADR 0027, spec §14.17): the account's
/// campaigns for the sidebar, and the open campaign's page. Each read
/// brings the people's states up to date with the mail.
@MainActor
@Observable
final class CampaignsStore {
    /// *Make a campaign from these*: the search to adopt, waiting on a name.
    struct Naming: Identifiable, Equatable {
        let id = UUID()
        let query: String
        /// Conversations the list has loaded, and whether there are more.
        let found: Int
        let more: Bool
    }

    /// A campaign a sheet or a question is about (rename, remove).
    struct Chosen: Identifiable, Equatable {
        let campaign: Campaign
        var id: Int64 { campaign.id }
    }

    private(set) var list: [Campaign] = []
    /// The open campaign and its people, by state.
    private(set) var page: CampaignPage?
    private(set) var error: String?
    /// The chosen person, by address.
    var selection: String?
    var naming: Naming?
    /// The part a review opens at, when not the first still to do (pictures).
    var openAt: CampaignFollowUpStage?
    /// The list the page opens at, when it was reached from a figure on Today.
    var showState: String?
    /// *Rename…*: the campaign whose new name is being asked for.
    var renaming: Chosen?
    /// *Remove from Kaluta…*: the campaign the question is about.
    var removing: Chosen?
    /// *New Campaign*: its name and aim are being asked for.
    var starting = false
    /// What the last adding of people did, while the first message's
    /// review is open: how many, and who was left out and why.
    var added: CampaignPeopleAdded?
    /// The follow-up under review, while its sheet is open.
    var followUp: CampaignFollowUp?
    /// What the last follow-up action did or why it could not, said on the page.
    var followUpNote: String?
    /// How the account's queue stands (spec §14.17, step C7).
    var queue: CampaignQueueStatus?
    /// The wait for the queue's next turn.
    @ObservationIgnored var queueWait: Task<Void, Never>?

    @ObservationIgnored private let core: CoreClient?
    @ObservationIgnored private let reads = SerialReads()

    init(core: CoreClient?) {
        self.core = core
    }

    func load() async {
        await reads.run { [weak self] in
            guard let self, let core = self.core else { return }
            if let list = try? await core.campaigns() { self.list = list }
        }
    }

    /// Read a campaign's page; the one shown stays until the new one is read.
    func loadPage(_ id: Int64) async {
        await reads.run { [weak self] in await self?.readPage(id) }
    }

    private func readPage(_ id: Int64) async {
        guard let core else { return }
        do {
            let page = try await core.campaign(id)
            self.page = page
            error = nil
            if let selection, !page.people.contains(where: { $0.email == selection }) { self.selection = nil }
        } catch {
            page = nil
            self.error = error.message
        }
    }

    func closePage() {
        page = nil
        selection = nil
        error = nil
    }

    /// Nothing of the last account's is shown in this one.
    func reset() {
        list = []
        naming = nil
        renaming = nil
        removing = nil
        starting = false
        showState = nil
        added = nil
        followUp = nil
        followUpNote = nil
        closePage()
    }

    /// The people in one state, as a section of the page.
    struct StateSection: Identifiable {
        let state: String
        let people: [CampaignPerson]
        var id: String { state }
    }

    /// The page's sections: the states in the core's order, each with its people.
    nonisolated static func sections(_ page: CampaignPage) -> [StateSection] {
        page.campaign.counts.map { count in
            StateSection(state: count.state, people: page.people.filter { $0.state == count.state })
        }
    }

    /// A state's name on the page.
    nonisolated static func title(_ state: String) -> String {
        switch state {
        case "to_answer": "To answer"
        case "question": "A question owed"
        case "no_answer": "No answer yet"
        case "away": "Away"
        case "bounced": "Bounced"
        case "answered": "Answered"
        case "agreed": "Agreed"
        case "declined": "Declined"
        case "asked_to_stop": "Asked to stop"
        case "left_out": "Left out"
        case "not_sent": "Not sent"
        case "queued": "Queued"
        case "delayed": "Delayed"
        default: state
        }
    }

    /// What removing a campaign takes and what it leaves, said before it is done.
    nonisolated static func removeMessage(_ campaign: Campaign) -> String {
        let people = campaign.people == 1 ? "its 1 person and their state" : "its \(campaign.people.formatted()) people and their states"
        return "Kaluta forgets the campaign: \(people), its follow-ups, and anything queued and not yet sent. "
            + "Your mail stays, with its label, and anyone who asked to stop is still left alone. This cannot be undone."
    }

    /// How many are in any of these states.
    nonisolated static func count(_ campaign: Campaign, _ states: Set<String>) -> Int {
        campaign.counts.filter { states.contains($0.state) }.reduce(0) { $0 + Int($1.count) }
    }

    /// States that mean the person wrote back.
    nonisolated static let answered: Set<String> = ["to_answer", "question", "answered", "agreed", "declined", "asked_to_stop"]

    /// Under the page's title: "14 people · 4 to answer".
    nonisolated static func subtitle(_ campaign: Campaign) -> String {
        var parts = [campaign.people == 1 ? "1 person" : "\(campaign.people.formatted()) people"]
        let owed = Int(campaign.toAnswer)
        if owed > 0 { parts.append("\(owed.formatted()) to answer") }
        if !campaign.running { parts.append("Ended") }
        return parts.joined(separator: " · ")
    }
}
