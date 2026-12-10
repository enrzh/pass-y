import BitwardenKitMocks
import BitwardenSdk
import CoreData
import XCTest

@testable import BitwardenShared

/// Unit tests for the decoded cipher cache of `cipherPublisher(userId:)` (invalidation edge cases).
class CipherDecodeCacheTests: BitwardenTestCase {
    // MARK: Properties

    var cache: CipherDecodeCache!
    var subject: DataStore!

    // MARK: Setup & Teardown

    override func setUp() {
        super.setUp()
        cache = CipherDecodeCache()
        subject = DataStore(errorReporter: MockErrorReporter(), storeType: .memory)
    }

    override func tearDown() {
        super.tearDown()
        cache = nil
        subject = nil
    }

    // MARK: Tests

    /// A second pass over unchanged rows decodes nothing and returns equal ciphers.
    func test_unchanged_decodesNothing() async throws {
        try await subject.replaceCiphers((0 ..< 20).map { Cipher.fixture(id: "id-\($0)", name: "N\($0)") }, userId: "1")
        let first = try await read(userId: "1")
        XCTAssertEqual(cache.decodeCount, 20)
        let second = try await read(userId: "1")
        XCTAssertEqual(cache.decodeCount, 20)
        XCTAssertEqual(first, second)
    }

    /// Upserting one existing cipher decodes exactly that one cipher and shows the new value.
    func test_upsert_existing_decodesOnlyThatCipher() async throws {
        try await subject.replaceCiphers((0 ..< 20).map { Cipher.fixture(id: "id-\($0)", name: "N\($0)") }, userId: "1")
        _ = try await read(userId: "1")
        try await subject.upsertCipher(Cipher.fixture(id: "id-3", name: "Changed"), userId: "1")
        let result = try await read(userId: "1")
        XCTAssertEqual(cache.decodeCount, 21)
        XCTAssertEqual(result.first { $0.id == "id-3" }?.name, "Changed")
        XCTAssertEqual(result.count, 20)
    }

    /// Upserting an identical cipher keeps the value (served from the cache or decoded, never different).
    func test_upsert_identical_keepsValue() async throws {
        let cipher = Cipher.fixture(id: "a", name: "Same")
        try await subject.upsertCipher(cipher, userId: "1")
        _ = try await read(userId: "1")
        try await subject.upsertCipher(cipher, userId: "1")
        let result = try await read(userId: "1")
        XCTAssertEqual(result, [cipher])
    }

    /// Upserting a new cipher adds one entry.
    func test_upsert_new_decodesOnlyThatCipher() async throws {
        try await subject.upsertCipher(Cipher.fixture(id: "a"), userId: "1")
        _ = try await read(userId: "1")
        try await subject.upsertCipher(Cipher.fixture(id: "b"), userId: "1")
        let result = try await read(userId: "1")
        XCTAssertEqual(cache.decodeCount, 2)
        XCTAssertEqual(result.map(\.id), ["a", "b"])
    }

    /// A deleted cipher disappears from the result and from the cache.
    func test_delete_dropsEntry() async throws {
        try await subject.replaceCiphers([Cipher.fixture(id: "a"), Cipher.fixture(id: "b")], userId: "1")
        _ = try await read(userId: "1")
        XCTAssertEqual(cache.entryCount, 2)
        try await subject.deleteCipher(id: "a", userId: "1")
        let result = try await read(userId: "1")
        XCTAssertEqual(result.map(\.id), ["b"])
        XCTAssertEqual(cache.entryCount, 1)
    }

    /// Deleting and re-adding a cipher id with different content never serves the old cipher.
    func test_deleteThenReinsert_servesNewContent() async throws {
        try await subject.upsertCipher(Cipher.fixture(id: "a", name: "Old"), userId: "1")
        _ = try await read(userId: "1")
        try await subject.deleteCipher(id: "a", userId: "1")
        _ = try await read(userId: "1")
        try await subject.upsertCipher(Cipher.fixture(id: "a", name: "New"), userId: "1")
        let result = try await read(userId: "1")
        XCTAssertEqual(result.map(\.name), ["New"])
    }

    /// A batch replace with different content (same ids) never serves the old ciphers.
    func test_replace_servesNewContent() async throws {
        try await subject.replaceCiphers([Cipher.fixture(id: "a", name: "Old"), Cipher.fixture(id: "b", name: "Old")], userId: "1")
        _ = try await read(userId: "1")
        try await subject.replaceCiphers([Cipher.fixture(id: "a", name: "New"), Cipher.fixture(id: "c", name: "New")], userId: "1")
        let result = try await read(userId: "1")
        XCTAssertEqual(result.map(\.id), ["a", "c"])
        XCTAssertEqual(result.map(\.name), ["New", "New"])
    }

    /// Deleting all ciphers empties the result and the cache.
    func test_deleteAll_emptiesCache() async throws {
        try await subject.replaceCiphers([Cipher.fixture(id: "a")], userId: "1")
        _ = try await read(userId: "1")
        try await subject.deleteAllCiphers(userId: "1")
        let result = try await read(userId: "1")
        XCTAssertEqual(result, [])
        XCTAssertEqual(cache.entryCount, 0)
    }

    /// Rows that cannot be decoded throw as before and are never cached; the cache still works afterwards.
    func test_undecodableRow_throwsAndIsNotCached() async throws {
        try await subject.upsertCipher(Cipher.fixture(id: "a"), userId: "1")
        try await subject.backgroundContext.performAndSave {
            let row = try self.subject.backgroundContext.fetch(CipherData.fetchByIdRequest(id: "a", userId: "1"))[0]
            row.modelData = Data("not json".utf8)
        }
        do {
            _ = try await read(userId: "1")
            XCTFail("expected a decoding error")
        } catch {}
        XCTAssertEqual(cache.entryCount, 0)
        try await subject.upsertCipher(Cipher.fixture(id: "a", name: "Fixed"), userId: "1")
        let result = try await read(userId: "1")
        XCTAssertEqual(result.map(\.name), ["Fixed"])
    }

    /// The cache of one user's publisher is not touched by another user's changes.
    func test_otherUser_isIndependent() async throws {
        try await subject.upsertCipher(Cipher.fixture(id: "a", name: "U1"), userId: "1")
        try await subject.upsertCipher(Cipher.fixture(id: "a", name: "U2"), userId: "2")
        let first = try await read(userId: "1")
        try await subject.upsertCipher(Cipher.fixture(id: "a", name: "U2 changed"), userId: "2")
        let second = try await read(userId: "1")
        XCTAssertEqual(first, second)
        XCTAssertEqual(second.map(\.name), ["U1"])
    }

    /// The publisher emits the same values as a fresh read after each kind of change.
    func test_publisher_matchesFreshRead() async throws {
        var iterator = subject.cipherPublisher(userId: "1").valuesWithTimeout().makeAsyncIterator()
        _ = try await iterator.next()
        try await subject.replaceCiphers([Cipher.fixture(id: "a"), Cipher.fixture(id: "b")], userId: "1")
        var value = try await iterator.next()
        XCTAssertEqual(value?.map(\.id), ["a", "b"])
        try await subject.upsertCipher(Cipher.fixture(id: "b", name: "Changed"), userId: "1")
        value = try await iterator.next()
        let fresh = try await sortedFresh(userId: "1")
        XCTAssertEqual(value, fresh)
        try await subject.deleteCipher(id: "a", userId: "1")
        value = try await iterator.next()
        let freshAfterDelete = try await sortedFresh(userId: "1")
        XCTAssertEqual(value, freshAfterDelete)
    }

    // MARK: Helpers

    /// Reads the user's rows sorted by id and runs them through the cache.
    private func read(userId: String) async throws -> [Cipher] {
        try await subject.backgroundContext.perform {
            let request = CipherData.fetchByUserIdRequest(userId: userId)
            request.sortDescriptors = [NSSortDescriptor(keyPath: \CipherData.id, ascending: true)]
            return try self.cache.ciphers(for: try self.subject.backgroundContext.fetch(request))
        }
    }

    private func sortedFresh(userId: String) async throws -> [Cipher] {
        try await subject.fetchAllCiphers(userId: userId).sorted { ($0.id ?? "") < ($1.id ?? "") }
    }
}
