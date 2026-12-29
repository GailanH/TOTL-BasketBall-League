import XCTest
import CoreData
import UserNotifications
@testable import Project_Comp_B

/// Demo mode: the sample league builds, looks alive, and never touches real data.
@MainActor
final class DemoLeagueTests: XCTestCase {

    private func all<T: NSManagedObject>(_ type: T.Type, in context: NSManagedObjectContext) throws -> [T] {
        try context.fetch(NSFetchRequest<T>(entityName: String(describing: type)))
    }

    private func rankedPlayers(_ league: DemoLeague) throws -> [Player] {
        try all(Player.self, in: league.viewContext)
            .filter { AppConstants.isRanked($0.membership) && $0.placementGamesRemaining == 0 }
            .sorted { $0.rankPoints > $1.rankPoints }
    }

    func testBuildsAFullLeagueQuickly() async throws {
        let league = try await DemoLeague.build()
        let note = XCTAttachment(string: "Demo league built in \(String(format: "%.2f", league.buildDuration)) s (Debug build, CI simulator), \(league.matchesAtStart) games")
        note.name = "demo-build-time"
        note.lifetime = .keepAlways
        add(note)
        XCTAssertLessThan(league.buildDuration, 10, "Far slower than expected, even for a CI simulator")

        let people = try all(Player.self, in: league.viewContext)
        XCTAssertEqual(people.count, DemoLeagueData.members.count + DemoLeagueData.casualMembers.count + 1)
        XCTAssertTrue(people.allSatisfy { $0.password == nil && $0.passwordSalt == nil }, "Demo people can't have logins")
        XCTAssertTrue(people.allSatisfy { !AccountService.needsWaiver($0) })
        XCTAssertEqual(try all(Match.self, in: league.viewContext).count, league.matchesAtStart)

        // Every metal is on the ladder, with a single Elite on top.
        let ranked = try rankedPlayers(league)
        XCTAssertGreaterThanOrEqual(ranked.count, 36)
        let metals = Dictionary(grouping: ranked) { RankSystem.metal(of: RankSystem.rankName(for: $0.rankPoints)) ?? -1 }
        XCTAssertEqual(metals[5]?.count, 1, "One Elite")
        XCTAssertTrue((2...5).contains(metals[4]?.count ?? 0), "A few Diamonds")
        for metal in 0...3 { XCTAssertGreaterThanOrEqual(metals[metal]?.count ?? 0, 4, "Metal \(metal) is thin") }
    }

    func testSameLeagueEveryTime() async throws {
        let now = Date()
        func summary() async throws -> [String] {
            let league = try await DemoLeague.build(now: now)
            let people = try all(Player.self, in: league.viewContext).map { player -> String in
                let deltas = ((player.games as? Set<Game>) ?? [])
                    .sorted { ($0.date ?? now) < ($1.date ?? now) }.map { "\($0.rpDelta)" }
                return "\(player.username ?? "") \(player.rankPoints) \(player.placementGamesRemaining) " + deltas.joined(separator: ",")
            }
            let nights = try league.store.allGameNights().map { "\($0.startDate) \($0.status) \($0.confirmedCount) \($0.waitlistCount)" }
            return people.sorted() + nights.sorted()
        }
        let first = try await summary()
        let second = try await summary()
        XCTAssertEqual(first, second)
    }

    func testOneFinishedSeasonAndOneUnderWay() async throws {
        let league = try await DemoLeague.build()
        let seasons = SeasonManager.allSeasons(in: league.viewContext)
        XCTAssertEqual(seasons.map(\.number), [2, 1])
        XCTAssertTrue(seasons[0].isActive)
        XCTAssertFalse(SeasonManager.isPastScheduledEnd(seasons[0]))
        XCTAssertFalse(seasons[1].isActive)

        let standings = SeasonHistory.finalStandings(of: seasons[1])
        XCTAssertGreaterThanOrEqual(standings.count, DemoLeagueData.members.count)
        XCTAssertEqual(standings.first?.position, 1)
        let player = try XCTUnwrap(league.player)
        XCTAssertGreaterThan(SeasonHistory.stats(of: player, in: seasons[1]).games, 10)
        XCTAssertGreaterThan(SeasonHistory.result(of: player, in: seasons[1])?.position ?? 0, 0)

        let matches = try all(Match.self, in: league.viewContext)
        XCTAssertTrue(matches.allSatisfy { ($0.date ?? .distantFuture) <= Date() }, "A game is dated in the future")
    }

    func testDemoPlayerIsOneGoodGameFromARankUp() async throws {
        let league = try await DemoLeague.build()
        let player = try XCTUnwrap(league.player)
        let ranked = try rankedPlayers(league)
        let place = try XCTUnwrap(ranked.firstIndex(of: player))
        let standing = try XCTUnwrap(LeaderboardStanding(
            ranking: ranked.map { (username: $0.username ?? "", rankPoints: $0.rankPoints) }, index: place))
        XCTAssertTrue((4...25).contains(standing.place), "Mid-ladder, not on the podium: \(standing.place)")
        XCTAssertLessThanOrEqual(standing.nextTier?.rpToGo ?? 99, CompetitiveRules.winBonus, "Not close to a rank-up")

        let last = try XCTUnwrap(((player.games as? Set<Game>) ?? []).max { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) })
        XCTAssertTrue(last.won)
        XCTAssertGreaterThanOrEqual(last.rpDelta, 15)
        XCTAssertEqual(player.lastRank, RankSystem.rankName(for: player.rankPoints), "Home would pop up a rank alert")

        let season = try XCTUnwrap(SeasonManager.activeSeason(in: league.viewContext))
        XCTAssertGreaterThan(SeasonHistory.stats(of: player, in: season).netRP, 100, "Should be climbing this season")
    }

    func testNightsCoverEveryState() async throws {
        let league = try await DemoLeague.build()
        let store = league.store
        let now = Date()

        // Tonight: open for check-in, with room for the demo player's first game.
        let tonight = try XCTUnwrap(try store.gameNight(id: league.tonightID))
        XCTAssertTrue(RSVPPolicy.checkInIsOpen(night: tonight, now: now))
        XCTAssertLessThan(tonight.startDate, now)
        XCTAssertGreaterThan(tonight.endDate.timeIntervalSince(now), 3600)
        XCTAssertGreaterThan(tonight.spotsLeft, 0, "Room for a walk-in")
        let roster = try store.roster(nightID: league.tonightID)
        XCTAssertEqual(roster.checkedIn.count, league.checkedInAtStart)
        XCTAssertEqual(roster.confirmed.first?.username, DemoLeagueData.playerUsername)
        XCTAssertEqual(roster.confirmed.first?.isCheckedIn, false)
        XCTAssertEqual(tonight.id, try store.upcomingGameNights(now: now).first?.id)

        // Past nights are closed, with no-shows and late arrivals.
        let nights = try store.allGameNights()
        let closed = nights.filter { $0.status == .completed }
        XCTAssertEqual(closed.count, DemoLeagueData.seasons.reduce(0) { $0 + $1.nights.count })
        XCTAssertGreaterThan(closed.compactMap(\.attendance).reduce(0) { $0 + $1.noShows }, 5)
        XCTAssertGreaterThan(closed.compactMap(\.attendance).reduce(0) { $0 + $1.late }, 5)
        XCTAssertTrue(closed.compactMap(\.attendance).allSatisfy { $0.gamesRecorded >= 2 })

        // Upcoming: full with a waitlist, cancelled, nearly empty.
        let upcoming = nights.filter { $0.startDate > now }
        XCTAssertTrue(upcoming.contains { $0.status == .full && $0.waitlistCount > 0 })
        XCTAssertEqual(upcoming.filter(\.isCancelled).count, 1)
        XCTAssertTrue(upcoming.contains { !$0.isCancelled && $0.confirmedCount <= 3 })

        // The demo player is in for the next one and can RSVP to the one after.
        let name = DemoLeagueData.playerUsername
        let next = try XCTUnwrap(upcoming.min { $0.startDate < $1.startDate })
        XCTAssertEqual(try store.myRSVP(nightID: next.id, username: name), .confirmed(checkedIn: false))
        XCTAssertEqual(try store.myRSVP(nightID: league.openNightID, username: name), MyRSVPState.none)
        XCTAssertEqual(try store.rsvp(nightID: league.openNightID, username: name, now: now), .confirmed)

        // Nobody is stuck sitting out.
        for member in DemoLeagueData.members {
            XCTAssertLessThan(try store.noShowStatus(username: member.username).count, LeagueSettings.noShowPenaltyThreshold)
        }
    }

    func testDemoNeverTouchesRealData() async throws {
        let realContext = PersistenceController.shared.container.viewContext
        let before = try realContext.count(for: Player.fetchRequest())

        // Someone real is logged in on this device.
        let other = PersistenceController(inMemory: true).container.viewContext
        let realPlayer = Player(context: other)
        realPlayer.username = "real_person"
        realPlayer.email = "real@example.com"
        try other.save()
        SessionStore.save(realPlayer)
        defer { SessionStore.save(nil) }

        let league = try await DemoLeague.build()
        XCTAssertEqual(try realContext.count(for: Player.fetchRequest()), before)
        XCTAssertFalse(realContext.hasChanges)

        SessionStore.save(league.player)
        XCTAssertEqual(SessionStore.restore(in: other), realPlayer, "A demo person replaced the saved login")
        XCTAssertNil(SessionStore.restore(in: league.viewContext))
    }

    /// The last game is waiting for the demo player, a new one is revealed too, and none of it
    /// reaches the real players' record.
    func testRevealsAreTheDemosOwn() async throws {
        let league = try await DemoLeague.build()
        let context = league.viewContext
        let player = try XCTUnwrap(league.player)
        XCTAssertNil(ResultReveals.pending(for: player, in: context), "Nothing before the demo starts")

        DemoMode.begin(DemoSession())
        defer { DemoMode.end() }
        DemoMode.holdBackLatestResult(for: player, in: context)
        let reveal = try XCTUnwrap(ResultReveals.pending(for: player, in: context))
        XCTAssertEqual(reveal.games.count, 1)
        XCTAssertEqual(reveal.games.first?.won, true)
        XCTAssertEqual(reveal.rpAfter, player.rankPoints)
        ResultReveals.markSeen(player, in: context)
        XCTAssertNil(ResultReveals.pending(for: player, in: context))

        let opponent = try XCTUnwrap(try rankedPlayers(league).first { $0 != player })
        _ = try GameSubmission.submit(
            [MatchEntry(player: player, team: .a, stats: StatLine(points: 20, rebounds: 8, assists: 6, blocks: 1, steals: 3)),
             MatchEntry(player: opponent, team: .b, stats: StatLine(points: 4))],
            winner: .a, gameNightID: league.tonightID, in: context)
        XCTAssertEqual(ResultReveals.pending(for: player, in: context)?.games.count, 1)
        XCTAssertNil(RevealTracker.shared.record(for: DemoLeagueData.playerUsername))
    }

    func testNoRemindersFromTheDemo() async throws {
        let league = try await DemoLeague.build()
        let center = RefusingNotificationCenter()
        let scheduler = NotificationScheduler(center: center)
        // Even a sync that lands after the demo has closed is ignored.
        XCTAssertFalse(DemoMode.isActive)
        let changes = await scheduler.sync(username: DemoLeagueData.playerUsername, store: league.store)
        XCTAssertEqual(changes, ReminderPlanner.Changes(toRemove: [], toAdd: []))

        DemoMode.begin(DemoSession())
        defer { DemoMode.end() }
        let granted = await scheduler.requestAuthorization()
        XCTAssertFalse(granted)
        XCTAssertEqual(center.calls, 0)
    }
}

/// Counts any attempt to reach the system's notifications.
private final class RefusingNotificationCenter: NotificationCenterClient {
    var calls = 0
    func pendingReminders() async -> [String: (Date, String)] { calls += 1; return [:] }
    func add(_ reminder: PlannedReminder) async throws { calls += 1 }
    func remove(identifiers: [String]) { calls += 1 }
    func authorizationStatus() async -> UNAuthorizationStatus { calls += 1; return .authorized }
    func requestAuthorization() async -> Bool { calls += 1; return true }
}
