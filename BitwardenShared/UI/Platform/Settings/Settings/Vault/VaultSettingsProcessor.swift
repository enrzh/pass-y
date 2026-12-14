import BitwardenKit
import BitwardenResources

// MARK: - VaultSettingsProcessor

/// The processor used to manage state and handle actions for the `VaultSettingsView`.
///
final class VaultSettingsProcessor: StateProcessor<VaultSettingsState, VaultSettingsAction, VaultSettingsEffect> {
    // MARK: Types

    typealias Services = HasEncryptedBackupService
        & HasEnvironmentService
        & HasErrorReporter
        & HasOfflineCopyService
        & HasStateService

    // MARK: Properties

    /// The coordinator used to manage navigation.
    private let coordinator: AnyCoordinator<SettingsRoute, SettingsEvent>

    /// The services used by this processor.
    private let services: Services

    // MARK: Initialization

    /// Initializes a new `VaultSettingsProcessor`.
    ///
    /// - Parameters:
    ///   - coordinator: The coordinator used to manage navigation.
    ///   - services: The services used by this processor.
    ///   - state: The initial state of the processor.
    ///
    init(
        coordinator: AnyCoordinator<SettingsRoute, SettingsEvent>,
        services: Services,
        state: VaultSettingsState,
    ) {
        self.coordinator = coordinator
        self.services = services
        super.init(state: state)
    }

    // MARK: Methods

    override func perform(_ effect: VaultSettingsEffect) async {
        switch effect {
        case .dismissImportLoginsActionCard:
            await dismissImportLoginsActionCard()
        case .loadEncryptedBackupStatus:
            guard let userId = try? await services.stateService.getActiveAccountId() else { return }
            state.encryptedBackupStatus = await services.encryptedBackupService.status(userId: userId)
        case let .offlineCopyToggled(isOn):
            await offlineCopyToggled(isOn)
        case .streamOfflineCopyStatus:
            await streamOfflineCopyStatus()
        case .streamSettingsBadge:
            await streamSettingsBadge()
        }
    }

    override func receive(_ action: VaultSettingsAction) {
        switch action {
        case .clearUrl:
            state.url = nil
        case .encryptedBackupTapped:
            coordinator.navigate(to: .encryptedBackup)
        case .exportVaultTapped:
            coordinator.navigate(to: .exportVault)
        case .foldersTapped:
            coordinator.navigate(to: .folders)
        case .showImportLogins:
            coordinator.navigate(to: .importLogins)
        }
    }

    // MARK: Private

    /// Dismisses the import logins action card by marking the user's import logins progress complete.
    ///
    private func dismissImportLoginsActionCard() async {
        do {
            try await services.stateService.setAccountSetupImportLogins(.complete)
        } catch {
            services.errorReporter.log(error: error)
            coordinator.showAlert(.defaultAlert(error: error))
        }
    }

    /// Turns the iCloud offline copy on (writes it right away) or, after asking, off (deletes it).
    private func offlineCopyToggled(_ isOn: Bool) async {
        guard let userId = try? await services.stateService.getActiveAccountId() else { return }
        guard isOn else {
            coordinator.showAlert(Alert(
                title: Localizations.turnOffICloudOfflineCopyQuestion,
                message: Localizations.turnOffICloudOfflineCopyMessage,
                alertActions: [
                    AlertAction(title: Localizations.cancel, style: .cancel),
                    AlertAction(title: Localizations.turnOff, style: .destructive) { [weak self] _ in
                        await self?.setOfflineCopy(false, userId: userId)
                    },
                ],
            ))
            return
        }
        await setOfflineCopy(true, userId: userId)
    }

    /// Switches the iCloud offline copy and reloads its status.
    private func setOfflineCopy(_ isOn: Bool, userId: String) async {
        // The switch follows at once; the status below it follows the write.
        state.offlineCopyStatus.isEnabled = isOn
        do {
            try await services.offlineCopyService.setEnabled(isOn, userId: userId)
        } catch OfflineCopyError.iCloudCopyNotDeleted {
            coordinator.showAlert(.defaultAlert(message: Localizations.offlineCopyICloudNotDeleted))
        } catch {
            services.errorReporter.log(error: error)
            await coordinator.showErrorAlert(error: error)
        }
        state.offlineCopyStatus = await services.offlineCopyService.status(userId: userId)
    }

    /// Loads the status of the iCloud offline copy and follows its changes.
    private func streamOfflineCopyStatus() async {
        guard let userId = try? await services.stateService.getActiveAccountId() else { return }
        state.offlineCopyStatus = await services.offlineCopyService.status(userId: userId)
        // Brings the copy up to date with the stored vault (the status follows below).
        services.offlineCopyService.scheduleUpdate()
        for await changedUserId in services.offlineCopyService.statusChangesPublisher().values
            where changedUserId == userId {
            state.offlineCopyStatus = await services.offlineCopyService.status(userId: userId)
        }
    }

    /// Streams the state of the badges in the settings tab.
    ///
    private func streamSettingsBadge() async {
        do {
            for await badgeState in try await services.stateService.settingsBadgePublisher().values {
                state.badgeState = badgeState
            }
        } catch {
            services.errorReporter.log(error: error)
        }
    }
}
