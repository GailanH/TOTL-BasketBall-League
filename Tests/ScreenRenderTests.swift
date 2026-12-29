import XCTest
import SwiftUI
import CoreData
@testable import Project_Comp_B

/// Draws the scorekeeper and result screens at the size of the smallest supported iPhone (CI's
/// simulator is a large one) and in dark mode, and attaches them for review.
@MainActor
final class ScreenRenderTests: XCTestCase {

    /// iPhone SE, less its status bar.
    private let small = CGSize(width: 375, height: 647)

    private func render<Content: View>(_ name: String, _ view: Content, size: CGSize, dark: Bool = false,
                                       textSize: DynamicTypeSize = .large, wait: TimeInterval = 0.6) throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        // Away from the screen's edges, so the simulator's own notch and home bar don't count.
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: CGPoint(x: 5, y: 90), size: size)
        window.overrideUserInterfaceStyle = dark ? .dark : .light
        let host = UIHostingController(rootView: view.dynamicTypeSize(textSize))
        window.rootViewController = host
        window.isHidden = false
        // The size is already the usable area: cancel the simulator's own notch and home bar.
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))  // insets arrive with the first layout
        let insets = host.view.safeAreaInsets
        host.additionalSafeAreaInsets = UIEdgeInsets(top: -insets.top, left: 0, bottom: -insets.bottom, right: 0)
        defer { window.isHidden = true }
        RunLoop.main.run(until: Date().addingTimeInterval(wait))

        XCTAssertEqual(host.view.safeAreaInsets.top, 0, accuracy: 1, "The notch still takes space, so this isn't a small phone")
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        XCTAssertEqual(image.size, size)
        let attachment = XCTAttachment(image: image)
        attachment.name = "render-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func fiveOnFive() throws -> LiveGame {
        let names = ["marcus_j", "dev_o", "rico_s", "nina_p", "longest_username_20", "tasha_b", "kev_m", "jaylen_w", "bree_c", "omar_h"]
        var game = LiveGame(gameNumber: 3, players: names.enumerated().map { index, name in
            LivePlayer(username: name, team: index < 5 ? .a : .b, rankPoints: 700 - Int64(index) * 40, isPlacement: false)
        }, target: 21)
        for (index, name) in names.enumerated() {
            for stat in LiveStat.allCases.prefix(3 + index % 4) { try game.add(stat, to: name) }
        }
        return game
    }

    func testScorekeeperOnASmallPhone() throws {
        let game = try fiveOnFive()
        try render("scorer-small-5v5", LiveScorerView(game: game), size: small)
        try render("scorer-small-5v5-dark", LiveScorerView(game: game), size: small, dark: true)
        var threes = LiveGame(players: Array(game.players(on: .a).prefix(3) + game.players(on: .b).prefix(3)), target: 21)
        try threes.add(.three, to: "marcus_j")
        try render("scorer-small-3v3", LiveScorerView(game: threes), size: small)
        try render("scorer-small-5v5-large-text", LiveScorerView(game: game), size: small, textSize: .accessibility3)
    }

    func testResultScreens() throws {
        func line(_ name: String, _ team: Team, _ award: Award?, _ delta: Int64, _ after: Int64, placement: Bool = false) -> GameResult.Line {
            GameResult.Line(username: name, team: team, stats: StatLine(points: team == .a ? 7 : 5, rebounds: 4, assists: 2, blocks: 1, steals: 1),
                            award: award, rpDelta: delta, rpAfter: after, isPlacement: placement, placementGamesLeft: placement ? 2 : 0)
        }
        let result = GameResult(id: UUID(), winner: .a, lines: [
            line("bree_c", .a, .mvp, 28, 327), line("nina_p", .a, nil, 21, 302), line("rookie_ray", .a, nil, 30, 180, placement: true),
            line("dev_o", .b, nil, -22, 588), line("jaylen_w", .b, .svp, -11, 525), line("rico_s", .b, nil, -20, 452)
        ], underdogBonus: 5)
        try render("result-small", GameResultView(result: result) {}, size: small)
        try render("result-small-dark", GameResultView(result: result) {}, size: small, dark: true)

        let game = ResultReveal.GameLine(id: UUID(), date: Date(), won: true, award: .mvp,
                                         stats: StatLine(points: 13, rebounds: 6, assists: 4, blocks: 1, steals: 2),
                                         rpDelta: 28, isPlacement: false, teamScore: 21, opponentScore: 17)
        let reveal = ResultReveal(games: [game], rpAfter: 327, placementGamesLeft: 0)
        try render("reveal-small", ResultRevealView(reveal: reveal) {}, size: small, wait: 3.2)
        try render("reveal-small-dark", ResultRevealView(reveal: reveal) {}, size: small, dark: true, wait: 3.2)
        try render("reveal-small-large-text", ResultRevealView(reveal: reveal) {}, size: small, textSize: .accessibility3, wait: 3.2)
        try render("reveal-midway", ResultRevealView(reveal: reveal) {}, size: small, wait: 1.2)

        let season = ResultReveal(games: [], rpAfter: 301, placementGamesLeft: 5, seasonStart: .init(
            name: "Season 2", rank: "Silver II", rankPoints: 301, lastFinish: "Season 1: finished #3 of 14, Gold II, 480 RP."))
        try render("reveal-season", ResultRevealView(reveal: season) {}, size: small)
    }
}
