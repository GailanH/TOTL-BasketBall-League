import CoreData

extension RankChange {
    /// The tier the player moved to. Always use this, never `newRank`.
    ///
    /// Objective-C gives a method whose name starts with "new" a special meaning: the caller owns
    /// what it returns. Swift follows that when it reads the Core Data property `newRank`, but
    /// Core Data's getter doesn't hand over ownership, so every direct read releases the string
    /// once too often. With a longer rank name loaded from disk ("Silver III", "Bronze III") that
    /// crashed the app when the Rank Timeline closed. Key-value access isn't affected.
    var rank: String? {
        get { value(forKey: "newRank") as? String }
        set { setValue(newValue, forKey: "newRank") }
    }
}
