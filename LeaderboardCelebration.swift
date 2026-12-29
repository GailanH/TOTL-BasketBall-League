import SwiftUI

/// Gold / silver / bronze styling for leaderboard places 1–3.
enum Podium {
    static func color(for place: Int) -> Color? {
        switch place {
        case 1: return Color(brandHex: 0xD9A621)   // gold
        case 2: return Color(brandHex: 0xA3AAB4)   // silver
        case 3: return Color(brandHex: 0xB87333)   // bronze
        default: return nil
        }
    }

    static func ordinal(_ place: Int) -> String {
        switch place {
        case 1: return "1st"
        case 2: return "2nd"
        case 3: return "3rd"
        default: return "\(place)th"
        }
    }
}

/// Shown at the top of the leaderboard when the viewer is in the top 3: a medal, their place,
/// and a one-time confetti burst (skipped when Reduce Motion is on).
struct PodiumCelebrationBanner: View {
    let standing: LeaderboardStanding
    let seasonName: String

    private var place: Int { standing.place }
    private var rank: String { standing.rank }
    private var rankPoints: Int64 { standing.rankPoints }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    private var color: Color { Podium.color(for: place) ?? TOTLColor.text }

    private var headline: String {
        switch place {
        case 1: return "You're #1!"
        case 2: return "You're #2!"
        default: return "You're #3!"
        }
    }

    private var subline: String {
        switch place {
        case 1: return "Top of the ladder in \(seasonName). Everyone's chasing you."
        case 2: return "Runner-up in \(seasonName). One spot from the top."
        default: return "On the podium in \(seasonName). Keep climbing."
        }
    }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                BrandLine(color: color, height: 6)
                VStack(spacing: 8) {
                    Image(systemName: "medal.fill")
                        .font(.system(size: 50))
                        .foregroundStyle(color)
                        .scaleEffect(appeared || reduceMotion ? 1 : 0.4)
                        .rotationEffect(.degrees(appeared || reduceMotion ? 0 : -25))
                        .accessibilityHidden(true)
                    Text(headline)
                        .font(TOTLFont.display(44)).textCase(.uppercase)
                        .foregroundColor(TOTLColor.text)
                        .accessibilityLabel(headline)
                    Text(subline)
                        .font(.subheadline)
                        .foregroundColor(TOTLColor.textMuted)
                        .multilineTextAlignment(.center)
                    HStack(spacing: 10) {
                        TierBadge(rankName: rank, size: 18)
                        Text("\(rankPoints) RP")
                            .font(TOTLFont.display(24, relativeTo: .title2)).foregroundColor(TOTLColor.text)
                    }
                    StandingGaps(standing: standing)
                }
                .padding(.vertical, 18)
                .padding(.horizontal)
            }
            .frame(maxWidth: .infinity)
            // Behind the text, in front of the card, so nothing gets harder to read.
            .background {
                if !reduceMotion {
                    ConfettiBurst(accent: color).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .cardStyle()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(headline) \(Podium.ordinal(place)) place in \(seasonName). \(rank), \(rankPoints) RP.")
        .onAppear {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.55)) { appeared = true }
        }
    }
}

/// A short burst of falling confetti that plays once when it appears.
struct ConfettiBurst: View {
    let accent: Color
    var duration: Double = 2.8

    private struct Piece {
        let x: Double, delay: Double, speed: Double, drift: Double, spin: Double, size: Double
        let color: Color
    }

    @State private var start = Date()
    @State private var pieces: [Piece] = []

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: Date().timeIntervalSince(start) > duration + 1)) { context in
            Canvas { canvas, size in
                let elapsed = context.date.timeIntervalSince(start)
                for piece in pieces {
                    let t = elapsed - piece.delay
                    guard t > 0 else { continue }
                    let y = -20 + t * piece.speed * size.height
                    guard y < size.height + 20 else { continue }
                    let x = piece.x * size.width + sin(t * 3 + piece.drift) * 18
                    let opacity = max(0, 1 - max(0, elapsed - duration + 0.6) / 0.6)
                    var rect = canvas
                    rect.opacity = opacity
                    rect.translateBy(x: x, y: y)
                    rect.rotate(by: .radians(t * piece.spin))
                    rect.fill(Path(CGRect(x: -piece.size / 2, y: -piece.size / 4, width: piece.size, height: piece.size / 2)),
                              with: .color(piece.color))
                }
            }
        }
        .onAppear {
            start = Date()
            // Never the text color: pieces behind letters would change their shape.
            let palette: [Color] = [accent, accent, TOTLColor.orange, TOTLColor.maple]
            pieces = (0..<70).map { _ in
                Piece(x: .random(in: 0...1), delay: .random(in: 0...0.8), speed: .random(in: 0.35...0.7),
                      drift: .random(in: 0...6), spin: .random(in: -8...8), size: .random(in: 6...11),
                      color: palette.randomElement()!)
            }
        }
    }
}


/// "N RP behind #3 name · N RP ahead of #5 name"
struct StandingGaps: View {
    let standing: LeaderboardStanding

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let above = standing.above {
                Label("\(above.gap) RP behind #\(above.place) \(above.username)", systemImage: "arrow.up")
            }
            if let below = standing.below {
                Label("\(below.gap) RP ahead of #\(below.place) \(below.username)", systemImage: "arrow.down")
            }
        }
        .font(.footnote)
        .foregroundColor(TOTLColor.textMuted)
        .labelStyle(.titleAndIcon)
    }
}

/// The "Your Standing" card at the top of the leaderboard for players outside the top 3.
struct StandingCard: View {
    let standing: LeaderboardStanding
    let seasonName: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                BrandEyebrow("Your Standing")
                Spacer()
                TierBadge(rankName: standing.rank, size: 16)
            }
            HStack(alignment: .lastTextBaseline, spacing: 8) {
                Text("#\(standing.place)")
                    .font(TOTLFont.display(52)).foregroundColor(TOTLColor.text)
                Text("of \(standing.totalPlayers)")
                    .font(TOTLFont.label(20, relativeTo: .title3)).foregroundColor(TOTLColor.textMuted)
                Spacer(minLength: 8)
                Text("\(standing.rankPoints) RP")
                    .font(TOTLFont.display(30, relativeTo: .title)).foregroundColor(TOTLColor.text)
            }
            .lineLimit(1).minimumScaleFactor(0.6)
            TierProgressBar(standing: standing)
            StandingGaps(standing: standing)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("standingCard")
    }
}

/// Progress through the current tier toward the next.
struct TierProgressBar: View {
    let standing: LeaderboardStanding

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TierProgressLine(rankName: standing.rank, progress: standing.tierProgress)
            Text(standing.nextTier.map { "\($0.rpToGo) RP to \($0.name)" } ?? "Top tier")
                .font(.subheadline.weight(.medium))
                .foregroundColor(TOTLColor.text)
        }
    }
}

/// The slim bar the standing card collapses into once it scrolls off screen. Tapping it
/// scrolls back to the player's row.
struct CompactStandingBar: View {
    let standing: LeaderboardStanding
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    if let medal = Podium.color(for: standing.place) {
                        Image(systemName: "medal.fill").foregroundStyle(medal)
                    }
                    Text("#\(standing.place)")
                        .font(TOTLFont.display(24, relativeTo: .title2))
                    TierBadge(rankName: standing.rank)
                    Spacer()
                    Text("\(standing.rankPoints) RP")
                        .font(TOTLFont.display(20, relativeTo: .title3))
                    Image(systemName: "arrow.down.circle")
                        .foregroundColor(TOTLColor.textMuted)
                }
                .lineLimit(1).minimumScaleFactor(0.7)
                .foregroundColor(TOTLColor.text)
                .padding(.horizontal)
                .frame(minHeight: 48)
                TierProgressLine(rankName: standing.rank, progress: standing.tierProgress, height: 5)
            }
            .background(TOTLColor.card)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("You're number \(standing.place) of \(standing.totalPlayers), \(standing.rank), \(standing.rankPoints) RP. Show my row.")
        .accessibilityIdentifier("compactStandingBar")
    }
}
