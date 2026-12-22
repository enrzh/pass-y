import BitwardenKit
import BitwardenSdk
import Foundation
import Networking
import TestHelpers
import Testing

@testable import BitwardenShared

// MARK: - PassYMiscPropertyTests

/// Property tests for small Pass-Y rules without a home of their own: server reachability, unconfigured server,
/// language fallback, the cipher copy of the offline changes, countdown and code expiry.
struct PassYMiscPropertyTests {
    // MARK: Server reachability

    /// Guards the offline saving round (v1.30.0): exactly the transport errors (except a cancelled request) and the
    /// reverse proxy answers 502, 503 and 504 mean "server unreachable". Exhaustive over every HTTP status 100...599 and
    /// every `URLError` code listed here (a proof over that finite domain).
    @Test
    func serverUnreachableIsExactlyTransportAndGatewayErrors() {
        for status in 100 ... 599 {
            let error = ResponseValidationError(response: .failure(statusCode: status))
            #expect(error.isServerUnreachable == [502, 503, 504].contains(status), "HTTP \(status)")
        }
        let urlCodes: [URLError.Code] = [
            .timedOut, .cannotFindHost, .cannotConnectToHost, .networkConnectionLost, .dnsLookupFailed,
            .notConnectedToInternet, .secureConnectionFailed, .serverCertificateUntrusted, .badServerResponse,
            .cancelled, .badURL, .unsupportedURL, .userAuthenticationRequired, .dataNotAllowed,
        ]
        for code in urlCodes {
            #expect(URLError(code).isServerUnreachable == (code != .cancelled), "URLError \(code)")
        }
        #expect(!CocoaError(.fileNoSuchFile).isServerUnreachable)
    }

    // MARK: Client version

    /// Guards a22ec290d: the client version sent to the server is a calendar version (`year.month.patch`) that is not
    /// older than 2026.10.1 (Vaultwarden 1.38 refuses the login of accounts with V2 encryption below, and SSH keys
    /// below 2024.12.0), and it is not Pass-Y's own marketing version.
    @Test
    func serverCompatibilityVersionIsRecentCalendarVersion() {
        let parts = Constants.serverCompatibilityVersion.split(separator: ".").compactMap { Int($0) }
        #expect(parts.count == 3, "year.month.patch")
        let numeric = parts[0] * 10000 + parts[1] * 100 + parts[2]
        #expect(numeric >= 2026 * 10000 + 10 * 100 + 1)
        #expect((1 ... 12).contains(parts[1]))
        #expect(Constants.serverCompatibilityVersion != Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
    }

    // MARK: Unconfigured server

    /// An environment is unconfigured exactly when it has no base URL or the placeholder host; only a configured one
    /// has a display name, and the name is the host plus the port.
    @Test
    func unconfiguredEnvironmentRules() async {
        await forAll(
            "ff61e139b: server: isUnconfigured / serverDisplayName",
            cases: 500,
            generate: { rng in
                rng.optional(nilChance: 0.15) { rng in
                    let host = rng.pick(["vault.example.com", EnvironmentURLData.unconfiguredHost, "a.b", "192.168.0.1"])
                    return "https://\(host)\(rng.optional { ":\($0.int(1 ... 65535))" } ?? "")\(rng.pick(["", "/", "/path"]))"
                }
            },
            holds: { urlString in
                let data = EnvironmentURLData(base: urlString.flatMap(URL.init(string:)))
                let host = data.base?.host
                let unconfigured = data.base == nil || host == EnvironmentURLData.unconfiguredHost
                guard data.isUnconfigured == unconfigured else { return false }
                guard let name = data.serverDisplayName else { return unconfigured }
                return !unconfigured && name == host.map { h in data.base?.port.map { "\(h):\($0)" } ?? h }
            },
        )
        #expect(EnvironmentURLData.unconfigured.isUnconfigured)
        #expect(EnvironmentURLData.unconfigured.serverDisplayName == nil)
    }

    // MARK: Language

    /// A saved language that is not shipped falls back to the system default; shipped languages (exhaustive over
    /// `allCases`) round trip through their id.
    @Test
    func languageFallback() async {
        for option in LanguageOption.allCases {
            #expect(LanguageOption(option.id) == option, "\(option.id)")
        }
        #expect(LanguageOption(nil) == .default)
        let shipped = Set(LanguageOption.allCases.map(\.id))
        await forAll(
            "6fa6279d9: language: unknown code falls back to default",
            cases: 500,
            generate: { rng in
                rng.bool(chance: 0.3)
                    ? rng.pick(["af", "nl", "pl", "it", "ko", "zz", "en-GB", "ja ", "DE", "de-DE"])
                    : rng.string(from: Array("abcdefghij-"), length: 0 ... 6)
            },
            holds: { code in
                let option = LanguageOption(code)
                return shipped.contains(code) ? option == .custom(languageCode: code) : option == .default
            },
        )
    }

    // MARK: Offline cipher copy

    /// `Cipher.copy(id:revisionDate:)` (offline changes) changes the ID and the revision date and nothing else, and
    /// copying back restores the original.
    @Test
    func cipherCopyChangesOnlyIdAndRevisionDate() async {
        await forAll(
            "a901c2ac0: offline changes: Cipher.copy only changes id and revisionDate",
            cases: 500,
            generate: { rng in
                (
                    rng.hex(length: 8), rng.optional { $0.hex(length: 8) }, rng.millisecondDate(),
                    rng.optional { $0.hex(length: 8) }, rng.millisecondDate(), rng.bool(), rng.int(0 ... 3),
                )
            },
            holds: { input in
                let (id, folderId, revision, newId, newRevision, favorite, collections) = input
                let original = Cipher.fixture(
                    collectionIds: (0 ..< collections).map { "col\($0)" },
                    favorite: favorite,
                    folderId: folderId,
                    id: id,
                    name: "2.name|data",
                    revisionDate: revision,
                )
                let copy = original.copy(id: newId, revisionDate: newRevision)
                guard copy.id == newId, copy.revisionDate == newRevision else { return false }
                return copy.copy(id: id, revisionDate: revision) == original
            },
        )
    }

    /// A pending change survives the settings store (encode/decode) unchanged, including its version.
    @Test
    func pendingChangeCodableRoundTrip() async {
        await forAll(
            "a901c2ac0: offline changes: PendingCipherChange round trips",
            cases: 300,
            generate: { rng in (rng.bool(), rng.hex(length: 8), rng.optional { $0.hex(length: 6) }, rng.millisecondDate()) },
            holds: { input in
                let (isAdd, id, keyId, revision) = input
                let change = PendingCipherChange(
                    kind: isAdd ? .add : .update,
                    item: try CipherDetailsResponseModel(cipher: .fixture(id: id, revisionDate: revision)),
                    encryptedFor: "user-1",
                    encryptedByKeyId: keyId,
                )
                let decoded = try JSONDecoder().decode(PendingCipherChange.self, from: JSONEncoder().encode(change))
                return decoded == change && decoded.cipherId == id
            },
        )
    }
}
