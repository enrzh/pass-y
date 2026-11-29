import Foundation

/// An object that defines the current state of a `SettingsView`.
///
struct SettingsState: Equatable {
    // MARK: Properties

    /// The state of the badges in the settings tab.
    var badgeState: SettingsBadgeState?

    /// The accounts known to the app and the active one (shown in the account row at the top).
    var profileState = ProfileSwitcherState.empty(allowLockAndLogout: true)

    /// Whether the layout preferences are mirrored into iCloud ("Sync layout with iCloud").
    var isLayoutCloudSyncEnabled = false

    /// The presentation mode based on where the settings view is displayed from. This determines
    /// if the UI should show specific elements.
    var presentationMode = SettingsPresentationMode.tab

    /// The connected server (host and port) shown under the e-mail of the account row.
    var serverURL = ""

    /// The URL to open externally.
    var url: URL?

    // MARK: Computed Properties

    /// The badge value for the account security row.
    var accountSecurityBadgeValue: String? {
        let isComplete = badgeState?.vaultUnlockSetupProgress?.isComplete ?? true
        return isComplete ? nil : "1"
    }

    /// The badge value for the autofill row.
    var autofillBadgeValue: String? {
        let isComplete = badgeState?.autofillSetupProgress?.isComplete ?? true
        return isComplete ? nil : "1"
    }

    /// The badge value for the vault row.
    var vaultBadgeValue: String? {
        // Since the action card displays on the vault when the progress is incomplete, only show a
        // badge value if the user wants to set it up later.
        badgeState?.importLoginsSetupProgress == .setUpLater ? "1" : nil
    }
}
