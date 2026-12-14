import AppKit
import Foundation
import Testing
@testable import Kaluta

/// One window (ADR 0028; design review 2026-12, step B4): a conversation
/// opens in the list's place, behind a setting that is off by default.
@MainActor
struct OneWindowTests {
    @Test func thePlaceBarSaysWhereOneIsAndWhoIsNext() throws {
        let ids = ["a", "b", "c"]
        let names = ["Ana", "Ben", "Cy"]
        let middle = try #require(Place(title: "Inbox", ids: ids, selected: "b") { names[$0] })
        #expect(middle.back == "Inbox" && middle.position == "2 of 3" && middle.next == "Cy")
        let last = try #require(Place(title: "Inbox", ids: ids, selected: "c") { names[$0] })
        #expect(last.position == "3 of 3" && last.next == nil, "nothing is next at the end")
        // Archived from under the reader and not yet replaced: no position.
        let gone = try #require(Place(title: "Inbox", ids: ids, selected: "z") { names[$0] })
        #expect(gone.position == nil && gone.next == nil)
        #expect(Place(title: "Inbox", ids: ids, selected: nil) { names[$0] } == nil)
    }

    @Test func jAndKStepAndStopAtTheEnds() {
        let ids = ["a", "b", "c"]
        #expect(Place.step(from: "a", by: 1, in: ids) == "b")
        #expect(Place.step(from: "b", by: -1, in: ids) == "a")
        #expect(Place.step(from: "c", by: 1, in: ids) == nil && Place.step(from: "a", by: -1, in: ids) == nil)
        #expect(Place.step(from: nil, by: 1, in: ids) == "a" && Place.step(from: "a", by: 1, in: []) == nil)
    }

    @Test func anOpenConversationsKeys() {
        let key = ConversationKey.action
        #expect(key(53, "\u{1b}") == .close)
        #expect(key(38, "j") == .step(1) && key(40, "k") == .step(-1))
        // The list's single keys act on the open conversation.
        for letter in ["e", "u", "s", "r", "a", "f", "l", "b", "t", "T", "#", "!", "/"] {
            #expect(key(0, letter) == .list, "\(letter) is the list's")
        }
        #expect(key(51, "\u{7f}") == .list, "⌫ moves it to the Trash")
        // Reading keys stay with the reader.
        #expect(key(49, " ") == .reader && key(125, "\u{f701}") == .reader && key(36, "\r") == .reader)
    }

    @Test func escClosesTheConversationBeforeLeavingTheList() {
        #expect(MainWindow.escape(sheetOpen: true, conversationOpen: true, workflows: true, typing: false) == .closeSheet)
        #expect(MainWindow.escape(sheetOpen: false, conversationOpen: true, workflows: true, typing: false) == .closeConversation)
        #expect(MainWindow.escape(sheetOpen: false, conversationOpen: true, workflows: true, typing: true) == .nothing)
        #expect(MainWindow.escape(sheetOpen: false, conversationOpen: false, workflows: true, typing: false) == .dashboard)
    }

    /// Every page is a page in the column: what is selected opens in the
    /// list's place, and Esc goes back.
    @Test func otherPagesOpenInPlaceToo() async throws {
        let defaults = try #require(UserDefaults(suiteName: "kaluta-tests-\(UUID().uuidString)"))
        defaults.set(true, forKey: AppModel.oneWindowKey)
        let model = AppModel(core: try CoreClient(dataDirectory: CoreClient.testScratch()), defaults: defaults)
        await model.start(openDemo: true)
        model.selectedMailboxID = AppModel.guideMailboxID
        #expect(model.isGuide && model.pageSelection == model.guide.selectedCategory && !model.showsConversation)
        model.openConversation()
        #expect(model.showsConversation && !model.pageOpensMail)
        let place = try #require(model.place(title: "Writing Guide"))
        #expect(place.back == "Writing Guide" && place.position == nil && place.next == nil)
        let before = model.selectedThreadID
        model.stepConversation(by: 1)
        #expect(model.selectedThreadID == before, "J and K are mail's")
        model.closeConversation()
        #expect(!model.showsConversation)
        // What Kaluta Knows has nothing of its own to open.
        model.selectedMailboxID = AppModel.knowsMailboxID
        model.openConversation()
        #expect(model.pageSelection == nil && !model.showsConversation)
    }

    /// Step B6: Today is a page in the column, the window opens on it,
    /// and Esc never moves between places.
    @Test func todayIsAPageInTheSidebar() async throws {
        let defaults = try #require(UserDefaults(suiteName: "kaluta-tests-\(UUID().uuidString)"))
        defaults.set(true, forKey: AppModel.workflowsEnabledKey)
        let model = AppModel(core: try CoreClient(dataDirectory: CoreClient.testScratch()), defaults: defaults)
        await model.start(openDemo: true)
        // Three columns: the Dashboard takes the window, as before.
        #expect(model.showsWorkflows && !model.showsToday)
        model.showMail()
        #expect(!model.showsWorkflows)

        defaults.set(true, forKey: AppModel.oneWindowKey)
        model.restoreOneWindow()
        #expect(!model.showsToday, "Mail was showing")
        model.openOnToday()
        #expect(model.showsToday && !model.showsWorkflows, "the window opens on Today, in the column")
        // Choosing the mailbox that was selected before still leaves Today.
        #expect(model.selectedMailboxID == "INBOX")
        model.chooseMailbox("INBOX")
        #expect(!model.showsToday && model.selectedMailboxID == "INBOX")
        model.showStart()
        model.selectedMailboxID = AppModel.guideMailboxID
        #expect(model.showsToday && !model.showsConversation)
        model.showInbox()
        #expect(!model.showsToday && model.selectedMailboxID == "INBOX", "M goes to the Inbox")
        // Esc from a list does nothing; it still closes what was opened.
        #expect(MainWindow.escape(sheetOpen: false, conversationOpen: false, workflows: model.workflowsEnabled && !model.oneWindow,
                                  typing: false) == .nothing)
        #expect(MainWindow.escape(sheetOpen: false, conversationOpen: true, workflows: false, typing: false) == .closeConversation)
    }

    @Test func theSidebarHidesWhenTheWindowIsNarrow() {
        #expect(AppModel.hidesSidebar(width: 820) && AppModel.hidesSidebar(width: 900))
        #expect(!AppModel.hidesSidebar(width: 901) && !AppModel.hidesSidebar(width: 1200))
    }

    /// Step B5: one line where the column has the width, two where it is
    /// narrow, and the card as it was in three columns.
    @Test func theRowTakesTheLayoutThatFits() {
        typealias Style = ThreadRowView.Style
        #expect(Style.fitting(oneColumn: false, width: 2000) == .card, "three columns keep the card")
        #expect(Style.fitting(oneColumn: true, width: 984) == .line, "a 1200-point window's column")
        #expect(Style.fitting(oneColumn: true, width: 600) == .twoLine, "an 820-point window's column")
        #expect(Style.card.height == 88 && Style.line.height < Style.twoLine.height && Style.twoLine.height < 88)
        // About fifteen rows in a 1200 by 760 window's list (some 590 points).
        #expect(Int(590 / Style.line.height) >= 15)
        // A row lays out in each without losing its text.
        let row = ThreadRowView(frame: NSRect(x: 0, y: 0, width: 984, height: Style.line.height))
        let model = ThreadRow(id: "t", subject: "Onboarding plan", snippet: "Thanks again for the quick turnaround.",
                              lastMessageAt: 1_790_000_000_000, messageCount: 3, unreadCount: 1, hasAttachments: true,
                              isStarred: false, participants: [AddressInfo(name: "Drew Kim", email: "drew@example.com")],
                              labelIds: ["INBOX"], replied: true)
        for style in [Style.line, .twoLine, .card] {
            row.frame.size.height = style.height
            row.configure(with: model, style: style)
            row.layoutSubtreeIfNeeded()
            let texts = row.subviews.compactMap { $0 as? NSTextField }.filter { !$0.isHidden && !$0.stringValue.isEmpty }
            #expect(texts.count >= 4, "sender, subject, preview and date show in \(style)")
            #expect(texts.allSatisfy { $0.frame.width > 0 && row.bounds.contains($0.frame) }, "nothing falls outside in \(style)")
        }
    }

    @Test func everyListPageStatesACount() {
        #expect(MainWindow.pageCount(subtitle: "Primary · 94 unread", total: 150) == "Primary · 94 unread")
        #expect(MainWindow.pageCount(subtitle: "", total: 150) == "150 conversations")
        #expect(MainWindow.pageCount(subtitle: "Primary", total: 1) == "1 conversation · Primary")
        #expect(MainWindow.pageCount(subtitle: "", total: 0) == "No conversations")
        #expect(MainWindow.pageCount(subtitle: "3 facts", total: nil) == "3 facts", "other pages say their own")
    }

    /// Off, Return opens a window as before; on, the selection opens in
    /// place, J moves on, archiving goes on to the next, and Esc returns
    /// with the selection where it was left.
    @Test func aConversationOpensInTheListsPlaceOnlyWithTheSettingOn() async throws {
        let defaults = try #require(UserDefaults(suiteName: "kaluta-tests-\(UUID().uuidString)"))
        let model = AppModel(core: try CoreClient(dataDirectory: CoreClient.testScratch()), defaults: defaults)
        await model.start(openDemo: true)
        var windows = 0
        model.openThreadWindow = { _ in windows += 1 }
        let rows = model.threads.rows
        try #require(rows.count > 3)
        model.selectedThreadID = rows[0].id
        #expect(!model.oneWindow, "off by default")
        model.openThreads()
        #expect(windows == 1 && !model.showsConversation, "off: a window, as before")

        defaults.set(true, forKey: AppModel.oneWindowKey)
        model.restoreOneWindow()
        #expect(model.oneWindow && !model.showsConversation && !model.readerShown)
        model.openThreads()
        #expect(windows == 1 && model.showsConversation && model.readerShown, "on: in place, no window")
        #expect(model.place(title: "Inbox")?.position == "1 of \(rows.count)")
        model.stepConversation(by: 1)
        #expect(model.selectedThreadID == rows[1].id && model.showsConversation)
        model.stepConversation(by: -5)
        #expect(model.selectedThreadID == rows[1].id, "no such row: it stays")
        // Every command acts on the open conversation: it is the selection.
        #expect(model.actionTargets == [rows[1].id])
        model.archiveSelection()
        #expect(model.selectedThreadID == rows[2].id && model.showsConversation, "archive goes on to the next")
        model.closeConversation()
        #expect(!model.showsConversation && model.selectedThreadID == rows[2].id, "back to the list, on the same row")
        // Several selected: nothing opens in place.
        model.selectedThreadIDs = [rows[2].id, rows[3].id]
        model.openConversation()
        #expect(!model.showsConversation)
        // Turned off: nothing stays open.
        model.selectedThreadIDs = []
        model.openConversation()
        defaults.set(false, forKey: AppModel.oneWindowKey)
        model.restoreOneWindow()
        #expect(!model.oneWindow && !model.showsConversation)
    }
}
