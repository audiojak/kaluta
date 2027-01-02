import Foundation

/// The account's campaign queue (ADR 0027 line 3; spec §14.17): queued
/// campaign mail goes one at a time under one cap, counted over a rolling
/// day with the user's other mail, in the send window. The core decides
/// and sends; the app calls it while anyone waits, at launch and on waking.
extension CampaignsStore {
    static let capKey = "campaignDailyCap"
    static let windowKey = "campaignSendWindow"
    /// The maintainer's choice (2026-12-30): 50 in a rolling day.
    static let defaultCap: UInt32 = 50
    static let capChoices: [UInt32] = [20, 50, 100, 200]

    /// The queue's settings as the user has them.
    static func queueSettings(_ defaults: UserDefaults) -> CampaignQueueSettings {
        // Walks and pictures may set a cap low enough to show a delay, and
        // no window so the hour of the run does not matter.
        let cap = launchCap ?? (defaults.object(forKey: capKey) as? Int).map { UInt32(clamping: $0) } ?? defaultCap
        let window = launchWindow ?? defaults.object(forKey: windowKey) as? Bool ?? true
        return CampaignQueueSettings(cap: max(1, cap), window: window)
    }

    /// The pacing in words, for the screen before queueing and Settings.
    nonisolated static func pacing(_ settings: CampaignQueueSettings) -> String {
        "About one a minute" + (settings.window ? ", on weekdays from nine to five" : "")
            + ", and at most \(settings.cap.formatted()) \(settings.cap == 1 ? "message" : "messages") in a day counting your other mail."
    }

    /// How the queue stands, for the campaign's page; nil when nobody waits.
    nonisolated static func queueLine(_ status: CampaignQueueStatus, now: Date = Date(),
                                      calendar: Calendar = .current) -> String? {
        guard status.waiting > 0 else { return nil }
        let used = "\(status.used.formatted()) of \(status.cap.formatted()) sent in the last day"
        let at = status.until.map { resumes(CoreClient.date($0), now: now, calendar: calendar) }
        switch status.state {
        case "cap":
            return "Delayed: \(used), which is the cap." + (at.map { " Resumes \($0)." } ?? "")
        case "window":
            return "Delayed: campaign mail goes on weekdays from nine to five." + (at.map { " Resumes \($0)." } ?? "")
        case "stale":
            return "Waiting: mail has not been checked in the last ten minutes, so Kaluta cannot tell who has answered. Nothing is sent until it has."
        default:
            return "Sending about one a minute. \(used.prefix(1).uppercased() + used.dropFirst())."
        }
    }

    /// "at 9:00", "tomorrow at 9:00" or "on Monday at 9:00".
    nonisolated static func resumes(_ date: Date, now: Date, calendar: Calendar) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = calendar.timeZone
        style.locale = calendar.locale ?? .current
        let time = date.formatted(style)
        if calendar.isDate(date, inSameDayAs: now) { return "at \(time)" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return "tomorrow at \(time)"
        }
        var day = Date.FormatStyle().weekday(.wide)
        day.timeZone = calendar.timeZone
        day.locale = calendar.locale ?? .current
        return "on \(date.formatted(day)) at \(time)"
    }
}

extension AppModel {
    var campaignQueueSettings: CampaignQueueSettings { CampaignsStore.queueSettings(defaults) }

    /// One turn of the queue, then the wait for the next: called at launch,
    /// on waking, after queueing and when its settings change.
    func runCampaignQueue() async {
        guard let core else { return }
        campaigns.queueWait?.cancel()
        let tick = try? await core.campaignQueueTick(campaignQueueSettings)
        campaigns.queue = try? await core.campaignQueueStatus(campaignQueueSettings)
        if (tick?.sent ?? 0) > 0 { await campaignsChanged() }
        guard let tick, tick.waiting > 0 else { return }
        // Not sooner than a second, and looked at again within a quarter
        // of an hour whatever the delay: the clock or the day may have moved.
        let until = tick.nextAt.map { CoreClient.date($0).timeIntervalSinceNow } ?? 60
        let wait = min(max(until, 1), 900)
        campaigns.queueWait = Task { [weak self] in
            guard (try? await Task.sleep(for: .seconds(wait))) != nil else { return }
            await self?.runCampaignQueue()
        }
    }

    /// Why *Stop the Campaign Mail Not Yet Sent* cannot run now; nil when it can.
    var campaignStopUnavailable: String? {
        guard isCampaign, let page = campaigns.page else { return "Open a campaign first" }
        return (page.followUp?.waiting ?? 0) > 0 ? nil : "Nobody is queued in this campaign"
    }

    /// Stop what has not gone: those not yet written to are taken out of
    /// the queue. What went stays sent.
    func stopCampaignQueue() async {
        guard campaignStopUnavailable == nil, let core, let id = campaigns.page?.campaign.id else { return }
        guard let stopped = try? await core.campaignQueueStop(id) else { return }
        campaigns.followUpNote = stopped == 1 ? "Stopped: 1 person was not written to."
            : "Stopped: \(stopped.formatted()) people were not written to."
        await campaignsChanged()
        await runCampaignQueue()
    }
}
