import SwiftUI

/// What is shown may be out of date: no round for new mail has gone
/// through for a while (the app was closed, the Mac was offline, the
/// provider asked sync to wait). On the Dashboard and over a workflow,
/// where the sidebar's sync footer is out of sight and an email may have
/// been answered elsewhere since (spec §7.4 amendment 2026-11-30).
struct StaleMailNotice: View {
    @Environment(AppModel.self) private var model
    let checkedAt: Date

    var body: some View {
        if let until = model.syncPausedUntil, until > .now {
            // Counts down the provider's pause, a second at a time.
            TimelineView(.periodic(from: .now, by: 1)) { context in
                band(pausedFor: until.timeIntervalSince(context.date))
            }
        } else {
            band(pausedFor: nil)
        }
    }

    private func band(pausedFor: TimeInterval?) -> some View {
        let text = Self.text(checkedAt: checkedAt, now: .now, display: model.syncDisplay,
                             needsSignIn: model.needsReauthentication, pausedFor: pausedFor,
                             service: model.pausingService)
        return HStack(alignment: .firstTextBaseline, spacing: Space.m) {
            Image(systemName: "clock.arrow.circlepath")
                .foregroundStyle(Tone.caution)
                .accessibilityHidden(true)
            Text(text.title).fontWeight(.medium)
            Text(text.detail)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .font(TypeRole.body)
        .padding(.horizontal, Space.xl)
        .padding(.vertical, Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Tone.Intent.caution.fill)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(text.title). \(text.detail)")
    }

    /// Mail counts as out of date once no round has gone through for this
    /// long: three of the background's five-minute polls.
    static let after: TimeInterval = 15 * 60

    /// Whether what is shown may be out of date. Never before the first
    /// round (a new account says it is downloading).
    static func isStale(checkedAt: Date?, now: Date) -> Bool {
        guard let checkedAt else { return false }
        return now.timeIntervalSince(checkedAt) > after
    }

    /// When mail was last checked, and what is happening about it.
    static func text(checkedAt: Date, now: Date, display: AppModel.SyncDisplay, needsSignIn: Bool,
                     pausedFor: TimeInterval? = nil, service: String = "Gmail",
                     calendar: Calendar = .current, locale: Locale = .current) -> (title: String, detail: String) {
        let title = "Mail was last checked \(when(checkedAt, now: now, calendar: calendar, locale: locale))"
        let may = "What is here may be out of date or already answered."
        if needsSignIn { return (title, "Sign in again to get new mail. \(may)") }
        if let left = pausedFor.flatMap(SyncStatusView.pauseLine(_:)) {
            return (title, "\(SyncStatusView.sentence(service)) asked Kaluta to wait; resuming in \(left). \(may)")
        }
        switch display {
        case .offline: return (title, "This Mac is offline. \(may)")
        case .error: return (title, "Sync is paused; trying again shortly. \(may)")
        case .idle, .checking, .syncing: return (title, "Checking for new mail now. \(may)")
        }
    }

    /// "at 9:41 AM", "yesterday at 9:41 AM", "on Saturday at 12:57 PM",
    /// "on 3 Nov at 12:57 PM".
    static func when(_ date: Date, now: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        var time = Date.FormatStyle(date: .omitted, time: .shortened)
        time.locale = locale
        time.calendar = calendar
        time.timeZone = calendar.timeZone
        let at = "at \(date.formatted(time))"
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        switch days {
        case ...0: return at
        case 1: return "yesterday \(at)"
        case 2...6:
            var weekday = Date.FormatStyle().weekday(.wide)
            weekday.locale = locale
            weekday.calendar = calendar
            weekday.timeZone = calendar.timeZone
            return "on \(date.formatted(weekday)) \(at)"
        default:
            var day = Date.FormatStyle().day().month(.abbreviated)
            day.locale = locale
            day.calendar = calendar
            day.timeZone = calendar.timeZone
            return "on \(date.formatted(day)) \(at)"
        }
    }
}
