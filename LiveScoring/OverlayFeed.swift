import Foundation

/// One update for the stream overlay, in the shape documented in Streaming/README.md. This only
/// builds the JSON; sending it anywhere needs the backend (D5).
struct OverlayFeed: Encodable, Equatable {

    enum Status: String, Encodable { case live, final }

    struct Stats: Encodable, Equatable {
        let pts, reb, ast, blk, stl: Int64
    }

    struct PlayerLine: Encodable, Equatable {
        let id: String
        let name: String
        let tier: String
        let stats: Stats
        /// nil (JSON null) while the game is tied.
        let rpPace: Int64?
        let tag: String?

        enum CodingKeys: String, CodingKey { case id, name, tier, stats, rpPace, tag }

        // Written out so missing values are sent as null instead of being left out.
        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(id, forKey: .id)
            try container.encode(name, forKey: .name)
            try container.encode(tier, forKey: .tier)
            try container.encode(stats, forKey: .stats)
            try container.encode(rpPace, forKey: .rpPace)
            try container.encode(tag, forKey: .tag)
        }
    }

    struct TeamSide: Encodable, Equatable {
        let name: String
        let color: String
        let score: Int64
        let avgTier: String
        let players: [PlayerLine]
    }

    struct Event: Encodable, Equatable {
        let id: Int
        let type: String
        let text: String
        var badge: String?
        var sub: String?
        var team: String?
        var tier: String?
    }

    let court: Int
    let gameNumber: Int
    let target: Int64?
    let status: Status
    /// Keyed "A" and "B".
    let teams: [String: TeamSide]
    let events: [Event]

    /// The overlay shows 3-pointers, blocks and steals as pop-ups; other stats only move the box score.
    private static let popUps: [LiveStat: (badge: String, sub: String)] = [
        .three: ("3PT", "From deep"), .block: ("BLK", "Blocked shot"), .steal: ("STL", "Steal")
    ]
    private static let colors: [Team: String] = [.a: "#f4f4f4", .b: "#e2672a"]
    private static let recentEventLimit = 10

    init(game: LiveGame, status: Status = .live) {
        let stats = game.lines
        let pace = LiveProjection.lines(for: game)
        court = game.court
        gameNumber = game.gameNumber
        target = game.target
        self.status = status

        var sides: [String: TeamSide] = [:]
        for team in Team.allCases {
            let members = game.players(on: team)
            let average = members.isEmpty ? 0 : members.reduce(0) { $0 + $1.rankPoints } / Int64(members.count)
            sides[team.rawValue] = TeamSide(
                name: team.displayName.uppercased(), color: Self.colors[team] ?? "#f4f4f4",
                score: game.score(team), avgTier: RankSystem.rankName(for: average),
                players: members.map { player in
                    let line = stats[player.username] ?? StatLine()
                    return PlayerLine(
                        id: player.username, name: player.username, tier: player.rank,
                        stats: Stats(pts: line.points, reb: line.rebounds, ast: line.assists,
                                     blk: line.blocks, stl: line.steals),
                        rpPace: pace[player.username]?.rpDelta, tag: pace[player.username]?.award?.rawValue)
                })
        }
        teams = sides

        var feedEvents = game.events.compactMap { event -> Event? in
            guard let stat = event.stat, let popUp = Self.popUps[stat] else { return nil }
            return Event(id: event.id, type: "play", text: event.player, badge: popUp.badge, sub: popUp.sub,
                         team: game.player(event.player)?.team.rawValue)
        }
        if status == .final, let winner = game.leader {
            var nextID = game.nextEventID
            feedEvents.append(Event(id: nextID, type: "final", text: "Final · \(winner.displayName) wins",
                                    sub: "\(game.score(winner)) – \(game.score(winner.other))"))
            for player in game.players {
                guard let line = pace[player.username], RankMove(from: player.rank, to: line.rankAfter) == .up else { continue }
                nextID += 1
                feedEvents.append(Event(id: nextID, type: "rankup", text: player.username,
                                        sub: "Ranked up to \(line.rankAfter)", tier: line.rankAfter))
            }
        }
        events = Array(feedEvents.suffix(Self.recentEventLimit))
    }

    func json() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }
}
