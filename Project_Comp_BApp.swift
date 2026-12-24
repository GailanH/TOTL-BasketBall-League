import SwiftUI

@main
struct Project_Comp_BApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var storeError: String? = PersistenceController.shared.loadError?.localizedDescription
    let gameNightStore: GameNightStore = CoreDataGameNightStore(
        context: PersistenceController.shared.container.viewContext
    )

    var body: some Scene {
        WindowGroup {
            if let storeError {
                DataRecoveryView(message: storeError) { self.storeError = nil }
            } else {
                ContentView()
                    .environment(\.managedObjectContext, PersistenceController.shared.container.viewContext)
                    .environment(\.gameNightStore, gameNightStore)
            }
        }
    }
}

/// Shown instead of crashing when the saved data can't be opened.
struct DataRecoveryView: View {
    let message: String
    let onRecovered: () -> Void

    @State private var confirmReset = false
    @State private var result: String?

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "externaldrive.badge.exclamationmark")
                .font(.system(size: 48))
                .foregroundColor(.orange)
            Text("TOTL couldn't open its data").font(.title2).bold()
            Text("This can happen after an update. Try closing and reopening the app first. If it keeps happening, you can start fresh: your current data is copied to a backup folder on this device first.")
                .multilineTextAlignment(.center)
                .foregroundColor(.secondary)
            Text(message).font(.caption).foregroundColor(.secondary).multilineTextAlignment(.center)
            if let result { Text(result).foregroundColor(.red).multilineTextAlignment(.center) }
            Button("Back Up and Start Fresh", role: .destructive) { confirmReset = true }
                .buttonStyle(.borderedProminent)
        }
        .padding(32)
        .confirmationDialog("Start fresh?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Back Up and Start Fresh", role: .destructive) { reset() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You'll need to log in or create your account again.")
        }
    }

    private func reset() {
        do {
            _ = try PersistenceController.shared.backUpAndReset()
            onRecovered()
        } catch {
            result = "Couldn't start fresh: \(error.localizedDescription)"
        }
    }
}
