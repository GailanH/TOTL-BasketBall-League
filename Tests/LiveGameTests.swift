import XCTest
import CoreData
@testable import Project_Comp_B

final class LiveGameTests: XCTestCase {

    private let start = Date(timeIntervalSinceReferenceDate: 820_000_000.123)

    private func makeGame(target: Int64? = nil) -> LiveGame {
        LiveGame(players: [
            LivePlayer(username: "a1", team: .a, rankPoints: 50, isPlacement: false),
            LivePlayer(username: "a2", team: .a, rankPoints: 50, isPlacement: false),
            LivePlayer(username: "b1", team: .b, rankPoints: 50, isPlacement: false),
            LivePlayer(username: "b2", team: .b, rankPoints: 50, isPlacement: false)
        ], target: target, now: start)
    }

    // MARK: Scoring

    func testEveryStatLandsOnTheRightLine() throws {
        var game = makeGame()
        for stat in LiveStat.allCases { try game.add(stat, to: "a1") }
        XCTAssertEqual(game.line(for: "a1"), StatLine(points: 6, rebounds: 1, assists: 1, blocks: 1, steals: 1))
        XCTAssertEqual(game.line(for: "a2"), StatLine())
        XCTAssertEqual(game.score(.a), 6)
        XCTAssertEqual(game.score(.b), 0)
    }

    func testScoresAddUpAcrossATeamAndLeaderFollows() throws {
        var game = makeGame()
        XCTAssertNil(game.leader)
        try game.add(.two, to: "a1")
        try game.add(.one, to: "a2")
        XCTAssertEqual(game.score(.a), 3)
        XCTAssertEqual(game.leader, .a)
        try game.add(.three, to: "b2")
        XCTAssertNil(game.leader, "3-3 has no leader")
        try game.add(.one, to: "b1")
        XCTAssertEqual(game.leader, .b)
    }

    func testUnknownPlayerIsRefused() {
        var game = makeGame()
        XCTAssertThrowsError(try game.add(.two, to: "stranger")) {
            XCTAssertEqual($0 as? LiveGameError, .unknownPlayer("stranger"))
        }
        XCTAssertTrue(game.events.isEmpty)
    }

    func testStatsStopAtTheSharedBounds() throws {
        var game = makeGame()
        for _ in 0..<GameStatBounds.maxBlocks { try game.add(.block, to: "a1") }
        let before = game
        XCTAssertThrowsError(try game.add(.block, to: "a1"))
        XCTAssertEqual(game, before, "A refused stat must change nothing")

        XCTAssertThrowsError(try game.correct("a1", to: StatLine(points: GameStatBounds.maxPoints + 1)))
        XCTAssertThrowsError(try game.correct("a1", to: StatLine(points: -1)))
        XCTAssertEqual(game, before)
    }

    // MARK: Undo, remove, correct

    func testUndoTakesBackOnlyTheLastEvent() throws {
        var game = makeGame()
        try game.add(.two, to: "a1")
        try game.add(.three, to: "b1")
        XCTAssertEqual(game.undo()?.player, "b1")
        XCTAssertEqual(game.score(.b), 0)
        XCTAssertEqual(game.score(.a), 2)
        game.undo()
        XCTAssertNil(game.undo(), "Nothing left to undo")
        XCTAssertEqual(game.score(.a), 0)
    }

    func testEventIDsAreNeverReused() throws {
        var game = makeGame()
        let first = try game.add(.two, to: "a1")
        game.undo()
        let second = try game.add(.two, to: "a1")
        XCTAssertGreaterThan(second.id, first.id)
    }

    func testRemovingAnEventInTheMiddle() throws {
        var game = makeGame()
        try game.add(.two, to: "a1")
        let wrong = try game.add(.three, to: "a1")
        try game.add(.rebound, to: "a1")
        try game.remove(eventID: wrong.id)
        XCTAssertEqual(game.line(for: "a1"), StatLine(points: 2, rebounds: 1))
        XCTAssertEqual(game.events.count, 2)
        try game.remove(eventID: 999)  // already gone: nothing happens
        XCTAssertEqual(game.events.count, 2)
    }

    func testCorrectionIsOneEventAndCanBeUndone() throws {
        var game = makeGame()
        try game.add(.three, to: "a1")
        try game.correct("a1", to: StatLine(points: 2, rebounds: 4))
        XCTAssertEqual(game.line(for: "a1"), StatLine(points: 2, rebounds: 4))
        XCTAssertEqual(game.events.count, 2)
        XCTAssertEqual(game.events.last?.text, "Corrected -1 PTS, +4 REB")
        game.undo()
        XCTAssertEqual(game.line(for: "a1"), StatLine(points: 3))

        try game.correct("a1", to: StatLine(points: 3))
        XCTAssertEqual(game.events.count, 1, "Correcting to the same line logs nothing")
    }

    func testRemovalThatWouldBreakALaterCorrectionIsRefused() throws {
        var game = makeGame()
        let basket = try game.add(.two, to: "a1")
        try game.correct("a1", to: StatLine())
        try game.add(.two, to: "a1")
        // Without the first basket the correction would take the line to -2 before the second.
        XCTAssertThrowsError(try game.remove(eventID: basket.id)) {
            XCTAssertEqual($0 as? LiveGameError, .removalBreaksLine("a1"))
        }
        XCTAssertEqual(game.score(.a), 2)
        while game.undo() != nil { XCTAssertGreaterThanOrEqual(game.score(.a), 0) }
    }

    // MARK: Finishing

    func testATieCannotBeFinished() throws {
        var game = makeGame()
        XCTAssertNotNil(game.finishProblem, "0-0 is a tie")
        try game.add(.two, to: "a1")
        XCTAssertNil(game.finishProblem)
        try game.add(.two, to: "b1")
        XCTAssertTrue(game.finishProblem?.contains("tied at 2") ?? false)
    }

    func testAnEmptyTeamCannotBeFinished() throws {
        var game = LiveGame(players: [LivePlayer(username: "solo", team: .a, rankPoints: 0, isPlacement: false)])
        try game.add(.two, to: "solo")
        XCTAssertEqual(game.finishProblem, "Team B needs at least one player.")
    }

    func testTargetScore() throws {
        var game = makeGame(target: 5)
        try game.add(.three, to: "a1")
        XCTAssertNil(game.targetReachedBy)
        try game.add(.three, to: "a1")
        XCTAssertEqual(game.targetReachedBy, .a, "Passing the target counts")
        game.undo()
        XCTAssertNil(game.targetReachedBy)
        game.target = nil
        XCTAssertNil(game.targetReachedBy)
    }

    // MARK: Clock

    func testClockCountsUpAndPauses() throws {
        var game = makeGame()
        XCTAssertEqual(game.clock.elapsed(at: start.addingTimeInterval(60)), 0, "Doesn't run until started")
        game.toggleClock(at: start)
        try game.add(.two, to: "a1", at: start.addingTimeInterval(75))
        XCTAssertEqual(game.events[0].clock, 75, accuracy: 0.001)
        game.toggleClock(at: start.addingTimeInterval(100))
        XCTAssertEqual(game.clock.elapsed(at: start.addingTimeInterval(500)), 100, accuracy: 0.001)
        game.toggleClock(at: start.addingTimeInterval(500))
        XCTAssertEqual(game.clock.elapsed(at: start.addingTimeInterval(510)), 110, accuracy: 0.001)
        XCTAssertEqual(LiveClock.text(125), "2:05")
    }

    func testResumingDoesNotCountTheTimeTheAppWasClosed() throws {
        var game = makeGame()
        game.toggleClock(at: start)
        try game.add(.two, to: "a1", at: start.addingTimeInterval(30))
        let resumed = game.pausedForResume()
        XCTAssertFalse(resumed.clock.isRunning)
        XCTAssertEqual(resumed.clock.elapsed(at: start.addingTimeInterval(9_999)), 30, accuracy: 0.001)
    }

    // MARK: Saving

    private func temporaryStore() -> LiveGameStore {
        LiveGameStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("LiveGameTests-\(UUID())"))
    }

    func testSavedGameComesBackExactly() throws {
        let store = temporaryStore()
        defer { store.deleteAll() }
        var game = makeGame(target: 21)
        game.toggleClock(at: start)
        try game.add(.three, to: "a1", at: start.addingTimeInterval(4.5))
        try game.correct("b1", to: StatLine(points: 4, steals: 2), at: start.addingTimeInterval(9))
        game.undo(at: start.addingTimeInterval(10))
        try game.add(.steal, to: "b1", at: start.addingTimeInterval(12))
        try store.save(game)

        let loaded = try XCTUnwrap(store.load(game.id))
        XCTAssertEqual(loaded, game)
        XCTAssertEqual(loaded.nextEventID, game.nextEventID)
    }

    func testInProgressListSkipsEmptyAndUnreadableGames() throws {
        let store = temporaryStore()
        defer { store.deleteAll() }
        XCTAssertTrue(store.inProgress().isEmpty)

        var older = makeGame(), newer = makeGame()
        try older.add(.two, to: "a1", at: start.addingTimeInterval(10))
        try newer.add(.two, to: "a1", at: start.addingTimeInterval(20))
        try store.save(older)
        try store.save(newer)
        try store.save(makeGame())  // nothing logged
        let broken = store.directory.appendingPathComponent("\(UUID().uuidString).json")
        try Data("not json".utf8).write(to: broken)

        XCTAssertEqual(store.inProgress().map(\.id), [newer.id, older.id])
        XCTAssertTrue(FileManager.default.fileExists(atPath: broken.path), "An unreadable game must not be deleted")
        store.delete(newer.id)
        XCTAssertEqual(store.inProgress().map(\.id), [older.id])
    }

    // MARK: Overlay feed

    private func feedJSON(_ game: LiveGame, _ status: OverlayFeed.Status = .live) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: OverlayFeed(game: game, status: status).json()) as? [String: Any])
    }

    func testOverlayFeedMatchesTheDocumentedShape() throws {
        var game = makeGame(target: 21)
        try game.add(.three, to: "a1")
        try game.add(.rebound, to: "a1")
        try game.add(.two, to: "b1")
        let json = try feedJSON(game)

        XCTAssertEqual(Set(json.keys), ["court", "gameNumber", "target", "status", "teams", "events"])
        XCTAssertEqual(json["court"] as? Int, 1)
        XCTAssertEqual(json["gameNumber"] as? Int, 1)
        XCTAssertEqual(json["target"] as? Int, 21)
        XCTAssertEqual(json["status"] as? String, "live")

        let teams = try XCTUnwrap(json["teams"] as? [String: [String: Any]])
        XCTAssertEqual(Set(teams.keys), ["A", "B"])
        let a = try XCTUnwrap(teams["A"])
        XCTAssertEqual(Set(a.keys), ["name", "color", "score", "avgTier", "players"])
        XCTAssertEqual(a["name"] as? String, "TEAM A")
        XCTAssertEqual(a["score"] as? Int, 3)
        XCTAssertEqual(a["avgTier"] as? String, "Rookie")
        let players = try XCTUnwrap(a["players"] as? [[String: Any]])
        XCTAssertEqual(Set(players[0].keys), ["id", "name", "tier", "stats", "rpPace", "tag"])
        XCTAssertEqual(players[0]["stats"] as? [String: Int], ["pts": 3, "reb": 1, "ast": 0, "blk": 0, "stl": 0])
        XCTAssertEqual(players[0]["tag"] as? String, "MVP")
        XCTAssertEqual(players[0]["rpPace"] as? Int, LiveProjection.lines(for: game)["a1"].map { Int($0.rpDelta) })
        XCTAssertTrue(players[1]["tag"] is NSNull, "No award is sent as null")

        let events = try XCTUnwrap(json["events"] as? [[String: Any]])
        XCTAssertEqual(events.count, 1, "Only 3-pointers, blocks and steals pop up")
        XCTAssertEqual(events[0]["type"] as? String, "play")
        XCTAssertEqual(events[0]["badge"] as? String, "3PT")
        XCTAssertEqual(events[0]["text"] as? String, "a1")
        XCTAssertEqual(events[0]["team"] as? String, "A")
    }

    func testOverlayFeedSendsNullPaceWhileTied() throws {
        let teams = try XCTUnwrap(feedJSON(makeGame())["teams"] as? [String: [String: Any]])
        for team in teams.values {
            for player in try XCTUnwrap(team["players"] as? [[String: Any]]) {
                XCTAssertTrue(player["rpPace"] is NSNull)
                XCTAssertTrue(player["tag"] is NSNull)
            }
        }
    }

    func testFinalOverlayFeedAnnouncesTheResultAndRankUps() throws {
        var game = LiveGame(players: [
            LivePlayer(username: "climber", team: .a, rankPoints: 98, isPlacement: false),
            LivePlayer(username: "other", team: .b, rankPoints: 50, isPlacement: false)
        ])
        try game.add(.three, to: "climber")
        try game.add(.steal, to: "other")
        try game.add(.two, to: "other")
        game.undo()
        try game.add(.two, to: "other")

        let feed = OverlayFeed(game: game, status: .final)
        XCTAssertEqual(feed.events.map(\.type), ["play", "play", "final", "rankup"])
        XCTAssertEqual(feed.events[2].text, "Final · Team A wins")
        XCTAssertEqual(feed.events[2].sub, "3 – 2")
        XCTAssertEqual(feed.events[3].tier, "Bronze III")
        XCTAssertEqual(feed.events.map(\.id), feed.events.map(\.id).sorted())
        XCTAssertGreaterThan(feed.events[2].id, 4, "IDs already sent, even for undone events, aren't reused")
    }
}

/// Live games against a real (in-memory) store.
final class LiveGameRecorderTests: XCTestCase {

    private var context: NSManagedObjectContext!
    private var store: LiveGameStore!

    override func setUp() {
        super.setUp()
        context = PersistenceController(inMemory: true).container.viewContext
        store = LiveGameStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("LiveGameRecorderTests-\(UUID())"))
    }

    override func tearDown() {
        store.deleteAll()
        super.tearDown()
    }

    private struct Member { let name: String; let rp: Int64; let placement: Int16 }
    /// Mixed tiers, one in placement, and one near 0 RP, so every scoring rule is in play.
    private let members = [Member(name: "a1", rp: 480, placement: 0), Member(name: "a2", rp: 0, placement: 3),
                           Member(name: "b1", rp: 360, placement: 0), Member(name: "b2", rp: 4, placement: 0)]

    private func addMembers(to context: NSManagedObjectContext) -> [String: Player] {
        var result: [String: Player] = [:]
        for member in members {
            let player = Player(context: context)
            player.username = member.name
            player.email = "\(member.name)@example.com"
            player.role = AppConstants.playerRole
            player.membership = AppConstants.competitiveMembership
            player.rankPoints = member.rp
            player.placementGamesRemaining = member.placement
            result[member.name] = player
        }
        return result
    }

    private func playedGame() throws -> LiveGame {
        var game = LiveGameRecorder.start(teamA: ["a1", "a2"], teamB: ["b1", "b2"], nightID: nil, in: context)
        for (stat, player) in [(LiveStat.three, "a1"), (.two, "a1"), (.rebound, "a1"), (.two, "a2"), (.assist, "a2"),
                               (.three, "b1"), (.block, "b1"), (.two, "b2")] {
            try game.add(stat, to: player)
        }
        return game
    }

    func testRecordsExactlyWhatTypingTheSameGameWould() throws {
        let players = addMembers(to: context)
        let game = try playedGame()
        try store.save(game)
        let result = try LiveGameRecorder.submit(game, store: store, in: context)

        // The same game, typed in, in a separate league.
        let typedContext = PersistenceController(inMemory: true).container.viewContext
        let typed = addMembers(to: typedContext)
        try MatchRecorder.record([
            MatchEntry(player: typed["a1"]!, team: .a, stats: StatLine(points: 5, rebounds: 1)),
            MatchEntry(player: typed["a2"]!, team: .a, stats: StatLine(points: 2, assists: 1)),
            MatchEntry(player: typed["b1"]!, team: .b, stats: StatLine(points: 3, blocks: 1)),
            MatchEntry(player: typed["b2"]!, team: .b, stats: StatLine(points: 2))
        ], winner: .a, in: typedContext)

        for member in members {
            let live = players[member.name]!, other = typed[member.name]!
            XCTAssertEqual(live.rankPoints, other.rankPoints, member.name)
            XCTAssertEqual(live.placementGamesRemaining, other.placementGamesRemaining, member.name)
            let liveGame = try XCTUnwrap((live.games as? Set<Game>)?.first), typedGame = try XCTUnwrap((other.games as? Set<Game>)?.first)
            XCTAssertEqual(MatchRecorder.stats(of: liveGame), MatchRecorder.stats(of: typedGame), member.name)
            XCTAssertEqual(liveGame.award, typedGame.award, member.name)
            XCTAssertEqual(liveGame.rpDelta, typedGame.rpDelta, member.name)
            XCTAssertEqual(liveGame.won, typedGame.won, member.name)

            let line = try XCTUnwrap(result.lines.first { $0.username == member.name })
            XCTAssertEqual(line.rpDelta, typedGame.rpDelta)
            XCTAssertEqual(line.rpAfter, other.rankPoints)
            XCTAssertEqual(line.isPlacement, member.placement > 0)
        }
        XCTAssertEqual(result.winner, .a)
        XCTAssertEqual(result.score?.a, 7)
        XCTAssertEqual(result.score?.b, 5)
        XCTAssertNil(store.load(game.id), "The saved copy is removed once it's recorded")
    }

    func testProjectionEqualsTheRecordedChange() throws {
        _ = addMembers(to: context)
        let game = try playedGame()
        let projected = LiveProjection.lines(for: game)
        let result = try LiveGameRecorder.submit(game, store: store, in: context)
        for line in result.lines {
            XCTAssertEqual(projected[line.username]?.rpDelta, line.rpDelta, line.username)
            XCTAssertEqual(projected[line.username]?.award, line.award, line.username)
            XCTAssertEqual(projected[line.username]?.rankAfter, line.rankAfter, line.username)
        }
    }

    func testNoProjectionWhileTied() {
        _ = addMembers(to: context)
        let game = LiveGameRecorder.start(teamA: ["a1"], teamB: ["b1"], nightID: nil, in: context)
        XCTAssertTrue(LiveProjection.lines(for: game).isEmpty)
    }

    func testATiedGameIsRefusedAndKept() throws {
        let players = addMembers(to: context)
        var game = LiveGameRecorder.start(teamA: ["a1"], teamB: ["b1"], nightID: nil, in: context)
        try game.add(.two, to: "a1")
        try game.add(.two, to: "b1")
        try store.save(game)
        XCTAssertThrowsError(try LiveGameRecorder.submit(game, store: store, in: context))
        XCTAssertEqual(players["a1"]?.rankPoints, 480)
        XCTAssertNotNil(store.load(game.id))
    }

    func testAGameThatCannotBeRecordedIsKept() throws {
        let players = addMembers(to: context)
        let game = try playedGame()
        try store.save(game)
        players["b2"]?.membership = AppConstants.casualMembership
        try context.save()
        XCTAssertThrowsError(try LiveGameRecorder.submit(game, store: store, in: context))
        XCTAssertEqual(players["a1"]?.rankPoints, 480)
        XCTAssertNotNil(store.load(game.id))
    }

    func testTheSameGameCannotBeRecordedTwice() throws {
        let players = addMembers(to: context)
        let game = try playedGame()
        _ = try LiveGameRecorder.submit(game, store: store, in: context)
        let after = players["a1"]?.rankPoints

        // As if the app closed after recording but before the saved copy was removed.
        try store.save(game)
        XCTAssertThrowsError(try LiveGameRecorder.submit(game, store: store, in: context))
        XCTAssertEqual(players["a1"]?.rankPoints, after)
        XCTAssertTrue(LiveGameRecorder.resumable(store: store, in: context).isEmpty)
        XCTAssertNil(store.load(game.id))
    }

    func testAThrowawayLeagueKeepsItsGamesToItself() throws {
        XCTAssertEqual(LiveGameStore.store(for: context).directory, LiveGameStore.shared.directory)
        context.name = "Demo"
        let demoStore = LiveGameStore.store(for: context)
        defer { demoStore.deleteAll() }
        XCTAssertNotEqual(demoStore.directory, LiveGameStore.shared.directory)
        _ = addMembers(to: context)
        let game = try playedGame()
        try demoStore.save(game)
        XCTAssertEqual(LiveGameRecorder.resumable(in: context).map(\.id), [game.id])
        XCTAssertFalse(LiveGameStore.shared.inProgress().contains { $0.id == game.id })
    }

    func testGameIsLinkedToItsNightAndNumbered() throws {
        _ = addMembers(to: context)
        let nights = CoreDataGameNightStore(context: context)
        let venue = VenueRecord(name: "Gym", address: "1 Main St", courtCount: 2)
        try nights.saveVenue(venue)
        let night = GameNightRecord(venue: venue, startDate: Date().addingTimeInterval(3600), endDate: Date().addingTimeInterval(10_800), capacity: 10)
        try nights.saveGameNight(night, createdBy: nil)

        var game = LiveGameRecorder.start(teamA: ["a1"], teamB: ["b1"], nightID: night.id, in: context)
        XCTAssertEqual(game.gameNumber, 1)
        try game.add(.two, to: "b1")
        XCTAssertEqual(try LiveGameRecorder.submit(game, store: store, in: context).winner, .b)
        XCTAssertEqual(try nights.gamesPlayed(nightID: night.id)["a1"], 1)
        XCTAssertEqual(LiveGameRecorder.start(teamA: ["a1"], teamB: ["b1"], nightID: night.id, in: context).gameNumber, 2)
    }
}
