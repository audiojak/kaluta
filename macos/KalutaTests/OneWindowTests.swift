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
        #expect(MainWindow.escape(sheetOpen: true, conversationOpen: true, typing: false) == .closeSheet)
        #expect(MainWindow.escape(sheetOpen: false, conversationOpen: true, typing: false) == .closeConversation)
        #expect(MainWindow.escape(sheetOpen: false, conversationOpen: true, typing: true) == .nothing)
        #expect(MainWindow.escape(sheetOpen: false, conversationOpen: false, typing: false) == .nothing, "it never moves between places")
    }

    /// Every page is a page in the column: what is selected opens in the
    /// list's place, and Esc goes back.
    @Test func otherPagesOpenInPlaceToo() async throws {
        let defaults = try #require(UserDefaults(suiteName: "kaluta-tests-\(UUID().uuidString)"))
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
        #expect(model.showsToday && !model.showsWorkflows, "the window opens on Today, in the column")
        model.showMail()
        #expect(!model.showsToday, "Mail is showing")
        model.openOnToday()
        #expect(model.showsToday && !model.showsWorkflows)
        // Choosing the mailbox that was selected before still leaves Today.
        #expect(model.selectedMailboxID == "INBOX")
        model.chooseMailbox("INBOX")
        #expect(!model.showsToday && model.selectedMailboxID == "INBOX")
        model.showStart()
        model.selectedMailboxID = AppModel.guideMailboxID
        #expect(model.showsToday && !model.showsConversation)
        model.showInbox()
        #expect(!model.showsToday && model.selectedMailboxID == "INBOX", "M goes to the Inbox")
        // ⌘3 on Today goes to Sent: the sidebar's shortcuts work wherever
        // its rows can be clicked (they did nothing on Today once).
        model.showStart()
        #expect(model.showsToday && model.placeKeysWork)
        model.chooseMailbox("SENT")
        #expect(!model.showsToday && model.selectedMailboxID == "SENT")
        // Esc from a list does nothing; it still closes what was opened.
        #expect(MainWindow.escape(sheetOpen: false, conversationOpen: false, typing: false) == .nothing)
        #expect(MainWindow.escape(sheetOpen: false, conversationOpen: true, typing: false) == .closeConversation)
    }

    /// Step B7: groups come only from suggestions that exist.
    @Test func groupsComeFromTheSuggestionsThatExist() {
        func suggestion(_ kind: TriageKind, needsReply: Bool = false) -> TriageSuggestion {
            TriageSuggestion(threadId: "t", kind: kind, seconds: nil, reason: "", answers: [], answersByWriter: false,
                             needsReply: needsReply, options: [], task: nil, summary: "", category: "")
        }
        #expect(ListGroup.of(nil) == .unlooked, "never guessed")
        #expect(ListGroup.of(suggestion(.quickReply)) == .answer)
        #expect(ListGroup.of(suggestion(.task, needsReply: true)) == .answer, "a long answer is still an answer")
        #expect(ListGroup.of(suggestion(.task)) == .decide && ListGroup.of(suggestion(.leave)) == .decide)
        #expect(ListGroup.of(suggestion(.archive)) == .read)

        // Group order, each group in the order it had; empty groups not shown.
        let groups: [String: ListGroup] = ["a": .read, "b": .answer, "c": .unlooked, "d": .answer]
        let arranged = ListGroup.arrange(["a", "b", "c", "d"]) { groups[$0] ?? .unlooked }
        #expect(arranged.rows == ["b", "d", "a", "c"])
        #expect(arranged.sections == [.init(group: .answer, count: 2), .init(group: .read, count: 1), .init(group: .unlooked, count: 1)])
        // The table: a heading, then its conversations.
        #expect(ThreadListView.Coordinator.layout(for: arranged.sections) == [nil, 0, 1, nil, 2, nil, 3])
        #expect(ThreadListView.Coordinator.layout(for: []) == nil)

        #expect(ListGroup.unavailable(agentReady: true, suggestions: 3) == nil)
        #expect(ListGroup.unavailable(agentReady: true, suggestions: 0) == "Kaluta has not looked at this mail yet")
        #expect(ListGroup.unavailable(agentReady: false, suggestions: 0)?.contains("No agent is ready") == true)
    }

    /// Before the list is grouped, each row says what G would sort it
    /// under; mail Kaluta has not looked at says nothing.
    @Test func aRowsTagIsTheGroupItWouldBeIn() {
        #expect(ListGroup.answer.chip == ThreadRowView.Chip(path: "Answer", color: Tone.needAnswerHex, need: true))
        #expect(ListGroup.decide.chip?.path == "Decide" && ListGroup.read.chip?.path == "Read")
        #expect(ListGroup.unlooked.chip == nil, "never guessed")
        #expect(Set(ListGroup.allCases.compactMap(\.chip?.color)).count == 3, "a colour each")
    }

    /// A click on a mailbox leaves the keyboard in the sidebar: the keys
    /// that act on the page work from there, the ones that act on the
    /// selected conversation do not.
    @Test func thePagesKeysWorkFromTheSidebar() {
        for key in ["g", "c", "/"] { #expect(FocusCycle.isPageKey(key), "\(key)") }
        for key in ["e", "#", "r", "u", "j", "", "gg"] { #expect(!FocusCycle.isPageKey(key), "\(key)") }
        #expect(!FocusCycle.isPageKey(nil))
    }

    /// G groups and ungroups, kept per mailbox; with no suggestions it
    /// does nothing and says why.
    @Test func groupingIsKeptPerMailboxAndRefusedWithoutSuggestions() async throws {
        let defaults = try #require(UserDefaults(suiteName: "kaluta-tests-\(UUID().uuidString)"))
        let model = AppModel(core: try CoreClient(dataDirectory: CoreClient.testScratch()), defaults: defaults)
        await model.start(openDemo: true)
        let rows = model.threads.rows
        try #require(rows.count > 3)
        #expect(model.groupingOffered && !model.isGrouped && model.groupingUnavailable != nil)
        model.toggleGrouping()
        #expect(!model.isGrouped && model.groupedMailboxes.isEmpty, "nothing to group by: the list stays by date")
        #expect(model.displayRows == rows && model.groupSections.isEmpty)

        // Triage has written a suggestion for the third conversation.
        model.triageSuggestions[rows[2].id] = TriageSuggestion(
            threadId: rows[2].id, kind: .quickReply, seconds: 30, reason: "", answers: [], answersByWriter: false,
            needsReply: true, options: [], task: nil, summary: "", category: "")
        #expect(model.groupingUnavailable == nil)
        #expect(model.listCommand(for: "g")?.unavailable == nil)
        model.toggleGrouping()
        #expect(model.isGrouped && model.displayRows.first?.id == rows[2].id)
        #expect(model.groupSections.map(\.group) == [.answer, .unlooked])
        // J from the answer crosses into the next group, and the bar says which.
        model.selectedThreadID = rows[2].id
        model.openThreads()
        #expect(model.place(title: "Inbox")?.back == "Inbox · Answer")
        model.stepConversation(by: 1)
        #expect(model.selectedThreadID == rows[0].id && model.place(title: "Inbox")?.back == "Inbox · Not looked at yet")
        // Kept per mailbox, and across launches.
        #expect(defaults.stringArray(forKey: AppModel.groupedMailboxesKey) == ["INBOX"])
        #expect(model.groupedMailboxes == ["INBOX"], "only this mailbox")
        model.toggleGrouping()
        #expect(!model.isGrouped && model.displayRows == model.threads.rows)
        #expect(defaults.stringArray(forKey: AppModel.groupedMailboxesKey) == [])
    }

    @Test func theSidebarHidesWhenTheWindowIsNarrow() {
        #expect(AppModel.hidesSidebar(width: 820) && AppModel.hidesSidebar(width: 900))
        #expect(!AppModel.hidesSidebar(width: 901) && !AppModel.hidesSidebar(width: 1200))
    }

    /// Step B5: one line where the column has the width, two where it is
    /// narrow.
    @Test func theRowTakesTheLayoutThatFits() {
        typealias Style = ThreadRowView.Style
        #expect(Style.fitting(width: 984) == .line, "a 1200-point window's column")
        #expect(Style.fitting(width: 600) == .twoLine, "an 820-point window's column")
        #expect(Style.line.height < Style.twoLine.height && Style.twoLine.height < 88)
        // About fifteen rows in a 1200 by 760 window's list (some 590 points).
        #expect(Int(590 / Style.line.height) >= 15)
        // A row lays out in each without losing its text.
        let row = ThreadRowView(frame: NSRect(x: 0, y: 0, width: 984, height: Style.line.height))
        let model = ThreadRow(id: "t", subject: "Onboarding plan", snippet: "Thanks again for the quick turnaround.",
                              lastMessageAt: 1_790_000_000_000, messageCount: 3, unreadCount: 1, hasAttachments: true,
                              isStarred: false, participants: [AddressInfo(name: "Drew Kim", email: "drew@example.com")],
                              labelIds: ["INBOX"], replied: true)
        for style in [Style.line, .twoLine] {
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

    /// Return opens the selection in place, not in a window; J moves on,
    /// archiving goes on to the next, and Esc returns with the selection
    /// where it was left.
    @Test func aConversationOpensInTheListsPlace() async throws {
        let defaults = try #require(UserDefaults(suiteName: "kaluta-tests-\(UUID().uuidString)"))
        let model = AppModel(core: try CoreClient(dataDirectory: CoreClient.testScratch()), defaults: defaults)
        await model.start(openDemo: true)
        var windows = 0
        model.openThreadWindow = { _ in windows += 1 }
        let rows = model.threads.rows
        try #require(rows.count > 3)
        model.selectedThreadID = rows[0].id
        #expect(!model.showsConversation && !model.readerShown)
        model.openThreads()
        #expect(windows == 0 && model.showsConversation && model.readerShown, "in place, no window")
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
    }

    @Test @MainActor func holdingCommandShowsTheSidebarsShortcuts() async throws {
        #expect(SidebarView.shortcut(for: "INBOX") == "⌘1")
        #expect(SidebarView.shortcut(for: "TRASH") == "⌘6")
        #expect(SidebarView.shortcut(for: "Label_7") == nil)
        // Every page of the sidebar has keys, and no two places share them.
        let pages = [AppModel.tasksMailboxID, AppModel.guideMailboxID, AppModel.factsMailboxID,
                     AppModel.contactsMailboxID, AppModel.knowsMailboxID]
        #expect(pages.map(SidebarView.shortcut) == ["⌘7", "⌘8", "⌘9", "⌃⌘C", "⌃⌘K"])
        let all = MailCommands.mailboxShortcuts.map(\.id) + pages
        #expect(Set(all.compactMap(SidebarView.shortcut)).count == all.count)
        #expect(ShortcutHints.commandAlone([.command, .capsLock]))
        #expect(!ShortcutHints.commandAlone([.command, .shift]))
        let hints = ShortcutHints()
        // A quick ⌘C: the key comes before the hold is up.
        hints.flagsChanged(.command, after: .milliseconds(40))
        hints.hide()
        try await Task.sleep(for: .milliseconds(120))
        #expect(!hints.shown)
        // Held: shown, and gone when ⌘ lifts or another modifier joins.
        hints.flagsChanged(.command, after: .milliseconds(10))
        try await Task.sleep(for: .milliseconds(150))
        #expect(hints.shown)
        hints.flagsChanged([.command, .shift])
        #expect(!hints.shown)
        hints.showNow()
        hints.flagsChanged([])
        #expect(!hints.shown)
    }

    /// ⌘+ and ⌘−: the list's text moves a step at a time, stops at the
    /// ends, is kept, and rows and headings grow with it.
    @Test @MainActor func textGrowsAndShrinksByStepsAndIsKept() async throws {
        let defaults = try #require(UserDefaults(suiteName: "kaluta-tests-\(UUID().uuidString)"))
        let model = AppModel(core: try CoreClient(dataDirectory: CoreClient.testScratch()), defaults: defaults)
        defer { TextScale.current = 1 }
        #expect(model.textScale == 1)
        let row = ThreadRowView.Style.line.height, heading = GroupHeadingView.height
        #expect(heading > row, "a group's heading is taller than a row")
        #expect(TypeRole.groupPill.pointSize > TypeRole.rowSender(unread: true).pointSize + 3)
        #expect(TypeRole.groupMeaning.pointSize > TypeRole.rowSecondary.pointSize + 2)
        model.stepText(bigger: true)
        #expect(model.textScale == 1.15 && TextScale.current == 1.15)
        #expect(ThreadRowView.Style.line.height > row && GroupHeadingView.height > heading)
        #expect(TextScale.scaled(TypeRole.rowSecondary).pointSize > TypeRole.rowSecondary.pointSize)
        #expect(defaults.double(forKey: TextScale.key) == 1.15)
        for _ in 0..<10 { model.stepText(bigger: true) }
        #expect(model.textScale == TextScale.steps.last && model.textStep(bigger: true) == nil)
        for _ in 0..<10 { model.stepText(bigger: false) }
        #expect(model.textScale == TextScale.steps.first && model.textStep(bigger: false) == nil)
        #expect(TextScale.step(nearest: 0) == 1 && TextScale.step(nearest: 1.31) == 1.3 && TextScale.step(nearest: 9) == 1.75)
        model.textScale = 1
    }
}
