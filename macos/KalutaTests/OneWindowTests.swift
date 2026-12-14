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
