import XCTest
import CoreData
@testable import Project_Comp_B

final class RankChangeTests: XCTestCase {

    /// Reading a rank back from the store many times leaves it intact. (Reading `newRank`
    /// directly releases the string on every read; see RankChange.rank.)
    func testRankSurvivesRepeatedReadsFromTheStore() throws {
        let context = PersistenceController(inMemory: true).container.viewContext
        let change = RankChange(context: context)
        change.id = UUID()
        change.rank = "Silver III"
        try context.save()
        let id = change.objectID
        context.reset()

        let loaded = try XCTUnwrap(try context.existingObject(with: id) as? RankChange)
        for _ in 0..<200 {
            autoreleasepool { XCTAssertEqual(loaded.rank, "Silver III") }
        }
    }

    /// Core Data properties must not start with a word Objective-C treats as "the caller owns the
    /// result". `RankChange.newRank` predates this rule and is only read through `rank`.
    func testNoOtherPropertyHasAnOwnershipName() {
        let families = ["new", "alloc", "copy", "mutableCopy", "init"]
        var found: [String] = []
        for entity in PersistenceController.model.entities {
            for property in entity.propertiesByName.keys {
                for family in families where property.hasPrefix(family) {
                    let next = property.dropFirst(family.count).first
                    if next == nil || !next!.isLowercase { found.append("\(entity.name ?? "").\(property)") }
                }
            }
        }
        XCTAssertEqual(found, ["RankChange.newRank"])
    }
}
