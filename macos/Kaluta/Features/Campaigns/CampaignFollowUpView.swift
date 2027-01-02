import SwiftUI

/// Reviewing a campaign's follow-up before anyone is written to (ADR 0027
/// line 4): the shared text approved, five whole drafts read, then one page
/// of what differs per person, with the queueing at its foot.
struct CampaignFollowUpSheet: View {
    @Environment(AppModel.self) private var model
    let followUp: CampaignFollowUp
    @State private var stage: CampaignFollowUpStage?
    @State private var error: String?
    @State private var confirmingDiscard = false

    private var shown: CampaignFollowUpStage {
        stage ?? model.campaigns.openAt ?? CampaignFollowUpStage.start(for: followUp)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(followUp.title).font(TypeRole.title)
                Text(followUp.explanation)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            steps
            switch shown {
            // It stays at the people while they are added: the first one
            // added would otherwise move the review on to the text.
            case .people: CampaignStartPeople(followUp: followUp, error: $error, stay: { stage = .people }) { stage = .text }
            case .text: CampaignFollowUpText(followUp: followUp, error: $error, go: { stage = $0 }) { stage = nil }
            case .drafts: CampaignFollowUpDrafts(followUp: followUp, error: $error) { stage = $0 }
            case .parts: CampaignFollowUpParts(followUp: followUp, error: $error) { stage = $0 }
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle").font(TypeRole.meta).foregroundStyle(Tone.failure)
            }
            HStack(spacing: Space.m) {
                Button(followUp.isFirst ? "Discard…" : "Discard This Follow-Up…") { confirmingDiscard = true }
                    .hoverHelp(followUp.isFirst ? "Drop this message and its review. A campaign nobody was sent goes with it"
                        : "Drop this follow-up and its review. Nobody has been written to")
                Spacer(minLength: 0)
                CancelButton(title: "Close", help: "Close and keep the review as it stands (Esc)") {
                    model.closeCampaignFollowUp()
                }
            }
        }
        .padding(Space.xxxl)
        .frame(width: CampaignFollowUpMetrics.width)
        .confirmationDialog(followUp.isFirst ? "Discard this message?" : "Discard this follow-up?",
                            isPresented: $confirmingDiscard) {
            Button("Discard", role: .destructive) { // no-help: confirmation dialog button
                Task { await model.discardCampaignFollowUp() }
            }
        } message: {
            Text(followUp.isFirst
                ? "Its text and what you read are dropped. If nobody has been written to, the campaign and its people go with it; otherwise those not yet written to are left out."
                : "Its text and what you read are dropped. Nobody has been written to.")
        }
    }

    /// Where the review stands: its parts, the one shown in ink. A first
    /// message's begin with the aim, given when the campaign was made.
    private var steps: some View {
        let stages = CampaignFollowUpStage.stages(for: followUp)
        return HStack(spacing: Space.l) {
            if followUp.isFirst { mark("The aim", number: 1, done: true, now: false) }
            ForEach(Array(stages.enumerated()), id: \.element) { index, step in
                mark(step.title, number: index + (followUp.isFirst ? 2 : 1), done: done(step), now: step == shown)
            }
        }
    }

    private func mark(_ title: String, number: Int, done: Bool, now: Bool) -> some View {
        HStack(spacing: Space.xs) {
            Image(systemName: done ? "checkmark.circle.fill" : "\(number).circle")
                .foregroundStyle(.secondary)
            Text(title).foregroundStyle(now ? .primary : .secondary).lineLimit(1)
        }
        .font(TypeRole.meta)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title), \(done ? "done" : now ? "now" : "to do")")
    }

    private func done(_ step: CampaignFollowUpStage) -> Bool {
        switch step {
        case .people: !followUp.going.isEmpty
        case .text: followUp.approved
        case .drafts: followUp.approved && followUp.read >= followUp.mustRead
        case .parts: followUp.missing == nil
        }
    }
}

enum CampaignFollowUpMetrics {
    static let width: CGFloat = 640
    static let editor: CGFloat = 220
    /// Five people's parts fit; more scroll.
    static let parts: CGFloat = 320
    static let name: CGFloat = 120
}

/// A text being read or changed, on the field's ground.
private struct FollowUpEditor: View {
    @Binding var text: String
    let label: String

    var body: some View {
        TextEditor(text: $text)
            .font(TypeRole.reading)
            .scrollContentBackground(.hidden)
            .padding(Space.s)
            .background(Tone.controlFill, in: RoundedRectangle(cornerRadius: Radius.control))
            .frame(height: CampaignFollowUpMetrics.editor)
            .accessibilityLabel(label)
    }
}

/// The first part: the shared text, changed here and approved as it stands.
private struct CampaignFollowUpText: View {
    @Environment(AppModel.self) private var model
    let followUp: CampaignFollowUp
    @Binding var error: String?
    let go: (CampaignFollowUpStage?) -> Void
    let approved: () -> Void
    @State private var subject = ""
    @State private var text = ""
    @State private var busy = false
    @FocusState private var subjectFocused: Bool
    /// What the core holds, so that leaving keeps only what changed.
    @State private var kept = (subject: "", text: "")

    private var lacking: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || (followUp.isFirst && subject.trimmingCharacters(in: .whitespaces).isEmpty)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if followUp.isFirst {
                TextField("Subject", text: $subject)
                    .textFieldStyle(.roundedBorder)
                    .focused($subjectFocused)
                    .hoverHelp("The subject everyone gets. Each person's conversation starts under it")
            }
            FollowUpEditor(text: $text, label: followUp.isFirst ? "The message's text" : "The follow-up's text")
            Text("{name} becomes each person's first name. Where Kaluta does not know a name, the greeting goes without one."
                + (followUp.isFirst ? " Nothing is added to what you write: no tracking, and links stay as you wrote them." : ""))
                .font(TypeRole.meta).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Space.m) {
                if followUp.isFirst {
                    Button("Change the People") { go(.people) }
                        .hoverHelp("Go back to who this campaign is for, to add or take out people. What you have written is kept")
                }
                Spacer(minLength: 0)
                Button("Approve the Text") { Task { await approve() } }
                    .keyboardShortcut(.return, modifiers: .command)
                    .buttonStyle(.borderedProminent)
                    .disabled(busy || lacking)
                    .hoverHelp("Use this text for everyone, then read whole drafts (⌘Return)")
            }
        }
        .onAppear {
            text = followUp.text
            subject = followUp.subject
            kept = (followUp.subject, followUp.text)
            // A message with no subject yet starts there (after the field exists).
            if followUp.isFirst, followUp.subject.isEmpty {
                DispatchQueue.main.async { subjectFocused = true }
            }
        }
        // Closed or gone back from part-way: what was written is not lost.
        .onDisappear {
            let (id, first, subject, text, kept) = (followUp.id, followUp.isFirst, subject, text, kept)
            Task {
                await model.keepCampaignText(id, subject: first && subject != kept.subject ? subject : nil,
                                             text: text != kept.text ? text : nil)
            }
        }
    }

    private func approve() async {
        busy = true
        defer { busy = false }
        let (text, subject, first, held) = (text, subject, followUp.isFirst, kept)
        // Whatever happens next, these are what the core was last given.
        kept = (first ? subject : held.subject, text)
        error = await model.changeCampaignFollowUp { core, id throws(CoreClientError) in
            if first, subject != held.subject { _ = try await core.campaignFollowUpSetSubject(id, subject: subject) }
            if text != held.text { _ = try await core.campaignFollowUpSetText(id, text: text) }
            return try await core.campaignFollowUpApprove(id)
        }
        if error == nil { approved() }
    }
}

/// The second part: whole drafts, one at a time, each as it would go.
/// A draft can be changed here; the change is that person's alone.
private struct CampaignFollowUpDrafts: View {
    @Environment(AppModel.self) private var model
    let followUp: CampaignFollowUp
    @Binding var error: String?
    let go: (CampaignFollowUpStage?) -> Void
    @State private var text = ""
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if let person = followUp.nextToRead {
                VStack(alignment: .leading, spacing: Space.hair) {
                    Text("Draft \((followUp.read + 1).formatted()) of \(followUp.mustRead.formatted()) to read")
                        .font(TypeRole.caption).foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                        Text("To \(person.name)")
                        if person.name != person.email {
                            Text(person.email).font(TypeRole.caption).foregroundStyle(.secondary)
                        }
                    }
                    Text(followUp.isFirst ? person.subject
                        : person.subject.isEmpty ? "A reply on your message to them" : "Re: \(person.subject)")
                        .font(TypeRole.meta).foregroundStyle(.secondary).lineLimit(1)
                }
                .accessibilityElement(children: .combine)
                FollowUpEditor(text: $text, label: "The draft to \(person.name)")
                    .onAppear { text = person.text }
                    .onChange(of: person.email) { text = person.text }
                HStack(spacing: Space.m) {
                    Button("Change the Text") { go(.text) }
                        .hoverHelp("Go back to the text everyone gets. Changing it means approving and reading again")
                    Spacer(minLength: 0)
                    Button(followUp.read + 1 >= followUp.mustRead ? "Read" : "Read, Next") { Task { await read(person) } }
                        .keyboardShortcut(.return, modifiers: .command)
                        .buttonStyle(.borderedProminent)
                        .disabled(busy || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .hoverHelp("You have read this draft as it would go; a change you made here is kept for this person (⌘Return)")
                }
            }
        }
    }

    private func read(_ person: CampaignFollowUpPerson) async {
        busy = true
        defer { busy = false }
        let (text, email) = (text, person.email)
        error = await model.changeCampaignFollowUp { core, id throws(CoreClientError) in
            if text != person.text { _ = try await core.campaignFollowUpSetDraft(id, email: email, text: text) }
            return try await core.campaignFollowUpRead(id, email: email)
        }
        if error == nil { go(nil) }
    }
}

/// The third part: one page of only what differs per person, and the
/// queueing at its foot, so every part is passed on the way to it.
private struct CampaignFollowUpParts: View {
    @Environment(AppModel.self) private var model
    let followUp: CampaignFollowUp
    @Binding var error: String?
    let go: (CampaignFollowUpStage?) -> Void
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.m) {
                    ForEach(followUp.people, id: \.email) { person in
                        CampaignFollowUpPartRow(person: person, first: followUp.isFirst, error: $error)
                        InsetRule(inset: 0)
                    }
                    // Coming into view is having passed every part above it.
                    Color.clear.frame(height: Space.hair)
                        .onScrollVisibilityChange { visible in
                            if visible { shown() }
                        }
                }
                // Clear of the scroller where it is always shown.
                .padding(.trailing, Space.l)
            }
            .frame(height: CampaignFollowUpMetrics.parts)
            foot
        }
    }

    @ViewBuilder private var foot: some View {
        let going = followUp.going.count
        VStack(alignment: .leading, spacing: Space.m) {
            Text(followUp.isFirst
                ? "Just before each one is sent, Kaluta checks that this campaign has not already written to that person and that they have not asked to be left alone."
                : "Just before each one is sent, Kaluta checks again: anyone who has answered by then, by any route, is left out, and when it cannot check it does not send.")
                .font(TypeRole.meta).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            // The pacing in words, and the one honest line about Undo.
            Text(CampaignsStore.pacing(model.campaignQueueSettings)
                + " They are not held for Undo Send; Undo stops those not yet sent.")
                .font(TypeRole.meta).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Space.m) {
                if !followUp.partsShown {
                    Text("Scroll to the last person first").font(TypeRole.meta).foregroundStyle(.secondary)
                } else if let missing = followUp.missing {
                    Text(missing).font(TypeRole.meta).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if followUp.approved, followUp.read < followUp.mustRead, going > 0 {
                    Button("Read Another Draft") { go(.drafts) }
                        .hoverHelp("A draft you had read was changed, so one more is to be read")
                }
                Button(going == 1 ? "Queue for 1 Person" : "Queue for \(going.formatted()) People") { Task { await queue() } }
                    .keyboardShortcut(.return, modifiers: .command)
                    .buttonStyle(.borderedProminent)
                    .disabled(busy || followUp.missing != nil)
                    .hoverHelp("Put them in the campaign's queue. Each is checked again just before it is sent (⌘Return)")
            }
        }
    }

    private func shown() {
        guard !followUp.partsShown else { return }
        Task {
            await model.changeCampaignFollowUp { core, id throws(CoreClientError) in
                try await core.campaignFollowUpPartsShown(id)
            }
        }
    }

    private func queue() async {
        busy = true
        defer { busy = false }
        error = await model.queueCampaignFollowUp()
    }
}

/// One person's part: the name they are greeted by, a line of their own,
/// and whether they are left out of this follow-up.
private struct CampaignFollowUpPartRow: View {
    @Environment(AppModel.self) private var model
    let person: CampaignFollowUpPerson
    /// The campaign's first message: leaving out is from the campaign.
    let first: Bool
    @Binding var error: String?
    @State private var name = ""
    @State private var line = ""
    @FocusState private var focus: Field?

    private enum Field { case name, line }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                Text(person.name).lineLimit(1)
                if person.name != person.email {
                    Text(person.email).font(TypeRole.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: Space.m)
                if person.ownText {
                    Text("Draft changed by you").font(TypeRole.caption).foregroundStyle(.secondary)
                }
                Toggle("Leave out", isOn: Binding(get: { person.leftOut }, set: { out in
                    Task { await change(leftOut: out) }
                }))
                .toggleStyle(.checkbox)
                .accessibilityLabel("Leave out \(person.name)")
                .hoverHelp(first ? "Do not write to \(person.name). They are kept in the campaign as left out"
                    : "Do not send this follow-up to \(person.name). They stay in the campaign")
            }
            HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                TextField("No name known", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: CampaignFollowUpMetrics.name)
                    .focused($focus, equals: .name)
                    .accessibilityLabel("Greeted as")
                    .hoverHelp("The name the text greets them by. Empty: the greeting goes without a name")
                TextField("A line of their own (optional)", text: $line)
                    .textFieldStyle(.roundedBorder)
                    .focused($focus, equals: .line)
                    .hoverHelp("A sentence only this person gets, after the greeting. Kaluta writes none itself")
            }
            .disabled(person.leftOut || person.ownText)
            .onSubmit { Task { await commit() } }
        }
        .opacity(person.leftOut ? 0.5 : 1)
        .onAppear {
            name = person.namePart
            line = person.line
        }
        .onChange(of: focus) { Task { await commit() } }
    }

    private func commit() async {
        let (name, line) = (name.trimmingCharacters(in: .whitespaces), line.trimmingCharacters(in: .whitespaces))
        guard name != person.namePart || line != person.line else { return }
        let email = person.email
        error = await model.changeCampaignFollowUp { core, id throws(CoreClientError) in
            try await core.campaignFollowUpSetPart(id, email: email, namePart: name, line: line, leftOut: nil)
        }
    }

    private func change(leftOut: Bool) async {
        let email = person.email
        error = await model.changeCampaignFollowUp { core, id throws(CoreClientError) in
            try await core.campaignFollowUpSetPart(id, email: email, namePart: nil, line: nil, leftOut: leftOut)
        }
    }
}
