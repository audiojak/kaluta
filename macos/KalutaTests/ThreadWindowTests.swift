import Foundation
import Testing
@testable import Kaluta

@MainActor
struct ThreadWindowTests {
    /// One conversation opens in the list's place (ADR 0028); several
    /// open in windows of their own.
    @Test func returnOpensSeveralSelectedThreadsInWindowsOfTheirOwn() async throws {
        let model = AppModel(core: try CoreClient(dataDirectory: CoreClient.testScratch()))
        await model.start(openDemo: true)
        var opened: [ThreadWindowRequest] = []
        model.openThreadWindow = { opened.append($0) }
        let rows = model.threads.rows.filter { !$0.labelIds.contains("DRAFT") }
        let first = try #require(rows.first)
        model.selectedThreadID = first.id
        model.openThreads()
        #expect(opened.isEmpty && model.showsConversation, "one opens in place")
        model.closeConversation()

        model.selectedThreadIDs = Set(rows.map(\.id))
        model.openThreads()
        #expect(opened.count == min(rows.count, 10), "at most ten windows at once")
        #expect(opened.first?.accountID == model.openAccountID)
    }

    @Test func aThreadWindowShowsItsOwnThreadWhateverIsSelected() async throws {
        let model = AppModel(core: try CoreClient(dataDirectory: CoreClient.testScratch()))
        await model.start(openDemo: true)
        let rows = model.threads.rows
        #expect(rows.count >= 2)
        let store = ReaderStore(core: model.core)
        await store.show(threadID: rows[1].id)
        model.selectedThreadID = rows[0].id
        #expect(store.detail?.thread.id == rows[1].id)
    }

    /// ⌘R in a message window answers that window's conversation, not the
    /// one selected in the mail window behind it.
    @Test func aThreadWindowHasItsOwnReplyTarget() async throws {
        let model = AppModel(core: try CoreClient(dataDirectory: CoreClient.testScratch()))
        await model.start(openDemo: true)
        let rows = model.threads.rows.filter { !$0.labelIds.contains("DRAFT") }
        #expect(rows.count >= 2)
        let store = ReaderStore(core: model.core)
        #expect(store.replyTargetMessageID == nil, "nothing to answer until the conversation loads")
        await store.show(threadID: rows[1].id)
        model.selectedThreadID = rows[0].id
        let messages = try #require(store.detail?.messages.filter { !$0.isDraft })
        #expect(store.replyTargetMessageID == messages.last?.id, "the latest message, by default")
        store.currentMessageID = messages.first?.id
        #expect(store.replyTargetMessageID == messages.first?.id, "the message clicked")
    }

    @Test func aReplyJustSentJoinsTheConversationBeingRead() async throws {
        let model = AppModel(core: try CoreClient(dataDirectory: CoreClient.testScratch()))
        await model.start(openDemo: true)
        let core = try #require(model.core)
        let id = try #require(model.threads.rows.first?.id)
        await model.reader.show(threadID: id)
        let before = try #require(model.reader.detail?.messages)
        model.reader.currentMessageID = before.last?.id
        let draft = try await core.replyDraft(to: try #require(before.last?.id), all: false)
        _ = try await core.sendDraft(try await core.saveDraft(draft))
        let deadline = ContinuousClock.now + .seconds(5)
        while (model.reader.detail?.messages.filter { !$0.isDraft }.count ?? 0) <= before.filter({ !$0.isDraft }).count,
              ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        let after = try #require(model.reader.detail?.messages.filter { !$0.isDraft })
        #expect(after.count == before.filter { !$0.isDraft }.count + 1, "the sent reply shows without choosing the thread again")
        #expect(after.last?.isSentByMe == true)
        #expect(model.reader.currentMessageID == before.last?.id, "the message clicked stays clicked")
    }
}

@MainActor
struct ReadOnShowTests {
    @Test func aThreadLookedAtForAMomentIsMarkedReadAndPassingOverItIsNot() async throws {
        let model = AppModel(core: try CoreClient(dataDirectory: CoreClient.testScratch()))
        await model.start(openDemo: true)
        model.readDelay = .milliseconds(100)
        let core = try #require(model.core)
        let unread = model.threads.rows.filter { $0.unreadCount > 0 }
        #expect(unread.count >= 2)
        let (passed, looked) = (unread[0].id, unread[1].id)

        // Passed over: another thread is chosen before the delay is up.
        model.selectedThreadID = passed
        model.threadShown(passed, hasUnread: true, inMainWindow: true)
        model.selectedThreadID = looked
        model.threadShown(looked, hasUnread: true, inMainWindow: true)
        try await Task.sleep(for: .milliseconds(400))

        let detail = { (id: String) in try await core.thread(id)?.messages.contains { !$0.isRead } }
        #expect(try await detail(looked) == false, "the thread looked at is read")
        #expect(try await detail(passed) == true, "the one passed over stays unread")
        #expect(model.threads.rows.first { $0.id == looked }?.unreadCount == 0)
    }
}
