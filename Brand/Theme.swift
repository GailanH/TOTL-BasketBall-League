import SwiftUI

// The TOTL brand in code. Source of truth: the "TOTL Brand" design system. Views use these,
// never raw colors or font names, so light (cream) and dark (ink) both stay on brand.

enum TOTLColor {
    /// Page background: cream in light, ink in dark.
    static let background = Color("AppBackground")
    /// Cards and panels.
    static let card = Color("BrandCard")
    static let text = Color("BrandText")
    static let textMuted = Color("BrandTextMuted")
    static let hairline = Color("BrandHairline")
    /// Text, icons and links in the brand orange: deep orange on cream, orange on ink.
    static let accent = Color("AccentColor")
    /// The line under TOTL, and button fills. Same in both modes. Put `ink` text on it.
    static let orange = Color(brandHex: 0xE2672A)
    static let ink = Color(brandHex: 0x141414)
    static let cream = Color(brandHex: 0xF4EFE6)
    static let maple = Color(brandHex: 0xD8A86A)
    /// Outcomes: RP gained, checked in / RP lost, errors / waiting, late.
    static let positive = Color("BrandPositive")
    static let negative = Color("BrandNegative")
    static let warning = Color("BrandWarning")

    /// Tier colors mean rank and nothing else. Several are too pale for text, so use them as
    /// fills with `ink` on top (`TierBadge`), never as text on the page background.
    static func tier(_ rankName: String) -> Color {
        switch rankName.split(separator: " ").first.map(String.init) ?? "" {
        case "Bronze": return Color(brandHex: 0xB7793E)
        case "Silver": return Color(brandHex: 0xB9BEC4)
        case "Gold": return Color(brandHex: 0xD8B23A)
        case "Diamond": return Color(brandHex: 0x9FD3EE)
        case "Elite": return Color(brandHex: 0x0B0B0B)
        default: return Color(brandHex: 0xF4F4F4)
        }
    }

    /// Text on top of `tier(_:)`.
    static func onTier(_ rankName: String) -> Color {
        rankName.hasPrefix("Elite") ? cream : ink
    }
}

extension Color {
    init(brandHex hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: 1)
    }
}

/// Brand type. All sizes scale with Dynamic Type. Body text stays the system font.
enum TOTLFont {
    /// Anton: big numbers and short uppercase display lines.
    static func display(_ size: CGFloat, relativeTo style: Font.TextStyle = .largeTitle) -> Font {
        .custom("Anton-Regular", size: size, relativeTo: style)
    }
    /// Barlow Condensed Bold: headings.
    static func heading(_ size: CGFloat = 24, relativeTo style: Font.TextStyle = .title2) -> Font {
        .custom("BarlowCondensed-Bold", size: size, relativeTo: style)
    }
    /// Barlow Condensed SemiBold: labels, tags, buttons.
    static func label(_ size: CGFloat = 14, relativeTo style: Font.TextStyle = .caption) -> Font {
        .custom("BarlowCondensed-SemiBold", size: size, relativeTo: style)
    }
}

extension View {
    /// Small uppercase tracked label ("RANKED · SEASON 1").
    func brandEyebrow() -> some View {
        font(TOTLFont.label(14)).textCase(.uppercase).tracking(1.8).foregroundColor(TOTLColor.textMuted)
    }

    /// Section heading, uppercase condensed.
    func brandHeading(_ size: CGFloat = 24) -> some View {
        font(TOTLFont.heading(size)).textCase(.uppercase).tracking(0.6).foregroundColor(TOTLColor.text)
    }
}

/// The main action on a screen: orange fill, ink text. One per screen.
struct BrandPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(TOTLFont.label(19, relativeTo: .headline)).textCase(.uppercase).tracking(1)
            .foregroundColor(TOTLColor.ink)
            .frame(maxWidth: .infinity, minHeight: 50)
            .padding(.horizontal, 12)
            .background(TOTLColor.orange)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
    }
}

/// Everything else: outlined.
struct BrandSecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(TOTLFont.label(17, relativeTo: .headline)).textCase(.uppercase).tracking(1)
            .foregroundColor(TOTLColor.text)
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(.horizontal, 12)
            .background(TOTLColor.card)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(TOTLColor.hairline, lineWidth: 1.5))
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
    }
}

extension ButtonStyle where Self == BrandPrimaryButtonStyle {
    static var brandPrimary: BrandPrimaryButtonStyle { BrandPrimaryButtonStyle() }
}
extension ButtonStyle where Self == BrandSecondaryButtonStyle {
    static var brandSecondary: BrandSecondaryButtonStyle { BrandSecondaryButtonStyle() }
}

/// A rank as a jersey tag: the tier color with its name on it.
struct TierBadge: View {
    let rankName: String
    var size: CGFloat = 14

    var body: some View {
        Text(rankName)
            .font(TOTLFont.label(size)).textCase(.uppercase).tracking(1)
            .foregroundColor(TOTLColor.onTier(rankName))
            .lineLimit(1).fixedSize()
            .padding(.horizontal, size * 0.55).padding(.vertical, size * 0.2)
            .background(TOTLColor.tier(rankName))
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(TOTLColor.textMuted.opacity(0.5), lineWidth: 1))
            .accessibilityLabel(rankName)
    }
}

/// The baseline from the logo, as a divider under a title.
struct BrandLine: View {
    var color: Color = TOTLColor.orange
    var height: CGFloat = 4
    var body: some View {
        Rectangle().fill(color).frame(height: height).accessibilityHidden(true)
    }
}
