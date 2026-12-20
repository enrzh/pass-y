import AuthenticationServices
import BitwardenSdk

/// Protocol of the factory to create credential identities.
protocol CredentialIdentityFactory {
    /// Creates the `ASCredentialIdentity` array from a `CipherView` (it may return empty).
    /// - Parameters:
    ///   - cipher: The cipher to get the identities from.
    ///   - accountHasPremium: Whether the active account has Premium access.
    /// - Returns: An array of `ASCredentialIdentity` (password or one time code)
    @available(iOS 17.0, *)
    func createCredentialIdentities(from cipher: CipherView, accountHasPremium: Bool) async -> [ASCredentialIdentity]

    /// Tries to create a `ASPasswordCredentialIdentity` from the given `cipher`
    /// - Parameter cipher: CIpher to create the password identity.
    /// - Returns: The password credential identity or `nil` if it can't be created.
    func tryCreatePasswordCredentialIdentity(from cipher: CipherView) -> ASPasswordCredentialIdentity?
}

/// Default implementation of `CredentialIdentityFactory` to create credential identities.
struct DefaultCredentialIdentityFactory: CredentialIdentityFactory {
    @available(iOS 17.0, *)
    func createCredentialIdentities(from cipher: CipherView, accountHasPremium: Bool) async -> [ASCredentialIdentity] {
        var identities = [ASCredentialIdentity]()

        let isTotpAuthorized = accountHasPremium || cipher.organizationUseTotp
        if isTotpAuthorized {
            identities.append(contentsOf: createOneTimeCodeIdentities(from: cipher))
        }

        guard !cipher.hasFido2Credentials || cipher.login?.password != nil else {
            // if this is the case then a passkey credential identity needs to be provided
            // but that's handled differently to improve performance from the SDK.
            return identities
        }

        identities.append(contentsOf: createPasswordCredentialIdentities(from: cipher))
        return identities
    }

    func tryCreatePasswordCredentialIdentity(from cipher: BitwardenSdk.CipherView) -> ASPasswordCredentialIdentity? {
        createPasswordCredentialIdentities(from: cipher).first
    }

    // MARK: Private

    /// Gets the service identifier based on the first login uri, if there's one.
    /// Pass-Y: one password identity per web address of the login, so the keyboard suggests the login on every
    /// site it is saved for (Bitwarden only registered the first address; the AutoFill sheet matches all of them).
    private func createPasswordCredentialIdentities(from cipher: CipherView) -> [ASPasswordCredentialIdentity] {
        guard let username = cipher.login?.username, !username.isEmpty else { return [] }
        return serviceIdentifiers(of: cipher).map { serviceIdentifier in
            ASPasswordCredentialIdentity(
                serviceIdentifier: serviceIdentifier,
                user: username,
                recordIdentifier: cipher.id,
            )
        }
    }

    /// The service identifiers iOS can match for the login's URIs, in order and without duplicates.
    ///
    /// Skipped: URIs with match `.never`, regular expressions and non-web schemes (`androidapp://`, `iosapp://`),
    /// which iOS cannot match against a website or an app's associated domain. A bare host such as `example.com`
    /// gets `https://`, so iOS can read its domain.
    ///
    /// Addresses matched by domain or host (also the default) are registered as a domain with the host only, so the
    /// scheme, port and path of the saved address do not matter (as upstream, PM-47259). Exact and "starts with" keep
    /// the whole address, and so do IP addresses and names without a dot (`localhost`, `nas`): they are no domains.
    private func serviceIdentifiers(of cipher: CipherView) -> [ASCredentialServiceIdentifier] {
        var seen = Set<String>()
        return (cipher.login?.uris ?? []).compactMap { loginUri -> ASCredentialServiceIdentifier? in
            guard loginUri.match != .never, loginUri.match != .regularExpression,
                  let raw = loginUri.uri?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty
            else { return nil }
            let identifier: String
            // Only text that can be a URI scheme before "://" is a scheme. A bare host whose path or query carries
            // another address (`example.com/redirect?u=https://other.example`) is still a bare host; anything else
            // before "://" (`my_app://x`, `://x`) is not a web address.
            if let schemeEnd = raw.range(of: "://") {
                let scheme = raw[..<schemeEnd.lowerBound]
                if Self.isScheme(scheme) {
                    guard scheme.lowercased() == "https" || scheme.lowercased() == "http" else { return nil }
                    identifier = raw
                } else if scheme.contains(where: { "/?#".contains($0) }) {
                    identifier = "https://" + raw
                } else {
                    return nil
                }
            } else {
                identifier = "https://" + raw
            }
            if let host = Self.domainToRegister(address: identifier, match: loginUri.match) {
                guard seen.insert(host).inserted else { return nil }
                return ASCredentialServiceIdentifier(identifier: host, type: .domain)
            }
            guard seen.insert(identifier).inserted else { return nil }
            return ASCredentialServiceIdentifier(identifier: identifier, type: .URL)
        }
    }

    /// The lowercased host of a web address that is matched by domain or host, `nil` for the other match types,
    /// IP addresses, names without a dot and an address without a readable host.
    private static func domainToRegister(address: String, match: BitwardenSdk.UriMatchType?) -> String? {
        switch match {
        case .domain, .host, nil:
            guard let host = URL(string: address)?.host?.lowercased(), !host.contains(":") else { return nil }
            let labels = host.split(separator: ".")
            guard labels.count > 1, labels.last?.contains(where: \.isLetter) == true else { return nil }
            return host
        case .exact, .never, .regularExpression, .startsWith:
            return nil
        }
    }

    /// Whether the text is a URI scheme (RFC 3986: a letter, then letters, digits, `+`, `-` or `.`).
    private static func isScheme(_ text: Substring) -> Bool {
        guard let first = text.first, first.isASCII, first.isLetter else { return false }
        return text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "+-.".contains($0)) }
    }

    @available(iOS 17.0, *)
    private func createOneTimeCodeIdentities(from cipher: CipherView) -> [ASCredentialIdentity] {
        guard #available(iOSApplicationExtension 18.0, *), cipher.login?.totp != nil else {
            return []
        }

        return serviceIdentifiers(of: cipher).map { serviceIdentifier in
            ASOneTimeCodeCredentialIdentity(
                serviceIdentifier: serviceIdentifier,
                label: cipher.name,
                recordIdentifier: cipher.id,
            )
        }
    }
}
