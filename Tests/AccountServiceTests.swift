import XCTest
import CoreData
@testable import Project_Comp_B

final class AccountServiceTests: XCTestCase {

    private var context: NSManagedObjectContext!
    private var service: AccountService!

    override func setUp() {
        super.setUp()
        context = PersistenceController(inMemory: true).container.viewContext
        service = AccountService(context: context)
    }

    private func form(_ name: String, email: String? = nil, password: String = "hoops2026",
                      staff: Bool = false, waiver: Bool = true, adult: Bool = true) -> AccountService.Registration {
        var f = AccountService.Registration()
        f.username = name; f.email = email ?? "\(name)@x.com"
        f.password = password; f.confirmPassword = password
        f.membership = AppConstants.competitiveMembership
        f.wantsStaffAccess = staff; f.acceptedWaiver = waiver; f.confirmedAdult = adult
        return f
    }

    // MARK: Sign-up

    func testFirstAccountIsAdminAndNoUsernameIsSpecial() throws {
        let first = try service.register(form("first_one"))
        XCTAssertEqual(first.role, AppConstants.administratorRole)
        let owner = try service.register(form("GailanH"))
        XCTAssertEqual(owner.role, AppConstants.playerRole, "No username grants admin")
        let staffRequest = try service.register(form("wants_staff", staff: true))
        XCTAssertEqual(staffRequest.role, AppConstants.employeePendingRole)
    }

    func testSignUpRecordsTheWaiverVersionAndTime() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let p = try service.register(form("hooper"), now: now)
        XCTAssertEqual(p.waiverVersion, Waiver.currentVersion)
        XCTAssertEqual(p.waiverAcceptedAt, now)
        XCTAssertEqual(p.adultConfirmedAt, now)
        XCTAssertFalse(AccountService.needsWaiver(p))
        XCTAssertTrue(p.password?.hasPrefix("pbkdf2-sha256$") ?? false)
    }

    func testSignUpRules() {
        XCTAssertThrowsError(try service.register(form("x"))) { XCTAssertEqual($0 as? AccountError, .invalidUsername) }
        XCTAssertThrowsError(try service.register(form("good_name", email: "nope"))) { XCTAssertEqual($0 as? AccountError, .invalidEmail) }
        XCTAssertThrowsError(try service.register(form("good_name", password: "lettersonly"))) { XCTAssertEqual($0 as? AccountError, .weakPassword) }
        XCTAssertThrowsError(try service.register(form("good_name", password: "12345678"))) { XCTAssertEqual($0 as? AccountError, .weakPassword) }
        XCTAssertThrowsError(try service.register(form("good_name", waiver: false))) { XCTAssertEqual($0 as? AccountError, .waiverNotAccepted) }
        XCTAssertThrowsError(try service.register(form("good_name", adult: false))) { XCTAssertEqual($0 as? AccountError, .ageNotConfirmed) }
        var mismatch = form("good_name"); mismatch.confirmPassword = "different1"
        XCTAssertThrowsError(try service.register(mismatch)) { XCTAssertEqual($0 as? AccountError, .passwordsDontMatch) }
        XCTAssertEqual((try? context.count(for: Player.fetchRequest())) ?? -1, 0, "Nothing saved on failure")
    }

    func testDuplicatesAreCaseInsensitive() throws {
        try service.register(form("Hooper", email: "Hoop@x.com"))
        XCTAssertThrowsError(try service.register(form("hooper", email: "other@x.com"))) { XCTAssertEqual($0 as? AccountError, .usernameTaken) }
        XCTAssertThrowsError(try service.register(form("someone", email: "hoop@X.com"))) { XCTAssertEqual($0 as? AccountError, .emailTaken) }
    }

    // MARK: Login and lockout

    func testLoginLocksAfterFiveWrongPasswordsAndUnlocksLater() throws {
        try service.register(form("hooper"))
        let now = Date()
        for _ in 1..<AccountPolicy.maxFailedLogins {
            XCTAssertThrowsError(try service.login(username: "hooper", password: "wrong9999", now: now)) {
                XCTAssertEqual($0 as? AccountError, .invalidCredentials)
            }
        }
        XCTAssertThrowsError(try service.login(username: "hooper", password: "wrong9999", now: now)) {
            guard case .locked = $0 as? AccountError else { return XCTFail("Expected lockout, got \($0)") }
        }
        XCTAssertThrowsError(try service.login(username: "hooper", password: "hoops2026", now: now.addingTimeInterval(60)),
                             "Even the right password waits out the lockout")
        XCTAssertNoThrow(try service.login(username: "HOOPER", password: "hoops2026",
                                           now: now.addingTimeInterval(AccountPolicy.lockoutDuration + 1)))
    }

    func testLegacyHashesStillLogInAndAreUpgraded() throws {
        let p = Player(context: context)
        p.username = "oldtimer"; p.email = "old@x.com"; p.role = AppConstants.playerRole
        p.passwordSalt = "salt"
        p.password = PasswordHasher.legacySHA256(password: "oldpass123", salt: "salt")
        try context.save()
        XCTAssertNoThrow(try service.login(username: "oldtimer", password: "oldpass123"))
        XCTAssertTrue(p.password?.hasPrefix("pbkdf2-sha256$") ?? false)
        XCTAssertNoThrow(try service.login(username: "oldtimer", password: "oldpass123"))
    }

    // MARK: Passwords and reset codes

    func testChangePasswordNeedsTheCurrentOne() throws {
        let p = try service.register(form("hooper"))
        XCTAssertThrowsError(try service.changePassword(for: p, current: "nope1234", new: "newpass99", confirm: "newpass99"))
        try service.changePassword(for: p, current: "hoops2026", new: "newpass99", confirm: "newpass99")
        XCTAssertNoThrow(try service.login(username: "hooper", password: "newpass99"))
    }

    func testResetCodeWorksOnceExpiresAndUnlocks() throws {
        let p = try service.register(form("hooper"))
        let now = Date()
        for _ in 0..<AccountPolicy.maxFailedLogins { _ = try? service.login(username: "hooper", password: "bad12345", now: now) }
        XCTAssertNotNil(p.lockedUntil)

        let code = try service.issueResetCode(for: p, now: now)
        XCTAssertEqual(code.count, AccountPolicy.resetCodeLength)
        XCTAssertNotEqual(p.resetCodeHash, code, "Only a hash is stored")
        XCTAssertThrowsError(try service.resetPassword(username: "hooper", code: "000000" == code ? "111111" : "000000",
                                                       new: "fresh1234", confirm: "fresh1234", now: now))
        try service.resetPassword(username: "hooper", code: code, new: "fresh1234", confirm: "fresh1234", now: now)
        XCTAssertNoThrow(try service.login(username: "hooper", password: "fresh1234", now: now), "Reset also unlocks")
        XCTAssertThrowsError(try service.resetPassword(username: "hooper", code: code, new: "again1234", confirm: "again1234", now: now)) {
            XCTAssertEqual($0 as? AccountError, .noResetCode, "Codes work once")
        }

        let late = try service.issueResetCode(for: p, now: now)
        XCTAssertThrowsError(try service.resetPassword(username: "hooper", code: late, new: "later1234", confirm: "later1234",
                                                       now: now.addingTimeInterval(AccountPolicy.resetCodeLifetime + 1))) {
            XCTAssertEqual($0 as? AccountError, .resetCodeExpired)
        }
    }

    func testTooManyWrongCodesKillsTheCode() throws {
        let p = try service.register(form("hooper"))
        let code = try service.issueResetCode(for: p)
        let wrong = code == "999999" ? "888888" : "999999"
        for _ in 0..<AccountPolicy.maxResetCodeAttempts {
            _ = try? service.resetPassword(username: "hooper", code: wrong, new: "fresh1234", confirm: "fresh1234")
        }
        XCTAssertThrowsError(try service.resetPassword(username: "hooper", code: code, new: "fresh1234", confirm: "fresh1234")) {
            XCTAssertEqual($0 as? AccountError, .noResetCode)
        }
    }

    // MARK: Waiver, profile, deletion

    func testNewWaiverVersionIsRequired() throws {
        let p = try service.register(form("hooper"))
        p.waiverVersion = "old-version"
        XCTAssertTrue(AccountService.needsWaiver(p))
        XCTAssertThrowsError(try service.acceptWaiver(for: p, confirmedAdult: false))
        try service.acceptWaiver(for: p, confirmedAdult: true)
        XCTAssertFalse(AccountService.needsWaiver(p))
    }

    func testProfileEditsAreValidatedAndUnique() throws {
        try service.register(form("taken_name", email: "taken@x.com"))
        let p = try service.register(form("hooper"))
        XCTAssertThrowsError(try service.updateProfile(of: p, username: "taken_name", email: "hooper@x.com", profileImage: nil))
        XCTAssertThrowsError(try service.updateProfile(of: p, username: "hooper", email: "TAKEN@x.com", profileImage: nil))
        XCTAssertThrowsError(try service.updateProfile(of: p, username: "a b", email: "hooper@x.com", profileImage: nil))
        try service.updateProfile(of: p, username: "Hooper", email: "hooper@x.com", profileImage: nil)
        XCTAssertEqual(p.username, "Hooper", "Changing your own name's case is fine")
    }

    func testDeletingAnAccountErasesItKeepsGamesAndFreesTheSpot() throws {
        let store = CoreDataGameNightStore(context: context)
        let venue = VenueRecord(name: "Gym", address: "1 Main St", courtCount: 2)
        try store.saveVenue(venue)
        let start = Date().addingTimeInterval(86_400)
        let night = GameNightRecord(venue: venue, startDate: start, endDate: start.addingTimeInterval(7200), capacity: 2)
        try store.saveGameNight(night, createdBy: nil)

        let leaving = try service.register(form("leaving"))
        let other = try service.register(form("other_one"))
        try service.register(form("waiting"))
        try MatchRecorder.record([
            MatchEntry(player: leaving, team: .a, stats: StatLine(points: 10, rebounds: 2, assists: 2, blocks: 0, steals: 1)),
            MatchEntry(player: other, team: .b, stats: StatLine(points: 4, rebounds: 2, assists: 1, blocks: 0, steals: 0))
        ], winner: .a, in: context)
        var t = Date()
        for name in ["leaving", "other_one", "waiting"] { t += 1; try store.rsvp(nightID: night.id, username: name, now: t) }

        XCTAssertThrowsError(try service.deleteAccount(leaving, password: "wrong1234", store: store))
        try service.deleteAccount(leaving, password: "hoops2026", store: store)

        XCTAssertNotNil(leaving.deletedAt)
        XCTAssertTrue(leaving.email?.hasSuffix("@deleted.invalid") ?? false, "Real email erased")
        XCTAssertNil(leaving.password)
        XCTAssertTrue(leaving.username?.hasPrefix("deleted_") ?? false)
        XCTAssertEqual((leaving.games as? Set<Game>)?.count, 1, "Past games stay for others' records")
        XCTAssertEqual(try store.myRSVP(nightID: night.id, username: "waiting"), .confirmed(checkedIn: false), "Waitlist moved up")
        XCTAssertThrowsError(try service.login(username: "leaving", password: "hoops2026"))
        XCTAssertNoThrow(try service.register(form("leaving")), "The name is free again")
    }
}
