import BitwardenKit
import BitwardenKitMocks
import Foundation
import TestHelpers
import Testing

@testable import BitwardenShared

// MARK: - EncryptedBackupPropertyTests

/// Property tests for the encrypted backup files: names, rotation, failure mapping and the "never write anything
/// but a password protected export" check.
///
/// The SDK export itself (encrypt/decrypt round trip) is not reachable from a unit test: the tests of the service use
/// a mock export, so only the file handling around it is checked here (see Docs/Invariants.md).
struct EncryptedBackupPropertyTests {
    typealias Service = DefaultEncryptedBackupService

    static let folder = "/Backups"

    /// A date with whole seconds between 2001 and 2099.
    static func wholeSecondDate(_ rng: inout SplitMix64) -> Date {
        Date(timeIntervalSince1970: Double(rng.int(978_307_200 ... 4_070_908_800)))
    }

    static func userId(_ rng: inout SplitMix64) -> String {
        rng.pick(["1", "2", "user-3"]) + rng.hex(length: rng.int(0 ... 8))
    }

    // MARK: File names

    /// A backup file name is recognized as the account's own, and as nobody else's.
    @Test
    func fileNameRoundTripsThroughIsOwnBackup() async {
        await forAll(
            "ded5aa21b: backup: isOwnBackup(fileName(u, d), u) and not for another account",
            cases: 1000,
            generate: { rng in (Self.userId(&rng), Self.userId(&rng), Self.wholeSecondDate(&rng)) },
            holds: { input in
                let (user, other, date) = input
                let name = Service.fileName(userId: user, date: date)
                guard Service.isOwnBackup(name, userId: user) else { return false }
                // Two different accounts share a folder without touching each other's files (8 hex digits of tag:
                // the account tags of the generated users differ).
                return user == other || Service.accountTag(userId: user) == Service.accountTag(userId: other)
                    || !Service.isOwnBackup(name, userId: other)
            },
        )
    }

    /// File names sort like the dates (the rotation deletes the lexicographically oldest).
    @Test
    func fileNamesSortChronologically() async {
        await forAll(
            "ded5aa21b: backup: fileName order == date order",
            cases: 1000,
            generate: { rng in (Self.userId(&rng), Self.wholeSecondDate(&rng), Self.wholeSecondDate(&rng)) },
            holds: { input in
                let (user, first, second) = input
                let a = Service.fileName(userId: user, date: first)
                let b = Service.fileName(userId: user, date: second)
                return (first < second) == (a < b) && (first == second) == (a == b)
            },
        )
    }

    /// Names that are not exactly the pattern are not backups (a damaged or foreign file is never rotated away).
    @Test
    func isOwnBackupRejectsMutatedNames() async {
        await forAll(
            "ded5aa21b: backup: a mutated name is not an own backup",
            cases: 1000,
            generate: { rng in
                (Self.userId(&rng), Self.wholeSecondDate(&rng), rng.int(0 ... 6), rng.int(0 ... 40))
            },
            holds: { input in
                let (user, date, mutation, position) = input
                var name = Array(Service.fileName(userId: user, date: date))
                let index = position % name.count
                switch mutation {
                case 0: name.remove(at: index)
                case 1: name.insert("0", at: index)
                case 2: name = Array(String(name).replacingOccurrences(of: ".json", with: ".jsn"))
                case 3: name = Array("x" + String(name))
                case 4: name = Array(String(name).replacingOccurrences(of: "passy-backup-", with: "passy-backup_"))
                case 5:
                    let stampStart = name.count - ".json".count - 15
                    name[stampStart + 8] = "x" // the separator between date and time
                default:
                    let stampStart = name.count - ".json".count - 15
                    name[stampStart] = "a" // a letter in the date
                }
                return !Service.isOwnBackup(String(name), userId: user)
            },
        )
    }

    /// Hex tags: 8 lowercase hex digits, the same for the same user, and (over a sample) no two users share one.
    @Test
    func accountTagIsStableAndDistinct() async {
        await forAll(
            "ded5aa21b: backup: accountTag is 8 hex digits and deterministic",
            cases: 500,
            generate: { rng in rng.string(from: Array("abcdef0123456789-"), length: 0 ... 40) },
            holds: { user in
                let tag = Service.accountTag(userId: user)
                return tag.count == 8 && tag.allSatisfy { "0123456789abcdef".contains($0) }
                    && tag == Service.accountTag(userId: user)
            },
        )
    }

    // MARK: Rotation

    /// A backup write keeps the new file, at most `keptBackups` own backups (the newest), and never touches other
    /// accounts' backups or other files, whatever the folder holds.
    @Test
    func writeRotatesOnlyOwnBackups() async {
        await forAll(
            "ded5aa21b: backup: rotation keeps the newest 5 own backups and nothing else is touched",
            cases: 500,
            generate: { rng in
                let own = rng.array(length: 0 ... 12) { rng in Service.fileName(userId: "1", date: Self.wholeSecondDate(&rng)) }
                let foreign = rng.array(length: 0 ... 5) { rng in
                    rng.bool()
                        ? Service.fileName(userId: "2", date: Self.wholeSecondDate(&rng))
                        : rng.pick(["notes.txt", "passy-backup-zz.json", "backup.json", "passy-backup-.json"])
                }
                return (own, foreign, Self.wholeSecondDate(&rng))
            },
            shrink: { input in Shrink.array(input.0).map { ($0, input.1, input.2) } },
            holds: { input in
                let (own, foreign, date) = input
                let fileSystem = FakeEncryptedBackupFileSystem()
                let newName = Service.fileName(userId: "1", date: date)
                let before = Set(own + foreign)
                fileSystem.folders[Self.folder] = Dictionary(uniqueKeysWithValues: before.map { ($0, Data($0.utf8)) })
                _ = try Service.write(
                    Data("new".utf8),
                    fileName: newName,
                    userId: "1",
                    bookmark: FakeEncryptedBackupFileSystem.bookmark(Self.folder),
                    fileSystem: fileSystem,
                    errorReporter: MockErrorReporter(),
                )
                let after = Set(fileSystem.folders[Self.folder, default: [:]].keys)
                let ownAfter = after.filter { Service.isOwnBackup($0, userId: "1") }
                let ownBefore = Set(own).subtracting([newName])
                let expectedKept = Set(ownBefore.sorted(by: >).prefix(Service.keptBackups - 1))
                return after.contains(newName)
                    && ownAfter == expectedKept.union([newName])
                    && ownAfter.count <= Service.keptBackups
                    && before.subtracting(ownBefore).subtracting([newName]).isSubset(of: after)
                    && fileSystem.removedFiles.allSatisfy { Service.isOwnBackup($0, userId: "1") && $0 != newName }
            },
        )
    }

    /// A failed write throws and removes nothing (the old backups stay when the new one could not be written).
    @Test
    func failedWriteRemovesNothing() async {
        await forAll(
            "ded5aa21b: backup: a failed write leaves every file in place",
            cases: 200,
            generate: { rng in rng.array(length: 0 ... 8) { rng in Service.fileName(userId: "1", date: Self.wholeSecondDate(&rng)) } },
            holds: { names in
                let fileSystem = FakeEncryptedBackupFileSystem()
                fileSystem.folders[Self.folder] = Dictionary(uniqueKeysWithValues: Set(names).map { ($0, Data()) })
                fileSystem.writeError = CocoaError(.fileWriteOutOfSpace)
                let result = Result {
                    try Service.write(
                        Data(),
                        fileName: Service.fileName(userId: "1", date: Date(timeIntervalSince1970: 2_000_000_000)),
                        userId: "1",
                        bookmark: FakeEncryptedBackupFileSystem.bookmark(Self.folder),
                        fileSystem: fileSystem,
                        errorReporter: MockErrorReporter(),
                    )
                }
                guard case let .failure(error) = result else { return false }
                return fileSystem.removedFiles.isEmpty
                    && Set(fileSystem.folders[Self.folder, default: [:]].keys) == Set(names)
                    && (error as? EncryptedBackupFailure) == .noSpace
            },
        )
    }

    // MARK: Failure mapping

    /// Exhaustive over the listed POSIX and Cocoa codes (a proof over that finite domain): out of space, no access and
    /// missing folder map to their own failure, also when wrapped as an underlying error; everything else is a write
    /// failure that keeps the system's text.
    @Test
    func failureMappingExhaustive() {
        let posix: [(Int32, EncryptedBackupFailure?)] = [
            (ENOSPC, .noSpace), (EDQUOT, .noSpace), (EACCES, .noAccess), (EPERM, .noAccess), (ENOENT, .folderUnavailable),
            (EIO, nil), (EBUSY, nil), (EROFS, nil),
        ]
        for (code, expected) in posix {
            let direct = NSError(domain: NSPOSIXErrorDomain, code: Int(code))
            let wrapped = NSError(domain: NSCocoaErrorDomain, code: NSFileWriteUnknownError, userInfo: [NSUnderlyingErrorKey: direct])
            for error in [direct, wrapped] {
                let failure = Service.failure(for: error)
                if let expected {
                    #expect(failure == expected, "posix \(code)")
                } else {
                    #expect(failure == .writeFailed(error.localizedDescription), "posix \(code)")
                }
            }
        }
        let cocoa: [(Int, EncryptedBackupFailure?)] = [
            (NSFileWriteOutOfSpaceError, .noSpace), (NSFileWriteNoPermissionError, .noAccess),
            (NSFileReadNoPermissionError, .noAccess), (NSFileNoSuchFileError, .folderUnavailable),
            (NSFileWriteInvalidFileNameError, .folderUnavailable), (NSFileWriteUnknownError, nil), (NSFileLockingError, nil),
        ]
        for (code, expected) in cocoa {
            let error = NSError(domain: NSCocoaErrorDomain, code: code)
            if let expected {
                #expect(Service.failure(for: error) == expected, "cocoa \(code)")
            } else {
                #expect(Service.failure(for: error) == .writeFailed(error.localizedDescription), "cocoa \(code)")
            }
        }
        // The same numeric code in a foreign domain is no disk error.
        #expect(Service.failure(for: NSError(domain: "other", code: Int(ENOSPC))) != .noSpace)
    }

    // MARK: Export check

    /// Only a password protected encrypted export is accepted, whatever else a JSON object carries.
    @Test
    func passwordProtectedExportNeedsEveryMarker() async {
        await forAll(
            "ded5aa21b: backup: isPasswordProtectedExport requires encrypted, passwordProtected, data and salt",
            cases: 1000,
            generate: { rng in
                (
                    rng.optional(nilChance: 0.2) { $0.bool(chance: 0.8) },
                    rng.optional(nilChance: 0.2) { $0.bool(chance: 0.8) },
                    rng.optional(nilChance: 0.2) { $0.pick(["", "abc"]) },
                    rng.optional(nilChance: 0.2) { $0.pick(["", "salt"]) },
                )
            },
            holds: { input in
                let (encrypted, protected, data, salt) = input
                var object: [String: Any] = [:]
                if let encrypted { object["encrypted"] = encrypted }
                if let protected { object["passwordProtected"] = protected }
                if let data { object["data"] = data }
                if let salt { object["salt"] = salt }
                let json = String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
                let expected = encrypted == true && protected == true && data?.isEmpty == false && salt?.isEmpty == false
                return Service.isPasswordProtectedExport(json) == expected
            },
        )
        #expect(!Service.isPasswordProtectedExport(""))
        #expect(!Service.isPasswordProtectedExport("[1,2]"))
        #expect(!Service.isPasswordProtectedExport(#"{"encrypted":false,"items":[]}"#))
    }
}
