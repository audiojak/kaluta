import SwiftUI

/// Campaigns on Today (ADR 0027, spec §14.17, step C9): a card for each
/// running campaign with what it needs now, each figure with its base and
/// opening the list it counts. No running campaign, no section.
extension CampaignsStore {
    /// One figure of a campaign's card.
    struct CardFigure: Identifiable, Equatable {
        /// The list of the page it opens.
        let state: String
        let figure: String
        let label: String
        /// Nobody is in it: drawn quietly.
        let empty: Bool
        var id: String { state }
    }

    /// The campaigns that have a card: those running, in the sidebar's order.
    nonisolated static func cards(_ list: [Campaign]) -> [Campaign] { list.filter(\.running) }

    /// The card's three figures: replies to answer, those silent (a
    /// follow-up due to them, when one is), and mail that came back.
    /// Each is a count, with the people written to named beside it as
    /// its base; never a rate (ADR 0029 line 6, ADR 0027 line 12).
    /// Empty for a campaign that has written to nobody yet.
    nonisolated static func cardFigures(_ c: Campaign) -> [CardFigure] {
        let sent = Int(c.sentTo)
        guard sent > 0 else { return [] }
        let owed = Int(c.toAnswer), silent = count(c, ["no_answer"]), due = Int(c.followUpDue)
        let bounced = count(c, ["bounced"])
        let base = ", of \(sent.formatted()) sent to"
        return [
            .init(state: "to_answer", figure: owed.formatted(), label: "to answer today", empty: owed == 0),
            due > 0 ? .init(state: "no_answer", figure: due.formatted(), label: "follow-up due" + base, empty: false)
                    : .init(state: "no_answer", figure: silent.formatted(), label: "no answer yet" + base,
                            empty: silent == 0),
            .init(state: "bounced", figure: bounced.formatted(), label: "bounced" + base, empty: bounced == 0),
        ]
    }

    /// Under the card's name: the outcome against the aim, else how many
    /// answered; for one not sent yet, that it is not.
    nonisolated static func cardOutcome(_ c: Campaign) -> String {
        let sent = Int(c.sentTo)
        guard sent > 0 else {
            return "Not sent yet · \(c.people == 1 ? "1 person" : "\(c.people.formatted()) people")"
        }
        if let aim = c.aimCount { return "\(count(c, ["agreed"]).formatted()) of \(aim.formatted()) agreed" }
        return "\(count(c, answered).formatted()) of \(sent.formatted()) answered"
    }

    /// What a figure's button does, said on hover.
    nonisolated static func cardHelp(_ figure: CardFigure, in name: String) -> String {
        switch figure.state {
        case "to_answer": "Open \(name) at the replies to answer"
        case "bounced": "Open \(name) at the mail that came back"
        default: "Open \(name) at the people who have not answered"
        }
    }

    /// The line under Today's headline: "4 replies to your campaigns are waiting".
    nonisolated static func waitingLine(_ replies: Int, campaigns: Int) -> String? {
        guard replies > 0 else { return nil }
        let whose = campaigns == 1 ? "your campaign" : "your campaigns"
        return replies == 1 ? "1 reply to \(whose) is waiting" : "\(replies.formatted()) replies to \(whose) are waiting"
    }
}

extension AppModel {
    /// Open a campaign's page, at one of its lists when a state is given.
    func openCampaign(_ id: Int64, at state: String? = nil) {
        campaigns.showState = state
        chooseMailbox(Self.campaignMailboxID(id))
    }
}

/// The running campaigns on Today, two a row when there is room.
struct CampaignCardsSection: View {
    let campaigns: [Campaign]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            Text("Campaigns").font(TypeRole.workflowHeading)
                // In line with the cards' own text, as This week's heading is.
                .padding(.leading, Space.xxl)
                .accessibilityAddTraits(.isHeader)
            RowGrid(count: min(campaigns.count, 2), minimum: Self.cardMinimum) {
                ForEach(campaigns, id: \.id) { CampaignCard(campaign: $0) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    static var cardMinimum: CGFloat { 400 }
}

/// One campaign: its name and outcome, which open its page, and its figures.
private struct CampaignCard: View {
    @Environment(AppModel.self) private var model
    let campaign: Campaign

    var body: some View {
        let figures = CampaignsStore.cardFigures(campaign)
        VStack(alignment: .leading, spacing: Space.l) {
            Button { model.openCampaign(campaign.id) } label: {
                VStack(alignment: .leading, spacing: Space.xs) {
                    HStack(spacing: Space.m) {
                        Circle().fill(Tone.workflow(.campaign)).frame(width: Space.l, height: Space.l)
                        Text(campaign.name).font(TypeRole.workflowControl).lineLimit(1)
                    }
                    Text(CampaignsStore.cardOutcome(campaign)).font(TypeRole.workflowContext)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .hoverHelp("Open \(campaign.name)")
            if !figures.isEmpty {
                HStack(alignment: .top, spacing: Space.xl) {
                    ForEach(figures) { figure in
                        Button { model.openCampaign(campaign.id, at: figure.state) } label: {
                            VStack(alignment: .leading, spacing: Space.xs) {
                                Text(figure.figure).font(TypeRole.workflowWeekFigure).lineLimit(1)
                                    .foregroundStyle(figure.empty ? .secondary : .primary)
                                Text(figure.label).font(TypeRole.workflowKey).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .hoverHelp(CampaignsStore.cardHelp(figure, in: campaign.name))
                        .accessibilityLabel("\(figure.figure) \(figure.label)")
                    }
                }
            }
        }
        .padding(Space.xxl)
        .frame(maxWidth: .infinity, minHeight: Self.height, alignment: .topLeading)
        .background(Tone.workflowSurface, in: RoundedRectangle(cornerRadius: Radius.panel))
    }

    static var height: CGFloat { 132 }
}
