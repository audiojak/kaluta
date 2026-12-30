import SwiftUI
import Testing
@testable import Kaluta

/// Workflows (spec §14.13): one command layer, keys that mean the same in
/// every workflow, and the session's counts.
@MainActor
struct WorkflowTests {
    @Test func everyKeyMeansOneCommand() {
        let keys: [(KeyEquivalent, String, EventModifiers, WorkflowCommand?)] = [
            (.return, "\r", [], .primary),
            (.return, "\r", .command, .send),
            (.return, "\r", [.command, .option], .sendKeepTask),
            // Enter is Return, everywhere.
            (.enter, "\u{3}", [], .primary),
            (.enter, "\u{3}", .command, .send),
            (.enter, "\u{3}", [.command, .option], .sendKeepTask),
            (.delete, "", [], .reject),
            (.escape, "", [], .back),
            (KeyEquivalent("e"), "e", [], .done),
            (KeyEquivalent("E"), "E", .shift, .done),
            (KeyEquivalent("t"), "t", [], .task),
            (KeyEquivalent("l"), "l", [], .later),
            (KeyEquivalent("s"), "s", [], .skip),
            (KeyEquivalent("r"), "r", [], .replyNow),
            (KeyEquivalent("o"), "o", [], .openInFull),
            (KeyEquivalent("w"), "w", [], .edit),
            (KeyEquivalent("g"), "g", [], .openInGmail),
            (KeyEquivalent("a"), "a", [], .replyAll),
            (KeyEquivalent("i"), "i", [], .backToInbox),
            (KeyEquivalent("c"), "c", [], .copyCode),
            (KeyEquivalent("f"), "f", [], .forward),
            (KeyEquivalent("p"), "p", [], .previousMessage),
            (KeyEquivalent("n"), "n", [], .nextMessage),
            (KeyEquivalent("?"), "?", .shift, .showKeys),
            (KeyEquivalent("2"), "2", [], .pick2),
            (KeyEquivalent("/"), "/", [], .tellKaluta),
            // ⌘E clears a reading bucket; another modifier makes it a menu key.
            (KeyEquivalent("e"), "e", .command, .clearBucket),
            (KeyEquivalent("e"), "e", [.command, .shift], nil),
            (KeyEquivalent("m"), "m", [.command, .shift], .ownWords),
            (KeyEquivalent("a"), "a", [.command, .shift], .attach),
            (KeyEquivalent("c"), "c", [.command, .shift], .addCc),
            // ⌘/ goes to the field under the email; / alone is typed there.
            (KeyEquivalent("/"), "/", .command, .tellChange),
            (KeyEquivalent("m"), "m", [], .note),
            // The campaigns' round: where a reply puts its person.
            (KeyEquivalent("y"), "y", [], .markAgreed),
            (KeyEquivalent("x"), "x", [], .markStop),
            (KeyEquivalent("z"), "z", [], nil),
        ]
        for (key, characters, modifiers, expected) in keys {
            #expect(WorkflowCommand.command(key: key, characters: characters, modifiers: modifiers) == expected,
                    "\(characters) \(modifiers)")
        }
    }

    @Test func everyCommandHasASpokenNameInEveryWorkflow() {
        for kind in WorkflowKind.all {
            let names = WorkflowCommand.allCases.map { $0.title(in: kind) }
            #expect(names.allSatisfy { !$0.isEmpty }, "\(kind)")
            #expect(Set(names).count == names.count, "names are unique within \(kind): \(names)")
        }
        // The same key, the workflow's own word.
        #expect(WorkflowCommand.done.title(in: .triage) == "Archive")
        #expect(WorkflowCommand.done.title(in: .waiting) == "Let it go")
        #expect(WorkflowCommand.later.title(in: .tasks) == "Tomorrow")
        #expect(WorkflowCommand.done.keyLabel == "E")
        // In an item Return is Reply: a nudge is one.
        #expect(WorkflowCommand.replyNow.keyLabel == "Return")
        #expect(WorkflowCommand.replyNow.title(in: .triage) == "Reply")
        #expect(WorkflowCommand.replyNow.title(in: .waiting) == "Nudge")
        // Teach Kaluta: E accepts, W edits, O shows the evidence.
        #expect(WorkflowCommand.done.title(in: .teach) == "Accept")
        #expect(WorkflowCommand.edit.keyLabel == "W")
        #expect(WorkflowCommand.discard.keyLabel == "⌘." && WorkflowCommand.discard.title(in: .waiting) == "Discard")
        #expect(WorkflowCommand.openInFull.title(in: .teach) == "Show the evidence")
    }

    /// Triage takes a suggestion with its own button's key, never Return
    /// unless it is a reply.
    @Test func aTriageSuggestionIsTakenByItsOwnKey() {
        func suggestion(_ kind: TriageKind) -> TriageSuggestion {
            TriageSuggestion(threadId: "t", kind: kind, seconds: nil, reason: "", answers: [], answersByWriter: false, needsReply: false, options: [], task: nil, summary: "",
                             category: "")
        }
        #expect(AppModel.triageCommand(suggestion(.quickReply)) == .replyNow)
        #expect(AppModel.triageCommand(suggestion(.task)) == .task)
        #expect(AppModel.triageCommand(suggestion(.archive)) == .done)
        #expect(AppModel.triageCommand(suggestion(.leave)) == .later)
        #expect(KeyEquivalent.enter.isReturn && KeyEquivalent.return.isReturn && !KeyEquivalent.space.isReturn)
    }

    /// The Triage card (spec §14.13): the people the user writes to by
    /// name, how many others, and why a conversation is worth a look.
    /// The mail window's sidebar names a set left part done.
    @Test func theSidebarNamesAnOpenWorkflow() {
        #expect(SidebarView.openWorkflow(nil) == nil)
        #expect(SidebarView.openWorkflow(title: "Tasks", decided: 1, total: 3, writing: false) == "Tasks · 2 of 3")
        #expect(SidebarView.openWorkflow(title: "Replies", decided: 2, total: 3, writing: true)
            == "Replies · 3 of 3 · a reply unfinished")
    }

    /// Before Kaluta has looked at the sent mail, an empty Waiting card
    /// says "not checked", not "nothing waiting".
    @Test func waitingSaysWhenSentMailIsStillToCheck() {
        func waiting(_ count: UInt32, unchecked: UInt32) -> WorkflowSummary {
            WorkflowSummary(kind: .waiting, count: count, estimateSecs: 0, preview: [], later: unchecked, inProgress: false,
                            people: [], peopleMore: 0, fromOthers: 0, worth: [])
        }
        #expect(WorkflowCard.detail(waiting(0, unchecked: 12)) == "Not checked yet · 12 sent emails still to check")
        #expect(WorkflowCard.detail(waiting(0, unchecked: 0)) == "Nothing waiting")
        #expect(WorkflowCard.detail(waiting(3, unchecked: 1)) == "3 with no answer · 1 sent email still to check")
        #expect(WorkflowCard.detail(waiting(3, unchecked: 0)) == "3 with no answer")
    }

    @Test func theTriageCardNamesThePeopleTheUserKnows() {
        func summary(_ people: [String], more: UInt32, others: UInt32) -> WorkflowSummary {
            WorkflowSummary(kind: .triage, count: 22, estimateSecs: 0, preview: [], later: 0, inProgress: false,
                            people: people, peopleMore: more, fromOthers: others, worth: [])
        }
        #expect(TriageCardText.from(summary(["Eric Koziol", "Sam Rivera", "Morgan Okafor", "Ann Bell"], more: 2,
                                            others: 17))
            == "From Eric Koziol, Sam Rivera, Morgan Okafor, Ann Bell and 2 others you know · 17 from others")
        #expect(TriageCardText.from(summary(["Eric Koziol", "Sam Rivera"], more: 0, others: 0))
            == "From Eric Koziol and Sam Rivera")
        #expect(TriageCardText.from(summary([], more: 0, others: 5)) == "From no one you write to yet")
        #expect(TriageCardText.from(summary([], more: 0, others: 0)) == nil)

        let now = DueDay.date("2026-10-14")!
        #expect(TriageCardText.reasons([.answersYou, .due(day: "2026-10-15"), .toYouAlone], now: now)
            == "answers you · due tomorrow · to you alone")
        #expect(TriageCardText.dueWords("2026-10-16", now: now) == now.addingTimeInterval(2 * 86_400)
            .formatted(.dateTime.weekday(.wide)))
        #expect(TriageCardText.reasons([], now: now) == nil)
    }

    /// Triage shows a long email's summary; a short one reads as it is.
    @Test func aLongEmailInTriageShowsItsSummary() {
        let s = TriageSuggestion(threadId: "t", kind: .archive, seconds: nil, reason: "", answers: [], answersByWriter: false, needsReply: false, options: [], task: nil,
                                 summary: "Facebook lets you type what your feed shows.", category: "newsletter")
        let long = String(repeating: "A newsletter line. ", count: 60)
        #expect(WorkflowItemView.triageSummary(s, text: long) == s.summary)
        #expect(WorkflowItemView.triageSummary(s, text: "Short and sweet.") == nil)
        #expect(WorkflowItemView.triageSummary(nil, text: long) == nil)
        // What kind of email it is, beside its sender.
        #expect(WorkflowItemView.categoryTitle(s) == "Newsletter")
        #expect(WorkflowItemView.categoryTitle(nil) == nil)
        #expect(WorkflowCommand.openInFull.title(in: .triage) == "Open the email")
        #expect(WorkflowCommand.openInFull.title(in: .replies) == "Open the email")
        #expect(WorkflowCommand.openInFull.title(in: .reading) == "Open in full")
    }

    /// A workflow's email is one message's page: the reader's policy, its
    /// own sheet kept to its container, a page that blends into the card.
    @Test func aWorkflowEmailIsTheMessageOnItsOwn() {
        let page = EmailDocument.single("<style>@scope{p{color:red}}</style><p>Hi</p>", isDark: false)
        #expect(page.contains(EmailDocument.contentSecurityPolicy))
        #expect(page.contains(#"<div class="body"><style>@scope"#), "the email's sheet scoped to its own container")
        #expect(page.contains("background: transparent"))
        #expect(EmailDocument.single(#"<p style="color:#333">x</p>"#, isDark: true).contains(#"class="body paper""#))
    }

    /// Written to the sender since, elsewhere: the line says so.
    @Test func theWrittenSinceLineSaysWhenAndWhere() {
        let now = DueDay.date("2026-10-14")!
        let oct5 = Int64(DueDay.date("2026-10-05")!.timeIntervalSince1970 * 1000)
        let one = WrittenSince(threadId: "t", subject: "Re: ORCA renewal", at: oct5, count: 1)
        #expect(WrittenSinceLine.words(one, name: "Melissa Brown", now: now)
            == "You wrote to Melissa Brown on \(DueDay.date("2026-10-05")!.formatted(.dateTime.month(.abbreviated).day())) · Re: ORCA renewal")
        let three = WrittenSince(threadId: "t", subject: "", at: oct5, count: 3)
        #expect(WrittenSinceLine.words(three, name: "Ann", now: now).hasSuffix("· (no subject) and 2 more"))
    }

    /// Reply all reaches everyone on the email but the user; the card says
    /// who else it went to.
    @Test func replyAllReachesEveryoneElseOnTheEmail() {
        func address(_ email: String, _ name: String? = nil) -> AddressInfo { AddressInfo(name: name, email: email) }
        let peter = MessageInfo.sample(from: address("peter@thinkspace.com", "Peter Chee"),
                                       to: [address("aniket@skillsheet.me", "Aniket")],
                                       cc: [address("john@actual.ai")])
        let own: Set<String> = ["john@actual.ai"]
        #expect(AppModel.others(on: peter, own: own).map(\.email) == ["aniket@skillsheet.me"])
        #expect(AppModel.replyRecipients(peter, all: false, own: own).map(\.email) == ["peter@thinkspace.com"])
        #expect(AppModel.replyRecipients(peter, all: true, own: own).map(\.email)
            == ["peter@thinkspace.com", "aniket@skillsheet.me"])
        #expect(WorkflowItemView.recipientsLine(peter, own: own) == "To: Aniket · Cc: Me")
        let toMe = MessageInfo.sample(from: address("ann@example.com"), to: [address("john@actual.ai")], cc: [])
        #expect(WorkflowItemView.recipientsLine(toMe, own: own) == nil, "to the user alone: no line")
        #expect(AppModel.others(on: toMe, own: own).isEmpty, "no Reply all")
    }

    /// The conversation's line on the card: how many, and who wrote them.
    @Test func theConversationLineCountsTheMessagesAndNamesWhoWrote() {
        func message(_ email: String, _ name: String?, mine: Bool = false) -> MessageInfo {
            var m = MessageInfo.sample(from: AddressInfo(name: name, email: email), to: [], cc: [])
            m.isSentByMe = mine
            return m
        }
        let own: Set<String> = ["john@actual.ai"]
        let paul = message("paul@example.com", "Paul Allen")
        let me = message("john@actual.ai", "John Kennedy", mine: true)
        let sevilla = message("ps@example.com", "")
        #expect(ConversationStack.summary([paul, me, paul, sevilla], earlierOnly: true, own: own)
            == "4 earlier messages · Paul Allen, you, ps@example.com")
        #expect(ConversationStack.summary([me], earlierOnly: false, own: own) == "1 other message · you")
        let many = (1...5).map { message("p\($0)@example.com", "P\($0)") }
        #expect(ConversationStack.summary(many, earlierOnly: true, own: own).hasSuffix("P1, P2, P3 + 2"))
        #expect(ConversationStack.sender(me, own: own, capitalized: true) == "You")
    }

    /// ? lists what the screen offers, grouped, named as its buttons are.
    @Test func theKeyListGroupsWhatTheScreenOffers() {
        func act(_ c: WorkflowCommand, _ title: String? = nil) -> WorkflowAction {
            WorkflowAction(command: c, title: title ?? c.title(in: .triage))
        }
        let actions = [act(.replyNow, "Reply to Jordan"), act(.task), act(.done), act(.skip), act(.openInFull),
                       act(.forward), act(.nextMessage), act(.conversation), act(.previousMessage), act(.openInGmail)]
        let groups = WorkflowKeys.groups(actions, writing: false, loadImages: true)
        #expect(groups.map(\.title) == ["Decide", "The email", "The conversation", "Getting around"])
        #expect(groups[0].keys.first == WorkflowKey(key: "Return, R", title: "Reply to Jordan"))
        #expect(groups[1].keys.map(\.key) == ["O", "F", "G", "⇧⌘I"])
        #expect(groups[2].keys.map(\.key) == ["C", "P", "N"], "in the order the line shows them")
        #expect(groups[3].keys.first == WorkflowKey(key: "Esc", title: "Back to Mail"))
        let writing = WorkflowKeys.groups([act(.send), act(.back, "Cancel")], writing: true, loadImages: false)
        #expect(writing.map(\.title) == ["Decide", "Getting around"])
        #expect(writing.last?.keys.first?.title == "Cancel")
    }

    /// P goes back through the conversation from the card's email, N
    /// forward to it again; neither goes past the ends.
    @Test func pAndNStepThroughTheConversation() {
        #expect(AppModel.steppedIndex(nil, by: -1, count: 3) == 2, "P from the card: the message before it")
        #expect(AppModel.steppedIndex(2, by: -1, count: 3) == 1)
        #expect(AppModel.steppedIndex(0, by: -1, count: 3) == 0, "the first stays")
        #expect(AppModel.steppedIndex(1, by: 1, count: 3) == 2)
        #expect(AppModel.steppedIndex(2, by: 1, count: 3) == nil, "N past the last: the card's email")
        #expect(AppModel.steppedIndex(nil, by: 1, count: 3) == nil)
    }

    /// Answering an earlier message, Reply says whose.
    @Test func replyNamesWhoseEarlierMessageItAnswers() {
        func message(_ email: String, _ name: String?, mine: Bool = false) -> MessageInfo {
            var m = MessageInfo.sample(from: AddressInfo(name: name, email: email), to: [], cc: [])
            m.isSentByMe = mine
            return m
        }
        let own: Set<String> = ["john@actual.ai"]
        #expect(AppModel.firstName(message("jt@example.com", "Jordan Timmermann"), own: own) == "Jordan")
        #expect(AppModel.firstName(message("jt@example.com", nil), own: own) == "jt@example.com")
        var mine = message("john@actual.ai", "John Kennedy", mine: true)
        mine.to = [AddressInfo(name: "Taylor Chen", email: "taylor@example.com")]
        #expect(AppModel.firstName(mine, own: own) == "Taylor", "a reply to the user's own goes to whom it went to")
    }

    @Test func theStartScreenOrdersTheEightWithTheirKeys() {
        #expect(WorkflowKind.all.map(\.number) == Array(1...8))
        // Follow-ups last (spec §14.14): the seven keep their keys.
        #expect(WorkflowKind.all.first == .triage && WorkflowKind.all[6] == .teach && WorkflowKind.all.last == .followups)
    }

    @Test func aSessionCountsWhatIsLeft() {
        let items = ["thread:a", "thread:b", "thread:c"].enumerated().map { i, key in
            WorkflowItem(key: key, threadId: String(key.dropFirst(7)), taskId: nil, decision: i == 0 ? "archive" : nil)
        }
        let session = WorkflowSession(set: WorkflowSet(id: 1, kind: .triage, items: items, startedAt: 0, resumed: false))
        #expect(session.current?.key == "thread:b")
        #expect(session.progress == "2 of 3")
        #expect(session.whatsLeft(secondsPerItem: 30) == "2 of 3 left, about 1 minute.")
        session.score = WorkflowScore(kind: .triage, decided: 3, items: 3, millis: 9_000, counts: [])
        #expect(session.progress == "3 of 3")
    }

    /// Skip moves an item to the end; with one item left there is no end
    /// to move it to, so the set ends and says what it left.
    @Test func skippingTheLastItemEndsTheSetAndSaysWhatIsLeft() {
        func session(decided: Int) -> WorkflowSession {
            let items = ["thread:a", "thread:b", "thread:c"].enumerated().map { i, key in
                WorkflowItem(key: key, threadId: String(key.dropFirst(7)), taskId: nil, decision: i < decided ? "archive" : nil)
            }
            return WorkflowSession(set: WorkflowSet(id: 1, kind: .triage, items: items, startedAt: 0, resumed: false))
        }
        #expect(!session(decided: 1).onLastItem, "two left: Skip goes on to the other")
        let last = session(decided: 2)
        #expect(last.onLastItem)
        last.score = WorkflowScore(kind: .triage, decided: 2, items: 3, millis: 9_000, counts: [])
        #expect(WorkflowEndView.headline(last) == "1 left for later.")
        last.score = WorkflowScore(kind: .triage, decided: 3, items: 3, millis: 9_000, counts: [])
        #expect(WorkflowEndView.headline(last) == "Everything new is decided.")
    }

    /// A reply copies the people the user adds (⇧⌘C), once each, after
    /// whoever the reply copies already.
    @Test func aReplyCopiesThePeopleAdded() {
        let writer = WorkflowWriter(threadID: "t", messageID: "m", replyAll: false, taskID: nil, email: "Can you come?")
        #expect(WorkflowCommand.addCc.keyLabel == "⇧⌘C" && WorkflowCommand.addCc.title(in: .triage) == "Add Cc")
        writer.askForCc()
        writer.ccText = "not an address"
        #expect(!writer.takeTypedCc() && writer.cc.isEmpty)
        writer.ccText = "Jenn Park <jenn@example.com>"
        #expect(writer.takeTypedCc() && writer.ccText.isEmpty)
        writer.addCc(AddressInfo(name: nil, email: "JENN@example.com"))
        #expect(writer.cc.map(\.email) == ["jenn@example.com"], "once per address")
        // Nothing typed is fine; an empty line closes, one with people stays.
        #expect(writer.takeTypedCc())
        writer.closeCcIfEmpty()
        #expect(writer.showsCc)
        writer.removeCc("jenn@example.com")
        writer.closeCcIfEmpty()
        #expect(!writer.showsCc)
        // On the draft: after its own Cc, and nobody already on To or Cc.
        let david = AddressInfo(name: "David", email: "david@example.com")
        let sam = AddressInfo(name: nil, email: "sam@example.com")
        let jenn = AddressInfo(name: "Jenn Park", email: "jenn@example.com")
        let copied = WorkflowWriter.copied([jenn, david, AddressInfo(name: nil, email: "Sam@example.com")], to: [david], cc: [sam])
        #expect(copied.map(\.email) == ["sam@example.com", "jenn@example.com"])
    }

    @Test func aMissingSuggestionSaysWhyOnceItIsKnown() {
        #expect(TriageSuggestionLine.missing(looked: false, agentReady: true) == nil, "not looked up yet: nothing")
        #expect(TriageSuggestionLine.missing(looked: true, agentReady: true) == "Kaluta has not looked at this one yet")
        #expect(TriageSuggestionLine.missing(looked: true, agentReady: false)?.contains("no agent is ready") == true)
        #expect(WorkflowHeader(kind: .triage, progress: "1 of 2") {}.backTitle == "Today", "it goes to Today")
    }

    @Test func triageNamesTheGroupOnScreenAndWhereInItItIs() {
        let item = { (key: String, group: TriageGroup?, decision: String?) in
            WorkflowItem(key: "thread:\(key)", threadId: key, taskId: nil, decision: decision, group: group)
        }
        let items = [item("r", .due, "archive"), item("a", .worth, "archive"), item("b", .worth, nil),
                     item("c", .worth, nil), item("p", .people, nil), item("n", .automated, nil)]
        let session = WorkflowSession(set: WorkflowSet(id: 1, kind: .triage, items: items, startedAt: 0, resumed: false))
        #expect(session.groupLine == "Worth a look · 2 of 3")
        #expect(TriageGroup.due.title == "Due again" && TriageGroup.people.title == "From people")
        // Without groups (other workflows), nothing.
        let plain = WorkflowSession(set: WorkflowSet(id: 2, kind: .replies, items: [item("x", nil, nil)],
                                                     startedAt: 0, resumed: false))
        #expect(plain.groupLine == nil)
        session.score = WorkflowScore(kind: .triage, decided: 6, items: 6, millis: 0, counts: [])
        #expect(session.groupLine == nil, "not at the end")
    }

    @Test func anEmailReadsAsParagraphsWithoutItsQuotedHistory() {
        let text = "Hi Jo,\nCan you do Thursday?\nSam\nOn an earlier day, Jo wrote:\n> Hello"
        #expect(AppModel.readingText(text) == "Hi Jo,\n\nCan you do Thursday?\n\nSam")
        let spaced = "Hi Jo,\n\nFirst line\nsecond line.\n\nSam"
        #expect(AppModel.readingText(spaced) == "Hi Jo,\n\nFirst line\nsecond line.\n\nSam")
        // Outlook's quoted history, and the ellipsis left where it folds.
        let outlook = "John - sorry for the delay.\n\nThanks,\nEric\n\n...\nFrom: John Kennedy <john@actual.ai>\n"
            + "Date: Thursday, October 8, 2026 at 16:02\nTo: Koziol, Eric\nSubject: Re: Times\n\nHi Eric,"
        #expect(AppModel.readingText(outlook) == "John - sorry for the delay.\n\nThanks,\nEric")
        let original = "Yes, Tuesday.\n\n-----Original Message-----\nFrom: Ann\nSent: Monday"
        #expect(AppModel.readingText(original) == "Yes, Tuesday.")
        let ruled = "Works for me.\n________________________________\nFrom: Ann\nSent: Monday\nTo: Jo"
        #expect(AppModel.readingText(ruled) == "Works for me.")
        // A "From:" line in the body itself stays.
        let body = "From: the board, a note.\nWe meet Friday."
        #expect(AppModel.readingText(body) == "From: the board, a note.\n\nWe meet Friday.")
    }

    @Test func aDecidedItemLeavesByItsVerb() {
        #expect(WorkflowExit.of("archive") == .left && WorkflowExit.of("done") == .left)
        #expect(WorkflowExit.of("reply") == .right)
        #expect(WorkflowExit.of("task") == .down)
        #expect(WorkflowExit.of("leave") == .up && WorkflowExit.of("later") == .up)
        #expect(WorkflowExit.left.offset.width < 0 && WorkflowExit.down.offset.height > 0)
    }

    @Test func theChordIsStrummedAndFades() {
        let samples = WorkflowSound.chord()
        let rate = WorkflowSound.sampleRate
        #expect(samples.count == Int(WorkflowSound.seconds * rate))
        #expect(abs((samples.map(abs).max() ?? 0) - WorkflowSound.peak) < 0.001, "scaled to its peak")
        #expect(samples.last == 0, "it ends in silence")
        // The strum starts at once.
        let step = Int(WorkflowSound.strum / 3 * rate)
        let first = samples[0..<step]
        #expect(first.contains { $0 != 0 })
        // Loud at the start, quiet after a second.
        let early = samples[0..<Int(0.2 * rate)].map(abs).max() ?? 0
        let late = samples[Int(1.0 * rate)..<Int(1.1 * rate)].map(abs).max() ?? 0
        #expect(late < early / 4)
    }

    @Test func theReviewMarksTheWordsOfWhatTheUserToldKaluta() {
        let pair = AnalysisPairInfo(compositionId: 1, createdAt: 0, agent: nil, kind: "reply", subject: "Logs", to: [],
                                    instruction: "Keep it short, no exclamation marks", aiText: nil, sentText: nil,
                                    sentQuote: "", aiQuote: "", askedQuote: "no exclamation marks")
        let told = AnalysisPairCard.told(pair)
        #expect(String(told.characters) == "You told Kaluta: Keep it short, no exclamation marks")
        let marked = told.runs.filter { $0.inlinePresentationIntent == .stronglyEmphasized }
        #expect(marked.map { String(told[$0.range].characters) } == ["no exclamation marks"])
    }

    @Test func anEmailsQuestionsGiveStartersForTheAnswer() {
        let email = "Hi Jo,\n\nQA signed off this morning. Are we go for Tuesday, or do you want to push to Thursday?\n\nAvery"
        let questions = WritingText.questions(in: email)
        #expect(questions == ["Are we go for Tuesday, or do you want to push to Thursday?"])
        #expect(WritingText.starters(for: questions) == ["Go for Tuesday", "Push to Thursday"], "a choice gives its options")
        #expect(WritingText.starters(for: ["Do you want to meet them once more, or should I start on the offer?"])
            == ["Meet them once more", "Start on the offer"])
        #expect(WritingText.starters(for: ["Can you do Thursday at 2pm for the board prep with Avery?"]) == ["Yes", "No"])
        #expect(WritingText.starters(for: ["What time works?"]).isEmpty)
        let marked = WritingText.highlighted(email, questions: questions, tint: .yellow)
        #expect(marked.runs.filter { $0.backgroundColor != nil }.count == 1)
    }

    @Test func theWriterPicksAnAnswerOrTakesWhatTheUserSays() async throws {
        let answers = [WorkflowWriter.Answer(label: "Yes, Thursday", text: "Thursday works."),
                       WorkflowWriter.Answer(label: "Friday instead", text: "Could we do Friday?")]
        let writer = WorkflowWriter(threadID: "t", messageID: "m", replyAll: false, taskID: nil,
                                    email: "Can you do Thursday?", answers: answers)
        #expect(writer.step == .choose)
        writer.pick(1)
        #expect(writer.step == .final && writer.text == "Could we do Friday?" && writer.said == "Chose: Friday instead")
        writer.changeWhatISaid()
        #expect(writer.step == .choose && writer.field.isEmpty)
        writer.tellKaluta()
        #expect(writer.step == .say)

        // No agent ready: the user's words are the email (Write it yourself).
        let model = AppModel(core: try CoreClient(dataDirectory: CoreClient.testScratch()))
        writer.field = "Thursday is fine, see you then."
        await writer.write(model: model)
        #expect(writer.step == .final && writer.text == "Thursday is fine, see you then." && writer.aiText == nil)
        #expect(writer.said == "Thursday is fine, see you then.")
        writer.changeWhatISaid()
        #expect(writer.field == "Thursday is fine, see you then.", "Change brings back what was said")
    }

    @Test func theWritingScreenReadsAsTheUserDidIt() {
        #expect(WorkflowWriteView.preview("Hi Sam,\n\nYes, that works.\n\nJo") == "Hi Sam, Yes, that works. Jo")
        #expect(WorkflowWriteView.saidLine("Chose: Yes") == "You chose: Yes")
        #expect(WorkflowWriteView.saidLine("Tuesday works") == "You said: Tuesday works")
        #expect(WorkflowWriteView.askTitle(.tasks) == "What did you decide?")
    }

    @Test func triageSaysWhatKalutaSuggests() {
        let reply = TriageSuggestion(threadId: "t", kind: .quickReply, seconds: 18, reason: "", answers: [], answersByWriter: false, needsReply: false, options: [], task: nil,
                                     summary: "", category: "")
        #expect(TriageSuggestionLine.verb(reply) == "Quick reply · about 20 seconds")
        let task = TriageSuggestion(threadId: "t", kind: .task, seconds: nil, reason: "", answers: [], answersByWriter: false, needsReply: false, options: [], task: nil,
                                    summary: "", category: "")
        #expect(TriageSuggestionLine.verb(task) == "Make a task")
    }

    @Test func aWaitSaysHowLongAndHowItEnded() {
        let now = Date(timeIntervalSince1970: 1_791_000_000)
        let since = Calendar.current.date(byAdding: .day, value: -9, to: now)!
        let wait = WaitingInfo(threadId: "t", who: "Hayden", answeredBy: [], bounced: false,
                               since: Int64(since.timeIntervalSince1970 * 1000),
                               reason: "", nudges: [], state: "waiting")
        // A delivery failure is said, and who has answered of several.
        var back = wait
        back.bounced = true
        back.answeredBy = ["Ana", "Ben"]
        #expect(WaitingLine.standing(wait) == nil)
        #expect(WaitingLine.standing(back) == "A delivery failure came back · Ana and Ben answered")
        #expect(WorkflowRail.detail(back, WorkflowItem(key: "thread:t", threadId: "t", taskId: nil, decision: nil), now: now)
                == "Bounced · 9 days")
        #expect(WaitingLine.waited(wait, now: now) == "9 days")
        let item = { (d: String?) in WorkflowItem(key: "thread:t", threadId: "t", taskId: nil, decision: d) }
        #expect(WorkflowRail.detail(wait, item(nil), now: now) == "9 days")
        #expect(WorkflowRail.detail(wait, item("answered"), now: now) == "Answered · off the list")
        #expect(WorkflowRail.detail(wait, item("nudged"), now: now) == "Nudged")
        #expect(WorkflowEndView.words("later", count: 2, kind: .waiting) == "to check again")
    }

    @Test func aReadingItemBelongsToItsDueBucket() {
        let items = ["a", "b", "c"].map { WorkflowItem(key: "thread:\($0)", threadId: $0, taskId: nil, decision: nil) }
        let session = WorkflowSession(set: WorkflowSet(id: 1, kind: .reading, items: items, startedAt: 0, resumed: false))
        session.reading = ReadingReport(sortedThisWeek: 5, buckets: [
            ReadingBucket(id: "daily", title: "Daily", labelId: "L1", cadence: "daily", dueToday: true,
                          verb: "Act on what needs you", threadIds: ["a"], subjects: ["A"]),
            ReadingBucket(id: "news", title: "Newsletters", labelId: "L2", cadence: "weekly", dueToday: true,
                          verb: "Read, then clear", threadIds: ["b", "c"], subjects: ["B", "C"]),
            ReadingBucket(id: "events", title: "Events", labelId: "L3", cadence: "weekly", dueToday: false,
                          verb: "", threadIds: ["c"], subjects: ["C"]),
        ])
        #expect(session.bucket(of: items[0])?.id == "daily")
        #expect(session.bucket(of: items[2])?.id == "news", "a bucket not due today does not claim it")
        #expect(WorkflowRail.readingDetail(WorkflowItem(key: "thread:b", threadId: "b", taskId: nil, decision: "inbox"))
            == "Back in the Inbox")
        #expect(WorkflowEndView.words("kept", count: 1, kind: .reading) == "kept for later")
    }

    @Test func teachKalutaPutsRoutineChangesFirstGroupedByKind() throws {
        let model = AppModel(core: try CoreClient(dataDirectory: CoreClient.testScratch()))
        model.routineProposals = [
            RoutineProposalInfo(id: 7, statement: "Leave mail from news@example.com in the Inbox",
                                rule: "Mail from news@example.com: leave it in the Inbox", op: "leave_alone",
                                evidence: [RoutineEvidence(threadId: "t", subject: "Issue 42", bucket: "2-Weekly", at: 0, reason: "")]),
        ]
        model.enterReview(.teach)
        #expect(model.reviewMode == .teach)
        #expect(model.reviewItems.first?.tag == "routine:7" && model.reviewItems.first?.group == "Sorting routine")
        #expect(model.reviewSelection == "routine:7")
        #expect(model.reviewIsWaiting("routine:7"))
        #expect(ReviewQueueView.groups(model.reviewItems).first == "Sorting routine")
        #expect(AppModel.routineCaption(model.routineProposals[0]).contains("1 conversation you moved back"))
        model.leaveReview()
        #expect(model.reviewMode == nil && model.teachSelection == nil)
    }

    @Test func agentsItemsAreReadFromTheirKeys() throws {
        let model = AppModel(core: try CoreClient(dataDirectory: CoreClient.testScratch()))
        let items = ["action:42", "code:scout/in:fake1", "run:routine-1/9"].map {
            WorkflowItem(key: $0, threadId: nil, taskId: nil, decision: nil)
        }
        let session = WorkflowSession(set: WorkflowSet(id: 1, kind: .agents, items: items, startedAt: 0, resumed: false))
        session.agentsWork = AgentsWork(codes: [
            AgentCode(accountId: "scout", mailbox: "scout@agents.example", messageId: "in:fake1",
                      from: "Example Journals", subject: "Your verification code", code: "482913",
                      receivedAt: 0, expiresAt: nil),
        ], sentOnTheirOwn: [AgentSent(accountId: "scout", mailbox: "scout@agents.example", count: 2)], since: 0)
        if case .elsewhere = model.agentItem(items[0], in: session) {} else { Issue.record("an unknown action is elsewhere") }
        if case let .code(code) = model.agentItem(items[1], in: session) { #expect(code.code == "482913") }
        else { Issue.record("the code") }
        if case let .run(routine, run) = model.agentItem(items[2], in: session) { #expect(routine == "routine-1" && run == 9) }
        else { Issue.record("the run") }
        #expect(AgentItemView.spaced("482913") == "482 913")
        #expect(model.workflowPill(session) == "Agent mailboxes sent 2 on their own")
    }

    @Test func anAgentsDraftIsEditedAboveItsQuote() {
        let text = "Hi Morgan,\nYes to two years.\nJo\nOn 2026-10-12, Morgan Okafor wrote:\nHi Jo,\nCan you?"
        let (reply, quote) = AppModel.splitQuote(text)
        #expect(reply == "Hi Morgan,\nYes to two years.\nJo")
        #expect(quote.hasPrefix("On 2026-10-12, Morgan Okafor wrote:"))
        #expect(AppModel.splitQuote("Just a note").quote.isEmpty)
    }

    @Test func turningOnTheOfferedWorkflowsOpensWhatsNext() throws {
        let model = AppModel(core: try CoreClient(dataDirectory: CoreClient.testScratch()),
                             defaults: UserDefaults(suiteName: "kaluta-tests-\(UUID().uuidString)")!)
        model.showMail()
        #expect(!model.workflowsOfferable, "no agent found yet: nothing to offer")
        model.finishTip(.workflows, accept: true)
        #expect(model.workflowsEnabled && model.home == .start)
        #expect(!model.workflowsOfferable, "on already")
    }

    @Test func anAccountsAgentsAreFoundWhenItOpens() async throws {
        let model = AppModel(core: try CoreClient(dataDirectory: CoreClient.testScratch()),
                             defaults: UserDefaults(suiteName: "kaluta-tests-\(UUID().uuidString)")!)
        await model.start(openDemo: true)
        // Nothing asked for an agent: the account's own store looks anyway,
        // so the agent bar does not stay on "Looking for Claude…".
        for _ in 0..<200 where model.agent.providers.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(!model.agent.providers.isEmpty)
    }

    /// Forward (F) in a workflow: whom to, parsed as typed, each once.
    @Test func aForwardTakesItsRecipientsAsTyped() {
        #expect(WorkflowWriter.address(from: " ann@example.com ")?.email == "ann@example.com")
        let named = WorkflowWriter.address(from: "Ann Lee <ann@example.com>")
        #expect(named?.name == "Ann Lee" && named?.email == "ann@example.com")
        #expect(WorkflowWriter.address(from: "ann") == nil)
        #expect(WorkflowWriter.address(from: "ann@") == nil)
        #expect(WorkflowWriter.address(from: "ann lee@example.com") == nil)
        let writer = WorkflowWriter(threadID: "t", messageID: "m", replyAll: false, taskID: nil, email: "",
                                    forwarding: true)
        #expect(writer.step == .forward)
        writer.recipientText = "Ann@Example.com"
        #expect(writer.takeTypedRecipient() && writer.recipients.map(\.email) == ["Ann@Example.com"])
        writer.addRecipient(AddressInfo(name: "Ann", email: "ann@example.com"))
        #expect(writer.recipients.count == 1, "once per address")
        writer.recipientText = "not an address"
        #expect(!writer.takeTypedRecipient())
        writer.recipientText = ""
        #expect(writer.takeTypedRecipient(), "nothing typed is fine")
        writer.removeRecipient("ANN@example.com")
        #expect(writer.recipients.isEmpty)
    }

    /// The names offered under To show their addresses, and ↑↓ or Tab and
    /// ⇧Tab go round them.
    @Test func aForwardsNamesShowTheirAddressesAndGoRound() {
        let named = WorkflowWriteView.offered(AddressInfo(name: "Austin Born", email: "austin@example.com"))
        #expect(named.title == "Austin Born" && named.address == "austin@example.com")
        let bare = WorkflowWriteView.offered(AddressInfo(name: " ", email: "a@example.com"))
        #expect(bare.title == "a@example.com" && bare.address == nil)
        #expect(WorkflowWriteView.nextPick(0, count: 3, back: false) == 1)
        #expect(WorkflowWriteView.nextPick(2, count: 3, back: false) == 0)
        #expect(WorkflowWriteView.nextPick(0, count: 3, back: true) == 2)
        #expect(WorkflowWriteView.nextPick(7, count: 3, back: true) == 1, "a pick past the end counts as the last")
        #expect(WorkflowWriteView.nextPick(0, count: 0, back: false) == 0)
    }

    /// Kaluta asks before it writes (spec §14.9, §14.13): one question at
    /// a time; Return answers, ⇧Return skips, 1–3 pick an answer offered,
    /// Esc goes to the question before and then back to the words.
    @Test func kalutaAsksOneQuestionAtATime() {
        let writer = WorkflowWriter(threadID: "t", messageID: "m", replyAll: false, taskID: nil, email: "Details?")
        let questions = [
            ComposerAssistant.FactQuestion(question: "Which niches?", fact: "Creator niches", category: "work",
                                           options: ["Tech", "Lifestyle"]),
            ComposerAssistant.FactQuestion(question: "Will you attach the logo?", fact: "Logo", category: "other"),
            ComposerAssistant.FactQuestion(question: "What is the budget?", fact: "Budget", category: "work"),
        ]
        writer.beginAsking(questions)
        #expect(writer.step == .asking && writer.question?.question == "Which niches?" && !writer.onLastQuestion)
        #expect(!writer.pickChoice(2), "no third answer offered")
        #expect(!writer.pickChoice(1) && writer.questionIndex == 1 && writer.factAnswers[0] == "Lifestyle")
        #expect(writer.question?.choices == ["Yes", "No"])
        #expect(!writer.skipQuestion() && writer.questionIndex == 2 && writer.onLastQuestion)
        writer.field = " 2,000 "
        writer.backFromAsking()
        #expect(writer.questionIndex == 1 && writer.field == "", "the question before, with its (empty) answer")
        writer.field = "Yes"
        #expect(!writer.answerQuestion() && writer.field == "2,000", "the answer typed before is kept")
        #expect(writer.answerQuestion(), "the last answer: Kaluta writes")
        #expect(writer.factAnswers == ["Lifestyle", "Yes", "2,000"])
        #expect(WorkflowCommand.skipQuestion.keyLabel == "⇧Return")
        #expect(WorkflowCommand.command(key: .return, characters: "\r", modifiers: .shift) == .skipQuestion)

        // From the first question, Esc drops the questions and goes back.
        writer.beginAsking(questions)
        writer.backFromAsking()
        #expect(writer.step == .say && writer.factQuestions.isEmpty)
    }

    /// Kaluta's questions answered: what the user said stays the first
    /// direction, the answers follow it, and the field is clear for
    /// what to change next.
    @Test func answersJoinWhatWasSaid() async throws {
        let model = AppModel(core: try CoreClient(dataDirectory: CoreClient.testScratch()),
                             defaults: try #require(UserDefaults(suiteName: "kaluta-tests-\(UUID().uuidString)")))
        await model.start(openDemo: true)
        await model.agent.loadProviders()
        let core = try #require(model.core)
        let row = try #require(try await core.threads(in: "INBOX", limit: 1).rows.first)
        let detail = try #require(try await core.thread(row.id))
        let writer = WorkflowWriter(threadID: row.id, messageID: detail.messages.last?.id ?? "", replyAll: false,
                                    taskID: nil, email: "Can you come?")
        writer.field = "Yes, with facts about me"
        await writer.write(model: model)
        #expect(writer.step == .asking && writer.factQuestions.count == 2, "the fake asks on 'facts about me'")
        #expect(writer.said == "Yes, with facts about me")
        #expect(writer.pickChoice(1) == false)
        writer.field = "Mail software"
        #expect(writer.answerQuestion())
        await writer.writeWithAnswers(model: model)
        #expect(writer.step == .final && writer.field.isEmpty)
        #expect(writer.said == "Yes, with facts about me", "the words, not the first answer")
        #expect(writer.text.contains("CTO") && writer.text.contains("Mail software"), "the answers reached Kaluta")
        let proposed = try #require(try await model.core?.analysisQueue().facts)
        #expect(proposed.map(\.value).sorted() == ["CTO", "Mail software"], "proposed in Facts, not added")
        #expect(try await model.core?.facts().isEmpty == true)
    }

    @Test func kalutaAsksBackFromTheFirstQuestion() {
        let writer = WorkflowWriter(threadID: "t", messageID: "m", replyAll: false, taskID: nil, email: "Details?")
        writer.beginAsking([ComposerAssistant.FactQuestion(question: "Which niches?", fact: "Creator niches", category: "work")])
        #expect(writer.onLastQuestion)
        writer.backFromAsking()
        #expect(writer.step == .say)
    }

    @Test func wordsAsWrittenAreTheEmail() async throws {
        let model = AppModel(core: try CoreClient(dataDirectory: CoreClient.testScratch()))
        let writer = WorkflowWriter(threadID: "t", messageID: "m", replyAll: false, taskID: nil, email: "Chat?")
        writer.field = "Happy to, next Tuesday at 10."
        await writer.write(model: model, asWritten: true)
        #expect(writer.step == .final && writer.text == "Happy to, next Tuesday at 10." && writer.aiText == nil)
        #expect(WorkflowCommand.ownWords.title(in: .triage) == "Write it myself" && WorkflowCommand.ownWords.keyLabel == "⇧⌘M")

        // From the answers, Write it myself: the field's words are the email,
        // whatever agent is ready; Esc goes back to the answers.
        let answers = [WorkflowWriter.Answer(label: "Yes", text: "Yes."), WorkflowWriter.Answer(label: "No", text: "No.")]
        let mine = WorkflowWriter(threadID: "t", messageID: "m", replyAll: false, taskID: nil, email: "Chat?",
                                  answers: answers)
        #expect(mine.step == .choose)
        mine.writeMyself()
        #expect(mine.step == .say && mine.ownWordsOnly)
        #expect(mine.backToAnswers() && mine.step == .choose && !mine.ownWordsOnly)
        mine.writeMyself()
        mine.field = "Tuesday is fine."
        await mine.write(model: model)
        #expect(mine.step == .final && mine.text == "Tuesday is fine." && mine.aiText == nil)
        mine.changeWhatISaid()
        #expect(mine.step == .say && mine.field == "Tuesday is fine.", "back to the words, not the answers")
    }

    @Test func anAnswerToTheEmailIsSaidByItsKey() async throws {
        let email = "Can you do Thursday at 2pm for the board prep with Avery?"
        // No agent ready: the answer seeds the words, which are the email.
        let plain = AppModel(core: try CoreClient(dataDirectory: CoreClient.testScratch()))
        let seeded = WorkflowWriter(threadID: "t", messageID: "m", replyAll: false, taskID: nil, email: email)
        #expect(seeded.starters == ["Yes", "No"])
        #expect(await seeded.pickStarter(2, model: plain) == false, "no third answer")
        #expect(await seeded.pickStarter(0, model: plain) && seeded.step == .say && seeded.field == "Yes, ")

        // Kaluta ready: saying Yes is what the user says, and it writes from it.
        let model = AppModel(core: try CoreClient(dataDirectory: CoreClient.testScratch()),
                             defaults: try #require(UserDefaults(suiteName: "kaluta-tests-\(UUID().uuidString)")))
        await model.start(openDemo: true)
        await model.agent.loadProviders()
        let core = try #require(model.core)
        let row = try #require(try await core.threads(in: "INBOX", limit: 1).rows.first)
        let detail = try #require(try await core.thread(row.id))
        let writer = WorkflowWriter(threadID: row.id, messageID: detail.messages.last?.id ?? "", replyAll: false,
                                    taskID: nil, email: email)
        writer.field = "but only until 3"
        #expect(await writer.pickStarter(0, model: model))
        #expect(writer.step == .final && !writer.text.isEmpty && writer.aiText != nil)
        #expect(writer.said == "Yes, but only until 3", "the answer, then the words typed")
        #expect(WorkflowCommand.firstPass.keyLabel == "⌘G" && WorkflowCommand.firstPass.title(in: .triage) == "Generate the email")
        #expect(WorkflowWriteView.saidLine(WorkflowWriter.firstPassInstruction) == "Kaluta's draft, with nothing said")
    }

    @Test func returnPutsANewLineAtTheCursor() {
        var text = "Yes, Tuesday but keep it"
        var cursor: TextSelection? = TextSelection(insertionPoint: text.index(text.startIndex, offsetBy: 12))
        WorkflowWriteView.insertNewline(in: &text, at: &cursor)
        #expect(text == "Yes, Tuesday\n but keep it")
        WorkflowWriteView.insertNewline(in: &text, at: &cursor)
        #expect(text == "Yes, Tuesday\n\n but keep it", "the cursor moved past the first")
        // A selection is replaced; no cursor known, at the end.
        let start = text.index(text.startIndex, offsetBy: 14)
        cursor = TextSelection(range: start..<text.index(start, offsetBy: 1))
        WorkflowWriteView.insertNewline(in: &text, at: &cursor)
        #expect(text == "Yes, Tuesday\n\n\nbut keep it")
        var none: TextSelection?
        WorkflowWriteView.insertNewline(in: &text, at: &none)
        #expect(text.hasSuffix("keep it\n"))
    }

    /// *What do you want to say?*: Return is a new line. ⌘Return sends the
    /// words, as it sends everywhere; ⌘G generates, named for what it will
    /// do (2026-11-13).
    @Test func theSayStepSendsOnCommandReturnAndGeneratesOnCommandG() async throws {
        let model = AppModel(core: try CoreClient(dataDirectory: CoreClient.testScratch()),
                             defaults: try #require(UserDefaults(suiteName: "kaluta-tests-\(UUID().uuidString)")))
        await model.start(openDemo: true)
        await model.agent.loadProviders()
        let core = try #require(model.core)
        let row = try #require(try await core.threads(in: "INBOX", limit: 1).rows.first)
        let item = WorkflowItem(key: "thread:\(row.id)", threadId: row.id, taskId: nil, decision: nil)
        let session = WorkflowSession(set: WorkflowSet(id: 1, kind: .replies, items: [item], startedAt: 0, resumed: false))
        let writer = WorkflowWriter(threadID: row.id, messageID: "m", replyAll: false, taskID: nil, email: "Can you come?")
        session.writer = writer
        model.workflowSession = session
        let shown = { model.workflowActions().filter(\.shown).map { "\($0.title) \($0.command.keyLabel ?? "")" } }
        #expect(writer.step == .say)
        #expect(shown() == ["Send ⌘Return", "Generate a reply ⌘G", "Cancel Esc"])
        writer.field = "yes\n\nbut only after 3"
        #expect(shown() == ["Send ⌘Return", "Generate the email from this ⌘G", "Cancel Esc"])
        // A file goes with the words from here (⇧⌘A, the paperclip); the
        // words need no second screen, so ⇧⌘M has nothing to do here.
        #expect(model.workflowActions().contains { $0.command == .attach && !$0.shown })
        #expect(!model.workflowActions().contains { $0.command == .ownWords })
        await model.performWorkflow(.attach)
        #expect(writer.choosingFiles)
        // Someone is copied from here too (⇧⌘C, Add Cc on the To line).
        #expect(model.workflowActions().contains { $0.command == .addCc && !$0.shown })
        #expect(!writer.showsCc)
        await model.performWorkflow(.addCc)
        #expect(writer.showsCc)
        #expect(!model.workflowActions().contains { $0.command == .primary }, "Return is the field's new line")
    }

    @Test func kalutaTakesAFirstPassWithNothingSaid() async throws {
        let model = AppModel(core: try CoreClient(dataDirectory: CoreClient.testScratch()),
                             defaults: try #require(UserDefaults(suiteName: "kaluta-tests-\(UUID().uuidString)")))
        await model.start(openDemo: true)
        await model.agent.loadProviders()
        let core = try #require(model.core)
        let row = try #require(try await core.threads(in: "INBOX", limit: 1).rows.first)
        let detail = try #require(try await core.thread(row.id))
        let writer = WorkflowWriter(threadID: row.id, messageID: detail.messages.last?.id ?? "", replyAll: false,
                                    taskID: nil, email: "Can you come?")
        await writer.firstPass(model: model)
        #expect(writer.step == .final && !writer.text.isEmpty && writer.aiText != nil)
        #expect(writer.said == WorkflowWriter.firstPassInstruction)
        // Change what I said: the words are the user's to write, not Kaluta's.
        writer.changeWhatISaid()
        #expect(writer.step == .say && writer.field.isEmpty)
    }

    @Test func aReplyToAMeetingOffersTheCalendarLinkNeverInventedTimes() {
        let reply = ComposerAssistant.prompt(instruction: "Sure", from: "jo@example.com", to: ["sam@example.com"],
                                             subject: "Re: Talk?", draft: "", original: "When can we talk this week?")
        #expect(reply.contains(ComposerAssistant.meetingRule))
        #expect(reply.contains("facts_lookup") && reply.contains("label \"Calendar link\"") && reply.contains("do not invent times"))
        // Its own email, answering nothing: no meeting to offer.
        let fresh = ComposerAssistant.prompt(instruction: "Ask about lunch", from: "jo@example.com", to: [],
                                             subject: "", draft: "", original: "")
        #expect(!fresh.contains("Calendar link"))
    }

    @Test func freeTimesAreOfferedAndHeldWithOneUndo() async throws {
        let model = AppModel(core: try CoreClient(dataDirectory: CoreClient.testScratch()),
                             defaults: try #require(UserDefaults(suiteName: "kaluta-tests-\(UUID().uuidString)")))
        await model.start(openDemo: true)
        await model.agent.loadProviders()
        model.undo.runsClock = false
        let core = try #require(model.core)
        core.useFakeCalendar()
        let row = try #require(try await core.threads(in: "INBOX", limit: 1).rows.first)
        let detail = try #require(try await core.thread(row.id))
        let item = WorkflowItem(key: "thread:\(row.id)", threadId: row.id, taskId: nil, decision: nil)
        let session = WorkflowSession(set: WorkflowSet(id: 1, kind: .replies, items: [item], startedAt: 0, resumed: false))
        session.threads[row.id] = detail
        model.workflowSession = session

        // Not about meeting: no times looked for.
        let deck = WorkflowWriter(threadID: row.id, messageID: detail.messages.last?.id ?? "", replyAll: false,
                                  taskID: nil, email: "Can you send the deck?")
        deck.field = "Sure"
        await deck.write(model: model)
        #expect(deck.freeSlots.isEmpty && deck.offeredSlots.isEmpty)

        // About meeting: the calendar's free times go to Kaluta, and the
        // ones the email offers are shown, held with one key, one undo.
        let writer = WorkflowWriter(threadID: row.id, messageID: detail.messages.last?.id ?? "", replyAll: false,
                                    taskID: nil, email: "Hi Jo, when can we talk this week?")
        session.writer = writer
        writer.field = "Sure"
        await writer.write(model: model)
        #expect(writer.step == .final && !writer.freeSlots.isEmpty)
        let offered = writer.offeredSlots
        #expect(!offered.isEmpty, "the echoing fake repeats the times it was given")
        #expect(model.workflowActions().contains { $0.command == .holdTimes })
        await model.performWorkflow(.holdTimes)
        #expect(writer.held.count == offered.count)
        // ⌘/ (and Tab from the email) moves the keyboard to *Tell Kaluta
        // what to change…*: an instruction is never typed into the email.
        #expect(model.workflowActions().contains { $0.command == .tellChange && !$0.shown })
        #expect(WorkflowCommand.tellChange.keyLabel == "⌘/"
                && WorkflowCommand.tellChange.title(in: .replies) == "Tell Kaluta what to change")
        let (asked, email) = (writer.changeAsked, writer.text)
        await model.performWorkflow(.tellChange)
        #expect(writer.changeAsked == asked + 1 && writer.text == email && writer.step == .final)
        let holds = try await core.calendarHolds()
        #expect(holds.map(\.startMs) == offered.map(\.startMs))
        #expect(!model.workflowActions().contains { $0.command == .holdTimes }, "held once")
        model.undo.undo(in: model.openAccountID)
        for _ in 0..<100 where !writer.held.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        let left = try await core.calendarHolds()
        #expect(writer.held.isEmpty && left.isEmpty, "one undo releases them all")

        #expect(WorkflowCommand.command(key: KeyEquivalent("h"), characters: "h", modifiers: [.command, .shift]) == .holdTimes)
        #expect(WorkflowCommand.holdTimes.keyLabel == "⇧⌘H" && WorkflowCommand.holdTimes.title(in: .replies) == "Hold these times")
        let status = try await core.calendarStatus()
        #expect(CalendarRow.connectedText(status).hasPrefix("Connected · ") && status.canHold)
        #expect(CalendarRow.connectedText(CalendarStatus(connected: true, canHold: false, timeZone: "UTC", hours: "9 am–5 pm"))
                == "Connected · 9 am–5 pm, UTC · free times only")
        let prompt = ComposerAssistant.prompt(instruction: "Sure", from: "", to: [], subject: "", draft: "",
                                              original: "When can we talk?",
                                              freeTimes: ("America/Los_Angeles", ["Thu Oct 30, 2–2:30 pm"]))
        #expect(prompt.contains("(America/Los_Angeles):\n- Thu Oct 30, 2–2:30 pm\n"))
        #expect(!prompt.contains(ComposerAssistant.meetingRule), "times from the calendar, not the link")
    }

    @Test func aCardThatAsksToMeetShowsTheTimesAndAPickedAnswerHoldsThem() async throws {
        let model = AppModel(core: try CoreClient(dataDirectory: CoreClient.testScratch()),
                             defaults: try #require(UserDefaults(suiteName: "kaluta-tests-\(UUID().uuidString)")))
        await model.start(openDemo: true)
        model.undo.runsClock = false
        let core = try #require(model.core)
        core.useFakeCalendar()
        let rows = try await core.threads(in: "INBOX", limit: 200).rows
        let row = try #require(rows.first { WritingText.asksToMeet($0.snippet) }, "the demo has an email about meeting")
        let item = WorkflowItem(key: "thread:\(row.id)", threadId: row.id, taskId: nil, decision: nil)
        let session = WorkflowSession(set: WorkflowSet(id: 1, kind: .replies, items: [item], startedAt: 0, resumed: false))
        model.workflowSession = session
        await model.prepareCurrentItem()
        let times = try #require(session.freeTimes[row.id])
        #expect(!times.slots.isEmpty)
        #expect(FreeTimesLine.words(times.slots).hasPrefix("Kaluta can offer: \(times.slots[0].label)"))

        // An answer written ahead that offers two of them: picked, the times
        // are shown under the email and held at a key.
        let offer = "Hi,\n\nYes.\n- \(times.slots[0].label)\n- \(times.slots[1].label)\n\nJo"
        session.suggestions[row.id] = TriageSuggestion(
            threadId: row.id, kind: .quickReply, seconds: 20, reason: "", answers: [TriageAnswer(label: "Yes", text: offer)],
            answersByWriter: true, needsReply: true, options: ["Yes"], task: nil, summary: "", category: "")
        await model.performWorkflow(.replyNow)
        await model.performWorkflow(.pick1)
        let writer = try #require(session.writer)
        #expect(writer.step == .final && writer.offeredSlots.map(\.startMs) == times.slots.prefix(2).map(\.startMs))
        await model.performWorkflow(.holdTimes)
        #expect(writer.held.count == 2)
        let holds = try await core.calendarHolds()
        #expect(holds.count == 2)
    }

    @Test func answersWrittenAheadOpenTheReplyInReplies() async throws {
        let model = AppModel(core: try CoreClient(dataDirectory: CoreClient.testScratch()),
                             defaults: try #require(UserDefaults(suiteName: "kaluta-tests-\(UUID().uuidString)")))
        await model.start(openDemo: true)
        let core = try #require(model.core)
        let rows = try await core.threads(in: "INBOX", limit: 2).rows
        let (ready, plain) = (try #require(rows.first), try #require(rows.last))
        #expect(ready.id != plain.id)
        let items = [ready, plain].map { WorkflowItem(key: "thread:\($0.id)", threadId: $0.id, taskId: nil, decision: nil) }
        let session = WorkflowSession(set: WorkflowSet(id: 1, kind: .replies, items: items, startedAt: 0, resumed: false))
        for row in [ready, plain] { session.threads[row.id] = try await core.thread(row.id) }
        let answers = [TriageAnswer(label: "Yes", text: "Hi Sam,\n\nYes, Thursday works.\n\nJo"),
                       TriageAnswer(label: "No", text: "Hi Sam,\n\nNot Thursday, sorry.\n\nJo")]
        session.suggestions[ready.id] = TriageSuggestion(
            threadId: ready.id, kind: .leave, seconds: nil, reason: "", answers: answers, answersByWriter: true,
            needsReply: true, options: ["Yes", "No"], task: nil, summary: "", category: "")
        model.workflowSession = session

        // The bar says they are ready; Reply opens on them.
        #expect(model.workflowActions().first?.title == "Reply · 2 answers ready")
        await model.performWorkflow(.replyNow)
        let writer = try #require(session.writer)
        #expect(writer.step == .choose && writer.answers.map(\.label) == ["Yes", "No"] && writer.answersByWriter)
        #expect(WorkflowWriteView.answersNote(byWriter: true).hasPrefix("Written ahead with your writing guide"))
        // A whole answer, picked: the email that will be sent, to read and change.
        await model.performWorkflow(.pick2)
        #expect(writer.step == .final && writer.text == "Hi Sam,\n\nNot Thursday, sorry.\n\nJo")
        await model.performWorkflow(.back)
        #expect(writer.step == .choose, "Esc goes back to the answers")

        // A conversation with none: the words, and Reply as it is.
        session.writer = nil
        session.replace(WorkflowSet(id: 1, kind: .replies, items: [items[1]], startedAt: 0, resumed: false))
        #expect(model.workflowActions().first?.title == "Reply")
        await model.performWorkflow(.replyNow)
        #expect(session.writer?.step == .say)
        #expect(AppModel.readyTitle(1) == "Reply · 1 answer ready")
    }

    @Test func theCardsLinksWorkWhileWriting() async throws {
        let model = AppModel(core: try CoreClient(dataDirectory: CoreClient.testScratch()),
                             defaults: try #require(UserDefaults(suiteName: "kaluta-tests-\(UUID().uuidString)")))
        await model.start(openDemo: true)
        var opened: [String] = []
        model.openThreadWindow = { opened.append($0.threadID) }
        let core = try #require(model.core)
        let row = try #require(try await core.threads(in: "INBOX", limit: 1).rows.first)
        let detail = try #require(try await core.thread(row.id))
        let item = WorkflowItem(key: "thread:\(row.id)", threadId: row.id, taskId: nil, decision: nil)
        let session = WorkflowSession(set: WorkflowSet(id: 1, kind: .triage, items: [item], startedAt: 0, resumed: false))
        session.threads[row.id] = detail
        model.workflowSession = session
        await model.performWorkflow(.replyNow)
        #expect(session.writer != nil && session.isTyping, "the words field has the keys")
        // O is a letter in the field; the link still opens the email.
        await model.performWorkflow(.openInFull)
        #expect(opened == [row.id])
        #expect(session.writer != nil, "and the writing goes on")
    }

    @Test func tasksComeByCategoryAClickedOneIsUpNextAndANoteIsKept() async throws {
        let model = AppModel(core: try CoreClient(dataDirectory: CoreClient.testScratch()),
                             defaults: try #require(UserDefaults(suiteName: "kaluta-tests-\(UUID().uuidString)")))
        await model.start(openDemo: true)
        model.undo.runsClock = false
        let core = try #require(model.core)
        let rows = try await core.threads(in: "INBOX", limit: 3).rows
        try #require(rows.count == 3)
        let today = DueDay.string(.now)
        _ = try await core.createTasks(zip(rows, ["Follow Up", "Reply", "Decide"]).map { row, category in
            NewTask(threadId: row.id, messageId: nil, title: "\(category) task", notes: "", category: category,
                    dueDay: today, action: .noEmail, why: "", fromAi: false)
        })
        await model.beginWorkflow(.tasks)
        let session = try #require(model.workflowSession)

        // In the account's order of categories, under their headings.
        let order = try await core.taskCategories()
        let categories = session.items.compactMap { model.task(of: $0)?.category }
        #expect(categories == categories.sorted { order.firstIndex(of: $0) ?? .max < order.firstIndex(of: $1) ?? .max })
        let rail = { WorkflowRail.sections(session.items, order: session.taskCategories) { model.task(of: $0) } }
        let sections = rail()
        #expect(sections.map(\.title) == ["Reply", "Decide", "Follow Up"].filter(categories.contains))
        #expect(sections.flatMap(\.items).map(\.key) == session.items.map(\.key), "the walk follows the rail")
        #expect(WorkflowRail.sections([], order: []) { _ in nil }.isEmpty)

        // Clicked in the rail: up next; the one before waits its turn.
        let first = try #require(session.current)
        let clicked = try #require(session.items.last)
        await model.bringForward(clicked, session: session)
        #expect(session.current?.key == clicked.key)
        #expect(rail().flatMap(\.items).map(\.key) == sections.flatMap(\.items).map(\.key), "the rail holds still")
        #expect(session.items.contains { $0.key == first.key && $0.decision == nil })

        // M writes a note in place; the bar saves or cancels it.
        await model.performWorkflow(.note)
        #expect(session.noteDraft == "" && session.isTyping)
        #expect(model.workflowActions().map(\.title) == ["Save the note", "Cancel"])
        session.noteDraft = "  Ask Jo first  "
        await model.performWorkflow(.primary)
        #expect(session.noteDraft == nil && session.current?.key == clicked.key, "the task stays on screen")
        #expect(model.task(of: clicked)?.notes == "Ask Jo first")
        model.undo.undo(in: model.openAccountID)
        for _ in 0..<100 where model.task(of: clicked)?.notes != "" { try await Task.sleep(for: .milliseconds(20)) }
        #expect(model.task(of: clicked)?.notes == "", "⌘Z puts the old note back")

        // Esc leaves the note as it was, and the workflow open.
        await model.performWorkflow(.note)
        session.noteDraft = "Not this"
        await model.performWorkflow(.back)
        #expect(session.noteDraft == nil && model.workflowSession != nil && model.task(of: clicked)?.notes == "")
        // While writing, the rail does not move the set.
        await model.performWorkflow(.note)
        await model.bringForward(first, session: session)
        #expect(session.current?.key == clicked.key)
    }

    @Test func aFileGoesWithTheReply() async throws {
        let model = AppModel(core: try CoreClient(dataDirectory: CoreClient.testScratch()),
                             defaults: try #require(UserDefaults(suiteName: "kaluta-tests-\(UUID().uuidString)")))
        await model.start(openDemo: true)
        let core = try #require(model.core)
        let row = try #require(try await core.threads(in: "INBOX", limit: 1).rows.first)
        let detail = try #require(try await core.thread(row.id))
        let root = CoreClient.testScratch()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let original = root.appending(path: "logo.txt")
        try Data("logo".utf8).write(to: original)
        let writer = WorkflowWriter(threadID: row.id, messageID: detail.messages.last?.id ?? "", replyAll: false,
                                    taskID: nil, email: "Logo?", attachmentsDirectory: root.appending(path: "copies"))
        writer.field = "Attached."
        await writer.write(model: model, asWritten: true)
        #expect(writer.step == .final)
        #expect(WorkflowCommand.attach.keyLabel == "⇧⌘A" && WorkflowCommand.attach.title(in: .triage) == "Attach a file")

        // Attached: a copy of its own; removed, the copy goes, the original stays.
        writer.attach([original])
        let copy = try #require(writer.attachments.first)
        #expect(copy.filename == "logo.txt" && copy.path.hasPrefix(root.appending(path: "copies").path))
        writer.removeAttachment(copy)
        #expect(writer.attachments.isEmpty && !FileManager.default.fileExists(atPath: copy.path))
        #expect(FileManager.default.fileExists(atPath: original.path))

        // The draft carries the file: with its copy gone behind the writer's
        // back, nothing is sent and the email stays on screen.
        writer.attach([original])
        let lost = try #require(writer.attachments.first)
        try FileManager.default.removeItem(atPath: lost.path)
        #expect(await writer.send(model: model) == false)
        #expect(writer.step == .final && writer.problem?.contains("logo.txt") == true)
        writer.removeAttachment(lost)

        // Sent: the file goes with the email, and its copy stays for the draft.
        writer.attach([original])
        let kept = try #require(writer.attachments.first)
        #expect(await writer.send(model: model))
        #expect(writer.attachments.isEmpty, "the draft has them now")
        #expect(FileManager.default.fileExists(atPath: kept.path), "kept for a held send")
        writer.close()
        #expect(FileManager.default.fileExists(atPath: kept.path), "closing after sending drops nothing")
        let sent = try await core.threads(in: "SENT", limit: 50).rows
        #expect(sent.contains { $0.id == row.id }, "the reply is in Sent")

        // Dropped before sending: the copy goes with it.
        let dropped = WorkflowWriter(threadID: row.id, messageID: detail.messages.last?.id ?? "", replyAll: false,
                                     taskID: nil, email: "Logo?", attachmentsDirectory: root.appending(path: "copies"))
        dropped.attach([original])
        let gone = try #require(dropped.attachments.first)
        dropped.close()
        #expect(dropped.attachments.isEmpty && !FileManager.default.fileExists(atPath: gone.path))
    }
}

extension MessageInfo {
    /// A received message with these addresses, for tests.
    static func sample(from: AddressInfo, to: [AddressInfo], cc: [AddressInfo]) -> MessageInfo {
        MessageInfo(id: "m", threadId: "t", from: from, to: to, cc: cc, replyTo: [], subject: "s", date: 0, snippet: "",
                    isRead: true, isStarred: false, isDraft: false, isSentByMe: false, labelIds: [], hasBody: true,
                    attachments: [])
    }
}
