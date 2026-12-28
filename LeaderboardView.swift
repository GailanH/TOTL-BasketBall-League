import SwiftUI
import CoreData

struct LeaderboardView: View {
    /// The logged-in player. Placed players see a "Your Standing" card (a celebration in the
    /// top 3) that collapses into a pinned bar once it scrolls off screen.
    var viewer: Player? = nil
    /// Set on the Ranks tab: tapping your standing (or "See My Journey") switches to My Rank.
    var onShowJourney: (() -> Void)? = nil
    /// Shown inside the Ranks tab, which supplies its own title.
    var embeddedInRanks = false

    @State private var standingCardVisible = true
    @Environment(\.dynamicTypeSize) private var typeSize

    @FetchRequest(
        sortDescriptors: [SortDescriptor(\Player.rankPoints, order: .reverse)],
        predicate: NSPredicate(format: "membership == %@ AND placementGamesRemaining <= 0", AppConstants.competitiveMembership),
        animation: .default
    ) private var players: FetchedResults<Player>

    /// Competitive players still playing placement games this season. They appear once placed.
    @FetchRequest(
        sortDescriptors: [],
        predicate: NSPredicate(format: "membership == %@ AND placementGamesRemaining > 0", AppConstants.competitiveMembership)
    ) private var inPlacement: FetchedResults<Player>

    @FetchRequest(
        sortDescriptors: [SortDescriptor(\Season.number, order: .reverse)],
        predicate: NSPredicate(format: "isActive == YES")
    ) private var activeSeasons: FetchedResults<Season>

    @FetchRequest(sortDescriptors: [], predicate: NSPredicate(format: "isActive == NO"))
    private var finishedSeasons: FetchedResults<Season>

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(spacing: 16) {
                HStack(spacing: 12) {
                    if let season = activeSeasons.first {
                        BrandEyebrow(season.name ?? "Current Season")
                    }
                    Spacer()
                    if !finishedSeasons.isEmpty {
                        NavigationLink(value: DashboardRoute.pastSeasons) {
                            Label("Past Seasons", systemImage: "clock.arrow.circlepath")
                                .font(TOTLFont.label(17, relativeTo: .subheadline))
                                .foregroundColor(TOTLColor.accent)
                                .frame(minHeight: 44)
                        }
                        .accessibilityIdentifier("pastSeasonsLink")
                    }
                }
                .padding(.horizontal)

                standingHeader
                    .contentShape(Rectangle())
                    .onTapGesture { if standing != nil { onShowJourney?() } }
                    .padding(.horizontal)
                    // Track the card's bottom edge in the scroll view's space while scrolling.
                    // (onGeometryChange updates during scrolls; a preference key didn't, reliably.)
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.frame(in: .named("leaderboard")).maxY
                    } action: { bottom in
                        updateCardVisibility(bottom: bottom)
                    }

                if let onShowJourney, viewer.map({ AppConstants.isRanked($0.membership) }) == true {
                    Button(action: onShowJourney) {
                        Label("See My Journey", systemImage: "chart.line.uptrend.xyaxis")
                    }
                    .buttonStyle(.brandSecondary)
                    .accessibilityLabel("See My Journey")
                    .padding(.horizontal)
                    .accessibilityIdentifier("seeMyJourney")
                }

                if !inPlacement.isEmpty {
                    Text("\(inPlacement.count) player\(inPlacement.count == 1 ? "" : "s") still in placement games")
                        .font(.footnote)
                        .foregroundColor(TOTLColor.textMuted)
                }

                if players.isEmpty {
                    Text("No placed Competitive players yet. Players appear here after their \(CompetitiveRules.placementGames) placement games.")
                        .foregroundColor(TOTLColor.textMuted)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                } else {
                    let all = Array(players)
                    // The top 3 stand on the podium; at accessibility text sizes everyone is a row.
                    let podiumCount = all.count >= 3 && !typeSize.isAccessibilitySize ? 3 : 0
                    if podiumCount > 0 {
                        PodiumView(players: Array(all.prefix(3)), viewerID: viewer?.objectID)
                            .padding(.horizontal)
                            .padding(.top, 8)
                    }
                    if all.count > podiumCount {
                        VStack(spacing: 0) {
                            ForEach(podiumCount..<all.count, id: \.self) { index in
                                LeaderboardRow(player: all[index], place: index + 1,
                                               isViewer: all[index].objectID == viewer?.objectID)
                                    .id(all[index].objectID)
                                if index < all.count - 1 {
                                    Rectangle().fill(TOTLColor.hairline).frame(height: 1)
                                }
                            }
                        }
                        .cardStyle()
                        .padding(.horizontal)
                    }
                }

                Spacer(minLength: 20)
            }
        }
        .coordinateSpace(name: "leaderboard")
        // An overlay, not a safe-area inset: the bar floats over the list without moving it,
        // so showing the bar can't push the card back into view.
        .overlay(alignment: .top) {
            if !standingCardVisible, let standing, let viewer {
                CompactStandingBar(standing: standing) {
                    withAnimation { proxy.scrollTo(viewer.objectID, anchor: .center) }
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        }
        .brandScreen()
        .navigationTitle(embeddedInRanks ? "Ranks" : "Leaderboard")
    }

    /// Celebration for the top 3, a standing card for everyone else who's placed, and a
    /// placement note for Competitive players who aren't placed yet.
    @ViewBuilder
    private var standingHeader: some View {
        let seasonName = activeSeasons.first?.name ?? "this season"
        if let standing {
            if standing.place <= 3 {
                PodiumCelebrationBanner(standing: standing, seasonName: seasonName)
            } else {
                StandingCard(standing: standing, seasonName: seasonName)
            }
        } else if let viewer, AppConstants.isRanked(viewer.membership), viewer.placementGamesRemaining > 0 {
            VStack(alignment: .leading, spacing: 10) {
                Text("You're in placement")
                    .font(TOTLFont.heading(26)).foregroundColor(TOTLColor.text)
                PlacementBlocks(remaining: viewer.placementGamesRemaining)
                Text("\(viewer.placementGamesRemaining) placement game\(viewer.placementGamesRemaining == 1 ? "" : "s") left. You'll appear on the leaderboard once you're placed.")
                    .font(.subheadline)
                    .foregroundColor(TOTLColor.textMuted)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardStyle()
        }
    }

    /// Hysteresis: collapse once the card is fully off screen (its bottom edge above the top of
    /// the scroll view), expand again only when a good part of it is back, so the bar can't
    /// flicker at the boundary.
    private func updateCardVisibility(bottom: CGFloat) {
        let visible = standingCardVisible ? bottom > 0 : bottom > 80
        if visible != standingCardVisible {
            withAnimation(.easeInOut(duration: 0.2)) { standingCardVisible = visible }
        }
    }

    /// The viewer's standing, if they're on the leaderboard.
    private var standing: LeaderboardStanding? {
        guard let viewer, let index = players.firstIndex(where: { $0.objectID == viewer.objectID }) else { return nil }
        let ranking = players.map { (username: $0.username ?? "Unknown", rankPoints: $0.rankPoints) }
        return LeaderboardStanding(ranking: ranking, index: index)
    }

}

/// One player on the leaderboard: place, name, tier, RP.
struct LeaderboardRow: View {
    @ObservedObject var player: Player
    let place: Int
    let isViewer: Bool
    @ScaledMetric(relativeTo: .title2) private var placeWidth: CGFloat = 34

    var body: some View {
        HStack(spacing: 12) {
            Text("\(place)")
                .font(TOTLFont.display(24, relativeTo: .title2))
                .foregroundColor(isViewer ? TOTLColor.text : TOTLColor.textMuted)
                .lineLimit(1).minimumScaleFactor(0.6)
                .frame(width: placeWidth, alignment: .leading)
                .accessibilityHidden(true)
            PlayerAvatar(username: player.username, imageData: player.profileImage, size: 40)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(player.username ?? "Unknown")
                        .font(.body.weight(.semibold)).foregroundColor(TOTLColor.text)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .accessibilityLabel("\(place). \(player.username ?? "Unknown")")
                    if isViewer { BrandTag(text: "You", filled: true) }
                    if let staff = StaffTag.label(for: player) { BrandTag(text: staff) }
                }
                TierBadge(rankName: RankSystem.rankName(for: player.rankPoints))
            }
            Spacer(minLength: 4)
            Text("\(player.rankPoints)")
                .font(TOTLFont.display(22, relativeTo: .title3)).foregroundColor(TOTLColor.text)
                .accessibilityLabel("\(player.rankPoints) RP")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(isViewer ? TOTLColor.text.opacity(0.07) : .clear)
    }
}

enum StaffTag {
    static func label(for player: Player) -> String? {
        switch player.role {
        case AppConstants.employeeRole, AppConstants.administratorRole: return "Staff"
        default: return nil
        }
    }
}

/// Places 1–3 on blocks: 2nd, 1st, 3rd. Gold, silver and bronze are medals here, not tiers.
struct PodiumView: View {
    /// Exactly three, best first.
    let players: [Player]
    let viewerID: NSManagedObjectID?

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            column(place: 2, blockHeight: 58)
            column(place: 1, blockHeight: 84)
            column(place: 3, blockHeight: 42)
        }
    }

    private func column(place: Int, blockHeight: CGFloat) -> some View {
        let player = players[place - 1]
        return VStack(spacing: 6) {
            PlayerAvatar(username: player.username, imageData: player.profileImage, size: place == 1 ? 60 : 48)
            if player.objectID == viewerID { BrandTag(text: "You", filled: true) }
            Text(player.username ?? "Unknown")
                .font(.subheadline.weight(.semibold)).foregroundColor(TOTLColor.text)
                .lineLimit(1).minimumScaleFactor(0.6)
                .accessibilityLabel("\(place). \(player.username ?? "Unknown")")
            TierBadge(rankName: RankSystem.rankName(for: player.rankPoints), size: 13)
            Text("\(player.rankPoints) RP")
                .font(TOTLFont.display(18, relativeTo: .headline)).foregroundColor(TOTLColor.text)
                .lineLimit(1).minimumScaleFactor(0.6)
            ZStack {
                Podium.color(for: place) ?? TOTLColor.hairline
                Text("\(place)")
                    .font(.custom("Anton-Regular", fixedSize: min(40, blockHeight * 0.62)))
                    .foregroundColor(TOTLColor.ink)
            }
            .frame(height: blockHeight)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .accessibilityLabel("\(Podium.ordinal(place)) place")
        }
        .frame(maxWidth: .infinity)
        .id(player.objectID)
    }
}
