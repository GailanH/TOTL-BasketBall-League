import SwiftUI
import CoreData
import Combine

/// Demo mode: a sample league anyone can explore from the login screen without an account.
/// It lives entirely in its own in-memory database. The rest of the app only knows about it
/// through the few lines marked `// Demo mode hook`.
enum DemoMode {
    /// True from "Explore the demo league" until Exit.
    private(set) static var isActive = false
    /// The running demo, for the guide's check marks.
    private(set) static weak var session: DemoSession?

    /// Names the demo's Core Data contexts, so a demo object can be recognized anywhere.
    static let contextName = "TOTLDemoLeague"

    static func begin(_ session: DemoSession) {
        self.session = session
        isActive = true
    }

    static func end() {
        isActive = false
        session = nil
    }

    static func owns(_ object: NSManagedObject?) -> Bool {
        object?.managedObjectContext?.name == contextName
    }

    static func owns(_ store: GameNightStore) -> Bool { store is DemoGameNightStore }

    /// Record Game, opened from a roster in the demo: typical stat lines are filled in so the
    /// game can be submitted right away. Outside the demo the drafts come back unchanged.
    static func withSampleStats(_ drafts: [AddGameView.Draft]) -> [AddGameView.Draft] {
        guard isActive else { return drafts }
        Task { @MainActor in session?.mark(.suggestTeams) }
        var random = DemoRandom(seed: UInt64(drafts.count) + 7)
        return drafts.map { draft in
            let rank = RankSystem.rankName(for: draft.player.rankPoints)
            let average = RankSystem.averages(for: rank) ?? StatLine()
            // Team A is preselected as the winner, so it gets the better night.
            let lift: Int64 = draft.team == .a ? 2 : -1
            var filled = draft
            filled.points = String(max(0, average.points + lift + random.int(in: -3...3)))
            filled.rebounds = String(max(0, average.rebounds + random.int(in: -1...2)))
            filled.assists = String(max(0, average.assists + random.int(in: -1...2)))
            filled.blocks = String(max(0, average.blocks + random.int(in: -1...1)))
            filled.steals = String(max(0, average.steals + random.int(in: -1...1)))
            return filled
        }
    }
}

/// The demo's game night store: the normal one, on the demo's database. Its own type so
/// reminders can tell it apart.
final class DemoGameNightStore: CoreDataGameNightStore {}

extension View {
    /// Leaves this out while the demo is running (passwords, account deletion, calendar, ...).
    @ViewBuilder
    func demoHidden() -> some View {
        if !DemoMode.isActive { self }
    }
}

enum DemoSide: String, Hashable {
    case player, staff
    var other: DemoSide { self == .player ? .staff : .player }
}

/// Things the "Try this" card suggests.
enum DemoStep: Hashable {
    case journey, rsvp, leaderboard
    case checkIn, suggestTeams, recordGame, seeLadder
}

/// One visit to the demo: the league, which side is showing, and the guide's progress.
/// Released on exit, which discards the league.
@MainActor
final class DemoSession: ObservableObject, Identifiable {
    @Published private(set) var league: DemoLeague?
    @Published private(set) var errorMessage: String?
    @Published private(set) var side: DemoSide?
    @Published private(set) var done: Set<DemoStep> = []
    @Published var hiddenGuides: Set<DemoSide> = []

    private var isLoading = false
    private var saves: AnyCancellable?

    /// Builds the league in the background. Called while the chooser is on screen, so it's
    /// usually ready by the time someone picks a side.
    func load() async {
        guard league == nil, !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let league = try await DemoLeague.build()
            self.league = league
            saves = NotificationCenter.default
                .publisher(for: .NSManagedObjectContextDidSave, object: league.viewContext)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in
                    Task { @MainActor in self?.checkProgress() }
                }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func show(_ side: DemoSide) { self.side = side }

    /// Takes the league's screens down. The league itself goes with the session.
    func close() {
        saves = nil
        side = nil
    }

    func mark(_ step: DemoStep) {
        if !done.contains(step) { done.insert(step) }
    }

    /// Ticks off the steps that show up in the data.
    private func checkProgress() {
        guard let league, side != nil else { return }
        if let username = league.player?.username,
           let state = try? league.store.myRSVP(nightID: league.openNightID, username: username),
           state != MyRSVPState.none {
            mark(.rsvp)
        }
        if let roster = try? league.store.roster(nightID: league.tonightID),
           roster.checkedIn.count > league.checkedInAtStart {
            mark(.checkIn)
        }
        let matches: NSFetchRequest<Match> = Match.fetchRequest()
        if let count = try? league.viewContext.count(for: matches), count > league.matchesAtStart {
            mark(.recordGame)
        }
    }
}

private struct DemoSessionKey: EnvironmentKey {
    static let defaultValue: DemoSession? = nil
}

extension EnvironmentValues {
    /// Set only inside the demo.
    var demoSession: DemoSession? {
        get { self[DemoSessionKey.self] }
        set { self[DemoSessionKey.self] = newValue }
    }
}
