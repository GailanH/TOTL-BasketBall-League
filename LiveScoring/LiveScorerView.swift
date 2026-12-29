import SwiftUI
import UIKit

/// Courtside scoring. Tap a player, then tap what they did.
///
/// Player first, because that's the order things are seen (who, then what), and because names
/// are the only targets that need reading: the stat pad never moves and sits under the thumb,
/// so the second tap can be made with eyes back on the court.
struct LiveScorerView: View {
    /// Called once the game has been recorded and its result closed.
    let onRecorded: () -> Void

    private enum Phase {
        case scoring, review, result(GameResult)
    }

    private enum Sheet: String, Identifiable {
        case log, lines
        var id: String { rawValue }
    }

    @StateObject private var model: LiveScorerModel
    @State private var phase: Phase = .scoring
    @State private var sheet: Sheet?
    @State private var confirmExit = false
    @State private var confirmDiscard = false
    @State private var submitError: String?
    @State private var idleTimerWasDisabled = false
    @AppStorage("liveScorer.showProjectedRP") private var showProjectedRP = false

    @Environment(\.dismiss) private var dismiss
    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    init(game: LiveGame, store: LiveGameStore = .shared, onRecorded: @escaping () -> Void = {}) {
        self.onRecorded = onRecorded
        _model = StateObject(wrappedValue: LiveScorerModel(game: game, store: store))
    }

    private var game: LiveGame { model.game }

    var body: some View {
        // A ZStack, not a Group: onAppear must run once for the screen, not once per phase.
        ZStack {
            switch phase {
            case .scoring:
                scoring
            case .review:
                LiveReviewView(model: model, submitError: submitError, onBack: { phase = .scoring }, onSubmit: submit)
            case .result(let result):
                GameResultView(result: result) {
                    onRecorded()
                    dismiss()
                }
            }
        }
        .background(TOTLColor.background.ignoresSafeArea())
        .onAppear {
            idleTimerWasDisabled = UIApplication.shared.isIdleTimerDisabled
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = idleTimerWasDisabled }
    }

    private func submit() {
        do {
            phase = .result(try LiveGameRecorder.submit(game, in: viewContext))
        } catch {
            submitError = error.localizedDescription
        }
    }

    // MARK: Scoring

    private var scoring: some View {
        Group {
            if verticalSizeClass == .compact {
                HStack(spacing: 12) {
                    VStack(spacing: 6) { scoreboard; players }
                    VStack(spacing: 6) {
                        topBar
                        saveWarning
                        Spacer(minLength: 0)
                        recentStrip
                        statPad
                    }
                    .frame(maxWidth: 330)
                }
            } else {
                VStack(spacing: 6) {
                    topBar
                    saveWarning
                    scoreboard
                    players
                    recentStrip
                    statPad
                }
            }
        }
        .padding(.horizontal, 8).padding(.bottom, 4)
        // The type here starts large; past this the pad would push the players off screen.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .log: LiveEventLogView(model: model)
            case .lines: LiveLinesSheet(model: model)
            }
        }
        .alert("Can't Log That", isPresented: Binding(
            get: { model.message != nil && sheet == nil }, set: { if !$0 { model.message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.message ?? "")
        }
        .confirmationDialog("Leave this game?", isPresented: $confirmExit, titleVisibility: .visible) {
            Button("Save and Leave") {
                model.leave()
                dismiss()
            }
            .accessibilityIdentifier("saveAndLeave")
            Button("Discard Game", role: .destructive) { confirmDiscard = true }
            Button("Keep Scoring", role: .cancel) {}
        } message: {
            Text("The game is saved on this device. You can resume it from the roster or the Staff tab.")
        }
        .alert("Discard this game?", isPresented: $confirmDiscard) {
            Button("Discard", role: .destructive) {
                model.discard()
                dismiss()
            }
            Button("Keep Game", role: .cancel) {}
        } message: {
            Text("\(model.spokenScore), \(game.events.count) logged. It will be deleted and no one's RP changes.")
        }
    }

    private var topBar: some View {
        HStack(spacing: 4) {
            Button {
                if game.events.isEmpty {
                    model.leave()
                    dismiss()
                } else {
                    confirmExit = true
                }
            } label: {
                Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Leave game")
            .accessibilityIdentifier("leaveLiveGame")

            Text("Game \(game.gameNumber)").brandHeading(20).lineLimit(1)
            Spacer()

            Menu {
                Picker("Play to", selection: Binding(get: { game.target ?? 0 }, set: { model.setTarget($0 == 0 ? nil : $0) })) {
                    Text("No target").tag(Int64(0))
                    ForEach([Int64(11), 15, 16, 21, 30], id: \.self) { Text("First to \($0)").tag($0) }
                }
                Toggle("Show projected RP", isOn: $showProjectedRP)
                Button { sheet = .lines } label: { Label("Correct a Line", systemImage: "pencil") }
                Button { sheet = .log } label: { Label("All Events", systemImage: "list.bullet") }
            } label: {
                Image(systemName: "ellipsis.circle").font(.title2).frame(width: 48, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Game options")
            .accessibilityIdentifier("liveOptions")

            Button {
                model.selected = nil
                submitError = nil
                phase = .review
            } label: {
                Text("Finish")
                    .font(TOTLFont.label(18, relativeTo: .headline)).textCase(.uppercase).tracking(1)
                    .foregroundColor(game.targetReachedBy == nil ? TOTLColor.text : TOTLColor.ink)
                    .padding(.horizontal, 16).frame(minHeight: 44)
                    .background(game.targetReachedBy == nil ? TOTLColor.card : TOTLColor.orange)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(TOTLColor.hairline, lineWidth: 1.5))
            }
            .accessibilityLabel("Finish")
            .accessibilityIdentifier("finishLiveGame")
        }
        .foregroundColor(TOTLColor.text)
    }

    @ViewBuilder
    private var saveWarning: some View {
        if model.saveFailed {
            Label("Not saving to this device. Keep the app open until you submit.", systemImage: "exclamationmark.triangle.fill")
                .font(.footnote.bold()).foregroundColor(TOTLColor.negative)
                .accessibilityIdentifier("liveSaveFailed")
        }
    }

    private var scoreboard: some View {
        HStack(spacing: 4) {
            score(.a)
            VStack(spacing: 0) {
                clockButton
                Text(targetText).font(TOTLFont.label(14)).foregroundColor(TOTLColor.textMuted)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(width: 96)
            score(.b)
        }
    }

    private var targetText: String {
        if let team = game.targetReachedBy { return "\(team.displayName) at \(game.target ?? 0)" }
        return game.target.map { "First to \($0)" } ?? "No target"
    }

    private func score(_ team: Team) -> some View {
        HStack(spacing: 8) {
            if team == .b { Spacer(minLength: 0) }
            VStack(spacing: 0) {
                Text("Team").font(TOTLFont.label(14))
                Text(team.rawValue).font(TOTLFont.heading(26))
            }
            .textCase(.uppercase).foregroundColor(TOTLColor.textMuted)
            Text("\(game.score(team))")
                .font(TOTLFont.display(58)).monospacedDigit()
                .foregroundColor(game.leader == team.other ? TOTLColor.textMuted : TOTLColor.text)
                .lineLimit(1).minimumScaleFactor(0.5)
            if team == .a { Spacer(minLength: 0) }
        }
        .frame(maxWidth: .infinity, minHeight: 60, maxHeight: 76)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(team.displayName) \(game.score(team))")
        .accessibilityIdentifier("liveScore-\(team.rawValue)")
    }

    private var clockButton: some View {
        Button(action: model.toggleClock) {
            TimelineView(.periodic(from: game.startedAt, by: 1)) { context in
                HStack(spacing: 5) {
                    Image(systemName: game.clock.isRunning ? "pause.fill" : "play.fill").font(.caption)
                    Text(LiveClock.text(game.clock.elapsed(at: context.date)))
                        .font(TOTLFont.heading(24)).monospacedDigit()
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
            }
        }
        .foregroundColor(game.clock.isRunning ? TOTLColor.text : TOTLColor.textMuted)
        .accessibilityLabel(game.clock.isRunning ? "Pause clock" : "Start clock")
        .accessibilityIdentifier("liveClock")
    }

    // MARK: Players

    private var players: some View {
        let lines = game.lines
        let projected = showProjectedRP ? LiveProjection.lines(for: game) : [:]
        let rows = max(1, Team.allCases.map { game.players(on: $0).count }.max() ?? 1)
        return GeometryReader { proxy in
            // Tiles share the free height, between a comfortable tap size and a sensible maximum.
            let height = min(150, max(56, (proxy.size.height - CGFloat(rows - 1) * 6) / CGFloat(rows)))
            ScrollView {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(Team.allCases) { team in
                        VStack(spacing: 6) {
                            ForEach(game.players(on: team)) { player in
                                PlayerTile(player: player, line: lines[player.username] ?? StatLine(),
                                           projection: projected[player.username], showsProjection: showProjectedRP,
                                           isSelected: model.selected == player.username, height: height) {
                                    model.select(player.username)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                // With few players, keep them next to the pad, in the thumb's reach.
                .frame(minHeight: proxy.size.height, alignment: .bottom)
            }
        }
        .frame(minHeight: 56)
    }

    // MARK: Recent events and undo

    private var recentStrip: some View {
        HStack(spacing: 8) {
            Button { sheet = .log } label: {
                VStack(alignment: .leading, spacing: 2) {
                    if let last = game.events.last {
                        Text("\(last.player)  \(last.text)")
                            .font(TOTLFont.label(20, relativeTo: .headline)).foregroundColor(TOTLColor.text)
                        Text(earlierEvents).font(TOTLFont.label(14)).foregroundColor(TOTLColor.textMuted)
                    } else {
                        Text("Tap a player, then a stat")
                            .font(TOTLFont.label(18, relativeTo: .headline)).foregroundColor(TOTLColor.textMuted)
                    }
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                .contentShape(Rectangle())
            }
            .disabled(game.events.isEmpty)
            .accessibilityLabel(game.events.last.map { "Last: \($0.player), \($0.stat?.spoken ?? $0.text)" } ?? "Tap a player, then a stat")
            .accessibilityHint("Shows every event")
            .accessibilityIdentifier("recentEvents")

            Button(action: model.undo) {
                BrandLabel("Undo", systemImage: "arrow.uturn.backward").frame(minHeight: 56)
            }
            .buttonStyle(.brandSecondary)
            .frame(width: 124)
            .disabled(game.events.isEmpty)
            .accessibilityLabel("Undo")
            .accessibilityIdentifier("undoEvent")
        }
        .padding(.leading, 4)
    }

    private var earlierEvents: String {
        let earlier = game.events.dropLast().suffix(2).reversed()
        return earlier.isEmpty ? "Tap for every event" : earlier.map { "\($0.player) \($0.text)" }.joined(separator: " · ")
    }

    // MARK: Stat pad

    private var statPad: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) { ForEach(LiveStat.scoring) { statButton($0, isScoring: true) } }
            HStack(spacing: 6) { ForEach(LiveStat.other) { statButton($0, isScoring: false) } }
        }
        .disabled(model.selected == nil)
    }

    private func statButton(_ stat: LiveStat, isScoring: Bool) -> some View {
        Button { model.log(stat) } label: {
            Text(stat.label)
                .font(isScoring ? TOTLFont.display(30, relativeTo: .title) : TOTLFont.heading(25))
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .buttonStyle(StatPadButtonStyle(isScoring: isScoring))
        .accessibilityLabel(stat.spoken)
        .accessibilityIdentifier("stat-\(stat.rawValue)")
    }
}

/// Solid keys for points, outlined for the rest, dimmed until a player is picked.
private struct StatPadButtonStyle: ButtonStyle {
    let isScoring: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundColor(isScoring ? TOTLColor.background : TOTLColor.text)
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(isScoring ? TOTLColor.text : TOTLColor.card)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(isScoring ? TOTLColor.text : TOTLColor.textMuted, lineWidth: 1.5))
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.35)
    }
}

private struct PlayerTile: View {
    let player: LivePlayer
    let line: StatLine
    let projection: LiveProjection.Line?
    let showsProjection: Bool
    let isSelected: Bool
    let height: CGFloat
    let action: () -> Void

    private var foreground: Color { isSelected ? TOTLColor.ink : TOTLColor.text }
    /// Taller tiles get bigger type, to read at arm's length.
    private var isRoomy: Bool { height >= 80 }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(player.username).font(TOTLFont.label(isRoomy ? 26 : 21, relativeTo: .title3)).foregroundColor(foreground)
                    Text(detail).font(TOTLFont.label(isRoomy ? 19 : 15))
                        .foregroundColor(isSelected ? TOTLColor.ink : TOTLColor.textMuted)
                }
                .lineLimit(1).minimumScaleFactor(0.6)
                Spacer(minLength: 2)
                Text("\(line.points)").font(TOTLFont.display(isRoomy ? 44 : 32, relativeTo: .title)).foregroundColor(foreground)
                    .lineLimit(1).minimumScaleFactor(0.6)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
            .background(isSelected ? TOTLColor.orange : TOTLColor.card)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(isSelected ? TOTLColor.orange : TOTLColor.hairline, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(player.username), \(player.team.displayName)")
        .accessibilityValue(spokenValue)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, action)
        .accessibilityIdentifier("livePlayer-\(player.username)")
    }

    private var detail: String {
        guard showsProjection else {
            return "\(line.rebounds)R  \(line.assists)A  \(line.blocks)B  \(line.steals)S"
        }
        guard let projection else { return "Projected: tied" }
        return "Projected \(RPText.signed(projection.rpDelta)) RP" + (projection.award.map { " \($0.rawValue)" } ?? "")
    }

    private var spokenValue: String {
        showsProjection && projection != nil ? "\(line.spoken). \(detail)" : line.spoken
    }
}
