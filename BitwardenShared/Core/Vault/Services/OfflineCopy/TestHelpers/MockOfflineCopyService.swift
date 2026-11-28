import Combine
import Foundation

@testable import BitwardenShared

/// A mock `OfflineCopyService`.
///
class MockOfflineCopyService: OfflineCopyService {
    var copiesResult = OfflineCopyList()
    var copiesCallCount = 0
    var hasCopiesResult = false
    var deleteCopyUserIds = [String]()
    var deleteCopyError: Error?
    var loadCopyResult: Result<OfflineVaultCopy, Error> = .failure(OfflineCopyError.unreadable)
    var scheduleUpdateCount = 0
    var setEnabledCalls = [(isEnabled: Bool, userId: String)]()
    var setEnabledError: Error?
    var statusByUserId = [String: OfflineCopyStatus]()
    let statusSubject = PassthroughSubject<String, Never>()
    var updateIfNeededCalled = false

    func copies() async -> OfflineCopyList {
        copiesCallCount += 1
        return copiesResult
    }

    func deleteCopy(userId: String) async throws {
        deleteCopyUserIds.append(userId)
        if let deleteCopyError { throw deleteCopyError }
    }

    func hasCopies() async -> Bool {
        hasCopiesResult
    }

    func loadCopy(_ summary: OfflineCopySummary) async throws -> OfflineVaultCopy {
        try loadCopyResult.get()
    }

    func scheduleUpdate() {
        scheduleUpdateCount += 1
    }

    func setEnabled(_ isEnabled: Bool, userId: String) async throws {
        setEnabledCalls.append((isEnabled, userId))
        if let setEnabledError { throw setEnabledError }
    }

    func status(userId: String) async -> OfflineCopyStatus {
        statusByUserId[userId] ?? .off
    }

    func statusChangesPublisher() -> AnyPublisher<String, Never> {
        statusSubject.eraseToAnyPublisher()
    }

    func updateIfNeeded() async {
        updateIfNeededCalled = true
    }
}
