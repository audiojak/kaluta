import Foundation
import SwiftUI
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
                 counts: counts.map { CampaignCount(state: $0.0, count: $0.1) },
                 toAnswer: counts.first { $0.0 == "to_answer" }?.1 ?? 0)
    }

    private func person(_ email: String, _ state: String) -> CampaignPerson {
        CampaignPerson(email: email, name: email, threadId: "t-\(email)", state: state, byUser: false, sentAt: 0,
                       stateAt: 0, lastSaid: "", note: "", owed: state == "to_answer")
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

    @Test func theRoundHasAKeyForEachStateAndItsOwnWords() {
        // Y, Q, D and X, each one key, none shared with another command.
        let marks = AppModel.campaignMarks
        #expect(marks.map(\.state) == ["agreed", "question", "declined", "asked_to_stop"])
        #expect(marks.compactMap(\.command.keyLabel) == ["Y", "Q", "D", "X"])
        for mark in marks {
            let key = mark.command.keyLabel ?? ""
            #expect(WorkflowCommand.command(key: KeyEquivalent(Character(key.lowercased())), characters: key.lowercased(),
                                            modifiers: []) == mark.command)
            #expect(WorkflowCommand.allCases.filter { $0.keyLabel == key }.count == 1, "\(key) means one thing")
        }
        #expect(WorkflowCommand.done.title(in: .campaign) == "No answer needed")
        #expect(WorkflowCommand.later.title(in: .campaign) == "Tomorrow")
        #expect(WorkflowKind.campaign.backTitle == "Campaign" && !WorkflowKind.campaign.isJob)
        #expect(!WorkflowKind.all.contains(.campaign), "started from a campaign's page, not a card on Today")

        let reply = CampaignReply(campaignId: 1, campaign: "Design partners", aim: "", email: "ines@example.org",
                                  name: "Ines Bergstrom", state: "to_answer", byUser: false)
        #expect(CampaignReplyLine.standing(reply) == "Ines Bergstrom · to answer")
        var agreed = reply
        agreed.state = "agreed"
        agreed.byUser = true
        #expect(CampaignReplyLine.standing(agreed) == "Ines Bergstrom · agreed, as you said")
        #expect(CampaignReplyLine.help(marks[0], reply: agreed).hasPrefix("Take “agreed” back"))
        #expect(CampaignReplyLine.help(marks[2], reply: agreed) == "Put Ines Bergstrom in “declined” (D)")
    }

    @Test func theRoundEndsWithWhereTheCampaignStands() {
        var c = campaign([("to_answer", 1), ("no_answer", 5), ("agreed", 3), ("answered", 2)])
        c.aimCount = 10
        #expect(AppModel.campaignRoundLine(c, alone: true) == "3 of 10 agreed · 1 still to answer · 5 still to hear from")
        c.toAnswer = 0
        #expect(AppModel.campaignRoundLine(c, alone: false) == "Design partners: 3 of 10 agreed · 5 still to hear from")
        let done = campaign([("agreed", 2)])
        #expect(AppModel.campaignRoundLine(done, alone: true) == "2 agreed · everyone has answered")
    }
}
