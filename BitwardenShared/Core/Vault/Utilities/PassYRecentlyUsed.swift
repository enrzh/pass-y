// MARK: - PassYRecentlyUsed

/// The rules of the "Recently used" section of the vault home (Pass-Y): which items the user opened last.
///
/// Only cipher ids are stored (no names, no vault data), newest first, at most `maxStored`, per user and on this
/// device only (`AppSettingsStore`, never sent to the server and not part of the layout preferences that
/// `PassYLayoutCloudSync` mirrors to iCloud). The list is removed on logout and account removal. Ids of items that no
/// longer exist, are in the trash or are archived are skipped when the section is built (they stay stored until newer
/// ids push them out); the section shows at most `maxShown` items.
enum PassYRecentlyUsed {
    // MARK: Constants

    /// The id of the home section (also its Customize identifier, see `PassYLayoutPreferences.knownSections`).
    static let sectionId = "PassYRecent"

    /// The most ids stored per user. More than shown, so items in the trash or deleted ones do not empty the section.
    static let maxStored = 8

    /// The most items the section shows.
    static let maxShown = 5

    // MARK: Methods

    /// The stored ids after the user opened the item `id`: `id` first, no repeats, at most `maxStored`. An empty id
    /// changes nothing.
    ///
    /// - Parameters:
    ///   - id: The id of the cipher the user opened.
    ///   - ids: The stored ids, newest first.
    /// - Returns: The new stored ids, newest first.
    ///
    static func recording(_ id: String, in ids: [String]) -> [String] {
        guard !id.isEmpty else { return Array(normalized(ids)) }
        return Array(([id] + normalized(ids).filter { $0 != id }).prefix(maxStored))
    }

    /// The stored ids as read from the store: no empty ids, no repeats (first occurrence kept), at most `maxStored`.
    ///
    /// - Parameter ids: The ids as stored.
    /// - Returns: The ids, newest first.
    ///
    static func normalized(_ ids: [String]) -> [String] {
        var seen = Set<String>()
        return Array(ids.filter { !$0.isEmpty && seen.insert($0).inserted }.prefix(maxStored))
    }

    /// The items the section shows: those of `items` whose id is stored, in the stored order (newest first), at most
    /// `maxShown`. Stored ids without an item (deleted, in the trash, archived, another vault filter) are skipped.
    ///
    /// - Parameters:
    ///   - items: The candidate items (the existing, not deleted items of the vault), in any order.
    ///   - ids: The stored ids, newest first.
    ///   - id: The cipher id of an item.
    /// - Returns: The items of the section.
    ///
    static func shown<Item>(_ items: [Item], ids: [String], id: (Item) -> String?) -> [Item] {
        var byId: [String: Item] = [:]
        for item in items {
            guard let key = id(item), byId[key] == nil else { continue }
            byId[key] = item
        }
        return Array(normalized(ids).compactMap { byId[$0] }.prefix(maxShown))
    }
}
