import XCTest
import CoreData
@testable import Project_Comp_B

final class ResultRevealTests: XCTestCase {

    private var context: NSManagedObjectContext!
    private var defaults: UserDefaults!
    private var tracker: RevealTracker!
    private let suite = "ResultRevealTests"
    /// When this device first ran the version with reveals.
    private let updated = Date(timeIntervalSinceReferenceDate: 820_000_000)

    override func setUp() {
        super.setUp()
        context = PersistenceController(inMemory: true).container.viewContext
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
        tracker = RevealTracker(defaults: defaults)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    private func makePlayer(_ name: String, rp: Int64, placement: Int16 = 0) -> Player {
        let player = Player(context: context)
        player.username = name
        player.email = "\(name)@example.com"
        player.role = AppConstants.playerRole
        player.membership = AppConstants.competitiveMembership
        player.rankPoints = rp
        player.placementGamesRemaining = placement
        return player
    }

    private func play(_ winner: Player, beats loser: Player, on date: Date,
                      _ stats: StatLine = StatLine(points: 10, rebounds: 5, assists: 3, blocks: 1, steals: 2)) throws {
        try MatchRecorder.record([
            MatchEntry(player: winner, team: .a, stats: stats),
            MatchEntry(player: loser, team: .b, stats: StatLine(points: 5, rebounds: 3, assists: 2, steals: 1))
        ], winner: .a, date: date, in: context)
        try context.save()
    }

    private func pending(_ player: Player, at date: Date? = nil) -> ResultReveal? {
        ResultReveals.pending(for: player, tracker: tracker, now: date ?? updated, in: context)
    }

    // MARK: The rule

    func testUnseenRule() {
        let old = UUID(), new = UUID()
        let games = [(id: old, date: updated.addingTimeInterval(-60)), (id: new, date: updated.addingTimeInterval(60))]
        XCTAssertEqual(RevealTracker.unseen(games, record: nil, baseline: updated), [new])
        XCTAssertEqual(RevealTracker.unseen(games, record: .init(seen: [new], season: 1), baseline: updated), [old],
                       "With a record, a backdated import still counts as unseen")
        XCTAssertEqual(RevealTracker.unseen(games, record: .init(seen: [old, new], season: 1), baseline: updated), [])
    }

    func testBaselineIsSetOnceAndReset() {
        XCTAssertEqual(tracker.baseline(now: updated), updated)
        XCTAssertEqual(tracker.baseline(now: updated.addingTimeInterval(500)), updated)
        tracker.reset()
        XCTAssertEqual(tracker.baseline(now: updated.addingTimeInterval(500)), updated.addingTimeInterval(500))
    }

    // MARK: Showing once

    func testFirstLaunchAfterTheUpdateDoesNotReplayHistory() throws {
        let me = makePlayer("me", rp: 310), other = makePlayer("other", rp: 310)
        try play(me, beats: other, on: updated.addingTimeInterval(-86_400))
        XCTAssertNil(pending(me))
        XCTAssertNil(pending(me, at: updated.addingTimeInterval(86_400)))
    }

    func testANewGameShowsUntilSeenAndThenNeverAgain() throws {
        let me = makePlayer("Me", rp: 295), other = makePlayer("other", rp: 295)
        XCTAssertNil(pending(me))
        try play(me, beats: other, on: updated.addingTimeInterval(60))

        let reveal = try XCTUnwrap(pending(me))
        XCTAssertEqual(reveal.games.count, 1)
        XCTAssertTrue(reveal.games[0].won)
        XCTAssertEqual(reveal.games[0].award, .mvp)
        XCTAssertEqual(reveal.games[0].scoreText, "10–5")
        XCTAssertEqual(reveal.rpBefore, 295)
        XCTAssertEqual(reveal.rpAfter, me.rankPoints)
        XCTAssertEqual(reveal.netRP, me.rankPoints - 295)
        XCTAssertEqual(reveal.move, .up)
        XCTAssertEqual(reveal.rankText, "Ranked up to Silver II")
        XCTAssertNotNil(pending(me), "Not marked seen until it's been closed")

        ResultReveals.markSeen(me, tracker: tracker, in: context)
        XCTAssertNil(pending(me))
        XCTAssertNotNil(ResultReveals.latest(for: me, in: context), "Still replayable")
        XCTAssertNotNil(pending(other), "Seen is tracked per player")
    }

    /// Staff's phone: a player who never opened the app here still gets a game played since the
    /// update.
    func testAPlayerWithNoRecordSeesGamesSinceTheBaseline() throws {
        let me = makePlayer("me", rp: 100), other = makePlayer("other", rp: 100)
        try play(me, beats: other, on: updated.addingTimeInterval(-60))
        _ = tracker.baseline(now: updated)
        try play(me, beats: other, on: updated.addingTimeInterval(60))
        XCTAssertEqual(pending(me, at: updated.addingTimeInterval(120))?.games.count, 1)
    }

    func testSeveralGamesGiveTheNetChange() throws {
        let me = makePlayer("me", rp: 310), other = makePlayer("other", rp: 310)
        XCTAssertNil(pending(me))
        try play(me, beats: other, on: updated.addingTimeInterval(60))
        try play(other, beats: me, on: updated.addingTimeInterval(120))
        try play(me, beats: other, on: updated.addingTimeInterval(180))
        let reveal = try XCTUnwrap(pending(me))
        XCTAssertEqual(reveal.games.map(\.won), [true, false, true], "Oldest first")
        XCTAssertEqual(reveal.wins, 2)
        XCTAssertEqual(reveal.losses, 1)
        XCTAssertEqual(reveal.rpBefore, 310)
        XCTAssertEqual(reveal.rpAfter, me.rankPoints)
    }

    func testLossAndRankDownAreStatedPlainly() {
        let game = ResultReveal.GameLine(id: UUID(), date: updated, won: false, award: nil, stats: StatLine(),
                                         rpDelta: -20, isPlacement: false, teamScore: 15, opponentScore: 21)
        let reveal = ResultReveal(games: [game], rpAfter: 290, placementGamesLeft: 0)
        XCTAssertEqual(reveal.move, .down)
        XCTAssertEqual(reveal.rankText, "Now Silver III. 11 RP to get back to Silver II.")
    }

    func testLastPlacementGameSaysWhereYouStart() throws {
        let me = makePlayer("me", rp: 100, placement: 1), other = makePlayer("other", rp: 100)
        XCTAssertNil(pending(me))
        try play(me, beats: other, on: updated.addingTimeInterval(60))
        let reveal = try XCTUnwrap(pending(me))
        XCTAssertTrue(reveal.finishedPlacement)
        XCTAssertEqual(reveal.rankText, "Placement done. You start at \(RankSystem.rankName(for: me.rankPoints)).")
    }

    func testScoreIsLeftOutWhenPointsDisagreeWithTheWinner() throws {
        let me = makePlayer("me", rp: 100), other = makePlayer("other", rp: 100)
        XCTAssertNil(pending(me))
        try play(me, beats: other, on: updated.addingTimeInterval(60), StatLine(points: 3))
        XCTAssertNil(try XCTUnwrap(pending(me)).games[0].scoreText)
    }

    func testCasualMembersGetNothing() throws {
        let me = makePlayer("me", rp: 0)
        me.membership = AppConstants.casualMembership
        XCTAssertNil(pending(me))
        XCTAssertNil(ResultReveals.latest(for: me, in: context))
    }

    // MARK: Seasons

    func testANewSeasonIsExplainedInsteadOfLookingLikeALoss() throws {
        let me = makePlayer("me", rp: 480), other = makePlayer("other", rp: 480)
        SeasonManager.ensureActiveSeason(in: context, now: updated)
        try context.save()
        XCTAssertNil(pending(me))
        try play(me, beats: other, on: updated.addingTimeInterval(60))
        let finalRP = me.rankPoints
        try SeasonManager.startNewSeason(in: context, now: updated.addingTimeInterval(120))

        let reveal = try XCTUnwrap(pending(me))
        XCTAssertTrue(reveal.games.isEmpty, "Last season's game didn't lead to today's RP")
        XCTAssertEqual(reveal.seasonStart?.name, "Season 2")
        XCTAssertEqual(reveal.seasonStart?.rankPoints, me.rankPoints)
        XCTAssertEqual(reveal.seasonStart?.lastFinish,
                       "Season 1: finished #1 of 2, \(RankSystem.rankName(for: finalRP)), \(finalRP) RP.")

        // A game in the new season before they open the app: the season note plus that game.
        let startRP = me.rankPoints
        try play(me, beats: other, on: updated.addingTimeInterval(180))
        let both = try XCTUnwrap(pending(me))
        XCTAssertEqual(both.games.count, 1)
        XCTAssertEqual(both.rpBefore, startRP)
        XCTAssertEqual(both.seasonStart?.rankPoints, startRP)

        ResultReveals.markSeen(me, tracker: tracker, in: context)
        XCTAssertNil(pending(me))
    }

    func testTheVeryFirstSeasonIsNotAnnounced() throws {
        let me = makePlayer("me", rp: 100), other = makePlayer("other", rp: 100)
        XCTAssertNil(pending(me))
        try play(me, beats: other, on: updated.addingTimeInterval(60))
        XCTAssertNil(try XCTUnwrap(pending(me)).seasonStart)
    }
}
