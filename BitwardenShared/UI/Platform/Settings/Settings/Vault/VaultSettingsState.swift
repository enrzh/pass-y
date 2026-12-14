import BitwardenResources
import Foundation

// MARK: - VaultSettingsState

/// An object that defines the current state of the `VaultSettingsView`.
///
struct VaultSettingsState {
    // MARK: Properties

    /// The state of the badges in the settings tab.
    var badgeState: SettingsBadgeState?

    /// The status of the encrypted backup.
    var encryptedBackupStatus = EncryptedBackupStatus.off

    /// The status of the iCloud offline copy.
    var offlineCopyStatus = OfflineCopyStatus.off

    /// The import items URL.
    var url: URL?

    // MARK: Computed Properties

    /// The badge of the encrypted backup row: shown when the last backup failed.
    var encryptedBackupBadge: String? {
        encryptedBackupStatus.isEnabled && encryptedBackupStatus.lastFailure != nil ? "!" : nil
    }

    /// The value of the encrypted backup row ("On" / "Off").
    var encryptedBackupValue: String {
        encryptedBackupStatus.isEnabled ? Localizations.on : Localizations.off
    }

    /// Whether the iCloud offline copy switch can be turned on.
    var isOfflineCopyToggleEnabled: Bool {
        offlineCopyStatus.isEnabled || offlineCopyStatus.ineligibility == nil
    }

    /// The footer of the iCloud offline copy switch: what it does, then its status.
    var offlineCopyFooter: String {
        var lines = [Localizations.iCloudOfflineCopyFooter]
        switch offlineCopyStatus.ineligibility {
        case .disabledByPolicy:
            lines.append(Localizations.iCloudOfflineCopyPolicyDisabled)
        case .noMasterPassword:
            lines.append(Localizations.iCloudOfflineCopyNoMasterPassword)
        case nil:
            if offlineCopyStatus.isEnabled, let status = offlineCopyStatusText {
                lines.append(status)
            }
        }
        return lines.joined(separator: "\n\n")
    }

    /// The status line of an enabled iCloud offline copy.
    private var offlineCopyStatusText: String? {
        switch offlineCopyStatus.lastFailure {
        case .buildFailed:
            return Localizations.iCloudOfflineCopyBuildFailed
        case .iCloudSignedOut:
            return Localizations.iCloudOfflineCopySignedOut
        case .iCloudUnavailable:
            return Localizations.iCloudOfflineCopyUnavailable
        case let .writeFailed(message):
            return Localizations.iCloudOfflineCopyWriteFailedX(message)
        case nil:
            guard let date = offlineCopyStatus.lastCloudWriteDate else {
                return Localizations.iCloudOfflineCopyNotSavedYet
            }
            let saved = Localizations.iCloudOfflineCopyLastSavedX(date.formatted(date: .abbreviated, time: .shortened))
            // Unchanged vault: nothing is written, so also say when it was last compared.
            guard let checked = offlineCopyStatus.lastCheckDate, checked > date.addingTimeInterval(60) else {
                return saved
            }
            return saved + " " + Localizations.iCloudOfflineCopyCheckedX(
                checked.formatted(date: .abbreviated, time: .shortened),
            )
        }
    }

    /// Whether the import logins action card should be shown.
    var shouldShowImportLoginsActionCard: Bool {
        badgeState?.importLoginsSetupProgress == .setUpLater
    }
}
