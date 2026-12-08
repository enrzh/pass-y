import BitwardenKit
import BitwardenKitMocks
import BitwardenSdk
import Foundation
import Networking
import TestHelpers
import Testing

@testable import BitwardenShared
@testable import BitwardenSharedMocks

// MARK: - CipherServicePendingChangesPropertyTests

/// Model-based property test of the offline changes (items added or edited while the server cannot be reached).
///
/// Guards the offline saving round (v1.30.0): at most one pending change per item, an unsent new item stays new
/// however often it is edited, an edit while the server is up reaches it and clears the change, and a send with the
/// server back empties the queue.
@MainActor
struct CipherServicePendingChangesPropertyTests {
    // MARK: Types

    enum Operation: CustomStringConvertible {
        case add(serverUp: Bool)
        case update(item: Int, serverUp: Bool)

        var description: String {
            switch self {
            case let .add(serverUp): "add(\(serverUp ? "up" : "down"))"
            case let .update(item, serverUp): "update(item \(item), \(serverUp ? "up" : "down"))"
            }
        }
    }

    /// The model: item ID to the kind of its pending change.
    typealias Model = [String: PendingCipherChange.Kind]

    // MARK: Generators

    static func generateOperation(_ rng: inout SplitMix64) -> Operation {
        rng.bool(chance: 0.3)
            ? .add(serverUp: rng.bool(chance: 0.3))
            : .update(item: rng.int(0 ... 5), serverUp: rng.bool(chance: 0.3))
    }

    static let serverIds = ["s0", "s1", "s2"]

    // MARK: Tests

    /// Runs the operations against the real service with a canned HTTP client and compares the pending queue with
    /// the model after every operation.
    @Test
    func pendingQueueFollowsTheModel() async {
        await forAll(
            "a901c2ac0: offline changes: queue == model after every operation; a send empties it",
            cases: 300,
            generate: { rng in rng.array(length: 0 ... 14, Self.generateOperation) },
            shrink: { Shrink.array($0) },
            holds: { operations in
                let userId = Account.fixtureAccountLogin().profile.userId
                let appSettingsStore = MockAppSettingsStore()
                let client = MockHTTPClient()
                let stateService = MockStateService()
                stateService.activeAccount = .fixtureAccountLogin()
                stateService.isAuthenticated[userId] = true
                let subject = DefaultCipherService(
                    cipherAPIService: APIService(client: client),
                    cipherDataStore: MockCipherDataStore(),
                    fileAPIService: APIService(client: client),
                    stateService: stateService,
                    appSettingsStore: appSettingsStore,
                )
                let down = URLError(.cannotConnectToHost)
                var model = Model()
                var localIds: [String] = [] // IDs of items added while the server was down
                var edits = 0

                func pending() -> [PendingCipherChange] {
                    appSettingsStore.pendingCipherChangesByUserId[userId] ?? []
                }

                func consistent() -> Bool {
                    let queue = pending()
                    let ids = queue.map(\.cipherId)
                    return Set(ids).count == ids.count // one change per item
                        && Dictionary(uniqueKeysWithValues: queue.map { ($0.cipherId, $0.kind) }) == model
                }

                for operation in operations {
                    switch operation {
                    case let .add(serverUp):
                        client.result = serverUp ? .httpSuccess(testData: .cipherResponse) : .failure(down)
                        guard let added = try? await subject.addCipherWithServer(
                            .fixture(id: nil),
                            encryptedByKeyId: nil,
                            encryptedFor: "1",
                        ) else { return false }
                        if !serverUp, let id = added.id {
                            model[id] = .add
                            localIds.append(id)
                        }
                    case let .update(item, serverUp):
                        let ids = Self.serverIds + localIds
                        let id = ids[item % ids.count]
                        client.result = serverUp ? .httpSuccess(testData: .cipherResponse) : .failure(down)
                        edits += 1
                        let before = pending().first { $0.cipherId == id }
                        try? await subject.updateCipherWithServer(
                            .fixture(id: id, name: "n\(edits)"),
                            encryptedByKeyId: nil,
                            encryptedFor: "1",
                        )
                        if model[id] == .add {
                            // An unsent item stays new whatever the server does; the edit is kept, no request.
                        } else if serverUp {
                            model[id] = nil
                        } else {
                            model[id] = .update
                        }
                        if let before, let after = pending().first(where: { $0.cipherId == id }), model[id] != nil {
                            // Every kept edit gets a new version (an edit during a send is noticed by it).
                            if after.version == before.version { return false }
                        }
                    }
                    guard consistent() else { return false }
                }

                let expectedSent = pending().count
                // The server is back: one success per request of the send (a result is used up by its request).
                client.results = [Result<HTTPResponse, Error>](
                    repeating: .httpSuccess(testData: .cipherResponse),
                    count: max(expectedSent, 1),
                )
                do {
                    let result = try await subject.sendPendingChanges(makeConflictCopy: { cipher in
                        EncryptionContext(encryptedFor: "1", encryptedByKeyId: nil, cipher: cipher.copy(id: nil, revisionDate: Date()))
                    })
                    return result == PendingCipherChangesResult(sent: expectedSent) && pending().isEmpty
                } catch {
                    return false
                }
            },
        )
    }
}
