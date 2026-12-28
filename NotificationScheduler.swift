import Foundation
import UIKit
import UserNotifications

// Game-night reminders (MVP build step 3). Local notifications only: every device keeps its
// own reminders in step with the logged-in player's RSVPs. Pushes for changes that happen
// while the app is closed (cancellations, waitlist moves) need the backend (D5).

/// The player's reminder choices, kept on this device.
struct ReminderPreferences: Equatable {
    var enabled = true
    var dayBefore = true
    var shortlyBefore = true

    private static let defaults = UserDefaults.standard
    private enum Key {
        static let enabled = "reminders.enabled"
        static let dayBefore = "reminders.dayBefore"
        static let shortlyBefore = "reminders.shortlyBefore"
        static let asked = "reminders.askedPermission"
    }

    static func load() -> ReminderPreferences {
        func value(_ key: String) -> Bool { defaults.object(forKey: key) as? Bool ?? true }
        return ReminderPreferences(enabled: value(Key.enabled), dayBefore: value(Key.dayBefore),
                                   shortlyBefore: value(Key.shortlyBefore))
    }

    func save() {
        if DemoMode.isActive { return } // Demo mode hook
        Self.defaults.set(enabled, forKey: Key.enabled)
        Self.defaults.set(dayBefore, forKey: Key.dayBefore)
        Self.defaults.set(shortlyBefore, forKey: Key.shortlyBefore)
    }

    /// Whether we've already offered reminders (after the player's first RSVP).
    static var hasAskedForPermission: Bool {
        get { defaults.bool(forKey: Key.asked) }
        set { defaults.set(newValue, forKey: Key.asked) }
    }
}

/// One reminder to schedule.
struct PlannedReminder: Equatable {
    enum Kind: String { case dayBefore, shortlyBefore }
    let nightID: UUID
    let kind: Kind
    let fireDate: Date
    let title: String
    let body: String

    /// Stable per night and kind, so rescheduling replaces the old one.
    var identifier: String { "\(ReminderPlanner.identifierPrefix)\(nightID.uuidString).\(kind.rawValue)" }
}

/// Works out which reminders should exist. Pure, so it's unit-tested.
enum ReminderPlanner {

    static let identifierPrefix = "totl.reminder."
    static let dayBeforeLead: TimeInterval = 24 * 60 * 60
    static let shortlyBeforeLead: TimeInterval = LeagueSettings.reminderShortlyBefore

    /// Reminders for the nights the player is confirmed for. Cancelled, closed and past nights,
    /// and reminder times already gone, get none.
    static func plan(confirmedNights: [GameNightRecord], preferences: ReminderPreferences, now: Date) -> [PlannedReminder] {
        guard preferences.enabled else { return [] }
        var result: [PlannedReminder] = []
        for night in confirmedNights where night.status != .cancelled && night.status != .completed {
            if preferences.dayBefore {
                let fire = night.startDate.addingTimeInterval(-dayBeforeLead)
                if fire > now {
                    result.append(PlannedReminder(nightID: night.id, kind: .dayBefore, fireDate: fire,
                                                  title: "Game night tomorrow",
                                                  body: body(for: night, includeNotes: false)))
                }
            }
            if preferences.shortlyBefore {
                let fire = night.startDate.addingTimeInterval(-shortlyBeforeLead)
                if fire > now {
                    result.append(PlannedReminder(nightID: night.id, kind: .shortlyBefore, fireDate: fire,
                                                  title: "Game night today at \(GameNightFormat.time(night.startDate))",
                                                  body: body(for: night, includeNotes: true)))
                }
            }
        }
        return result.sorted { $0.fireDate < $1.fireDate }
    }

    /// "Tue, Nov 10 · 7:00 – 9:00 PM at Sample Gym, 100 Military Plaza. Parking: side lot."
    static func body(for night: GameNightRecord, includeNotes: Bool) -> String {
        var text = "\(GameNightFormat.dayAndTimes(night)) at \(night.venue.name), \(night.venue.shortAddress)."
        let notes = night.venue.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if includeNotes && !notes.isEmpty { text += " \(notes)" }
        return text
    }

    struct Changes: Equatable {
        var toRemove: [String]
        var toAdd: [PlannedReminder]
    }

    /// What to change on the device: remove reminders no longer wanted (or whose details
    /// changed), add the missing ones. `existing` maps identifier to its (fire date, body).
    static func diff(planned: [PlannedReminder], existing: [String: (Date, String)]) -> Changes {
        let wanted = Dictionary(uniqueKeysWithValues: planned.map { ($0.identifier, $0) })
        var remove: [String] = []
        for (id, (date, body)) in existing where id.hasPrefix(identifierPrefix) {
            guard let plan = wanted[id], abs(plan.fireDate.timeIntervalSince(date)) < 1, plan.body == body else {
                remove.append(id); continue
            }
        }
        let keep = Set(existing.keys).subtracting(remove)
        let add = planned.filter { !keep.contains($0.identifier) }
        return Changes(toRemove: remove.sorted(), toAdd: add)
    }
}

/// The few UNUserNotificationCenter calls we need, so the scheduler can be tested with a fake.
protocol NotificationCenterClient: AnyObject {
    func pendingReminders() async -> [String: (Date, String)]
    func add(_ reminder: PlannedReminder) async throws
    func remove(identifiers: [String])
    func authorizationStatus() async -> UNAuthorizationStatus
    func requestAuthorization() async -> Bool
}

final class SystemNotificationCenter: NotificationCenterClient {
    private let center = UNUserNotificationCenter.current()

    func pendingReminders() async -> [String: (Date, String)] {
        let requests = await center.pendingNotificationRequests()
        var result: [String: (Date, String)] = [:]
        for request in requests where request.identifier.hasPrefix(ReminderPlanner.identifierPrefix) {
            if let trigger = request.trigger as? UNCalendarNotificationTrigger, let date = trigger.nextTriggerDate() {
                result[request.identifier] = (date, request.content.body)
            }
        }
        return result
    }

    func add(_ reminder: PlannedReminder) async throws {
        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.body = reminder.body
        content.sound = .default
        content.userInfo = [NotificationScheduler.nightIDKey: reminder.nightID.uuidString]
        content.threadIdentifier = reminder.nightID.uuidString
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: reminder.fireDate)
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        try await center.add(UNNotificationRequest(identifier: reminder.identifier, content: content, trigger: trigger))
    }

    func remove(identifiers: [String]) {
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }

    func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }
}

/// Keeps this device's reminders in step with the logged-in player's RSVPs. Call `sync` after
/// anything that could change them: login, RSVP or cancel, staff editing a night, the app
/// coming back to the foreground, or a settings change.
@MainActor
final class NotificationScheduler {
    static let shared = NotificationScheduler(center: SystemNotificationCenter())
    static let nightIDKey = "nightID"

    private let center: NotificationCenterClient

    init(center: NotificationCenterClient) {
        self.center = center
    }

    @discardableResult
    func sync(username: String?, store: GameNightStore, now: Date = Date()) async -> ReminderPlanner.Changes {
        if DemoMode.isActive || DemoMode.owns(store) { return ReminderPlanner.Changes(toRemove: [], toAdd: []) } // Demo mode hook
        var planned: [PlannedReminder] = []
        if let username, await center.authorizationStatus() != .denied {
            let nights = (try? store.upcomingGameNights(now: now)) ?? []
            let confirmed = nights.filter { night in
                if case .confirmed = (try? store.myRSVP(nightID: night.id, username: username)) ?? MyRSVPState.none { return true }
                return false
            }
            planned = ReminderPlanner.plan(confirmedNights: confirmed, preferences: .load(), now: now)
        }
        let changes = ReminderPlanner.diff(planned: planned, existing: await center.pendingReminders())
        if !changes.toRemove.isEmpty { center.remove(identifiers: changes.toRemove) }
        for reminder in changes.toAdd { try? await center.add(reminder) }
        return changes
    }

    /// On logout: this device stops reminding anyone.
    func removeAll() async {
        let ids = Array(await center.pendingReminders().keys)
        if !ids.isEmpty { center.remove(identifiers: ids) }
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        if DemoMode.isActive { return .authorized } // Demo mode hook: nothing to ask for
        return await center.authorizationStatus()
    }

    func requestAuthorization() async -> Bool {
        if DemoMode.isActive { return false } // Demo mode hook
        ReminderPreferences.hasAskedForPermission = true
        return await center.requestAuthorization()
    }
}

/// Carries a tapped reminder to the Nights tab.
@MainActor
final class DeepLinkRouter: ObservableObject {
    static let shared = DeepLinkRouter()
    @Published var pendingNightID: UUID?
}

/// Shows reminders while the app is open and routes taps to the game night.
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        if let idString = info[NotificationScheduler.nightIDKey] as? String, let id = UUID(uuidString: idString) {
            Task { @MainActor in DeepLinkRouter.shared.pendingNightID = id }
        }
        completionHandler()
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    let notificationDelegate = NotificationDelegate()

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = notificationDelegate
        return true
    }
}
