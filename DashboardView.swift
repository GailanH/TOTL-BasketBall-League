import SwiftUI
import Combine
import CoreData

/// The signed-in app: a tab bar with Home, Nights, Ranks and Profile, plus Staff for staff
/// accounts. Each tab has its own navigation stack; every screen reachable by a
/// `DashboardRoute` is registered once, in `AppDestinations`.
struct DashboardView: View {
    @Environment(\.managedObjectContext) private var viewContext

    let playerID: NSManagedObjectID
    @Binding var loggedInPlayer: Player?

    @State private var player: Player?
    @State private var rankAlert: RankChangeMessage? = nil
    @State private var didLoadPlayer = false
    @State private var selectedTab: AppTab = .home
    @State private var nightsPath: [DashboardRoute] = []
    @ObservedObject private var deepLinks = DeepLinkRouter.shared

    @FetchRequest(
        sortDescriptors: [],
        predicate: NSPredicate(format: "role == %@", AppConstants.employeePendingRole)
    ) private var pendingEmployees: FetchedResults<Player>

    enum AppTab: Hashable { case home, nights, ranks, profile, staff }

    var body: some View {
        Group {
            if let player {
                TabView(selection: $selectedTab) {
                    NavigationStack {
                        HomeView(player: player)
                            .modifier(AppDestinations(player: player, onLogout: { loggedInPlayer = nil }))
                    }
                    .tabItem { Label("Home", systemImage: "house.fill") }
                    .tag(AppTab.home)

                    NavigationStack(path: $nightsPath) {
                        UpcomingGameNightsView(viewer: NightViewer(player))
                            .modifier(AppDestinations(player: player, onLogout: { loggedInPlayer = nil }))
                    }
                    .tabItem { Label("Nights", systemImage: "calendar") }
                    .tag(AppTab.nights)

                    NavigationStack {
                        RanksView(player: player)
                            .modifier(AppDestinations(player: player, onLogout: { loggedInPlayer = nil }))
                    }
                    .tabItem { Label("Ranks", systemImage: "trophy.fill") }
                    .tag(AppTab.ranks)

                    NavigationStack {
                        ProfileView(player: player) { loggedInPlayer = nil }
                            .modifier(AppDestinations(player: player, onLogout: { loggedInPlayer = nil }))
                    }
                    .tabItem { Label("Profile", systemImage: "person.crop.circle") }
                    .tag(AppTab.profile)

                    if AppConstants.isStaff(player.role) {
                        NavigationStack {
                            StaffHubView(pendingCount: pendingEmployees.count)
                                .modifier(AppDestinations(player: player, onLogout: { loggedInPlayer = nil }))
                        }
                        .tabItem { Label("Staff", systemImage: "list.bullet.clipboard") }
                        .badge(pendingEmployees.count)
                        .tag(AppTab.staff)
                    }
                }
                .tint(TOTLColor.accent)
            } else {
                ProgressView("Loading player...")
            }
        }
        .alert(item: $rankAlert) { alert in
            Alert(title: Text("Rank Update"), message: Text(alert.text), dismissButton: .default(Text("OK")))
        }
        .task {
            await MainActor.run { loadPlayerSafely() }
        }
        .onReceive(deepLinks.$pendingNightID.compactMap { $0 }) { nightID in
            // A tapped reminder: open that night on the Nights tab.
            selectedTab = .nights
            nightsPath = [.gameNight(id: nightID)]
            deepLinks.pendingNightID = nil
        }
    }

    private func loadPlayerSafely() {
        guard !didLoadPlayer else { return }
        didLoadPlayer = true

        do {
            let object = try viewContext.existingObject(with: playerID)
            if let casted = object as? Player {
                self.player = casted

                let currentRank = RankSystem.rankName(for: casted.rankPoints)
                if AppConstants.isRanked(casted.membership), casted.lastRank != currentRank {
                    if let oldRank = casted.lastRank {
                        if (RankSystem.index(of: currentRank) ?? -1) > (RankSystem.index(of: oldRank) ?? -1) {
                            rankAlert = RankChangeMessage(text: "Promoted to \(currentRank)!")
                        } else {
                            rankAlert = RankChangeMessage(text: "Demoted to \(currentRank).")
                        }
                    } else {
                        rankAlert = RankChangeMessage(text: "Current Rank: \(currentRank)")
                    }

                    casted.lastRank = currentRank
                    try? viewContext.save()
                }
            }
        } catch {
            #if DEBUG
            print("❌ Failed to fetch player in DashboardView: \(error)")
            #endif
        }
    }
}

// MARK: Home tab

/// Home: who you are, where you stand, your next game nights, and how you've been playing.
struct HomeView: View {
    @Environment(\.managedObjectContext) private var viewContext
    @ObservedObject var player: Player

    private var eyebrow: String {
        let membership = AppConstants.isStaff(player.role)
            ? (player.role ?? "").capitalized
            : player.membership.map { "\($0) member" } ?? "No membership"
        guard let season = SeasonManager.activeSeason(in: viewContext)?.name else { return membership }
        return "\(season) · \(membership)"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                DemoGuideSlot() // Demo mode hook
                VStack(alignment: .leading, spacing: 2) {
                    BrandEyebrow(eyebrow)
                    Text("Welcome, \(player.username ?? "User")!")
                        .font(TOTLFont.heading(36, relativeTo: .largeTitle))
                        .foregroundColor(TOTLColor.text)
                        .minimumScaleFactor(0.7)
                        .accessibilityAddTraits(.isHeader)
                }

                if player.role == AppConstants.employeePendingRole {
                    Label("Your employee account is pending approval from an existing staff member.", systemImage: "clock.fill")
                        .font(.footnote)
                        .foregroundColor(TOTLColor.warning)
                }

                HomeStandingCard(player: player)

                UpcomingGameNightsSection(viewer: NightViewer(player))
                    .padding(.top, 8)

                LastGameCard(player: player)
                    .padding(.top, 8)
                SeasonRecordCard(player: player)

                NavigationLink(value: DashboardRoute.coaching) {
                    BrandLabel("Coaching Sessions", systemImage: "figure.basketball")
                }
                .buttonStyle(.brandSecondary)
            }
            .padding()
        }
        .brandScreen()
        .navigationTitle("Home")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Image("TOTLMark").resizable().scaledToFit().frame(height: 34)
                    .accessibilityLabel("TOTL")
            }
        }
    }
}

// MARK: Ranks tab

/// Ranks: the league leaderboard and, for ranked members, your own journey (rank timeline,
/// season stats, past seasons), one switch apart.
struct RanksView: View {
    @ObservedObject var player: Player
    @State private var section: Section = .leaderboard

    enum Section: Hashable { case leaderboard, myRank }

    var body: some View {
        VStack(spacing: 0) {
            if AppConstants.isRanked(player.membership) {
                Picker("Ranks view", selection: $section) {
                    Text("Leaderboard").tag(Section.leaderboard)
                    Text("My Rank").tag(Section.myRank)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)
                .accessibilityIdentifier("ranksPicker")
            }
            switch section {
            case .leaderboard:
                LeaderboardView(viewer: player, onShowJourney: { withAnimation { section = .myRank } },
                                embeddedInRanks: true)
            case .myRank:
                RankHistoryTimelineView(player: player, embeddedInRanks: true)
            }
        }
        .brandScreen()
        .navigationTitle("Ranks")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: Profile tab

/// Profile: your stats and history, account settings, and log out.
struct ProfileView: View {
    @ObservedObject var player: Player
    let onLogout: () -> Void

    @State private var confirmLogout = false

    var body: some View {
        BrandList {
            Section {
                PlayerHeader(player: player).padding(.vertical, 6)
            }

            Section(header: BrandSectionHeader("My Game")) {
                NavigationLink(value: DashboardRoute.playerOverview) {
                    Label("Player Overview", systemImage: "person.text.rectangle")
                }
                NavigationLink(value: DashboardRoute.rankTimeline(player: player)) {
                    Label("Rank Timeline", systemImage: "chart.line.uptrend.xyaxis")
                }
                NavigationLink(value: DashboardRoute.seasonHistory(player: player)) {
                    Label("Season History", systemImage: "clock.arrow.circlepath")
                }
                NavigationLink(value: DashboardRoute.coaching) {
                    Label("Coaching Sessions", systemImage: "figure.basketball")
                }
            }

            Section(header: BrandSectionHeader("Account")) {
                NavigationLink(value: DashboardRoute.editProfile(playerID: player.objectID)) {
                    Label("Edit Profile", systemImage: "pencil")
                }
                NavigationLink(value: DashboardRoute.notificationSettings) {
                    Label("Notifications", systemImage: "bell.badge")
                }
                .accessibilityIdentifier("notificationSettings")
                .demoHidden() // Demo mode hook
                Button(role: .destructive) {
                    confirmLogout = true
                } label: {
                    Label {
                        Text("Log Out").foregroundColor(TOTLColor.negative)
                    } icon: {
                        Image(systemName: "rectangle.portrait.and.arrow.right").foregroundColor(TOTLColor.negative)
                    }
                }
                .accessibilityIdentifier("logout")
            }
        }
        .labelStyle(BrandRowLabelStyle())
        .navigationTitle("Profile")
        .confirmationDialog("Log out?", isPresented: $confirmLogout, titleVisibility: .visible) {
            Button("Log Out", role: .destructive, action: onLogout)
            Button("Cancel", role: .cancel) {}
        }
    }
}

// MARK: Staff tab

/// Staff tools in one place. Only staff accounts see this tab.
struct StaffHubView: View {
    let pendingCount: Int

    var body: some View {
        BrandList {
            Section(header: BrandSectionHeader("Game Day")) {
                NavigationLink(value: DashboardRoute.addGame) {
                    Label("Record Game", systemImage: "square.and.pencil")
                }
                NavigationLink(value: DashboardRoute.manageGameNights) {
                    Label("Game Nights", systemImage: "calendar.badge.clock")
                }
                NavigationLink(value: DashboardRoute.venues) {
                    Label("Venues", systemImage: "mappin.and.ellipse")
                }
            }
            Section(header: BrandSectionHeader("League")) {
                NavigationLink(value: DashboardRoute.seasons) {
                    Label("Seasons", systemImage: "flag.checkered")
                }
                NavigationLink(value: DashboardRoute.editAccounts) {
                    Label("Edit Player Accounts", systemImage: "person.2")
                }
                if pendingCount > 0 {
                    NavigationLink(value: DashboardRoute.pendingApprovals) {
                        Label {
                            Text("Pending Approvals (\(pendingCount))").foregroundColor(TOTLColor.warning)
                        } icon: {
                            Image(systemName: "clock.fill").foregroundColor(TOTLColor.warning)
                        }
                    }
                }
            }
        }
        .labelStyle(BrandRowLabelStyle())
        .navigationTitle("Staff")
    }
}

// MARK: Destinations

/// Every screen a `DashboardRoute` can open, registered on each tab's navigation stack.
struct AppDestinations: ViewModifier {
    let player: Player
    /// Logs out (used after the account is deleted).
    var onLogout: () -> Void = {}

    func body(content: Content) -> some View {
        content.navigationDestination(for: DashboardRoute.self) { route in
            destination(for: route)
        }
    }

    @ViewBuilder
    private func destination(for route: DashboardRoute) -> some View {
        switch route {
        case .coaching:
            CoachingListView(player: player)
        case .leaderboard:
            LeaderboardView(viewer: player)
        case .seasons:
            SeasonsView()
        case .upcomingGameNights:
            UpcomingGameNightsView(viewer: NightViewer(player))
        case .gameNight(let id):
            GameNightDetailView(nightID: id, viewer: NightViewer(player))
        case .roster(let nightID):
            RosterView(nightID: nightID, staffUsername: player.username)
        case .recordGame(let prefill):
            AddGameView(employee: player, prefill: prefill)
        case .manageGameNights:
            ManageGameNightsView(staffUsername: player.username)
        case .venues:
            VenuesView()
        case .editAccounts:
            EditAccountsView(currentEmployee: player)
        case .pendingApprovals:
            EditAccountsView(currentEmployee: player, filterPendingOnly: true)
        case .overview, .playerOverview:
            PlayerOverviewView(player: player)
        case .addGame:
            AddGameView(employee: player)
        case .editProfile(let playerID):
            EditProfileView(playerID: playerID, onAccountDeleted: onLogout)
        case .rankTimeline(let player):
            RankHistoryTimelineView(player: player)
        case .seasonTimeline(let player, let season):
            RankHistoryTimelineView(player: player, season: season)
        case .seasonHistory(let player):
            SeasonHistoryView(player: player)
        case .pastSeasons:
            PastSeasonsView()
        case .notificationSettings:
            NotificationSettingsView(username: player.username)
        case .seasonStandings(let season):
            SeasonStandingsView(season: season)
        }
    }
}

struct RankChangeMessage: Identifiable {
    let id = UUID()
    let text: String
}
