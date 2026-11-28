import BitwardenKit
import BitwardenSdk
import Foundation

// MARK: - OfflineCopyVault

/// An opened offline copy: the decrypted items and folders, held in memory only by the viewer, and the TOTP generator.
/// Releasing it releases the in-memory SDK client and its keys.
///
protocol OfflineCopyVault: AnyObject {
    /// The decrypted items (personal items of the copy, sorted by name).
    var items: [CipherView] { get }

    /// The decrypted folders, sorted by name.
    var folders: [FolderView] { get }

    /// The number of items that could not be decrypted.
    var undecryptableItemCount: Int { get }

    /// Generates the current verification code of a TOTP key.
    func totpCode(for key: String, date: Date) throws -> TOTPCodeModel
}

// MARK: - OfflineCopyVaultOpener

/// Opens an offline copy with the master password.
///
protocol OfflineCopyVaultOpener {
    /// Decrypts a copy.
    ///
    /// - Parameters:
    ///   - copy: The copy.
    ///   - password: The master password.
    /// - Returns: The opened copy.
    /// - Throws: `OfflineCopyError.wrongPassword` when the password does not open the user key.
    ///
    func open(_ copy: OfflineVaultCopy, password: String) async throws -> OfflineCopyVault
}

// MARK: - DefaultOfflineCopyVaultOpener

/// Opens a copy with its own SDK client that exists only for the viewer: no token provider, no server contact, an
/// in-memory state bridge and no repositories, so nothing is written to the app's accounts, keychain or database.
///
struct DefaultOfflineCopyVaultOpener: OfflineCopyVaultOpener {
    func open(_ copy: OfflineVaultCopy, password: String) async throws -> OfflineCopyVault {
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

        return try await DefaultOfflineCopyVault(client: client, copy: copy)
    }
}

// MARK: - DefaultOfflineCopyVault

/// The `OfflineCopyVault` of `DefaultOfflineCopyVaultOpener`.
///
final class DefaultOfflineCopyVault: OfflineCopyVault {
    /// The in-memory SDK client (holds the user key).
    private let client: BitwardenSdkClient

    let items: [CipherView]
    let folders: [FolderView]
    let undecryptableItemCount: Int

    /// Decrypts the items and folders of a copy with an initialized client.
    init(client: BitwardenSdkClient, copy: OfflineVaultCopy) async throws {
        self.client = client
        let ciphersClient = client.vault().ciphers()
        var items = [CipherView]()
        var failures = 0
        for item in copy.items {
            do {
                try await items.append(ciphersClient.decrypt(cipher: Cipher(responseModel: item)))
            } catch {
                failures += 1
            }
        }
        let foldersClient = client.vault().folders()
        self.folders = copy.folders
            .compactMap { try? foldersClient.decrypt(folder: Folder(folderResponseModel: $0)) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        self.items = items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        undecryptableItemCount = failures
    }

    func totpCode(for key: String, date: Date) throws -> TOTPCodeModel {
        try client.vault().generateTOTPCode(for: key, date: date)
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
