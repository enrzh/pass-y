import BitwardenSdk
import Foundation
import SwiftUI
import TestHelpers
import Testing

@testable import BitwardenShared

// MARK: - PassYLayoutPreferencesPropertyTests

/// Property tests for the Customize layout preferences: encoding, migration, ordering and moving.
///
/// Guards the layout rounds of Pass-Y (v1.31/v1.32: "no data loss in layout migration", "nothing disappears from the
/// home", "orders keep identifiers the vault does not have").
struct PassYLayoutPreferencesPropertyTests {
    // MARK: Generators

    static let folderIds = (0 ..< 6).map { "folder:f\($0)" }
    static let junkIds = ["gone-1", "gone-2", "folder:deleted", "noFolder-x"]
    static var elementPool: [String] { PassYLayoutPreferences.knownTiles + folderIds + ["noFolder"] + junkIds }
    static var sectionPool: [String] { PassYLayoutPreferences.knownSections + ["Unknown", "Other"] }

    /// A permutation of a random subset (unique identifiers, like a stored order).
    static func order(_ rng: inout SplitMix64, from pool: [String]) -> [String] {
        rng.shuffled(rng.subset(of: pool, chance: 0.5))
    }

    static func generatePreferences(_ rng: inout SplitMix64) -> PassYLayoutPreferences {
        var home = PassYLayoutPreferences.Home()
        home.tileOrder = order(&rng, from: elementPool)
        home.tileRows = Set(rng.subset(of: PassYLayoutPreferences.knownTiles))
        home.folderCards = Set(rng.subset(of: folderIds + ["noFolder"]))
        home.cardColors = rng.pick(PassYLayoutPreferences.CardColors.allCases)
        home.hidesEmptyCards = rng.bool()
        home.sectionOrder = order(&rng, from: sectionPool)
        home.hiddenSections = Set(rng.subset(of: sectionPool))
        home.collapsedSections = Set(rng.subset(of: sectionPool))
        var rows = PassYLayoutPreferences.Rows()
        rows.showsSubtitle = rng.bool()
        rows.showsIcon = rng.bool()
        rows.showsFavoriteBadge = rng.bool()
        rows.showsSharedBadge = rng.bool()
        rows.showsAttachmentBadge = rng.bool()
        var codes = PassYLayoutPreferences.Codes()
        codes.groupsDigits = rng.bool()
        codes.showsCountdownRing = rng.bool()
        codes.showsCountdownSeconds = rng.bool()
        return PassYLayoutPreferences(home: home, rows: rows, codes: codes)
    }

    static func shrinkPreferences(_ preferences: PassYLayoutPreferences) -> [PassYLayoutPreferences] {
        var result: [PassYLayoutPreferences] = []
        for smaller in Shrink.array(preferences.home.tileOrder) {
            var copy = preferences
            copy.home.tileOrder = smaller
            result.append(copy)
        }
        for smaller in Shrink.array(preferences.home.sectionOrder) {
            var copy = preferences
            copy.home.sectionOrder = smaller
            result.append(copy)
        }
        return result
    }

    // MARK: Encoding and migration

    /// Encoding and decoding never changes the preferences (no data loss in a save/load cycle).
    @Test
    func encodeDecodeRoundTrip() async {
        await forAll(
            "80b453414: layout: decode(encode(p)) == p",
            cases: 1000,
            generate: Self.generatePreferences,
            shrink: Self.shrinkPreferences,
            holds: { preferences in
                let data = try JSONEncoder().encode(preferences)
                return try JSONDecoder().decode(PassYLayoutPreferences.self, from: data) == preferences
            },
        )
    }

    /// Decoding is idempotent even for stored orders with repeats (the decoder drops repeats): decoding what a decode
    /// produced changes nothing.
    @Test
    func decodingIsIdempotentAndDropsRepeats() async {
        await forAll(
            "80b453414: layout: decode(encode(decode(x))) == decode(x), orders without repeats",
            cases: 500,
            generate: { rng -> PassYLayoutPreferences in
                var preferences = Self.generatePreferences(&rng)
                // Repeats as an older or hand-edited payload may hold them.
                preferences.home.tileOrder += rng.array(length: 0 ... 4) { $0.pick(Self.elementPool) }
                preferences.home.sectionOrder += rng.array(length: 0 ... 3) { $0.pick(Self.sectionPool) }
                return preferences
            },
            holds: { preferences in
                let decoder = JSONDecoder()
                let once = try decoder.decode(
                    PassYLayoutPreferences.self,
                    from: JSONEncoder().encode(preferences),
                )
                let twice = try decoder.decode(PassYLayoutPreferences.self, from: JSONEncoder().encode(once))
                return once == twice
                    && Set(once.home.tileOrder).count == once.home.tileOrder.count
                    && Set(once.home.sectionOrder).count == once.home.sectionOrder.count
                    && Set(once.home.tileOrder) == Set(preferences.home.tileOrder)
                    && Set(once.home.sectionOrder) == Set(preferences.home.sectionOrder)
            },
        )
    }

    /// A version 1 payload keeps everything it had: hidden tiles become folder rows (`tileRows`), the countdown
    /// switches are switched back on (nobody keeps a hidden countdown without a way back), the version is current.
    @Test
    func versionOneMigrationKeepsAllFields() async {
        await forAll(
            "80b453414: layout: v1 payload migrates without data loss",
            cases: 500,
            generate: { rng in
                (
                    rng.subset(of: PassYLayoutPreferences.knownTiles),
                    Self.order(&rng, from: PassYLayoutPreferences.knownTiles),
                    rng.bool(),
                    rng.bool(),
                    rng.bool(),
                )
            },
            holds: { input in
                let (hidden, order, subtitle, ring, seconds) = input
                let json: [String: Any] = [
                    "version": 1,
                    "home": ["hiddenTiles": hidden, "tileOrder": order],
                    "rows": ["showsSubtitle": subtitle],
                    "codes": ["showsCountdownRing": ring, "showsCountdownSeconds": seconds],
                ]
                let data = try JSONSerialization.data(withJSONObject: json)
                let decoded = try JSONDecoder().decode(PassYLayoutPreferences.self, from: data)
                return decoded.home.tileRows == Set(hidden)
                    && decoded.home.tileOrder == order
                    && decoded.rows.showsSubtitle == subtitle
                    && decoded.codes.showsCountdownRing
                    && decoded.codes.showsCountdownSeconds
                    && decoded.version == PassYLayoutPreferences.currentVersion
            },
        )
    }

    /// Decoding never fails and never loses what it understands: a payload with missing fields, wrong types or an
    /// unknown card colour (a newer version) decodes field by field, the rest takes the defaults.
    @Test
    func lenientDecodingKeepsValidFields() async {
        await forAll(
            "80b453414: layout: unknown or broken fields fall back, valid ones stay",
            cases: 500,
            generate: { rng in (Self.generatePreferences(&rng), rng.int(0 ... 4)) },
            holds: { input in
                let (preferences, brokenCase) = input
                var object = try #require(
                    JSONSerialization.jsonObject(with: JSONEncoder().encode(preferences)) as? [String: Any],
                )
                var home = try #require(object["home"] as? [String: Any])
                switch brokenCase {
                case 0: home["cardColors"] = "neon" // a colour of a newer version
                case 1: home["tileRows"] = "not a list"
                case 2: home["hidesEmptyCards"] = nil
                case 3: object["rows"] = nil
                default: object["extraFieldOfANewerVersion"] = ["x": 1]
                }
                object["home"] = home
                let decoded = try JSONDecoder().decode(
                    PassYLayoutPreferences.self,
                    from: JSONSerialization.data(withJSONObject: object),
                )
                var expected = preferences
                switch brokenCase {
                case 0: expected.home.cardColors = .colorful
                case 1: expected.home.tileRows = []
                case 2: expected.home.hidesEmptyCards = true
                case 3: expected.rows = PassYLayoutPreferences.Rows()
                default: break
                }
                return decoded == expected
            },
        )
    }

    // MARK: Ordering

    /// `ordered` loses and invents nothing, keeps the items outside the order in place, puts the others in the order's
    /// sequence, and an empty order changes nothing.
    @Test
    func orderedIsAStablePermutation() async {
        await forAll(
            "80b453414: layout: ordered(items, by: order) is a permutation; unlisted items keep their position",
            cases: 1000,
            generate: { rng in
                (rng.shuffled(rng.subset(of: Self.elementPool, chance: 0.6)), Self.order(&rng, from: Self.elementPool))
            },
            shrink: { input in Shrink.array(input.0).map { ($0, input.1) } },
            holds: { input in
                let (items, order) = input
                let result = PassYLayoutPreferences.ordered(items, by: order, id: { $0 })
                guard result.sorted() == items.sorted() else { return false }
                for (index, item) in items.enumerated() where !order.contains(item) && result[index] != item {
                    return false
                }
                let listed = result.filter(order.contains)
                let expectedListed = order.filter(Set(items).contains)
                return listed == expectedListed
                    && PassYLayoutPreferences.ordered(result, by: order, id: { $0 }) == result
                    && PassYLayoutPreferences.ordered(items, by: [], id: { $0 }) == items
            },
        )
    }

    /// The home split never drops an element: cards and rows together are the input, each in the user's order, and an
    /// element is a card exactly when `isCard` says so.
    @Test
    func partitionCardsLosesNothing() async {
        await forAll(
            "80b453414: layout: partitionCards(items) = cards + rows = items, in the user's order",
            cases: 1000,
            generate: { rng in
                (Self.generatePreferences(&rng), rng.shuffled(rng.subset(of: Self.elementPool, chance: 0.7)))
            },
            holds: { input in
                let (preferences, items) = input
                let split = preferences.partitionCards(items, id: { $0 })
                let ordered = PassYLayoutPreferences.ordered(items, by: preferences.home.tileOrder, id: { $0 })
                return (split.cards + split.rows).sorted() == items.sorted()
                    && split.cards.allSatisfy(preferences.isCard)
                    && split.rows.allSatisfy { !preferences.isCard($0) }
                    && split.cards == ordered.filter(preferences.isCard)
                    && split.rows == ordered.filter { !preferences.isCard($0) }
            },
        )
    }

    /// The section split never drops a section, and hidden ones are exactly the hidden set.
    @Test
    func partitionSectionsLosesNothing() async {
        await forAll(
            "80b453414: layout: partitionSections(items) = visible + hidden = items",
            cases: 1000,
            generate: { rng in
                (Self.generatePreferences(&rng), rng.shuffled(rng.subset(of: Self.sectionPool, chance: 0.8)))
            },
            holds: { input in
                let (preferences, items) = input
                let split = preferences.partitionSections(items, id: { $0 })
                return (split.visible + split.hidden).sorted() == items.sorted()
                    && split.hidden.allSatisfy(preferences.home.hiddenSections.contains)
                    && split.visible.allSatisfy { preferences.isSectionVisible($0) }
            },
        )
    }

    /// Whatever the stored order holds (repeats, identifiers the vault does not have), the known tiles and sections
    /// all come back exactly once.
    @Test
    func knownTilesAndSectionsAlwaysComplete() async {
        await forAll(
            "80b453414: layout: orderedTiles/orderedSections are permutations of the known lists",
            cases: 500,
            generate: { rng in
                var preferences = PassYLayoutPreferences.default
                preferences.home.tileOrder = rng.array(length: 0 ... 20) { $0.pick(Self.elementPool) }
                preferences.home.sectionOrder = rng.array(length: 0 ... 12) { $0.pick(Self.sectionPool) }
                return preferences
            },
            holds: { preferences in
                preferences.orderedTiles.sorted() == PassYLayoutPreferences.knownTiles.sorted()
                    && preferences.orderedSections.sorted() == PassYLayoutPreferences.knownSections.sorted()
            },
        )
    }

    /// A section added after 1.32.8 ("Recently used") in a layout stored or synced by 1.32.8 (its five sections in any
    /// order, repeats, unknown identifiers, hidden and collapsed sets, as JSON of that version): the payload decodes,
    /// the new section comes back exactly once, at its natural place (first, under the cards) when the stored order
    /// does not list it, shown and expanded; the old sections keep their relative order. And the other way round: an
    /// app that knows only the 1.32.8 sections ignores the new identifier in an order written by this version.
    @Test
    func newSectionAppearsExactlyOnceInOldLayouts() async {
        let oldSections = ["PassYTypes", "Favorites", "Folders", "NoFolder", "Collections"]
        let new = PassYLayoutPreferences.recentlyUsedSectionId
        await forAll(
            "home redesign: a 1.32.8 layout shows the new section exactly once, old order kept",
            cases: 500,
            generate: { rng in
                let order = rng.array(length: 0 ... 9) { $0.pick(oldSections + ["Unknown"]) }
                let hidden = rng.subset(of: oldSections)
                let collapsed = rng.subset(of: oldSections)
                let newerOrder = rng.shuffled(rng.subset(of: PassYLayoutPreferences.knownSections, chance: 0.7))
                return (order, hidden, collapsed, newerOrder)
            },
            holds: { input in
                let (order, hidden, collapsed, newerOrder) = input
                // The home object exactly as 1.32.8 wrote it (version 2, no field of this version).
                let json: [String: Any] = [
                    "version": 2,
                    "home": [
                        "tileOrder": [], "tileRows": [], "folderCards": [], "cardColors": "colorful",
                        "hidesEmptyCards": true, "sectionOrder": order, "hiddenSections": hidden,
                        "collapsedSections": collapsed,
                    ],
                ]
                let decoded = try JSONDecoder().decode(
                    PassYLayoutPreferences.self,
                    from: JSONSerialization.data(withJSONObject: json),
                )
                let sections = decoded.orderedSections
                let oldSectionsInOrder = PassYLayoutPreferences.ordered(
                    oldSections,
                    by: decoded.home.sectionOrder,
                    id: { $0 },
                )
                // An app knowing only the old sections orders them by an order written by this version.
                let olderAppView = PassYLayoutPreferences.ordered(oldSections, by: newerOrder, id: { $0 })
                return decoded.version == PassYLayoutPreferences.currentVersion
                    && sections.count { $0 == new } == 1
                    && sections.first == new
                    && sections.filter { $0 != new } == oldSectionsInOrder
                    && decoded.isSectionVisible(new)
                    && !decoded.home.collapsedSections.contains(new)
                    && olderAppView.sorted() == oldSections.sorted()
                    && olderAppView == PassYLayoutPreferences.ordered(
                        oldSections,
                        by: newerOrder.filter { $0 != new },
                        id: { $0 },
                    )
            },
        )
    }

    // MARK: Moving

    /// `passYMove` is SwiftUI's `move(fromOffsets:toOffset:)` (oracle), for every valid and many invalid offsets.
    @Test
    func passYMoveMatchesSwiftUI() async {
        await forAll(
            "80b453414: layout: passYMove == SwiftUI move(fromOffsets:toOffset:)",
            cases: 1000,
            generate: { rng in
                let count = rng.int(0 ... 8)
                let source = IndexSet(rng.subset(of: Array(0 ..< count), chance: 0.4))
                return (Array(0 ..< count), source, rng.int(0 ... count))
            },
            holds: { input in
                let (array, source, destination) = input
                var mine = array
                mine.passYMove(fromOffsets: source, toOffset: destination)
                var oracle = array
                oracle.move(fromOffsets: source, toOffset: destination)
                return mine == oracle
            },
        )
    }

    /// Moving elements or sections keeps the set of identifiers (also those the vault does not have, and sections of
    /// a newer app version), repeats do not appear, and the shown order is the SwiftUI move of the shown order.
    @Test
    func moveElementsKeepsEveryIdentifier() async {
        await forAll(
            "80b453414: layout: moveElements/moveSections keep all identifiers, no repeats",
            cases: 1000,
            generate: { rng in
                let preferences = Self.generatePreferences(&rng)
                let folders = rng.subset(of: Self.folderIds, chance: 0.6)
                let count = PassYLayoutPreferences.knownTiles.count + folders.count
                let source = IndexSet(rng.subset(of: Array(0 ..< count), chance: 0.3))
                let sectionCount = PassYLayoutPreferences.knownSections.count
                let sectionSource = IndexSet(rng.subset(of: Array(0 ..< sectionCount), chance: 0.3))
                return (preferences, folders, (source, rng.int(0 ... count)), (sectionSource, rng.int(0 ... sectionCount)))
            },
            holds: { input in
                let (preferences, folders, elementMove, sectionMove) = input
                var moved = preferences
                moved.moveElements(folders: folders, fromOffsets: elementMove.0, toOffset: elementMove.1)
                var oracle = preferences.orderedElements(folders: folders)
                oracle.move(fromOffsets: elementMove.0, toOffset: elementMove.1)
                let before = Set(preferences.home.tileOrder)
                var movedSections = preferences
                movedSections.moveSections(fromOffsets: sectionMove.0, toOffset: sectionMove.1)
                var sectionOracle = preferences.orderedSections
                sectionOracle.move(fromOffsets: sectionMove.0, toOffset: sectionMove.1)
                let sectionOrder = movedSections.home.sectionOrder
                return moved.orderedElements(folders: folders) == oracle
                    && Set(moved.home.tileOrder).isSuperset(of: before)
                    && Set(moved.home.tileOrder).count == moved.home.tileOrder.count
                    && movedSections.orderedSections == sectionOracle
                    && Set(sectionOrder).isSuperset(of: preferences.home.sectionOrder)
                    && Set(sectionOrder).count == sectionOrder.count
            },
        )
    }

    /// Card moves, exhaustive for up to six cards, every card and every move: the result is a permutation of the cards
    /// with exactly the expected neighbour swap, `canMove` is `false` exactly when nothing changes, and identifiers of
    /// elements that are not shown stay stored (after the cards).
    ///
    /// This is a proof over the finite domain (n = 0...6 cards x every card x 4 moves x 2 hidden-identifier states).
    @Test
    func cardMovesExhaustiveForUpToSixCards() {
        var checked = 0
        for count in 0 ... 6 {
            let cards = (0 ..< count).map { "c\($0)" }
            for id in cards {
                for move in PassYLayoutPreferences.CardMove.allCases {
                    for stored in [[], ["gone-1", "c1"]] {
                        var preferences = PassYLayoutPreferences.default
                        preferences.home.tileOrder = stored
                        preferences.moveCard(id, move, among: cards)
                        let index = cards.firstIndex(of: id)!
                        var expected = cards
                        expected.remove(at: index)
                        let target = switch move {
                        case .toFront: 0
                        case .earlier: max(index - 1, 0)
                        case .later: min(index + 1, count - 1)
                        case .toEnd: count - 1
                        }
                        expected.insert(id, at: target)
                        let canMove = PassYLayoutPreferences.canMove(id, move, among: cards)
                        let changed = expected != cards
                        #expect(canMove == changed, "canMove \(id) \(move) among \(count)")
                        if canMove {
                            #expect(Array(preferences.home.tileOrder.prefix(count)) == expected)
                            #expect(Set(preferences.home.tileOrder) == Set(expected).union(stored))
                            #expect(Set(preferences.home.tileOrder).count == preferences.home.tileOrder.count)
                        } else {
                            #expect(preferences.home.tileOrder == stored, "a no-op move must not touch the order")
                        }
                        checked += 1
                    }
                }
            }
        }
        #expect(checked == (1 + 2 + 3 + 4 + 5 + 6) * 4 * 2 + 0)
    }

    // MARK: Switches

    /// `setCard`/`isCard` and `setSection` are inverses and touch nothing else.
    @Test
    func switchesAreExactInverses() async {
        await forAll(
            "80b453414: layout: setCard/setSection round trip, no side effects",
            cases: 1000,
            generate: { rng in
                (Self.generatePreferences(&rng), rng.pick(Self.elementPool), rng.pick(Self.sectionPool), rng.bool())
            },
            holds: { input in
                let (preferences, element, section, flag) = input
                var changed = preferences
                changed.setCard(element, flag)
                changed.setSection(section, visible: flag)
                changed.setSection(section, collapsed: flag)
                var restored = changed
                restored.setCard(element, preferences.isCard(element))
                restored.setSection(section, visible: preferences.isSectionVisible(section))
                restored.setSection(section, collapsed: preferences.home.collapsedSections.contains(section))
                return changed.isCard(element) == flag
                    && changed.isSectionVisible(section) == flag
                    && changed.home.collapsedSections.contains(section) == flag
                    && restored == preferences
                    && changed.home.tileOrder == preferences.home.tileOrder
            },
        )
    }

    // MARK: Vault list tie-in

    /// Every type tile of the home has an element identifier that Customize knows, and the folder elements are told
    /// apart from type tiles (exhaustive over every `VaultListGroup` case of the home, a proof over that finite set).
    @Test
    func homeElementIdentifiersAreKnown() {
        let tiles: [VaultListGroup] = [
            .archive, .bankAccount, .card, .driversLicense, .identity, .login, .passport, .secureNote, .sshKey,
            .totp, .trash,
        ]
        #expect(Set(tiles.compactMap(\.passYHomeElementId)) == Set(PassYLayoutPreferences.knownTiles))
        let allTiles = tiles.allSatisfy { $0.isCategoryTile }
        #expect(allTiles)
        let ids = tiles.compactMap(\.passYHomeElementId)
        let areTypeTiles = ids.allSatisfy { !PassYLayoutPreferences.isFolderElement($0) }
        #expect(areTypeTiles)
        #expect(VaultListGroup.noFolder.passYHomeElementId == "noFolder")
        #expect(PassYLayoutPreferences.isFolderElement("noFolder"))
        #expect(VaultListGroup.collection(id: "c", name: "c", organizationId: "o").passYHomeElementId == nil)
    }

    /// "Hide empty cards" (guards 1.32.1 "The home leaves out type cards without items"): the filter drops exactly the
    /// item type tiles with count 0, never a folder card, never Archive or Trash and never a tile with items.
    @Test
    func emptyTypeCardFilterDropsOnlyEmptyTiles() async {
        let tiles: [VaultListGroup] = [
            .archive, .bankAccount, .card, .driversLicense, .identity, .login, .passport, .secureNote, .sshKey,
            .totp, .trash,
        ]
        await forAll(
            "6487cdace: hide empty cards drops exactly empty type tiles",
            cases: 500,
            generate: { rng in
                let items = tiles.map { VaultListItem.fixtureGroup(group: $0, count: rng.bool() ? 0 : rng.int(1 ... 50)) }
                let folders = rng.array(length: 0 ... 4) { rng in
                    VaultListItem.fixtureGroup(group: .folder(id: rng.hex(length: 6), name: "f"), count: rng.int(0 ... 3))
                }
                return rng.shuffled(items + folders)
            },
            holds: { items in
                let kept = items.filter { !$0.isEmptyPassYTypeCard }
                let dropped = items.filter(\.isEmptyPassYTypeCard)
                return dropped.allSatisfy { item in
                    if case let .group(group, count) = item.itemType { return group.isCategoryTile && count == 0 }
                    return false
                } && dropped.count == items.count(where: { item in
                    if case let .group(group, count) = item.itemType {
                        return group.isCategoryTile && count == 0 && group != .archive && group != .trash
                    }
                    return false
                }) && kept.count + dropped.count == items.count
                    && items.filter { item in
                        if case let .group(group, _) = item.itemType { return !group.isCategoryTile }
                        return false
                    }.allSatisfy { kept.contains($0) }
            },
        )
    }
}

private extension VaultListItem {
    static func fixtureGroup(group: VaultListGroup, count: Int) -> VaultListItem {
        VaultListItem(id: UUID().uuidString, itemType: .group(group, count))
    }
}
