import SwiftUI
import CoreData

/// Full screen: what happened in the player's game and what it did to their rank.
struct ResultRevealView: View {
    let reveal: ResultReveal
    let onDone: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var currentRP: Double
    @State private var settled = false

    private static let countDuration = 1.6

    init(reveal: ResultReveal, onDone: @escaping () -> Void) {
        self.reveal = reveal
        self.onDone = onDone
        _currentRP = State(initialValue: Double(reveal.rpBefore))
    }

    private var celebrates: Bool { reveal.move == .up && !reveal.games.isEmpty }

    var body: some View {
        ZStack {
            TOTLColor.background.ignoresSafeArea()
            ScrollView {
                // Result, then what it did to the rank, then the details: on a small phone the
                // rank-up must not be below the fold.
                VStack(spacing: 16) {
                    if let start = reveal.seasonStart { seasonCard(start) }
                    if reveal.games.count == 1, let game = reveal.games.first {
                        outcome(game)
                    } else if reveal.games.count > 1 {
                        summary
                    }
                    if !reveal.games.isEmpty {
                        RankMeter(start: reveal.rpBefore, end: reveal.rpAfter, current: currentRP,
                                  badgeScale: settled && celebrates ? 1.2 : 1)
                        rankOutcome
                    }
                    if reveal.games.count == 1, let game = reveal.games.first {
                        StatLineRow(stats: game.stats)
                            .padding(.vertical, 12).padding(.horizontal, 6)
                            .cardStyle()
                            .accessibilityIdentifier("revealStats")
                    }
                }
                .padding(.horizontal, 24).padding(.vertical, 16)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            if settled && celebrates && !reduceMotion {
                ConfettiBurst(accent: TOTLColor.tier(reveal.rankAfter))
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button("Continue", action: onDone)
                .buttonStyle(.brandPrimary)
                .accessibilityIdentifier("revealContinue")
                .padding(.horizontal, 24).padding(.vertical, 12)
                .background(TOTLColor.background)
        }
        .task { await play() }
    }

    @MainActor
    private func play() async {
        let final = Double(reveal.rpAfter)
        if reduceMotion {
            currentRP = final
            settled = true
            return
        }
        try? await Task.sleep(nanoseconds: 500_000_000)
        withAnimation(.easeInOut(duration: Self.countDuration)) { currentRP = final }
        try? await Task.sleep(nanoseconds: UInt64(Self.countDuration * 1_000_000_000))
        guard !Task.isCancelled else { return }
        withAnimation(.spring(response: 0.45, dampingFraction: 0.6)) { settled = true }
        if celebrates { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    }

    // MARK: One game

    private func outcome(_ game: ResultReveal.GameLine) -> some View {
        VStack(spacing: 4) {
            Text(game.isPlacement ? "Placement game · \(day(game.date))" : "Ranked game · \(day(game.date))")
                .brandEyebrow()
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { outcomeParts(game) }
                VStack(spacing: 4) { outcomeParts(game) }
            }
        }
    }

    @ViewBuilder
    private func outcomeParts(_ game: ResultReveal.GameLine) -> some View {
        Text(game.won ? "WIN" : "LOSS")
            .font(TOTLFont.display(60)).foregroundColor(TOTLColor.text)
            .lineLimit(1)
            .accessibilityLabel(game.won ? "Win" : "Loss")
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("revealOutcome")
        if let score = game.scoreText {
            Text(score).font(TOTLFont.display(36, relativeTo: .title)).foregroundColor(TOTLColor.textMuted)
                .lineLimit(1)
                .accessibilityLabel("Final score \(game.teamScore ?? 0) to \(game.opponentScore ?? 0)")
        }
        if let award = game.award { AwardTag(award: award, size: 20) }
    }

    // MARK: Several games

    private var summary: some View {
        VStack(spacing: 16) {
            VStack(spacing: 4) {
                Text("Since you were last here").brandEyebrow()
                Text("\(reveal.games.count) games · \(reveal.wins)–\(reveal.losses)".uppercased())
                    .font(TOTLFont.display(40)).foregroundColor(TOTLColor.text)
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .accessibilityLabel("\(reveal.games.count) games: \(reveal.wins) won, \(reveal.losses) lost")
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("revealOutcome")
            }
            VStack(spacing: 0) {
                ForEach(reveal.games) { game in
                    if game.id != reveal.games.first?.id { Divider().overlay(TOTLColor.hairline) }
                    gameRow(game)
                }
            }
            .cardStyle()
        }
    }

    private func gameRow(_ game: ResultReveal.GameLine) -> some View {
        HStack(spacing: 12) {
            Text(game.won ? "W" : "L").font(TOTLFont.display(24, relativeTo: .title2)).frame(minWidth: 22)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text([day(game.date), game.scoreText].compactMap { $0 }.joined(separator: " · "))
                        .font(TOTLFont.label(17, relativeTo: .body))
                    if let award = game.award { AwardTag(award: award) }
                }
                Text(StatField.allCases.map { "\(game.stats[keyPath: $0.keyPath]) \($0.short)" }.joined(separator: "  "))
                    .font(TOTLFont.label(14)).foregroundColor(TOTLColor.textMuted)
            }
            Spacer(minLength: 4)
            Text(RPFormat.signed(game.rpDelta)).font(TOTLFont.display(24, relativeTo: .title2))
                .foregroundColor(RPFormat.color(game.rpDelta))
        }
        .foregroundColor(TOTLColor.text)
        .padding(12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(day(game.date)), \(game.won ? "won" : "lost")\(game.award.map { ", \($0.rawValue)" } ?? ""), \(game.stats.spoken), \(RPFormat.signed(game.rpDelta)) RP")
    }

    // MARK: Rank

    @ViewBuilder
    private var rankOutcome: some View {
        if let text = reveal.rankText {
            VStack(spacing: 8) {
                BrandLine(color: TOTLColor.tier(reveal.rankAfter), height: 5)
                    .frame(maxWidth: settled || reduceMotion ? .infinity : 0)
                Text(text)
                    .font(TOTLFont.heading(reveal.move == .up ? 28 : 21)).foregroundColor(TOTLColor.text)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("revealRank")
            }
            .opacity(settled || reduceMotion ? 1 : 0)
        }
        if reveal.placementGamesLeft > 0 {
            Text("Placement: \(reveal.placementGamesLeft) game\(reveal.placementGamesLeft == 1 ? "" : "s") left. RP changes count double until then.")
                .font(.subheadline).foregroundColor(TOTLColor.textMuted).multilineTextAlignment(.center)
        }
    }

    private func seasonCard(_ start: ResultReveal.SeasonStart) -> some View {
        VStack(spacing: 10) {
            Text("\(start.name) has started").brandHeading(28)
                .accessibilityLabel("\(start.name) has started")
                .accessibilityIdentifier("revealSeason")
            BrandLine().frame(width: 64)
            if let finish = start.lastFinish { Text(finish) }
            Text("Everyone drops \(CompetitiveRules.softResetTierDrop) tiers for the new season. You start at \(start.rank), \(start.rankPoints) RP, with \(CompetitiveRules.placementGames) placement games.")
        }
        .font(.body).foregroundColor(TOTLColor.text)
        .multilineTextAlignment(.center)
        .padding(18)
        .frame(maxWidth: .infinity)
        .cardStyle()
    }

    private func day(_ date: Date) -> String { date.formatted(.dateTime.month(.abbreviated).day()) }
}

/// "Latest game: +12 RP": opens the reveal again. Shows nothing before a player's first game.
struct LatestResultButton: View {
    @ObservedObject var player: Player
    @Environment(\.managedObjectContext) private var viewContext
    @State private var replay: ResultReveal?

    var body: some View {
        if let latest = ResultReveals.latest(for: player, in: viewContext) {
            Button {
                replay = latest
            } label: {
                Label("Latest game: \(RPFormat.signed(latest.netRP)) RP", systemImage: "play.circle")
            }
            .buttonStyle(.brandSecondary)
            .accessibilityHint("Shows the result again")
            .accessibilityIdentifier("replayLatestResult")
            .fullScreenCover(item: $replay) { reveal in
                ResultRevealView(reveal: reveal) { replay = nil }
            }
        }
    }
}
