import BitwardenKit
import BitwardenSdk
import Foundation
import TestHelpers
import Testing

@testable import BitwardenShared
@testable import BitwardenSharedMocks

// MARK: - OfflineCopyPropertyTests

/// Property tests for the iCloud offline copy file: encoding, fingerprint, file names, server match.
///
/// Guards the offline copy rounds (v1.30.0): the copy file is read back as it was written, the fingerprint ignores
/// only the date (so an unchanged vault is not rewritten after every sync, and a changed one always is), one stable
/// file per account, a copy belongs to the server it was made for.
struct OfflineCopyPropertyTests {
    typealias Service = DefaultOfflineCopyService

    // MARK: Generators

    static func details(_ cipher: Cipher) -> CipherDetailsResponseModel {
        // swiftlint:disable:next force_try
        try! CipherDetailsResponseModel(cipher: cipher)
    }

    static func generateCopy(_ rng: inout SplitMix64, wholeMilliseconds: Bool = true) -> OfflineVaultCopy {
        let items = rng.array(length: 0 ... 6) { rng in
            Self.details(.fixture(
                id: rng.hex(length: 8),
                name: "2.\(rng.hex(length: 6))|\(rng.hex(length: 12))",
                revisionDate: rng.millisecondDate(),
            ))
        }
        let folders = rng.array(length: 0 ... 3) { rng in
            FolderResponseModel(id: rng.hex(length: 6), name: "2.\(rng.hex(length: 8))", revisionDate: rng.millisecondDate())
        }
        let created = wholeMilliseconds
            ? rng.millisecondDate()
            : Date(timeIntervalSince1970: rng.double(1_000_000_000 ... 2_000_000_000))
        return OfflineVaultCopy(
            createdDate: created,
            userId: rng.hex(length: 8),
            email: rng.string(from: Array("abcdefg.@"), length: 3 ... 12),
            serverURL: rng.optional { $0.pick(["https://vault.example.com", "https://a.b:8443/path"]) },
            environmentURLs: rng.optional { rng in EnvironmentURLData(base: URL(string: "https://\(rng.hex(length: 5)).example.com")) },
            masterPasswordUnlock: .fixture(),
            accountCryptographicState: .fixtureV2(),
            items: items,
            folders: folders,
        )
    }

    // MARK: Encoding

    /// What is written is read back unchanged (dates to the millisecond: the file keeps milliseconds).
    @Test
    func encodeDecodeRoundTrip() async {
        await forAll(
            "cafc2097b: offline copy: decode(encode(copy)) == copy",
            cases: 500,
            generate: { Self.generateCopy(&$0) },
            holds: { copy in
                let (data, _) = try Service.encode(copy)
                return Service.decode(data) == copy
            },
        )
    }

    /// A date finer than a millisecond (what `Date()` gives) comes back within one millisecond. This is the precision
    /// of the format, not a bug: nothing compares dates of two different writes closer than that.
    @Test
    func subMillisecondDatesRoundTripWithinOneMillisecond() async {
        await forAll(
            "cafc2097b: offline copy: dates round trip to the millisecond",
            cases: 500,
            generate: { Self.generateCopy(&$0, wholeMilliseconds: false) },
            holds: { copy in
                let (data, _) = try Service.encode(copy)
                guard let decoded = Service.decode(data) else { return false }
                return abs(decoded.createdDate.timeIntervalSince(copy.createdDate)) < 0.001
                    && decoded.items == copy.items && decoded.folders == copy.folders
            },
        )
    }

    /// The fingerprint ignores the creation date only: same content at another time is the same fingerprint (no rewrite
    /// after a sync that changed nothing), any content change is another fingerprint.
    @Test
    func fingerprintIgnoresOnlyTheDate() async {
        await forAll(
            "cafc2097b: offline copy: fingerprint independent of date, sensitive to content",
            cases: 500,
            generate: { rng in (Self.generateCopy(&rng), rng.millisecondDate(), rng.int(0 ... 4)) },
            holds: { input in
                let (copy, otherDate, change) = input
                let base = try Service.encode(copy).fingerprint
                var redated = copy
                redated.createdDate = otherDate
                guard try Service.encode(redated).fingerprint == base else { return false }
                var changed = copy
                switch change {
                case 0: changed.email += "x"
                case 1: changed.items.append(try CipherDetailsResponseModel(cipher: .fixture(id: "added")))
                case 2: changed.folders.append(FolderResponseModel(id: "added", name: "2.n", revisionDate: copy.createdDate))
                case 3: changed.userId += "x"
                default: changed.serverURL = (copy.serverURL ?? "") + "/other"
                }
                return try Service.encode(changed).fingerprint != base
            },
        )
    }

    /// A file of a newer app (format version above ours) and anything unreadable is rejected, never half read; older
    /// formats are accepted.
    @Test
    func decodeRejectsNewerFormatsAndGarbage() async {
        await forAll(
            "cafc2097b: offline copy: newer format and garbage are rejected",
            cases: 300,
            generate: { rng in (Self.generateCopy(&rng), rng.int(-1 ... 4), rng.int(0 ... 3)) },
            holds: { input in
                let (copy, version, garbageKind) = input
                var versioned = copy
                versioned.formatVersion = version
                let (data, _) = try Service.encode(versioned)
                guard (Service.decode(data) != nil) == (version <= OfflineVaultCopy.currentFormatVersion) else { return false }
                var garbage = data
                switch garbageKind {
                case 0: garbage = Data(data.prefix(data.count / 2))
                case 1: garbage = Data()
                case 2: garbage = Data("[]".utf8)
                default: garbage = Data(data.reversed())
                }
                return Service.decode(garbage) == nil
            },
        )
    }

    // MARK: File names

    /// One stable file name per account: `vault-<16 hex>.passycopy`, same for the same user, different for others (over
    /// the sample), no e-mail address or user id in it.
    @Test
    func fileNameIsStableOpaqueAndDistinct() async {
        await forAll(
            "cafc2097b: offline copy: file name per account",
            cases: 1000,
            generate: { rng in (rng.hex(length: 10), rng.hex(length: 10)) },
            holds: { input in
                let (user, other) = input
                let name = Service.fileName(userId: user)
                let pattern = #/^vault-[0-9a-f]{16}\.passycopy$/#
                return name.wholeMatch(of: pattern) != nil
                    && name == Service.fileName(userId: user)
                    && !name.contains(user)
                    && (user == other || name != Service.fileName(userId: other))
            },
        )
    }

    /// iCloud placeholders `.name.icloud` map back to `name`; real names stay; the mapping never makes a name longer
    /// and is idempotent.
    @Test
    func realNameStripsOnlyPlaceholders() async {
        await forAll(
            "cafc2097b: offline copy: realName(.name.icloud) == name",
            cases: 1000,
            generate: { rng in rng.string(from: Array("abcxyz019-._"), length: 1 ... 20) },
            holds: { name in
                let real = DefaultEncryptedBackupFileSystem.realName(of:)
                let isPlaceholder = name.hasPrefix(".") && name.hasSuffix(".icloud") && name.count > 8
                return real(".\(name).icloud") == name && (isPlaceholder || real(name) == name)
            },
        )
        #expect(DefaultEncryptedBackupFileSystem.realName(of: ".icloud") == ".icloud")
        #expect(DefaultEncryptedBackupFileSystem.realName(of: "..icloud") == "..icloud")
    }

    // MARK: Server match

    static func environment(_ rng: inout SplitMix64) -> EnvironmentURLData? {
        rng.optional(nilChance: 0.2) { rng in
            let host = rng.pick(["vault.example.com", "VAULT.example.com", "other.example.com", "a.b"])
            let scheme = rng.pick(["https", "http"])
            let port = rng.optional(nilChance: 0.6) { $0.pick([443, 8443, 80, 8080]) }
            let path = rng.pick(["", "/", "/bw", "/bw/"])
            return EnvironmentURLData(base: URL(string: "\(scheme)://\(host)\(port.map { ":\($0)" } ?? "")\(path)"))
        }
    }

    /// Server matching is reflexive and symmetric, and a side that says nothing matches everything.
    @Test
    func isSameServerIsAnEquivalenceWhereBothSidesSpeak() async {
        await forAll(
            "a901c2ac0: offline copy: isSameServer reflexive, symmetric, silent side matches",
            cases: 1000,
            generate: { rng in (Self.environment(&rng), Self.environment(&rng)) },
            holds: { input in
                let (first, second) = input
                return Service.isSameServer(first, nil, first)
                    && Service.isSameServer(first, nil, second) == Service.isSameServer(second, nil, first)
                    && Service.isSameServer(nil, nil, second)
                    && Service.isSameServer(first, nil, nil)
            },
        )
    }

    // MARK: Account

    /// The account made from a copy carries the identity and key derivation of the copy and no session.
    @Test
    func accountFromCopyKeepsIdentity() async {
        await forAll(
            "cafc2097b: offline copy: account(from: copy) keeps user id, e-mail, KDF",
            cases: 300,
            generate: { Self.generateCopy(&$0) },
            holds: { copy in
                let account = Service.account(from: copy, environmentURLs: copy.environmentURLs)
                let kdf = copy.masterPasswordUnlock.kdf
                return account.profile.userId == copy.userId
                    && account.profile.email == copy.email
                    && account.profile.kdfIterations == kdf.iterations
                    && account.profile.kdfType == kdf.kdfType
                    && account.profile.userDecryptionOptions?.hasMasterPassword == true
            },
        )
    }
}
