import Foundation

@testable import BitwardenShared

/// An in-memory `OfflineCopyStore`: a local and an iCloud folder of name → data.
///
final class FakeOfflineCopyStore: OfflineCopyStore {
    /// The local cached copies.
    var local = [String: Data]()

    /// The iCloud copies.
    var cloud = [String: Data]()

    /// iCloud copies that are not downloaded yet.
    var pendingCloud = Set<String>()

    /// The iCloud state.
    var cloudAvailability = OfflineCopyCloudAvailability.available

    /// Errors to throw.
    var writeLocalError: Error?
    var writeCloudError: Error?
    var removeError: Error?

    /// The number of writes.
    private(set) var localWriteCount = 0
    private(set) var cloudWriteCount = 0

    func availability() -> OfflineCopyCloudAvailability {
        cloudAvailability
    }

    func files() -> [OfflineCopyStoredFile] {
        let names = Set(local.keys).union(cloudAvailability == .available ? Set(cloud.keys).union(pendingCloud) : [])
        return names.sorted().map { name in
            OfflineCopyStoredFile(
                fileName: name,
                local: local[name],
                cloud: cloudAvailability == .available && !pendingCloud.contains(name) ? cloud[name] : nil,
                isCloudPending: cloudAvailability == .available && pendingCloud.contains(name),
            )
        }
    }

    func writeLocal(_ data: Data, fileName: String) throws {
        if let writeLocalError { throw writeLocalError }
        localWriteCount += 1
        local[fileName] = data
    }

    func writeCloud(_ data: Data, fileName: String) throws {
        if let writeCloudError { throw writeCloudError }
        cloudWriteCount += 1
        cloud[fileName] = data
    }

    @discardableResult
    func remove(fileName: String) throws -> Bool {
        if let removeError { throw removeError }
        local[fileName] = nil
        guard cloudAvailability == .available else { return false }
        cloud[fileName] = nil
        pendingCloud.remove(fileName)
        return true
    }
}
