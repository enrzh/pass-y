import BitwardenKit
import BitwardenSdk
import Foundation

// MARK: - OfflineCopyPasswordVerifier

/// Checks that a master password opens an offline copy.
///
protocol OfflineCopyPasswordVerifier {
    /// Opens the copy's user key.
    ///
    /// - Parameters:
    ///   - copy: The copy.
    ///   - password: The master password.
    /// - Throws: `OfflineCopyError.wrongPassword` when the password does not open the user key.
    ///
    func verify(_ copy: OfflineVaultCopy, password: String) async throws
}

// MARK: - DefaultOfflineCopyPasswordVerifier

/// Checks with its own SDK client that exists only for the check: no token provider, no server contact, an in-memory
/// state bridge, so nothing is written to the app's accounts, keychain or database.
///
struct DefaultOfflineCopyPasswordVerifier: OfflineCopyPasswordVerifier {
    func verify(_ copy: OfflineVaultCopy, password: String) async throws {
        let client = Client(
            tokenProvider: OfflineCopyNoTokens(),
            settings: nil,
            managedSettings: ManagedSettingsBindingClient(),
        )
        client.kmStateBridge().registerBridgeImpl(bridgeImpl: OfflineCopyMemoryStateBridge())

        do {
            try await (client as BitwardenSdkClient).crypto().initializeUserCrypto(
                req: InitUserCryptoRequest(
                    userId: copy.userId,
                    kdfParams: copy.masterPasswordUnlock.kdf.sdkKdf,
                    email: copy.email,
                    accountCryptographicState: copy.accountCryptographicState,
                    method: .masterPasswordUnlock(
                        password: password,
                        masterPasswordUnlock: MasterPasswordUnlockData(responseModel: copy.masterPasswordUnlock),
                    ),
                    upgradeToken: nil,
                ),
            )
        } catch {
            throw OfflineCopyError.wrongPassword
        }
    }
}

// MARK: - OfflineCopyNoTokens

/// The token provider of the viewer's SDK client: there is no session, the viewer never contacts a server.
///
private final class OfflineCopyNoTokens: ClientManagedTokens {
    func getAccessToken() async -> String? { nil }
}

// MARK: - OfflineCopyMemoryStateBridge

/// The state bridge of the viewer's SDK client: keeps what the SDK sets in memory and never persists anything.
///
actor OfflineCopyMemoryStateBridge: StateBridgeForeignImpl {
    private var userKey: SymmetricCryptoKey?
    private var userKeyId: KeyId?
    private var persistentPinEnvelope: PasswordProtectedKeyEnvelope?
    private var ephemeralPinEnvelope: PasswordProtectedKeyEnvelope?
    private var encryptedPin: EncString?
    private var pinLength: UInt32?
    private var v2UpgradeToken: V2UpgradeToken?
    private var accountCryptographicState: WrappedAccountCryptographicState?
    private var masterPasswordUnlockData: MasterPasswordUnlockData?
    private var webAuthnPrfUnlockData: WebAuthnPrfUnlockData?
    private var kdfConfig: Kdf?
    private var gracePeriodStart: V2EncryptedMigrationsGracePeriodStart?

    func setUserKey(value: SymmetricCryptoKey) { userKey = value }
    func getUserKey() -> SymmetricCryptoKey? { userKey }
    func clearUserKey() { userKey = nil }
    func setUserKeyId(value: KeyId) { userKeyId = value }
    func getUserKeyId() -> KeyId? { userKeyId }
    func clearUserKeyId() { userKeyId = nil }
    func setPersistentPinEnvelope(value: PasswordProtectedKeyEnvelope) { persistentPinEnvelope = value }
    func getPersistentPinEnvelope() -> PasswordProtectedKeyEnvelope? { persistentPinEnvelope }
    func clearPersistentPinEnvelope() { persistentPinEnvelope = nil }
    func setEphemeralPinEnvelope(value: PasswordProtectedKeyEnvelope) { ephemeralPinEnvelope = value }
    func getEphemeralPinEnvelope() -> PasswordProtectedKeyEnvelope? { ephemeralPinEnvelope }
    func clearEphemeralPinEnvelope() { ephemeralPinEnvelope = nil }
    func setEncryptedPin(value: EncString) { encryptedPin = value }
    func getEncryptedPin() -> EncString? { encryptedPin }
    func clearEncryptedPin() { encryptedPin = nil }
    func setPinLength(value: UInt32) { pinLength = value }
    func getPinLength() -> UInt32? { pinLength }
    func clearPinLength() { pinLength = nil }
    func setV2UpgradeToken(value: V2UpgradeToken) { v2UpgradeToken = value }
    func getV2UpgradeToken() -> V2UpgradeToken? { v2UpgradeToken }
    func clearV2UpgradeToken() { v2UpgradeToken = nil }
    func setAccountCryptographicState(value: WrappedAccountCryptographicState) { accountCryptographicState = value }
    func getAccountCryptographicState() -> WrappedAccountCryptographicState? { accountCryptographicState }
    func clearAccountCryptographicState() { accountCryptographicState = nil }
    func setMasterpasswordUnlockData(value: MasterPasswordUnlockData) { masterPasswordUnlockData = value }
    func getMasterpasswordUnlockData() -> MasterPasswordUnlockData? { masterPasswordUnlockData }
    func clearMasterpasswordUnlockData() { masterPasswordUnlockData = nil }
    func setWebauthnPrfUnlockData(value: WebAuthnPrfUnlockData) { webAuthnPrfUnlockData = value }
    func getWebauthnPrfUnlockData() -> WebAuthnPrfUnlockData? { webAuthnPrfUnlockData }
    func clearWebauthnPrfUnlockData() { webAuthnPrfUnlockData = nil }
    func setKdfConfig(value: Kdf) { kdfConfig = value }
    func getKdfConfig() -> Kdf? { kdfConfig }
    func clearKdfConfig() { kdfConfig = nil }
    func setV2EncryptedMigrationsGracePeriodStart(value: V2EncryptedMigrationsGracePeriodStart) {
        gracePeriodStart = value
    }

    func getV2EncryptedMigrationsGracePeriodStart() -> V2EncryptedMigrationsGracePeriodStart? { gracePeriodStart }
    func clearV2EncryptedMigrationsGracePeriodStart() { gracePeriodStart = nil }
}
