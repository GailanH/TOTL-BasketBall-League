import Foundation
import CoreData

// What a player sees the first time they open the app after a game: the logic. The screen is
// ResultRevealView.

/// Remembers, on this device, which games each player has already been shown.
struct RevealTracker {
    let defaults: UserDefaults

    static let shared = RevealTracker(defaults: .standard)

    struct Record: Codable, Equatable {
        var seen: Set<UUID>
        /// The active season's number when the player last looked (0 = none yet).
        var season: Int64
    }

    private static let prefix = "resultReveal."
    private static let baselineKey = prefix + "baseline"
    private static func key(_ username: String) -> String { prefix + "player." + username.lowercased() }

    /// When this device first ran a version with reveals. Older games count as seen, so an
    /// update (or a new phone) never replays a player's history.
    func baseline(now: Date = Date()) -> Date {
        if let saved = defaults.object(forKey: Self.baselineKey) as? Date { return saved }
        defaults.set(now, forKey: Self.baselineKey)
        return now
    }

    func record(for username: String) -> Record? {
        defaults.data(forKey: Self.key(username)).flatMap { try? JSONDecoder().decode(Record.self, from: $0) }
    }

    func save(_ record: Record, for username: String) {
        defaults.set(try? JSONEncoder().encode(record), forKey: Self.key(username))
    }

    func reset() {
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(Self.prefix) {
            defaults.removeObject(forKey: key)
        }
    }

    /// Pure rule. With a record, anything not in it is unseen, whatever its date (staff can
    /// import older games). Without one, only games after the baseline are.
    static func unseen(_ games: [(id: UUID, date: Date)], record: Record?, baseline: Date) -> Set<UUID> {
        Set(games.filter { game in
            if let record { return !record.seen.contains(game.id) }
            return game.date > baseline
        }.map { $0.id })
    }
}

/// Everything the reveal screen shows. Plain values.
struct ResultReveal: Identifiable, Equatable {

    struct GameLine: Identifiable, Equatable {
        let id: UUID
        let date: Date
        let won: Bool
        let award: Award?
        let stats: StatLine
        let rpDelta: Int64
        let isPlacement: Bool
        /// nil when the points on file don't agree with the recorded winner.
        let teamScore: Int64?
        let opponentScore: Int64?

        var scoreText: String? {
            guard let teamScore, let opponentScore else { return nil }
            return "\(teamScore)–\(opponentScore)"
        }
    }

    /// A new season started since the player last looked.
    struct SeasonStart: Equatable {
        let name: String
        let rank: String
        let rankPoints: Int64
        /// "Season 1: finished #3 of 14, Gold II, 612 RP."
        let lastFinish: String?
    }

    let id: UUID
    /// Oldest first. Empty only for a season start with nothing played since.
    let games: [GameLine]
    /// RP now, after everything.
    let rpAfter: Int64
    let placementGamesLeft: Int
    let seasonStart: SeasonStart?

    init(id: UUID = UUID(), games: [GameLine], rpAfter: Int64, placementGamesLeft: Int, seasonStart: SeasonStart? = nil) {
        self.id = id
        self.games = games
        self.rpAfter = rpAfter
        self.placementGamesLeft = placementGamesLeft
        self.seasonStart = seasonStart
    }

    var netRP: Int64 { games.reduce(0) { $0 + $1.rpDelta } }
    /// RP before the games shown here.
    var rpBefore: Int64 { max(0, rpAfter - netRP) }
    var rankBefore: String { RankSystem.rankName(for: rpBefore) }
    var rankAfter: String { RankSystem.rankName(for: rpAfter) }
    var move: RankMove { RankMove(from: rankBefore, to: rankAfter) }
    var wins: Int { games.filter(\.won).count }
    var losses: Int { games.count - wins }
    var finishedPlacement: Bool { placementGamesLeft == 0 && games.contains(where: \.isPlacement) }

    /// What the player's rank did, stated plainly. nil if the tier didn't change.
    var rankText: String? {
        if finishedPlacement { return "Placement done. You start at \(rankAfter)." }
        switch move {
        case .up: return "Ranked up to \(rankAfter)"
        case .down: return "Now \(rankAfter). \(rpBack) RP to get back to \(rankBefore)."
        case .none: return nil
        }
    }

    /// RP needed to return to the tier the player dropped from.
    private var rpBack: Int64 {
        guard let index = RankSystem.index(of: rankBefore) else { return 0 }
        return max(0, RankSystem.tiers[index].minPoints - rpAfter)
    }
}

/// Builds reveals from Core Data and the tracker.
enum ResultReveals {

    /// Off during UI tests unless one asks for it, so it can't cover other tests' screens.
    static var isEnabled: Bool {
        if DemoMode.isActive { return true } // Demo mode hook
        #if DEBUG // DebugTools: launch arguments. Not in release builds.
        if DemoData.isUITesting { return DemoData.arguments.contains("-showResultReveal") }
        #endif
        return true
    }

    /// What this player hasn't seen yet, or nil. The first call for a player on this device
    /// starts their record.
    static func pending(for player: Player, tracker: RevealTracker = .shared, now: Date = Date(),
                        in context: NSManagedObjectContext) -> ResultReveal? {
        // A throwaway league (a named context, like a demo) isn't this player's real history.
        guard context.name == nil || DemoMode.owns(player) else { return nil }
        guard let tracker = DemoMode.revealTracker(for: player, otherwise: tracker) else { return nil } // Demo mode hook
        let baseline = tracker.baseline(now: now)
        guard AppConstants.isRanked(player.membership), let username = player.username else { return nil }
        let games = recordedGames(of: player)
        let active = SeasonManager.activeSeason(in: context)
        let record = tracker.record(for: username)
        let unseen = RevealTracker.unseen(games.map { ($0.id, $0.date) }, record: record, baseline: baseline)

        // Games from a season that has since ended don't lead to today's RP (everyone was
        // soft-reset), so they're covered by the season note instead.
        let current = games.filter { unseen.contains($0.id) && $0.game.match?.season == active }

        var seasonStart: ResultReveal.SeasonStart?
        if let record, record.season > 0, let active, active.number > record.season {
            seasonStart = self.seasonStart(active, for: player, in: context, currentGames: current.map { $0.game })
        }

        guard !current.isEmpty || seasonStart != nil else {
            if record == nil || !unseen.isEmpty || record?.season != (active?.number ?? 0) {
                markSeen(player, tracker: tracker, in: context)
            }
            return nil
        }
        return ResultReveal(games: current.map { line($0) }, rpAfter: player.rankPoints,
                            placementGamesLeft: Int(player.placementGamesRemaining), seasonStart: seasonStart)
    }

    /// Everything recorded for this player so far has been shown.
    static func markSeen(_ player: Player, tracker: RevealTracker = .shared, in context: NSManagedObjectContext) {
        guard let username = player.username,
              let tracker = DemoMode.revealTracker(for: player, otherwise: tracker) else { return } // Demo mode hook
        tracker.save(.init(seen: Set(recordedGames(of: player).map { $0.id }),
                           season: SeasonManager.activeSeason(in: context)?.number ?? 0), for: username)
    }

    /// The player's most recent game this season, to watch again.
    static func latest(for player: Player, in context: NSManagedObjectContext) -> ResultReveal? {
        guard AppConstants.isRanked(player.membership), let active = SeasonManager.activeSeason(in: context),
              let last = recordedGames(of: player).last(where: { $0.game.match?.season == active }) else { return nil }
        return ResultReveal(games: [line(last)], rpAfter: player.rankPoints,
                            placementGamesLeft: Int(player.placementGamesRemaining))
    }

    typealias Recorded = (id: UUID, date: Date, game: Game)

    /// Games that belong to a match, oldest first.
    static func recordedGames(of player: Player) -> [Recorded] {
        ((player.games as? Set<Game>) ?? [])
            .compactMap { game -> Recorded? in
                guard let id = game.match?.id, let date = game.match?.date ?? game.date else { return nil }
                return (id, date, game)
            }
            .sorted { ($0.date, $0.id.uuidString) < ($1.date, $1.id.uuidString) }
    }

    private static func line(_ recorded: Recorded) -> ResultReveal.GameLine {
        let game = recorded.game
        let team = Team(rawValue: game.team ?? "") ?? .a
        var score: (a: Int64, b: Int64)?
        if let match = game.match, let winner = Team(rawValue: match.winningTeam ?? "") {
            let all = MatchRecorder.games(in: match)
            func total(_ side: Team) -> Int64 { all.filter { $0.team == side.rawValue }.reduce(0) { $0 + $1.points } }
            score = GameScore.consistent(a: total(.a), b: total(.b), winner: winner)
        }
        return ResultReveal.GameLine(
            id: recorded.id, date: recorded.date, won: game.won, award: game.award.flatMap(Award.init(rawValue:)),
            stats: MatchRecorder.stats(of: game), rpDelta: game.rpDelta, isPlacement: game.isPlacement,
            teamScore: score.map { team == .a ? $0.a : $0.b }, opponentScore: score.map { team == .a ? $0.b : $0.a })
    }

    private static func seasonStart(_ season: Season, for player: Player, in context: NSManagedObjectContext,
                                    currentGames: [Game]) -> ResultReveal.SeasonStart {
        let startRP = max(0, player.rankPoints - currentGames.reduce(0) { $0 + $1.rpDelta })
        let previous = SeasonManager.allSeasons(in: context).first { $0.number < season.number }
        var finish: String?
        if let previous, let result = SeasonHistory.result(of: player, in: previous) {
            let place = result.position > 0 ? "finished #\(result.position) of \(result.rankedPlayerCount)" : "finished"
            finish = "\(previous.name ?? "Last season"): \(place), "
                + "\(result.finalRank ?? RankSystem.rankName(for: result.finalRankPoints)), \(result.finalRankPoints) RP."
        }
        return ResultReveal.SeasonStart(name: season.name ?? "A new season", rank: RankSystem.rankName(for: startRP),
                                        rankPoints: startRP, lastFinish: finish)
    }
}
