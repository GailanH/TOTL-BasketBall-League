import Foundation

/// The demo league's cast and calendar. Everyone and everywhere here is invented.
enum DemoLeagueData {

    /// Picked so the demo player ends a few RP short of Gold after an MVP win, with one Elite
    /// and a few Diamonds on top. `DemoLeagueTests` checks that still holds.
    static let seed: UInt64 = 320

    static let playerUsername = "demo_jordan"
    static let staffUsername = "demo_coach"

    /// What a player tends to do well, added to their level's averages.
    enum Style {
        case scorer, big, playmaker, stopper, allRound

        var lean: StatLine {
            switch self {
            case .scorer: return StatLine(points: 3, rebounds: -1, assists: -1, blocks: 0, steals: 0)
            case .big: return StatLine(points: -1, rebounds: 3, assists: -1, blocks: 1, steals: -1)
            case .playmaker: return StatLine(points: -1, rebounds: -1, assists: 3, blocks: 0, steals: 0)
            case .stopper: return StatLine(points: -2, rebounds: 1, assists: 0, blocks: 1, steals: 2)
            case .allRound: return StatLine(points: 0, rebounds: 0, assists: 0, blocks: 0, steals: 0)
            }
        }
    }

    struct Member {
        let username: String
        /// How good they really are, as an index into `RankSystem.tiers`. Drives stats and wins.
        let level: Int
        let edge: Int64
        let style: Style
        /// RP going into Season 1. nil = joined new, starting with placement games.
        let startRP: Int64?
        /// Chance of coming to any one night, in percent.
        let attendance: Int

        init(_ username: String, level: Int, edge: Int64, _ style: Style, startRP: Int64?, attendance: Int) {
            self.username = username; self.level = level; self.edge = edge; self.style = style
            self.startRP = startRP; self.attendance = attendance
        }
    }

    /// Competitive members. The demo player comes last and follows `playerSeasons` instead of
    /// the attendance odds.
    static let members: [Member] = [
        Member("skyhook_sol", level: 13, edge: 2, .big, startRP: 690, attendance: 75),
        Member("prime_paz", level: 12, edge: 1, .scorer, startRP: 650, attendance: 70),
        Member("tempo_tate", level: 11, edge: 1, .playmaker, startRP: 620, attendance: 65),
        Member("ivory_ike", level: 11, edge: 2, .big, startRP: 610, attendance: 60),
        Member("quickstep_quinn", level: 11, edge: 0, .scorer, startRP: 585, attendance: 55),
        Member("bankshot_bo", level: 10, edge: 1, .allRound, startRP: 560, attendance: 60),
        Member("dime_dez", level: 9, edge: 1, .playmaker, startRP: 520, attendance: 65),
        Member("glass_gabe", level: 9, edge: 0, .big, startRP: 505, attendance: 55),
        Member("splash_sage", level: 9, edge: 0, .scorer, startRP: 480, attendance: 60),
        Member("lockdown_lu", level: 8, edge: 1, .stopper, startRP: 470, attendance: 55),
        Member("fadeaway_fay", level: 8, edge: 0, .scorer, startRP: 455, attendance: 60),
        Member("rimrock_ray", level: 8, edge: 0, .big, startRP: 440, attendance: 45),
        Member("crossover_cy", level: 7, edge: 1, .playmaker, startRP: 425, attendance: 60),
        Member("hustle_hana", level: 7, edge: 0, .allRound, startRP: 410, attendance: 65),
        Member("corner_cass", level: 7, edge: 0, .scorer, startRP: 405, attendance: 45),
        Member("putback_pru", level: 6, edge: 1, .big, startRP: 385, attendance: 55),
        Member("swish_silas", level: 6, edge: 0, .scorer, startRP: 370, attendance: 50),
        Member("motor_mo", level: 6, edge: 0, .stopper, startRP: 360, attendance: 60),
        Member("zigzag_zara", level: 5, edge: 1, .playmaker, startRP: 345, attendance: 55),
        Member("floater_finn", level: 5, edge: 0, .scorer, startRP: 330, attendance: 50),
        Member("screen_sten", level: 5, edge: 0, .big, startRP: 320, attendance: 45),
        Member("outlet_odie", level: 5, edge: 0, .allRound, startRP: 305, attendance: 55),
        Member("steal_stella", level: 4, edge: 1, .stopper, startRP: 295, attendance: 60),
        Member("jumper_june", level: 4, edge: 0, .scorer, startRP: 280, attendance: 45),
        Member("bounce_benji", level: 4, edge: 0, .playmaker, startRP: 270, attendance: 50),
        Member("wingspan_wes", level: 4, edge: 0, .big, startRP: 255, attendance: 40),
        Member("hopstep_holly", level: 3, edge: 1, .allRound, startRP: 240, attendance: 55),
        Member("fastbreak_fitz", level: 3, edge: 0, .scorer, startRP: 225, attendance: 45),
        Member("pivot_pilar", level: 3, edge: 0, .big, startRP: 210, attendance: 50),
        Member("sixthman_sid", level: 2, edge: 1, .allRound, startRP: 190, attendance: 60),
        Member("backdoor_bea", level: 2, edge: 0, .playmaker, startRP: 175, attendance: 45),
        Member("tipoff_teo", level: 2, edge: 0, .big, startRP: 160, attendance: 40),
        Member("freethrow_flo", level: 1, edge: 1, .scorer, startRP: 140, attendance: 50),
        Member("hardwood_hal", level: 1, edge: 0, .stopper, startRP: 120, attendance: 40),
        Member("layup_lena", level: 1, edge: 0, .allRound, startRP: 105, attendance: 45),
        Member("newnet_nico", level: 2, edge: 0, .scorer, startRP: nil, attendance: 55),
        Member("firststep_fern", level: 1, edge: 0, .playmaker, startRP: nil, attendance: 50),
        Member("airball_abe", level: 0, edge: 0, .allRound, startRP: nil, attendance: 45),
        Member("benchmob_bix", level: 0, edge: 0, .stopper, startRP: 60, attendance: 35),
        Member("lateshift_lou", level: 3, edge: 0, .big, startRP: nil, attendance: 15),
        Member(playerUsername, level: 6, edge: 1, .allRound, startRP: 125, attendance: 0)
    ]

    static let casualMembers = ["casual_kit", "pickup_penny", "sunday_sam", "warmup_wren"]

    /// A finished or current season of past game nights, as days before today.
    struct SeasonPlan {
        let startDay: Int
        let nights: [Int]
        /// Nights (by position) the demo player missed.
        let playerMissed: Set<Int>
        /// The demo player's results in order, W or L. The stats and RP follow from the rules.
        let playerResults: String
    }

    /// Season 1: thirteen weekly nights. Season 2: two nights a week for the last six weeks.
    static let seasons = [
        SeasonPlan(startDay: -134, nights: Array(stride(from: -133, through: -49, by: 7)),
                   playerMissed: [2, 6, 9], playerResults: "WLWWLLWWLWWLWLWWLWLWWL"),
        SeasonPlan(startDay: -45, nights: [-42, -38, -35, -31, -28, -24, -21, -17, -14, -10, -7, -3],
                   playerMissed: [3, 8], playerResults: "WWLWWLWLWWLLWWLWWLWWWW")
    ]
    static let pastNightCapacity = 24

    static let fieldhouse = VenueRecord(name: "Demo Fieldhouse", address: "123 Example Street, San Antonio, TX 00000",
                                        courtCount: 2, notes: "Sample venue. Park in the side lot and use the east doors.")
    static let recCenter = VenueRecord(name: "Demo Rec Center", address: "456 Sample Avenue, San Antonio, TX 00000",
                                       courtCount: 3, notes: "Sample venue. Check in at the front desk.")

    // MARK: Tonight

    static let tonightCapacity: Int16 = 20
    /// Already checked in when the demo opens. The first four have played one game.
    static let tonightCheckedIn = ["hustle_hana", "glass_gabe", "motor_mo", "crossover_cy", "zigzag_zara"]
    static let tonightExpected = ["corner_cass", "putback_pru", "splash_sage", "fadeaway_fay", "swish_silas",
                                  "outlet_odie", "lockdown_lu", "sixthman_sid", "dime_dez", "rimrock_ray", "backdoor_bea"]

    // MARK: Coming up

    struct UpcomingNight {
        let day: Int
        let venue: VenueRecord
        let courts: Int16
        let capacity: Int16
        let rsvps: Int
        var playerIsIn = false
        var isCancelled = false
        var notes = ""
    }

    static let upcoming = [
        UpcomingNight(day: 2, venue: recCenter, courts: 2, capacity: 18, rsvps: 16, playerIsIn: true,
                      notes: "Bring a light and a dark shirt."),
        UpcomingNight(day: 4, venue: fieldhouse, courts: 2, capacity: 24, rsvps: 11),
        UpcomingNight(day: 6, venue: recCenter, courts: 1, capacity: 12, rsvps: 5, isCancelled: true,
                      notes: "Cancelled: the gym is closed for floor work."),
        UpcomingNight(day: 7, venue: fieldhouse, courts: 1, capacity: 16, rsvps: 19,
                      notes: "Spotlight night: one court, winners stay on."),
        UpcomingNight(day: 11, venue: fieldhouse, courts: 2, capacity: 24, rsvps: 2),
        UpcomingNight(day: 14, venue: recCenter, courts: 3, capacity: 30, rsvps: 14)
    ]
    /// The night the demo player is invited to RSVP to.
    static let openNightDay = 4

    /// (title, coach, days from today, hour, booked by someone else)
    static let coaching: [(String, String, Int, Int, Bool)] = [
        ("Shooting Fundamentals", "Coach Sample", 3, 18, false),
        ("Ball Handling Lab", "Coach Demo", 5, 17, true),
        ("Film Session: Reading Defenses", "Coach Sample", 9, 18, false)
    ]
}

/// SplitMix64: small, fast, and gives the same numbers on every device.
struct DemoRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// 0..<limit
    mutating func below(_ limit: Int) -> Int { Int(next() % UInt64(limit)) }

    mutating func int(in range: ClosedRange<Int64>) -> Int64 {
        range.lowerBound + Int64(below(Int(range.upperBound - range.lowerBound) + 1))
    }

    mutating func shuffled<T>(_ items: [T]) -> [T] {
        var result = items
        for i in stride(from: result.count - 1, to: 0, by: -1) { result.swapAt(i, below(i + 1)) }
        return result
    }
}
