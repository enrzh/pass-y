import BitwardenKit
import BitwardenResources
import Foundation

// MARK: - OfflineCopyProcessor

/// The processor of the read-only iCloud offline copy viewer (landing and unlock screens, "Open iCloud offline copy").
///
/// It opens a copy with its own in-memory SDK client (`OfflineCopyVaultOpener`): no account is created, no token
/// stored, no server contacted, no app state written. The decrypted items exist only in this processor's state; they
/// are dropped when the viewer closes, when it is locked and when the app was in the background for the vault timeout
/// of the copy's account (15 minutes when the account is not on this device or never times out).
///
final class OfflineCopyProcessor: StateProcessor<OfflineCopyState, OfflineCopyAction, OfflineCopyEffect> {
    // MARK: Types

    typealias Services = HasErrorReporter
        & HasNotificationCenterService
        & HasOfflineCopyService
        & HasPasteboardService
        & HasStateService
        & HasTimeProvider
        & HasUserSessionStateService

    // MARK: Constants

    /// The background time after which an open copy closes when the account's own timeout cannot be used.
    static let defaultLockDelay: TimeInterval = 15 * 60

    // MARK: Properties

    /// When the app went to the background while the copy was open.
    private var backgroundDate: Date?

    /// The coordinator.
    private let coordinator: AnyCoordinator<AuthRoute, AuthEvent>

    /// Opens a copy.
    private let opener: OfflineCopyVaultOpener

    /// The services.
    private let services: Services

    /// The open copy (holds the SDK client with the user key).
    private var vault: OfflineCopyVault?

    // MARK: Initialization

    /// Creates the processor.
    ///
    /// - Parameters:
    ///   - coordinator: The coordinator.
    ///   - opener: Opens a copy.
    ///   - services: The services.
    ///   - state: The initial state.
    ///
    init(
        coordinator: AnyCoordinator<AuthRoute, AuthEvent>,
        opener: OfflineCopyVaultOpener = DefaultOfflineCopyVaultOpener(),
        services: Services,
        state: OfflineCopyState = OfflineCopyState(),
    ) {
        self.coordinator = coordinator
        self.opener = opener
        self.services = services
        super.init(state: state)
    }

    // MARK: Methods

    override func perform(_ effect: OfflineCopyEffect) async {
        switch effect {
        case .appeared:
            await loadCopies()
            await followAppLifecycle()
        case .deleteCopyTapped:
            confirmDeleteCopy()
        case .open:
            await openCopy()
        case .refresh:
            await loadCopies()
        case .streamTotpCodes:
            await streamTotpCodes()
        }
    }

    override func receive(_ action: OfflineCopyAction) {
        switch action {
        case .chooseAnotherCopy:
            closeCopy()
            state.selectedCopy = nil
            state.phase = .choose
        case .close:
            closeCopy()
            coordinator.navigate(to: .dismissPresented)
        case let .copyField(field):
            let value = field.kind == .totp ? state.totpCodes[field.value]?.code : field.value
            guard let value else { return }
            services.pasteboardService.copy(value)
            state.toast = Toast(title: Localizations.valueHasBeenCopied(field.title))
        case .lock:
            closeCopy()
            state.phase = state.selectedCopy == nil ? .choose : .locked
        case let .masterPasswordChanged(password):
            state.masterPassword = password
            state.errorMessage = nil
        case let .navigationPathChanged(path):
            state.navigationPath = path
        case let .revealPasswordChanged(isRevealed):
            state.isPasswordRevealed = isRevealed
        case let .searchTextChanged(text):
            state.searchText = text
        case let .selectCopy(copy):
            state.selectedCopy = copy
            state.masterPassword = ""
            state.errorMessage = nil
            state.phase = .locked
        case let .toastShown(toast):
            state.toast = toast
        }
    }

    // MARK: Private

    /// Drops the open copy and everything decrypted.
    private func closeCopy() {
        vault = nil
        backgroundDate = nil
        state.items = []
        state.totpCodes = [:]
        state.undecryptableItemCount = 0
        state.searchText = ""
        state.navigationPath = []
        state.masterPassword = ""
        state.isPasswordRevealed = false
        state.errorMessage = nil
    }

    /// Asks before deleting the picked copy.
    private func confirmDeleteCopy() {
        guard let copy = state.selectedCopy else { return }
        coordinator.showAlert(.confirmationDestructive(
            title: Localizations.deleteOfflineCopyQuestion,
            message: Localizations.deleteOfflineCopyMessage,
            destructiveTitle: Localizations.deleteCopy,
        ) { [weak self] in
            await self?.deleteCopy(copy)
        })
    }

    /// Deletes a copy in iCloud and on this device.
    private func deleteCopy(_ copy: OfflineCopySummary) async {
        do {
            try await services.offlineCopyService.deleteCopy(userId: copy.userId)
            closeCopy()
            state.selectedCopy = nil
            state.toast = Toast(title: Localizations.offlineCopyDeleted)
            await loadCopies()
        } catch OfflineCopyError.iCloudCopyNotDeleted {
            closeCopy()
            state.selectedCopy = nil
            coordinator.showAlert(.defaultAlert(message: Localizations.offlineCopyICloudNotDeleted))
            await loadCopies()
        } catch {
            services.errorReporter.log(error: error)
            await coordinator.showErrorAlert(error: error)
        }
    }

    /// Follows the app going to the background and back: closes an open copy after the timeout.
    private func followAppLifecycle() async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask { [weak self, services] in
                for await _ in services.notificationCenterService.didEnterBackgroundPublisher() {
                    await self?.didEnterBackground()
                }
            }
            group.addTask { [weak self, services] in
                for await _ in services.notificationCenterService.willEnterForegroundPublisher() {
                    await self?.willEnterForeground()
                }
            }
        }
    }

    /// Notes when the app went to the background with an open copy.
    @MainActor
    private func didEnterBackground() {
        guard vault != nil else { return }
        backgroundDate = services.timeProvider.presentTime
    }

    /// Closes the copy when the app was in the background for at least the timeout.
    private func willEnterForeground() async {
        guard vault != nil, let backgroundDate, let copy = state.selectedCopy else { return }
        let elapsed = services.timeProvider.presentTime.timeIntervalSince(backgroundDate)
        if await elapsed >= lockDelay(userId: copy.userId) {
            receive(.lock)
        } else {
            self.backgroundDate = nil
        }
    }

    /// The background time after which the copy of an account closes: the account's vault timeout when the account is
    /// on this device and its timeout ends, otherwise `defaultLockDelay`.
    private func lockDelay(userId: String) async -> TimeInterval {
        guard let timeout = try? await services.userSessionStateService.getVaultTimeout(userId: userId) else {
            return Self.defaultLockDelay
        }
        switch timeout {
        case .immediately:
            return 0
        case .never, .onAppRestart:
            return Self.defaultLockDelay
        default:
            return timeout.seconds > 0 ? TimeInterval(timeout.seconds) : Self.defaultLockDelay
        }
    }

    /// Finds the copies.
    private func loadCopies() async {
        let list = await services.offlineCopyService.copies()
        state.list = list
        guard state.phase != .open else { return }
        if let selected = state.selectedCopy, let current = list.copies.first(where: { $0.id == selected.id }) {
            state.selectedCopy = current
            state.phase = .locked
        } else if list.copies.count == 1 {
            state.selectedCopy = list.copies[0]
            state.phase = .locked
        } else {
            state.selectedCopy = nil
            state.phase = list.copies.isEmpty ? .empty : .choose
        }
    }

    /// Opens the picked copy with the entered master password.
    private func openCopy() async {
        guard let summary = state.selectedCopy, state.isOpenButtonEnabled else { return }
        state.isOpening = true
        defer { state.isOpening = false }
        do {
            let copy = try await services.offlineCopyService.loadCopy(summary)
            let vault = try await opener.open(copy, password: state.masterPassword)
            let folderNames = Dictionary(
                vault.folders.compactMap { folder in folder.id.map { ($0, folder.name) } },
                uniquingKeysWith: { first, _ in first },
            )
            self.vault = vault
            state.items = vault.items.map { OfflineCopyItem(cipher: $0, folderNames: folderNames) }
            state.undecryptableItemCount = vault.undecryptableItemCount
            state.masterPassword = ""
            state.isPasswordRevealed = false
            state.errorMessage = nil
            refreshTotpCodes()
            state.phase = .open
        } catch OfflineCopyError.wrongPassword {
            state.errorMessage = Localizations.offlineCopyWrongPassword
        } catch OfflineCopyError.unsupportedVersion {
            state.errorMessage = Localizations.offlineCopyNewerVersion
        } catch {
            services.errorReporter.log(error: error)
            state.errorMessage = Localizations.offlineCopyUnreadable
        }
    }

    /// Computes the current verification codes of the open copy.
    private func refreshTotpCodes() {
        guard let vault else {
            if !state.totpCodes.isEmpty { state.totpCodes = [:] }
            return
        }
        let now = services.timeProvider.presentTime
        var codes = [String: TOTPCodeModel]()
        for field in state.items.flatMap(\.fields) where field.kind == .totp {
            let code = try? vault.totpCode(for: field.value, date: now)
            // Keep the stored model while the code is the same: a new generation date every second would redraw the
            // whole viewer (and disturb typing in the search field).
            if let existing = state.totpCodes[field.value], existing.code == code?.code {
                codes[field.value] = existing
            } else {
                codes[field.value] = code
            }
        }
        if codes != state.totpCodes {
            state.totpCodes = codes
        }
    }

    /// Updates the verification codes once a second while the copy is open.
    private func streamTotpCodes() async {
        while !Task.isCancelled {
            refreshTotpCodes()
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
    }
}
