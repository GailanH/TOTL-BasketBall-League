import SwiftUI
import CoreData

struct PlayerOverviewView: View {
    @Environment(\.managedObjectContext) private var viewContext
    @ObservedObject var player: Player

    private var games: [Game] {
        ((player.games as? Set<Game>) ?? []).sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }

    var body: some View {
        let ranked = games.filter { $0.match != nil }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PlayerHeader(player: player)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardStyle()

                if let season = SeasonManager.activeSeason(in: viewContext) {
                    SeasonStatsCard(stats: SeasonHistory.stats(of: player, in: season),
                                    nightsAttended: SeasonHistory.nightsAttended(by: player, in: season))
                }

                VStack(alignment: .leading, spacing: 4) {
                    BrandHeading("Last 5 Games")
                    if !ranked.isEmpty {
                        let wins = ranked.filter(\.won).count
                        let mvps = ranked.filter { $0.award == Award.mvp.rawValue }.count
                        Text("All-time: \(wins)–\(ranked.count - wins) · MVP ×\(mvps)")
                            .font(.subheadline).foregroundColor(TOTLColor.textMuted)
                    }
                }
                .padding(.top, 8)

                if games.isEmpty {
                    Text("No games yet. Your stat lines show up here after your first one.")
                        .font(.subheadline).foregroundColor(TOTLColor.textMuted)
                } else {
                    VStack(spacing: 0) {
                        let shown = Array(games.prefix(5))
                        ForEach(shown, id: \.objectID) { game in
                            GameSummaryRow(game: game)
                                .padding(.horizontal, 16).padding(.vertical, 12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if game.objectID != shown.last?.objectID {
                                Rectangle().fill(TOTLColor.hairline).frame(height: 1)
                            }
                        }
                    }
                    .cardStyle()
                }

                NavigationLink(value: DashboardRoute.seasonHistory(player: player)) {
                    Label("Season History", systemImage: "clock.arrow.circlepath")
                }
                .buttonStyle(.brandSecondary)
                .accessibilityLabel("Season History")
                .accessibilityIdentifier("overviewSeasonHistory")
            }
            .padding()
        }
        .brandScreen()
        .navigationTitle("Player Overview")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Photo, name, membership and rank: the top of Profile and Player Overview.
struct PlayerHeader: View {
    @ObservedObject var player: Player

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                PlayerAvatar(username: player.username, imageData: player.profileImage, size: 64)
                VStack(alignment: .leading, spacing: 2) {
                    Text(player.username ?? "User")
                        .font(TOTLFont.heading(30, relativeTo: .title)).foregroundColor(TOTLColor.text)
                        .lineLimit(2).minimumScaleFactor(0.7)
                    Text("\(player.membership ?? "No") member · \((player.role ?? "player").capitalized)")
                        .font(.subheadline).foregroundColor(TOTLColor.textMuted)
                }
            }
            PlayerRankSummary(player: player)
        }
    }
}

/// Rank, RP, and placement status for a player. Observes the player, so it updates as soon as
/// a game is recorded instead of waiting for the screen to reload.
struct PlayerRankSummary: View {
    @ObservedObject var player: Player

    var body: some View {
        if !AppConstants.isRanked(player.membership) {
            Text("Not ranked. Ranked play is for Competitive members.")
                .font(.subheadline).foregroundColor(TOTLColor.textMuted)
        } else if player.placementGamesRemaining > 0 {
            VStack(alignment: .leading, spacing: 8) {
                Text("Placement: \(player.placementGamesRemaining) game\(player.placementGamesRemaining == 1 ? "" : "s") left")
                    .font(TOTLFont.heading(20)).foregroundColor(TOTLColor.text)
                PlacementBlocks(remaining: player.placementGamesRemaining)
            }
        } else {
            HStack(spacing: 12) {
                TierBadge(rankName: RankSystem.rankName(for: player.rankPoints), size: 18)
                Text("\(player.rankPoints) RP")
                    .font(TOTLFont.display(26, relativeTo: .title2)).foregroundColor(TOTLColor.text)
            }
            .accessibilityElement(children: .combine)
        }
    }
}
