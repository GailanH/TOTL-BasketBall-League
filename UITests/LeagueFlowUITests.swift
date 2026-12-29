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

    /// Any element with this accessibility identifier.
    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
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

        XCTAssertTrue(element("resultTitle").waitForExistence(timeout: 5), "No result screen after submitting")
        XCTAssertEqual(element("resultTitle").label, "Team A wins")
        XCTAssertEqual(element("resultScore").label, "Team A 24, Team B 18")
        snap("game/result-screen")
        // Exact changes: MVP on the winning team, SVP on the losing team, doubled placement RP,
        // one rank-up and one rank-down.
        XCTAssertTrue(element("result-jordan_g").label.hasPrefix("jordan_g, MVP, Plus 21 RP, up to Gold I,"), element("result-jordan_g").label)
        XCTAssertTrue(element("result-newbie_p").label.hasPrefix("newbie_p, Plus 30 RP, placement,"), element("result-newbie_p").label)
        XCTAssertTrue(element("result-maya_r").label.hasPrefix("maya_r, SVP, Minus 2 RP,"), element("result-maya_r").label)
        XCTAssertTrue(element("result-dre_w").label.hasPrefix("dre_w, Minus 25 RP, down to Bronze I,"), element("result-dre_w").label)
        app.buttons["resultDone"].tap()
        XCTAssertTrue(app.buttons["resultDone"].waitForNonExistence(timeout: 5), "Result screen didn't close")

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
        XCTAssertTrue(element("resultTitle").waitForExistence(timeout: 5), "No result screen")
        XCTAssertEqual(element("resultTitle").label, "Team A wins")
        for name in players { XCTAssertTrue(element("result-\(name)").exists, "\(name) isn't in the result") }
        app.buttons["resultDone"].tap()

        XCTAssertTrue(app.navigationBars["Roster"].waitForExistence(timeout: 5), "Didn't return to the roster")
        XCTAssertTrue(find(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'played 1'")).firstMatch),
                      "Roster doesn't show games played tonight")
        snap("roster/after-game")
    }

    // MARK: Live scorekeeper

    /// Opens the sample kickoff night's roster as staff, checks players in, suggests teams and
    /// starts scoring live.
    private func startLiveGame(_ players: [String]) {
        launch(["-seedDemoData", "-loadSampleLeague", "-loginAs", "coach_demo"])
        XCTAssertTrue(app.staticTexts["Welcome, coach_demo!"].waitForExistence(timeout: 10))
        openTab("Staff")
        tap(app.buttons["Game Nights"])
        tap(element("manageNightRow"))
        XCTAssertTrue(app.navigationBars["Roster"].waitForExistence(timeout: 5))
        for name in players { tap(app.buttons["checkIn-\(name)"]) }
        tap(app.buttons["selectAllCheckedIn"])
        tap(app.buttons["suggestTeams"])
        tap(app.buttons["scoreLive"])
        XCTAssertTrue(app.buttons["undoEvent"].waitForExistence(timeout: 5), "Scorekeeper didn't open")
    }

    private func score(_ stat: String, for player: String, file: StaticString = #filePath, line: UInt = #line) {
        app.buttons["livePlayer-\(player)"].tap()
        XCTAssertTrue(app.buttons["stat-\(stat)"].isEnabled, "Stat pad is off after picking \(player)", file: file, line: line)
        app.buttons["stat-\(stat)"].tap()
    }

    /// Roster → Score It Live → events → undo → a tie can't be submitted → fix a line → submit →
    /// result → back on the roster.
    func testScoreGameLiveFromRoster() {
        // Suggested teams: marcus_j and dev_o (A) v tasha_b and kev_m (B).
        startLiveGame(["marcus_j", "tasha_b", "dev_o", "kev_m"])
        XCTAssertEqual(app.buttons["livePlayer-marcus_j"].label, "marcus_j, Team A")
        XCTAssertEqual(app.buttons["livePlayer-tasha_b"].label, "tasha_b, Team B")
        XCTAssertFalse(app.buttons["stat-two"].isEnabled, "A stat needs a player first")
        XCTAssertFalse(app.buttons["undoEvent"].isEnabled)
        for id in ["livePlayer-marcus_j", "stat-one", "stat-steal", "undoEvent"] {
            XCTAssertGreaterThanOrEqual(app.buttons[id].frame.height, 56, "\(id) is too small to hit courtside")
        }
        snap("live/start")

        tap(app.buttons["liveClock"])
        score("two", for: "marcus_j")
        score("rebound", for: "marcus_j")
        score("three", for: "tasha_b")
        score("assist", for: "kev_m")
        score("two", for: "dev_o")
        XCTAssertEqual(element("liveScore-A").label, "Team A 4")
        XCTAssertEqual(element("liveScore-B").label, "Team B 3")

        // Credited to the wrong player: undo takes exactly that back.
        score("three", for: "dev_o")
        XCTAssertEqual(element("liveScore-A").label, "Team A 7")
        app.buttons["undoEvent"].tap()
        XCTAssertEqual(element("liveScore-A").label, "Team A 4")
        XCTAssertEqual(app.buttons["livePlayer-dev_o"].value as? String, "2 points, 0 rebounds, 0 assists, 0 blocks, 0 steals")
        app.buttons["livePlayer-kev_m"].tap()
        snap("live/player-selected")
        app.buttons["stat-one"].tap()

        // 4-4: a tie can't be submitted.
        app.buttons["finishLiveGame"].tap()
        XCTAssertTrue(element("reviewOutcome").waitForExistence(timeout: 5))
        XCTAssertEqual(element("reviewOutcome").label, "Tied")
        XCTAssertFalse(app.buttons["submitLiveGame"].isEnabled, "A tied game must not be submittable")
        snap("live/review-tied")

        // Fix a missed free throw on the box score.
        tap(app.buttons["reviewLine-marcus_j"])
        app.buttons["plus-points"].tap()
        snap("live/line-editor")
        app.buttons["saveLine"].tap()
        XCTAssertTrue(app.buttons["saveLine"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(element("reviewOutcome").label, "Team A wins")
        snap("live/review")
        app.buttons["submitLiveGame"].tap()

        XCTAssertTrue(element("resultTitle").waitForExistence(timeout: 5), "No result screen")
        XCTAssertEqual(element("resultTitle").label, "Team A wins")
        XCTAssertEqual(element("resultScore").label, "Team A 5, Team B 4")
        XCTAssertTrue(element("result-marcus_j").label.contains("3 points, 1 rebound,"), element("result-marcus_j").label)
        let labels = ["marcus_j", "tasha_b", "dev_o", "kev_m"].map { element("result-\($0)").label }
        XCTAssertEqual(labels.filter { $0.contains("MVP") }.count, 1, "\(labels)")
        XCTAssertEqual(labels.filter { $0.contains("SVP") }.count, 1, "\(labels)")
        snap("live/result")
        app.buttons["resultDone"].tap()

        XCTAssertTrue(app.navigationBars["Roster"].waitForExistence(timeout: 5), "Didn't return to the roster")
        XCTAssertFalse(app.buttons["resumeLiveGame"].exists, "A submitted game must not be offered again")
        XCTAssertTrue(find(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'played 1'")).firstMatch),
                      "Roster doesn't show the live game")
        snap("live/roster-after")
    }

    /// The app is killed mid-game: the next launch offers the game with everything logged.
    func testLiveGameSurvivesTheAppBeingKilled() {
        startLiveGame(["marcus_j", "tasha_b", "dev_o", "kev_m", "rico_s", "jaylen_w", "bree_c", "omar_h", "nina_p", "tyler_r"])
        snap("live5/five-on-five")
        for (stat, player) in [("three", "marcus_j"), ("two", "tasha_b"), ("rebound", "nina_p"), ("steal", "omar_h")] {
            score(stat, for: player)
        }
        let scoreA = element("liveScore-A").label, scoreB = element("liveScore-B").label
        app.terminate()

        // The argument also turns on projected RP, to see it in the screenshots.
        launch(["-seedDemoData", "-loadSampleLeague", "-loginAs", "coach_demo", "-keepLiveGames",
                "-liveScorer.showProjectedRP", "YES"])
        let alert = app.alerts["Unfinished game"]
        XCTAssertTrue(alert.waitForExistence(timeout: 10), "The unfinished game wasn't offered")
        snap("live5/resume-offer")
        alert.buttons["Resume Game"].tap()
        XCTAssertTrue(app.buttons["undoEvent"].waitForExistence(timeout: 5), "The game didn't reopen")
        XCTAssertEqual(element("liveScore-A").label, scoreA)
        XCTAssertEqual(element("liveScore-B").label, scoreB)
        XCTAssertTrue((app.buttons["livePlayer-omar_h"].value as? String ?? "").contains("1 steal"))
        snap("live5/resumed-projected-rp")

        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(1)
        snap("live5/landscape")
        XCUIDevice.shared.orientation = .portrait
        sleep(1)

        // Leaving keeps it, under Staff → Live Games.
        app.buttons["leaveLiveGame"].tap()
        tap(app.buttons["Save and Leave"].firstMatch)
        XCTAssertTrue(app.staticTexts["Welcome, coach_demo!"].waitForExistence(timeout: 5))
        openTab("Staff")
        tap(app.buttons["Live Games"])
        XCTAssertTrue(element("resumeLiveGame").waitForExistence(timeout: 5), "The saved game isn't on Live Games")
        snap("live5/live-games")
    }

    // MARK: Result reveal

    /// bree_c's last sample game was an MVP win that moved them up to Silver II. The reveal shows
    /// once, and can be replayed.
    func testPlayerOpensAppToResultReveal() {
        launch(["-loadSampleLeague", "-loginAs", "bree_c", "-showResultReveal", "1"])
        XCTAssertTrue(app.buttons["revealContinue"].waitForExistence(timeout: 10), "No reveal for an unseen game")
        XCTAssertEqual(element("revealOutcome").label, "Win")
        XCTAssertEqual(element("revealStats").label, "13 points, 6 rebounds, 4 assists, 1 block, 2 steals")
        XCTAssertEqual(element("revealMeter").label, "Plus 28 RP. Silver II, 327 RP.")
        sleep(3)  // let the count finish
        XCTAssertEqual(element("revealRank").label, "Ranked up to Silver II")
        snap("reveal/rank-up")
        app.buttons["revealContinue"].tap()
        XCTAssertTrue(app.buttons["revealContinue"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Welcome, bree_c!"].waitForExistence(timeout: 5))
        snap("reveal/home-after")

        // Coming back to the app doesn't show it again.
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.staticTexts["Welcome, bree_c!"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["revealContinue"].waitForExistence(timeout: 2), "The same game was revealed twice")

        tap(app.buttons["replayLatestResult"])
        XCTAssertTrue(app.buttons["revealContinue"].waitForExistence(timeout: 5), "Replay didn't open")
        XCTAssertEqual(element("revealMeter").label, "Plus 28 RP. Silver II, 327 RP.")
        app.buttons["revealContinue"].tap()
    }

    /// A loss that costs a tier, and several unseen games at once.
    func testRevealForALossAndForSeveralGames() {
        launch(["-loadSampleLeague", "-loginAs", "dev_o", "-showResultReveal", "1"])
        XCTAssertTrue(app.buttons["revealContinue"].waitForExistence(timeout: 10))
        XCTAssertEqual(element("revealOutcome").label, "Loss")
        XCTAssertEqual(element("revealMeter").label, "Minus 22 RP. Diamond III, 588 RP.")
        sleep(3)
        XCTAssertEqual(element("revealRank").label, "Now Diamond III. 13 RP to get back to Diamond II.")
        snap("reveal2/loss")
        app.terminate()

        launch(["-loadSampleLeague", "-loginAs", "nina_p", "-showResultReveal", "3"])
        XCTAssertTrue(app.buttons["revealContinue"].waitForExistence(timeout: 10))
        XCTAssertEqual(element("revealOutcome").label, "3 games: 2 won, 1 lost")
        XCTAssertEqual(element("revealMeter").label, "Plus 27 RP. Silver II, 302 RP.")
        sleep(3)
        snap("reveal2/several-games")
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

    /// The demo's screens sit in a window of their own, below the demo bar. XCUITest can call
    /// title-bar buttons in that window "not hittable" even though they're in plain view, so this
    /// sends a real touch at the middle. If something did cover the button, the next step fails.
    private func touchTitleBar(_ button: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(button.waitForExistence(timeout: 5), "Missing: \(button)", file: file, line: line)
        XCTAssertGreaterThanOrEqual(button.frame.midY, app.buttons["exitDemo"].frame.maxY,
                                    "The demo bar covers it", file: file, line: line)
        button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        sleep(1)
    }

    private func goBackInDemo(file: StaticString = #filePath, line: UInt = #line) {
        touchTitleBar(app.navigationBars.buttons.element(boundBy: 0), file: file, line: line)
    }

    /// From the login screen with no account: RSVP as the player, find that RSVP as staff,
    /// record a game with the player in it, and leave.
    func testDemoLeagueBothSides() {
        launch([])
        tap(app.buttons["enterDemo"])
        XCTAssertTrue(app.buttons["demoPlayer"].waitForExistence(timeout: 5))
        snap("demo/chooser")

        // Player side: last game's result comes first.
        app.buttons["demoPlayer"].tap()
        XCTAssertTrue(app.buttons["revealContinue"].waitForExistence(timeout: 20), "No result reveal for the last game")
        XCTAssertEqual(element("revealOutcome").label, "Win")
        XCTAssertTrue(app.buttons["exitDemo"].isHittable, "The reveal covers the demo bar")
        sleep(3)  // let the count finish
        snap("demo/player-reveal")
        app.buttons["revealContinue"].tap()
        XCTAssertTrue(app.buttons["demoStep-journey"].waitForExistence(timeout: 20), "The demo league didn't open")
        XCTAssertTrue(app.staticTexts["demoBar"].exists)
        snap("demo/player-home")

        tap(app.buttons["demoStep-journey"])
        XCTAssertTrue(app.staticTexts["Rank Changes"].waitForExistence(timeout: 5))
        snap("demo/player-journey")
        goBackInDemo()

        // Again: closing the timeline used to crash for a player who had been Silver III.
        tap(app.buttons["demoStep-journey"])
        XCTAssertTrue(app.staticTexts["Rank Changes"].waitForExistence(timeout: 5))
        goBackInDemo()
        sleep(2)
        XCTAssertEqual(app.state, .runningForeground, "Closing the rank timeline crashed the app")

        tap(app.buttons["demoStep-rsvp"])
        tap(app.buttons["rsvpButton"])
        XCTAssertTrue(app.descendants(matching: .any)["rsvpState"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.alerts.firstMatch.waitForExistence(timeout: 1), "The demo must not ask for notifications")
        snap("demo/player-rsvp")
        goBackInDemo()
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
        touchTitleBar(app.buttons["editGameNight"])
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["exitDemo"].isHittable, "A sheet covers the demo bar")
        snap("demo/sheet-under-bar")
        touchTitleBar(app.buttons["Close"])
        tap(app.buttons["selectAllCheckedIn"])
        tap(app.buttons["suggestTeams"])
        XCTAssertTrue(find(app.descendants(matching: .any)["teamBalance"].firstMatch))
        snap("demo/staff-teams")
        tap(app.buttons["recordThisGame"])
        XCTAssertTrue(app.navigationBars["Record Game"].waitForExistence(timeout: 5))
        snap("demo/staff-record")
        tap(app.buttons["Submit Game"])
        XCTAssertTrue(element("resultTitle").waitForExistence(timeout: 5), "The filled-in game didn't record")
        XCTAssertTrue(element("result-demo_jordan").exists)
        snap("demo/staff-result")
        app.buttons["resultDone"].tap()
        XCTAssertTrue(app.navigationBars["Roster"].waitForExistence(timeout: 5))

        // Back to the login screen, with nobody logged in.
        app.buttons["exitDemo"].tap()
        XCTAssertTrue(app.buttons["enterDemo"].waitForExistence(timeout: 5), "Exit didn't return to login")
        XCTAssertFalse(app.staticTexts["demoBar"].exists)
        XCTAssertFalse(app.tabBars.firstMatch.exists)
        snap("demo/back-at-login")
    }

    /// Staff score a game live; the player it was for sees the result when switching sides.
    func testDemoLiveGameRevealsForThePlayer() {
        launch([])
        tap(app.buttons["enterDemo"])
        XCTAssertTrue(app.buttons["demoStaff"].waitForExistence(timeout: 5))
        app.buttons["demoStaff"].tap()
        XCTAssertTrue(app.buttons["demoStep-checkIn"].waitForExistence(timeout: 20))
        tap(app.buttons["demoStep-checkIn"])
        tap(app.buttons["checkIn-demo_jordan"])
        tap(app.buttons["selectAllCheckedIn"])
        tap(app.buttons["suggestTeams"])
        tap(app.buttons["scoreLive"])
        XCTAssertTrue(app.buttons["undoEvent"].waitForExistence(timeout: 5), "Scorekeeper didn't open")
        XCTAssertTrue(app.buttons["exitDemo"].isHittable, "The scorekeeper covers the demo bar")
        for _ in 0..<5 { score("three", for: "demo_jordan") }
        snap("demolive/scoring")
        app.buttons["finishLiveGame"].tap()
        XCTAssertTrue(app.buttons["submitLiveGame"].waitForExistence(timeout: 5))
        app.buttons["submitLiveGame"].tap()
        XCTAssertTrue(app.buttons["resultDone"].waitForExistence(timeout: 5), "No result screen")
        snap("demolive/result")
        app.buttons["resultDone"].tap()
        XCTAssertTrue(app.navigationBars["Roster"].waitForExistence(timeout: 5))

        app.buttons["demoSwitchSide"].tap()
        XCTAssertTrue(app.buttons["revealContinue"].waitForExistence(timeout: 10), "The live game wasn't revealed")
        sleep(3)
        XCTAssertEqual(element("revealRank").label, "Ranked up to Gold III")
        snap("demolive/player-reveal")
        app.buttons["revealContinue"].tap()
        XCTAssertTrue(app.buttons["demoStep-journey"].waitForExistence(timeout: 5))
        snap("demolive/player-home-after")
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
        XCTAssertTrue(app.buttons["revealContinue"].waitForExistence(timeout: 5))
        sleep(3)
        snap("demodark/player-reveal")
        app.buttons["revealContinue"].tap()
        XCTAssertTrue(app.buttons["demoStep-journey"].waitForExistence(timeout: 5))
        snap("demodark/player-home")
    }
}
