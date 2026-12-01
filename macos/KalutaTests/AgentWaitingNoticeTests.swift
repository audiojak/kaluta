import Testing
@testable import Kaluta

@MainActor
struct AgentWaitingNoticeTests {
    private let tail = " Connect Claude Code or Codex in Settings › Agents to learn from your mail."

    @Test func itSaysWhatIsWrongInAFewWords() {
        let title = { (why: String) in AgentWaitingNotice.text(why + tail).title }
        #expect(title("Claude could not be checked (Failed to authenticate: OAuth session expired and could not be refreshed).")
            == "Claude’s sign-in has expired")
        #expect(title("Codex is not signed in.") == "Codex’s sign-in has expired")
        #expect(title("Claude is not installed.") == "Claude is not installed")
        #expect(title("Codex needs updating.") == "Codex needs updating")
        #expect(title("Claude could not be checked (timed out).") == "Claude could not be reached")
        #expect(AgentWaitingNotice.text("Something else entirely").title == "The agent could not be reached")
    }

    @Test func itSaysWhatThatMeans() {
        #expect(AgentWaitingNotice.text("Claude is not installed.").detail == AgentWaitingNotice.consequence)
        #expect(AgentWaitingNotice.consequence.contains("not looking at new mail"))
    }
}
