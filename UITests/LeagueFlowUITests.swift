import XCTest

/// End-to-end walkthroughs of the real screens. Each step saves a screenshot (kept in the test
/// results; CI publishes them to the `ui-screenshots` branch) so the flow can be reviewed
/// without a person tapping through the Simulator.
final class LeagueFlowUITests: XCTestCase {

    private var app: XCUIApplication!
    private var shotIndex = 0

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    // MARK: Helpers

    private func launch(_ arguments: [String]) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting"] + arguments
        app.launch()
    }

    private func snap(_ name: String) {
        shotIndex += 1
        let attachment = XCTAttachment(screenshot: app.screenshot())
        let parts = name.split(separator: "/").map(String.init)
        attachment.name = parts.count == 2
            ? String(format: "%@-%02d-%@", parts[0], shotIndex, parts[1])
            : String(format: "%02d-%@", shotIndex, name)
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Finds the element (scrolling down, then back up, through long forms whose off-screen
    /// rows don't exist yet), makes sure it's clear of the keyboard, and taps it.
    private func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(find(element), "Missing: \(element)", file: file, line: line)
        // Scroll toward the element: back up if it's above the visible area, otherwise down. If
        // a drag overshoots and the row is recycled, the next drag goes the other way.
        var direction = 1.0
        for _ in 0..<12 {
            if element.exists {
                if element.isHittable && !isUnderKeyboard(element) && !isFieldUnderTitleBar(element) { break }
                direction = isAboveVisibleArea(element) ? -1 : 1
            } else {
                direction = -direction
            }
            drag(by: direction)
        }
        element.tap()
    }

    private func isAboveVisibleArea(_ element: XCUIElement) -> Bool {
        let bar = app.navigationBars.firstMatch
        return element.frame.midY < (bar.exists ? bar.frame.maxY : 60) + 4
    }

    /// A text field scrolled beneath the title bar can report itself as hittable, but a tap
    /// there lands on the bar.
    private func isFieldUnderTitleBar(_ element: XCUIElement) -> Bool {
        element.elementType == .textField && isAboveVisibleArea(element)
    }

    /// Waits for the element, scrolling down and then back up through long lists whose
    /// off-screen rows don't exist yet. Returns whether it was found.
    @discardableResult
    private func find(_ element: XCUIElement) -> Bool {
        if !element.waitForExistence(timeout: 3) {
            for direction in [1.0, -1.0] {
                for _ in 0..<8 where !element.exists {
                    drag(by: direction)
                }
            }
        }
        return element.exists
    }

    /// Drags the content within the upper part of the screen (so it never starts on the
    /// keyboard). Positive moves further down the page, negative back up.
    private func drag(by direction: Double) {
        let area = scrollArea()
        let from = area.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: direction > 0 ? 0.45 : 0.15))
        let to = area.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: direction > 0 ? 0.15 : 0.45))
        from.press(forDuration: 0.05, thenDragTo: to)
    }

    private func isUnderKeyboard(_ element: XCUIElement) -> Bool {
        let keyboard = app.keyboards.firstMatch
        guard keyboard.exists else { return false }
        return element.frame.maxY > keyboard.frame.minY - 50
    }

    /// The scrollable content of the current screen (Forms are collection views), so swipes
    /// never land on the keyboard.
    private func scrollArea() -> XCUIElement {
        let list = app.collectionViews.firstMatch
        if list.exists { return list }
        let scroll = app.scrollViews.firstMatch
        return scroll.exists ? scroll : app
    }

    /// Switches to a tab in the bottom tab bar (Home, Nights, Ranks, Profile, Staff).
    private func openTab(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let tab = app.tabBars.buttons[name].firstMatch
        if tab.waitForExistence(timeout: 3) {
            tab.tap()
        } else {
            let fallback = app.buttons[name].firstMatch
            XCTAssertTrue(fallback.waitForExistence(timeout: 3), "No \(name) tab", file: file, line: line)
            fallback.tap()
        }
    }

    /// Opens a team's "Add Player" list and chooses a player.
    private func pick(_ username: String, forTeam team: String) {
        tap(app.buttons["addPlayer-\(team)"])
        let item = app.buttons["pick-\(username)"]
        XCTAssertTrue(item.waitForExistence(timeout: 5), "\(username) isn't in the Add Player list")
        item.tap()
        let sheetTitle = app.navigationBars["Add to Team \(team)"]
        XCTAssertTrue(sheetTitle.waitForNonExistence(timeout: 5), "Player list didn't close")
    }

    private func type(_ text: String, into element: XCUIElement) {
        tap(element)
        element.typeText(text)
    }

    private func dismissKeyboard() {
        let done = app.toolbars.buttons["Done"]
        if done.exists && done.isHittable { done.tap() }
    }

    // MARK: Record a game as staff

    func testRecordGameLeaderboardAndSeason() {
        launch(["-seedDemoData", "-loginAs", "coach_demo"])

        XCTAssertTrue(app.staticTexts["Welcome, coach_demo!"].waitForExistence(timeout: 10))
        snap("game/dashboard-staff")

        openTab("Staff")
        snap("game/staff-tab")
        tap(app.buttons["Record Game"])
        XCTAssertTrue(app.navigationBars["Record Game"].waitForExistence(timeout: 5))
        snap("game/record-game-empty")

        // Team A: jordan_g (Gold II) and newbie_p (placement). Team B: maya_r and dre_w.
        let lineups: [(team: String, player: String, stats: [String])] = [
            ("A", "jordan_g", ["16", "7", "5", "1", "3"]),
            ("A", "newbie_p", ["8", "4", "3", "0", "1"]),
            ("B", "maya_r", ["14", "6", "4", "1", "2"]),
            ("B", "dre_w", ["4", "2", "1", "0", "0"])
        ]
        for entry in lineups {
            pick(entry.player, forTeam: entry.team)
        }
        snap("game/record-game-lineups")

        let labels = ["PTS", "REB", "AST", "BLK", "STL"]
        for entry in lineups {
            for (label, value) in zip(labels, entry.stats) {
                type(value, into: app.textFields["stat-\(entry.player)-\(label)"])
            }
        }
        dismissKeyboard()
        snap("game/record-game-filled")

        tap(app.buttons["Team A won"])
        tap(app.buttons["Submit Game"])

        let resultAlert = app.alerts["Team A Wins"]
        XCTAssertTrue(resultAlert.waitForExistence(timeout: 5), "No result alert after submitting")
        snap("game/result-alert")
        let alertText = resultAlert.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: "\n")
        XCTAssertTrue(alertText.contains("(MVP)"), "Expected an MVP in: \(alertText)")
        XCTAssertTrue(alertText.contains("(SVP)"), "Expected an SVP in: \(alertText)")
        resultAlert.buttons["OK"].tap()

        openTab("Ranks")
        XCTAssertTrue(app.staticTexts["Season 1"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'casual_cass'")).firstMatch.exists,
                       "Casual members must not appear on the leaderboard")
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'newbie_p'")).firstMatch.exists,
                       "Players still in placement must not appear on the leaderboard")
        snap("game/leaderboard")

        openTab("Staff")
        app.navigationBars.buttons.element(boundBy: 0).tap()  // Record Game → Staff
        tap(app.buttons["Seasons"])
        XCTAssertTrue(app.navigationBars["Seasons"].waitForExistence(timeout: 5))
        snap("game/seasons-before")

        tap(app.buttons["startSeasonButton"])
        // iOS 26+ exposes the confirmation button twice (dialog + its accessibility proxy).
        tap(app.buttons.matching(identifier: "confirmStartSeason").firstMatch)
        XCTAssertTrue(app.staticTexts["Season 2"].waitForExistence(timeout: 5), "Season 2 didn't start")
        snap("game/seasons-after-reset")

        openTab("Ranks")
        XCTAssertTrue(app.staticTexts["Season 2"].waitForExistence(timeout: 5))
        snap("game/leaderboard-after-reset")

        // Season 1 is kept: its final standings are a tap away.
        tap(app.buttons["pastSeasonsLink"])
        XCTAssertTrue(app.navigationBars["Past Seasons"].waitForExistence(timeout: 5))
        tap(app.staticTexts["Season 1"])
        XCTAssertTrue(app.navigationBars["Season 1 Final"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["standing-jordan_g"].firstMatch.waitForExistence(timeout: 5),
                      "jordan_g missing from Season 1's final standings")
        snap("game/season-1-final-standings")
    }

    // MARK: Sample league: podium celebration and rank journey

    func testPodiumCelebrationAndRankJourney() {
        launch(["-loadSampleLeague", "-loginAs", "marcus_j"])
        XCTAssertTrue(app.staticTexts["Welcome, marcus_j!"].waitForExistence(timeout: 10))

        openTab("Ranks")
        XCTAssertTrue(app.staticTexts["You're #1!"].waitForExistence(timeout: 5), "No celebration for 1st place")
        sleep(1)  // let the confetti fall a little
        snap("podium/leaderboard-first-place")

        tap(app.buttons["My Rank"])
        XCTAssertTrue(app.staticTexts["Rank Changes"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["No ranked games yet this season. Your journey fills in after your first game."].exists)
        snap("podium/rank-journey-marcus")
    }

    /// Timeline → back → Leaderboard (the path that crashed on 2026-10-21), as a mid-table player.
    func testRankJourneyForAClimber() {
        launch(["-loadSampleLeague", "-loginAs", "jaylen_w"])
        XCTAssertTrue(app.staticTexts["Welcome, jaylen_w!"].waitForExistence(timeout: 10))
        openTab("Profile")
        tap(app.buttons["Rank Timeline"])
        XCTAssertTrue(app.staticTexts["Rank Changes"].waitForExistence(timeout: 5))
        snap("journey/rank-journey-jaylen")

        app.navigationBars.buttons.element(boundBy: 0).tap()
        openTab("Ranks")
        XCTAssertTrue(app.staticTexts["5. jaylen_w"].waitForExistence(timeout: 5), "Leaderboard didn't load after the timeline")
        XCTAssertEqual(app.state, .runningForeground, "App crashed opening the leaderboard after the timeline")
        XCTAssertFalse(app.staticTexts["You're #1!"].exists || app.staticTexts["You're #2!"].exists || app.staticTexts["You're #3!"].exists,
                       "5th place shouldn't get the podium celebration")
        XCTAssertTrue(app.descendants(matching: .any)["standingCard"].exists, "No Your Standing card for 5th place")
        snap("journey/leaderboard-fifth-place")

        // Scroll down: the card collapses into the pinned bar; tapping it jumps back to your row.
        for _ in 0..<6 { drag(by: 1) }
        snap("journey/leaderboard-scrolled")
        let bar = app.buttons["compactStandingBar"]
        XCTAssertTrue(bar.waitForExistence(timeout: 3), "Standing card didn't collapse into the pinned bar")
        snap("journey/leaderboard-collapsed-bar")
        bar.tap()
        XCTAssertTrue(app.staticTexts["5. jaylen_w"].waitForExistence(timeout: 3))
        snap("journey/leaderboard-after-tapping-bar")

        // "See My Journey" on the leaderboard switches to My Rank; the switch goes back.
        tap(app.buttons["seeMyJourney"])
        XCTAssertTrue(app.staticTexts["Rank Changes"].waitForExistence(timeout: 5), "See My Journey didn't open My Rank")
        snap("journey/my-rank-from-leaderboard")
        tap(app.buttons["Leaderboard"])
        XCTAssertTrue(app.staticTexts["5. jaylen_w"].waitForExistence(timeout: 5))
    }

    // MARK: Game nights (MVP build step 1)

    /// Staff add a venue and a game night from scratch; it shows up on the dashboard.
    func testStaffCreatesVenueAndGameNight() {
        launch(["-seedDemoData", "-loginAs", "coach_demo"])
        XCTAssertTrue(app.staticTexts["Welcome, coach_demo!"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Upcoming Game Nights"].exists)
        snap("nights/dashboard-empty")

        openTab("Staff")
        tap(app.buttons["Game Nights"])
        tap(app.buttons["Venues"])
        tap(app.buttons["addVenue"])
        type("Test Rec Center", into: app.textFields["venueName"])
        // Multi-line text fields may surface as text views.
        type("1523 Rigsby Ave, San Antonio, TX 78210", into: app.descendants(matching: .any)["venueAddress"].firstMatch)
        snap("nights/venue-editor")
        app.buttons["saveVenue"].tap()
        XCTAssertTrue(app.staticTexts["Test Rec Center"].waitForExistence(timeout: 5))

        app.navigationBars.buttons.element(boundBy: 0).tap()  // back to Game Nights
        tap(app.buttons["newGameNight"])
        XCTAssertTrue(app.navigationBars["New Game Night"].waitForExistence(timeout: 5))
        snap("nights/night-editor")
        app.buttons["saveGameNight"].tap()
        XCTAssertTrue(app.navigationBars["Game Nights"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Test Rec Center'")).firstMatch.waitForExistence(timeout: 5))
        snap("nights/manage-list")

        openTab("Home")
        XCTAssertTrue(app.descendants(matching: .any)["gameNightRow"].firstMatch.waitForExistence(timeout: 5),
                      "New game night isn't on the dashboard")
        snap("nights/dashboard-with-night")
        openTab("Nights")
        XCTAssertTrue(app.descendants(matching: .any)["gameNightRow"].firstMatch.waitForExistence(timeout: 5),
                      "New game night isn't on the Nights tab")
        snap("nights/nights-tab")
    }

    /// A player sees the sample league's upcoming nights and opens one.
    func testPlayerSeesUpcomingNightAndDetail() {
        launch(["-loadSampleLeague", "-loginAs", "jaylen_w"])
        XCTAssertTrue(app.staticTexts["Welcome, jaylen_w!"].waitForExistence(timeout: 10))
        let row = app.descendants(matching: .any)["gameNightRow"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        snap("nights/player-dashboard")
        tap(row)
        XCTAssertTrue(app.buttons["Open in Maps"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Add to Calendar"].exists)
        XCTAssertTrue(app.staticTexts["San Antonio time"].exists)
        snap("nights/player-detail")

        app.navigationBars.buttons.element(boundBy: 0).tap()
        tap(app.buttons["See all"])
        XCTAssertTrue(app.navigationBars["Game Nights"].waitForExistence(timeout: 5))
        snap("nights/player-all-upcoming")
    }

    // MARK: RSVPs, waitlist, check-in and team suggestions (MVP step 2)

    /// luis_g hasn't RSVP'd to the sample kickoff night, which is full: he joins the waitlist
    /// behind two players, then cancels.
    func testPlayerJoinsWaitlistAndCancels() {
        launch(["-loadSampleLeague", "-loginAs", "luis_g"])
        XCTAssertTrue(app.staticTexts["Welcome, luis_g!"].waitForExistence(timeout: 10))
        let row = app.descendants(matching: .any)["gameNightRow"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        snap("rsvp/dashboard")
        tap(row)

        let join = app.buttons["rsvpButton"]
        XCTAssertTrue(join.waitForExistence(timeout: 5))
        XCTAssertEqual(join.label, "Join Waitlist")
        snap("rsvp/full-night")
        tap(join)
        let alert = app.alerts["RSVP"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["OK"].tap()
        let state = app.descendants(matching: .any)["rsvpState"].firstMatch
        XCTAssertTrue(state.waitForExistence(timeout: 5))
        XCTAssertTrue(state.label.contains("#3"), "Expected waitlist #3, got: \(state.label)")
        snap("rsvp/on-waitlist")

        tap(app.buttons["cancelRSVP"])
        tap(app.buttons.matching(identifier: "confirmCancelRSVP").firstMatch)
        XCTAssertTrue(app.buttons["rsvpButton"].waitForExistence(timeout: 5), "RSVP button didn't come back after cancelling")
        snap("rsvp/cancelled")
    }

    /// Staff open the kickoff night's roster, check players in, get suggested teams for a 2-on-2,
    /// and record it from the roster; the game links to the night.
    func testStaffChecksInAndRecordsFromRoster() {
        launch(["-seedDemoData", "-loadSampleLeague", "-loginAs", "coach_demo"])
        XCTAssertTrue(app.staticTexts["Welcome, coach_demo!"].waitForExistence(timeout: 10))
        openTab("Staff")
        tap(app.buttons["Game Nights"])
        let nightRow = app.descendants(matching: .any)["manageNightRow"].firstMatch
        XCTAssertTrue(nightRow.waitForExistence(timeout: 5))
        tap(nightRow)
        XCTAssertTrue(app.navigationBars["Roster"].waitForExistence(timeout: 5))
        snap("roster/before-check-in")

        let players = ["marcus_j", "tasha_b", "dev_o", "kev_m"]
        for name in players { tap(app.buttons["checkIn-\(name)"]) }
        snap("roster/checked-in")

        tap(app.buttons["selectAllCheckedIn"])
        tap(app.buttons["suggestTeams"])
        XCTAssertTrue(find(app.descendants(matching: .any)["teamBalance"].firstMatch), "No suggested teams")
        snap("roster/suggested-teams")

        tap(app.buttons["recordThisGame"])
        XCTAssertTrue(app.navigationBars["Record Game"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["linkedGameNight"].firstMatch.exists, "Game isn't linked to the night")
        snap("roster/record-prefilled")

        let lines = ["12", "5", "4", "1", "2"]
        let labels = ["PTS", "REB", "AST", "BLK", "STL"]
        for name in players {
            for (label, value) in zip(labels, lines) {
                type(value, into: app.textFields["stat-\(name)-\(label)"])
            }
        }
        dismissKeyboard()
        tap(app.buttons["Submit Game"])
        let result = app.alerts["Team A Wins"]
        XCTAssertTrue(result.waitForExistence(timeout: 5), "No result alert")
        result.buttons["OK"].tap()

        XCTAssertTrue(app.navigationBars["Roster"].waitForExistence(timeout: 5), "Didn't return to the roster")
        XCTAssertTrue(find(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'played 1'")).firstMatch),
                      "Roster doesn't show games played tonight")
        snap("roster/after-game")
    }

    // MARK: Player view

    func testCompetitivePlayerDashboardAndOverview() {
        launch(["-seedDemoData", "-loginAs", "jordan_g"])
        XCTAssertTrue(app.staticTexts["Welcome, jordan_g!"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Record Game"].exists, "Players must not see staff tools")
        XCTAssertFalse(app.tabBars.buttons["Staff"].exists, "Players must not see the Staff tab")
        snap("player/dashboard-player")

        openTab("Profile")
        snap("player/profile")
        tap(app.buttons["Player Overview"])
        snap("player/overview")
    }

    // MARK: Sign-up flow

    func testRegisterCompetitivePlayer() {
        launch([])
        XCTAssertTrue(app.buttons["Create Account"].waitForExistence(timeout: 10))
        snap("signup/login")

        tap(app.buttons["Create Account"])
        type("test_player", into: app.textFields["Username"])
        type("test_player@example.com", into: app.textFields["Email"])
        type("test-pass-123", into: app.secureTextFields["Password"])
        type("test-pass-123", into: app.secureTextFields["Confirm Password"])

        // Membership is a menu-style picker: open it, then choose Competitive.
        tap(app.buttons.containing(NSPredicate(format: "label CONTAINS 'membership' OR label CONTAINS 'Membership'")).firstMatch)
        tap(app.buttons["Competitive"])
        snap("signup/form-filled")

        // The waiver must be accepted first.
        tap(app.buttons["Register"])
        XCTAssertTrue(app.staticTexts["registrationError"].waitForExistence(timeout: 5), "Registered without accepting the waiver")
        tap(app.buttons["confirmAdult"])
        tap(app.buttons["acceptWaiver"])
        snap("signup/waiver-accepted")

        tap(app.buttons["Register"])
        XCTAssertTrue(app.staticTexts["Welcome, test_player!"].waitForExistence(timeout: 10), "Registration didn't log in")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Placement'")).firstMatch.exists,
                      "New Competitive players should start in placement")
        snap("signup/dashboard-new-player")
    }

    // MARK: Brand: every main screen in light and dark

    func testBrandTourLight() { brandTour(.light, "light") }
    func testBrandTourDark() { brandTour(.dark, "dark") }

    /// Switches the simulator (restored afterwards) and returns launch arguments. Some simulators
    /// ignore the switch, so dark mode is also requested through a debug-only launch argument.
    private func setAppearance(_ appearance: XCUIDevice.Appearance) -> [String] {
        XCUIDevice.shared.appearance = appearance
        addTeardownBlock { XCUIDevice.shared.appearance = .light }
        return appearance == .dark ? ["-forceDarkMode"] : []
    }

    /// Checks real pixels: the page background at the left edge is ink in dark mode, cream in
    /// light. Without this a tour can pass in the wrong mode.
    private func assertAppearance(_ appearance: XCUIDevice.Appearance, file: StaticString = #filePath, line: UInt = #line) {
        guard let image = app.screenshot().image.cgImage,
              let pixel = image.cropping(to: CGRect(x: 6, y: image.height / 5, width: 1, height: 1)) else {
            return XCTFail("No screenshot", file: file, line: line)
        }
        var rgba = [UInt8](repeating: 0, count: 4)
        rgba.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            context?.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        let isDark = Int(rgba[0]) + Int(rgba[1]) + Int(rgba[2]) < 200
        XCTAssertEqual(isDark, appearance == .dark, "Wrong appearance, page background is \(rgba)", file: file, line: line)
    }

    /// Walks the main screens in one appearance, so light and dark can be reviewed side by side.
    private func brandTour(_ appearance: XCUIDevice.Appearance, _ prefix: String) {
        let mode = setAppearance(appearance)

        // Signed out.
        launch(mode)
        XCTAssertTrue(app.buttons["Create Account"].waitForExistence(timeout: 10))
        assertAppearance(appearance)
        snap("\(prefix)/login")
        tap(app.buttons["Create Account"])
        XCTAssertTrue(app.buttons["Register"].waitForExistence(timeout: 5))
        snap("\(prefix)/sign-up")

        // A placed player outside the top 3, with games and an RSVP.
        launch(mode + ["-loadSampleLeague", "-loginAs", "jaylen_w"])
        XCTAssertTrue(app.staticTexts["Welcome, jaylen_w!"].waitForExistence(timeout: 10))
        assertAppearance(appearance)
        XCTAssertTrue(app.buttons["homeStandingCard"].exists, "No standing card on Home")
        snap("\(prefix)/home")
        XCTAssertTrue(find(app.descendants(matching: .any)["lastGameCard"].firstMatch), "No last game on Home")
        drag(by: 1); drag(by: 1)
        snap("\(prefix)/home-lower")
        openTab("Nights")
        XCTAssertTrue(app.descendants(matching: .any)["gameNightRow"].firstMatch.waitForExistence(timeout: 5))
        snap("\(prefix)/nights")
        tap(app.descendants(matching: .any)["gameNightRow"].firstMatch)
        XCTAssertTrue(app.descendants(matching: .any)["rsvpState"].firstMatch.waitForExistence(timeout: 5))
        snap("\(prefix)/night-detail")
        openTab("Ranks")
        XCTAssertTrue(app.descendants(matching: .any)["standingCard"].firstMatch.waitForExistence(timeout: 5))
        snap("\(prefix)/leaderboard")
        drag(by: 1); drag(by: 1); drag(by: 1)
        snap("\(prefix)/leaderboard-lower")
        tap(app.buttons["My Rank"])
        XCTAssertTrue(app.staticTexts["Rank Changes"].waitForExistence(timeout: 5))
        snap("\(prefix)/my-rank")
        openTab("Profile")
        sleep(1)  // tabs cross-fade
        snap("\(prefix)/profile")
        for (row, name) in [("Player Overview", "overview"), ("Season History", "season-history"),
                            ("Coaching Sessions", "coaching"), ("Edit Profile", "edit-profile"),
                            ("Notifications", "notifications")] {
            tap(app.buttons[row])
            XCTAssertTrue(app.navigationBars["Profile"].waitForNonExistence(timeout: 5), "\(row) didn't open")
            snap("\(prefix)/\(name)")
            app.navigationBars.buttons.element(boundBy: 0).tap()
            XCTAssertTrue(app.buttons["Player Overview"].waitForExistence(timeout: 5))
        }

        // Staff.
        launch(mode + ["-seedDemoData", "-loadSampleLeague", "-loginAs", "coach_demo"])
        XCTAssertTrue(app.staticTexts["Welcome, coach_demo!"].waitForExistence(timeout: 10))
        assertAppearance(appearance)
        openTab("Staff")
        sleep(1)
        snap("\(prefix)/staff")
        for (row, title, name) in [("Record Game", "Record Game", "record-game"), ("Venues", "Venues", "venues"),
                                   ("Seasons", "Seasons", "seasons")] {
            tap(app.buttons[row])
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5), "\(row) didn't open")
            snap("\(prefix)/\(name)")
            app.navigationBars.buttons.element(boundBy: 0).tap()
            XCTAssertTrue(app.navigationBars["Staff"].waitForExistence(timeout: 5))
        }
        tap(app.buttons["Edit Player Accounts"])
        XCTAssertTrue(app.navigationBars["Edit Player Accounts"].waitForExistence(timeout: 5))
        snap("\(prefix)/accounts")
        tap(app.buttons.containing(NSPredicate(format: "label CONTAINS 'bree_c'")).firstMatch)
        XCTAssertTrue(app.navigationBars["bree_c"].waitForExistence(timeout: 5))
        snap("\(prefix)/account-detail")
        app.navigationBars["bree_c"].buttons["Done"].tap()
        app.navigationBars["Edit Player Accounts"].buttons.element(boundBy: 0).tap()
        tap(app.buttons["Game Nights"])
        XCTAssertTrue(app.navigationBars["Game Nights"].waitForExistence(timeout: 5))
        snap("\(prefix)/manage-nights")
        tap(app.buttons["newGameNight"])
        XCTAssertTrue(app.navigationBars["New Game Night"].waitForExistence(timeout: 5))
        snap("\(prefix)/night-editor")
        app.navigationBars["New Game Night"].buttons["Close"].tap()
        tap(app.descendants(matching: .any)["manageNightRow"].firstMatch)
        XCTAssertTrue(app.navigationBars["Roster"].waitForExistence(timeout: 5))
        snap("\(prefix)/roster")
    }
}

// MARK: Demo mode

extension LeagueFlowUITests {

    /// From the login screen with no account: RSVP as the player, find that RSVP as staff,
    /// record a game with the player in it, and leave.
    func testDemoLeagueBothSides() {
        launch([])
        tap(app.buttons["enterDemo"])
        XCTAssertTrue(app.buttons["demoPlayer"].waitForExistence(timeout: 5))
        snap("demo/chooser")

        // Player side.
        app.buttons["demoPlayer"].tap()
        XCTAssertTrue(app.buttons["demoStep-journey"].waitForExistence(timeout: 20), "The demo league didn't open")
        XCTAssertTrue(app.staticTexts["demoBar"].exists)
        snap("demo/player-home")

        tap(app.buttons["demoStep-journey"])
        XCTAssertTrue(app.staticTexts["Rank Changes"].waitForExistence(timeout: 5))
        snap("demo/player-journey")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        tap(app.buttons["demoStep-rsvp"])
        tap(app.buttons["rsvpButton"])
        XCTAssertTrue(app.descendants(matching: .any)["rsvpState"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.alerts.firstMatch.waitForExistence(timeout: 1), "The demo must not ask for notifications")
        snap("demo/player-rsvp")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["demoStep-rsvp"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["demoStep-rsvp"].value as? String, "Done")

        openTab("Nights")
        snap("demo/player-nights")
        openTab("Ranks")
        XCTAssertTrue(app.descendants(matching: .any)["standingCard"].firstMatch.waitForExistence(timeout: 5))
        snap("demo/player-ranks")
        openTab("Profile")
        XCTAssertTrue(app.buttons["Edit Profile"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["notificationSettings"].exists)
        tap(app.buttons["Edit Profile"])
        XCTAssertTrue(app.navigationBars["Edit Profile"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["deleteAccount"].exists, "No account to delete in the demo")

        // Staff side: the RSVP made as the player is on that night's roster.
        app.buttons["demoSwitchSide"].tap()
        XCTAssertTrue(app.buttons["demoStep-checkIn"].waitForExistence(timeout: 5))
        snap("demo/staff-home")
        openTab("Staff")
        tap(app.buttons["Game Nights"])
        let openNight = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS '12 of 24 spots left'")).firstMatch
        tap(openNight)
        XCTAssertTrue(app.navigationBars["Roster"].waitForExistence(timeout: 5))
        XCTAssertTrue(find(app.buttons["checkIn-demo_jordan"]), "The player's RSVP isn't on the staff roster")
        snap("demo/staff-roster-shows-rsvp")

        // Tonight: check the player in, get teams, record.
        openTab("Home")
        tap(app.buttons["demoStep-checkIn"])
        XCTAssertTrue(app.navigationBars["Roster"].waitForExistence(timeout: 5))
        tap(app.buttons["checkIn-demo_jordan"])
        snap("demo/staff-tonight")
        app.buttons["editGameNight"].tap()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["exitDemo"].isHittable, "A sheet covers the demo bar")
        snap("demo/sheet-under-bar")
        app.buttons["Close"].tap()
        tap(app.buttons["selectAllCheckedIn"])
        tap(app.buttons["suggestTeams"])
        XCTAssertTrue(find(app.descendants(matching: .any)["teamBalance"].firstMatch))
        snap("demo/staff-teams")
        tap(app.buttons["recordThisGame"])
        XCTAssertTrue(app.navigationBars["Record Game"].waitForExistence(timeout: 5))
        snap("demo/staff-record")
        tap(app.buttons["Submit Game"])
        let result = app.alerts["Team A Wins"]
        XCTAssertTrue(result.waitForExistence(timeout: 5), "The filled-in game didn't record")
        snap("demo/staff-result")
        result.buttons["OK"].tap()

        // Back to the login screen, with nobody logged in.
        app.buttons["exitDemo"].tap()
        XCTAssertTrue(app.buttons["enterDemo"].waitForExistence(timeout: 5), "Exit didn't return to login")
        XCTAssertFalse(app.staticTexts["demoBar"].exists)
        XCTAssertFalse(app.tabBars.firstMatch.exists)
        snap("demo/back-at-login")
    }

    /// Dark mode at an accessibility text size: the bar still shows its label and both buttons.
    func testDemoLeagueDarkWithLargeText() {
        let mode = setAppearance(.dark)
        launch(mode + ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        tap(app.buttons["enterDemo"])
        XCTAssertTrue(app.buttons["demoStaff"].waitForExistence(timeout: 5))
        assertAppearance(.dark)
        snap("demodark/chooser")
        tap(app.buttons["demoStaff"])
        XCTAssertTrue(app.buttons["demoStep-checkIn"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["demoSwitchSide"].isHittable)
        XCTAssertTrue(app.buttons["exitDemo"].isHittable)
        assertAppearance(.dark)
        snap("demodark/staff-home")
        app.buttons["demoSwitchSide"].tap()
        XCTAssertTrue(app.buttons["demoStep-journey"].waitForExistence(timeout: 5))
        snap("demodark/player-home")
    }
}

extension LeagueFlowUITests {
    private func probe(_ args: [String], real: Bool = false, zombies: Bool = false, detail: Bool = false) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting"] + args
        if zombies { app.launchEnvironment["NSZombieEnabled"] = "YES" }
        app.launch()
        if !real {
            if !args.contains("-xDirect") { tap(app.buttons["enterDemo"]) }
            XCTAssertTrue(app.buttons["demoPlayer"].waitForExistence(timeout: 5))
            app.buttons["demoPlayer"].tap()
        }
        XCTAssertTrue(app.tabBars.buttons["Profile"].waitForExistence(timeout: 20))
        for _ in 0..<2 {
            openTab("Profile")
            tap(app.buttons[detail ? "Player Overview" : "Rank Timeline"])
            if detail { sleep(2) } else { XCTAssertTrue(app.staticTexts["Rank Changes"].waitForExistence(timeout: 5)) }
            app.navigationBars.buttons.element(boundBy: 0).tap()
            sleep(3)
            XCTAssertEqual(app.state, .runningForeground)
            XCTAssertTrue(app.buttons["Rank Timeline"].waitForExistence(timeout: 5))
        }
    }
    func testXVerbatim() { probe(["-xVerbatim"]) }
    func testXRealLongReset() { probe(["-loadSampleLeague", "-loginAs", "rookie_jen", "-xReset"], real: true) }
    func testXRealLongResetVerbatim() { probe(["-loadSampleLeague", "-loginAs", "rookie_jen", "-xReset", "-xVerbatim"], real: true) }
    func testXRealShortReset() { probe(["-loadSampleLeague", "-loginAs", "jaylen_w", "-xReset"], real: true) }
    func testXRealLong() { probe(["-loadSampleLeague", "-loginAs", "rookie_jen"], real: true) }
    func testXHomeSwitch() {
        launch(["-xVerbatim"])
        tap(app.buttons["enterDemo"])
        app.buttons["demoPlayer"].tap()
        for _ in 0..<4 {
            XCTAssertTrue(app.staticTexts["Welcome, demo_jordan!"].waitForExistence(timeout: 20) || app.staticTexts["Welcome, demo_coach!"].exists)
            app.buttons["demoSwitchSide"].tap()
            sleep(3)
            XCTAssertEqual(app.state, .runningForeground)
        }
    }
    func testXZombies() { probe([], zombies: true) }
}
