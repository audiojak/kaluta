import Foundation
import SwiftUI
import Testing
@testable import Kaluta

/// The Dashboard's catch-up line (spec §14.13 amendment 2026-11-18).
@MainActor
struct CatchUpTests {
    @Test func theLineSaysWhatCameInSinceAndWhatNeedsTheUser() {
        let now = Date.now
        let earlier = Calendar.current.startOfDay(for: now).addingTimeInterval(9 * 3600)
        let since = min(earlier, now.addingTimeInterval(-60))
        let at = since.formatted(date: .omitted, time: .shortened)
        let c = { (new: UInt32, needs: UInt32) in CatchUp(since: CoreClient.millis(since), new: new, needsYou: needs) }
        #expect(StartScreenView.catchUpLine(c(18, 3), now: now) == "18 new since \(at) · 3 need you")
        #expect(StartScreenView.catchUpLine(c(1, 1), now: now) == "1 new since \(at) · 1 needs you")
        #expect(StartScreenView.catchUpLine(c(4, 0), now: now) == "4 new since \(at)")
        #expect(StartScreenView.catchUpLine(c(0, 0), now: now) == nil, "nothing came in: no line")
    }

    @Test func lookingMovesTheLineOn() async throws {
        let model = AppModel(core: try CoreClient(dataDirectory: CoreClient.testScratch()),
                             defaults: try #require(UserDefaults(suiteName: "kaluta-tests-\(UUID().uuidString)")))
        await model.start(openDemo: true)
        let core = try #require(model.core)
        let before = try await core.catchUp()
        try await core.markLooked()
        let after = try await core.catchUp()
        #expect(after.since > before.since)
        #expect(after.new <= before.new)
    }
}

/// Today's jobs and the week (design review 2026-12, ADR 0029).
@MainActor
struct TodayFiguresTests {
    private func summary(_ kind: WorkflowKind, _ count: UInt32, secs: UInt32) -> WorkflowSummary {
        WorkflowSummary(kind: kind, count: count, estimateSecs: secs, preview: [], later: 0, inProgress: false,
                        people: [], peopleMore: 0, fromOthers: 0, worth: [])
    }

    private func overview(_ workflows: [WorkflowSummary], done: [WorkflowDay] = []) -> WorkflowOverview {
        WorkflowOverview(workflows: workflows, next: workflows.first { $0.count > 0 }?.kind,
                         estimateSecs: workflows.reduce(0) { $0 + $1.estimateSecs }, doneToday: done,
                         agentWaiting: nil)
    }

    @Test func agentsAndTeachAreNotJobsOnToday() {
        let o = overview([summary(.triage, 0, secs: 0), summary(.replies, 2, secs: 240),
                          summary(.tasks, 0, secs: 0), summary(.waiting, 0, secs: 0),
                          summary(.reading, 0, secs: 0), summary(.agents, 1, secs: 60),
                          summary(.teach, 62, secs: 1260)])
        #expect(StartScreenView.jobs(o).map(\.kind) == [.triage, .replies, .tasks, .waiting, .reading])
        #expect(StartScreenView.next(o) == .replies)
        #expect(StartScreenView.headline(o) == "About 4 minutes of mail today.", "Teach Kaluta's minutes are not mail")
        #expect(StartScreenView.keysHint(o) == "Return starts · 1–5 chooses")
        let quiet = overview([summary(.triage, 0, secs: 0), summary(.teach, 62, secs: 1260)])
        #expect(StartScreenView.next(quiet) == nil)
        #expect(StartScreenView.headline(quiet) == "You're all caught up.", "what Kaluta would learn is not owed")
        // Replies to the campaigns are mail too, and next when no job has anything.
        let round = overview(quiet.workflows + [summary(.campaign, 4, secs: 480)])
        #expect(StartScreenView.next(round) == .campaign && StartScreenView.campaignReplies(round) == 4)
        #expect(StartScreenView.headline(round) == "About 8 minutes of mail today.")
        let both = overview(o.workflows + [summary(.campaign, 4, secs: 480)])
        #expect(StartScreenView.next(both) == .replies && StartScreenView.headline(both) == "About 12 minutes of mail today.")
        #expect(StartScreenView.jobs(both).count == 5, "the round has no job card: its campaigns have their own")
        let granola = overview(o.workflows + [summary(.followups, 3, secs: 300)])
        #expect(StartScreenView.keysHint(granola) == "Return starts · 1–5 and 8 chooses")
    }

    @Test func doneTodaySaysWhatItTook() {
        let done = [WorkflowDay(kind: .triage, setsFinished: 1, decisions: 9, spentSecs: 400),
                    WorkflowDay(kind: .replies, setsFinished: 0, decisions: 2, spentSecs: 170)]
        #expect(StartScreenView.doneToday(overview([], done: done)) == "Done today: 1 set · 11 decided · 10 min")
        let quick = [WorkflowDay(kind: .triage, setsFinished: 0, decisions: 1, spentSecs: 12)]
        #expect(StartScreenView.doneToday(overview([], done: quick)) == "Done today: 0 sets · 1 decided")
    }

    @Test func theWeekIsSaidInWordsAndCounts() {
        #expect(WeekText.against(161, 170, kept: true) == "9 fewer than the week before")
        #expect(WeekText.against(170, 161, kept: true) == "9 more than the week before")
        #expect(WeekText.against(30, 30, kept: true) == "The same as the week before")
        #expect(WeekText.against(30, 0, kept: false) == "No week before to compare with yet")
        #expect(WeekText.oldest(3 * 86_400 + 5) == "The oldest is 3 days old")
        #expect(WeekText.oldest(86_400) == "The oldest is 1 day old")
        #expect(WeekText.oldest(3_600) == "The oldest is from today")
        #expect(WeekText.oldest(nil) == "No one is waiting on you")
        #expect(WeekText.drafts(7, of: 9) == "7 of 9 drafts sent as written")
        #expect(WeekText.drafts(0, of: 0) == nil)
    }

    @Test func aRateNeedsABaseOfTwenty() {
        #expect(WeekText.taken(51, of: 61) == ("84%", "of 61 decisions"))
        #expect(WeekText.taken(20, of: 20) == ("100%", "of 20 decisions"))
        let few = WeekText.taken(5, of: 19)
        #expect(few.figure == "5 of 19" && !few.figure.contains("%"), "no rate under a base of twenty")
        #expect(few.base == "decisions: too few for a rate")
        #expect(WeekText.taken(0, of: 0).figure == "None yet")
    }

    @Test func cardsAreOneRowOrTwoNeverOneLeftOver() {
        #expect(RowGrid<EmptyView>.columns(count: 5, minimum: 156, width: 890) == 5)
        #expect(RowGrid<EmptyView>.columns(count: 5, minimum: StartScreenView.cardMinimum, width: 890) == 3,
                "five jobs at the default window: three and two, each line of a card whole")
        #expect(RowGrid<EmptyView>.columns(count: 4, minimum: 190, width: 890) == 4)
        #expect(RowGrid<EmptyView>.columns(count: 5, minimum: 156, width: 720) == 3)
        #expect(RowGrid<EmptyView>.columns(count: 4, minimum: 190, width: 720) == 2)
        #expect(RowGrid<EmptyView>.columns(count: 4, minimum: 190, width: 300) == 1)
        #expect(RowGrid<EmptyView>.columns(count: 4, minimum: 190, width: 0) == 4, "before it is measured")
    }

    @Test func aDayIsNamedFromItsKey() {
        #expect(WeekText.long("2026-12-14").hasPrefix("Monday"))
        #expect(WeekText.initial("2026-12-14") == "M")
        #expect(WeekText.initial("nonsense") == "")
    }
}
