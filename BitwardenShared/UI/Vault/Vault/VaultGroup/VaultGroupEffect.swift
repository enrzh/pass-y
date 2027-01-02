// MARK: - VaultGroupEffect

/// Effects that can be handled by a `VaultGroupProcessor`.
enum VaultGroupEffect: Equatable {
    /// A VoiceOver custom accessibility action for one of the more-options actions was activated.
    ///
    /// - Parameters:
    ///   - item: The item associated with the action.
    ///   - kind: The kind of more-options action that was activated.
    ///
    case accessibilityMoreOptionsActionPressed(_ item: VaultListItem, _ kind: MoreOptionsActionKind)

    /// The vault group view appeared on screen.
    case appeared

    /// Archive the given items after a confirmation; items in the trash are recovered into the archive.
    case archiveItems(_ items: [VaultListItem])

    /// Delete (send to trash, or permanently in the trash) the given items after a confirmation.
    case deleteItems(_ items: [VaultListItem])

    /// Move the given items to a folder (`nil` = no folder).
    case moveItems(_ items: [VaultListItem], folderId: String?)

    /// Move one item into a folder (`nil` = no folder) from its "Move to folder" menu (master password re-prompt,
    /// toast).
    case moveItemToFolder(_ item: VaultListItem, folderId: String?)

    /// Create a folder (name alert) and move one item into it from its "Move to folder" menu.
    case moveItemToNewFolder(_ item: VaultListItem)

    /// An item in the vault group was tapped to be opened.
    ///
    /// - Parameter item: The item that was tapped.
    ///
    case itemPressed(_ item: VaultListItem)

    /// The refresh control was triggered.
    case refresh

    /// Recover the given items from the trash.
    case restoreItems(_ items: [VaultListItem])

    /// Searches based on the keyword.
    case search(String)

    /// Stream the list of organizations for the user.
    case streamOrganizations

    /// Stream the show web icons setting.
    case streamShowWebIcons

    /// Stream sync-complete events to reload the item types the user can create.
    case streamSyncComplete
}
