import Foundation
import Testing
@testable import Kaluta

/// Campaigns (ADR 0027, spec §14.17), step C4: made from a search of
/// Sent, and a page of people by state.
@MainActor
struct CampaignTests {
    @Test func aSearchIsOfSentOnlyWhenItSaysSo() {
        #expect(AppModel.searchesSent("in:sent design partner"))
        #expect(AppModel.searchesSent("(subject:partner IN:Sent) is:unread"))
        #expect(!AppModel.searchesSent("design partner"))
        #expect(!AppModel.searchesSent("-in:sent partner"), "a search that leaves Sent out")
        #expect(!AppModel.searchesSent("in:sentiment"))
    }

    @Test func aCampaignIsAPlaceByItsID() {
        let place = AppModel.campaignMailboxID(12)
        #expect(AppModel.campaignID(mailbox: place) == 12)
        #expect(AppModel.campaignID(mailbox: "INBOX") == nil && AppModel.campaignID(mailbox: nil) == nil)
        #expect(AppModel.campaignID(mailbox: "@contacts") == nil)
    }

    private func campaign(_ counts: [(String, UInt32)], running: Bool = true) -> Campaign {
        Campaign(id: 1, name: "Design partners", aim: "", aimCount: nil, kind: "new", labelId: nil, running: running,
                 createdAt: 0, people: counts.reduce(0) { $0 + $1.1 },
                 counts: counts.map { CampaignCount(state: $0.0, count: $0.1) })
    }

    private func person(_ email: String, _ state: String) -> CampaignPerson {
        CampaignPerson(email: email, name: email, threadId: "t-\(email)", state: state, byUser: false, sentAt: 0,
                       stateAt: 0, lastSaid: "", note: "")
    }

    @Test func thePageListsPeopleByStateWithCountsAndTheirBase() {
        let c = campaign([("to_answer", 2), ("no_answer", 1), ("bounced", 1), ("agreed", 1), ("left_out", 1)])
        #expect(CampaignsStore.subtitle(c) == "6 people · 2 to answer")
        #expect(CampaignsStore.subtitle(campaign([("no_answer", 1)], running: false)) == "1 person · Ended")
        // Answered counts everyone who wrote back, whatever came of it.
        #expect(CampaignsStore.count(c, CampaignsStore.answered) == 3)
        // The base of "answered" leaves out those nothing went to.
        #expect(Int(c.people) - CampaignsStore.count(c, CampaignsStore.unsent) == 5)

        let page = CampaignPage(campaign: c, people: [
            person("a@example.com", "to_answer"), person("b@example.com", "to_answer"),
            person("c@example.com", "no_answer"), person("d@example.com", "bounced"),
            person("e@example.com", "agreed"), person("f@example.com", "left_out"),
        ])
        let sections = CampaignsStore.sections(page)
        #expect(sections.map(\.state) == ["to_answer", "no_answer", "bounced", "agreed", "left_out"])
        #expect(sections.map(\.people.count) == [2, 1, 1, 1, 1], "each person in one state")
        #expect(CampaignsStore.title("to_answer") == "To answer" && CampaignsStore.title("asked_to_stop") == "Asked to stop")
    }
}
