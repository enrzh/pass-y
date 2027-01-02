import BitwardenKit
import BitwardenResources
import BitwardenSdk
import Combine
import Foundation

// MARK: - VaultGroupProcessor

/// A `Processor` that can process `VaultGroupAction`s and `VaultGroupEffect`s.
final class VaultGroupProcessor: StateProcessor<// swiftlint:disable:this type_body_length
    VaultGroupState,
    VaultGroupAction,
    VaultGroupEffect,
>, HasTOTPCodesSections {
    // MARK: Types

    typealias Services = HasAuthRepository
        & HasErrorReporter
        & HasEventService
        & HasPasteboardService
        & HasPolicyService
        & HasSearchProcessorMediatorFactory
        & HasStateService
        & HasSyncService
        & HasTimeProvider
        & HasVaultRepository

    // MARK: Delegates

    // MARK: Private Properties

    /// The `Coordinator` for this processor.
    private var coordinator: any Coordinator<VaultRoute, AuthAction>

    /// A monotonically increasing token used to discard stale results from overlapping
    /// `loadItemTypesUserCanCreate()` calls.
    private var itemTypesLoadGeneration = 0

    /// The helper to handle master password reprompts.
    private let masterPasswordRepromptHelper: MasterPasswordRepromptHelper

    /// The services for this processor.
    private var services: Services

    /// An object to manage TOTP code expirations and batch refresh calls for the group.
    private var groupTotpExpirationManager: TOTPExpirationManager?

    /// The mediator between processors and search publisher/subscription behavior.
    private let searchProcessorMediator: SearchProcessorMediator

    /// An object to manage TOTP code expirations and batch refresh calls for search results.
    private var searchTotpExpirationManager: TOTPExpirationManager?

    /// The helper to handle the more options menu for a vault item.
    private let vaultItemMoreOptionsHelper: VaultItemMoreOptionsHelper

    /// Called with every list the stream delivers (the coordinator keeps the last one for a repeat visit).
    private let onSectionsLoaded: (([VaultListSection]) -> Void)?

    /// The list this page showed on the previous visit. It is shown as soon as the page appears, before the stream
    /// delivers. Not part of the initial state on purpose: a list that already has rows at the hosting controller's
    /// first layout starts scrolled under the navigation bar, which collapsed the large title (measured).
    private var initialSections: [VaultListSection]?

    /// Selected items an archive works on or failed for. Such an item leaves the trash for a moment (recovered, then
    /// put back), so a list without it does not end its selection, also when that list arrives after the action.
    private var retainedSelection = Set<String>()

    var vaultRepository: VaultRepository {
        services.vaultRepository
    }

    // MARK: Initialization

    /// Creates a new `VaultGroupProcessor`.
    ///
    /// - Parameters:
    ///   - coordinator: The `Coordinator` for this processor.
    ///   - masterPasswordRepromptHelper: The helper to handle master password reprompts.
    ///   - services: The services for this processor.
    ///   - state: The initial state of this processor.
    ///   - vaultItemMoreOptionsHelper: The helper to handle the more options menu for a vault item.
    ///   - initialSections: The list the page showed on the previous visit, shown as soon as it appears.
    ///   - onSectionsLoaded: Called with every list the stream delivers.
    ///
    init(
        coordinator: any Coordinator<VaultRoute, AuthAction>,
        masterPasswordRepromptHelper: MasterPasswordRepromptHelper,
        services: Services,
        state: VaultGroupState,
        vaultItemMoreOptionsHelper: VaultItemMoreOptionsHelper,
        initialSections: [VaultListSection]? = nil,
        onSectionsLoaded: (([VaultListSection]) -> Void)? = nil,
    ) {
        self.initialSections = initialSections
        self.onSectionsLoaded = onSectionsLoaded
        self.coordinator = coordinator
        self.masterPasswordRepromptHelper = masterPasswordRepromptHelper
        searchProcessorMediator = services.searchProcessorMediatorFactory.make()
        self.services = services
        self.vaultItemMoreOptionsHelper = vaultItemMoreOptionsHelper

        super.init(state: state)

        groupTotpExpirationManager = DefaultTOTPExpirationManager(
            timeProvider: services.timeProvider,
            onExpiration: { [weak self] expiredItems in
                guard let self else { return }
                Task {
                    await self.refreshTOTPCodes(for: expiredItems)
                }
            },
        )
        searchTotpExpirationManager = DefaultTOTPExpirationManager(
            timeProvider: services.timeProvider,
            onExpiration: { [weak self] expiredSearchItems in
                guard let self else { return }
                Task {
                    await self.refreshTOTPCodes(searchItems: expiredSearchItems)
                }
            },
        )
    }

    deinit {
        groupTotpExpirationManager?.cleanup()
        groupTotpExpirationManager = nil
    }

    // MARK: Methods

    override func perform(_ effect: VaultGroupEffect) async {
        switch effect {
        case let .accessibilityMoreOptionsActionPressed(item, kind):
            await performMoreOptionsAction(kind, for: item)
        case .appeared:
            if let initialSections, case .loading = state.loadingState {
                state.loadingState = .data(initialSections)
            }
            initialSections = nil
            // ui-r9: the list stream starts first. The helper loads (premium, policy, item types, folders) used to run
            // one after the other before the stream began, which held the first rows back behind the spinner.
            let auxiliary = Task {
                await loadHasPremiumAccount()
                await checkPersonalOwnershipPolicy()
                await loadItemTypesUserCanCreate()
                state.folders = (try? await services.vaultRepository.fetchFolders()) ?? []
            }
            await streamVaultList()
            await auxiliary.value
        case let .archiveItems(items):
            await archiveItems(items)
        case let .deleteItems(items):
            deleteItems(items)
        case let .moveItems(items, folderId):
            await moveItems(items, folderId: folderId)
        case let .moveItemToFolder(item, folderId):
            await vaultItemMoreOptionsHelper.moveToFolder(
                item,
                folderId: folderId,
                handleDisplayToast: { [weak self] toast in self?.state.toast = toast },
            )
        case let .moveItemToNewFolder(item):
            await vaultItemMoreOptionsHelper.moveToNewFolder(
                item,
                handleDisplayToast: { [weak self] toast in self?.state.toast = toast },
                onFolderCreated: { [weak self] in
                    guard let self else { return }
                    state.folders = (try? await services.vaultRepository.fetchFolders()) ?? state.folders
                },
            )
        case let .itemPressed(item):
            handleItemTapped(item)
        case .refresh:
            await refreshVaultGroup()
        case let .restoreItems(items):
            await restoreItems(items)
        case let .search(text):
            await searchGroup(for: text)
        case .streamOrganizations:
            await streamOrganizations()
        case .streamShowWebIcons:
            for await value in await services.stateService.showWebIconsPublisher().values {
                state.showWebIcons = value
            }
        case .streamSyncComplete:
            await streamSyncComplete()
        }
    }

    override func receive(_ action: VaultGroupAction) {
        switch action {
        case let .addItemPressed(type):
            let type = type ?? CipherType(group: state.group) ?? .login
            coordinator.navigate(
                to: .addItem(group: state.group, type: type),
                context: self,
            )
        case .clearURL:
            state.url = nil
        case let .copyTOTPCode(code):
            services.pasteboardService.copy(code)
            state.toast = Toast(title: Localizations.valueHasBeenCopied(Localizations.verificationCode))
        case let .editFolder(item):
            guard let folderId = item.editableFolderId else { return }
            coordinator.navigate(to: .editFolder(id: folderId), context: self)
        case let .selectionChanged(selection):
            state.selection = selection
        case let .setAllSelected(isSelected):
            state.selection = isSelected ? state.selectableIds : []
        case let .setSelecting(isSelecting):
            state.isSelecting = isSelecting
            state.selection = []
            retainedSelection = []
        case let .searchStateChanged(isSearching):
            if !isSearching {
                state.searchText = ""
                state.searchResults = []
                searchProcessorMediator.stopSearching()
                searchTotpExpirationManager?.configureTOTPRefreshScheduling(for: [])
            }
            searchProcessorMediator.startSearching(mode: nil) { [weak self] data in
                self?.searchResultsReceived(data: data)
            }
            state.isSearching = isSearching
        case let .searchTextChanged(newValue):
            state.searchText = newValue
        case let .searchVaultFilterChanged(newValue):
            state.searchVaultFilterType = newValue
        case let .toastShown(newValue):
            state.toast = newValue
        }
    }

    // MARK: Private Methods

    /// Asks for confirmation and archives the items (recovered first inside the trash). Not available without Premium.
    private func archiveItems(_ items: [VaultListItem]) async {
        let selection = CipherBulkSelection(items, allowed: \.canBeArchived)
        guard selection.count > 0 else { return }
        guard await services.vaultRepository.doesActiveAccountHavePremium() else {
            coordinator.showAlert(.archiveUnavailable())
            return
        }
        guard !selection.allowedIds.isEmpty else {
            showBulkFailure(Localizations.someItemsCouldNotBeArchived(selection.count, selection.count))
            return
        }
        coordinator.showAlert(.confirmArchiveItems(count: selection.allowedIds.count) { [weak self] in
            await self?.performArchive(selection)
        })
    }

    /// Archives the items without asking; failed items are reported and stay selected, except those that are in the
    /// vault now (recovered, but neither archived nor put back into the trash).
    private func performArchive(_ selection: CipherBulkSelection) async {
        let selected = state.selection.intersection(selection.allowedIds)
        retainedSelection.formUnion(selected)
        coordinator.showLoadingOverlay(.init(title: Localizations.sendingToArchive))
        let outcome = await selection.merged(CipherBulkActions.archive(
            ids: selection.allowedIds,
            repository: services.vaultRepository,
            errorReporter: services.errorReporter,
        ))
        coordinator.hideLoadingOverlay()
        retainedSelection.subtract(outcome.succeededIds + outcome.leftTrashIds)
        state.selection.subtract(outcome.leftTrashIds)
        let failedIds = outcome.failedIds.filter { !outcome.leftTrashIds.contains($0) }
        // The list view may have dropped a row's selection while the item was gone.
        if state.isSelecting { state.selection.formUnion(selected.intersection(failedIds)) }
        applyBulkOutcome(CipherBulkOutcome(succeededIds: outcome.succeededIds, failedIds: failedIds))
        if outcome.isComplete {
            state.toast = Toast(title: Localizations.itemMovedToArchive)
        } else {
            let leftTrash = outcome.leftTrashIds.count
            showBulkFailure([
                failedIds.isEmpty
                    ? nil : Localizations.someItemsCouldNotBeArchived(failedIds.count, selection.count),
                leftTrash == 0
                    ? nil : Localizations.someItemsWereRestoredButNotArchived(leftTrash, selection.count),
            ].compactMap(\.self).joined(separator: "\n\n"))
        }
    }

    /// Recovers the items from the trash. No confirmation: nothing is lost, they can be deleted again. Failed items
    /// are reported and stay selected.
    private func restoreItems(_ items: [VaultListItem]) async {
        let selection = CipherBulkSelection(items, allowed: \.canBeRestored)
        guard selection.count > 0 else { return }
        guard !selection.allowedIds.isEmpty else {
            showBulkFailure(Localizations.someItemsCouldNotBeRestored(selection.count, selection.count))
            return
        }
        coordinator.showLoadingOverlay(.init(title: Localizations.restoring))
        let outcome = await selection.merged(CipherBulkActions.restore(
            ids: selection.allowedIds,
            repository: services.vaultRepository,
            errorReporter: services.errorReporter,
        ))
        coordinator.hideLoadingOverlay()
        applyBulkOutcome(outcome)
        if outcome.isComplete {
            state.toast = Toast(title: Localizations.itemRestored)
        } else {
            showBulkFailure(Localizations.someItemsCouldNotBeRestored(outcome.failedIds.count, selection.count))
        }
    }

    /// Asks for confirmation and deletes the items: sent to the trash, or permanently inside the trash.
    /// Cancelling the confirmation changes nothing (Select mode and the selection stay).
    private func deleteItems(_ items: [VaultListItem]) {
        let permanent = state.group == .trash
        let selection = CipherBulkSelection(items, allowed: \.canBeDeleted)
        guard !selection.allowedIds.isEmpty || selection.deniedIds.isEmpty else {
            showBulkFailure(Localizations.someItemsCouldNotBeDeleted(selection.count, selection.count))
            return
        }
        coordinator.showAlert(.deleteCipherConfirmation(isSoftDelete: !permanent) { [weak self] in
            await self?.performDelete(selection, permanent: permanent)
        })
    }

    /// Deletes the items without asking. Every item is tried on its own; items that failed (also a cipher
    /// that cannot be fetched) are reported, never toasted as deleted, and stay selected.
    private func performDelete(_ selection: CipherBulkSelection, permanent: Bool) async {
        // Only non-cipher rows (groups, TOTP rows): nothing was deleted, so no success toast.
        guard !selection.allowedIds.isEmpty else { return }
        let outcome = await selection.merged(CipherBulkActions.delete(
            ids: selection.allowedIds,
            permanent: permanent,
            repository: services.vaultRepository,
            errorReporter: services.errorReporter,
        ))
        applyBulkOutcome(outcome)
        if outcome.isComplete {
            state.toast = Toast(title: permanent ? Localizations.itemDeleted : Localizations.itemSoftDeleted)
        } else {
            showBulkFailure(Localizations.someItemsCouldNotBeDeleted(outcome.failedIds.count, selection.count))
        }
    }

    /// Moves the items into a folder; failed items are reported and stay selected.
    private func moveItems(_ items: [VaultListItem], folderId: String?) async {
        let ids = items.compactMap(\.cipherId)
        let outcome = await CipherBulkActions.move(
            ids: ids,
            folderId: folderId,
            repository: services.vaultRepository,
            errorReporter: services.errorReporter,
        )
        applyBulkOutcome(outcome)
        if !outcome.isComplete {
            coordinator.showAlert(.defaultAlert(
                title: Localizations.anErrorHasOccurred,
                message: Localizations.someItemsCouldNotBeMoved(outcome.failedIds.count, ids.count),
            ))
        }
    }

    /// Reports the items of a bulk action that failed or that the user lacks the permission for.
    private func showBulkFailure(_ message: String) {
        coordinator.showAlert(.defaultAlert(title: Localizations.anErrorHasOccurred, message: message))
    }

    /// Updates the Select mode state after a bulk action: processed items leave the selection, failed items
    /// stay selected (and visible, they were not removed); Select mode ends only if nothing failed.
    private func applyBulkOutcome(_ outcome: CipherBulkOutcome) {
        state.selection.subtract(outcome.succeededIds)
        // A retained item that is not on the page (it could not be put back into the trash) does not keep Select mode on.
        let leftPage = state.loadingState.data == nil ? [] : retainedSelection.subtracting(state.selectableIds)
        if outcome.isComplete, state.selection.isSubset(of: leftPage) {
            state.selection = []
            retainedSelection = []
            state.isSelecting = false
        }
    }

    /// Checks if the personal ownership policy is enabled.
    ///
    private func checkPersonalOwnershipPolicy() async {
        let isPersonalOwnershipDisabled = await services.policyService.policyAppliesToUser(.personalOwnership)
        state.isPersonalOwnershipDisabled = isPersonalOwnershipDisabled
        state.canShowVaultFilter = await services.vaultRepository.canShowVaultFilter()
    }

    /// Loads whether the current account has Premium subscription.
    ///
    private func loadHasPremiumAccount() async {
        state.hasPremium = await services.stateService.doesActiveAccountHavePremium()
    }

    /// Checks available item types user can create.
    ///
    @MainActor
    private func loadItemTypesUserCanCreate() async {
        itemTypesLoadGeneration += 1
        let generation = itemTypesLoadGeneration
        let itemTypes = await vaultRepository.getItemTypesUserCanCreate()
        guard generation == itemTypesLoadGeneration else { return } // A newer call superseded this one.
        state.itemTypesUserCanCreate = itemTypes
    }

    /// Handles the user tapping a vault list item to open it.
    ///
    /// - Parameter item: The item that was tapped.
    ///
    private func handleItemTapped(_ item: VaultListItem) {
        switch item.itemType {
        case let .cipher(cipherListView, _):
            if cipherListView.isDecryptionFailure, let cipherId = cipherListView.id {
                coordinator.showAlert(.cipherDecryptionFailure(cipherIds: [cipherId]) { stringToCopy in
                    self.services.pasteboardService.copy(stringToCopy)
                })
            } else {
                navigateToViewItem(cipherListView: cipherListView, id: item.id)
            }
        case let .group(group, count):
            coordinator.navigate(to: .group(group, filter: state.vaultFilterType, count: count))
        case let .totp(_, model):
            navigateToViewItem(cipherListView: model.cipherListView, id: model.id)
        }
    }

    /// Performs the more-options action identified by `kind` for the given vault item, activated
    /// via a VoiceOver custom accessibility action.
    ///
    /// - Parameters:
    ///   - kind: The kind of more-options action to perform.
    ///   - item: The vault list item to perform the action on.
    ///
    private func performMoreOptionsAction(_ kind: MoreOptionsActionKind, for item: VaultListItem) async {
        await vaultItemMoreOptionsHelper.performMoreOptionsAction(
            kind,
            for: item,
            delegate: self,
            handleDisplayToast: { [weak self] toast in
                self?.state.toast = toast
            },
            handleOpenURL: { [weak self] url in
                self?.state.url = url
            },
        )
    }

    /// Navigates to the view item view for the specified cipher. If the cipher requires master
    /// password reprompt, this will prompt the user before navigation.
    ///
    /// - Parameters:
    ///     - cipherListView: The cipher list view item for the cipher that will be shown in the view item view.
    ///     - id: The cipher's identifier.
    ///
    private func navigateToViewItem(cipherListView: CipherListView, id: String) {
        Task {
            await masterPasswordRepromptHelper.repromptForMasterPasswordIfNeeded(cipherListView: cipherListView) {
                self.coordinator.navigate(
                    to: .viewItem(id: id, masterPasswordRepromptCheckCompleted: true),
                    context: self,
                )
            }
        }
    }

    /// Refreshes the vault group's TOTP Codes.
    ///
    private func refreshTOTPCodes(for items: [VaultListItem]) async {
        guard case let .data(currentSections) = state.loadingState else { return }
        do {
            let updatedSections = try await refreshTOTPCodes(
                for: items,
                in: currentSections,
                using: groupTotpExpirationManager,
            )
            state.loadingState = .data(updatedSections)
        } catch {
            services.errorReporter.log(error: error)
        }
    }

    /// Refreshes TOTP Codes for the search results.
    ///
    private func refreshTOTPCodes(searchItems: [VaultListItem]) async {
        let currentSearchResults = state.searchResults
        do {
            let updatedSections = try await refreshTOTPCodes(
                for: searchItems,
                in: [
                    VaultListSection(id: "", items: currentSearchResults, name: ""),
                ],
                using: searchTotpExpirationManager,
            )
            state.searchResults = updatedSections[0].items
        } catch {
            services.errorReporter.log(error: error)
        }
    }

    /// Refreshes the vault group's contents.
    ///
    private func refreshVaultGroup() async {
        await PassYPullToSync.sync(
            errorReporter: services.errorReporter,
            stateService: services.stateService,
            fetch: { try await services.vaultRepository.fetchSync(forceSync: true, isPeriodic: false) },
            showNote: { state.toast = $0 },
            showError: { await coordinator.showErrorAlert(error: $0) },
        )
    }

    /// Searches the vault using the provided string and sets to state any matching results.
    ///
    /// - Parameter searchText: The string to use when searching the vault.
    ///
    private func searchGroup(for searchText: String) async {
        guard !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            state.searchResults = []
            return
        }

        searchProcessorMediator.updateFilter(
            VaultListFilter(
                filterType: state.searchVaultFilterType,
                group: state.group,
                searchText: searchText,
            ),
        )
    }

    /// Function to be called when new search results are received.
    /// - Parameters:
    ///     - data: The new search results data.
    ///
    private func searchResultsReceived(data: VaultListData) {
        let items = data.sections.first?.items ?? []
        state.searchResults = items
        searchTotpExpirationManager?.configureTOTPRefreshScheduling(for: state.searchResults)
    }

    /// Streams the user's organizations.
    private func streamOrganizations() async {
        do {
            for try await organizations in try await services.vaultRepository.organizationsPublisher() {
                state.organizations = organizations
            }
        } catch {
            services.errorReporter.log(error: error)
        }
    }

    /// Streams sync-complete events to keep up-to-date sync-related features here.
    private func streamSyncComplete() async {
        for await _ in services.syncService.syncCompletePublisher() {
            await loadItemTypesUserCanCreate()
        }
    }

    /// Stream the vault list.
    private func streamVaultList() async {
        do {
            for try await vaultList in try await services.vaultRepository.vaultListPublisher(
                filter: VaultListFilter(filterType: state.vaultFilterType, group: state.group),
            ) {
                groupTotpExpirationManager?.configureTOTPRefreshScheduling(for: vaultList.sections.flatMap(\.items))
                // An unchanged list (a repeat visit that opened with the cached rows) is not written again.
                if state.loadingState != .data(vaultList.sections) {
                    state.loadingState = .data(vaultList.sections)
                    // Items that left the page (a sync, another device) leave the selection too.
                    if !state.selection.isEmpty {
                        let visible = Set(vaultList.sections.flatMap(\.items).map(\.id))
                        state.selection.formIntersection(visible.union(retainedSelection))
                    }
                }
                onSectionsLoaded?(vaultList.sections)
            }
        } catch {
            services.errorReporter.log(error: error)
        }
    }
}

// MARK: - AddEditFolderDelegate

extension VaultGroupProcessor: AddEditFolderDelegate {
    func folderAdded(_: FolderView) {
        // No-op: a group page only edits existing (nested) folders.
    }

    func folderDeleted() {
        state.toast = Toast(title: Localizations.folderDeleted)
    }

    func folderEdited() {
        state.toast = Toast(title: Localizations.folderUpdated)
    }
}

// MARK: - CipherItemOperationDelegate

extension VaultGroupProcessor: CipherItemOperationDelegate {
    // MARK: Methods

    func didFinishAddingItem(id: String, type: CipherType) {
        coordinator.navigate(
            to: .viewItem(id: id, masterPasswordRepromptCheckCompleted: true, toastTitle: type.savedToastTitle),
            context: self,
        )
    }

    func itemArchived() {
        displayToastAndRefresh(toastTitle: Localizations.itemMovedToArchive)
    }

    func itemDeleted() {
        displayToastAndRefresh(toastTitle: Localizations.itemDeleted)
    }

    func itemSoftDeleted() {
        displayToastAndRefresh(toastTitle: Localizations.itemSoftDeleted)
    }

    func itemRestored() {
        displayToastAndRefresh(toastTitle: Localizations.itemRestored)
    }

    func itemUnarchived() {
        displayToastAndRefresh(toastTitle: Localizations.itemMovedToVault)
    }

    func itemUpdated(type: CipherType) -> Bool {
        displayToastAndRefresh(toastTitle: type.savedToastTitle)
        return true
    }

    // MARK: Private methods

    /// Displays a toast and performs a refresh.
    ///
    /// - Parameter toastTitle: The title of the toast.
    func displayToastAndRefresh(toastTitle: String) {
        state.toast = Toast(title: toastTitle)
        Task {
            await perform(.refresh)
        }
    }
} // swiftlint:disable:this file_length
