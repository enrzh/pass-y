import BitwardenKit
import BitwardenKitMocks
import BitwardenSdk
import TestHelpers
import XCTest

@testable import BitwardenShared
@testable import BitwardenSharedMocks

/// Items added or edited while the server cannot be reached.
class CipherServicePendingChangesTests: BitwardenTestCase {
    // MARK: Properties

    var appSettingsStore: MockAppSettingsStore!
    var cipherDataStore: MockCipherDataStore!
    var client: MockHTTPClient!
    var stateService: MockStateService!
    var subject: DefaultCipherService!

    let down = URLError(.cannotConnectToHost)

    // MARK: Setup & Teardown

    override func setUp() {
        super.setUp()

        appSettingsStore = MockAppSettingsStore()
        cipherDataStore = MockCipherDataStore()
        client = MockHTTPClient()
        stateService = MockStateService()
        stateService.activeAccount = .fixtureAccountLogin()
        stateService.isAuthenticated[Account.fixtureAccountLogin().profile.userId] = true

        subject = DefaultCipherService(
            cipherAPIService: APIService(client: client),
            cipherDataStore: cipherDataStore,
            fileAPIService: APIService(client: client),
            stateService: stateService,
            appSettingsStore: appSettingsStore,
        )
    }

    override func tearDown() {
        super.tearDown()

        appSettingsStore = nil
        cipherDataStore = nil
        client = nil
        stateService = nil
        subject = nil
    }

    var pending: [PendingCipherChange] {
        appSettingsStore.pendingCipherChangesByUserId[Account.fixtureAccountLogin().profile.userId] ?? []
    }

    nonisolated func conflictCopy(_ cipher: Cipher) async throws -> EncryptionContext {
        EncryptionContext(encryptedFor: "1", encryptedByKeyId: nil, cipher: cipher.copy(id: nil, revisionDate: Date()))
    }

    // MARK: Tests

    /// A new item is kept with a local ID, shown, and created once the server is back.
    @MainActor
    func test_add_serverDown_keptAndSent() async throws {
        client.result = .failure(down)
        let added = try await subject.addCipherWithServer(.fixture(id: nil), encryptedByKeyId: "k", encryptedFor: "1")

        XCTAssertNotNil(added.id)
        XCTAssertEqual(pending.map(\.kind), [.add])
        XCTAssertEqual(cipherDataStore.upsertCipherValue?.id, added.id)

        client.result = .httpSuccess(testData: .cipherResponse)
        let result = try await subject.sendPendingChanges(makeConflictCopy: conflictCopy)

        XCTAssertEqual(result, PendingCipherChangesResult(sent: 1))
        XCTAssertTrue(pending.isEmpty)
        XCTAssertEqual(cipherDataStore.upsertCipherValue?.id, "3792af7a-4441-11ee-be56-0242ac120002")
    }

    /// Editing an unsent item changes the pending item; it stays a new item.
    @MainActor
    func test_update_unsentItem() async throws {
        client.result = .failure(down)
        let added = try await subject.addCipherWithServer(.fixture(id: nil), encryptedByKeyId: nil, encryptedFor: "1")
        let requests = client.requests.count

        try await subject.updateCipherWithServer(added, encryptedByKeyId: nil, encryptedFor: "1")

        XCTAssertEqual(client.requests.count, requests, "no request")
        XCTAssertEqual(pending.map(\.kind), [.add])
    }

    /// Repeated edits of an item collapse into one change.
    @MainActor
    func test_update_serverDown_collapses() async throws {
        client.results = [.failure(down), .failure(down)]
        try await subject.updateCipherWithServer(.fixture(id: "1"), encryptedByKeyId: nil, encryptedFor: "1")
        try await subject.updateCipherWithServer(.fixture(id: "1", name: "new"), encryptedByKeyId: nil, encryptedFor: "1")

        XCTAssertEqual(pending.map(\.kind), [.update])
        XCTAssertEqual(pending.first?.item.name, "new")
    }

    /// An edit the server refuses as outdated is saved as a separate item.
    @MainActor
    func test_send_outdated_savedAsCopy() async throws {
        client.result = .failure(down)
        try await subject.updateCipherWithServer(.fixture(id: "1"), encryptedByKeyId: nil, encryptedFor: "1")
        client.results = [
            .failure(ServerError.error(errorResponse: ErrorResponseModel(
                validationErrors: nil,
                message: "The client copy of this cipher is out of date.",
            ))),
            .httpSuccess(testData: .cipherResponse),
        ]

        let result = try await subject.sendPendingChanges(makeConflictCopy: conflictCopy)

        XCTAssertEqual(result, PendingCipherChangesResult(copies: 1))
        XCTAssertTrue(pending.isEmpty)
        XCTAssertEqual(client.requests.last?.method, .post)
    }

    /// Any other refusal keeps the change.
    @MainActor
    func test_send_refused_kept() async throws {
        client.result = .failure(down)
        try await subject.updateCipherWithServer(.fixture(id: "1"), encryptedByKeyId: nil, encryptedFor: "1")
        client.result = .failure(ServerError.error(errorResponse: ErrorResponseModel(
            validationErrors: nil,
            message: "Nope",
        )))

        let result = try await subject.sendPendingChanges(makeConflictCopy: conflictCopy)

        XCTAssertEqual(result, PendingCipherChangesResult(failed: 1))
        XCTAssertEqual(pending.count, 1)
    }

    /// While the server is still down, sending throws and keeps everything.
    @MainActor
    func test_send_stillDown_throws() async throws {
        client.results = [.failure(down), .failure(down)]
        try await subject.updateCipherWithServer(.fixture(id: "1"), encryptedByKeyId: nil, encryptedFor: "1")

        await assertAsyncThrows {
            _ = try await subject.sendPendingChanges(makeConflictCopy: conflictCopy)
        }
        XCTAssertEqual(pending.count, 1)
    }

    /// Without a session (vault restored from the iCloud copy) a new item is kept and waits for the next login.
    @MainActor
    func test_noSession_keptAndWaits() async throws {
        stateService.isAuthenticated = [:]
        client.result = .failure(down)
        _ = try await subject.addCipherWithServer(.fixture(id: nil), encryptedByKeyId: nil, encryptedFor: "1")
        let requests = client.requests.count

        let result = try await subject.sendPendingChanges(makeConflictCopy: conflictCopy)

        XCTAssertEqual(result, PendingCipherChangesResult())
        XCTAssertEqual(client.requests.count, requests)
        XCTAssertEqual(pending.count, 1)
    }

    /// A refusal of a reachable server is not kept for later.
    @MainActor
    func test_add_refused_throws() async throws {
        client.result = .httpFailure(statusCode: 400)

        await assertAsyncThrows {
            _ = try await subject.addCipherWithServer(.fixture(id: nil), encryptedByKeyId: nil, encryptedFor: "1")
        }
        XCTAssertTrue(pending.isEmpty)
    }

    /// Organization items are not kept for later.
    @MainActor
    func test_add_serverDown_organizationItem_throws() async throws {
        client.result = .failure(down)

        await assertAsyncThrows {
            _ = try await subject.addCipherWithServer(
                .fixture(id: nil, organizationId: "org"),
                encryptedByKeyId: nil,
                encryptedFor: "1",
            )
        }
        XCTAssertTrue(pending.isEmpty)
    }

    /// A sync keeps unsent changes visible.
    @MainActor
    func test_replaceCiphers_keepsUnsent() async throws {
        client.result = .failure(down)
        let added = try await subject.addCipherWithServer(.fixture(id: nil), encryptedByKeyId: nil, encryptedFor: "1")

        try await subject.replaceCiphers([], userId: Account.fixtureAccountLogin().profile.userId)

        XCTAssertEqual(cipherDataStore.upsertCipherValue?.id, added.id)
    }

    /// Deleting an unsent item removes it here without a request.
    @MainActor
    func test_softDelete_unsentItem() async throws {
        client.result = .failure(down)
        let added = try await subject.addCipherWithServer(.fixture(id: nil), encryptedByKeyId: nil, encryptedFor: "1")
        let requests = client.requests.count

        try await subject.softDeleteCipherWithServer(id: XCTUnwrap(added.id), added)

        XCTAssertEqual(client.requests.count, requests)
        XCTAssertTrue(pending.isEmpty)
    }
}
