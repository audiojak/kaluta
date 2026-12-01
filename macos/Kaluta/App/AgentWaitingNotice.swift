import SwiftUI

/// Kaluta's background work is waiting for an agent: nothing is being
/// looked at ahead of time (no suggestions, no answers written ahead,
/// nothing learned) until the agent is connected again. On the Dashboard
/// and over a workflow, where it used to show only as "Kaluta has not
/// looked at this one yet" (spec §9.9).
struct AgentWaitingNotice: View {
    @Environment(AppModel.self) private var model
    /// The core's words for why.
    let why: String

    var body: some View {
        let text = Self.text(why)
        HStack(alignment: .firstTextBaseline, spacing: Space.m) {
            Image(systemName: "person.crop.circle.badge.exclamationmark")
                .foregroundStyle(Tone.caution)
                .accessibilityHidden(true)
            Text(text.title).fontWeight(.medium)
            Text(text.detail)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.m)
            Button("Agent Settings…") { model.openAgentSettings?() }
                .hoverHelp("Connect Claude Code or Codex again")
        }
        .font(TypeRole.body)
        .padding(.horizontal, Space.xl)
        .padding(.vertical, Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Tone.Intent.caution.fill)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(text.title). \(text.detail)")
    }

    static let consequence = "Until it is connected again, Kaluta is not looking at new mail ahead of you: no suggestions, no answers ready, nothing learned."

    /// What is wrong, briefly, and what it means. `why` reads "Claude
    /// could not be checked (Failed to authenticate: …). Connect Claude
    /// Code or Codex in Settings › Agents to learn from your mail."
    static func text(_ why: String) -> (title: String, detail: String) {
        let first = why.split(separator: " ", maxSplits: 1).first.map(String.init) ?? "The agent"
        let name = ["Claude", "Codex"].contains(first) ? first : "The agent"
        if AgentStatusText.isSignInFailure(why) || why.contains("is not signed in") {
            return ("\(name)’s sign-in has expired", consequence)
        }
        if why.contains("is not installed") { return ("\(name) is not installed", consequence) }
        if why.contains("needs updating") { return ("\(name) needs updating", consequence) }
        return ("\(name) could not be reached", consequence)
    }
}
