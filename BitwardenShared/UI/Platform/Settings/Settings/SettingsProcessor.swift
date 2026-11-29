import BitwardenKit
import BitwardenResources

// MARK: - SettingsProcessorDelegate

/// A delegate of `SettingsProcessor` that is notified when the settings tab badge needs to be updated.
///
@MainActor
protocol SettingsProcessorDelegate: AnyObject {
    /// Called when the settings tab badge needs to be updated.
    ///
    /// - Parameter badgeValue: The value to display in the settings tab badge.
    ///
    func updateSettingsTabBadge(_ badgeValue: String?)
}

// MARK: - SettingsProcessor

/// The processor used to manage state and handle actions for the settings screen.
///
final class SettingsProcessor: StateProcessor<SettingsState, SettingsAction, SettingsEffect> {
    // MARK: Types

    typealias Services = HasAuthRepository
        & HasConfigService
        & HasEnvironmentService
        & HasErrorReporter
        & HasStateService
        & HasVaultRepository

    // MARK: Private Properties

    /// The task used to update the tab's badge count.
    private(set) var badgeUpdateTask: Task<Void, Never>?

    /// The `Coordinator` that handles navigation.
    private let coordinator: AnyCoordinator<SettingsRoute, SettingsEvent>

    /// A delegate of the processor that is notified when the settings tab badge needs to be updated.
    private weak var delegate: SettingsProcessorDelegate?

    /// The "Sync layout with iCloud" setting.
    private let layoutCloudSync: any PassYLayoutCloudSyncing

    /// The services used by this processor.
    private var services: Services

    // MARK: Initialization

    /// Creates a new `SettingsProcessor`.
    ///
    /// - Parameters:
    ///   - coordinator: The `Coordinator` that handles navigation.
    ///   - delegate: A delegate of the processor that is notified when the settings tab badge needs
    ///     to be updated.
    ///   - layoutCloudSync: The "Sync layout with iCloud" setting (`nil`: the app's).
    ///   - services: The services used by the processor.
    ///   - state: The initial state of the processor.
    ///
    init(
        coordinator: AnyCoordinator<SettingsRoute, SettingsEvent>,
        delegate: SettingsProcessorDelegate,
        layoutCloudSync: (any PassYLayoutCloudSyncing)? = nil,
        services: Services,
        state: SettingsState,
    ) {
        self.coordinator = coordinator
        self.delegate = delegate
        self.layoutCloudSync = layoutCloudSync ?? PassYLayoutCloudSync.shared
        self.services = services
        super.init(state: state)
        self.state.isLayoutCloudSyncEnabled = self.layoutCloudSync.isEnabled

        // Kick off this task in init so that the tab bar badge will be updated immediately when
        // the tab bar is shown vs once the user navigates to the settings tab. Badge updates
        // require an active account, so this is skipped in pre-login presentation mode.
        if state.presentationMode == .tab {
            badgeUpdateTask = Task { @MainActor [weak self] in
                do {
                    guard let publisher = try await self?.services.stateService.settingsBadgePublisher() else { return }
                    for await badgeState in publisher.values {
                        self?.delegate?.updateSettingsTabBadge(badgeState.badgeValue)
                        self?.state.badgeState = badgeState
                    }
                } catch {
                    self?.services.errorReporter.log(error: error)
                }
            }
        }
    }

    deinit {
        badgeUpdateTask?.cancel()
    }

    // MARK: Methods

    override func perform(_ effect: SettingsEffect) async {
        switch effect {
        case .loadProfile:
            guard state.presentationMode == .tab else { return }
            state.serverURL = services.environmentService.baseURL.passYServerText
            state.profileState = await services.authRepository.getProfilesState(
                allowLockAndLogout: true,
                isVisible: false,
                shouldAlwaysHideAddAccount: true,
                showPlaceholderToolbarIcon: false,
            )
        }
    }

    override func receive(_ action: SettingsAction) {
        switch action {
        case .aboutPressed:
            coordinator.navigate(to: .about)
        case .accountSecurityPressed:
            coordinator.navigate(to: .accountSecurity)
        case .addAccountPressed:
            coordinator.navigate(to: .addAccount)
        case .appearancePressed:
            coordinator.navigate(to: .appearance)
        case .customizePressed:
            coordinator.navigate(to: .customize)
        case .autoFillPressed:
            coordinator.navigate(to: .autoFill)
        case .clearUrl:
            state.url = nil
        case .dismiss:
            coordinator.navigate(to: .dismiss())
        case let .layoutCloudSyncChanged(isOn):
            layoutCloudSync.setEnabled(isOn)
            state.isLayoutCloudSyncEnabled = layoutCloudSync.isEnabled
        case .lockPressed:
            Task { await coordinator.handleEvent(.authAction(.lockVault(userId: nil, isManuallyLocking: true))) }
        case .logoutPressed:
            coordinator.showAlert(.logoutConfirmation { [weak self] in
                await self?.coordinator.handleEvent(.authAction(.logout(userId: nil, userInitiated: true)))
            })
        case let .switchAccountPressed(account):
            Task {
                await coordinator.handleEvent(
                    .authAction(.switchAccount(isAutomatic: false, userId: account.userId, authCompletionRoute: nil)),
                )
            }
        case .otherPressed:
            coordinator.navigate(to: .other)
        case .vaultPressed:
            coordinator.navigate(to: .vault)
        }
    }
}
