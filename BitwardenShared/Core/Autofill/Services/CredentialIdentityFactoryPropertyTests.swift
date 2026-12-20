import AuthenticationServices
import BitwardenSdk
import Foundation
import TestHelpers
import Testing

@testable import BitwardenShared

// MARK: - CredentialIdentityFactoryPropertyTests

/// Property tests for the keyboard (QuickType) suggestions: one identity per web address of a login.
///
/// Guards ca38033e2 "Keyboard suggestions for every web address": every web URI gets an identity (the host for domain
/// and host matches, otherwise the whole address), bare hosts get `https://`, app links, regular expressions and "never" URIs are skipped, no duplicates, order of the URIs kept.
struct CredentialIdentityFactoryPropertyTests {
    // MARK: Types

    /// One generated login URI, with what the factory has to do with it.
    struct GeneratedUri: CustomDebugStringConvertible {
        enum Kind: String, CaseIterable {
            case https, http, bare, bareWithPath, bareWithEmbeddedScheme, upperCaseScheme
            case malformedScheme, androidApp, iosApp, regularExpression, never, empty, whitespace
        }

        var kind: Kind
        var uri: String?
        var match: BitwardenSdk.UriMatchType?

        /// The identifier the factory has to create (`nil`: none): the lowercased host for domain, host and default
        /// matches, otherwise the trimmed address with `https://` for bare hosts.
        var expectedIdentifier: String?

        /// Whether the factory has to create an identity for it.
        var isSuggested: Bool {
            switch kind {
            case .https, .http, .bare, .bareWithPath, .bareWithEmbeddedScheme, .upperCaseScheme: true
            case .malformedScheme, .androidApp, .iosApp, .regularExpression, .never, .empty, .whitespace: false
            }
        }

        var debugDescription: String { "\(kind.rawValue)(\(uri.map { "\"\($0)\"" } ?? "nil"), \(String(describing: match)))" }
    }

    // MARK: Generators

    static func host(_ rng: inout SplitMix64) -> String {
        let labels = rng.array(length: 1 ... 3) { $0.string(from: Array("abcdefghijklmnopqrstuvwxyz0123456789"), length: 1 ... 8) }
        return (labels + [rng.pick(["com", "de", "org", "io"])]).joined(separator: ".")
    }

    static func path(_ rng: inout SplitMix64) -> String {
        "/" + rng.string(from: Array("abcdefg/-_"), length: 0 ... 8)
    }

    static func generateUri(_ rng: inout SplitMix64) -> GeneratedUri {
        let kind = rng.pick(GeneratedUri.Kind.allCases)
        let host = host(&rng)
        let matchOptions: [BitwardenSdk.UriMatchType?] = [nil, .domain, .host, .startsWith, .exact]
        var match = rng.pick(matchOptions)
        let uri: String?
        switch kind {
        case .https: uri = "https://\(host)" + (rng.bool() ? path(&rng) : "")
        case .http: uri = "http://\(host)" + (rng.bool() ? path(&rng) : "")
        case .bare: uri = host + (rng.bool() ? ":\(rng.int(1 ... 65535))" : "")
        case .bareWithPath: uri = host + path(&rng) + (rng.bool() ? "?q=\(rng.int(0 ... 99))" : "")
        // A bare host that carries another address in its query (a redirect link): still a bare host.
        case .bareWithEmbeddedScheme: uri = "\(host)/redirect?u=https://\(Self.host(&rng))/x"
        case .upperCaseScheme: uri = "HTTPS://\(host)"
        case .malformedScheme: uri = rng.pick(["://\(host)", "my_app://\(host)", "1x://\(host)"])
        case .androidApp: uri = "androidapp://com.\(host)"
        case .iosApp: uri = "iosapp://\(host)"
        case .regularExpression:
            uri = "https://\(host)/.*"
            match = .regularExpression
        case .never:
            uri = "https://\(host)"
            match = .never
        case .empty: uri = rng.bool() ? nil : ""
        case .whitespace: uri = "   "
        }
        // Spaces around a web address are trimmed.
        let address: String? = switch kind {
        case .https, .http, .upperCaseScheme: uri
        case .bare, .bareWithPath, .bareWithEmbeddedScheme: uri.map { "https://" + $0 }
        default: nil
        }
        let isDomain = match == nil || match == .domain || match == .host
        let expected = address.map { isDomain ? host : $0 }
        let padded = (rng.bool(chance: 0.2) && kind != .empty && kind != .whitespace) ? uri.map { " \($0) " } : uri
        return GeneratedUri(kind: kind, uri: padded, match: match, expectedIdentifier: expected)
    }

    static func makeCipher(_ uris: [GeneratedUri], username: String? = "user", totp: String? = nil) -> CipherView {
        CipherView.fixture(
            id: "cipher-1",
            login: .fixture(
                uris: uris.map { LoginUriView.fixture(uri: $0.uri, match: $0.match) },
                username: username,
                totp: totp,
            ),
            name: "Cipher",
        )
    }

    // MARK: Tests

    /// Guards ca38033e2: the password identities are exactly the suggested URIs, in order, without duplicates.
    @Test
    @available(iOS 18.0, *)
    func passwordIdentitiesCoverEveryWebUriInOrder() async {
        let factory = DefaultCredentialIdentityFactory()
        await forAll(
            "ca38033e2: one password identity per web URI, in order",
            cases: 1000,
            generate: { rng in rng.array(length: 0 ... 8, Self.generateUri) },
            shrink: { Shrink.array($0) },
            holds: { uris in
                let identities = await factory.createCredentialIdentities(
                    from: Self.makeCipher(uris),
                    accountHasPremium: false,
                )
                let identifiers = identities.compactMap { ($0 as? ASPasswordCredentialIdentity)?.serviceIdentifier.identifier }
                var expected: [String] = []
                for identifier in uris.compactMap(\.expectedIdentifier) where !expected.contains(identifier) {
                    expected.append(identifier)
                }
                return identities.count == identifiers.count && identifiers == expected
            },
        )
    }

    /// Guards ca38033e2: the one-time code identities mirror the password identities (same addresses, same order) for a
    /// login with a TOTP key, and none exist without Premium or a TOTP key.
    @Test
    @available(iOS 18.0, *)
    func oneTimeCodeIdentitiesMirrorPasswordIdentities() async {
        let factory = DefaultCredentialIdentityFactory()
        await forAll(
            "ca38033e2: one-time code identities mirror password identities",
            cases: 500,
            generate: { rng in (rng.array(length: 0 ... 6, Self.generateUri), rng.bool()) },
            shrink: { input in Shrink.array(input.0).map { ($0, input.1) } },
            holds: { input in
                let (uris, premium) = input
                let withTotp = await factory.createCredentialIdentities(
                    from: Self.makeCipher(uris, totp: "JBSWY3DPEHPK3PXP"),
                    accountHasPremium: premium,
                )
                let withoutTotp = await factory.createCredentialIdentities(
                    from: Self.makeCipher(uris),
                    accountHasPremium: premium,
                )
                let passwordIds = withTotp.compactMap { ($0 as? ASPasswordCredentialIdentity)?.serviceIdentifier.identifier }
                let codeIds = withTotp.compactMap { ($0 as? ASOneTimeCodeCredentialIdentity)?.serviceIdentifier.identifier }
                let hasNoCodesWithoutTotp = !withoutTotp.contains { $0 is ASOneTimeCodeCredentialIdentity }
                return hasNoCodesWithoutTotp && (premium ? codeIds == passwordIds : codeIds.isEmpty)
            },
        )
    }

    /// Guards ca38033e2: nothing is created for a login without user name, and every identifier is a host or a URL
    /// iOS can read a host from.
    @Test
    @available(iOS 18.0, *)
    func identifiersAreReadableWebAddresses() async {
        let factory = DefaultCredentialIdentityFactory()
        await forAll(
            "ca38033e2: identifiers are hosts or http(s) URLs with a host",
            cases: 1000,
            generate: { rng in (rng.array(length: 0 ... 8, Self.generateUri), rng.optional { $0.pick(["", "bob"]) }) },
            shrink: { input in Shrink.array(input.0).map { ($0, input.1) } },
            holds: { input in
                let (uris, username) = input
                let identities = await factory.createCredentialIdentities(
                    from: Self.makeCipher(uris, username: username),
                    accountHasPremium: false,
                )
                if username?.isEmpty != false { return identities.isEmpty }
                return identities.allSatisfy { identity in
                    let identifier = identity.serviceIdentifier.identifier
                    if identity.serviceIdentifier.type == .domain {
                        return URL(string: "https://" + identifier)?.host == identifier
                    }
                    guard identity.serviceIdentifier.type == .URL, let url = URL(string: identifier) else { return false }
                    return ["http", "https"].contains(url.scheme?.lowercased() ?? "") && url.host?.isEmpty == false
                }
            },
        )
    }
}
