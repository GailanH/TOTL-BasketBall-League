import Foundation

// The live scorekeeper's engine: what happened in a game, in order, and everything derived from
// it (lines, scores, leader). Pure value types: no UI, no Core Data, no RP rules.

extension Team {
    var other: Team { self == .a ? .b : .a }
}

/// One of the five box-score stats.
enum StatField: String, CaseIterable, Identifiable {
    case points, rebounds, assists, blocks, steals

    var id: String { rawValue }

    var short: String {
        switch self {
        case .points: return "PTS"
        case .rebounds: return "REB"
        case .assists: return "AST"
        case .blocks: return "BLK"
        case .steals: return "STL"
        }
    }

    var keyPath: WritableKeyPath<StatLine, Int64> {
        switch self {
        case .points: return \.points
        case .rebounds: return \.rebounds
        case .assists: return \.assists
        case .blocks: return \.blocks
        case .steals: return \.steals
        }
    }
}

/// What the statistician can tap.
enum LiveStat: String, Codable, CaseIterable, Identifiable {
    case one, two, three, rebound, assist, block, steal

    var id: String { rawValue }

    static let scoring: [LiveStat] = [.one, .two, .three]
    static let other: [LiveStat] = [.rebound, .assist, .block, .steal]

    /// Button text.
    var label: String {
        switch self {
        case .one: return "+1"
        case .two: return "+2"
        case .three: return "+3"
        case .rebound: return "REB"
        case .assist: return "AST"
        case .block: return "BLK"
        case .steal: return "STL"
        }
    }

    /// For VoiceOver.
    var spoken: String {
        switch self {
        case .one: return "1 point"
        case .two: return "2 points"
        case .three: return "3 points"
        default: return rawValue
        }
    }

    var delta: StatDelta {
        switch self {
        case .one: return StatDelta(points: 1)
        case .two: return StatDelta(points: 2)
        case .three: return StatDelta(points: 3)
        case .rebound: return StatDelta(rebounds: 1)
        case .assist: return StatDelta(assists: 1)
        case .block: return StatDelta(blocks: 1)
        case .steal: return StatDelta(steals: 1)
        }
    }
}

/// A change to one player's line. Negative values only come from corrections.
struct StatDelta: Codable, Equatable {
    var points: Int64 = 0
    var rebounds: Int64 = 0
    var assists: Int64 = 0
    var blocks: Int64 = 0
    var steals: Int64 = 0

    init(points: Int64 = 0, rebounds: Int64 = 0, assists: Int64 = 0, blocks: Int64 = 0, steals: Int64 = 0) {
        self.points = points
        self.rebounds = rebounds
        self.assists = assists
        self.blocks = blocks
        self.steals = steals
    }

    init(from old: StatLine, to new: StatLine) {
        self.init(points: new.points - old.points, rebounds: new.rebounds - old.rebounds,
                  assists: new.assists - old.assists, blocks: new.blocks - old.blocks,
                  steals: new.steals - old.steals)
    }

    var isZero: Bool { self == StatDelta() }

    func applied(to line: StatLine) -> StatLine {
        StatLine(points: line.points + points, rebounds: line.rebounds + rebounds,
                 assists: line.assists + assists, blocks: line.blocks + blocks, steals: line.steals + steals)
    }

    /// "+2 PTS, -1 REB"
    var text: String {
        [(points, "PTS"), (rebounds, "REB"), (assists, "AST"), (blocks, "BLK"), (steals, "STL")]
            .filter { $0.0 != 0 }
            .map { "\($0.0 > 0 ? "+" : "")\($0.0) \($0.1)" }
            .joined(separator: ", ")
    }
}

/// A player in a live game, as they were when it started.
struct LivePlayer: Codable, Equatable, Identifiable {
    let username: String
    let team: Team
    let rankPoints: Int64
    let isPlacement: Bool

    var id: String { username }
    var rank: String { RankSystem.rankName(for: rankPoints) }
}

struct LiveEvent: Codable, Equatable, Identifiable {
    /// Always increasing and never reused, even after an undo (the stream overlay relies on it).
    let id: Int
    let player: String
    /// nil for a correction.
    let stat: LiveStat?
    let delta: StatDelta
    let date: Date
    /// Game clock when it happened, in seconds.
    let clock: TimeInterval

    var text: String { stat?.label ?? "Corrected \(delta.text)" }
}

/// A count-up clock that keeps correct time in the background: it stores when it was started,
/// not a running total.
struct LiveClock: Codable, Equatable {
    private(set) var accumulated: TimeInterval = 0
    private(set) var startedAt: Date?

    var isRunning: Bool { startedAt != nil }

    func elapsed(at now: Date) -> TimeInterval {
        accumulated + max(0, startedAt.map { now.timeIntervalSince($0) } ?? 0)
    }

    mutating func start(at now: Date) {
        if startedAt == nil { startedAt = now }
    }

    mutating func pause(at now: Date) {
        accumulated = elapsed(at: now)
        startedAt = nil
    }

    static func text(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

enum LiveGameError: LocalizedError, Equatable {
    case unknownPlayer(String)
    case outOfBounds(String, String)
    case removalBreaksLine(String)

    var errorDescription: String? {
        switch self {
        case .unknownPlayer(let name): return "\(name) isn't in this game."
        case .outOfBounds(let name, let message): return "\(name): \(message)"
        case .removalBreaksLine(let name):
            return "A later correction to \(name)'s line depends on this. Remove the correction first."
        }
    }
}

/// A game being scored. The event log is the only source of truth: lines and scores are always
/// derived from it, so an undo can never leave them out of step.
struct LiveGame: Codable, Equatable, Identifiable {
    /// Also becomes the recorded match's id, so a game can't be recorded twice.
    let id: UUID
    let nightID: UUID?
    /// 1 for the night's first game.
    let gameNumber: Int
    var court: Int
    let players: [LivePlayer]
    let startedAt: Date
    /// Last change. A resumed game's clock is paused here.
    private(set) var updatedAt: Date
    /// "First to" score; nil plays without one. Reaching it never ends the game by itself.
    var target: Int64?
    private(set) var events: [LiveEvent] = []
    private(set) var clock = LiveClock()
    private(set) var nextEventID = 1

    init(id: UUID = UUID(), nightID: UUID? = nil, gameNumber: Int = 1, court: Int = 1,
         players: [LivePlayer], target: Int64? = nil, now: Date = Date()) {
        self.id = id
        self.nightID = nightID
        self.gameNumber = gameNumber
        self.court = court
        self.players = players
        self.target = target
        startedAt = now
        updatedAt = now
    }

    // MARK: Derived

    func players(on team: Team) -> [LivePlayer] { players.filter { $0.team == team } }

    func player(_ username: String) -> LivePlayer? { players.first { $0.username == username } }

    /// Every player's current line, by username (zeros for anyone without an event).
    var lines: [String: StatLine] {
        var result = Dictionary(players.map { ($0.username, StatLine()) }, uniquingKeysWith: { first, _ in first })
        for event in events {
            result[event.player] = event.delta.applied(to: result[event.player] ?? StatLine())
        }
        return result
    }

    func line(for username: String) -> StatLine { lines[username] ?? StatLine() }

    func score(_ team: Team) -> Int64 {
        let lines = self.lines
        return players(on: team).reduce(0) { $0 + (lines[$1.username]?.points ?? 0) }
    }

    /// The team ahead, or nil when it's tied.
    var leader: Team? {
        let a = score(.a), b = score(.b)
        return a == b ? nil : (a > b ? .a : .b)
    }

    /// The leader, once they've reached the target score.
    var targetReachedBy: Team? {
        guard let target, let leader, score(leader) >= target else { return nil }
        return leader
    }

    /// Why this game can't be submitted yet, or nil if it can.
    var finishProblem: String? {
        for team in Team.allCases where players(on: team).isEmpty {
            return "\(team.displayName) needs at least one player."
        }
        guard leader != nil else {
            return "It's tied at \(score(.a)). Ranked games need a winner: keep scoring, or fix a line."
        }
        return nil
    }

    // MARK: Changes

    /// Logs a stat. Throws, changing nothing, if the player isn't in the game or the line would
    /// pass the app's sanity limits (`GameStatBounds`).
    @discardableResult
    mutating func add(_ stat: LiveStat, to username: String, at now: Date = Date()) throws -> LiveEvent {
        try append(stat.delta, stat: stat, player: username, at: now)
    }

    /// Sets a player's line to exactly `line`, as one event that can be undone or removed.
    mutating func correct(_ username: String, to line: StatLine, at now: Date = Date()) throws {
        let delta = StatDelta(from: self.line(for: username), to: line)
        guard !delta.isZero else { return }
        try append(delta, stat: nil, player: username, at: now)
    }

    /// Takes back the latest event. Always safe: the line returns to what it was before it.
    @discardableResult
    mutating func undo(at now: Date = Date()) -> LiveEvent? {
        guard let last = events.popLast() else { return nil }
        updatedAt = now
        return last
    }

    /// Removes any event. Refused if a later correction would then make no sense (a stat below
    /// zero or past the limits at any point in the log), which also keeps every undo safe.
    mutating func remove(eventID: Int, at now: Date = Date()) throws {
        guard let index = events.firstIndex(where: { $0.id == eventID }) else { return }
        let removed = events[index]
        var remaining = events
        remaining.remove(at: index)
        var running = StatLine()
        for event in remaining where event.player == removed.player {
            running = event.delta.applied(to: running)
            guard Self.boundsProblem(running) == nil else { throw LiveGameError.removalBreaksLine(removed.player) }
        }
        events = remaining
        updatedAt = now
    }

    mutating func toggleClock(at now: Date = Date()) {
        if clock.isRunning { clock.pause(at: now) } else { clock.start(at: now) }
        updatedAt = now
    }

    /// For a game reopened after the app was closed: the clock stops at the last thing logged
    /// instead of counting the time the app was gone.
    func pausedForResume() -> LiveGame {
        var copy = self
        if copy.clock.isRunning { copy.clock.pause(at: updatedAt) }
        return copy
    }

    @discardableResult
    private mutating func append(_ delta: StatDelta, stat: LiveStat?, player username: String, at now: Date) throws -> LiveEvent {
        guard player(username) != nil else { throw LiveGameError.unknownPlayer(username) }
        if let problem = Self.boundsProblem(delta.applied(to: line(for: username))) {
            throw LiveGameError.outOfBounds(username, problem)
        }
        let event = LiveEvent(id: nextEventID, player: username, stat: stat, delta: delta, date: now,
                              clock: clock.elapsed(at: now))
        nextEventID += 1
        events.append(event)
        updatedAt = now
        return event
    }

    private static func boundsProblem(_ line: StatLine) -> String? {
        GameStatBounds.validate(points: line.points, rebounds: line.rebounds, assists: line.assists,
                                blocks: line.blocks, steals: line.steals)
    }
}
