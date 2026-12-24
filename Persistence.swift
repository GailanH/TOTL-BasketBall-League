//
//  Persistence.swift
//  Project_Comp_B
//
//  Created by Gailan Hart on 6/20/25.
//

import CoreData

struct PersistenceController {
    static var shared: PersistenceController = {
        #if DEBUG // DebugTools: UI tests get a fresh in-memory store. Not in release builds.
        if DemoData.isUITesting { return PersistenceController(inMemory: true) }
        #endif
        return PersistenceController()
    }()

    /// Loaded once and shared. Creating a second copy of the same model (e.g. in unit tests)
    /// makes Core Data unsure which entity a `Player(context:)` refers to.
    static let model: NSManagedObjectModel = {
        let bundle = Bundle(for: Player.self)
        guard let url = bundle.url(forResource: "Project_Comp_B", withExtension: "momd"),
              let model = NSManagedObjectModel(contentsOf: url) else {
            fatalError("Couldn't load the Project_Comp_B Core Data model.")
        }
        return model
    }()

    /// In-memory store for SwiftUI previews. Empty; previews create what they need.
    @MainActor
    static let preview = PersistenceController(inMemory: true)

    let container: NSPersistentContainer
    /// Set when the saved data couldn't be opened (for example a failed migration). The app
    /// then shows a recovery screen instead of crashing.
    private(set) var loadError: Error?

    init(inMemory: Bool = false) {
        container = NSPersistentContainer(name: "Project_Comp_B", managedObjectModel: Self.model)
        if let description = container.persistentStoreDescriptions.first {
            if inMemory {
                description.url = URL(fileURLWithPath: "/dev/null")
            }
            // The model is versioned (Project_Comp_B.xcdatamodeld). Adding a version with new
            // optional/defaulted attributes or new entities migrates existing data automatically.
            description.shouldMigrateStoreAutomatically = true
            description.shouldInferMappingModelAutomatically = true
        }
        var failure: Error?
        container.loadPersistentStores { _, error in
            if let error { failure = error }
        }
        loadError = failure
        container.viewContext.automaticallyMergesChangesFromParent = true
        // Two edits to the same record (e.g. staff and a sync later): the newer change wins
        // instead of the save failing.
        container.viewContext.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
    }

    /// Recovery: copies the unreadable data files into a dated backup folder, then starts
    /// fresh. Returns the backup folder (so nothing is truly lost) or throws.
    mutating func backUpAndReset() throws -> URL {
        guard let description = container.persistentStoreDescriptions.first, let storeURL = description.url else {
            throw CocoaError(.fileNoSuchFile)
        }
        let fm = FileManager.default
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let backup = storeURL.deletingLastPathComponent()
            .appendingPathComponent("TOTL-Backups", isDirectory: true)
            .appendingPathComponent(stamp, isDirectory: true)
        try fm.createDirectory(at: backup, withIntermediateDirectories: true)
        for suffix in ["", "-wal", "-shm"] {
            let file = URL(fileURLWithPath: storeURL.path + suffix)
            if fm.fileExists(atPath: file.path) {
                try fm.copyItem(at: file, to: backup.appendingPathComponent(file.lastPathComponent))
            }
        }
        try container.persistentStoreCoordinator.destroyPersistentStore(at: storeURL, ofType: NSSQLiteStoreType)
        var failure: Error?
        container.loadPersistentStores { _, error in
            if let error { failure = error }
        }
        loadError = failure
        if let failure { throw failure }
        return backup
    }
}
