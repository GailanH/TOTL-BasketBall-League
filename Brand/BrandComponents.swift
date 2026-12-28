import SwiftUI
import UIKit

// Shared pieces built on Theme.swift. Uppercase brand text sets its accessibility label to the
// original string, so VoiceOver (and UI tests) read "Rank Changes", not "RANK CHANGES".

// MARK: Navigation, tab and segmented bars

/// Brand fonts and colors for the UIKit-backed bars. Called once at app start. Every color is a
/// named asset, so the bars follow light and dark by themselves.
enum BrandAppearance {
    static func apply() {
        #if DEBUG
        forceDarkModeIfTesting()
        #endif
        let text = UIColor(named: "BrandText") ?? .label
        let muted = UIColor(named: "BrandTextMuted") ?? .secondaryLabel
        let page = UIColor(named: "AppBackground") ?? .systemBackground
        let card = UIColor(named: "BrandCard") ?? .secondarySystemBackground
        let hairline = UIColor(named: "BrandHairline") ?? .separator
        let accent = UIColor(named: "AccentColor") ?? .tintColor

        func navigationBar(shadow: UIColor) -> UINavigationBarAppearance {
            let nav = UINavigationBarAppearance()
            nav.configureWithOpaqueBackground()
            nav.backgroundColor = page
            nav.shadowColor = shadow
            nav.titleTextAttributes = [.font: font("BarlowCondensed-Bold", 22, .headline, max: 28), .foregroundColor: text]
            let bar = UIBarButtonItemAppearance()
            bar.normal.titleTextAttributes = [.font: font("BarlowCondensed-SemiBold", 20, .body, max: 26)]
            nav.buttonAppearance = bar
            nav.backButtonAppearance = bar
            nav.doneButtonAppearance = bar
            nav.largeTitleTextAttributes = [.font: font("BarlowCondensed-Bold", 40, .largeTitle, max: 56), .foregroundColor: text]
            return nav
        }
        UINavigationBar.appearance().standardAppearance = navigationBar(shadow: hairline)
        UINavigationBar.appearance().compactAppearance = navigationBar(shadow: hairline)
        UINavigationBar.appearance().scrollEdgeAppearance = navigationBar(shadow: .clear)

        // Alert and dialog buttons.
        UIView.appearance(whenContainedInInstancesOf: [UIAlertController.self]).tintColor = accent

        let tab = UITabBarAppearance()
        tab.configureWithOpaqueBackground()
        tab.backgroundColor = card
        tab.shadowColor = hairline
        for item in [tab.stackedLayoutAppearance, tab.inlineLayoutAppearance, tab.compactInlineLayoutAppearance] {
            let font = UIFont(name: "BarlowCondensed-SemiBold", size: 13) ?? .systemFont(ofSize: 11, weight: .semibold)
            item.normal.iconColor = muted
            item.normal.titleTextAttributes = [.font: font, .foregroundColor: muted]
            item.selected.iconColor = accent
            item.selected.titleTextAttributes = [.font: font, .foregroundColor: accent]
        }
        UITabBar.appearance().standardAppearance = tab
        UITabBar.appearance().scrollEdgeAppearance = tab

        let segments = UISegmentedControl.appearance()
        let segmentFont = font("BarlowCondensed-SemiBold", 17, .subheadline, max: 22)
        segments.backgroundColor = card
        segments.selectedSegmentTintColor = text
        segments.setTitleTextAttributes([.font: segmentFont, .foregroundColor: text], for: .normal)
        segments.setTitleTextAttributes([.font: segmentFont, .foregroundColor: page], for: .selected)
    }

    #if DEBUG
    /// UI tests only: `-uiTesting -forceDarkMode` shows the app as it looks when the phone is in
    /// dark mode, for simulators that ignore a test's request to switch.
    private static var darkModeObserver: NSObjectProtocol?
    private static func forceDarkModeIfTesting() {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("-uiTesting"), arguments.contains("-forceDarkMode"), darkModeObserver == nil else { return }
        darkModeObserver = NotificationCenter.default.addObserver(
            forName: UIWindow.didBecomeVisibleNotification, object: nil, queue: .main
        ) { note in
            (note.object as? UIWindow)?.overrideUserInterfaceStyle = .dark
        }
    }
    #endif

    private static func font(_ name: String, _ size: CGFloat, _ style: UIFont.TextStyle, max: CGFloat) -> UIFont {
        let base = UIFont(name: name, size: size) ?? .systemFont(ofSize: size, weight: .bold)
        return UIFontMetrics(forTextStyle: style).scaledFont(for: base, maximumPointSize: max)
    }
}

// MARK: Screens

extension View {
    /// The page background behind a whole screen.
    func brandScreen() -> some View {
        background(TOTLColor.background.ignoresSafeArea())
    }

    /// Keeps scrolling content from showing through the status bar on screens with no title bar.
    func brandStatusBarCover() -> some View {
        overlay(alignment: .top) {
            TOTLColor.background.frame(height: 0).ignoresSafeArea(edges: .top)
        }
    }

    /// Condensed type for a text button in a title bar.
    func brandToolbarButton() -> some View {
        font(TOTLFont.label(20, relativeTo: .body))
    }

    /// A text field on the page or a card: 48 points tall, card fill, clear outline.
    func brandField() -> some View {
        textFieldStyle(.plain)
            .foregroundColor(TOTLColor.text)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
            .background(TOTLColor.card)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(TOTLColor.textMuted.opacity(0.7), lineWidth: 1))
    }

    /// The main action inside a form: a full-width orange button on the page, not on a card row.
    func brandFormAction() -> some View {
        buttonStyle(.brandPrimary)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
    }

    /// The main action when `primary`, otherwise outlined.
    @ViewBuilder
    func brandButton(primary: Bool) -> some View {
        if primary { buttonStyle(.brandPrimary) } else { buttonStyle(.brandSecondary) }
    }
}

/// A `Form` on the page background with card-colored rows.
struct BrandForm<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        Form {
            Group { content }.listRowBackground(TOTLColor.card)
        }
        .scrollContentBackground(.hidden)
        .toggleStyle(SwitchToggleStyle(tint: TOTLColor.positive))
        .brandScreen()
    }
}

/// A `List` on the page background with card-colored rows.
struct BrandList<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        List {
            Group { content }.listRowBackground(TOTLColor.card)
        }
        .scrollContentBackground(.hidden)
        .brandScreen()
    }
}

// MARK: Text

/// Uppercase section heading.
struct BrandHeading: View {
    let text: String
    var size: CGFloat = 24
    init(_ text: String, size: CGFloat = 24) { self.text = text; self.size = size }

    var body: some View {
        Text(text).brandHeading(size)
            .accessibilityLabel(text)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Small uppercase label above a title or number.
struct BrandEyebrow: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).brandEyebrow().accessibilityLabel(text)
    }
}

/// Header of a form or list section.
struct BrandSectionHeader: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(TOTLFont.label(15, relativeTo: .footnote)).textCase(.uppercase).tracking(1.4)
            .foregroundColor(TOTLColor.textMuted)
            .accessibilityLabel(text)
    }
}

/// Explanation under a form or list section.
struct BrandSectionFooter: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.footnote).foregroundColor(TOTLColor.textMuted)
    }
}

/// The label of a `.brandPrimary` or `.brandSecondary` button. The button style shows its text
/// in uppercase, which would also change what VoiceOver reads; this keeps the spoken label as
/// written.
struct BrandLabel: View {
    let title: String
    let systemImage: String?
    init(_ title: String, systemImage: String? = nil) { self.title = title; self.systemImage = systemImage }

    var body: some View {
        HStack(spacing: 8) {
            if let systemImage { Image(systemName: systemImage).accessibilityHidden(true) }
            Text(title.uppercased())
                .multilineTextAlignment(.center)
                .accessibilityLabel(title)
        }
        .textCase(nil)
    }
}

extension Text {
    /// Placeholder text dark enough to read (the system's is about 2:1 on cream).
    static func brandPrompt(_ text: String) -> Text { Text(text).foregroundColor(TOTLColor.textMuted) }
}

/// A one-line outcome message: saved, or what went wrong.
struct BrandMessage: View {
    let text: String
    var isError = true

    var body: some View {
        Label(text, systemImage: isError ? "xmark.circle.fill" : "checkmark.circle.fill")
            .font(.subheadline)
            .foregroundColor(isError ? TOTLColor.negative : TOTLColor.positive)
    }
}

/// A short state tag ("Full", "You're in", "Late", "MVP").
struct BrandTag: View {
    let text: String
    var color: Color = TOTLColor.textMuted
    /// Filled tags are for awards and "You".
    var filled = false

    var body: some View {
        Text(text)
            .font(TOTLFont.label(14)).textCase(.uppercase).tracking(0.8)
            .foregroundColor(filled ? TOTLColor.background : color)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(filled ? TOTLColor.text : color.opacity(0.13))
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .accessibilityLabel(text)
    }
}

/// Icon and title for menu rows: quiet icon, condensed title.
struct BrandRowLabelStyle: LabelStyle {
    @ScaledMetric(relativeTo: .body) private var iconWidth: CGFloat = 28

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.icon.foregroundColor(TOTLColor.textMuted).frame(width: iconWidth)
            configuration.title
                .font(TOTLFont.label(20, relativeTo: .body)).tracking(0.3)
                .foregroundColor(TOTLColor.text)
        }
        .frame(minHeight: 36)
    }
}

// MARK: Numbers

/// A label over an Anton number.
struct StatBlock: View {
    let label: String
    let value: String
    var color: Color = TOTLColor.text
    var size: CGFloat = 24

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(TOTLFont.label(13)).textCase(.uppercase).tracking(0.8)
                .foregroundColor(TOTLColor.textMuted)
            Text(value)
                .font(TOTLFont.display(size, relativeTo: .title2))
                .foregroundColor(color)
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(value)")
    }
}

/// Stat blocks in one row that wraps to more rows at large text sizes.
struct StatStrip: View {
    struct Item: Identifiable {
        let label: String
        let value: String
        var color: Color = TOTLColor.text
        var id: String { label }
    }
    let items: [Item]
    var size: CGFloat = 24
    @ScaledMetric(relativeTo: .title2) private var minimumWidth: CGFloat = 52

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: minimumWidth), spacing: 8, alignment: .leading)],
                  alignment: .leading, spacing: 10) {
            ForEach(items) { StatBlock(label: $0.label, value: $0.value, color: $0.color, size: size) }
        }
    }
}

enum RPText {
    /// "+20", "−17"
    static func signed(_ value: Int64) -> String {
        value >= 0 ? "+\(value)" : "−\(abs(value))"
    }
    static func color(_ value: Int64) -> Color { value >= 0 ? TOTLColor.positive : TOTLColor.negative }
}

/// "+20 RP" in Anton, colored by outcome.
struct RPDelta: View {
    let value: Int64
    var size: CGFloat = 20

    var body: some View {
        Text("\(RPText.signed(value)) RP")
            .font(TOTLFont.display(size, relativeTo: .title3))
            .foregroundColor(RPText.color(value))
            .lineLimit(1).fixedSize()
            .accessibilityLabel("\(value >= 0 ? "Plus" : "Minus") \(abs(value)) RP")
    }
}

// MARK: Rank

/// Progress through a tier, filled in the tier's color. The outline keeps the pale tiers
/// readable on cream, and Elite uses the text color so it shows on ink.
struct TierProgressLine: View {
    let rankName: String
    let progress: Double
    var height: CGFloat = 10

    private var fill: Color { rankName.hasPrefix("Elite") ? TOTLColor.text : TOTLColor.tier(rankName) }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Rectangle().fill(TOTLColor.hairline)
                Rectangle().fill(fill).frame(width: proxy.size.width * min(1, max(0, progress)))
            }
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 2))
        .overlay(RoundedRectangle(cornerRadius: 2).stroke(TOTLColor.textMuted.opacity(0.6), lineWidth: 1))
        .accessibilityHidden(true)
    }
}

/// Placement games played so far, one block each.
struct PlacementBlocks: View {
    let remaining: Int16

    var body: some View {
        let total = Int(CompetitiveRules.placementGames)
        let played = max(0, total - Int(remaining))
        HStack(spacing: 5) {
            ForEach(0..<total, id: \.self) { index in
                RoundedRectangle(cornerRadius: 2)
                    .fill(index < played ? TOTLColor.text : TOTLColor.hairline)
                    .overlay(RoundedRectangle(cornerRadius: 2).stroke(TOTLColor.textMuted.opacity(0.6), lineWidth: 1))
                    .frame(height: 10)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(played) of \(total) placement games played")
    }
}

/// A player's photo, or their initial on a plain tile.
struct PlayerAvatar: View {
    let username: String?
    let imageData: Data?
    var size: CGFloat = 40

    var body: some View {
        Group {
            if let imageData, let image = UIImage(data: imageData) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    TOTLColor.hairline
                    Text(String((username ?? "?").prefix(1)).uppercased())
                        .font(.custom("Anton-Regular", fixedSize: size * 0.48))
                        .foregroundColor(TOTLColor.text)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.2))
        .overlay(RoundedRectangle(cornerRadius: size * 0.2).stroke(TOTLColor.hairline, lineWidth: 1))
        .accessibilityHidden(true)
    }
}

// MARK: Games

/// One recorded game: date, result, award, RP change and the stat line.
struct GameSummaryRow: View {
    @ObservedObject var game: Game

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(game.date?.formatted(date: .abbreviated, time: .omitted) ?? "Unknown date")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(TOTLColor.text)
                if game.match != nil {
                    BrandTag(text: game.won ? "W" : "L", color: game.won ? TOTLColor.positive : TOTLColor.negative)
                        .accessibilityLabel(game.won ? "Win" : "Loss")
                }
                if let award = game.award { BrandTag(text: award, filled: true) }
                Spacer(minLength: 4)
                RPDelta(value: game.rpDelta, size: 18)
            }
            Text(GameSummaryRow.statLine(game))
                .font(.footnote.monospacedDigit())
                .foregroundColor(TOTLColor.textMuted)
            if game.isPlacement {
                Text("Placement game, double RP").font(.caption).foregroundColor(TOTLColor.textMuted)
            }
        }
    }

    static func statLine(_ game: Game) -> String {
        "\(game.points) PTS · \(game.rebounds) REB · \(game.assists) AST · \(game.blocks) BLK · \(game.steals) STL"
    }
}
