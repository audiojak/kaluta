import SwiftUI

/// A campaign's page (ADR 0027, spec §14.17): what it is for and how it
/// stands, then the people in lists by state. Choosing a person shows
/// their conversation; Return opens it in the list's place.
struct CampaignPageView: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let page = model.campaigns.page {
                CampaignSummary(campaign: page.campaign, owed: page.campaign.running ? model.campaignRepliesOwed : 0,
                                elsewhere: model.campaignRepliesOwed > Int(page.campaign.toAnswer),
                                page: page, note: model.campaigns.followUpNote, queue: model.campaigns.queue,
                                stop: { Task { await model.stopCampaignQueue() } },
                                followUp: { Task { await model.beginCampaignFollowUp() } }) {
                    Task { await model.beginCampaignRound() }
                }
                people(page)
            } else if let error = model.campaigns.error {
                ContentUnavailableView("This Campaign Could Not Be Read", systemImage: "exclamationmark.triangle",
                                       description: Text(error))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // A follow-up's review (ADR 0027 line 4), over the campaign it is for.
        .sheet(item: Binding(get: { model.campaigns.followUp },
                             set: { if $0 == nil, model.campaigns.followUp != nil { model.closeCampaignFollowUp() } })) { followUp in
            CampaignFollowUpSheet(followUp: followUp)
        }
        // The page shown is this campaign's, however the column came to it.
        .task(id: model.openCampaignID) {
            if let id = model.openCampaignID, model.campaigns.page?.campaign.id != id {
                await model.campaigns.loadPage(id)
            }
        }
    }

    private func people(_ page: CampaignPage) -> some View {
        ScrollViewReader { proxy in
            list(page)
                // Reached from a figure on Today: its list is brought up
                // and its first person chosen.
                .task(id: [String(page.campaign.id), model.campaigns.showState ?? ""]) {
                    guard let state = model.campaigns.showState, page.campaign.id == model.openCampaignID else { return }
                    model.campaigns.showState = nil
                    guard let first = page.people.first(where: { $0.state == state }) else { return }
                    model.selectCampaignPerson(first.email)
                    // The rows are laid out a turn after the page arrives.
                    try? await Task.sleep(for: .milliseconds(100))
                    proxy.scrollTo(first.email, anchor: .center)
                }
        }
    }

    private func list(_ page: CampaignPage) -> some View {
        List(selection: Binding(get: { model.campaigns.selection }, set: { model.selectCampaignPerson($0) })) {
            ForEach(CampaignsStore.sections(page)) { section in
                Section {
                    ForEach(section.people, id: \.email) { person in
                        CampaignPersonRow(person: person)
                            .background(FocusRegionProbe(cycle: model.focus, region: .list))
                            .tag(person.email)
                    }
                } header: {
                    HStack(spacing: Space.s) {
                        Text(CampaignsStore.title(section.state))
                        Text(section.people.count.formatted()).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .listStyle(.inset)
        // The page's ground shows through, as on the other pages.
        .scrollContentBackground(.hidden)
        .focused($focused)
        // Focus comes in from the sidebar (Tab), as for the thread list.
        .onChange(of: model.threadListFocusRequests) {
            focused = true
            if model.campaigns.selection == nil, let first = page.people.first {
                model.selectCampaignPerson(first.email)
            }
        }
    }
}

/// The head of a campaign's page: its aim, the outcome against it, and
/// the counts, each with its base (ADR 0027 line 12).
private struct CampaignSummary: View {
    let campaign: Campaign
    /// Replies the round would hold now, across the running campaigns.
    let owed: Int
    /// Some of them are another campaign's.
    let elsewhere: Bool
    let page: CampaignPage
    /// What the last follow-up action did, said once.
    let note: String?
    /// How the account's queue stands.
    let queue: CampaignQueueStatus?
    let stop: () -> Void
    let followUp: () -> Void
    let startRound: () -> Void

    var body: some View {
        let sent = Int(campaign.sentTo)
        let answered = CampaignsStore.count(campaign, CampaignsStore.answered)
        let agreed = CampaignsStore.count(campaign, ["agreed"])
        let bounced = CampaignsStore.count(campaign, ["bounced"])
        VStack(alignment: .leading, spacing: Space.l) {
            HStack(alignment: .firstTextBaseline, spacing: Space.l) {
                if !campaign.aim.isEmpty {
                    Text(campaign.aim).font(TypeRole.reading).fixedSize(horizontal: false, vertical: true)
                } else if !campaign.running {
                    Text("Ended").font(TypeRole.reading).foregroundStyle(.secondary)
                }
                Spacer(minLength: Space.m)
                Menu("Campaign") { CampaignActions(campaign: campaign) }
                    .fixedSize()
                    .controlSize(.small)
                    .hoverHelp("Rename this campaign, end it or set it running again, or remove it from Kaluta")
            }
            HStack(alignment: .top, spacing: Space.page) {
                if let aim = campaign.aimCount {
                    figure("\(agreed.formatted()) of \(aim.formatted())", "agreed, of the aim")
                }
                // A campaign nobody has been written to has no answers to count.
                if sent > 0 || !page.starting {
                    figure("\(answered.formatted()) of \(sent.formatted())", "answered, of those sent to")
                }
                if bounced > 0 { figure("\(bounced.formatted()) of \(sent.formatted())", "bounced") }
            }
            // What there is to do: the round (spec §14.17).
            if owed > 0 {
                let round = Button(owed == 1 ? "Answer 1 Reply" : "Answer \(owed.formatted()) Replies", action: startRound)
                    .hoverHelp(elsewhere ? "The replies to answer across your running campaigns, one at a time"
                        : "The replies to answer, one at a time")
                // One thing leads: on a campaign not sent yet, going on with it.
                if page.starting { round.buttonStyle(.bordered) } else { round.buttonStyle(.borderedProminent) }
            }
            followUps
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // In line with the title above and the rows below.
        .padding(.horizontal, Space.xl)
        .padding(.vertical, Space.xl)
    }

    /// The follow-up: one that is due or under review, and how the last went.
    @ViewBuilder private var followUps: some View {
        if page.starting || page.followUpOpen || page.followUpDue != nil || page.followUp != nil || note != nil {
            VStack(alignment: .leading, spacing: Space.s) {
                if page.starting {
                    let waiting = CampaignsStore.count(campaign, ["not_sent"])
                    Button(CampaignsStore.startTitle(waiting: waiting), action: followUp)
                        .buttonStyle(.borderedProminent)
                        .hoverHelp("Take up this campaign where you left it: its people, its message and the review. Nothing is sent from this button")
                    Text(CampaignsStore.startReason(waiting: waiting, sent: Int(campaign.sentTo)))
                        .font(TypeRole.meta).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                } else if page.followUpOpen {
                    Button("Go On with the Follow-Up…", action: followUp)
                        .hoverHelp("Take up the follow-up's review where you left it. Nobody has been written to")
                } else if let due = page.followUpDue {
                    Button(CampaignsStore.followUpTitle(due), action: followUp)
                        .hoverHelp("Write and review a follow-up to those who have not answered. Nothing is sent from this button")
                    Text(CampaignsStore.followUpReason(due))
                        .font(TypeRole.meta).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if let note {
                    Text(note).font(TypeRole.meta).fixedSize(horizontal: false, vertical: true)
                }
                if let progress = page.followUp {
                    Text(CampaignsStore.followUpProgress(progress))
                        .font(TypeRole.meta).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if progress.waiting > 0 {
                        if let line = queue.flatMap({ CampaignsStore.queueLine($0) }) {
                            Text(line).font(TypeRole.meta).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Button(progress.waiting == 1 ? "Stop the 1 Not Yet Sent" : "Stop the \(progress.waiting.formatted()) Not Yet Sent",
                               action: stop)
                            .hoverHelp("Take those not yet written to out of the queue, leaving what has gone as sent")
                    }
                }
            }
        }
    }

    private func figure(_ value: String, _ caption: String) -> some View {
        VStack(alignment: .leading, spacing: Space.hair) {
            Text(value).font(TypeRole.figure)
            Text(caption).font(TypeRole.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A person in a campaign: their name and address, and what they last said.
private struct CampaignPersonRow: View {
    let person: CampaignPerson

    var body: some View {
        VStack(alignment: .leading, spacing: Space.hair) {
            HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                Text(person.name).lineLimit(1)
                if person.name != person.email {
                    Text(person.email).font(TypeRole.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: Space.m)
                // Owed an answer though their state says otherwise.
                if person.owed, person.state != "to_answer" {
                    Text("Wrote again").font(TypeRole.caption).foregroundStyle(.secondary)
                }
                if person.byUser {
                    Text("Set by you").font(TypeRole.caption).foregroundStyle(.secondary)
                }
            }
            if !detail.isEmpty {
                Text(detail).font(TypeRole.meta).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.vertical, Space.xs)
        .accessibilityElement(children: .combine)
    }

    /// Why they were left out, else what they last said.
    private var detail: String { person.note.isEmpty ? person.lastSaid : person.note }
}

/// The sheets campaigns put over the mail window: naming one made from a
/// search, starting a new one, renaming, and the question before removing.
/// One modifier, so the window's own chain stays short enough to compile.
struct CampaignSheets: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        let campaigns = Bindable(model.campaigns)
        content
            .sheet(item: campaigns.naming) { naming in
                CampaignNameSheet(naming: naming)
            }
            .sheet(isPresented: campaigns.starting) {
                CampaignNewSheet()
            }
            .sheet(item: campaigns.renaming) { chosen in
                CampaignRenameSheet(campaign: chosen.campaign)
            }
            // Removing cannot be undone, so it is asked first (ADR 0006).
            .confirmationDialog(removeTitle, isPresented: removing, presenting: model.campaigns.removing) { chosen in
                Button("Remove Campaign", role: .destructive) { // no-help: confirmation dialog button
                    Task { await model.removeCampaign(chosen.id) }
                }
            } message: { chosen in
                Text(CampaignsStore.removeMessage(chosen.campaign))
            }
    }

    private var removeTitle: String {
        "Remove “\(model.campaigns.removing?.campaign.name ?? "")” from Kaluta?"
    }

    private var removing: Binding<Bool> {
        Binding(get: { model.campaigns.removing != nil }, set: { if !$0 { model.campaigns.removing = nil } })
    }
}

/// What can be done to a campaign as a whole, in the sidebar row's menu
/// and the page's: rename, end or set running again, remove.
struct CampaignActions: View {
    @Environment(AppModel.self) private var model
    let campaign: Campaign

    var body: some View {
        Button("Rename…") { model.campaigns.renaming = .init(campaign: campaign) } // no-help: menu
        if campaign.running {
            Button("End Campaign") { Task { await model.setCampaign(campaign.id, running: false) } } // no-help: menu
        } else {
            Button("Set Running Again") { Task { await model.setCampaign(campaign.id, running: true) } } // no-help: menu
        }
        Divider() // menu
        Button("Remove from Kaluta…", role: .destructive) { // no-help: menu
            model.campaigns.removing = .init(campaign: campaign)
        }
    }
}

/// *Rename…*: another name for a campaign. Its label in the mail service
/// keeps the name it was made with.
struct CampaignRenameSheet: View {
    @Environment(AppModel.self) private var model
    let campaign: Campaign
    @State private var name = ""
    @State private var error: String?
    @State private var saving = false
    @FocusState private var focused: Bool

    var body: some View {
        Dialog(title: "Rename Campaign",
               message: "The label on its conversations in your mail service keeps the name it was made with.") {
            TextField("What to call it", text: $name)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit { Task { await save() } }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle").font(TypeRole.meta).foregroundStyle(Tone.failure)
            }
        } buttons: {
            CancelButton { model.campaigns.renaming = nil }
            Button("Rename") { Task { await save() } }
                .keyboardShortcut(.defaultAction)
                .disabled(trimmed.isEmpty || trimmed == campaign.name || saving)
                .hoverHelp("Give the campaign this name (Return)")
        }
        .onAppear {
            name = campaign.name
            focused = true
        }
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }

    private func save() async {
        guard !trimmed.isEmpty, trimmed != campaign.name, !saving else { return }
        saving = true
        error = await model.renameCampaign(campaign.id, to: trimmed)
        saving = false
    }
}

/// *Make a Campaign from These*: a name for the campaign a search of Sent
/// would make, with what making it does and does not do.
struct CampaignNameSheet: View {
    @Environment(AppModel.self) private var model
    let naming: CampaignsStore.Naming
    @State private var name = ""
    @State private var error: String?
    @State private var making = false
    @FocusState private var focused: Bool

    var body: some View {
        Dialog(title: "Make a Campaign from These",
               message: "Kaluta reads what you sent and what followed, and puts each person in one state. It sends nothing. The conversations get a label, so they can be found in your mail service too.") {
            TextField("What to call it", text: $name)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit { Task { await make() } }
            Text(found).font(TypeRole.meta).foregroundStyle(.secondary)
            if let error {
                Label(error, systemImage: "exclamationmark.triangle").font(TypeRole.meta).foregroundStyle(Tone.failure)
            }
        } buttons: {
            CancelButton { model.campaigns.naming = nil }
            Button("Make Campaign") { Task { await make() } }
                .keyboardShortcut(.defaultAction)
                .disabled(trimmed.isEmpty || making)
                .hoverHelp("Make the campaign and show its page (Return)")
        }
        .onAppear { focused = true }
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }

    private var found: String {
        let count = naming.found == 1 ? "1 conversation" : "\(naming.found.formatted()) conversations"
        return naming.more ? "More than \(count) found: all of them are read" : "\(count) found"
    }

    private func make() async {
        guard !trimmed.isEmpty, !making else { return }
        making = true
        error = await model.makeCampaign(named: trimmed, from: naming.query)
        making = false
    }
}
