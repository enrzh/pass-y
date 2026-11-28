// MARK: - VaultSettingsEffect

/// Effects that can be processed by a `VaultSettingsProcessor`.
///
enum VaultSettingsEffect: Equatable {
    /// The user tapped the dismiss button on the import logins action card.
    case dismissImportLoginsActionCard

    /// Load the status of the encrypted backup (row value).
    case loadEncryptedBackupStatus

    /// The iCloud offline copy switch changed (turning off asks first).
    case offlineCopyToggled(Bool)

    /// Loads the status of the iCloud offline copy and follows its changes while the page is shown.
    case streamOfflineCopyStatus

    /// Stream the state of the badges in the settings tab.
    case streamSettingsBadge
}
