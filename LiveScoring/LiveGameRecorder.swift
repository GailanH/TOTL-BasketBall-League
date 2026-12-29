import Foundation
import CoreData

/// Where a live game meets the league's data: starting one from chosen teams, turning it into
/// the same `MatchEntry` lines the typed form makes, and finding ones to resume.
enum LiveGameRecorder {

    /// A new game with these usernames. Unknown usernames are skipped, as on the typed form.
    static func start(teamA: [String], teamB: [String], nightID: UUID?, in context: NSManagedObjectContext) -> LiveGame {
        let byName = players(named: teamA + teamB, in: context)
        func side(_ names: [String], _ team: Team) -> [LivePlayer] {
            names.compactMap { name in
                byName[name.lowercased()].map {
                    LivePlayer(username: $0.username ?? name, team: team, rankPoints: $0.rankPoints,
                               isPlacement: $0.placementGamesRemaining > 0)
                }
            }
        }
        return LiveGame(nightID: nightID, gameNumber: gamesRecorded(nightID: nightID, in: context) + 1,
                        players: side(teamA, .a) + side(teamB, .b))
    }

    static func entries(for game: LiveGame, in context: NSManagedObjectContext) throws -> [MatchEntry] {
        let byName = players(named: game.players.map(\.username), in: context)
        let lines = game.lines
        return try game.players.map { live in
            guard let player = byName[live.username.lowercased()] else {
                throw GameSubmission.SubmissionError.missingPlayer(live.username)
            }
            return MatchEntry(player: player, team: live.team, stats: lines[live.username] ?? StatLine())
        }
    }

    /// Records the game (winner from the score), then removes its saved file. If anything fails
    /// the file stays, so nothing is lost.
    static func submit(_ game: LiveGame, store: LiveGameStore? = nil, in context: NSManagedObjectContext) throws -> GameResult {
        let store = store ?? .store(for: context)
        if let problem = game.finishProblem { throw MatchRecorder.RecordError.lineup(problem) }
        guard let winner = game.leader else { throw MatchRecorder.RecordError.lineup("The game is tied.") }
        let result = try GameSubmission.submit(entries(for: game, in: context), winner: winner,
                                               gameNightID: game.nightID, matchID: game.id, in: context)
        store.delete(game.id)
        return result
    }

    /// Unfinished games on this device. One that was recorded just before the app closed is
    /// cleaned up here instead of being offered again.
    static func resumable(store: LiveGameStore? = nil, in context: NSManagedObjectContext) -> [LiveGame] {
        let store = store ?? .store(for: context)
        return store.inProgress().filter { game in
            guard GameSubmission.isRecorded(game.id, in: context) else { return true }
            store.delete(game.id)
            return false
        }
    }

    private static func players(named names: [String], in context: NSManagedObjectContext) -> [String: Player] {
        let wanted = Set(names.map { $0.lowercased() })
        let request: NSFetchRequest<Player> = Player.fetchRequest()
        request.predicate = NSPredicate(format: "deletedAt == nil")
        let found = ((try? context.fetch(request)) ?? []).filter { wanted.contains(($0.username ?? "").lowercased()) }
        return Dictionary(found.map { (($0.username ?? "").lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
    }

    private static func gamesRecorded(nightID: UUID?, in context: NSManagedObjectContext) -> Int {
        guard let nightID else { return 0 }
        let request: NSFetchRequest<Match> = Match.fetchRequest()
        request.predicate = NSPredicate(format: "gameNight.id == %@", nightID as CVarArg)
        return (try? context.count(for: request)) ?? 0
    }
}
