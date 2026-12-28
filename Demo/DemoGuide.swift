import SwiftUI

/// Home's slot for the "Try this" card. Empty outside the demo.
struct DemoGuideSlot: View {
    @Environment(\.demoSession) private var session

    var body: some View {
        if let session, let league = session.league, let side = session.side, let player = league.player {
            DemoGuideCard(session: session, league: league, side: side, player: player)
        }
    }
}

/// A few things to try, each one a shortcut to the right screen. Steps tick off as they're done.
struct DemoGuideCard: View {
    @ObservedObject var session: DemoSession
    let league: DemoLeague
    let side: DemoSide
    @ObservedObject var player: Player

    private struct Item: Identifiable {
        let step: DemoStep
        let title: String
        let detail: String
        let route: DashboardRoute
        let identifier: String
        /// Done as soon as it's opened. The others tick off when the data shows it.
        var isVisit = false
        var id: String { identifier }
    }

    private var items: [Item] {
        let name = player.username ?? DemoLeagueData.playerUsername
        switch side {
        case .player:
            return [
                Item(step: .journey, title: "See your journey", detail: rankUpText,
                     route: .rankTimeline(player: player), identifier: "demoStep-journey", isVisit: true),
                Item(step: .rsvp, title: "RSVP to a night", detail: "There's room at the Fieldhouse. Staff see you on the roster.",
                     route: .gameNight(id: league.openNightID), identifier: "demoStep-rsvp"),
                Item(step: .leaderboard, title: "Check the leaderboard", detail: "Find who's just above you.",
                     route: .leaderboard, identifier: "demoStep-leaderboard", isVisit: true)
            ]
        case .staff:
            return [
                Item(step: .checkIn, title: "Check players in", detail: "\(name) is waiting at the door.",
                     route: .roster(nightID: league.tonightID), identifier: "demoStep-checkIn"),
                Item(step: .suggestTeams, title: "Suggest teams", detail: "Select everyone checked in, get even teams, then tap Record This Game.",
                     route: .roster(nightID: league.tonightID), identifier: "demoStep-suggestTeams"),
                Item(step: .recordGame, title: "Record the game", detail: "Sample stats are filled in. Change any, then submit.",
                     route: .roster(nightID: league.tonightID), identifier: "demoStep-recordGame"),
                Item(step: .seeLadder, title: "See the ladder move", detail: "Ranks update as soon as a game is in.",
                     route: .leaderboard, identifier: "demoStep-seeLadder", isVisit: true)
            ]
        }
    }

    /// "You're 5 RP from Gold III."
    private var rankUpText: String {
        guard let index = RankSystem.index(of: RankSystem.rankName(for: player.rankPoints)),
              index + 1 < RankSystem.tiers.count else { return "Your RP after every game this season." }
        let next = RankSystem.tiers[index + 1]
        return "You're \(next.minPoints - player.rankPoints) RP from \(next.name)."
    }

    var body: some View {
        if !session.hiddenGuides.contains(side) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Try this").brandHeading(22).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button { session.hiddenGuides.insert(side) } label: {
                        Image(systemName: "xmark")
                            .font(.footnote.bold()).foregroundColor(TOTLColor.textMuted)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Hide suggestions")
                    .accessibilityIdentifier("hideDemoGuide")
                }
                ForEach(items) { item in
                    let args = ProcessInfo.processInfo.arguments
                    if args.contains("-xNoGesture") {
                        NavigationLink(value: item.route) { row(item) }
                            .buttonStyle(.plain)
                            .accessibilityValue(session.done.contains(item.step) ? "Done" : "")
                            .accessibilityIdentifier(item.identifier)
                    } else if args.contains("-xNoValue") {
                        NavigationLink(value: item.route) { row(item) }
                            .buttonStyle(.plain)
                            .simultaneousGesture(TapGesture().onEnded { if item.isVisit { session.mark(item.step) } })
                            .accessibilityIdentifier(item.identifier)
                    } else {
                    NavigationLink(value: item.route) { row(item) }
                        .buttonStyle(.plain)
                        .simultaneousGesture(TapGesture().onEnded { if item.isVisit { session.mark(item.step) } })
                        .accessibilityValue(session.done.contains(item.step) ? "Done" : "")
                        .accessibilityIdentifier(item.identifier)
                    }
                }
                if side == .player {
                    Text("Next: switch to Staff view at the top and record \(player.username ?? "your")'s next game.")
                        .font(.footnote).foregroundColor(TOTLColor.textMuted)
                        .padding(.top, 6)
                }
            }
            .padding(.leading, 16).padding(.trailing, 6).padding(.top, 4).padding(.bottom, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardStyle()
        }
    }

    private func row(_ item: Item) -> some View {
        let isDone = session.done.contains(item.step)
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                .foregroundColor(isDone ? TOTLColor.positive : TOTLColor.textMuted)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.subheadline.weight(.semibold)).foregroundColor(TOTLColor.text)
                Text(item.detail).font(.footnote).foregroundColor(TOTLColor.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.caption).foregroundColor(TOTLColor.textMuted)
                .accessibilityHidden(true)
        }
        .padding(.trailing, 10)
        .frame(minHeight: 48)
        .contentShape(Rectangle())
    }
}
