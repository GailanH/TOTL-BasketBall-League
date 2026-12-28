import SwiftUI
import CoreData

struct EditAccountsView: View {
    @Environment(\.managedObjectContext) private var viewContext

    var currentEmployee: Player
    var filterPendingOnly: Bool = false

    @FetchRequest private var allPlayers: FetchedResults<Player>

    @State private var searchText: String = ""
    @State private var selectedPlayer: Player?

    init(currentEmployee: Player, filterPendingOnly: Bool = false) {
        self.currentEmployee = currentEmployee
        self.filterPendingOnly = filterPendingOnly

        let predicate = filterPendingOnly
            ? NSPredicate(format: "role == %@", AppConstants.employeePendingRole)
            : NSPredicate(format: "NOT (role IN %@) AND deletedAt == nil", AppConstants.staffRoles)

        _allPlayers = FetchRequest(
            sortDescriptors: [SortDescriptor(\Player.username)],
            predicate: predicate,
            animation: .default
        )
    }

    var filteredPlayers: [Player] {
        if searchText.isEmpty {
            return Array(allPlayers)
        } else {
            return allPlayers.filter {
                $0.username?.lowercased().contains(searchText.lowercased()) ?? false
            }
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            TextField("Search by username...", text: $searchText,
                      prompt: Text("Search by username...").foregroundColor(TOTLColor.textMuted))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .brandField()
                .padding(.horizontal)

            #if DEBUG // DebugTools: sample league for testing. Not in release builds.
            if !filterPendingOnly { SampleLeagueButton() }
            #endif

            BrandList {
                if filteredPlayers.isEmpty {
                    Text(filterPendingOnly ? "No one is waiting for approval." : "No players match.")
                        .foregroundColor(TOTLColor.textMuted)
                }
                ForEach(filteredPlayers, id: \.self) { player in
                    Button {
                        selectedPlayer = player
                    } label: {
                        row(player)
                    }
                }
            }
            .sheet(item: $selectedPlayer) { player in
                NavigationStack { EditPlayerDetailView(player: player) }
            }
        }
        .padding(.top, 8)
        .brandScreen()
        .navigationTitle(filterPendingOnly ? "Pending Approvals" : "Edit Player Accounts")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ player: Player) -> some View {
        HStack(spacing: 12) {
            PlayerAvatar(username: player.username, imageData: player.profileImage, size: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(player.username ?? "Unknown")
                    .font(.body.weight(.semibold)).foregroundColor(TOTLColor.text)
                Text("Membership: \(player.membership ?? "None")")
                    .font(.footnote).foregroundColor(TOTLColor.textMuted)
            }
            Spacer(minLength: 4)
            if player.role == AppConstants.employeePendingRole {
                BrandTag(text: "Pending", color: TOTLColor.warning)
            }
        }
    }
}
