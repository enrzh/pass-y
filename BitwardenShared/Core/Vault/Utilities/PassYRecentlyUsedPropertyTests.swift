import Foundation
import TestHelpers
import Testing

@testable import BitwardenShared

// MARK: - PassYRecentlyUsedPropertyTests

/// Property tests for the "Recently used" section of the vault home (`PassYRecentlyUsed`): what is stored when the
/// user opens an item and which items the section shows (Docs/Invariants.md, R1 to R3).
struct PassYRecentlyUsedPropertyTests {
    // MARK: Generators

    /// A small pool, so repeats and overflow are frequent.
    static let idPool = (0 ..< 14).map { "c\($0)" } + [""]

    /// A stored list as it may come from the store (repeats, empty ids, longer than allowed).
    static func storedIds(_ rng: inout SplitMix64) -> [String] {
        rng.array(length: 0 ... 12) { $0.pick(Self.idPool) }
    }

    // MARK: Tests

    /// R1: opening an item puts it first; the list has no repeats and no empty ids, at most 8 entries, and the other
    /// ids keep their order (the oldest drop out first).
    @Test
    func recordingPutsTheItemFirstAndKeepsTheRest() async {
        await forAll(
            "recently used: recording(id, ids) = id + the rest in order, unique, at most 8",
            cases: 1000,
            generate: { rng in (rng.pick(Self.idPool), Self.storedIds(&rng)) },
            shrink: { input in Shrink.array(input.1).map { (input.0, $0) } },
            holds: { input in
                let (id, stored) = input
                let result = PassYRecentlyUsed.recording(id, in: stored)
                let before = PassYRecentlyUsed.normalized(stored)
                let expectedRest = before.filter { $0 != id }
                guard Set(result).count == result.count,
                      !result.contains(""),
                      result.count <= PassYRecentlyUsed.maxStored else { return false }
                if id.isEmpty { return result == before }
                return result.first == id
                    && Array(result.dropFirst()) == Array(expectedRest.prefix(PassYRecentlyUsed.maxStored - 1))
            },
        )
    }

    /// R2: recording is idempotent for the newest item and never grows the list beyond 8, however often items are
    /// opened.
    @Test
    func repeatedRecordingStaysBounded() async {
        await forAll(
            "recently used: any sequence of opens keeps at most 8 unique ids, newest first",
            cases: 500,
            generate: { rng in rng.array(length: 0 ... 40) { $0.pick(Self.idPool) } },
            shrink: Shrink.array,
            holds: { opens in
                let result = opens.reduce([String]()) { PassYRecentlyUsed.recording($1, in: $0) }
                var expected: [String] = []
                for id in opens.reversed() where !id.isEmpty && !expected.contains(id) {
                    expected.append(id)
                }
                return result == Array(expected.prefix(PassYRecentlyUsed.maxStored))
                    && PassYRecentlyUsed.recording(result.first ?? "", in: result) == result
            },
        )
    }

    /// R3: the section shows only items that exist (the candidates the vault list passes: not deleted, not in the
    /// trash, not archived), in the stored order, at most 5, each once; stored ids without an item are skipped.
    @Test
    func shownItemsExistInStoredOrderAtMostFive() async {
        await forAll(
            "recently used: shown(items, ids) = first 5 stored ids that have an item, in stored order",
            cases: 1000,
            generate: { rng in
                let candidates = rng.shuffled(rng.subset(of: Self.idPool.filter { !$0.isEmpty }, chance: 0.5))
                return (candidates, Self.storedIds(&rng))
            },
            shrink: { input in Shrink.array(input.1).map { (input.0, $0) } },
            holds: { input in
                let (candidates, stored) = input
                let shown = PassYRecentlyUsed.shown(candidates, ids: stored, id: { $0 })
                let expected = PassYRecentlyUsed.normalized(stored).filter(candidates.contains)
                return shown == Array(expected.prefix(PassYRecentlyUsed.maxShown))
                    && shown.allSatisfy(candidates.contains)
                    && Set(shown).count == shown.count
            },
        )
    }
}
