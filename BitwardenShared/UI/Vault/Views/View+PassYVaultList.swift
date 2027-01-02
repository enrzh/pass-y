import BitwardenKit
import BitwardenResources
import BitwardenSdk
import SwiftUI

// MARK: - Vault rows

extension View {
    /// A row of the vault, group and search lists: the row brings its own 16 pt side margins (also used outside lists),
    /// so the list row has no insets; cipher rows get the trailing swipe actions (Delete, More menu).
    ///
    /// - Parameters:
    ///   - item: The row's item.
    ///   - hasPremium: Whether the account has Premium (gates Copy TOTP).
    ///   - delete: Starts the (confirmed) delete of the item.
    ///   - perform: Performs one of the item's more-options actions.
    ///   - trashAction: Recovers or archives an item of the trash, `nil` for no such entries.
    ///
    func passYVaultRow(
        _ item: VaultListItem,
        hasPremium: Bool,
        delete: @escaping () -> Void,
        perform: @escaping (MoreOptionsActionKind) -> Void,
        trashAction: ((VaultTrashAction) -> Void)? = nil,
    ) -> some View {
        listRowInsets(EdgeInsets())
            .vaultRowSwipeActions(
                for: item,
                hasPremium: hasPremium,
                delete: delete,
                perform: perform,
                trashAction: trashAction,
            )
    }

    /// The edit mode of a list with a Select mode (group pages, the home's search results). Leaving Select mode in the
    /// same update as the removal of deleted rows makes SwiftUI's list diff crash ("Invalid number of items in
    /// section", measured), so the list leaves edit mode half a second after `isSelecting` turns off.
    ///
    /// - Parameters:
    ///   - isSelecting: Whether Select mode is on (the store's state).
    ///   - listIsEditing: The list's own edit state (a `@State` of the view), also given to the rows.
    ///
    func passYSelectEditMode(isSelecting: Bool, listIsEditing: Binding<Bool>) -> some View {
        environment(\.editMode, .constant(listIsEditing.wrappedValue ? .active : .inactive))
            .task(id: isSelecting) {
                if isSelecting {
                    listIsEditing.wrappedValue = true
                } else {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    listIsEditing.wrappedValue = false
                }
            }
    }
}

// MARK: - PassYSelectModeButtons

/// The toolbar buttons of a list with a Select mode (Apple Passwords): Select / Done and, in Select mode, Move (a
/// folder menu), Restore (trash), Archive and Delete. Used by the group pages and the home's search results.
struct PassYSelectModeButtons: View {
    /// Whether Select mode is on.
    let isSelecting: Bool

    /// Whether no item is selected (the actions are disabled).
    let selectionIsEmpty: Bool

    /// Whether the user may delete one of the selected items.
    var canDelete = true

    /// Whether the user may recover one of the selected items.
    var canRestore = true

    /// Whether the user may archive one of the selected items.
    var canArchive = true

    /// Whether Move is offered (not in the trash).
    var showsMove = true

    /// The folders offered by Move.
    let folders: [FolderView]

    /// Moves the selected items to the folder (`nil`: no folder).
    let move: (_ folderId: String?) -> Void

    /// Recovers the selected items, `nil` outside the trash.
    var restore: (() -> Void)?

    /// Archives the selected items (with confirmation), `nil` for no such button.
    var archive: (() -> Void)?

    /// Deletes the selected items (with confirmation).
    let delete: () -> Void

    /// Turns Select mode on or off.
    let toggle: () -> Void

    var body: some View {
        if isSelecting {
            if showsMove {
                Menu {
                    Button(Localizations.folderNone) { move(nil) }
                    ForEach(folders, id: \.id) { folder in
                        Button(folder.name) { move(folder.id) }
                    }
                } label: {
                    Image(systemName: "folder")
                }
                .disabled(selectionIsEmpty)
                .accessibilityLabel(Localizations.move)
                .accessibilityIdentifier("SelectMoveButton")
            }

            if let restore {
                Button(action: restore) {
                    Image(systemName: VaultTrashAction.restore.passYSymbol)
                }
                .disabled(selectionIsEmpty || !canRestore)
                .accessibilityLabel(Localizations.restore)
                .accessibilityIdentifier("SelectRestoreButton")
            }

            if let archive {
                Button(action: archive) {
                    Image(systemName: VaultTrashAction.archive.passYSymbol)
                }
                .disabled(selectionIsEmpty || !canArchive)
                .accessibilityLabel(Localizations.archive)
                .accessibilityIdentifier("SelectArchiveButton")
            }

            Button(role: .destructive, action: delete) {
                Image(systemName: "trash")
            }
            .disabled(selectionIsEmpty || !canDelete)
            .accessibilityLabel(Localizations.delete)
            .accessibilityIdentifier("SelectDeleteButton")
        }
        Button(isSelecting ? Localizations.done : Localizations.select, action: toggle)
            .accessibilityIdentifier("SelectButton")
    }
}
