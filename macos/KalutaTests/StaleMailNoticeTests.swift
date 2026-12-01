import Foundation
import Testing
@testable import Kaluta

@MainActor
struct StaleMailNoticeTests {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return c
    }

    private let locale = Locale(identifier: "en_US")

    private func date(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    @Test func mailIsOutOfDateOnlyAfterAWhileAndNeverBeforeTheFirstCheck() {
        let now = date(30, 19, 22)
        #expect(!StaleMailNotice.isStale(checkedAt: nil, now: now), "a new account says it is downloading")
        #expect(!StaleMailNotice.isStale(checkedAt: now.addingTimeInterval(-5 * 60), now: now), "a background poll ago")
        #expect(!StaleMailNotice.isStale(checkedAt: now.addingTimeInterval(-StaleMailNotice.after), now: now))
        #expect(StaleMailNotice.isStale(checkedAt: now.addingTimeInterval(-StaleMailNotice.after - 1), now: now))
        #expect(StaleMailNotice.isStale(checkedAt: date(28, 12, 57), now: now), "closed for two days")
    }

    @Test func itSaysWhenMailWasLastChecked() {
        let now = date(30, 19, 22)
        let when = { (d: Date) in StaleMailNotice.when(d, now: now, calendar: calendar, locale: locale) }
        #expect(when(date(30, 9, 41)).replacingOccurrences(of: "\u{202F}", with: " ") == "at 9:41 AM")
        #expect(when(date(29, 23, 5)).replacingOccurrences(of: "\u{202F}", with: " ") == "yesterday at 11:05 PM")
        #expect(when(date(28, 12, 57)).replacingOccurrences(of: "\u{202F}", with: " ") == "on Saturday at 12:57 PM")
        #expect(when(date(3, 12, 57)).replacingOccurrences(of: "\u{202F}", with: " ") == "on Nov 3 at 12:57 PM")
    }

    @Test func itSaysWhatIsHappeningAboutIt() {
        let now = date(30, 19, 22)
        let text = { (display: AppModel.SyncDisplay, needsSignIn: Bool, pausedFor: TimeInterval?) in
            StaleMailNotice.text(checkedAt: date(28, 12, 57), now: now, display: display, needsSignIn: needsSignIn,
                                 pausedFor: pausedFor, calendar: calendar, locale: locale)
        }
        let may = "What is here may be out of date or already answered."
        #expect(text(.checking, false, nil).title.replacingOccurrences(of: "\u{202F}", with: " ")
            == "Mail was last checked on Saturday at 12:57 PM")
        #expect(text(.checking, false, nil).detail == "Checking for new mail now. \(may)")
        #expect(text(.syncing(pending: 40), false, nil).detail == "Checking for new mail now. \(may)")
        #expect(text(.checking, false, 46).detail == "Gmail asked Kaluta to wait; resuming in 0:46. \(may)")
        #expect(text(.checking, false, 0).detail == "Checking for new mail now. \(may)", "the pause is over")
        #expect(text(.offline(), false, nil).detail == "This Mac is offline. \(may)")
        #expect(text(.error(message: "503"), false, nil).detail == "Sync is paused; trying again shortly. \(may)")
        #expect(text(.error(), true, 46).detail == "Sign in again to get new mail. \(may)", "the one thing that fixes it")
    }
}
