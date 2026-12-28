import SwiftUI
import CoreData

/// What the signed-in app offers when it opens: staff can resume an unfinished live game, and
/// players see results they haven't seen. One modifier, so the two never compete to present.
struct LaunchMoments: ViewModifier {
    let player: Player?
    /// Whether the Home tab is showing. Coming back to the app only checks for results there, so
    /// a reveal never lands on top of something staff are in the middle of.
    let isOnHome: Bool

    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.scenePhase) private var scenePhase
    @State private var didCheck = false
    @State private var reveal: ResultReveal?
    @State private var unfinished: LiveGame?
    @State private var scoring: LiveScoringRequest?

    func body(content: Content) -> some View {
        content
            .onAppear(perform: firstCheck)
            .onChange(of: player?.objectID) { _ in firstCheck() }
            .onChange(of: scenePhase) { phase in
                if phase == .active && didCheck && isOnHome { checkForResults() }
            }
            .alert("Unfinished game", isPresented: Binding(get: { unfinished != nil }, set: { if !$0 { unfinished = nil } }),
                   presenting: unfinished) { game in
                Button("Resume Game") { scoring = .resume(game) }
                Button("Later", role: .cancel) { checkForResults(ignoringUnfinished: true) }
            } message: { game in
                Text("Game \(game.gameNumber) is at Team A \(game.score(.a)), Team B \(game.score(.b)). It's also on the Staff tab, under Live Games.")
            }
            .liveScorer($scoring)
            .fullScreenCover(item: $reveal) { shown in
                ResultRevealView(reveal: shown) {
                    if let player { ResultReveals.markSeen(player, in: viewContext) }
                    reveal = nil
                }
            }
    }

    private func firstCheck() {
        guard !didCheck, let player else { return }
        didCheck = true
        if AppConstants.isStaff(player.role), let game = LiveGameRecorder.resumable(in: viewContext).first {
            unfinished = game
        } else {
            checkForResults()
        }
    }

    private func checkForResults(ignoringUnfinished: Bool = false) {
        guard ResultReveals.isEnabled, reveal == nil, scoring == nil, ignoringUnfinished || unfinished == nil,
              let player, !player.isDeleted else { return }
        reveal = ResultReveals.pending(for: player, in: viewContext)
    }
}
