import SwiftUI

// Pieces shared by the staff result screen and the player's reveal.

/// "MVP" / "SVP" as a small tag.
struct AwardTag: View {
    let award: Award
    var size: CGFloat = 14
    var body: some View {
        Text(award.rawValue)
            .font(TOTLFont.label(size)).lineLimit(1).tracking(1)
            .foregroundColor(award == .mvp ? TOTLColor.ink : TOTLColor.text)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(award == .mvp ? TOTLColor.orange : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(award == .mvp ? TOTLColor.orange : TOTLColor.textMuted, lineWidth: 1.5))
            .accessibilityLabel(award == .mvp ? "MVP" : "SVP")
    }
}

/// The five stats in a row, numbers over labels.
struct StatLineRow: View {
    let stats: StatLine
    var size: CGFloat = 30

    var body: some View {
        HStack(spacing: 0) {
            ForEach(StatField.allCases) { field in
                VStack(spacing: 2) {
                    Text("\(stats[keyPath: field.keyPath])")
                        .font(TOTLFont.display(size, relativeTo: .title)).foregroundColor(TOTLColor.text)
                    Text(field.short).font(TOTLFont.label(14)).tracking(1).foregroundColor(TOTLColor.textMuted)
                }
                .lineLimit(1).minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(stats.spoken)
    }
}

extension StatLine {
    /// "13 points, 6 rebounds, 4 assists, 1 block, 2 steals"
    var spoken: String {
        StatField.allCases.map { field in
            let value = self[keyPath: field.keyPath]
            return "\(value) \(value == 1 ? String(field.rawValue.dropLast()) : field.rawValue)"
        }
        .joined(separator: ", ")
    }
}

extension RPFormat {
    static func color(_ value: Int64) -> Color {
        value > 0 ? TOTLColor.positive : (value < 0 ? TOTLColor.negative : TOTLColor.textMuted)
    }
}

/// RP moving from one total to another: the change counts, the tier bar fills, and the badge
/// switches at the moment a tier line is crossed. SwiftUI redraws it for every animated value.
struct RankMeter: View, Animatable {
    let start: Int64
    let end: Int64
    /// The RP shown right now, animated from `start` to `end`.
    var current: Double
    /// The badge grows a little when a new tier is reached.
    var badgeScale: CGFloat = 1

    var animatableData: Double {
        get { current }
        set { current = newValue }
    }

    private var rp: Int64 { Int64(current.rounded()) }
    private var rank: String { RankSystem.rankName(for: rp) }
    private var tierIndex: Int { RankSystem.index(of: rank) ?? 0 }
    private var next: RankSystem.Tier? {
        tierIndex + 1 < RankSystem.tiers.count ? RankSystem.tiers[tierIndex + 1] : nil
    }
    private var progress: Double {
        guard let next else { return 1 }
        let low = Double(RankSystem.tiers[tierIndex].minPoints)
        return min(1, max(0, (current - low) / (Double(next.minPoints) - low)))
    }

    var body: some View {
        VStack(spacing: 10) {
            Text("\(RPFormat.signed(rp - start)) RP")
                .font(TOTLFont.display(76)).foregroundColor(RPFormat.color(end - start))
                .lineLimit(1).minimumScaleFactor(0.4)
            TierBadge(rankName: rank, size: 28)
                .scaleEffect(badgeScale)
                .padding(.bottom, 6)
            bar
            HStack {
                Text("\(rp) RP")
                Spacer()
                Text(next.map { "\(max(0, $0.minPoints - rp)) RP to \($0.name)" } ?? "Top tier")
                    .foregroundColor(TOTLColor.textMuted)
            }
            .font(TOTLFont.label(17, relativeTo: .body)).foregroundColor(TOTLColor.text)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(finalLabel)
        .accessibilityIdentifier("revealMeter")
    }

    private var bar: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                TOTLColor.hairline
                TOTLColor.tier(rank).frame(width: proxy.size.width * progress)
            }
        }
        .frame(height: 16)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(TOTLColor.textMuted.opacity(0.6), lineWidth: 1))
    }

    /// VoiceOver gets the final numbers, not the ones passing by.
    private var finalLabel: String {
        "\(RPFormat.signed(end - start)) RP. \(RankSystem.rankName(for: end)), \(end) RP."
    }
}
