import BitwardenKitMocks
import BitwardenSdk
import CoreData
import Foundation
import TestHelpers
import Testing

@testable import BitwardenShared

// MARK: - CipherDecodeCachePropertyTests

/// Seeded property tests (invariant H1 in `Docs/Invariants.md`): the cached cipher publisher output is equal to a
/// fresh full read after every operation of a random sequence.
struct CipherDecodeCachePropertyTests {
    // MARK: Types

    enum Operation: CustomStringConvertible {
        case upsert(id: Int, name: String)
        case upsertSame(id: Int)
        case delete(id: Int)
        case replace(ids: [Int], name: String)
        case deleteAll
        case otherUserUpsert(id: Int)

        var description: String {
            switch self {
            case let .upsert(id, name): "upsert(\(id),\(name))"
            case let .upsertSame(id): "upsertSame(\(id))"
            case let .delete(id): "delete(\(id))"
            case let .replace(ids, name): "replace(\(ids),\(name))"
            case .deleteAll: "deleteAll"
            case let .otherUserUpsert(id): "otherUserUpsert(\(id))"
            }
        }
    }

    // MARK: Generators

    static func generate(_ rng: inout SplitMix64) -> [Operation] {
        rng.array(length: 1 ... 14) { rng in
            let id = rng.int(0 ... 7)
            let name = rng.string(from: Array("abcxyz"), length: 1 ... 3)
            switch rng.int(0 ... 9) {
            case 0, 1, 2: return .upsert(id: id, name: name)
            case 3: return .upsertSame(id: id)
            case 4, 5: return .delete(id: id)
            case 6, 7: return .replace(ids: rng.subset(of: Array(0 ... 7)), name: name)
            case 8: return .deleteAll
            default: return .otherUserUpsert(id: id)
            }
        }
    }

    static func cipher(_ id: Int, _ name: String) -> Cipher {
        Cipher.fixture(id: "id-\(id)", name: name)
    }

    static func apply(_ operation: Operation, to store: DataStore) async throws {
        switch operation {
        case let .upsert(id, name):
            try await store.upsertCipher(cipher(id, name), userId: "1")
        case let .upsertSame(id):
            try await store.upsertCipher(cipher(id, "same"), userId: "1")
        case let .delete(id):
            try await store.deleteCipher(id: "id-\(id)", userId: "1")
        case let .replace(ids, name):
            try await store.replaceCiphers(ids.map { cipher($0, name) }, userId: "1")
        case .deleteAll:
            try await store.deleteAllCiphers(userId: "1")
        case let .otherUserUpsert(id):
            try await store.upsertCipher(cipher(id, "other"), userId: "2")
        }
    }

    // MARK: Tests

    /// H1a: run through the cache after every operation, the stored rows give exactly what an uncached conversion of
    /// them gives, and the cache never holds more entries than rows. Deterministic (no waiting for emissions).
    @Test
    func cacheEqualsFreshConversion() async {
        await forAll(
            "H1a: decode cache output == uncached conversion after every operation",
            cases: 200,
            generate: Self.generate,
            shrink: { Shrink.array($0) },
            holds: { operations in
                let store = DataStore(errorReporter: MockErrorReporter(), storeType: .memory)
                let cache = CipherDecodeCache()
                for operation in operations {
                    try await Self.apply(operation, to: store)
                    let (cached, fresh, rows) = try await store.backgroundContext.perform {
                        let request = CipherData.fetchByUserIdRequest(userId: "1")
                        request.sortDescriptors = [NSSortDescriptor(keyPath: \CipherData.id, ascending: true)]
                        let objects = try store.backgroundContext.fetch(request)
                        return (try cache.ciphers(for: objects), try objects.map(Cipher.init), objects.count)
                    }
                    if cached != fresh || cache.entryCount != rows { return false }
                }
                return true
            },
        )
    }

    /// H1b: the publisher itself: after every operation of a random sequence the latest emission becomes equal to a
    /// fresh full read (sorted by id). A stale cached cipher would never become equal and fails after the timeout.
    @Test
    func publisherEqualsFreshRead() async {
        await forAll(
            "H1b: cipherPublisher emission == fresh full read after every operation",
            cases: 25,
            generate: Self.generate,
            shrink: { Shrink.array($0) },
            holds: { operations in
                let store = DataStore(errorReporter: MockErrorReporter(), storeType: .memory)
                let latest = LatestBox()
                let cancellable = store.cipherPublisher(userId: "1").sink(receiveCompletion: { _ in }) { latest.set($0) }
                defer { cancellable.cancel() }
                for operation in operations {
                    try await Self.apply(operation, to: store)
                    let expected = try await store.fetchAllCiphers(userId: "1").sorted { ($0.id ?? "") < ($1.id ?? "") }
                    var matched = false
                    for _ in 0 ..< 500 {
                        if latest.get() == expected { matched = true; break }
                        try await Task.sleep(nanoseconds: 10_000_000)
                    }
                    if !matched { return false }
                }
                return true
            },
        )
    }
}

private final class LatestBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: [Cipher]?
    func set(_ new: [Cipher]) { lock.withLock { value = new } }
    func get() -> [Cipher]? { lock.withLock { value } }
}
