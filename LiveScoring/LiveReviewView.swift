import SwiftUI

/// Before submitting: the full box score, every line editable. The winner comes from the score,
/// and MVP/SVP from the stats, so neither can be chosen here.
struct LiveReviewView: View {
    @ObservedObject var model: LiveScorerModel
    let submitError: String?
    let onBack: () -> Void
    let onSubmit: () -> Void

    private var game: LiveGame { model.game }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    outcome
                    LiveLinesEditor(model: model)
                    Text("Tap a player to fix their line. MVP and SVP are picked from these stats when you submit.")
                        .font(.footnote).foregroundColor(TOTLColor.textMuted).multilineTextAlignment(.center)
                }
                .padding(16)
                .frame(maxWidth: 640).frame(maxWidth: .infinity)
            }
            .background(TOTLColor.background.ignoresSafeArea())
            .navigationTitle("Box Score")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    if let submitError {
                        Text(submitError).font(.footnote.bold()).foregroundColor(TOTLColor.negative)
                            .multilineTextAlignment(.center)
                            .accessibilityIdentifier("liveSubmitError")
                    }
                    Button("Submit Game", action: onSubmit)
                        .buttonStyle(.brandPrimary)
                        .disabled(game.finishProblem != nil)
                        .accessibilityIdentifier("submitLiveGame")
                    Button("Back to Scoring", action: onBack)
                        .buttonStyle(.brandSecondary)
                        .accessibilityIdentifier("backToScoring")
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(TOTLColor.background)
            }
        }
    }

    private var outcome: some View {
        VStack(spacing: 4) {
            Text(game.leader.map { "\($0.displayName) wins" } ?? "Tied")
                .font(TOTLFont.display(38)).textCase(.uppercase).foregroundColor(TOTLColor.text)
                .accessibilityLabel(game.leader.map { "\($0.displayName) wins" } ?? "Tied")
                .accessibilityIdentifier("reviewOutcome")
            Text("Team A \(game.score(.a)) · Team B \(game.score(.b))")
                .font(TOTLFont.label(20, relativeTo: .title3)).foregroundColor(TOTLColor.textMuted)
                .accessibilityIdentifier("reviewScore")
            if let problem = game.finishProblem {
                Text(problem).font(.subheadline).foregroundColor(TOTLColor.negative).multilineTextAlignment(.center)
                    .accessibilityIdentifier("finishProblem")
            }
        }
    }
}

/// Both teams' lines; tapping one opens it for correction.
struct LiveLinesEditor: View {
    @ObservedObject var model: LiveScorerModel
    @State private var editing: LivePlayer?

    var body: some View {
        let lines = model.game.lines
        VStack(spacing: 16) {
            ForEach(Team.allCases) { team in
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(team.displayName) · \(model.game.score(team))").brandHeading(20)
                    VStack(spacing: 0) {
                        let members = model.game.players(on: team)
                        ForEach(members) { player in
                            if player.id != members.first?.id { Divider().overlay(TOTLColor.hairline) }
                            row(player, lines[player.username] ?? StatLine())
                        }
                    }
                    .cardStyle()
                }
            }
        }
        .sheet(item: $editing) { player in
            LiveLineEditor(player: player, line: model.game.line(for: player.username)) { newLine in
                model.correct(player.username, to: newLine)
            }
        }
    }

    private func row(_ player: LivePlayer, _ line: StatLine) -> some View {
        Button { editing = player } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(player.username).font(TOTLFont.label(20, relativeTo: .title3)).foregroundColor(TOTLColor.text)
                    Spacer()
                    Image(systemName: "pencil").foregroundColor(TOTLColor.accent)
                }
                StatLineRow(stats: line, size: 22)
            }
            .padding(12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(player.username), \(line.spoken)")
        .accessibilityHint("Fix this line")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { editing = player }
        .accessibilityIdentifier("reviewLine-\(player.username)")
    }
}

/// "Correct a Line" during the game.
struct LiveLinesSheet: View {
    @ObservedObject var model: LiveScorerModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView { LiveLinesEditor(model: model).padding(16) }
                .background(TOTLColor.background.ignoresSafeArea())
                .navigationTitle("Correct a Line")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

/// Plus and minus for each of a player's five stats, within the app's stat limits.
struct LiveLineEditor: View {
    let player: LivePlayer
    let onSave: (StatLine) -> Void

    @State private var line: StatLine
    @Environment(\.dismiss) private var dismiss

    init(player: LivePlayer, line: StatLine, onSave: @escaping (StatLine) -> Void) {
        self.player = player
        self.onSave = onSave
        _line = State(initialValue: line)
    }

    private func isAllowed(_ line: StatLine) -> Bool {
        GameStatBounds.validate(points: line.points, rebounds: line.rebounds, assists: line.assists,
                                blocks: line.blocks, steals: line.steals) == nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(StatField.allCases) { field in
                        HStack {
                            Text(field.short).brandHeading(24)
                            Spacer()
                            stepButton(field, by: -1)
                            Text("\(line[keyPath: field.keyPath])")
                                .font(TOTLFont.display(32, relativeTo: .title)).foregroundColor(TOTLColor.text)
                                .frame(minWidth: 60)
                                .accessibilityIdentifier("edit-\(field.rawValue)")
                            stepButton(field, by: 1)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .cardStyle()
                    }
                }
                .padding(16)
            }
            .background(TOTLColor.background.ignoresSafeArea())
            .navigationTitle(player.username)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(line)
                        dismiss()
                    }
                    .accessibilityIdentifier("saveLine")
                }
            }
        }
    }

    private func stepButton(_ field: StatField, by amount: Int64) -> some View {
        var changed = line
        changed[keyPath: field.keyPath] += amount
        return Button { line = changed } label: {
            Image(systemName: amount > 0 ? "plus" : "minus").font(.title2.bold())
                .foregroundColor(TOTLColor.text)
                .frame(width: 56, height: 56)
                .background(TOTLColor.background)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .disabled(!isAllowed(changed))
        .accessibilityLabel(amount > 0 ? "Add 1 \(field.rawValue)" : "Remove 1 \(field.rawValue)")
        .accessibilityIdentifier("\(amount > 0 ? "plus" : "minus")-\(field.rawValue)")
    }
}

/// Every event, newest first. Any of them can be removed.
struct LiveEventLogView: View {
    @ObservedObject var model: LiveScorerModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if model.game.events.isEmpty {
                    Text("Nothing logged yet.").foregroundColor(TOTLColor.textMuted)
                }
                ForEach(model.game.events.reversed()) { event in
                    HStack(spacing: 12) {
                        Text(LiveClock.text(event.clock)).font(TOTLFont.label(16)).monospacedDigit()
                            .foregroundColor(TOTLColor.textMuted)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(event.player)  \(event.text)").font(TOTLFont.label(20, relativeTo: .title3))
                                .foregroundColor(TOTLColor.text)
                            Text(model.game.player(event.player)?.team.displayName ?? "")
                                .font(.caption).foregroundColor(TOTLColor.textMuted)
                        }
                        Spacer()
                        Button(role: .destructive) { model.remove(event) } label: {
                            Image(systemName: "trash").frame(width: 44, height: 44)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Remove \(event.player), \(event.stat?.spoken ?? event.text)")
                        .accessibilityIdentifier("removeEvent-\(event.id)")
                    }
                    .listRowBackground(TOTLColor.card)
                }
            }
            .scrollContentBackground(.hidden)
            .background(TOTLColor.background.ignoresSafeArea())
            .navigationTitle("Events")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .alert("Can't Remove That", isPresented: Binding(
                get: { model.message != nil }, set: { if !$0 { model.message = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(model.message ?? "")
            }
        }
    }
}
