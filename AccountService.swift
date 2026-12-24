import Foundation
import CoreData

/// Account security settings, in one place.
enum AccountPolicy {
    /// Wrong passwords in a row before the account locks for `lockoutDuration`.
    static let maxFailedLogins = 5
    static let lockoutDuration: TimeInterval = 15 * 60
    /// Staff-issued password reset codes.
    static let resetCodeLength = 6
    static let resetCodeLifetime: TimeInterval = 30 * 60
    static let maxResetCodeAttempts = 5
}

enum AccountError: LocalizedError, Equatable {
    case missingFields
    case invalidUsername
    case invalidEmail
    case weakPassword
    case passwordsDontMatch
    case usernameTaken
    case emailTaken
    case waiverNotAccepted
    case ageNotConfirmed
    case invalidCredentials
    case locked(until: Date)
    case wrongCurrentPassword
    case noResetCode
    case resetCodeExpired
    case wrongResetCode
    case accountDeleted

    var errorDescription: String? {
        switch self {
        case .missingFields: return "Fill in every field."
        case .invalidUsername: return AccountValidation.usernameRule
        case .invalidEmail: return "Enter a valid email address."
        case .weakPassword: return AccountValidation.passwordRule
        case .passwordsDontMatch: return "Passwords don't match."
        case .usernameTaken: return "That username is taken."
        case .emailTaken: return "An account already uses that email."
        case .waiverNotAccepted: return "Read and accept the player waiver to continue."
        case .ageNotConfirmed: return "You must be at least \(Waiver.minimumAge) to play in TOTL."
        case .invalidCredentials: return "Invalid username or password."
        case .locked(let until):
            let minutes = max(1, Int(ceil(until.timeIntervalSinceNow / 60)))
            return "Too many wrong passwords. Try again in \(minutes) minute\(minutes == 1 ? "" : "s"), or ask staff for a reset code."
        case .wrongCurrentPassword: return "Your current password is wrong."
        case .noResetCode: return "There's no reset code for that account. Ask staff to issue one."
        case .resetCodeExpired: return "That reset code has expired. Ask staff for a new one."
        case .wrongResetCode: return "That reset code isn't right."
        case .accountDeleted: return "This account was deleted."
        }
    }
}

/// Every account change goes through here: sign-up, login, passwords, reset codes, the waiver,
/// profile edits and deletion. The rules live in one place and are unit-tested; the screens only
/// collect input and show errors.
struct AccountService {
    let context: NSManagedObjectContext

    // MARK: Sign-up

    struct Registration {
        var username = ""
        var email = ""
        var password = ""
        var confirmPassword = ""
        /// nil = no membership yet.
        var membership: String? = nil
        var wantsStaffAccess = false
        var acceptedWaiver = false
        var confirmedAdult = false
    }

    @discardableResult
    func register(_ form: Registration, now: Date = Date()) throws -> Player {
        let username = form.username.trimmingCharacters(in: .whitespacesAndNewlines)
        let email = form.email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !username.isEmpty, !email.isEmpty, !form.password.isEmpty, !form.confirmPassword.isEmpty
        else { throw AccountError.missingFields }
        guard AccountValidation.isValidUsername(username) else { throw AccountError.invalidUsername }
        guard AccountValidation.isValidEmail(email) else { throw AccountError.invalidEmail }
        guard AccountValidation.isValidPassword(form.password) else { throw AccountError.weakPassword }
        guard form.password == form.confirmPassword else { throw AccountError.passwordsDontMatch }
        guard form.confirmedAdult else { throw AccountError.ageNotConfirmed }
        guard form.acceptedWaiver else { throw AccountError.waiverNotAccepted }
        try ensureAvailable(username: username, email: email, except: nil)

        let isFirstAccount = ((try? context.count(for: Player.fetchRequest())) ?? 0) == 0
        let player = Player(context: context)
        player.username = username
        player.email = email
        setPassword(form.password, on: player)
        // The first account on a new install runs the league. Everyone else starts as a player;
        // a staff request waits for approval unless no staff exist yet.
        if isFirstAccount {
            player.role = AppConstants.administratorRole
        } else if form.wantsStaffAccess {
            player.role = hasStaff() ? AppConstants.employeePendingRole : AppConstants.employeeRole
        } else {
            player.role = AppConstants.playerRole
        }
        player.membership = form.membership
        player.rankPoints = 0
        player.waiverVersion = Waiver.currentVersion
        player.waiverAcceptedAt = now
        player.adultConfirmedAt = now

        let startingRank = RankSystem.rankName(for: 0)
        player.lastRank = startingRank
        let change = RankChange(context: context)
        change.id = UUID()
        change.date = now
        change.newRank = startingRank
        change.player = player

        try save()
        return player
    }

    // MARK: Login

    func login(username: String, password: String, now: Date = Date()) throws -> Player {
        let name = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !password.isEmpty else { throw AccountError.missingFields }
        guard let player = try fetch(username: name), player.deletedAt == nil else {
            throw AccountError.invalidCredentials
        }
        if let until = player.lockedUntil, until > now { throw AccountError.locked(until: until) }

        guard let hash = player.password, let salt = player.passwordSalt,
              PasswordHasher.verify(password: password, salt: salt, hash: hash) else {
            player.failedLoginAttempts += 1
            if Int(player.failedLoginAttempts) >= AccountPolicy.maxFailedLogins {
                let until = now.addingTimeInterval(AccountPolicy.lockoutDuration)
                player.lockedUntil = until
                player.failedLoginAttempts = 0
                try save()
                throw AccountError.locked(until: until)
            }
            try save()
            throw AccountError.invalidCredentials
        }

        player.failedLoginAttempts = 0
        player.lockedUntil = nil
        if PasswordHasher.needsRehash(hash) { setPassword(password, on: player) }
        try save()
        return player
    }

    // MARK: Passwords

    func changePassword(for player: Player, current: String, new: String, confirm: String) throws {
        guard let hash = player.password, let salt = player.passwordSalt,
              PasswordHasher.verify(password: current, salt: salt, hash: hash)
        else { throw AccountError.wrongCurrentPassword }
        try validateNewPassword(new, confirm: confirm)
        setPassword(new, on: player)
        try save()
    }

    /// Staff: makes a one-time code the player uses to choose a new password themselves.
    /// Returns the code to read out; only its hash is stored.
    func issueResetCode(for player: Player, now: Date = Date()) throws -> String {
        let code = (0..<AccountPolicy.resetCodeLength).map { _ in String(Int.random(in: 0...9)) }.joined()
        let salt = PasswordHasher.generateSalt()
        player.resetCodeSalt = salt
        player.resetCodeHash = PasswordHasher.hash(password: code, salt: salt)
        player.resetCodeExpiresAt = now.addingTimeInterval(AccountPolicy.resetCodeLifetime)
        player.resetCodeAttempts = 0
        try save()
        return code
    }

    /// Player: sets a new password with a staff-issued code. Also unlocks the account.
    func resetPassword(username: String, code: String, new: String, confirm: String, now: Date = Date()) throws {
        guard let player = try fetch(username: username.trimmingCharacters(in: .whitespacesAndNewlines)),
              player.deletedAt == nil,
              let hash = player.resetCodeHash, let salt = player.resetCodeSalt
        else { throw AccountError.noResetCode }
        guard let expires = player.resetCodeExpiresAt, expires > now else {
            clearResetCode(player); try save()
            throw AccountError.resetCodeExpired
        }
        guard PasswordHasher.verify(password: code.trimmingCharacters(in: .whitespaces), salt: salt, hash: hash) else {
            player.resetCodeAttempts += 1
            if Int(player.resetCodeAttempts) >= AccountPolicy.maxResetCodeAttempts { clearResetCode(player) }
            try save()
            throw AccountError.wrongResetCode
        }
        try validateNewPassword(new, confirm: confirm)
        setPassword(new, on: player)
        clearResetCode(player)
        player.failedLoginAttempts = 0
        player.lockedUntil = nil
        try save()
    }

    // MARK: Waiver

    static func needsWaiver(_ player: Player) -> Bool {
        player.waiverVersion != Waiver.currentVersion
    }

    func acceptWaiver(for player: Player, confirmedAdult: Bool, now: Date = Date()) throws {
        guard confirmedAdult else { throw AccountError.ageNotConfirmed }
        player.waiverVersion = Waiver.currentVersion
        player.waiverAcceptedAt = now
        if player.adultConfirmedAt == nil { player.adultConfirmedAt = now }
        try save()
    }

    // MARK: Profile

    func updateProfile(of player: Player, username: String, email: String, profileImage: Data?) throws {
        let name = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let mail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard AccountValidation.isValidUsername(name) else { throw AccountError.invalidUsername }
        guard AccountValidation.isValidEmail(mail) else { throw AccountError.invalidEmail }
        try ensureAvailable(username: name, email: mail, except: player)
        player.username = name
        player.email = mail
        player.profileImage = profileImage
        try save()
    }

    // MARK: Deletion

    /// Deletes the player's account: personal details are erased and they can't log in again.
    /// Their past games stay (under an anonymous name) so other players' records and the
    /// standings don't change. Upcoming RSVPs are cancelled first, so the waitlist moves up.
    func deleteAccount(_ player: Player, password: String, store: GameNightStore, now: Date = Date()) throws {
        guard let hash = player.password, let salt = player.passwordSalt,
              PasswordHasher.verify(password: password, salt: salt, hash: hash)
        else { throw AccountError.wrongCurrentPassword }

        if let username = player.username {
            for rsvp in (player.rsvps as? Set<RSVP>) ?? [] {
                guard let night = rsvp.gameNight, let id = night.id, let start = night.startDate, start > now,
                      rsvp.status == RSVPStatus.confirmed.rawValue || rsvp.status == RSVPStatus.waitlisted.rawValue
                else { continue }
                _ = try? store.cancelRSVP(nightID: id, username: username, now: now)
            }
        }

        let anonymous = "deleted_" + UUID().uuidString.prefix(8).lowercased()
        player.username = anonymous
        // Email is required by the data model, so it gets a placeholder that can't be reached.
        player.email = "\(anonymous)@deleted.invalid"
        player.password = nil
        player.passwordSalt = nil
        player.profileImage = nil
        player.membership = AppConstants.deactivatedMembership
        player.role = AppConstants.playerRole
        clearResetCode(player)
        player.deletedAt = now
        try save()
    }

    // MARK: Helpers

    func fetch(username: String) throws -> Player? {
        let request: NSFetchRequest<Player> = Player.fetchRequest()
        request.predicate = NSPredicate(format: "username ==[c] %@", username)
        request.fetchLimit = 1
        return try context.fetch(request).first
    }

    private func ensureAvailable(username: String, email: String, except player: Player?) throws {
        let request: NSFetchRequest<Player> = Player.fetchRequest()
        request.predicate = NSPredicate(format: "username ==[c] %@ OR email ==[c] %@", username, email)
        for other in try context.fetch(request) where other != player {
            if other.username?.caseInsensitiveCompare(username) == .orderedSame { throw AccountError.usernameTaken }
            throw AccountError.emailTaken
        }
    }

    private func hasStaff() -> Bool {
        let request: NSFetchRequest<Player> = Player.fetchRequest()
        request.predicate = NSPredicate(format: "role IN %@", AppConstants.staffRoles)
        return ((try? context.count(for: request)) ?? 0) > 0
    }

    private func validateNewPassword(_ new: String, confirm: String) throws {
        guard AccountValidation.isValidPassword(new) else { throw AccountError.weakPassword }
        guard new == confirm else { throw AccountError.passwordsDontMatch }
    }

    private func setPassword(_ password: String, on player: Player) {
        let salt = PasswordHasher.generateSalt()
        player.passwordSalt = salt
        player.password = PasswordHasher.hash(password: password, salt: salt)
    }

    private func clearResetCode(_ player: Player) {
        player.resetCodeHash = nil
        player.resetCodeSalt = nil
        player.resetCodeExpiresAt = nil
        player.resetCodeAttempts = 0
    }

    private func save() throws {
        if context.hasChanges { try context.save() }
    }
}
