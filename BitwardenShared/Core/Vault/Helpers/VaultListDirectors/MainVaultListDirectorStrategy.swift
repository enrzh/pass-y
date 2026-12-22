import BitwardenKit
import BitwardenSdk
import Combine

// MARK: - MainVaultListDirectorStrategy

/// The director strategy to be used to build the main vault sections.
struct MainVaultListDirectorStrategy: VaultListDirectorStrategy {
    // MARK: Properties

    /// The factory for creating vault list builders.
    let builderFactory: VaultListSectionsBuilderFactory
    /// The service used to manage syncing and updates to the user's ciphers.
    let cipherService: CipherService
    /// The service for managing the collections for the user.
    let collectionService: CollectionService
    /// The service used to manage syncing and updates to the user's folders.
    let folderService: FolderService
    /// The helper used to prepare data for the vault list builder.
    let vaultListDataPreparator: VaultListDataPreparator
    /// The service that holds the "Recently used" cipher ids (Pass-Y); `nil`: no such section.
    var stateService: StateService?

    func build(
        filter: VaultListFilter,
    ) async throws -> AsyncThrowingPublisher<AnyPublisher<VaultListData, Error>> {
        try await Publishers.CombineLatest4(
            cipherService.ciphersPublisher(),
            collectionService.collectionsPublisher(),
            folderService.foldersPublisher(),
            recentlyUsedCipherIdsPublisher(filter: filter),
        )
        .asyncTryMap { ciphers, collections, folders, recentlyUsedCipherIds in
            var filter = filter
            filter.recentlyUsedCipherIds = recentlyUsedCipherIds
            return try await build(from: ciphers, collections: collections, folders: folders, filter: filter)
        }
        .eraseToAnyPublisher()
        .values
    }

    // MARK: Private methods

    /// The "Recently used" ids of the active account when the filter asks for the section (the list is built again
    /// when the user opened an item), a single empty list otherwise.
    private func recentlyUsedCipherIdsPublisher(filter: VaultListFilter) async -> AnyPublisher<[String], Error> {
        guard filter.options.contains(.addRecentlyUsedSection),
              let publisher = try? await stateService?.recentlyUsedCipherIdsPublisher() else {
            return Just([]).setFailureType(to: Error.self).eraseToAnyPublisher()
        }
        return publisher.setFailureType(to: Error.self).eraseToAnyPublisher()
    }

    /// Builds the vault list sections.
    /// - Parameters:
    ///   - ciphers: Ciphers to filter and include in the sections.
    ///   - collections: Collections to filter and include in the sections.
    ///   - folders: Folders to filter and include in the sections.
    ///   - filter: Filter to be used to build the sections.
    /// - Returns: Vault list data containing the sections to be displayed to the user.
    func build(
        from ciphers: [Cipher],
        collections: [Collection],
        folders: [Folder],
        filter: VaultListFilter,
    ) async throws -> VaultListData {
        guard !ciphers.isEmpty else { return VaultListData() }

        guard let preparedData = await vaultListDataPreparator.prepareData(
            from: ciphers,
            collections: collections,
            folders: folders,
            filter: filter,
        ) else {
            return VaultListData()
        }

        var builder = builderFactory.make(withData: preparedData)

        if filter.options.contains(.addTOTPGroup) {
            builder = builder.addTOTPSection()
        }

        if filter.options.contains(.addRecentlyUsedSection) {
            builder = builder.addRecentlyUsedSection(ids: filter.recentlyUsedCipherIds)
        }

        builder = try await builder
            .addFavoritesSection()
            .addTypesSection()
            .addFoldersSection()
            .addCollectionsSection()
            .addCipherDecryptionFailureIds()

        if filter.options.contains(.addHiddenItemsGroup) {
            builder = await builder.addHiddenItemsSection()
        }

        return builder.build()
    }
}
