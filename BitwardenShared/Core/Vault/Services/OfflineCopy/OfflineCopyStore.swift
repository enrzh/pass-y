import Foundation

// MARK: - OfflineCopyStoredFile

/// One copy file as found in the local cache and in iCloud.
///
struct OfflineCopyStoredFile: Equatable {
    /// The file name (the same in both places).
    let fileName: String

    /// The content of the local cached copy, `nil` when there is none.
    var local: Data?

    /// The content of the iCloud copy, `nil` when there is none or it is not downloaded.
    var cloud: Data?

    /// Whether the iCloud copy exists but is not downloaded yet (its download was started).
    var isCloudPending = false
}

// MARK: - OfflineCopyStore

/// The file operations of the iCloud offline copy, behind a protocol so the tests use a fake. All calls are synchronous
/// and may block (iCloud container lookup, file coordination); `DefaultOfflineCopyService` runs them on its own queue.
///
/// Two places hold the copy: the app's iCloud Documents container (`iCloud.de.aiity.passy`, outside its `Documents`
/// folder, so it does not show in Files) and a local cache in Application Support (so it opens without network and
/// before iCloud has downloaded anything).
///
protocol OfflineCopyStore: AnyObject {
    /// Whether the iCloud container can be used.
    func availability() -> OfflineCopyCloudAvailability

    /// The copy files of both places. Starts the download of iCloud files that are not downloaded yet.
    func files() -> [OfflineCopyStoredFile]

    /// Writes the local cached copy (atomic, complete file protection until first unlock).
    func writeLocal(_ data: Data, fileName: String) throws

    /// Writes the iCloud copy (atomic, coordinated).
    func writeCloud(_ data: Data, fileName: String) throws

    /// Deletes a copy in both places (coordinated in iCloud, also a not-downloaded placeholder).
    ///
    /// - Returns: `false` when the iCloud container could not be reached, so a copy there may remain.
    ///
    @discardableResult
    func remove(fileName: String) throws -> Bool
}

// MARK: - DefaultOfflineCopyStore

/// The `FileManager` / `NSFileCoordinator` implementation of `OfflineCopyStore`.
///
final class DefaultOfflineCopyStore: OfflineCopyStore {
    // MARK: Constants

    /// The folder of the copies, inside the iCloud container and inside Application Support.
    static let folderName = "OfflineCopy"

    /// The file extension of a copy.
    static let fileExtension = "passycopy"

    // MARK: Properties

    /// The file manager.
    private let fileManager: FileManager

    /// The local folder (Application Support/OfflineCopy).
    private let localFolder: URL?

    /// A fixed folder used instead of the iCloud container (DEBUG launch argument for the Simulator), `nil` in Release.
    private let cloudFolderOverride: URL?

    /// The resolved iCloud folder (resolving it can block, so it is done once).
    private var resolvedCloudFolder: URL?

    // MARK: Initialization

    /// Creates the store.
    ///
    /// - Parameters:
    ///   - fileManager: The file manager.
    ///   - localFolder: The local folder, defaults to Application Support/OfflineCopy.
    ///   - cloudFolderOverride: A folder used instead of the iCloud container (tests and DEBUG only).
    ///
    init(fileManager: FileManager = .default, localFolder: URL? = nil, cloudFolderOverride: URL? = nil) {
        self.fileManager = fileManager
        self.localFolder = localFolder ?? fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?.appendingPathComponent(Self.folderName, isDirectory: true)
        self.cloudFolderOverride = cloudFolderOverride ?? Self.debugCloudFolderOverride
    }

    #if DEBUG
    /// DEBUG only: `-PassYOfflineCopyDirectory <path>` stores the "iCloud" copy in a plain folder (the Simulator has no
    /// iCloud account). Compiled out of Release.
    private static var debugCloudFolderOverride: URL? {
        UserDefaults.standard.string(forKey: "PassYOfflineCopyDirectory")
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
    }
    #else
    private static var debugCloudFolderOverride: URL? { nil }
    #endif

    // MARK: OfflineCopyStore

    func availability() -> OfflineCopyCloudAvailability {
        if cloudFolderOverride != nil { return .available }
        guard fileManager.ubiquityIdentityToken != nil else { return .signedOut }
        return cloudFolder() == nil ? .unavailable : .available
    }

    func files() -> [OfflineCopyStoredFile] {
        var result = [String: OfflineCopyStoredFile]()
        if let localFolder {
            for name in (try? fileManager.contentsOfDirectory(atPath: localFolder.path)) ?? [] where isCopyName(name) {
                result[name] = OfflineCopyStoredFile(
                    fileName: name,
                    local: try? Data(contentsOf: localFolder.appendingPathComponent(name, isDirectory: false)),
                )
            }
        }
        if availability() == .available, let cloudFolder = cloudFolder() {
            for entry in (try? fileManager.contentsOfDirectory(atPath: cloudFolder.path)) ?? [] {
                let name = DefaultEncryptedBackupFileSystem.realName(of: entry)
                guard isCopyName(name) else { continue }
                var file = result[name] ?? OfflineCopyStoredFile(fileName: name)
                let url = cloudFolder.appendingPathComponent(name, isDirectory: false)
                if entry != name || !isDownloaded(url) {
                    try? fileManager.startDownloadingUbiquitousItem(at: url)
                    file.isCloudPending = true
                } else {
                    file.cloud = try? coordinatedRead(url)
                }
                result[name] = file
            }
        }
        return result.values.sorted { $0.fileName < $1.fileName }
    }

    func writeLocal(_ data: Data, fileName: String) throws {
        guard let localFolder else { throw CocoaError(.fileNoSuchFile) }
        try fileManager.createDirectory(at: localFolder, withIntermediateDirectories: true)
        try data.write(
            to: localFolder.appendingPathComponent(fileName, isDirectory: false),
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication],
        )
    }

    func writeCloud(_ data: Data, fileName: String) throws {
        guard let cloudFolder = cloudFolder() else { throw CocoaError(.fileNoSuchFile) }
        try fileManager.createDirectory(at: cloudFolder, withIntermediateDirectories: true)
        let url = cloudFolder.appendingPathComponent(fileName, isDirectory: false)
        try coordinated { coordinator, error, run in
            coordinator.coordinate(writingItemAt: url, options: .forReplacing, error: error) { writeURL in
                run { try data.write(to: writeURL, options: .atomic) }
            }
        }
    }

    @discardableResult
    func remove(fileName: String) throws -> Bool {
        if let localFolder {
            let url = localFolder.appendingPathComponent(fileName, isDirectory: false)
            if fileManager.fileExists(atPath: url.path) {
                try fileManager.removeItem(at: url)
            }
        }
        guard availability() == .available, let cloudFolder = cloudFolder() else { return false }
        let url = cloudFolder.appendingPathComponent(fileName, isDirectory: false)
        let placeholder = cloudFolder.appendingPathComponent(".\(fileName).icloud", isDirectory: false)
        for target in [url, placeholder] where fileManager.fileExists(atPath: target.path) {
            try coordinated { coordinator, error, run in
                coordinator.coordinate(writingItemAt: target, options: .forDeleting, error: error) { deleteURL in
                    run { try self.fileManager.removeItem(at: deleteURL) }
                }
            }
        }
        return true
    }

    // MARK: Private

    /// The iCloud folder of the copies, `nil` when the container is not available. Not on the main thread.
    private func cloudFolder() -> URL? {
        if let cloudFolderOverride { return cloudFolderOverride }
        if let resolvedCloudFolder { return resolvedCloudFolder }
        // The first container of the entitlements (iCloud.de.aiity.passy). A missing container is looked up again next
        // time (iCloud may become ready).
        resolvedCloudFolder = fileManager.url(forUbiquityContainerIdentifier: nil)?
            .appendingPathComponent(Self.folderName, isDirectory: true)
        return resolvedCloudFolder
    }

    /// Whether a name is a copy file name.
    private func isCopyName(_ name: String) -> Bool {
        name.hasSuffix(".\(Self.fileExtension)") && !name.hasPrefix(".")
    }

    /// Whether an iCloud file is downloaded (always `true` outside iCloud).
    private func isDownloaded(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]),
              let status = values.ubiquitousItemDownloadingStatus
        else { return true }
        return status == .current || status == .downloaded
    }

    /// Reads a file with file coordination.
    private func coordinatedRead(_ url: URL) throws -> Data {
        var data = Data()
        try coordinated { coordinator, error, run in
            coordinator.coordinate(readingItemAt: url, options: [], error: error) { readURL in
                run { data = try Data(contentsOf: readURL) }
            }
        }
        return data
    }

    /// Runs a file coordination; throws the coordination error or the error of the work.
    private func coordinated(_ body: (NSFileCoordinator, NSErrorPointer, (() throws -> Void) -> Void) -> Void) throws {
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        var workError: Error?
        body(coordinator, &coordinationError) { work in
            do { try work() } catch { workError = error }
        }
        if let coordinationError { throw coordinationError }
        if let workError { throw workError }
    }
}
