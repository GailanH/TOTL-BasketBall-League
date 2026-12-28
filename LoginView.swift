import SwiftUI
import CoreData

struct LoginView: View {
    @Environment(\.managedObjectContext) private var viewContext

    @State private var username = ""
    @State private var password = ""
    @State private var showRegistration = false
    @State private var showReset = false
    @State private var form = AccountService.Registration()
    @State private var membershipChoice = LoginView.noMembershipOption
    @State private var showWaiver = false
    @Binding var loggedInPlayer: Player?

    @State private var loginError: String?
    @State private var registrationError: String?
    @State private var notice: String?

    private static let noMembershipOption = "No membership at this time"
    private let membershipOptions = [AppConstants.casualMembership, AppConstants.competitiveMembership, LoginView.noMembershipOption]

    enum Field: Hashable {
        case loginUsername, loginPassword
        case regUsername, regEmail, regPassword, regConfirmPassword
    }
    @FocusState private var focusedField: Field?

    private var service: AccountService { AccountService(context: viewContext) }

    var body: some View {
        NavigationStack {
            ZStack {
                Color("AppBackground").ignoresSafeArea()
                    .onTapGesture { focusedField = nil }

                ScrollView {
                    VStack(spacing: 18) {
                        if showRegistration { registrationForm } else { loginForm }
                    }
                    .padding()
                    .padding(.top, 40)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .sheet(isPresented: $showWaiver) { WaiverTextSheet() }
            .sheet(isPresented: $showReset) {
                ResetPasswordView(initialUsername: username) { message in
                    notice = message
                    loginError = nil
                }
            }
        }
    }

    // MARK: Login

    private var loginForm: some View {
        VStack(spacing: 18) {
            Text("TOTL").font(.largeTitle).bold()
            Text("Login").font(.title2).bold()

            TextField("Username", text: $username)
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textContentType(.username)
                .focused($focusedField, equals: .loginUsername)
                .submitLabel(.next)
                .onSubmit { focusedField = .loginPassword }

            PasswordField(
                title: "Password", text: $password,
                focusedField: $focusedField, fieldID: .loginPassword,
                submitLabel: .done, onSubmit: { focusedField = nil; login() }
            )
            .textFieldStyle(.roundedBorder)

            if let notice {
                Label(notice, systemImage: "checkmark.circle.fill").foregroundColor(.green).font(.subheadline)
            }
            if let error = loginError {
                Text(error).foregroundColor(.red).multilineTextAlignment(.center)
                    .accessibilityIdentifier("loginError")
            }

            Button("Login") { login() }
                .buttonStyle(.borderedProminent)

            Button("Forgot password?") { showReset = true }
                .font(.subheadline)
                .accessibilityIdentifier("forgotPassword")

            Button("Create Account") {
                showRegistration = true
                username = ""; password = ""; loginError = nil; notice = nil
            }

            DemoEntryButton() // Demo mode hook
        }
    }

    private func login() {
        loginError = nil
        notice = nil
        do {
            loggedInPlayer = try service.login(username: username, password: password)
        } catch {
            loginError = error.localizedDescription
        }
    }

    // MARK: Sign-up

    private var registrationForm: some View {
        VStack(spacing: 16) {
            Text("Create Account").font(.title2).bold()

            TextField("Username", text: $form.username)
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textContentType(.username)
                .focused($focusedField, equals: .regUsername)
                .submitLabel(.next)
                .onSubmit { focusedField = .regEmail }

            TextField("Email", text: $form.email)
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.emailAddress)
                .textContentType(.emailAddress)
                .focused($focusedField, equals: .regEmail)
                .submitLabel(.next)
                .onSubmit { focusedField = .regPassword }

            PasswordField(
                title: "Password", text: $form.password,
                focusedField: $focusedField, fieldID: .regPassword,
                submitLabel: .next, onSubmit: { focusedField = .regConfirmPassword }
            )
            .textFieldStyle(.roundedBorder)

            PasswordField(
                title: "Confirm Password", text: $form.confirmPassword,
                focusedField: $focusedField, fieldID: .regConfirmPassword,
                submitLabel: .done, onSubmit: { focusedField = nil }
            )
            .textFieldStyle(.roundedBorder)

            Text(AccountValidation.passwordRule)
                .font(.caption).foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: 4) {
                Text("Membership")
                    .font(.caption).foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Picker("Membership", selection: $membershipChoice) {
                    ForEach(membershipOptions, id: \.self) { Text($0) }
                }
                .pickerStyle(.menu)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Text("Payment isn't collected yet; membership billing is coming later. \"No membership\" still gets you an account with minimal access.")
                .font(.footnote).foregroundColor(.secondary)
                .multilineTextAlignment(.center)

            Toggle("Register as Employee", isOn: $form.wantsStaffAccess)
            if form.wantsStaffAccess {
                Text("Employee accounts need approval from an existing staff member before staff features unlock.")
                    .font(.footnote).foregroundColor(.secondary)
            }

            WaiverAcceptanceSection(acceptedWaiver: $form.acceptedWaiver,
                                    confirmedAdult: $form.confirmedAdult,
                                    showFullText: $showWaiver)

            if let error = registrationError {
                Text(error).foregroundColor(.red).multilineTextAlignment(.center)
                    .accessibilityIdentifier("registrationError")
            }

            HStack(spacing: 16) {
                Button("Back") {
                    showRegistration = false
                    form = AccountService.Registration()
                    membershipChoice = Self.noMembershipOption
                    registrationError = nil
                }
                .foregroundColor(.secondary)

                Button("Register") { register() }
                    .buttonStyle(.borderedProminent)
            }
        }
    }

    private func register() {
        registrationError = nil
        var submission = form
        submission.membership = membershipChoice == Self.noMembershipOption ? nil : membershipChoice
        do {
            loggedInPlayer = try service.register(submission)
        } catch {
            viewContext.rollback()
            registrationError = error.localizedDescription
        }
    }
}

/// The waiver's key points with the two required checkboxes. Used at sign-up and when an
/// existing member is asked to accept a new version.
struct WaiverAcceptanceSection: View {
    @Binding var acceptedWaiver: Bool
    @Binding var confirmedAdult: Bool
    @Binding var showFullText: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(Waiver.title).font(.headline)
            ForEach(Waiver.summary, id: \.self) { point in
                HStack(alignment: .top, spacing: 8) {
                    Text("•")
                    Text(point).font(.subheadline)
                }
            }
            Button("Read the full waiver") { showFullText = true }
                .font(.subheadline)
                .accessibilityIdentifier("readWaiver")

            CheckboxRow(isOn: $confirmedAdult, label: "I'm at least \(Waiver.minimumAge) years old.")
                .accessibilityIdentifier("confirmAdult")
            CheckboxRow(isOn: $acceptedWaiver, label: "I have read and agree to the TOTL Player Waiver.")
                .accessibilityIdentifier("acceptWaiver")
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }
}

/// A checkbox that starts unchecked, as consent should.
struct CheckboxRow: View {
    @Binding var isOn: Bool
    let label: String

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: isOn ? "checkmark.square.fill" : "square")
                    .font(.title3)
                    .foregroundColor(isOn ? .orange : .secondary)
                Text(label).font(.subheadline).foregroundColor(.primary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(isOn ? "checked" : "unchecked")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct WaiverTextSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(Waiver.fullText)
                    .font(.body)
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("Version \(Waiver.currentVersion)")
                    .font(.caption).foregroundColor(.secondary)
                    .padding(.horizontal)
            }
            .navigationTitle("Player Waiver")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}

/// Shown after login when the member hasn't accepted the current waiver version.
struct WaiverGateView: View {
    @Environment(\.managedObjectContext) private var viewContext
    @ObservedObject var player: Player
    let onAccepted: () -> Void
    let onLogout: () -> Void

    @State private var acceptedWaiver = false
    @State private var confirmedAdult = false
    @State private var showFullText = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    Text(player.waiverVersion == nil ? "One more step" : "The waiver has been updated")
                        .font(.title2).bold()
                    Text("Before you play, please read and accept the player waiver.")
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                    WaiverAcceptanceSection(acceptedWaiver: $acceptedWaiver, confirmedAdult: $confirmedAdult,
                                            showFullText: $showFullText)
                    if let error { Text(error).foregroundColor(.red) }
                    Button("Accept and Continue") { accept() }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("acceptWaiverContinue")
                    Button("Log Out", role: .destructive, action: onLogout)
                }
                .padding()
            }
            .background(Color("AppBackground").ignoresSafeArea())
            .sheet(isPresented: $showFullText) { WaiverTextSheet() }
        }
    }

    private func accept() {
        guard acceptedWaiver else { error = AccountError.waiverNotAccepted.localizedDescription; return }
        do {
            try AccountService(context: viewContext).acceptWaiver(for: player, confirmedAdult: confirmedAdult)
            onAccepted()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Forgot password: staff read out a one-time code; the player chooses a new password.
struct ResetPasswordView: View {
    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.dismiss) private var dismiss

    let initialUsername: String
    let onDone: (String) -> Void

    @State private var username = ""
    @State private var code = ""
    @State private var newPassword = ""
    @State private var confirm = ""
    @State private var error: String?

    enum Field: Hashable { case new, confirm }
    @FocusState private var focused: Field?

    var body: some View {
        NavigationStack {
            Form {
                Section(footer: Text("Ask a staff member at the gym for a reset code. Codes last \(Int(AccountPolicy.resetCodeLifetime / 60)) minutes.")) {
                    TextField("Username", text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Reset code", text: $code)
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                        .accessibilityIdentifier("resetCode")
                }
                Section(footer: Text(AccountValidation.passwordRule)) {
                    PasswordField(title: "New password", text: $newPassword, focusedField: $focused, fieldID: .new,
                                  submitLabel: .next, onSubmit: { focused = .confirm })
                    PasswordField(title: "Confirm new password", text: $confirm, focusedField: $focused, fieldID: .confirm,
                                  submitLabel: .done, onSubmit: { focused = nil })
                }
                if let error {
                    Text(error).foregroundColor(.red)
                }
                Button("Set New Password") { reset() }
                    .disabled(username.isEmpty || code.isEmpty || newPassword.isEmpty)
            }
            .navigationTitle("Reset Password")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .onAppear { if username.isEmpty { username = initialUsername } }
        }
    }

    private func reset() {
        do {
            try AccountService(context: viewContext).resetPassword(username: username, code: code,
                                                                     new: newPassword, confirm: confirm)
            onDone("Password updated. Log in with your new password.")
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
