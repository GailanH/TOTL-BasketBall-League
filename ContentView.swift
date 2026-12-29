import SwiftUI
import CoreData

struct ContentView: View {
    @Environment(\.managedObjectContext) private var viewContext
    @Environment(\.gameNightStore) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var loggedInPlayer: Player?
    @State private var didAttemptRestore = false
    @StateObject private var xSession = DemoSession()
    /// Bumped when the waiver gate is passed, so the gate re-checks.
    @State private var waiverCheck = 0

    var body: some View {
        Group {
            if ProcessInfo.processInfo.arguments.contains("-xDirect") {
                DemoRootView(session: xSession) {}
            } else if let player = loggedInPlayer {
                if AccountService.needsWaiver(player) {
                    WaiverGateView(player: player,
                                   onAccepted: { waiverCheck += 1 },
                                   onLogout: { loggedInPlayer = nil })
                        .id(waiverCheck)
                } else {
                    DashboardView(playerID: player.objectID, loggedInPlayer: $loggedInPlayer)
                }
            } else {
                LoginView(loggedInPlayer: $loggedInPlayer)
            }
        }
        .onAppear {
            guard !didAttemptRestore else { return }
            didAttemptRestore = true
            #if DEBUG // DebugTools: UI-test / demo launch arguments. Not in release builds.
            if let testPlayer = DemoData.prepareLaunch(in: viewContext) {
                if ProcessInfo.processInfo.arguments.contains("-xReset") {
                    let id = testPlayer.objectID
                    viewContext.reset()
                    loggedInPlayer = try? viewContext.existingObject(with: id) as? Player
                    return
                }
                loggedInPlayer = testPlayer
                return
            }
            #endif
            loggedInPlayer = SessionStore.restore(in: viewContext)
        }
        .onChange(of: loggedInPlayer) { newValue in
            SessionStore.save(newValue)
            syncReminders()
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active { syncReminders() }
        }
    }

    /// Keeps this device's game-night reminders matching the logged-in player's RSVPs, and
    /// clears them on logout.
    private func syncReminders() {
        let username = loggedInPlayer?.username
        Task { @MainActor in
            if username == nil {
                await NotificationScheduler.shared.removeAll()
            } else {
                await NotificationScheduler.shared.sync(username: username, store: store)
            }
        }
    }
}
