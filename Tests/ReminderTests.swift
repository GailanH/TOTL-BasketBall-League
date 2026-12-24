import XCTest
import UserNotifications
@testable import Project_Comp_B

final class ReminderPlannerTests: XCTestCase {

    private let venue = VenueRecord(name: "Sample Gym", address: "100 Military Plaza, San Antonio, TX", courtCount: 2,
                                    notes: "Park in the side lot.")

    private func night(startingIn hours: Double, from now: Date, status: GameNightStatus = .scheduled) -> GameNightRecord {
        let start = now.addingTimeInterval(hours * 3600)
        var n = GameNightRecord(venue: venue, startDate: start, endDate: start.addingTimeInterval(7200))
        n.status = status
        return n
    }

    func testTwoRemindersPerNightAtTheRightTimes() {
        let now = Date()
        let n = night(startingIn: 72, from: now)
        let plan = ReminderPlanner.plan(confirmedNights: [n], preferences: ReminderPreferences(), now: now)
        XCTAssertEqual(plan.map(\.kind), [.dayBefore, .shortlyBefore])
        XCTAssertEqual(plan[0].fireDate, n.startDate.addingTimeInterval(-24 * 3600))
        XCTAssertEqual(plan[1].fireDate, n.startDate.addingTimeInterval(-LeagueSettings.reminderShortlyBefore))
        XCTAssertTrue(plan[1].body.contains("Sample Gym"))
        XCTAssertTrue(plan[1].body.contains("100 Military Plaza"))
        XCTAssertTrue(plan[1].body.contains("side lot"), "Same-day reminder includes parking notes")
        XCTAssertFalse(plan[0].body.contains("side lot"))
        XCTAssertNotEqual(plan[0].identifier, plan[1].identifier)
    }

    func testPastTimesCancelledAndPreferencesAreRespected() {
        let now = Date()
        XCTAssertEqual(ReminderPlanner.plan(confirmedNights: [night(startingIn: 5, from: now)],
                                            preferences: ReminderPreferences(), now: now).map(\.kind), [.shortlyBefore],
                       "Day-before time already passed")
        XCTAssertTrue(ReminderPlanner.plan(confirmedNights: [night(startingIn: 1, from: now)],
                                           preferences: ReminderPreferences(), now: now).isEmpty)
        XCTAssertTrue(ReminderPlanner.plan(confirmedNights: [night(startingIn: 72, from: now, status: .cancelled)],
                                           preferences: ReminderPreferences(), now: now).isEmpty)
        XCTAssertTrue(ReminderPlanner.plan(confirmedNights: [night(startingIn: 72, from: now)],
                                           preferences: ReminderPreferences(enabled: false), now: now).isEmpty)
        XCTAssertEqual(ReminderPlanner.plan(confirmedNights: [night(startingIn: 72, from: now)],
                                            preferences: ReminderPreferences(dayBefore: false), now: now).map(\.kind), [.shortlyBefore])
    }

    func testDiffReplacesChangedRemindersAndRemovesStaleOnes() {
        let now = Date()
        let n = night(startingIn: 72, from: now)
        let plan = ReminderPlanner.plan(confirmedNights: [n], preferences: ReminderPreferences(), now: now)
        let stale = "\(ReminderPlanner.identifierPrefix)\(UUID().uuidString).dayBefore"
        let existing: [String: (Date, String)] = [
            plan[0].identifier: (plan[0].fireDate, plan[0].body),                 // unchanged: keep
            plan[1].identifier: (plan[1].fireDate.addingTimeInterval(3600), plan[1].body), // time moved: replace
            stale: (now, "old"),                                                    // no longer wanted
            "someone.else": (now, "not ours")                                       // never touched
        ]
        let changes = ReminderPlanner.diff(planned: plan, existing: existing)
        XCTAssertEqual(Set(changes.toRemove), [plan[1].identifier, stale])
        XCTAssertEqual(changes.toAdd.map(\.identifier), [plan[1].identifier])
    }
}

@MainActor
final class NotificationSchedulerTests: XCTestCase {

    final class FakeCenter: NotificationCenterClient {
        var pending: [String: (Date, String)] = [:]
        var status: UNAuthorizationStatus = .authorized
        func pendingReminders() async -> [String: (Date, String)] { pending }
        func add(_ reminder: PlannedReminder) async throws { pending[reminder.identifier] = (reminder.fireDate, reminder.body) }
        func remove(identifiers: [String]) { identifiers.forEach { pending[$0] = nil } }
        func authorizationStatus() async -> UNAuthorizationStatus { status }
        func requestAuthorization() async -> Bool { true }
    }

    func testSyncFollowsRSVPsCancellationsAndLogout() async throws {
        let context = PersistenceController(inMemory: true).container.viewContext
        let store = CoreDataGameNightStore(context: context)
        let venue = VenueRecord(name: "Gym", address: "1 Main St", courtCount: 2)
        try store.saveVenue(venue)
        let start = Date().addingTimeInterval(3 * 86_400)
        let night = GameNightRecord(venue: venue, startDate: start, endDate: start.addingTimeInterval(7200))
        try store.saveGameNight(night, createdBy: nil)
        let p = Player(context: context)
        p.username = "hooper"; p.email = "h@x.com"; p.role = AppConstants.playerRole
        p.membership = AppConstants.competitiveMembership
        try context.save()

        let center = FakeCenter()
        let scheduler = NotificationScheduler(center: center)
        await scheduler.sync(username: "hooper", store: store)
        XCTAssertTrue(center.pending.isEmpty, "No RSVP, no reminders")

        try store.rsvp(nightID: night.id, username: "hooper", now: Date())
        await scheduler.sync(username: "hooper", store: store)
        XCTAssertEqual(center.pending.count, 2)

        // Staff move the night an hour later: reminders move with it.
        var moved = try XCTUnwrap(store.gameNight(id: night.id))
        moved.startDate += 3600; moved.endDate += 3600
        try store.saveGameNight(moved, createdBy: nil)
        await scheduler.sync(username: "hooper", store: store)
        XCTAssertTrue(center.pending.values.allSatisfy { $0.0 < moved.startDate && $0.0 > start.addingTimeInterval(-24 * 3600) })

        try store.cancelGameNight(id: night.id)
        await scheduler.sync(username: "hooper", store: store)
        XCTAssertTrue(center.pending.isEmpty, "Cancelled night: reminders gone")

        await scheduler.removeAll()
        center.status = .denied
        let denied = await scheduler.sync(username: "hooper", store: store)
        XCTAssertEqual(denied.toAdd.count, 0, "Notifications off: nothing scheduled")
    }
}
