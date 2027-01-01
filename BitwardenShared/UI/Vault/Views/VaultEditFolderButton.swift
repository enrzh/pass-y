import BitwardenResources
import SwiftUI

// MARK: - VaultEditFolderButton

/// The "Edit folder" entry (rename, delete) of a folder's long-press menu, in its own menu section. It is empty for every row that is not a
/// folder the user created: "No folder", the type rows, collections and items.
struct VaultEditFolderButton: View {
    // MARK: Properties

    /// The row or card the menu belongs to.
    let item: VaultListItem

    /// Opens the folder for editing.
    let edit: (VaultListItem) -> Void

    // MARK: View

    var body: some View {
        if item.editableFolderId != nil {
            Section {
                Button {
                    edit(item)
                } label: {
                    Label(Localizations.editFolder, systemImage: "pencil")
                }
                .accessibilityIdentifier("EditFolderButton")
            }
        }
    }
}

// MARK: - VaultListItem + editableFolderId

extension VaultListItem {
    /// The ID of the folder the user can edit from this row: only folders the user created have one.
    var editableFolderId: String? {
        guard case let .group(group, _) = itemType else { return nil }
        return group.folderId
    }
}
