import SwiftUI
import CoreData

struct EditPlayerDetailView: View {
    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.dismiss) var dismiss
    @Environment(\.gameNightStore) private var store

    @ObservedObject var player: Player

    @State private var selectedMembership: String = ""
    @State private var selectedRole: String = ""
    @State private var allowRoleEdit: Bool = false
    @State private var message = ""
    @State private var messageIsError = false

    @State private var gameToEdit: Game?
    @State private var gameToDelete: Game?
    @State private var showRemoveImageConfirmation = false

    @State private var resetCode: String?
    @State private var resetCodeExpires: Date?
    @State private var passwordMessage = ""

    private let memberships = ["Casual", "Competitive", "Deactivated"]
    private let roles = [AppConstants.playerRole, AppConstants.employeeRole]

    private func displayName(forRole role: String) -> String {
        role == AppConstants.employeePendingRole ? "Pending" : role.capitalized
    }

    private var recentGames: [Game] {
        ((player.games as? Set<Game>) ?? [])
            .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
            .prefix(10)
            .map { $0 }
    }

    var body: some View {
        BrandForm {
            Section(header: BrandSectionHeader("Membership")) {
                Picker("Membership", selection: $selectedMembership) {
                    ForEach(memberships, id: \.self) { level in
                        Text(level)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section(header: BrandSectionHeader("Role")) {
                Toggle("Edit Role", isOn: $allowRoleEdit)

                if allowRoleEdit {
                    Picker("Role", selection: $selectedRole) {
                        ForEach(roles, id: \.self) { role in
                            Text(displayName(forRole: role))
                        }
                    }
                    .pickerStyle(.segmented)
                } else {
                    Text("Role: \(displayName(forRole: player.role ?? AppConstants.playerRole))")
                        .foregroundColor(player.role == AppConstants.employeePendingRole ? TOTLColor.warning : TOTLColor.textMuted)
                }
            }

            Section(header: BrandSectionHeader("Profile Image")) {
                if let data = player.profileImage, let uiImage = UIImage(data: data) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFit()
                        .frame(height: 120)
                        .clipShape(Circle())
                        .padding(.bottom)

                    Button {
                        showRemoveImageConfirmation = true
                    } label: {
                        Label("Remove Image", systemImage: "xmark.circle.fill")
                    }
                    .foregroundColor(TOTLColor.negative)
                } else {
                    Text("No profile image.")
                        .foregroundColor(TOTLColor.textMuted)
                }
            }

            Button {
                saveChanges()
            } label: {
                BrandLabel("Save Changes")
            }
            .brandFormAction()

            if !message.isEmpty {
                Label(message, systemImage: messageIsError ? "xmark.circle.fill" : "checkmark.circle.fill")
                    .foregroundColor(messageIsError ? TOTLColor.negative : TOTLColor.positive)
            }

            Section(header: BrandSectionHeader("Recent Games")) {
                if recentGames.isEmpty {
                    Text("No games logged.")
                        .foregroundColor(TOTLColor.textMuted)
                } else {
                    ForEach(recentGames, id: \.self) { game in
                        VStack(alignment: .leading, spacing: 4) {
                            GameSummaryRow(game: game)
                            HStack(spacing: 16) {
                                Button("Edit") {
                                    gameToEdit = game
                                }
                                .foregroundColor(TOTLColor.accent)
                                .frame(minWidth: 44, minHeight: 44, alignment: .leading)

                                Button("Delete", role: .destructive) {
                                    gameToDelete = game
                                }
                                .foregroundColor(TOTLColor.negative)
                                .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                            }
                            .buttonStyle(.borderless)
                            .font(.subheadline.weight(.semibold))
                        }
                        .padding(.vertical, 2)
                    }
                }
            }

            Section(header: BrandSectionHeader("Password Reset"),
                    footer: BrandSectionFooter("Players choose their own passwords. Read the code to them in person; they enter it under \"Forgot password?\" on the login screen. It works once and expires in \(Int(AccountPolicy.resetCodeLifetime / 60)) minutes. Issuing a code also lets a locked-out player back in.")) {
                if let resetCode, let resetCodeExpires {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(resetCode)
                            .font(TOTLFont.display(44)).tracking(4)
                            .foregroundColor(TOTLColor.text)
                            .accessibilityIdentifier("issuedResetCode")
                        Text("Expires at \(resetCodeExpires.formatted(date: .omitted, time: .shortened))")
                            .font(.caption).foregroundColor(TOTLColor.textMuted)
                    }
                }
                if !passwordMessage.isEmpty {
                    Label(passwordMessage, systemImage: "xmark.circle.fill").foregroundColor(TOTLColor.negative)
                }
                Button(resetCode == nil ? "Issue Reset Code" : "Issue a New Code") { issueResetCode() }
                    .disabled(player.deletedAt != nil)
                    .accessibilityIdentifier("issueResetCode")
            }
            .demoHidden() // Demo mode hook
        }
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            selectedMembership = player.membership ?? "None"
            // Pending isn't a pickable option — default the editor to Player so approving
            // requires deliberately selecting Employee, rather than pending silently mapping to it.
            selectedRole = player.role == AppConstants.employeeRole ? AppConstants.employeeRole : AppConstants.playerRole
        }
        .navigationTitle(player.username ?? "Edit Player")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Done") { dismiss() }.brandToolbarButton()
            }
        }
        .sheet(item: $gameToEdit) { game in
            EditGameView(game: game, player: player)
        }
        .confirmationDialog(
            "Remove this profile image?",
            isPresented: $showRemoveImageConfirmation,
            titleVisibility: .visible
        ) {
            Button("Remove Image", role: .destructive) { removeImage() }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            "Remove this player from the game? The rest of the game is re-scored, or the whole game is removed if a team is left empty.",
            isPresented: Binding(get: { gameToDelete != nil }, set: { if !$0 { gameToDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete Game", role: .destructive) {
                if let gameToDelete {
                    deleteGame(gameToDelete)
                }
                gameToDelete = nil
            }
            Button("Cancel", role: .cancel) { gameToDelete = nil }
        }
    }

    private func saveChanges() {
        player.membership = selectedMembership
        let lostRanked = !AppConstants.isRanked(selectedMembership)

        if allowRoleEdit {
            player.role = selectedRole
        }

        do {
            try viewContext.save()
            // Only Competitive members hold spots on game nights.
            if lostRanked, let username = player.username {
                try store.releaseUpcomingRSVPs(username: username, now: Date())
            }
            messageIsError = false
            message = "Changes saved!"
        } catch {
            viewContext.rollback()
            messageIsError = true
            message = "Error saving: \(error.localizedDescription)"
        }
    }

    private func removeImage() {
        player.profileImage = nil
        do {
            try viewContext.save()
            messageIsError = false
            message = "Image removed."
        } catch {
            viewContext.rollback()
            messageIsError = true
            message = "Couldn't remove image: \(error.localizedDescription)"
        }
    }

    /// Removes this player's line from the game. The rest of the game is re-scored, or removed
    /// entirely if a team is left empty (see `MatchRecorder.delete`).
    private func deleteGame(_ game: Game) {
        do {
            try MatchRecorder.delete(game, in: viewContext)
            try viewContext.save()
            messageIsError = false
            message = "Game deleted."
        } catch {
            viewContext.rollback()
            messageIsError = true
            message = "Couldn't delete game: \(error.localizedDescription)"
        }
    }

    private func issueResetCode() {
        do {
            resetCode = try AccountService(context: viewContext).issueResetCode(for: player)
            resetCodeExpires = player.resetCodeExpiresAt
            passwordMessage = ""
        } catch {
            passwordMessage = "Couldn't issue a code: \(error.localizedDescription)"
        }
    }
}
