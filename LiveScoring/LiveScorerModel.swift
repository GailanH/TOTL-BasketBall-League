import SwiftUI
import UIKit

/// Drives the scorer screen: applies taps to the engine, saves after every change, and gives
/// haptic and spoken feedback.
@MainActor
final class LiveScorerModel: ObservableObject {
    @Published private(set) var game: LiveGame
    /// The player the next stat goes to. Cleared after each stat on purpose: a stat can then
    /// never land on whoever happened to be tapped last.
    @Published var selected: String?
    @Published var message: String?
    @Published private(set) var saveFailed = false

    private let store: LiveGameStore
    private let tapHaptic = UIImpactFeedbackGenerator(style: .medium)
    private let selectHaptic = UISelectionFeedbackGenerator()
    private let noticeHaptic = UINotificationFeedbackGenerator()

    init(game: LiveGame, store: LiveGameStore = .shared) {
        self.game = game
        self.store = store
    }

    func select(_ username: String) {
        selected = selected == username ? nil : username
        selectHaptic.selectionChanged()
        tapHaptic.prepare()
    }

    func log(_ stat: LiveStat) {
        guard let player = selected else { return }
        let hadReached = game.targetReachedBy != nil
        change { try $0.add(stat, to: player) }
        guard message == nil else { return }
        selected = nil
        if !hadReached && game.targetReachedBy != nil {
            noticeHaptic.notificationOccurred(.success)
        } else {
            tapHaptic.impactOccurred()
        }
        announce("\(player), \(stat.spoken). \(spokenScore)")
    }

    func undo() {
        guard let last = game.events.last else { return }
        change { $0.undo() }
        noticeHaptic.notificationOccurred(.warning)
        announce("Undid \(last.player), \(last.stat?.spoken ?? "correction"). \(spokenScore)")
    }

    func remove(_ event: LiveEvent) { change { try $0.remove(eventID: event.id) } }
    func correct(_ username: String, to line: StatLine) { change { try $0.correct(username, to: line) } }
    func setTarget(_ target: Int64?) { change { $0.target = target } }
    func toggleClock() { change { $0.toggleClock() } }
    func discard() { store.delete(game.id) }

    /// On the way out: a game with nothing logged isn't worth offering to resume.
    func leave() {
        if game.events.isEmpty { discard() } else { save() }
    }

    var spokenScore: String { "Team A \(game.score(.a)), Team B \(game.score(.b))" }

    private func change(_ edit: (inout LiveGame) throws -> Void) {
        do {
            var copy = game
            try edit(&copy)
            game = copy
            save()
        } catch {
            message = error.localizedDescription
            noticeHaptic.notificationOccurred(.error)
        }
    }

    private func save() {
        do {
            try store.save(game)
            saveFailed = false
        } catch {
            saveFailed = true
        }
    }

    private func announce(_ text: String) {
        guard UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .announcement, argument: text)
    }
}
