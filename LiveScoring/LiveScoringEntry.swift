import SwiftUI
import CoreData

// How other screens open the live scorekeeper: set a request and attach `.liveScorer`.

struct LiveScoringRequest: Identifiable {
    enum Kind {
        case new(teamA: [String], teamB: [String], nightID: UUID?)
        case resume(LiveGame)
    }
    let id = UUID()
    let kind: Kind

    static func new(_ prefill: GamePrefill) -> LiveScoringRequest {
        LiveScoringRequest(kind: .new(teamA: prefill.teamA, teamB: prefill.teamB, nightID: prefill.nightID))
    }
    static func resume(_ game: LiveGame) -> LiveScoringRequest { LiveScoringRequest(kind: .resume(game)) }
}

extension View {
    /// Shows the scorekeeper full screen for `request`. `onRecorded` runs if the game was
    /// submitted; `onDismiss` runs whenever the scorekeeper closes.
    func liveScorer(_ request: Binding<LiveScoringRequest?>, onRecorded: @escaping () -> Void = {},
                    onDismiss: @escaping () -> Void = {}) -> some View {
        fullScreenCover(item: request, onDismiss: onDismiss) { request in
            LiveScorerLauncher(request: request, onRecorded: onRecorded)
        }
    }
}

/// Builds (or reopens) the game once, then hands over to the scorer.
private struct LiveScorerLauncher: View {
    let request: LiveScoringRequest
    let onRecorded: () -> Void

    @Environment(\.managedObjectContext) private var viewContext
    @State private var game: LiveGame?

    var body: some View {
        ZStack {
            TOTLColor.background.ignoresSafeArea()
            if let game { LiveScorerView(game: game, store: .store(for: viewContext), onRecorded: onRecorded) }
        }
        .onAppear {
            guard game == nil else { return }
            switch request.kind {
            case .new(let teamA, let teamB, let nightID):
                game = LiveGameRecorder.start(teamA: teamA, teamB: teamB, nightID: nightID, in: viewContext)
            case .resume(let saved):
                game = saved.pausedForResume()
            }
        }
    }
}

/// One unfinished game, with its score. Tapping it reopens the scorekeeper.
struct ResumeGameRow: View {
    let game: LiveGame
    let onResume: () -> Void

    var body: some View {
        Button(action: onResume) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Resume Game \(game.gameNumber)").font(TOTLFont.label(20, relativeTo: .title3)).foregroundColor(TOTLColor.text)
                    Text("\(game.players(on: .a).map(\.username).joined(separator: ", ")) v \(game.players(on: .b).map(\.username).joined(separator: ", "))")
                        .font(.caption).foregroundColor(TOTLColor.textMuted)
                    Text("Last scored \(game.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption).foregroundColor(TOTLColor.textMuted)
                }
                Spacer()
                Text("\(game.score(.a))–\(game.score(.b))").font(TOTLFont.display(28, relativeTo: .title))
                    .foregroundColor(TOTLColor.text)
            }
            .contentShape(Rectangle())
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Resume game \(game.gameNumber), Team A \(game.score(.a)), Team B \(game.score(.b))")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, onResume)
        .accessibilityIdentifier("resumeLiveGame")
    }
}

/// Staff tab → Live Games: every unfinished game on this device, to resume or discard.
struct LiveGamesView: View {
    @Environment(\.managedObjectContext) private var viewContext
    @State private var games: [LiveGame] = []
    @State private var request: LiveScoringRequest?
    @State private var discarding: LiveGame?

    var body: some View {
        List {
            Section {
                if games.isEmpty {
                    Text("No unfinished games on this device.").foregroundColor(TOTLColor.textMuted)
                }
                ForEach(games) { game in
                    ResumeGameRow(game: game) { request = .resume(game) }
                        .swipeActions(allowsFullSwipe: false) {
                            Button("Discard") { discarding = game }.tint(.red)
                        }
                        .accessibilityAction(named: "Discard") { discarding = game }
                }
            } footer: {
                Text("Start a live game from a game night's roster or from Record Game. A game stays here until it's submitted or discarded (swipe left).")
            }
        }
        .scrollContentBackground(.hidden)
        .background(TOTLColor.background.ignoresSafeArea())
        .navigationTitle("Live Games")
        .onAppear(perform: load)
        .liveScorer($request, onDismiss: load)
        .alert("Discard this game?", isPresented: Binding(get: { discarding != nil }, set: { if !$0 { discarding = nil } }),
               presenting: discarding) { game in
            Button("Discard", role: .destructive) {
                LiveGameStore.store(for: viewContext).delete(game.id)
                load()
            }
            Button("Keep Game", role: .cancel) {}
        } message: { game in
            Text("Team A \(game.score(.a)), Team B \(game.score(.b)). It will be deleted and no one's RP changes.")
        }
    }

    private func load() { games = LiveGameRecorder.resumable(in: viewContext) }
}
