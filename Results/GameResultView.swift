import SwiftUI

/// Staff: the result of the game they just submitted. Who won, everyone's RP change, MVP and
/// SVP, and who moved tier.
struct GameResultView: View {
    let result: GameResult
    let onDone: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                header
                if result.underdogBonus > 0 { underdogNote }
                teamCard(result.winner)
                teamCard(result.winner.other)
            }
            .padding(.horizontal, 16).padding(.vertical, 24)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(TOTLColor.background.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            Button("Done", action: onDone)
                .buttonStyle(.brandPrimary)
                .accessibilityIdentifier("resultDone")
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(TOTLColor.background)
        }
    }

    private var header: some View {
        VStack(spacing: 6) {
            Text("Final").brandEyebrow()
            // Uppercased here, not with textCase, which would also shout the VoiceOver label.
            Text("\(result.winner.displayName) wins".uppercased())
                .font(TOTLFont.display(46)).foregroundColor(TOTLColor.text)
                .lineLimit(1).minimumScaleFactor(0.5)
                .accessibilityLabel("\(result.winner.displayName) wins")
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("resultTitle")
            if let score = result.score {
                Text(result.winner == .a ? "\(score.a)–\(score.b)" : "\(score.b)–\(score.a)")
                    .font(TOTLFont.display(34, relativeTo: .title)).foregroundColor(TOTLColor.textMuted)
                    .accessibilityLabel("Team A \(score.a), Team B \(score.b)")
                    .accessibilityIdentifier("resultScore")
            }
            BrandLine().frame(width: 72)
        }
    }

    private var underdogNote: some View {
        let doubled = result.lines.contains { $0.team == result.winner && $0.isPlacement }
        return Text("Underdog win: +\(result.underdogBonus) RP for each winner\(doubled ? " (doubled in placement)" : ""), included below.")
            .font(.subheadline.bold()).foregroundColor(TOTLColor.text)
            .multilineTextAlignment(.center)
            .padding(12).frame(maxWidth: .infinity)
            .cardStyle()
            .accessibilityIdentifier("resultUnderdog")
    }

    private func teamCard(_ team: Team) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(team.displayName) · \(team == result.winner ? "Won" : "Lost")").brandHeading(20)
            VStack(spacing: 0) {
                let lines = result.lines(for: team)
                ForEach(lines) { line in
                    if line.id != lines.first?.id { Divider().overlay(TOTLColor.hairline) }
                    row(line)
                }
            }
            .cardStyle()
        }
    }

    private func row(_ line: GameResult.Line) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(line.username).font(TOTLFont.label(21, relativeTo: .title3)).foregroundColor(TOTLColor.text)
                    if let award = line.award { AwardTag(award: award) }
                }
                Text(StatField.allCases.map { "\(line.stats[keyPath: $0.keyPath]) \($0.short)" }.joined(separator: "  "))
                    .font(TOTLFont.label(15)).foregroundColor(TOTLColor.textMuted)
                if line.move != .none {
                    HStack(spacing: 6) {
                        Image(systemName: line.move == .up ? "arrow.up" : "arrow.down")
                            .font(.caption.bold()).foregroundColor(RPFormat.color(line.move == .up ? 1 : -1))
                        TierBadge(rankName: line.rankAfter)
                    }
                }
                if line.isPlacement {
                    Text(line.placementGamesLeft > 0 ? "Placement: \(line.placementGamesLeft) left" : "Placement done")
                        .font(TOTLFont.label(14)).foregroundColor(TOTLColor.textMuted)
                }
            }
            Spacer(minLength: 4)
            Text("\(RPFormat.signed(line.rpDelta)) RP")
                .font(TOTLFont.display(28, relativeTo: .title)).foregroundColor(RPFormat.color(line.rpDelta))
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(line))
        .accessibilityIdentifier("result-\(line.username)")
    }

    private func spoken(_ line: GameResult.Line) -> String {
        var parts = [line.username]
        if let award = line.award { parts.append(award.rawValue) }
        parts.append("\(RPFormat.signed(line.rpDelta)) RP")
        if line.move == .up { parts.append("up to \(line.rankAfter)") }
        if line.move == .down { parts.append("down to \(line.rankAfter)") }
        if line.isPlacement { parts.append("placement") }
        parts.append(line.stats.spoken)
        return parts.joined(separator: ", ")
    }
}
