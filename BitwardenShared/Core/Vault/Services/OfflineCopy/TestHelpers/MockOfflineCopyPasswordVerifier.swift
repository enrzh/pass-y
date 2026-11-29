@testable import BitwardenShared

/// A mock `OfflineCopyPasswordVerifier`.
///
class MockOfflineCopyPasswordVerifier: OfflineCopyPasswordVerifier {
    var passwords = [String]()
    var error: Error?

    func verify(_ copy: OfflineVaultCopy, password: String) async throws {
        passwords.append(password)
        if let error { throw error }
    }
}
