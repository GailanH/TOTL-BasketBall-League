import XCTest
import SwiftUI
import CoreData
@testable import Project_Comp_B

/// Checks the brand's fonts and colors, and renders the screens UI tests can't reach (waiver
/// gate, data recovery) plus the main ones at a large text size. Renders are attached to the
/// results, so CI publishes them with the UI-test screenshots.
@MainActor
final class BrandTests: XCTestCase {

    func testBrandFontsAreRegistered() {
        for name in ["Anton-Regular", "BarlowCondensed-Medium", "BarlowCondensed-SemiBold", "BarlowCondensed-Bold"] {
            XCTAssertNotNil(UIFont(name: name, size: 12), "\(name) isn't in the app")
        }
    }

    /// 4.5:1 for every text color on both surfaces, in light and dark.
    func testTextColorsAreReadable() throws {
        for style in [UIUserInterfaceStyle.light, .dark] {
            for surface in ["AppBackground", "BrandCard"] {
                for text in ["BrandText", "BrandTextMuted", "BrandPositive", "BrandNegative", "BrandWarning", "AccentColor"] {
                    let ratio = contrast(try color(text, style), try color(surface, style))
                    XCTAssertGreaterThanOrEqual(ratio, 4.5, "\(text) on \(surface), \(style == .dark ? "dark" : "light")")
                }
            }
        }
    }

    func testTierBadgesAreReadable() {
        for tier in RankSystem.allRankNames {
            let ratio = contrast(UIColor(TOTLColor.onTier(tier)), UIColor(TOTLColor.tier(tier)))
            XCTAssertGreaterThanOrEqual(ratio, 4.5, tier)
        }
    }

    func testRenderWaiverGateAndRecovery() throws {
        let context = PersistenceController(inMemory: true).container.viewContext
        let player = Player(context: context)
        player.username = "new_player"
        for style in [UIUserInterfaceStyle.light, .dark] {
            try render(WaiverGateView(player: player, onAccepted: {}, onLogout: {})
                .environment(\.managedObjectContext, context), "waiver-gate", style)
            try render(DataRecoveryView(message: "The model used to open the store is incompatible.", onRecovered: {}),
                       "data-recovery", style)
        }
    }

    func testRenderMainScreensAtLargeText() throws {
        let context = PersistenceController(inMemory: true).container.viewContext
        _ = SampleLeague.load(in: context)
        let request: NSFetchRequest<Player> = Player.fetchRequest()
        request.predicate = NSPredicate(format: "username == %@", "jaylen_w")
        let player = try XCTUnwrap(context.fetch(request).first)
        let store: GameNightStore = CoreDataGameNightStore(context: context)
        let night = try XCTUnwrap(store.upcomingGameNights(now: Date()).first)

        func show<V: View>(_ view: V, _ name: String) throws {
            try render(NavigationStack { view }
                .environment(\.managedObjectContext, context)
                .environment(\.gameNightStore, store)
                .environment(\.dynamicTypeSize, .accessibility2), name, .light)
        }
        try show(HomeView(player: player), "home")
        try show(LeaderboardView(viewer: player), "leaderboard")
        try show(RankHistoryTimelineView(player: player), "rank-timeline")
        try show(GameNightDetailView(nightID: night.id, viewer: NightViewer(player)), "night-detail")
        try show(ProfileView(player: player, onLogout: {}), "profile")
    }

    // MARK: Helpers

    private func render<V: View>(_ view: V, _ name: String, _ style: UIUserInterfaceStyle) throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.overrideUserInterfaceStyle = style
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
        RunLoop.main.run(until: Date().addingTimeInterval(0.8))
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            _ = window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        window.isHidden = true
        let attachment = XCTAttachment(image: image)
        attachment.name = "render-\(name)-\(style == .dark ? "dark" : "light")"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func color(_ name: String, _ style: UIUserInterfaceStyle) throws -> UIColor {
        let traits = UITraitCollection(userInterfaceStyle: style)
        return try XCTUnwrap(UIColor(named: name, in: .main, compatibleWith: traits), name).resolvedColor(with: traits)
    }

    private func contrast(_ a: UIColor, _ b: UIColor) -> Double {
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    private func luminance(_ color: UIColor) -> Double {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        func linear(_ c: CGFloat) -> Double { c <= 0.03928 ? Double(c) / 12.92 : pow((Double(c) + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }
}
