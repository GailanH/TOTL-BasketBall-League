import SwiftUI
import CoreData
import PhotosUI

struct EditProfileView: View {
    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.gameNightStore) private var store
    let playerID: NSManagedObjectID
    /// Called after the account is deleted, to log out.
    var onAccountDeleted: () -> Void = {}

    @State private var currentPassword = ""
    @State private var newPassword = ""
    @State private var confirmPassword = ""
    @State private var passwordMessage: String?
    @State private var passwordMessageIsError = false
    @State private var showDeleteConfirm = false
    @State private var deletePassword = ""
    @State private var deleteError: String?

    enum PasswordFieldID: Hashable { case current, new, confirm, delete }
    @FocusState private var focusedPassword: PasswordFieldID?

    @State private var username: String = ""
    @State private var email: String = ""
    @State private var membership: String = ""
    @State private var role: String = ""
    @State private var profileImageData: Data? = nil
    @State private var saveMessage: String?
    @State private var saveMessageIsError = false

    @State private var showImagePicker = false
    @State private var errorLoadingPlayer = false

    private static let membershipOptions = ["Casual", "Competitive"]

    var body: some View {
        BrandForm {
            Section(header: BrandSectionHeader("Profile Picture")) {
                PlayerAvatar(username: username, imageData: profileImageData, size: 96)
                    .listRowSeparator(.hidden)
                    .padding(.vertical, 6)

                Button("Change Profile Picture") {
                    showImagePicker = true
                }
            }

            Section(header: BrandSectionHeader("Edit Info")) {
                TextField("Username", text: $username, prompt: Text.brandPrompt("Username"))
                TextField("Email", text: $email, prompt: Text.brandPrompt("Email"))

                if AppConstants.isStaff(role.lowercased()) {
                    Picker("Membership", selection: $membership) {
                        ForEach(Self.membershipOptions, id: \.self) { option in
                            Text(option)
                        }
                    }
                    .pickerStyle(.segmented)
                }
            }

            if let saveMessage = saveMessage {
                Label(saveMessage, systemImage: saveMessageIsError ? "xmark.circle.fill" : "checkmark.circle.fill")
                    .foregroundColor(saveMessageIsError ? TOTLColor.negative : TOTLColor.positive)
            }

            Button {
                saveChanges()
            } label: {
                BrandLabel("Save Changes")
            }
            .brandFormAction()
            .disabled(username.isEmpty || email.isEmpty)

            Section(header: BrandSectionHeader("Change Password"), footer: BrandSectionFooter(AccountValidation.passwordRule)) {
                PasswordField(title: "Current password", text: $currentPassword, focusedField: $focusedPassword,
                              fieldID: .current, submitLabel: .next, onSubmit: { focusedPassword = .new })
                PasswordField(title: "New password", text: $newPassword, focusedField: $focusedPassword,
                              fieldID: .new, submitLabel: .next, onSubmit: { focusedPassword = .confirm })
                PasswordField(title: "Confirm new password", text: $confirmPassword, focusedField: $focusedPassword,
                              fieldID: .confirm, submitLabel: .done, onSubmit: { changePassword() })
                if let passwordMessage {
                    Label(passwordMessage, systemImage: passwordMessageIsError ? "xmark.circle.fill" : "checkmark.circle.fill")
                        .foregroundColor(passwordMessageIsError ? TOTLColor.negative : TOTLColor.positive)
                }
                Button("Change Password") { changePassword() }
                    .disabled(currentPassword.isEmpty || newPassword.isEmpty)
            }
            .demoHidden() // Demo mode hook

            Section(footer: BrandSectionFooter("Deleting erases your name, email, photo and password, cancels your upcoming RSVPs and logs you out. Past games stay in other players' records under an anonymous name. This can't be undone.")) {
                Button("Delete Account", role: .destructive) {
                    deletePassword = ""
                    deleteError = nil
                    showDeleteConfirm = true
                }
                .foregroundColor(TOTLColor.negative)
                .accessibilityIdentifier("deleteAccount")
            }
            .demoHidden() // Demo mode hook
        }
        .sheet(isPresented: $showDeleteConfirm) { deleteSheet }
        .navigationTitle("Edit Profile")
        .onAppear {
            loadPlayerData()
        }
        .onDisappear {
            saveMessage = nil
        }
        .sheet(isPresented: $showImagePicker) {
            ImagePicker(imageData: $profileImageData)
        }
    }

    private func loadPlayerData() {
        do {
            let object = try viewContext.existingObject(with: playerID)
            guard let player = object as? Player else {
                errorLoadingPlayer = true
                return
            }

            self.username = player.username ?? ""
            self.email = player.email ?? ""
            self.membership = Self.membershipOptions.contains(player.membership ?? "")
                ? (player.membership ?? Self.membershipOptions[0])
                : Self.membershipOptions[0]
            self.role = player.role ?? ""
            self.profileImageData = player.profileImage

        } catch {
            #if DEBUG
            print("❌ Failed to load Player for editing: \(error)")
            #endif
            errorLoadingPlayer = true
        }
    }

    private func currentPlayer() -> Player? {
        try? viewContext.existingObject(with: playerID) as? Player
    }

    private func saveChanges() {
        guard let player = currentPlayer() else { return }
        do {
            try AccountService(context: viewContext).updateProfile(of: player, username: username, email: email,
                                                                    profileImage: profileImageData)
            if AppConstants.isStaff(role.lowercased()) {
                player.membership = membership
                try viewContext.save()
                if !AppConstants.isRanked(membership), let username = player.username {
                    try store.releaseUpcomingRSVPs(username: username, now: Date())
                }
            }
            saveMessageIsError = false
            saveMessage = "Saved"
        } catch {
            viewContext.rollback()
            saveMessageIsError = true
            saveMessage = error.localizedDescription
        }
    }

    private func changePassword() {
        guard let player = currentPlayer() else { return }
        do {
            try AccountService(context: viewContext).changePassword(for: player, current: currentPassword,
                                                                     new: newPassword, confirm: confirmPassword)
            passwordMessageIsError = false
            passwordMessage = "Password changed"
            currentPassword = ""; newPassword = ""; confirmPassword = ""
        } catch {
            passwordMessageIsError = true
            passwordMessage = error.localizedDescription
        }
    }

    private var deleteSheet: some View {
        NavigationStack {
            BrandForm {
                Section(footer: BrandSectionFooter("Enter your password to confirm. This can't be undone.")) {
                    PasswordField(title: "Password", text: $deletePassword, focusedField: $focusedPassword,
                                  fieldID: .delete, submitLabel: .done, onSubmit: {})
                }
                if let deleteError { Text(deleteError).foregroundColor(TOTLColor.negative) }
                Button("Delete My Account", role: .destructive) { deleteAccount() }
                    .foregroundColor(TOTLColor.negative)
                    .disabled(deletePassword.isEmpty)
                    .accessibilityIdentifier("confirmDeleteAccount")
            }
            .navigationTitle("Delete Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { showDeleteConfirm = false }.brandToolbarButton() }
            }
        }
    }

    private func deleteAccount() {
        guard let player = currentPlayer() else { return }
        do {
            try AccountService(context: viewContext).deleteAccount(player, password: deletePassword, store: store)
            showDeleteConfirm = false
            onAccountDeleted()
        } catch {
            deleteError = error.localizedDescription
        }
    }
}
