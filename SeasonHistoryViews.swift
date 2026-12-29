import SwiftUI
import CoreData

/// A player's seasons, newest first: where they finished, their record and averages. Each row
/// opens that season's rank timeline and stats.
struct SeasonHistoryView: View {
    @Environment(\.managedObjectContext) private var viewContext
    @ObservedObject var player: Player

    @State private var rows: [Row] = []

    struct Row: Identifiable {
        let season: Season
        let stats: SeasonStats
        let result: SeasonResult?
        var id: NSManagedObjectID { season.objectID }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if rows.isEmpty {
                    Text("No seasons yet.").foregroundColor(TOTLColor.textMuted).padding(.top, 40)
                        .frame(maxWidth: .infinity)
                }
                ForEach(rows) { row in
                    NavigationLink(value: row.season.isActive
                                   ? DashboardRoute.rankTimeline(player: player)
                                   : DashboardRoute.seasonTimeline(player: player, season: row.season)) {
                        card(row)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("seasonRow-\(row.season.number)")
                }
            }
            .padding()
        }
        .brandScreen()
        .navigationTitle("Season History")
        .onAppear(perform: load)
    }

    private func card(_ row: Row) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text(row.season.name ?? "Season").font(TOTLFont.heading(26)).foregroundColor(TOTLColor.text)
                if row.season.isActive { BrandTag(text: "Current", color: TOTLColor.positive) }
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundColor(TOTLColor.textMuted)
            }
            Text(dates(row.season)).font(.footnote).foregroundColor(TOTLColor.textMuted)
            if let result = row.result {
                Text(result.position > 0
                     ? "Finished #\(result.position) of \(result.rankedPlayerCount)"
                     : (result.wasInPlacement ? "Finished in placement" : "Not ranked"))
                    .font(TOTLFont.heading(20)).foregroundColor(TOTLColor.text)
                rankLine(result.finalRank ?? RankSystem.rankName(for: result.finalRankPoints), result.finalRankPoints)
            } else if row.season.isActive {
                rankLine(RankSystem.rankName(for: player.rankPoints), player.rankPoints)
            }
            if row.stats.games > 0 {
                let avg = row.stats.averages
                StatStrip(items: [
                    .init(label: "Record", value: "\(row.stats.wins)–\(row.stats.losses)"),
                    .init(label: "MVP", value: "\(row.stats.mvps)"),
                    .init(label: "PTS", value: SeasonStats.format(avg.points)),
                    .init(label: "REB", value: SeasonStats.format(avg.rebounds)),
                    .init(label: "AST", value: SeasonStats.format(avg.assists))
                ])
            } else {
                Text("No ranked games").font(.footnote).foregroundColor(TOTLColor.textMuted)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private func rankLine(_ rank: String, _ points: Int64) -> some View {
        HStack(spacing: 10) {
            TierBadge(rankName: rank, size: 16)
            Text("\(points) RP").font(TOTLFont.display(20, relativeTo: .title3)).foregroundColor(TOTLColor.text)
        }
    }

    private func load() {
        rows = SeasonHistory.seasons(for: player, in: viewContext).map {
            Row(season: $0, stats: SeasonHistory.stats(of: player, in: $0), result: SeasonHistory.result(of: player, in: $0))
        }
    }

    private func dates(_ season: Season) -> String {
        let start = season.startDate?.formatted(date: .abbreviated, time: .omitted) ?? "—"
        let end = season.endDate?.formatted(date: .abbreviated, time: .omitted) ?? "—"
        return season.isActive ? "Started \(start) · scheduled to end \(end)" : "\(start) – \(end)"
    }
}

/// Finished seasons, for everyone: each opens its final standings.
struct PastSeasonsView: View {
    @FetchRequest(
        sortDescriptors: [SortDescriptor(\Season.number, order: .reverse)],
        predicate: NSPredicate(format: "isActive == NO")
    ) private var seasons: FetchedResults<Season>

    var body: some View {
        BrandList {
            if seasons.isEmpty {
                Text("No finished seasons yet.").foregroundColor(TOTLColor.textMuted)
            }
            ForEach(seasons, id: \.objectID) { season in
                NavigationLink(value: DashboardRoute.seasonStandings(season: season)) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(season.name ?? "Season").font(TOTLFont.heading(24)).foregroundColor(TOTLColor.text)
                        Text(PastSeasonsView.dates(season)).font(.footnote).foregroundColor(TOTLColor.textMuted)
                        if let champ = SeasonHistory.finalStandings(of: season).first(where: { $0.position == 1 }) {
                            Label {
                                Text("Champion: \(champ.player?.username ?? "?")").foregroundColor(TOTLColor.text)
                            } icon: {
                                Image(systemName: "medal.fill").foregroundColor(Podium.color(for: 1))
                            }
                            .font(.subheadline)
                        }
                    }
                }
            }
        }
        .navigationTitle("Past Seasons")
    }

    static func dates(_ season: Season) -> String {
        let start = season.startDate?.formatted(date: .abbreviated, time: .omitted) ?? "—"
        let end = season.endDate?.formatted(date: .abbreviated, time: .omitted) ?? "—"
        return "\(start) – \(end)"
    }
}

/// A finished season's final leaderboard, from the snapshot taken when it ended.
struct SeasonStandingsView: View {
    @ObservedObject var season: Season

    var body: some View {
        let standings = SeasonHistory.finalStandings(of: season)
        BrandList {
            Section(header: BrandSectionHeader(PastSeasonsView.dates(season))) {
                if standings.isEmpty {
                    Text("No final standings were saved for this season.").foregroundColor(TOTLColor.textMuted)
                }
                ForEach(standings, id: \.objectID) { result in
                    let stats = result.player.map { SeasonHistory.stats(of: $0, in: season) } ?? .empty
                    HStack(spacing: 12) {
                        placeView(result.position)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(result.player?.username ?? "Former member")
                                .font(.body.weight(.semibold)).foregroundColor(TOTLColor.text)
                            HStack(spacing: 8) {
                                TierBadge(rankName: result.finalRank ?? RankSystem.rankName(for: result.finalRankPoints))
                                Text("\(stats.wins)–\(stats.losses)\(result.wasInPlacement ? " · in placement" : "")")
                                    .font(.footnote).foregroundColor(TOTLColor.textMuted)
                            }
                        }
                        Spacer(minLength: 4)
                        Text("\(result.finalRankPoints)")
                            .font(TOTLFont.display(20, relativeTo: .title3)).foregroundColor(TOTLColor.text)
                            .accessibilityLabel("\(result.finalRankPoints) RP")
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("standing-\(result.player?.username ?? "")")
                }
            }
        }
        .navigationTitle("\(season.name ?? "Season") Final")
    }

    /// Places 1–3 on a medal-colored tile, the rest as plain numbers.
    private func placeView(_ position: Int64) -> some View {
        let medal = Podium.color(for: Int(position))
        return Text(position > 0 ? "\(position)" : "–")
            .font(TOTLFont.display(20, relativeTo: .title3))
            .foregroundColor(medal == nil ? TOTLColor.textMuted : TOTLColor.ink)
            .lineLimit(1).minimumScaleFactor(0.6)
            .frame(width: 36, height: 36)
            .background(medal ?? .clear)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .accessibilityLabel(position > 0 ? "\(Podium.ordinal(Int(position))) place" : "Not placed")
    }
}
