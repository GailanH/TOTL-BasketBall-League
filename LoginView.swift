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
                TOTLColor.background.ignoresSafeArea()
                    .onTapGesture { focusedField = nil }

                ScrollView {
                    VStack(spacing: 18) {
                        if showRegistration { registrationForm } else { loginForm }
                    }
                    .padding()
                    .padding(.top, showRegistration ? 8 : 40)
                }
                .scrollDismissesKeyboard(.interactively)
                .brandStatusBarCover()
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
            Image("TOTLLogo")
                .resizable().scaledToFit()
                .frame(maxWidth: 300)
                .accessibilityLabel("TOTL")
                .padding(.bottom, 20)

            TextField("Username", text: $username, prompt: Text.brandPrompt("Username"))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textContentType(.username)
                .focused($focusedField, equals: .loginUsername)
                .submitLabel(.next)
                .onSubmit { focusedField = .loginPassword }
                .brandField()

            PasswordField(
                title: "Password", text: $password,
                focusedField: $focusedField, fieldID: .loginPassword,
                submitLabel: .done, onSubmit: { focusedField = nil; login() }
            )
            .brandField()

            if let notice {
                Label(notice, systemImage: "checkmark.circle.fill").foregroundColor(TOTLColor.positive).font(.subheadline)
            }
            if let error = loginError {
                Text(error).foregroundColor(TOTLColor.negative).multilineTextAlignment(.center)
                    .accessibilityIdentifier("loginError")
            }

            Button { login() } label: { BrandLabel("Login") }
                .buttonStyle(.brandPrimary)

            Button("Forgot password?") { showReset = true }
                .font(.subheadline)
                .foregroundColor(TOTLColor.accent)
                .frame(minHeight: 44)
                .accessibilityIdentifier("forgotPassword")

            Button {
                showRegistration = true
                username = ""; password = ""; loginError = nil; notice = nil
            } label: {
                BrandLabel("Create Account")
            }
            .buttonStyle(.brandSecondary)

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
            VStack(alignment: .leading, spacing: 8) {
                Image("TOTLMark").resizable().scaledToFit().frame(height: 48).accessibilityLabel("TOTL")
                BrandHeading("Create Account", size: 34)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            TextField("Username", text: $form.username, prompt: Text.brandPrompt("Username"))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textContentType(.username)
                .focused($focusedField, equals: .regUsername)
                .submitLabel(.next)
                .onSubmit { focusedField = .regEmail }
                .brandField()

            TextField("Email", text: $form.email, prompt: Text.brandPrompt("Email"))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.emailAddress)
                .textContentType(.emailAddress)
                .focused($focusedField, equals: .regEmail)
                .submitLabel(.next)
                .onSubmit { focusedField = .regPassword }
                .brandField()

            PasswordField(
                title: "Password", text: $form.password,
                focusedField: $focusedField, fieldID: .regPassword,
                submitLabel: .next, onSubmit: { focusedField = .regConfirmPassword }
            )
            .brandField()

            PasswordField(
                title: "Confirm Password", text: $form.confirmPassword,
                focusedField: $focusedField, fieldID: .regConfirmPassword,
                submitLabel: .done, onSubmit: { focusedField = nil }
            )
            .brandField()

            Text(AccountValidation.passwordRule)
                .font(.footnote).foregroundColor(TOTLColor.textMuted)
                .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: 4) {
                BrandEyebrow("Membership")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Picker("Membership", selection: $membershipChoice) {
                    ForEach(membershipOptions, id: \.self) { Text($0) }
                }
                .pickerStyle(.menu)
                .tint(TOTLColor.text)
                .padding(.leading, -12)  // the menu's own inset
                .brandField()
            }

            Text("Payment isn't collected yet; membership billing is coming later. \"No membership\" still gets you an account with minimal access.")
                .font(.footnote).foregroundColor(TOTLColor.textMuted)
                .frame(maxWidth: .infinity, alignment: .leading)

            Toggle("Register as Employee", isOn: $form.wantsStaffAccess)
                .tint(TOTLColor.positive)
            if form.wantsStaffAccess {
                Text("Employee accounts need approval from an existing staff member before staff features unlock.")
                    .font(.footnote).foregroundColor(TOTLColor.textMuted)
            }

            WaiverAcceptanceSection(acceptedWaiver: $form.acceptedWaiver,
                                    confirmedAdult: $form.confirmedAdult,
                                    showFullText: $showWaiver)

            if let error = registrationError {
                Text(error).foregroundColor(TOTLColor.negative).multilineTextAlignment(.center)
                    .accessibilityIdentifier("registrationError")
            }

            HStack(spacing: 16) {
                Button {
                    showRegistration = false
                    form = AccountService.Registration()
                    membershipChoice = Self.noMembershipOption
                    registrationError = nil
                } label: {
                    BrandLabel("Back")
                }
                .buttonStyle(.brandSecondary)

                Button { register() } label: { BrandLabel("Register") }
                    .buttonStyle(.brandPrimary)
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
            Text(Waiver.title).font(TOTLFont.heading(22)).foregroundColor(TOTLColor.text)
            ForEach(Waiver.summary, id: \.self) { point in
                HStack(alignment: .top, spacing: 8) {
                    Text("•").accessibilityHidden(true)
                    Text(point).font(.subheadline)
                }
            }
            Button("Read the full waiver") { showFullText = true }
                .font(.subheadline.weight(.semibold))
                .foregroundColor(TOTLColor.accent)
                .frame(minHeight: 44)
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
                    .foregroundColor(isOn ? TOTLColor.positive : TOTLColor.textMuted)
                Text(label).font(.subheadline).foregroundColor(TOTLColor.text)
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
                    .font(.footnote).foregroundColor(TOTLColor.textMuted)
                    .padding(.horizontal)
            }
            .brandScreen()
            .navigationTitle("Player Waiver")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.brandToolbarButton() }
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
                VStack(alignment: .leading, spacing: 18) {
                    Image("TOTLMark").resizable().scaledToFit().frame(height: 48).accessibilityLabel("TOTL")
                    VStack(alignment: .leading, spacing: 6) {
                        BrandHeading(player.waiverVersion == nil ? "One more step" : "The waiver has been updated", size: 34)
                        Text("Before you play, read and accept the player waiver.")
                            .foregroundColor(TOTLColor.textMuted)
                    }
                    WaiverAcceptanceSection(acceptedWaiver: $acceptedWaiver, confirmedAdult: $confirmedAdult,
                                            showFullText: $showFullText)
                    if let error { Text(error).foregroundColor(TOTLColor.negative) }
                    Button { accept() } label: { BrandLabel("Accept and Continue") }
                        .buttonStyle(.brandPrimary)
                        .accessibilityIdentifier("acceptWaiverContinue")
                    Button(action: onLogout) { BrandLabel("Log Out") }
                        .buttonStyle(.brandSecondary)
                }
                .padding()
            }
            .brandScreen()
            .brandStatusBarCover()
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
            BrandForm {
                Section(footer: BrandSectionFooter("Ask a staff member at the gym for a reset code. Codes last \(Int(AccountPolicy.resetCodeLifetime / 60)) minutes.")) {
                    TextField("Username", text: $username, prompt: Text.brandPrompt("Username"))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Reset code", text: $code, prompt: Text.brandPrompt("Reset code"))
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                        .accessibilityIdentifier("resetCode")
                }
                Section(footer: BrandSectionFooter(AccountValidation.passwordRule)) {
                    PasswordField(title: "New password", text: $newPassword, focusedField: $focused, fieldID: .new,
                                  submitLabel: .next, onSubmit: { focused = .confirm })
                    PasswordField(title: "Confirm new password", text: $confirm, focusedField: $focused, fieldID: .confirm,
                                  submitLabel: .done, onSubmit: { focused = nil })
                }
                if let error {
                    Text(error).foregroundColor(TOTLColor.negative)
                }
                Button { reset() } label: { BrandLabel("Set New Password") }
                    .brandFormAction()
                    .disabled(username.isEmpty || code.isEmpty || newPassword.isEmpty)
            }
            .navigationTitle("Reset Password")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.brandToolbarButton() }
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
