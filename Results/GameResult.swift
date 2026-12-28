import Foundation
import CoreData

/// Which way a player's tier moved.
enum RankMove: Equatable {
    case up, down, none

    init(from old: String, to new: String) {
        let before = RankSystem.index(of: old) ?? 0, after = RankSystem.index(of: new) ?? 0
        self = after > before ? .up : (after < before ? .down : .none)
    }
}

enum RPFormat {
    /// "+12" / "-7" / "0"
    static func signed(_ value: Int64) -> String { value > 0 ? "+\(value)" : "\(value)" }
}

/// A recorded game as staff see it on the result screen. Plain values, copied from what
/// `MatchRecorder` did.
struct GameResult: Identifiable, Equatable {

    struct Line: Identifiable, Equatable {
        let username: String
        let team: Team
        let stats: StatLine
        let award: Award?
        let rpDelta: Int64
        let rpAfter: Int64
        let isPlacement: Bool
        let placementGamesLeft: Int

        var id: String { username }
        var rankBefore: String { RankSystem.rankName(for: max(0, rpAfter - rpDelta)) }
        var rankAfter: String { RankSystem.rankName(for: rpAfter) }
        var move: RankMove { RankMove(from: rankBefore, to: rankAfter) }
    }

    let id: UUID
    let winner: Team
    let lines: [Line]
    /// RP each winner got for an underdog win (0 if it wasn't one).
    let underdogBonus: Int64

    /// A team's players, biggest gain first.
    func lines(for team: Team) -> [Line] {
        lines.filter { $0.team == team }.sorted { ($1.rpDelta, $0.username) < ($0.rpDelta, $1.username) }
    }

    /// Both scores, added up from the players' points. nil if they don't agree with the winner
    /// staff chose on the typed form (a missed basket, say): then only the winner is stated.
    var score: (a: Int64, b: Int64)? {
        GameScore.consistent(a: lines.filter { $0.team == .a }.reduce(0) { $0 + $1.stats.points },
                             b: lines.filter { $0.team == .b }.reduce(0) { $0 + $1.stats.points },
                             winner: winner)
    }
}

enum GameScore {
    static func consistent(a: Int64, b: Int64, winner: Team) -> (a: Int64, b: Int64)? {
        (winner == .a ? a > b : b > a) ? (a, b) : nil
    }
}

/// Submits a game: records it through `MatchRecorder`, saves, and returns what to show. The
/// typed form and the live scorekeeper both come through here.
enum GameSubmission {

    enum SubmissionError: LocalizedError {
        case alreadyRecorded
        case missingPlayer(String)

        var errorDescription: String? {
            switch self {
            case .alreadyRecorded: return "This game was already recorded."
            case .missingPlayer(let name): return "\(name)'s account isn't in the app anymore, so this game can't be recorded with them in it."
            }
        }
    }

    /// Throws without changing anything if the game can't be recorded or saved.
    static func submit(_ entries: [MatchEntry], winner: Team, gameNightID: UUID?, matchID: UUID = UUID(),
                       date: Date = Date(), in context: NSManagedObjectContext) throws -> GameResult {
        guard !isRecorded(matchID, in: context) else { throw SubmissionError.alreadyRecorded }
        // Read before recording, which uses up a placement game.
        let inPlacement = entries.map { $0.player.placementGamesRemaining > 0 }
        do {
            let results = try MatchRecorder.record(entries, winner: winner, date: date, gameNightID: gameNightID,
                                                   matchID: matchID, in: context)
            try context.save()

            let byPlayer = Dictionary(results.map { ($0.player.objectID, $0) }, uniquingKeysWith: { first, _ in first })
            let lines = zip(entries, inPlacement).compactMap { entry, isPlacement -> GameResult.Line? in
                guard let result = byPlayer[entry.player.objectID] else { return nil }
                return GameResult.Line(
                    username: entry.player.username ?? "?", team: entry.team, stats: entry.stats, award: result.award,
                    rpDelta: result.rpDelta, rpAfter: entry.player.rankPoints,
                    isPlacement: isPlacement,
                    placementGamesLeft: Int(entry.player.placementGamesRemaining))
            }
            return GameResult(id: matchID, winner: winner, lines: lines,
                              underdogBonus: results.map(\.underdogBonus).max() ?? 0)
        } catch {
            context.rollback()
            throw error
        }
    }

    static func isRecorded(_ matchID: UUID, in context: NSManagedObjectContext) -> Bool {
        let request: NSFetchRequest<Match> = Match.fetchRequest()
        request.predicate = NSPredicate(format: "id == %@", matchID as CVarArg)
        return ((try? context.count(for: request)) ?? 0) > 0
    }
}
