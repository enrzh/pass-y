import Combine
import Foundation

@testable import BitwardenShared

/// A mock `OfflineCopyService`.
///
class MockOfflineCopyService: OfflineCopyService {
    var canUnlockWithoutServerResult = false
    var canUnlockWithoutServerUserIds = [String]()
    var copiesResult = OfflineCopyList()
    var copiesCallCount = 0
    var deleteCopyUserIds = [String]()
    var deleteCopyError: Error?
    var restoreAccountCalls = [(email: String, password: String)]()
    var restoreAccountResult: Result<OfflineCopySummary?, Error> = .success(nil)
    var scheduleUpdateCount = 0
    var setEnabledCalls = [(isEnabled: Bool, userId: String)]()
    var setEnabledError: Error?
    var statusByUserId = [String: OfflineCopyStatus]()
    let statusSubject = PassthroughSubject<String, Never>()
    var updateIfNeededCalled = false

    func canUnlockWithoutServer(userId: String) async -> Bool {
        canUnlockWithoutServerUserIds.append(userId)
        return canUnlockWithoutServerResult
    }

    func copies() async -> OfflineCopyList {
        copiesCallCount += 1
        return copiesResult
    }

    func deleteCopy(userId: String) async throws {
        deleteCopyUserIds.append(userId)
        if let deleteCopyError { throw deleteCopyError }
    }

    func restoreAccount(email: String, password: String) async throws -> OfflineCopySummary? {
        restoreAccountCalls.append((email, password))
        return try restoreAccountResult.get()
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
