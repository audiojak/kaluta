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

    private func campaign(_ counts: [(String, UInt32)], running: Bool = true, aim: UInt32? = nil,
                          due: UInt32 = 0) -> Campaign {
        Campaign(id: 1, name: "Design partners", aim: "", aimCount: aim, kind: "new", labelId: nil, running: running,
                 createdAt: 0, people: counts.reduce(0) { $0 + $1.1 },
                 counts: counts.map { CampaignCount(state: $0.0, count: $0.1) },
                 toAnswer: counts.first { $0.0 == "to_answer" }?.1 ?? 0,
                 sentTo: counts.filter { $0.0 != "left_out" && $0.0 != "not_sent" }.reduce(0) { $0 + $1.1 },
                 followUpDue: due)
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
        // The base of "answered" is those written to, as the core counts them.
        #expect(c.sentTo == 5)

        let page = CampaignPage(campaign: c, people: [
            person("a@example.com", "to_answer"), person("b@example.com", "to_answer"),
            person("c@example.com", "no_answer"), person("d@example.com", "bounced"),
            person("e@example.com", "agreed"), person("f@example.com", "left_out"),
        ], followUpDue: nil, followUpOpen: false, starting: false, followUp: nil)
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
                                  name: "Ines Bergstrom", state: "to_answer", byUser: false, proposed: nil, reason: "")
        #expect(CampaignReplyLine.standing(reply) == "Ines Bergstrom · to answer")
        var agreed = reply
        agreed.state = "agreed"
        agreed.byUser = true
        #expect(CampaignReplyLine.standing(agreed) == "Ines Bergstrom · agreed, as you said")
        #expect(CampaignReplyLine.help(marks[0], reply: agreed).hasPrefix("Take “agreed” back"))
        #expect(CampaignReplyLine.help(marks[2], reply: agreed) == "Put Ines Bergstrom in “declined” (D)")
        #expect(CampaignReplyLine.reading(reply) == nil && CampaignReplyLine.reading(agreed) == nil)

        // Kaluta's reading of the reply (`oagc-kscm.11`): the state, said
        // to be Kaluta's, with why and the key that makes it the user's.
        var read = reply
        read.state = "agreed"
        read.proposed = "agreed"
        read.reason = "They say yes."
        #expect(CampaignReplyLine.standing(read) == "Ines Bergstrom · agreed, as Kaluta reads it")
        #expect(CampaignReplyLine.reading(read) == "Kaluta’s reading. They say yes. Y makes it yours; another key says otherwise.")
        #expect(CampaignReplyLine.help(marks[0], reply: read).hasPrefix("Kaluta reads the reply as “agreed”"))
        // Asked to stop is only said: the state is still the mail's.
        var stop = reply
        stop.proposed = "asked_to_stop"
        #expect(CampaignReplyLine.standing(stop) == "Ines Bergstrom · to answer")
        #expect(CampaignReplyLine.reading(stop)?.contains("nothing is set until you do") == true)
        // Once the user has said, it is theirs.
        read.byUser = true
        #expect(CampaignReplyLine.reading(read) == nil)
        #expect(CampaignReplyLine.standing(read) == "Ines Bergstrom · agreed, as you said")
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

    // MARK: The follow-up (step C6)

    private func followUp(approved: Bool = false, read: Int = 0, partsShown: Bool = false, leftOut: Int = 0,
                          people: Int = 7, step: UInt32 = 1) -> CampaignFollowUp {
        let all = (0 ..< people).map { i in
            CampaignFollowUpPerson(email: "p\(i)@example.com", name: "Person \(i)", namePart: "Person", line: "",
                                   ownText: false, text: "Hello Person,", subject: "An ask", read: i < read,
                                   leftOut: i >= people - leftOut, outcome: nil)
        }
        let going = people - leftOut
        let must = min(going, 5)
        let missing: String? = !approved ? "Approve the text first" : read < must ? "Read \(must - read) more whole drafts"
            : partsShown ? nil : "Look over each person's part"
        return CampaignFollowUp(id: 3, campaignId: 1, step: step, subject: step == 0 ? "An ask" : "",
                                text: "Hello {name},", approved: approved,
                                partsShown: partsShown, queued: false, mustRead: UInt32(must), read: UInt32(read),
                                missing: missing, people: all)
    }

    @Test func aFollowUpsReviewIsTakenUpAtItsFirstPartStillToDo() {
        #expect(CampaignFollowUpStage.start(for: followUp()) == .text)
        #expect(CampaignFollowUpStage.start(for: followUp(approved: true, read: 2)) == .drafts)
        #expect(CampaignFollowUpStage.start(for: followUp(approved: true, read: 5)) == .parts)
        // The text changed after drafts were read: back to the text.
        #expect(CampaignFollowUpStage.start(for: followUp(approved: false, read: 5)) == .text)

        // Five whole drafts are read, one at a time, the unread first; then none.
        let part = followUp(approved: true, read: 2)
        #expect(part.nextToRead?.email == "p2@example.com")
        #expect(followUp(approved: true, read: 5).nextToRead == nil)
        // Those left out are not read and not counted: three go, three are read.
        let few = followUp(approved: true, read: 1, leftOut: 4)
        #expect(few.going.count == 3 && few.mustRead == 3 && few.nextToRead?.email == "p1@example.com")
        #expect(few.title == "Follow up with 3 people" && followUp(leftOut: 6).title == "Follow up with 1 person")
        #expect(part.ordinal == "First")
    }

    // MARK: Starting a campaign (step C8)

    @Test func aFirstMessageBeginsWithItsPeopleAndIsReviewedAsAFollowUpIs() {
        // Nobody yet: the people come first. With people, the text; then as a follow-up.
        let empty = followUp(people: 0, step: 0)
        #expect(empty.isFirst && CampaignFollowUpStage.start(for: empty) == .people)
        #expect(empty.title == "Who is it for?")
        #expect(CampaignFollowUpStage.start(for: followUp(step: 0)) == .text)
        #expect(CampaignFollowUpStage.start(for: followUp(approved: true, read: 2, step: 0)) == .drafts)
        #expect(CampaignFollowUpStage.start(for: followUp(approved: true, read: 5, step: 0)) == .parts)
        // Its review has the people as a part; a follow-up's does not.
        #expect(CampaignFollowUpStage.stages(for: empty) == [.people, .text, .drafts, .parts])
        #expect(CampaignFollowUpStage.stages(for: followUp()) == [.text, .drafts, .parts])
        #expect(followUp(step: 0).title == "Write to 7 people" && followUp(leftOut: 6, step: 0).title == "Write to 1 person")
        // What must be read is said as it is: five of many, each of a few.
        #expect(followUp(step: 0).explanation.contains("read five whole drafts"))
        #expect(followUp(leftOut: 4, step: 0).explanation.contains("read each whole draft"))
        #expect(!followUp().isFirst && followUp().explanation.hasPrefix("First follow-up"))
    }

    @Test func thePageOfACampaignNotSentSaysSoAndAddingPeopleSaysWhatItDid() {
        #expect(CampaignsStore.startTitle(waiting: 0) == "Choose the People…")
        #expect(CampaignsStore.startTitle(waiting: 7) == "Go On with This Campaign…")
        #expect(CampaignsStore.startReason(waiting: 0, sent: 0) == "Nobody is in this campaign yet.")
        #expect(CampaignsStore.startReason(waiting: 7, sent: 0)
            == "Not sent yet: 7 people wait for your review of the message. Nobody has been written to.")
        #expect(CampaignsStore.startReason(waiting: 1, sent: 3)
            == "Stopped part-way: 1 person has not been written to. The message is reviewed again before it goes on.")

        let message = followUp(step: 0)
        let out = [CampaignLeftOut(entry: "not an address", why: "Not an address")]
        #expect(CampaignsStore.addedLine(CampaignPeopleAdded(message: message, added: 2, leftOut: out))
            == "Added 2 people. 1 was left out:")
        #expect(CampaignsStore.addedLine(CampaignPeopleAdded(message: message, added: 1, leftOut: [])) == "Added 1 person.")
        #expect(CampaignsStore.addedLine(CampaignPeopleAdded(message: message, added: 0, leftOut: out + out))
            == "Nobody was added. 2 were left out:")
        // Each place people come from says how to use it; none offers to find anyone.
        for source in [CampaignPeopleSource.list, .mail, .contacts] {
            #expect(!CampaignsStore.sourceHint(source).isEmpty)
        }
    }

    @Test func thePageSaysWhoIsDueAndHowTheLastFollowUpWent() {
        let due = CampaignFollowUpDue(step: 1, people: 5, days: 5)
        #expect(CampaignsStore.followUpTitle(due) == "Follow Up with 5 People…")
        #expect(CampaignsStore.followUpTitle(CampaignFollowUpDue(step: 2, people: 1, days: 5)) == "Follow Up with 1 Person…")
        let reason = CampaignsStore.followUpReason(due)
        #expect(reason.hasPrefix("5 people have not answered in 5 days.") && reason.contains("first of at most two"))

        // Each count says what it counts; nothing that did not happen is listed.
        let quiet = CampaignFollowUpProgress(step: 1, waiting: 0, sent: 3, answered: 0, stopped: 0, unchecked: 0)
        #expect(CampaignsStore.followUpProgress(quiet) == "First follow-up: 3 sent")
        let waiting = CampaignFollowUpProgress(step: 1, waiting: 5, sent: 0, answered: 0, stopped: 0, unchecked: 0)
        #expect(CampaignsStore.followUpProgress(waiting) == "First follow-up: 5 queued, none sent yet")
        let mixed = CampaignFollowUpProgress(step: 2, waiting: 2, sent: 1, answered: 1, stopped: 1, unchecked: 1)
        #expect(CampaignsStore.followUpProgress(mixed) == "Second follow-up: 1 sent · 2 queued · 1 left out because they answered"
            + " · 1 left out because they asked to stop · 1 not sent because Kaluta could not check for an answer")

        #expect(CampaignsStore.followUpQueued(CampaignFollowUpQueued(queued: 4, answered: 0)) == "Queued for 4 people. They are not held for Undo Send: Undo (⌘Z) stops those not yet sent.")
        #expect(CampaignsStore.followUpQueued(CampaignFollowUpQueued(queued: 1, answered: 2))
            == "Queued for 1 person. They are not held for Undo Send: Undo (⌘Z) stops those not yet sent. 2 answered while you were reviewing and were left out.")
        #expect(CampaignsStore.title("queued") == "Queued" && CampaignsStore.title("delayed") == "Delayed")
    }

    @Test func theQueueSaysHowItStandsInWords() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.locale = Locale(identifier: "en_GB")
        // Monday 2026-12-28 12:00 UTC.
        let now = Date(timeIntervalSince1970: 1_798_459_200)
        let ms: (TimeInterval) -> Int64 = { Int64((now.timeIntervalSince1970 + $0) * 1000) }
        func status(_ state: String, waiting: UInt32 = 3, until: Int64? = nil) -> CampaignQueueStatus {
            CampaignQueueStatus(waiting: waiting, used: 50, cap: 50, state: state, until: until)
        }
        let line: (CampaignQueueStatus) -> String? = { CampaignsStore.queueLine($0, now: now, calendar: calendar) }
        #expect(line(status("idle", waiting: 0)) == nil)
        #expect(line(status("sending")) == "Sending about one a minute. 50 of 50 sent in the last day.")
        #expect(line(status("cap", until: ms(2 * 3600)))
            == "Delayed: 50 of 50 sent in the last day, which is the cap. Resumes at 14:00.")
        // The hour is written as the locale has it ("9:00" or "09:00").
        let tomorrow = line(status("window", until: ms(21 * 3600))) ?? ""
        #expect(tomorrow.hasPrefix("Delayed: campaign mail goes on weekdays from nine to five. Resumes tomorrow at "))
        #expect(tomorrow.hasSuffix("9:00."))
        let later = line(status("window", until: ms(5 * 86_400 - 3 * 3600))) ?? ""
        #expect(later.contains("Resumes on Saturday at ") && later.hasSuffix("9:00."))
        #expect(line(status("stale"))?.hasPrefix("Waiting: mail has not been checked") == true)

        #expect(CampaignsStore.pacing(CampaignQueueSettings(cap: 50, window: true))
            == "About one a minute, on weekdays from nine to five, and at most 50 messages in a day counting your other mail.")
        #expect(CampaignsStore.pacing(CampaignQueueSettings(cap: 20, window: false))
            == "About one a minute, and at most 20 messages in a day counting your other mail.")
        #expect(CampaignsStore.pacing(CampaignQueueSettings(cap: 1, window: false))
            == "About one a minute, and at most 1 message in a day counting your other mail.")
    }

    @Test func aRunningCampaignHasACardOnTodayWithItsFiguresAndTheirBase() {
        let counts: [(String, UInt32)] = [("to_answer", 4), ("no_answer", 5), ("bounced", 1), ("agreed", 2), ("answered", 2)]
        let c = campaign(counts, aim: 10, due: 5)
        #expect(CampaignsStore.cards([c, campaign(counts, running: false)]).count == 1, "an ended campaign has no card")
        #expect(CampaignsStore.cards([]).isEmpty, "no campaign, no section")
        #expect(CampaignsStore.cardOutcome(c) == "2 of 10 agreed")
        #expect(CampaignsStore.cardOutcome(campaign(counts)) == "8 of 14 answered")
        let figures = CampaignsStore.cardFigures(c)
        #expect(figures.map(\.state) == ["to_answer", "no_answer", "bounced"], "each opens its list of the page")
        // Counts, each with its base in words; never a rate.
        #expect(figures.map(\.figure) == ["4", "5", "1"])
        #expect(figures.map(\.label) == ["to answer today", "follow-up due, of 14 sent to", "bounced, of 14 sent to"])
        // No follow-up due: those silent, and nothing drawn loud that is nought.
        let quiet = CampaignsStore.cardFigures(campaign([("no_answer", 3), ("answered", 1)]))
        #expect(quiet.map(\.figure) == ["0", "3", "0"] && quiet[1].label == "no answer yet, of 4 sent to")
        #expect(quiet.map(\.empty) == [true, false, true])
        // Begun and not sent: no figures to count yet.
        let begun = campaign([("not_sent", 7), ("left_out", 1)])
        #expect(CampaignsStore.cardFigures(begun).isEmpty && CampaignsStore.cardOutcome(begun) == "Not sent yet · 8 people")
        #expect(CampaignsStore.waitingLine(0, campaigns: 0) == nil)
        #expect(CampaignsStore.waitingLine(1, campaigns: 1) == "1 reply to your campaign is waiting")
        #expect(CampaignsStore.waitingLine(4, campaigns: 2) == "4 replies to your campaigns are waiting")
        #expect(CampaignsStore.cardHelp(figures[0], in: "Design partners") == "Open Design partners at the replies to answer")
    }

    /// `oagc-kscm.10`: a campaign is renamed, ended and set running again
    /// from its menus; removing it is asked first, and takes the page with it.
    @Test func aCampaignIsRenamedEndedAndRemovedFromTheApp() async throws {
        let model = AppModel(core: try CoreClient(dataDirectory: CoreClient.testScratch()),
                             defaults: try #require(UserDefaults(suiteName: "kaluta-tests-\(UUID().uuidString)")))
        await model.start(openDemo: true)
        let core = try #require(model.core)
        _ = try await core.seedWorkflowDemo(threads: 20)
        await model.campaigns.load()
        let first = try #require(model.campaigns.list.first)
        model.chooseMailbox(AppModel.campaignMailboxID(first.id))
        await model.campaigns.loadPage(first.id)

        model.campaigns.renaming = .init(campaign: first)
        #expect(await model.renameCampaign(first.id, to: "Partners, spring") == nil)
        #expect(model.campaigns.renaming == nil && model.campaigns.page?.campaign.name == "Partners, spring")
        #expect(await model.renameCampaign(first.id, to: " ") != nil, "a campaign needs a name")

        let people = model.campaigns.page?.people.count
        await model.setCampaign(first.id, running: false)
        #expect(model.campaigns.page?.campaign.running == false && model.campaigns.page?.people.count == people)
        #expect(CampaignsStore.cards(model.campaigns.list).allSatisfy { $0.id != first.id }, "no card on Today once ended")
        await model.setCampaign(first.id, running: true)
        #expect(model.campaigns.page?.campaign.running == true)

        #expect(CampaignsStore.removeMessage(first).contains("14 people") && CampaignsStore.removeMessage(first).contains("cannot be undone"))
        model.campaigns.removing = .init(campaign: first)
        await model.removeCampaign(first.id)
        #expect(model.campaigns.removing == nil && !model.campaigns.list.contains { $0.id == first.id })
        #expect(model.campaigns.page == nil && model.openCampaignID == nil && model.home == .start, "its page gives way to Today")
    }
}
