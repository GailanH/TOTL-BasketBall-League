import SwiftUI
import CoreData
import Charts

/// A player's journey through the ranks in one season (the current one unless `season` is
/// given): RP after every ranked game with the tier boundaries drawn in, their stats and
/// averages, and that season's rank changes. Past seasons are reached from Season History.
struct RankHistoryTimelineView: View {
    @Environment(\.managedObjectContext) private var viewContext
    @ObservedObject var player: Player
    /// nil = the active season.
    var season: Season? = nil
    /// Shown inside the Ranks tab, which supplies its own title.
    var embeddedInRanks = false

    @State private var journey: RankJourney?
    @State private var seasonName = ""
    @State private var rankChanges: [RankChangeRow] = []
    @State private var stats: SeasonStats = .empty
    @State private var nightsAttended = 0
    @State private var finish: SeasonResult?
    @State private var isPastSeason = false
    @State private var hasHistory = false

    struct RankChangeRow: Identifiable {
        let id: UUID
        let rank: String
        let date: Date
        let isSeasonReset: Bool
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    if !seasonName.isEmpty {
                        BrandEyebrow(isPastSeason ? "\(seasonName) · Finished" : "\(seasonName) · Current")
                    }
                    (ProcessInfo.processInfo.arguments.contains("-xVerbatim") ? Text(verbatim: "\(player.username ?? "Player")'s Rank Journey")
                        : Text("\(player.username ?? "Player")'s Rank Journey"))
                        .font(TOTLFont.heading(30, relativeTo: .title)).foregroundColor(TOTLColor.text)
                        .accessibilityAddTraits(.isHeader)
                }

                if !AppConstants.isRanked(player.membership) {
                    Text("The rank timeline is only available for Competitive members.")
                        .foregroundColor(TOTLColor.textMuted)
                } else {
                    if !ProcessInfo.processInfo.arguments.contains("-xNoSeason") { seasonSection }
                    if !ProcessInfo.processInfo.arguments.contains("-xNoStats") { SeasonStatsCard(stats: stats, nightsAttended: nightsAttended) }
                    if !ProcessInfo.processInfo.arguments.contains("-xNoChanges") { rankChangesSection } else { Text("Rank Changes") }
                    if season == nil && hasHistory && !ProcessInfo.processInfo.arguments.contains("-xNoHistory") {
                        NavigationLink(value: DashboardRoute.seasonHistory(player: player)) {
                            BrandLabel("Past Seasons", systemImage: "clock.arrow.circlepath")
                        }
                        .buttonStyle(.brandSecondary)
                        .accessibilityIdentifier("seasonHistoryLink")
                    }
                }

                Spacer()
            }
            .padding()
        }
        .brandScreen()
        .navigationTitle(embeddedInRanks ? "Ranks" : (isPastSeason ? seasonName : "Rank Timeline"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: load)
    }

    // MARK: Season chart

    @ViewBuilder
    private var seasonSection: some View {
        if let finish {
            FinishBadge(result: finish)
        }

        if let journey, journey.points.count >= 2 {
            VStack(alignment: .leading, spacing: 14) {
                summary(journey)
                Group {
                    let args = ProcessInfo.processInfo.arguments
                    if args.contains("-xNoChart") { Color.red }
                    else if args.contains("-xChartIgnore") {
                        JourneyChart(journey: journey).accessibilityElement(children: .ignore).accessibilityLabel("Chart")
                    } else { JourneyChart(journey: journey) }
                }
                    .frame(height: 280)
                    // The plot has a fixed height, so its labels stop growing before they collide.
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                Text("Each mark is a ranked game: circles gained RP, diamonds lost RP, big circles were MVP games. Bands show the tiers.")
                    .font(.footnote)
                    .foregroundColor(TOTLColor.textMuted)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardStyle()
        } else {
            Text(isPastSeason ? "No ranked games that season." : "No ranked games yet this season. Your journey fills in after your first game.")
                .foregroundColor(TOTLColor.textMuted)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardStyle()
        }
    }

    private func summary(_ journey: RankJourney) -> some View {
        let games = journey.points.count - 1
        let wins = journey.points.filter { $0.won == true }.count
        let net = (journey.points.last?.rankPoints ?? 0) - (journey.points.first?.rankPoints ?? 0)
        return VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    fromTo(journey)
                    Spacer(minLength: 8)
                    RPDelta(value: net, size: 30)
                }
                VStack(alignment: .leading, spacing: 8) {
                    fromTo(journey)
                    RPDelta(value: net, size: 30)
                }
            }
            Text("\(games) games · \(wins)–\(games - wins) · peak \(journey.peak?.rankPoints ?? 0) RP (\(journey.peak?.rank ?? "—"))")
                .font(.footnote)
                .foregroundColor(TOTLColor.textMuted)
        }
    }

    private func fromTo(_ journey: RankJourney) -> some View {
        HStack(spacing: 8) {
            if let start = journey.startRank { TierBadge(rankName: start, size: 15) }
            Image(systemName: "arrow.right").font(.footnote.weight(.semibold))
                .foregroundColor(TOTLColor.textMuted).accessibilityLabel("to")
            if let current = journey.currentRank { TierBadge(rankName: current, size: 15) }
        }
    }

    // MARK: Rank changes

    @ViewBuilder
    private var rankChangesSection: some View {
        BrandHeading("Rank Changes").padding(.top, 8)
        if rankChanges.isEmpty {
            Text("No rank changes yet.")
                .foregroundColor(TOTLColor.textMuted)
        } else {
            VStack(spacing: 0) {
                ForEach(rankChanges) { change in
                    HStack(spacing: 12) {
                        TierBadge(rankName: change.rank, size: 16)
                        if change.isSeasonReset { BrandTag(text: "Season reset") }
                        Spacer(minLength: 4)
                        Text(change.date.formatted(date: .abbreviated, time: .omitted))
                            .font(.subheadline)
                            .foregroundColor(TOTLColor.textMuted)
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 48)
                    .accessibilityElement(children: .combine)
                    if change.id != rankChanges.last?.id {
                        Rectangle().fill(TOTLColor.hairline).frame(height: 1)
                    }
                }
            }
            .cardStyle()
        }
    }

    // MARK: Data

    private func load() {
        let active = SeasonManager.activeSeason(in: viewContext)
        let target = season ?? active
        isPastSeason = target.map { !$0.isActive } ?? false
        seasonName = target?.name ?? ""
        hasHistory = SeasonManager.allSeasons(in: viewContext).contains { !$0.isActive }

        guard let target else {
            journey = nil; stats = .empty; nightsAttended = 0; finish = nil
            rankChanges = rankChangeRows { $0.season == nil }
            return
        }

        let seasonGames = SeasonHistory.games(of: player, in: target)
        stats = SeasonStats(seasonGames.map(SeasonHistory.line))
        nightsAttended = SeasonHistory.nightsAttended(by: player, in: target)
        finish = isPastSeason ? SeasonHistory.result(of: player, in: target) : nil

        // The journey runs back from the season's final RP: today's RP for the current season,
        // the saved final RP for a finished one.
        let endRP: Int64? = isPastSeason ? finish?.finalRankPoints : player.rankPoints
        if let endRP {
            let steps = seasonGames.compactMap { game -> RankJourney.GameStep? in
                guard let date = game.date else { return nil }
                return RankJourney.GameStep(date: date, rpDelta: game.rpDelta, won: game.won,
                                            award: game.award, isPlacement: game.isPlacement)
            }
            journey = RankJourney(games: steps, currentRP: endRP, seasonStart: target.startDate)
        } else {
            journey = nil
        }

        // Only this season's rank changes. Changes from before seasons existed count toward the
        // first season.
        let isFirstSeason = target.number == (SeasonManager.allSeasons(in: viewContext).last?.number ?? target.number)
        rankChanges = rankChangeRows { $0.season == target || (isFirstSeason && $0.season == nil) }
    }

    private func rankChangeRows(_ include: (RankChange) -> Bool) -> [RankChangeRow] {
        ((player.rankChanges as? Set<RankChange>) ?? [])
            .filter(include)
            .compactMap { change in
                guard let id = change.id, let rank = change.newRank, let date = change.date else { return nil }
                return RankChangeRow(id: id, rank: rank, date: date,
                                     isSeasonReset: change.reason == RankChangeReason.seasonReset.rawValue)
            }
            .sorted { $0.date > $1.date }
    }
}

/// "Finished #3 of 14 · Gold II, 612 RP"
struct FinishBadge: View {
    let result: SeasonResult

    var body: some View {
        let rank = result.finalRank ?? RankSystem.rankName(for: result.finalRankPoints)
        let place = result.position > 0
            ? "Finished #\(result.position) of \(result.rankedPlayerCount)"
            : (result.wasInPlacement ? "Finished in placement" : "Not ranked")
        HStack(spacing: 12) {
            Image(systemName: result.position > 0 && result.position <= 3 ? "medal.fill" : "flag.checkered")
                .font(.title2)
                .foregroundColor(Podium.color(for: Int(result.position)) ?? TOTLColor.textMuted)
            VStack(alignment: .leading, spacing: 6) {
                Text(place).font(TOTLFont.heading(22)).foregroundColor(TOTLColor.text)
                HStack(spacing: 8) {
                    TierBadge(rankName: rank)
                    Text("\(result.finalRankPoints) RP").font(.subheadline).foregroundColor(TOTLColor.textMuted)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("seasonFinish")
    }
}

/// Record, awards, attendance and per-game averages for one season.
struct SeasonStatsCard: View {
    let stats: SeasonStats
    var nightsAttended: Int = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            BrandHeading("Season Stats")
            if stats.games == 0 {
                Text("No ranked games yet.").foregroundColor(TOTLColor.textMuted)
            } else {
                StatStrip(items: [
                    .init(label: "Record", value: "\(stats.wins)–\(stats.losses)"),
                    .init(label: "Win %", value: "\(Int((stats.winRate * 100).rounded()))%"),
                    .init(label: "MVP", value: "\(stats.mvps)"),
                    .init(label: "SVP", value: "\(stats.svps)"),
                    .init(label: "Net RP", value: RPText.signed(stats.netRP), color: RPText.color(stats.netRP))
                ])
                Rectangle().fill(TOTLColor.hairline).frame(height: 1)
                BrandEyebrow("Per game")
                StatStrip(items: stats.averages.labelled.map { StatStrip.Item(label: $0.0, value: SeasonStats.format($0.1)) })
                    .accessibilityIdentifier("seasonAverages")
                Text("Totals: \(stats.totals.points) PTS · \(stats.totals.rebounds) REB · \(stats.totals.assists) AST · \(stats.totals.blocks) BLK · \(stats.totals.steals) STL")
                    .font(.footnote).foregroundColor(TOTLColor.textMuted)
            }
            if nightsAttended > 0 {
                Text("Game nights attended: \(nightsAttended)").font(.footnote).foregroundColor(TOTLColor.textMuted)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }
}

/// The tiers behind the chart, each in its own color, lined up with the chart's RP scale.
private struct TierBands: View {
    let low: Int64
    let high: Int64

    var body: some View {
        GeometryReader { proxy in
            let span = CGFloat(high - low)
            ForEach(RankSystem.tiers, id: \.name) { tier in
                let bottom = max(low, tier.minPoints)
                // Tiers run up to the next tier's start; the top tier has no ceiling.
                let top = tier.maxPoints >= high ? high : tier.maxPoints + 1
                if top > bottom {
                    let height = CGFloat(top - bottom) / span * proxy.size.height
                    TOTLColor.tier(tier.name).opacity(0.3)
                        .frame(width: proxy.size.width, height: height)
                        .offset(y: CGFloat(high - top) / span * proxy.size.height)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// RP over the season, on tier-colored bands. Tier starts are the y-axis gridlines, labelled with the tier name.
/// Deliberately plain Swift Charts (one line series, one point series with unique ids, no
/// annotations) to stay clear of Charts rendering bugs.
private struct JourneyChart: View {
    let journey: RankJourney

    private struct Dot: Identifiable {
        let id: Int
        let date: Date
        let rankPoints: Int64
        let gained: Bool
        let isMVP: Bool
    }

    /// Three dates set in from the edges, so the first and last labels aren't cut off.
    private var dateMarks: [Date] {
        guard let first = journey.points.first?.date, let last = journey.points.last?.date, last > first else {
            return journey.points.map(\.date)
        }
        let span = last.timeIntervalSince(first)
        // Under a few days the three marks would show the same date.
        guard span > 4 * 86_400 else { return [first.addingTimeInterval(span / 2)] }
        return [0.1, 0.47, 0.84].map { first.addingTimeInterval(span * $0) }
    }

    var body: some View {
        let values = journey.points.map(\.rankPoints)
        let low = max(0, (values.min() ?? 0) - 30)
        let high = (values.max() ?? 100) + 30
        let tierStarts = RankSystem.tiers.dropFirst()
            .map(\.minPoints)
            .filter { $0 >= low && $0 <= high }
        let dots = journey.points.dropFirst().map {
            Dot(id: $0.id, date: $0.date, rankPoints: $0.rankPoints, gained: $0.delta >= 0,
                isMVP: $0.award == Award.mvp.rawValue)
        }

        Chart {
            ForEach(journey.points) { point in
                LineMark(x: .value("Date", point.date), y: .value("RP", point.rankPoints),
                         series: .value("Series", "RP"))
                    .foregroundStyle(TOTLColor.text)
                    .lineStyle(StrokeStyle(lineWidth: 2.5))
            }
            ForEach(dots) { dot in
                PointMark(x: .value("Date", dot.date), y: .value("RP", dot.rankPoints))
                    .foregroundStyle(dot.gained ? TOTLColor.positive : TOTLColor.negative)
                    .symbol(dot.gained ? BasicChartSymbolShape.circle : BasicChartSymbolShape.diamond)
                    .symbolSize(dot.isMVP ? 150 : 60)
            }
        }
        .chartYScale(domain: low...high)
        .chartXScale(range: .plotDimension(padding: 14))
        .chartPlotStyle { plot in
            plot.background(TierBands(low: low, high: high))
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: tierStarts) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .foregroundStyle(TOTLColor.textMuted.opacity(0.6))
                AxisValueLabel {
                    if let rp = value.as(Int64.self) {
                        Text(RankSystem.rankName(for: rp))
                            .font(TOTLFont.label(13)).foregroundColor(TOTLColor.text)
                    }
                }
            }
            AxisMarks(position: .trailing) { _ in
                AxisValueLabel().font(TOTLFont.label(13)).foregroundStyle(TOTLColor.textMuted)
            }
        }
        .chartXAxis {
            AxisMarks(values: dateMarks) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    .font(TOTLFont.label(13)).foregroundStyle(TOTLColor.textMuted)
            }
        }
    }
}
