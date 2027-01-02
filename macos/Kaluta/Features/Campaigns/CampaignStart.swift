import SwiftUI

/// Starting a campaign (ADR 0027 lines 4, 5, 7 and 10; spec §14.17, step
/// C8): its name and aim, then its people, from a list the user brings,
/// their mail or their contacts. Kaluta never finds an address. The first
/// message is then reviewed as a follow-up is: the text, five whole
/// drafts, each person's part.
extension CampaignsStore {
    /// The page's button for a campaign whose first message has not gone
    /// to everyone.
    nonisolated static func startTitle(waiting: Int) -> String {
        waiting == 0 ? "Choose the People…" : "Go On with This Campaign…"
    }

    /// Under it: where the campaign stands, and what the button does not do.
    nonisolated static func startReason(waiting: Int, sent: Int) -> String {
        let who = waiting == 1 ? "1 person" : "\(waiting.formatted()) people"
        if waiting == 0 { return "Nobody is in this campaign yet." }
        if sent > 0 {
            return "Stopped part-way: \(who) \(waiting == 1 ? "has" : "have") not been written to. The message is reviewed again before it goes on."
        }
        return "Not sent yet: \(who) \(waiting == 1 ? "waits" : "wait") for your review of the message. Nobody has been written to."
    }

    /// What adding people did, in words: "Added 6. 2 were left out:".
    nonisolated static func addedLine(_ added: CampaignPeopleAdded) -> String {
        let n = Int(added.added), out = added.leftOut.count
        let first = n == 0 ? "Nobody was added." : n == 1 ? "Added 1 person." : "Added \(n.formatted()) people."
        if out == 0 { return first }
        return first + (out == 1 ? " 1 was left out:" : " \(out.formatted()) were left out:")
    }

    /// The hint under the field for each place people come from.
    nonisolated static func sourceHint(_ source: CampaignPeopleSource) -> String {
        switch source {
        case .list: "One person a line, or addresses separated by commas. “Name <address>” keeps the name."
        case .mail: "A search of your mail, as in the search field: label:Customers, or from:example.com. The people of the conversations it finds are added."
        case .contacts: "A name or an address narrows them. Empty adds every contact."
        }
    }
}

extension AppModel {
    /// Why *New Campaign* cannot run now; nil when it can.
    var newCampaignUnavailable: String? {
        openAccountID == nil ? "No account is open" : nil
    }

    /// Ask what the campaign is called and what it is for.
    func newCampaign() {
        guard newCampaignUnavailable == nil else { return }
        campaigns.starting = true
    }

    /// Make the campaign, show its page, and open its first message's
    /// review at the people. Returns what went wrong, if anything.
    func startCampaign(named name: String, aim: String, count: UInt32?) async -> String? {
        guard let core else { return "No account is open" }
        do {
            let message = try await core.campaignStart(name: name, aim: aim, aimCount: count)
            campaigns.starting = false
            await campaigns.load()
            chooseMailbox(Self.campaignMailboxID(message.campaignId))
            await campaigns.loadPage(message.campaignId)
            campaigns.added = nil
            campaigns.followUpNote = nil
            campaigns.followUp = message
            return nil
        } catch {
            return error.message
        }
    }

    /// Keep what was written in a review's text part when it is left
    /// without approving (closed, or gone back to the people). Nil is
    /// unchanged. The review may be closed by now; it is kept all the same.
    func keepCampaignText(_ id: Int64, subject: String?, text: String?) async {
        guard let core, subject != nil || text != nil else { return }
        var changed: CampaignFollowUp?
        if let subject { changed = try? await core.campaignFollowUpSetSubject(id, subject: subject) }
        if let text { changed = (try? await core.campaignFollowUpSetText(id, text: text)) ?? changed }
        if let changed, campaigns.followUp?.id == id { campaigns.followUp = changed }
    }

    /// Add people to the campaign under review. Returns what went wrong,
    /// if anything; what it did is kept for the sheet to say.
    func addCampaignPeople(from source: CampaignPeopleSource, text: String) async -> String? {
        guard let core, let id = campaigns.followUp?.id else { return nil }
        do {
            let added = try await core.campaignStartAdd(id, source: source, text: text)
            if campaigns.followUp?.id == id {
                campaigns.followUp = added.message
                campaigns.added = added
            }
            return nil
        } catch {
            return error.message
        }
    }
}

/// *New Campaign*: what to call it and what it is for. Making it sends
/// nothing; the people and the message come next.
struct CampaignNewSheet: View {
    @Environment(AppModel.self) private var model
    @State private var name = ""
    @State private var aim = ""
    @State private var count = ""
    @State private var error: String?
    @State private var making = false
    @FocusState private var focused: Bool

    var body: some View {
        Dialog(title: "New Campaign",
               message: "One ask to many people, sent as you, a conversation with each. Next you choose the people and write the message. Nothing is sent until you have reviewed it.") {
            TextField("What to call it", text: $name)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .hoverHelp("The campaign's name, in the sidebar and on its label in your mail")
            TextField("What it is for (optional)", text: $aim)
                .textFieldStyle(.roundedBorder)
                .hoverHelp("The aim in your words, shown at the top of the campaign's page")
            TextField("How many agreeing meets the aim (optional)", text: $count)
                .textFieldStyle(.roundedBorder)
                .hoverHelp("A number: the page then counts those who agreed against it")
                .onSubmit { Task { await make() } }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle").font(TypeRole.meta).foregroundStyle(Tone.failure)
            }
        } buttons: {
            CancelButton { model.campaigns.starting = false }
            Button("Choose the People") { Task { await make() } }
                .keyboardShortcut(.defaultAction)
                .disabled(trimmed.isEmpty || making || !countValid)
                .hoverHelp("Make the campaign and choose who it is for (Return)")
        }
        .onAppear { focused = true }
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }
    private var number: UInt32? { UInt32(count.trimmingCharacters(in: .whitespaces)) }
    private var countValid: Bool { count.trimmingCharacters(in: .whitespaces).isEmpty || (number ?? 0) > 0 }

    private func make() async {
        guard !trimmed.isEmpty, !making, countValid else { return }
        making = true
        error = await model.startCampaign(named: trimmed, aim: aim.trimmingCharacters(in: .whitespaces), count: number)
        making = false
    }
}

/// The first part of a first message's review: who it is for. People are
/// added from a list, a search of the user's mail, or their contacts;
/// those left out are listed with why.
struct CampaignStartPeople: View {
    @Environment(AppModel.self) private var model
    let followUp: CampaignFollowUp
    @Binding var error: String?
    /// Called once it shows: the review stays here until the user goes on.
    let stay: () -> Void
    let next: () -> Void
    @State private var source = CampaignPeopleSource.list
    @State private var text = ""
    @State private var busy = false
    /// The field for the chosen source takes the keys: paste or type at once.
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Picker("Add people from", selection: $source) {
                Text("A List").tag(CampaignPeopleSource.list)
                Text("Your Mail").tag(CampaignPeopleSource.mail)
                Text("Your Contacts").tag(CampaignPeopleSource.contacts)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .hoverHelp("Where the people come from. Kaluta does not look for addresses")
            if source == .list {
                TextEditor(text: $text)
                    .font(TypeRole.reading)
                    .scrollContentBackground(.hidden)
                    .padding(Space.s)
                    .background(Tone.controlFill, in: RoundedRectangle(cornerRadius: Radius.control))
                    .frame(height: CampaignStartMetrics.list)
                    .focused($typing)
                    .accessibilityLabel("The list of people")
            } else {
                TextField(source == .mail ? "A search of your mail" : "A name or address (optional)", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .focused($typing)
                    .onSubmit { Task { await add() } }
                    .hoverHelp(source == .mail ? "The people of the conversations this search finds are added"
                        : "Only contacts matching this are added")
            }
            HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                Text(CampaignsStore.sourceHint(source))
                    .font(TypeRole.meta).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Space.m)
                Button("Add These People") { Task { await add() } }
                    .disabled(busy || (source != .contacts && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                    .hoverHelp("Add these people. Each is in the campaign once, and anyone who asked not to be written to is left out")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s) {
                    if let added = model.campaigns.added {
                        Text(CampaignsStore.addedLine(added)).font(TypeRole.meta)
                        ForEach(Array(added.leftOut.enumerated()), id: \.offset) { _, left in
                            HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                                Text(left.entry).font(TypeRole.meta).lineLimit(1)
                                Text(left.why).font(TypeRole.caption).foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                        InsetRule(inset: 0)
                    }
                    ForEach(followUp.people, id: \.email) { person in
                        HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                            Text(person.name).lineLimit(1)
                            if person.name != person.email {
                                Text(person.email).font(TypeRole.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: Space.m)
                            Button("Remove") { Task { await remove(person.email) } }
                                .buttonStyle(.link)
                                .accessibilityLabel("Remove \(person.name)")
                                .hoverHelp("Take \(person.name) out of this campaign")
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: CampaignStartMetrics.people)
            .onAppear {
                stay()
                typing = true
            }
            .onChange(of: source) {
                text = ""
                typing = true
            }
            HStack(spacing: Space.m) {
                Text(count).font(TypeRole.meta).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Button("Write the Message") { next() }
                    .keyboardShortcut(.return, modifiers: .command)
                    .buttonStyle(.borderedProminent)
                    .disabled(followUp.people.isEmpty)
                    .hoverHelp("Go on to the text everyone gets (⌘Return)")
            }
        }
    }

    private var count: String {
        let n = followUp.people.count
        return n == 0 ? "Nobody yet" : n == 1 ? "1 person" : "\(n.formatted()) people"
    }

    private func add() async {
        busy = true
        defer { busy = false }
        error = await model.addCampaignPeople(from: source, text: text)
        if error == nil { text = "" }
    }

    private func remove(_ email: String) async {
        error = await model.changeCampaignFollowUp { core, id throws(CoreClientError) in
            try await core.campaignStartRemove(id, email: email)
        }
    }
}

enum CampaignStartMetrics {
    /// A pasted list: five lines show; more scroll.
    static let list: CGFloat = 96
    /// The people gathered so far.
    static let people: CGFloat = 200
}
