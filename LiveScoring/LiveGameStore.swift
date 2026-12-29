import Foundation
import CoreData

/// Keeps games in progress on this device, one file each, so a closed or crashed app never
/// loses one. Written after every tap.
struct LiveGameStore {
    let directory: URL

    static let shared = LiveGameStore(
        directory: (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                    ?? FileManager.default.temporaryDirectory).appendingPathComponent("LiveGames", isDirectory: true)
    )

    /// The store that goes with a league's data. The real league uses `shared`. A throwaway league
    /// (one whose context has been given a name, like a demo) gets its own temporary folder, so
    /// its games are never offered in the real one.
    static func store(for context: NSManagedObjectContext) -> LiveGameStore {
        guard let name = context.name else { return shared }
        let folder = "LiveGames-\(name)-\(UInt(bitPattern: ObjectIdentifier(context).hashValue))"
        return LiveGameStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(folder, isDirectory: true))
    }

    private func file(_ id: UUID) -> URL { directory.appendingPathComponent("\(id.uuidString).json") }

    func save(_ game: LiveGame) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(game).write(to: file(game.id), options: .atomic)
    }

    func load(_ id: UUID) -> LiveGame? {
        (try? Data(contentsOf: file(id))).flatMap { try? JSONDecoder().decode(LiveGame.self, from: $0) }
    }

    func delete(_ id: UUID) {
        try? FileManager.default.removeItem(at: file(id))
    }

    func deleteAll() {
        try? FileManager.default.removeItem(at: directory)
    }

    /// Games with at least one event, most recently scored first. A file that can't be read is
    /// skipped but left where it is.
    func inProgress() -> [LiveGame] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.pathExtension == "json" }
            .compactMap { UUID(uuidString: $0.deletingPathExtension().lastPathComponent) }
            .compactMap(load)
            .filter { !$0.events.isEmpty }
            .sorted { $0.updatedAt > $1.updatedAt }
    }
}
