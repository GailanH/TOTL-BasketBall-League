import SwiftUI
import CoreData

// The Home tab's cards: where you stand, your next game night, your last game, your season.

/// Place, tier and progress for ranked players; placement progress for new ones; what a
/// Competitive membership adds for everyone else.
struct HomeStandingCard: View {
    @ObservedObject var player: Player

    /// Same order as the leaderboard.
    @FetchRequest(
        sortDescriptors: [SortDescriptor(\Player.rankPoints, order: .reverse)],
        predicate: NSPredicate(format: "membership == %@ AND placementGamesRemaining <= 0", AppConstants.competitiveMembership)
    ) private var placed: FetchedResults<Player>

    var body: some View {
        if !AppConstants.isRanked(player.membership) {
            unranked
        } else if player.placementGamesRemaining > 0 {
            placement
        } else {
            NavigationLink(value: DashboardRoute.leaderboard) { ranked }
                .buttonStyle(.plain)
                .accessibilityIdentifier("homeStandingCard")
        }
    }

    private var ranked: some View {
        let rank = RankSystem.rankName(for: player.rankPoints)
        let standing = self.standing
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                BrandEyebrow("Your Standing")
                Spacer()
                TierBadge(rankName: rank, size: 16)
            }
            HStack(alignment: .lastTextBaseline, spacing: 8) {
                if let standing {
                    Text("#\(standing.place)")
                        .font(TOTLFont.display(60))
                        .foregroundColor(TOTLColor.text)
                    Text("of \(standing.totalPlayers)")
                        .font(TOTLFont.label(20, relativeTo: .title3))
                        .foregroundColor(TOTLColor.textMuted)
                }
                Spacer(minLength: 8)
                Text("\(player.rankPoints)")
                    .font(TOTLFont.display(36))
                    .foregroundColor(TOTLColor.text)
                Text("RP")
                    .font(TOTLFont.label(20, relativeTo: .title3))
                    .foregroundColor(TOTLColor.textMuted)
            }
            .lineLimit(1).minimumScaleFactor(0.6)

            TierProgressLine(rankName: rank, progress: standing?.tierProgress ?? 0)

            HStack {
                Text(progressText(standing)).font(.subheadline).foregroundColor(TOTLColor.text)
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    .foregroundColor(TOTLColor.textMuted).accessibilityHidden(true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var placement: some View {
        let left = player.placementGamesRemaining
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                BrandEyebrow("Your Standing")
                Spacer()
                BrandTag(text: "Unplaced")
            }
            Text("Placement: \(left) game\(left == 1 ? "" : "s") left")
                .font(TOTLFont.heading(28)).foregroundColor(TOTLColor.text)
            PlacementBlocks(remaining: left)
            Text("Placement games count double. Finish them to join the leaderboard.")
                .font(.subheadline).foregroundColor(TOTLColor.textMuted)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private var unranked: some View {
        VStack(alignment: .leading, spacing: 8) {
            BrandEyebrow("Your Standing")
            Text("Not ranked").font(TOTLFont.heading(28)).foregroundColor(TOTLColor.text)
            Text("Ranked play is for Competitive members. Ask staff to switch your membership.")
                .font(.subheadline).foregroundColor(TOTLColor.textMuted)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private var standing: LeaderboardStanding? {
        guard let index = placed.firstIndex(where: { $0.objectID == player.objectID }) else { return nil }
        return LeaderboardStanding(ranking: placed.map { (username: $0.username ?? "Unknown", rankPoints: $0.rankPoints) },
                                   index: index)
    }

    private func progressText(_ standing: LeaderboardStanding?) -> String {
        guard let next = standing?.nextTier else { return "Top tier" }
        return "\(next.rpToGo) RP to \(next.name)"
    }
}

/// The next night, with the RSVP state and the one thing to do about it: RSVP, or get there.
struct NextGameNightCard: View {
    let night: GameNightRecord
    let myState: MyRSVPState?
    let viewer: NightViewer?

    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            BrandLine()
            VStack(alignment: .leading, spacing: 14) {
                NavigationLink(value: DashboardRoute.gameNight(id: night.id)) { summary }
                    .buttonStyle(.plain)
                actions
            }
            .padding(16)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private var summary: some View {
        let status = night.displayStatus()
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                BrandEyebrow("Next Game Night")
                Spacer()
                if status == .cancelled {
                    StatusBadge(status: status)
                } else if let badge = MyRSVPBadge(state: myState) {
                    badge
                } else if status != .scheduled {
                    StatusBadge(status: status)
                }
            }
            Text(GameNightFormat.day(night.startDate))
                .font(TOTLFont.display(36)).textCase(.uppercase)
                .foregroundColor(TOTLColor.text)
                .strikethrough(status == .cancelled)
                .accessibilityLabel(GameNightFormat.day(night.startDate))
            Text("\(GameNightFormat.time(night.startDate)) – \(GameNightFormat.time(night.endDate))")
                .font(TOTLFont.heading(22)).foregroundColor(TOTLColor.text)
            Text("\(night.venue.name) · \(night.venue.shortAddress)")
                .font(.subheadline).foregroundColor(TOTLColor.textMuted)
            if status == .scheduled || status == .full {
                Text(night.availabilityText).font(.subheadline).foregroundColor(TOTLColor.textMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("gameNightRow")
    }

    @ViewBuilder
    private var actions: some View {
        if canRSVP {
            let title = night.spotsLeft > 0 ? "RSVP" : "Join Waitlist"
            NavigationLink(value: DashboardRoute.gameNight(id: night.id)) { BrandLabel(title) }
                .buttonStyle(.brandPrimary)
                .accessibilityIdentifier("homeRSVP")
        } else if case .confirmed = myState, !night.isCancelled, let url = night.venue.mapsURL {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { directions(url); details }
                VStack(spacing: 10) { directions(url); details }
            }
        } else {
            details
        }
    }

    private func directions(_ url: URL) -> some View {
        Button { openURL(url) } label: { BrandLabel("Directions") }
            .buttonStyle(.brandPrimary)
    }

    private var details: some View {
        NavigationLink(value: DashboardRoute.gameNight(id: night.id)) { BrandLabel("Details") }
            .buttonStyle(.brandSecondary)
    }

    private var canRSVP: Bool {
        guard let viewer, myState == nil || myState == MyRSVPState.none else { return false }
        return RSVPPolicy.refusalToRSVP(night: night, membership: viewer.membership, alreadyActive: false, now: Date()) == nil
    }
}

/// "+20 RP · MVP": the last recorded game. Hidden until there is one.
struct LastGameCard: View {
    @ObservedObject var player: Player

    var body: some View {
        if let game = lastGame {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    BrandEyebrow("Last Game")
                    Spacer()
                    Text(game.date?.formatted(date: .abbreviated, time: .omitted) ?? "")
                        .font(.footnote).foregroundColor(TOTLColor.textMuted)
                }
                HStack(alignment: .center, spacing: 10) {
                    RPDelta(value: game.rpDelta, size: 36)
                    BrandTag(text: game.won ? "Win" : "Loss", color: game.won ? TOTLColor.positive : TOTLColor.negative)
                    if let award = game.award { BrandTag(text: award, filled: true) }
                }
                Text(GameSummaryRow.statLine(game))
                    .font(.footnote.monospacedDigit()).foregroundColor(TOTLColor.textMuted)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardStyle()
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("lastGameCard")
        }
    }

    private var lastGame: Game? {
        ((player.games as? Set<Game>) ?? [])
            .filter { $0.match != nil }
            .max { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }
    }
}

/// This season's record in one row. Hidden until there's a game.
struct SeasonRecordCard: View {
    @Environment(\.managedObjectContext) private var viewContext
    @ObservedObject var player: Player

    var body: some View {
        if let season = SeasonManager.activeSeason(in: viewContext) {
            let stats = SeasonHistory.stats(of: player, in: season)
            if stats.games > 0 {
                VStack(alignment: .leading, spacing: 10) {
                    BrandEyebrow("\(season.name ?? "Season") Record")
                    StatStrip(items: [
                        .init(label: "W–L", value: "\(stats.wins)–\(stats.losses)"),
                        .init(label: "Win %", value: "\(Int((stats.winRate * 100).rounded()))%"),
                        .init(label: "PPG", value: SeasonStats.format(stats.averages.points)),
                        .init(label: "MVP", value: "\(stats.mvps)"),
                        .init(label: "Net RP", value: RPText.signed(stats.netRP), color: RPText.color(stats.netRP))
                    ], size: 26)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardStyle()
                .accessibilityIdentifier("seasonRecordCard")
            }
        }
    }
}
