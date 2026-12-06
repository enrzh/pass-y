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
    private func serviceIdentifiers(of cipher: CipherView) -> [ASCredentialServiceIdentifier] {
        var seen = Set<String>()
        return (cipher.login?.uris ?? []).compactMap { loginUri -> ASCredentialServiceIdentifier? in
            guard loginUri.match != .never, loginUri.match != .regularExpression,
                  let raw = loginUri.uri?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty
            else { return nil }
            let identifier: String
            if let schemeEnd = raw.range(of: "://") {
                let scheme = raw[..<schemeEnd.lowerBound].lowercased()
                guard scheme == "https" || scheme == "http" else { return nil }
                identifier = raw
            } else {
                identifier = "https://" + raw
            }
            guard seen.insert(identifier).inserted else { return nil }
            return ASCredentialServiceIdentifier(identifier: identifier, type: .URL)
        }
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
