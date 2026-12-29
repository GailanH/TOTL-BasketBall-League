import Foundation

/// "RP pace": what each player would get if the game ended now. Every number comes from
/// `MatchScoring`; nothing here has its own scoring rules. It's only ever shown as projected:
/// the real change is worked out by `MatchRecorder` when the game is submitted.
enum LiveProjection {

    struct Line: Equatable {
        let rpDelta: Int64
        let award: Award?
        let rankAfter: String
    }

    /// Projected changes by username. Empty while the game is tied (no winner, nothing to project).
    static func lines(for game: LiveGame) -> [String: Line] {
        guard let leader = game.leader else { return [:] }
        let stats = game.lines
        // MatchRecorder scores players in username order, which settles exact MVP/SVP ties.
        let players = game.players.sorted { $0.username < $1.username }
        let outcomes = MatchScoring.score(players.map {
            MatchScoring.Participant(team: $0.team, stats: stats[$0.username] ?? StatLine(),
                                     rank: $0.rank, isPlacement: $0.isPlacement)
        }, winner: leader)

        var result: [String: Line] = [:]
        for (player, outcome) in zip(players, outcomes) {
            let after = max(0, player.rankPoints + outcome.rpChange)  // RP never goes below 0
            result[player.username] = Line(rpDelta: after - player.rankPoints, award: outcome.award,
                                           rankAfter: RankSystem.rankName(for: after))
        }
        return result
    }
}
