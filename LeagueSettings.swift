import Foundation

/// League operations settings (game nights, RSVPs, reminders), separate from the scoring rules
/// in `CompetitiveRules`. Views read these; they never hard-code them.
enum LeagueSettings {

    /// Game nights are shown in the venue's local time. All TOTL venues are in San Antonio.
    /// Dates are stored in UTC (`Date` is absolute) and only converted for display and entry.
    static let timeZone = TimeZone(identifier: "America/Chicago")!

    // MARK: Game night defaults (staff can change them per night)

    static let defaultCapacity: Int16 = 20
    static let defaultDuration: TimeInterval = 2 * 60 * 60
    static let defaultStartHour = 19  // 7 PM local
    static let defaultCourtsInUse: Int16 = 1

    /// Sanity bounds for the staff editor.
    static let capacityRange: ClosedRange<Int16> = 2...200
    static let maxDuration: TimeInterval = 8 * 60 * 60

    /// How many upcoming nights the dashboard previews.
    static let dashboardUpcomingCount = 3
    /// Cancelled nights stay visible to players this long before start, so nobody shows up to a
    /// cancelled night; after that they drop off the Upcoming list.
    static let showCancelledWithin: TimeInterval = 7 * 24 * 60 * 60

    // MARK: RSVPs and check-in (MVP build step 2)

    /// RSVPs close this long before a night starts. Cancelling stays open until the start.
    static let rsvpCutoff: TimeInterval = 2 * 60 * 60
    /// Game nights are ranked play, so only Competitive members can RSVP. Set to false to let
    /// any member with an account RSVP (only Competitive members are ever ranked either way).
    static let rsvpRequiresCompetitive = true
    /// Staff can check players in from this long before the start until the night ends.
    static let checkInOpensBefore: TimeInterval = 2 * 60 * 60

    // MARK: Reminders (MVP build step 3)

    /// The same-day reminder goes out this long before a night starts (the other is 24 hours).
    static let reminderShortlyBefore: TimeInterval = 2 * 60 * 60

    // MARK: No-shows (decided by Gailan 2026-11-16)

    /// Every this-many no-shows in a season (3rd, 6th, ...) the player sits out game nights.
    /// A no-show is an RSVP that never checked in by the time staff close the night. Arriving
    /// late is not a no-show.
    static let noShowPenaltyThreshold = 3
    /// How many of the following game nights they sit out (no RSVP, no walk-in).
    static let noShowPenaltyNights = 1

    /// A Calendar for building and formatting dates in league time.
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}
