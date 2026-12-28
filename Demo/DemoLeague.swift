import Foundation
import CoreData

/// The demo league: a separate in-memory database with its own game night store. Nothing in it
/// touches the app's real data, and it's gone when the demo closes.
struct DemoLeague {
    let persistence: PersistenceController
    let store: DemoGameNightStore
    let playerID: NSManagedObjectID
    let staffID: NSManagedObjectID
    let tonightID: UUID
    /// The upcoming night the demo player is invited to RSVP to.
    let openNightID: UUID
    let checkedInAtStart: Int
    let matchesAtStart: Int
    /// How long building took, in seconds.
    let buildDuration: TimeInterval

    var viewContext: NSManagedObjectContext { persistence.container.viewContext }
    var player: Player? { try? viewContext.existingObject(with: playerID) as? Player }

    func personID(for side: DemoSide) -> NSManagedObjectID { side == .player ? playerID : staffID }

    /// Builds the league off the main thread.
    static func build(now: Date = Date()) async throws -> DemoLeague {
        let started = Date()
        let persistence = await MainActor.run { () -> PersistenceController in
            let controller = PersistenceController(inMemory: true)
            controller.container.viewContext.name = DemoMode.contextName
            return controller
        }
        if let error = persistence.loadError { throw error }

        let context = persistence.container.newBackgroundContext()
        context.name = DemoMode.contextName
        let built = try await context.perform {
            try DemoLeagueBuilder(context: context, now: now).build()
        }
        return DemoLeague(persistence: persistence,
                          store: DemoGameNightStore(context: persistence.container.viewContext),
                          playerID: built.playerID, staffID: built.staffID,
                          tonightID: built.tonightID, openNightID: built.openNightID,
                          checkedInAtStart: built.checkedIn, matchesAtStart: built.matches,
                          buildDuration: Date().timeIntervalSince(started))
    }
}

/// Plays two seasons of made-up game nights through the app's real rules: `MatchRecorder` scores
/// every game, `SeasonManager` rolls the season over, and the store closes nights and handles
/// RSVPs. Only the box scores and who turned up are invented. Runs on its context's queue.
final class DemoLeagueBuilder {

    struct Result {
        let playerID: NSManagedObjectID
        let staffID: NSManagedObjectID
        let tonightID: UUID
        let openNightID: UUID
        let checkedIn: Int
        let matches: Int
    }

    private typealias Script = DemoLeagueData

    private let context: NSManagedObjectContext
    private let store: DemoGameNightStore
    private let now: Date
    private var random = DemoRandom(seed: DemoLeagueData.seed)
    private var players: [String: Player] = [:]
    private var members: [String: DemoLeagueData.Member] = [:]
    private var staff: Player!
    private var matchCount = 0

    init(context: NSManagedObjectContext, now: Date) {
        self.context = context
        self.now = now
        store = DemoGameNightStore(context: context)
    }

    func build() throws -> Result {
        try store.saveVenue(Script.fieldhouse)
        try store.saveVenue(Script.recCenter)
        addPeople()

        for (index, plan) in Script.seasons.enumerated() {
            let start = day(plan.startDay)
            if index == 0 {
                SeasonManager.ensureActiveSeason(in: context, now: start)
                recordStartingRanks(on: start)
            } else {
                try SeasonManager.startNewSeason(in: context, now: start)
            }
            try play(plan)
        }

        let tonightID = try addTonight()
        let openNightID = try addUpcomingNights()
        addCoaching()
        try context.save()

        return Result(playerID: players[Script.playerUsername]!.objectID, staffID: staff.objectID,
                      tonightID: tonightID, openNightID: openNightID,
                      checkedIn: Script.tonightCheckedIn.count, matches: matchCount)
    }

    // MARK: People

    private func addPeople() {
        for member in Script.members {
            let player = addPerson(member.username, membership: AppConstants.competitiveMembership)
            player.rankPoints = member.startRP ?? 0
            player.placementGamesRemaining = member.startRP == nil ? CompetitiveRules.placementGames : 0
            player.lastRank = RankSystem.rankName(for: player.rankPoints)
            players[member.username] = player
            members[member.username] = member
        }
        for username in Script.casualMembers { addPerson(username, membership: AppConstants.casualMembership) }
        staff = addPerson(Script.staffUsername, membership: AppConstants.casualMembership,
                          role: AppConstants.employeeRole)
    }

    /// No password is set, so nobody can log in as a demo person.
    @discardableResult
    private func addPerson(_ username: String, membership: String, role: String = AppConstants.playerRole) -> Player {
        let joined = day(Script.seasons[0].startDay)
        let player = Player(context: context)
        player.username = username
        player.email = "\(username)@example.com"
        player.role = role
        player.membership = membership
        player.placementGamesRemaining = 0
        player.waiverVersion = Waiver.currentVersion
        player.waiverAcceptedAt = joined
        player.adultConfirmedAt = joined
        return player
    }

    /// Where everyone's Season 1 timeline starts.
    private func recordStartingRanks(on date: Date) {
        let season = SeasonManager.activeSeason(in: context)
        for player in players.values {
            let change = RankChange(context: context)
            change.id = UUID()
            change.date = date
            change.newRank = player.lastRank
            change.season = season
            change.player = player
        }
    }

    // MARK: Past nights

    private func play(_ plan: DemoLeagueData.SeasonPlan) throws {
        let season = SeasonManager.activeSeason(in: context)
        let results = Array(plan.playerResults)
        var playerGames = 0
        var noShows: [String: Int] = [:]

        for (index, offset) in plan.nights.enumerated() {
            let start = day(offset, hour: LeagueSettings.defaultStartHour)
            let venue = index % 2 == 0 ? Script.fieldhouse : Script.recCenter
            let night = try addNight(start: start, venue: venue, capacity: Int16(Script.pastNightCapacity), courts: 2, season: season)

            var signedUp = random.shuffled(Script.members.map(\.username)).filter { name in
                name != Script.playerUsername && random.below(100) < members[name]!.attendance
            }
            if !plan.playerMissed.contains(index) { signedUp.insert(Script.playerUsername, at: 0) }

            // Who showed up: a few no-shows and late arrivals, never the demo player. Two
            // no-shows a season at most, so nobody is sitting out a night.
            var attended: [String] = []
            for (place, name) in signedUp.enumerated() {
                let rsvpTime = start.addingTimeInterval(-3 * 86_400 + Double(place) * 600)
                guard place < Script.pastNightCapacity else {
                    addRSVP(name, to: night, status: .waitlisted, at: rsvpTime)
                    continue
                }
                let rsvp = addRSVP(name, to: night, status: .confirmed, at: rsvpTime)
                let isPlayer = name == Script.playerUsername
                if !isPlayer, noShows[name, default: 0] < 2, random.below(100) < 8 {
                    noShows[name, default: 0] += 1
                    continue
                }
                let isLate = !isPlayer && random.below(100) < 10
                rsvp.checkedInAt = start.addingTimeInterval(isLate ? 9 * 60 : Double(place - 40) * 30)
                attended.append(name)
            }
            let others = Script.members.map(\.username).filter { !signedUp.contains($0) && $0 != Script.playerUsername }
            if signedUp.count < Script.pastNightCapacity, !others.isEmpty, random.below(100) < 60 {
                let name = others[random.below(others.count)]
                let rsvp = addRSVP(name, to: night, status: .confirmed, at: start)
                rsvp.isWalkIn = true
                rsvp.checkedInAt = start
                attended.append(name)
            }

            for (number, lineup) in lineups(from: attended).enumerated() {
                // Two courts at a time, a new pair of games every 25 minutes.
                let date = start.addingTimeInterval(Double(10 + (number / 2) * 25 + number % 2) * 60)
                var playerWins: Bool?
                if lineup.contains(Script.playerUsername) {
                    playerWins = results[playerGames % results.count] == "W"
                    playerGames += 1
                }
                try playGame(lineup, at: date, night: night, playerWins: playerWins)
            }
            // Marks the no-shows and saves.
            try store.closeGameNight(id: night.id!, now: start.addingTimeInterval(LeagueSettings.defaultDuration))
        }
    }

    /// Everyone gets about two 3-on-3 games. Whoever sits out the first round goes first in the second.
    private func lineups(from attended: [String]) -> [[String]] {
        var games: [[String]] = []
        var sittingOut: [String] = []
        for round in 0..<2 {
            let order = round == 0
                ? random.shuffled(attended)
                : sittingOut + random.shuffled(attended.filter { !sittingOut.contains($0) })
            let full = order.count / 6 * 6
            for start in stride(from: 0, to: full, by: 6) { games.append(Array(order[start..<start + 6])) }
            sittingOut = Array(order[full...])
        }
        return games
    }

    // MARK: Games

    /// Splits the lineup into even teams by RP (as the app suggests), decides a winner from how
    /// good the players really are plus luck, invents the box score, and records it.
    private func playGame(_ lineup: [String], at date: Date, night: GameNight, playerWins: Bool? = nil) throws {
        let split = TeamBalancer.suggest(lineup.map {
            TeamBalancer.Player(id: $0, rankPoints: players[$0]!.rankPoints)
        })
        let teamA = split.teamA.map(\.id), teamB = split.teamB.map(\.id)

        let scoreA = strength(teamA) + random.below(50)
        let scoreB = strength(teamB) + random.below(50)
        var winner: Team = scoreA >= scoreB ? .a : .b
        if let playerWins { winner = teamA.contains(Script.playerUsername) == playerWins ? .a : .b }

        var entries: [MatchEntry] = []
        for (team, names) in [(Team.a, teamA), (Team.b, teamB)] {
            for name in names {
                entries.append(MatchEntry(player: players[name]!, team: team,
                                          stats: boxScore(for: members[name]!, won: team == winner)))
            }
        }
        try MatchRecorder.record(entries, winner: winner, date: date, gameNightID: night.id, in: context)
        matchCount += 1
    }

    private func strength(_ names: [String]) -> Int {
        names.reduce(0) { $0 + (members[$1]!.level + Int(members[$1]!.edge)) * 4 }
    }

    private func boxScore(for member: DemoLeagueData.Member, won: Bool) -> StatLine {
        let average = RankSystem.tiers[min(member.level, RankSystem.tiers.count - 1)].averages
        let lean = member.style.lean
        return StatLine(
            points: max(0, average.points + lean.points + member.edge * 2 + random.int(in: -4...4) + (won ? 2 : -1)),
            rebounds: max(0, average.rebounds + lean.rebounds + random.int(in: -2...2)),
            assists: max(0, average.assists + lean.assists + member.edge + random.int(in: -2...2)),
            blocks: max(0, average.blocks + lean.blocks + random.int(in: -1...1)),
            steals: max(0, average.steals + lean.steals + random.int(in: -1...1))
        )
    }

    // MARK: Tonight and upcoming nights

    /// Tonight tipped off 15 to 30 minutes ago and runs long enough to explore: five players
    /// are checked in, four of them have played, and the rest (the demo player included) are
    /// waiting to be checked in.
    private func addTonight() throws -> UUID {
        let quarter: TimeInterval = 15 * 60
        let start = Date(timeIntervalSinceReferenceDate:
            (now.timeIntervalSinceReferenceDate / quarter).rounded(.down) * quarter - quarter)
        let night = try addNight(start: start, venue: Script.fieldhouse, capacity: Script.tonightCapacity, courts: 2,
                                 duration: 3 * 3600, season: SeasonManager.activeSeason(in: context))
        night.notes = "Two courts running. Games to 21."

        // The demo player signed up first, so they're at the top of the roster.
        let names = [Script.playerUsername] + Script.tonightCheckedIn + Script.tonightExpected
        for (place, name) in names.enumerated() {
            let rsvp = addRSVP(name, to: night, status: .confirmed, at: start.addingTimeInterval(-2 * 86_400 + Double(place) * 900))
            if let arrival = Script.tonightCheckedIn.firstIndex(of: name) {
                // The last one in was a few minutes late.
                rsvp.checkedInAt = start.addingTimeInterval(arrival == Script.tonightCheckedIn.count - 1 ? 6 * 60 : Double(arrival - 6) * 180)
            }
        }
        try playGame(Array(Script.tonightCheckedIn.prefix(4)), at: start.addingTimeInterval(12 * 60), night: night)
        try context.save()
        return night.id!
    }

    private func addUpcomingNights() throws -> UUID {
        let others = Script.members.map(\.username).filter { $0 != Script.playerUsername }
        var openNightID = UUID()
        for plan in Script.upcoming {
            let night = try addNight(start: day(plan.day, hour: LeagueSettings.defaultStartHour), venue: plan.venue,
                                     capacity: plan.capacity, courts: plan.courts,
                                     season: SeasonManager.activeSeason(in: context))
            night.notes = plan.notes
            try context.save()
            let id = night.id!
            if plan.day == Script.openNightDay { openNightID = id }

            // RSVPs go through the store, so the full night fills up and starts a waitlist.
            var names = Array(random.shuffled(others).prefix(plan.rsvps))
            if plan.playerIsIn { names[names.count / 2] = Script.playerUsername }
            for (place, name) in names.enumerated() {
                try store.rsvp(nightID: id, username: name, now: now.addingTimeInterval(-86_400 + Double(place) * 600))
            }
            if plan.isCancelled { try store.cancelGameNight(id: id) }
        }
        return openNightID
    }

    // MARK: Helpers

    /// Past nights and tonight can't go through `saveGameNight`, which only accepts new nights
    /// in the future.
    private func addNight(start: Date, venue: VenueRecord, capacity: Int16, courts: Int16,
                          duration: TimeInterval = LeagueSettings.defaultDuration, season: Season?) throws -> GameNight {
        let request: NSFetchRequest<Venue> = Venue.fetchRequest()
        request.predicate = NSPredicate(format: "id == %@", venue.id as CVarArg)
        let night = GameNight(context: context)
        night.id = UUID()
        night.venue = try context.fetch(request).first
        night.season = season
        night.createdBy = staff
        night.startDate = start
        night.endDate = start.addingTimeInterval(duration)
        night.capacity = capacity
        night.courtsInUse = courts
        night.status = GameNightStatus.scheduled.rawValue
        night.notes = ""
        night.updatedAt = start
        return night
    }

    @discardableResult
    private func addRSVP(_ name: String, to night: GameNight, status: RSVPStatus, at date: Date) -> RSVP {
        let rsvp = RSVP(context: context)
        rsvp.id = UUID()
        rsvp.player = players[name]
        rsvp.gameNight = night
        rsvp.status = status.rawValue
        rsvp.createdAt = date
        rsvp.updatedAt = date
        rsvp.isWalkIn = false
        return rsvp
    }

    private func addCoaching() {
        for (index, (title, coach, offset, hour, isBooked)) in Script.coaching.enumerated() {
            let session = CoachingSession(context: context)
            session.title = title
            session.coachName = coach
            session.date = day(offset, hour: hour)
            session.isBooked = isBooked
            if isBooked { session.player = players[Script.members[index].username] }
        }
    }

    /// A day before or after today, in league time.
    private func day(_ offset: Int, hour: Int = 9) -> Date {
        let calendar = LeagueSettings.calendar
        let date = calendar.date(byAdding: .day, value: offset, to: now) ?? now
        return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: date) ?? date
    }
}
