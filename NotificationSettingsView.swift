import SwiftUI
import UserNotifications

/// Profile › Notifications: game-night reminder choices for this device.
struct NotificationSettingsView: View {
    let username: String?

    @Environment(\.gameNightStore) private var store
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var preferences = ReminderPreferences.load()
    @State private var status: UNAuthorizationStatus = .notDetermined

    var body: some View {
        Form {
            Section {
                switch status {
                case .denied:
                    Label("Notifications are off for TOTL in iPhone Settings.", systemImage: "bell.slash")
                        .foregroundColor(.orange)
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                case .notDetermined:
                    Button("Allow Notifications") {
                        Task { @MainActor in
                            _ = await NotificationScheduler.shared.requestAuthorization()
                            await refresh()
                        }
                    }
                    .accessibilityIdentifier("allowNotifications")
                default:
                    Label("Notifications are allowed.", systemImage: "bell.badge")
                }
            }

            Section(header: Text("Game Night Reminders"),
                    footer: Text("Reminders say when and where, with the venue's parking notes. Tapping one opens that night. If staff change a night, your reminders update next time you open the app.")) {
                Toggle("Remind me about nights I'm in", isOn: $preferences.enabled)
                    .accessibilityIdentifier("remindersEnabled")
                Toggle("The day before", isOn: $preferences.dayBefore)
                    .disabled(!preferences.enabled)
                Toggle("\(Int(LeagueSettings.reminderShortlyBefore / 3600)) hours before", isOn: $preferences.shortlyBefore)
                    .disabled(!preferences.enabled)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color("AppBackground").ignoresSafeArea())
        .navigationTitle("Notifications")
        .task { await refresh() }
        .onChange(of: preferences) { newValue in
            newValue.save()
            let store = store, username = username
            Task { @MainActor in await NotificationScheduler.shared.sync(username: username, store: store) }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active { Task { await refresh() } }
        }
    }

    @MainActor
    private func refresh() async {
        status = await NotificationScheduler.shared.authorizationStatus()
        await NotificationScheduler.shared.sync(username: username, store: store)
    }
}
