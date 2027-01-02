import AppKit
import Foundation
import Testing
import UserNotifications
@testable import Kaluta

@MainActor
struct NotificationTests {
    private func mail(_ n: Int, thread: String = "t") -> [CoreClientEvent.NewMail] {
        (1...n).map {
            CoreClientEvent.NewMail(messageID: "m\($0)", threadID: "\(thread)\($0)", senderName: "Sender \($0)",
                                    subject: "Subject \($0)", snippet: "Snippet \($0)")
        }
    }

    private func notifier(active: Bool = false) -> (NewMailNotifier, () -> [UNNotificationRequest], UserDefaults) {
        let defaults = UserDefaults(suiteName: "kaluta-tests-\(UUID().uuidString)")!
        var posted: [UNNotificationRequest] = []
        let notifier = NewMailNotifier(defaults: defaults) { posted.append($0) }
        notifier.isAppActive = { active }
        return (notifier, { posted }, defaults)
    }

    @Test func eachNewMessageIsAnnouncedWithItsThread() {
        let (notifier, posted, _) = notifier()
        notifier.announce(mail(2))
        let requests = posted()
        #expect(requests.map(\.identifier) == ["m1", "m2"])
        #expect(requests[0].content.title == "Sender 1")
        #expect(requests[0].content.subtitle == "Subject 1")
        #expect(requests[0].content.body == "Snippet 1")
        #expect(requests[0].content.threadIdentifier == "t1")
        #expect(requests[0].content.userInfo["threadID"] as? String == "t1")
    }

    @Test func aBurstBecomesOneSummary() {
        let (notifier, posted, _) = notifier()
        notifier.announce(mail(6))
        let requests = posted()
        #expect(requests.count == 1)
        #expect(requests[0].content.title == "6 new messages")
        #expect(requests[0].content.body.hasSuffix("and others"))
    }

    @Test func nothingIsShownWhileFrontmostOrWhenTurnedOff() {
        let (active, activePosted, _) = notifier(active: true)
        active.announce(mail(1))
        #expect(activePosted().isEmpty)

        let (off, offPosted, defaults) = notifier()
        defaults.set(false, forKey: NewMailNotifier.notifyKey)
        off.announce(mail(1))
        #expect(offPosted().isEmpty)
    }

    @Test func clickingANotificationRevealsTheThread() async throws {
        let dir = CoreClient.testScratch()
        let model = AppModel(core: try CoreClient(dataDirectory: dir))
        await model.start(openDemo: true)
        let row = try #require(model.threads.rows.dropFirst(3).first)
        model.selectedMailboxID = "STARRED"
        try await Task.sleep(for: .milliseconds(100))
        model.reveal(threadID: row.id)
        #expect(model.selectedMailboxID == "INBOX")
        #expect(model.selectedThreadID == row.id)
    }

    @Test func withSeveralAccountsNotificationsNameTheirAccount() {
        let (notifier, posted, _) = notifier()
        notifier.announce(mail(1), account: .init(id: "work", label: "Work Me"))
        notifier.announce(mail(4), account: .init(id: "home", label: nil))
        let requests = posted()
        #expect(requests[0].identifier == "work:m1")
        #expect(requests[0].content.subtitle == "Work Me · Subject 1")
        #expect(requests[0].content.userInfo["accountID"] as? String == "work")
        #expect(requests[0].content.userInfo["threadID"] as? String == "t1")
        #expect(requests[1].content.title == "4 new messages")
        #expect(requests[1].content.subtitle.isEmpty, "one account: no label")
        #expect(requests[1].content.userInfo["accountID"] as? String == "home")
    }

    @Test func clickingANotificationForAnotherAccountSwitchesToIt() async throws {
        let dir = CoreClient.testScratch()
        let core = try CoreClient(dataDirectory: dir)
        try await core.addDemoAccount("work", email: "work@example.com", threads: 20)
        try await core.addDemoAccount("home", email: "home@example.com", threads: 20)
        let model = AppModel(core: core, defaults: UserDefaults(suiteName: "kaluta-tests-\(UUID().uuidString)")!)
        await model.start(openDemo: false)
        #expect(model.openAccountID == "work")
        #expect(model.notificationTag(for: "home") == .init(id: "home", label: "home@example.com"))
        let homeThread = try #require(try await core.threads(in: "INBOX", limit: 50).rows.first).id
        await model.reveal(threadID: homeThread, in: "home")
        #expect(model.openAccountID == "home")
        #expect(model.selectedThreadID == homeThread)
    }

    @Test func removingTheShownAccountOpensTheNextThenOnboarding() async throws {
        let dir = CoreClient.testScratch()
        let core = try CoreClient(dataDirectory: dir)
        try await core.addDemoAccount("work", email: "work@example.com", threads: 10)
        try await core.addDemoAccount("home", email: "home@example.com", threads: 10)
        let model = AppModel(core: core, defaults: UserDefaults(suiteName: "kaluta-tests-\(UUID().uuidString)")!)
        await model.start(openDemo: false)
        try await core.setSyncWindow(.year, for: "home")
        #expect(try await core.syncWindow(for: "home") == .year)
        #expect(try await core.syncWindow(for: "work") == .halfYear, "per account")
        #expect(try await core.bodyWindow(for: "home") == .month, "tiered download: 30 days by default")
        try await core.setBodyWindow(.window, for: "home")
        #expect(try await core.bodyWindow(for: "home") == .window)
        #expect(try await core.bodyWindow(for: "work") == .month, "per account")
        await model.removeAccount("work")
        #expect(model.openAccountID == "home")
        #expect(model.accounts.map(\.id) == ["home"])
        await model.removeAccount("home")
        #expect(model.accountState == .noAccount)
        #expect(model.defaults.string(forKey: "accountID") == nil)
    }

    @Test func dockBadgeFollowsInboxUnreadAndTheSetting() {
        let (notifier, _, defaults) = notifier()
        notifier.updateBadge(inboxUnread: 12)
        #expect(NSApp.dockTile.badgeLabel == "12")
        notifier.updateBadge(inboxUnread: 0)
        #expect(NSApp.dockTile.badgeLabel == nil)
        defaults.set(false, forKey: NewMailNotifier.badgeKey)
        notifier.updateBadge(inboxUnread: 5)
        #expect(NSApp.dockTile.badgeLabel == nil)
    }
}

@MainActor
struct TransportTextTests {
    @Test func settingsSaysHowAnAccountDownloads() {
        #expect(AccountRow.transportText(imapEnabled: true, transport: "imap") == "Over IMAP")
        #expect(AccountRow.transportText(imapEnabled: true, transport: "imap-refused") == "Over the Gmail API (IMAP was refused)")
        #expect(AccountRow.transportText(imapEnabled: false, transport: "rest").contains("does not allow IMAP"))
    }
}

@MainActor
struct SyncStatusTextTests {
    private func lines(_ d: AppModel.SyncDisplay, _ transport: String? = nil, note: String? = nil,
                       signIn: Bool = false) -> [String?] {
        guard let f = SyncStatusView.footer(d, transport: transport, note: note, needsSignIn: signIn) else { return [] }
        return [f.title, f.detail]
    }

    @Test func theSidebarFooterSaysWhatIsDownloadingLikeMail() {
        #expect(lines(.syncing(pending: 7258), "imap") == ["Downloading over IMAP", "7,258 left"])
        #expect(lines(.syncing(pending: 12), "rest") == ["Downloading Messages", "12 left"])
        #expect(lines(.syncing(pending: 0)) == ["Downloading Messages", nil])
        #expect(lines(.syncing(pending: 120, headers: 6406), "imap")
            == ["Downloading over IMAP", "headers for 6,406 messages left"])
        #expect(lines(.offline()).first == "Offline")
        #expect(lines(.idle).isEmpty, "nothing to say when idle")
        #expect(lines(.idle, signIn: true).first == "Not Syncing")
        // IMAP failed: a quiet note (maintainer decision 3).
        #expect(lines(.syncing(pending: 40), "imap", note: "IMAP paused after errors")
            == ["Downloading over the Gmail API", "IMAP paused after errors · 40 left"])
        #expect(lines(.idle, "imap-refused", note: "IMAP was refused for this account")
            == ["Using the Gmail API", "IMAP was refused for this account"])
    }

    @Test func aSlowRoundForNewMailAndAProvidersPauseAreSaid() {
        #expect(lines(.checking) == ["Checking for New Mail", nil])
        let paused = { (d: AppModel.SyncDisplay, left: TimeInterval, service: String) in
            SyncStatusView.footer(d, transport: nil, needsSignIn: false, pausedFor: left, service: service)
                .map { [$0.title, $0.detail] } ?? []
        }
        #expect(paused(.checking, 41.2, "Gmail") == ["Checking for New Mail", "Gmail asked to wait · resuming in 0:42"])
        #expect(paused(.syncing(pending: 300), 65, "Gmail")
            == ["Downloading Messages", "Gmail asked to wait · resuming in 1:05"])
        #expect(paused(.idle, 5, "the mail service")
            == ["Waiting for the mail service", "The mail service asked to wait · resuming in 0:05"])
        #expect(paused(.idle, 0, "Gmail").isEmpty, "a pause that is over says nothing")
        #expect(SyncStatusView.pauseLine(-1) == nil)
    }

    @Test func onlyARoundThatTakesAWhileShows() async throws {
        let model = AppModel(core: nil, defaults: UserDefaults(suiteName: "kaluta-tests-\(UUID().uuidString)")!)
        let status = { (state: CoreClientEvent.SyncState, pending: UInt32) in
            CoreClientEvent.Tagged(accountID: nil, event: .syncStatus(state, pending: pending, headers: 0, message: nil))
        }
        await model.handle(status(.checking, 0))
        #expect(model.syncDisplay == .idle, "not at once")
        await model.handle(status(.syncing, 0)) // a quick round ended
        try await Task.sleep(for: AppModel.checkingDelay + .milliseconds(400))
        #expect(model.syncDisplay == .idle, "a quick round never shows")

        await model.handle(status(.checking, 0))
        try await Task.sleep(for: AppModel.checkingDelay + .milliseconds(400))
        #expect(model.syncDisplay == .checking, "a slow one does")
        await model.handle(status(.syncing, 12))
        #expect(model.syncDisplay == .syncing(pending: 12))
        // A round starting while mail downloads leaves the download showing.
        await model.handle(status(.checking, 0))
        try await Task.sleep(for: AppModel.checkingDelay + .milliseconds(400))
        #expect(model.syncDisplay == .syncing(pending: 12))

        let until = Date.now.addingTimeInterval(60)
        await model.handle(.init(accountID: nil, event: .syncPaused(until: until)))
        #expect(model.syncPausedUntil == until)
        await model.handle(.init(accountID: nil, event: .syncPaused(until: nil)))
        #expect(model.syncPausedUntil == nil)
    }

    /// A sign-in Google refused is told where nothing on screen says it
    /// (`oagc-8ssu`): another account's, once, with its menu row marked;
    /// the open account's only while Kaluta is not in front.
    @Test func aRefusedSignInIsToldOnceWhereTheWindowDoesNotSayIt() async {
        let model = AppModel(core: nil, defaults: UserDefaults(suiteName: "kaluta-tests-\(UUID().uuidString)")!)
        var posted: [UNNotificationRequest] = []
        model.notifier.post = { posted.append($0) }
        model.notifier.isAppActive = { true }
        let refused = { (account: String?) in
            CoreClientEvent.Tagged(accountID: account, event: .error(CoreClientError(kind: .auth, message: "invalid_grant")))
        }
        await model.handle(refused("other"))
        await model.handle(refused("other"))
        #expect(model.signInNeededAccounts == ["other"])
        #expect(posted.map(\.identifier) == ["sign-in-other"], "once, even with Kaluta in front")
        #expect(posted.first?.content.categoryIdentifier == NewMailNotifier.signInCategory)
        #expect(posted.first?.content.userInfo["signIn"] as? Bool == true)
        #expect(!model.needsReauthentication, "the window's notice is the open account's")

        // The open account, in front of the user: the window says it.
        await model.handle(refused(nil))
        #expect(model.needsReauthentication && posted.count == 1)

        let request = NewMailNotifier.signInRequest(email: "ada@example.com", accountID: "a")
        #expect(request.content.title == "Mail has stopped syncing")
        #expect(request.content.body == "Google needs you to sign in again for ada@example.com. No new mail arrives until you do.")
    }

    @Test func aRefusedSignInInTheBackgroundIsTold() async {
        let model = AppModel(core: nil, defaults: UserDefaults(suiteName: "kaluta-tests-\(UUID().uuidString)")!)
        var posted: [UNNotificationRequest] = []
        model.notifier.post = { posted.append($0) }
        model.notifier.isAppActive = { false }
        let refused = CoreClientEvent.Tagged(accountID: nil, event: .error(CoreClientError(kind: .auth, message: "invalid_grant")))
        await model.handle(refused)
        await model.handle(refused)
        #expect(model.needsReauthentication)
        #expect(posted.count == 1, "once, when it happens")
    }
}
