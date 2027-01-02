import BitwardenSdk
import Foundation
import Testing

@testable import BitwardenShared
@testable import BitwardenSharedMocks

// MARK: - VaultTrashActionTests

struct VaultTrashActionTests {
    /// An item in the trash offers Restore, Archive and a permanent delete.
    @Test
    func trashActions_trashed() {
        let item = VaultListItem.fixture(cipherListView: .fixture(id: "1", deletedDate: .now))
        #expect(item.isInTrash)
        #expect(item.trashActions == [.restore, .archive])
        #expect(item.canBeDeletedPermanently)
    }

    /// Items outside the trash and rows without a cipher offer none of them.
    @Test
    func trashActions_notTrashed() {
        let items = [
            VaultListItem.fixture(cipherListView: .fixture(id: "1")),
            VaultListItem.fixture(cipherListView: .fixture(id: "2", archivedDate: .now)),
            VaultListItem(id: "Trash", itemType: .group(.trash, 1)),
        ]
        for item in items {
            #expect(!item.isInTrash)
            #expect(item.trashActions.isEmpty)
            #expect(!item.canBeDeletedPermanently)
        }
    }

    /// An organization item follows the permissions of the user.
    @Test
    func trashActions_permissions() {
        let noRestore = VaultListItem.fixture(cipherListView: .fixture(
            id: "1", permissions: CipherPermissions(delete: true, restore: false), deletedDate: .now,
        ))
        #expect(noRestore.trashActions.isEmpty)
        #expect(noRestore.canBeDeletedPermanently)

        let noDelete = VaultListItem.fixture(cipherListView: .fixture(
            id: "1", permissions: CipherPermissions(delete: false, restore: true), deletedDate: .now,
        ))
        #expect(noDelete.trashActions == [.restore, .archive])
        #expect(!noDelete.canBeDeletedPermanently)
    }

    /// A read-only organization item can neither be archived nor, without the permission, be deleted, in and outside the
    /// trash; the long-press menu follows the same rule. An own item always can.
    @Test
    func permissions_readOnlyOrganizationItem() {
        func item(organizationId: String?, edit: Bool, delete: Bool, deletedDate: Date?) -> VaultListItem {
            .fixture(cipherListView: .fixture(
                id: "1",
                organizationId: organizationId,
                edit: edit,
                permissions: CipherPermissions(delete: delete, restore: true),
                deletedDate: deletedDate,
            ))
        }
        let readOnly = item(organizationId: "org", edit: false, delete: false, deletedDate: nil)
        #expect(!readOnly.canBeArchived)
        #expect(!readOnly.canBeDeleted)
        #expect(!readOnly.moreOptionsActionKinds(hasPremium: true).contains(.archive))

        #expect(item(organizationId: "org", edit: false, delete: false, deletedDate: .now).trashActions == [.restore])

        for own in [
            item(organizationId: nil, edit: false, delete: true, deletedDate: nil),
            item(organizationId: "org", edit: true, delete: true, deletedDate: nil),
        ] {
            #expect(own.canBeArchived)
            #expect(own.canBeDeleted)
            #expect(own.moreOptionsActionKinds(hasPremium: true).contains(.archive))
        }
    }

    /// An item that cannot be decrypted can only be deleted.
    @Test
    func trashActions_decryptionFailure() {
        let item = VaultListItem.fixture(cipherListView: CipherListView(cipherDecryptFailure: .fixture(
            deletedDate: .now, id: "1",
        )))
        #expect(item.trashActions.isEmpty)
        #expect(item.canBeDeletedPermanently)
    }

    /// Only Archive and Trash are built-in folders; empty, they are no "empty type card" like an empty type is.
    @Test
    func emptyBuiltInFolders() {
        for group in [VaultListGroup.archive, .trash] {
            #expect(group.isBuiltInFolder)
            #expect(!VaultListItem(id: "1", itemType: .group(group, 0)).isEmptyPassYTypeCard)
        }
        for group in [VaultListGroup.login, .card, .identity, .secureNote, .sshKey, .totp] {
            #expect(!group.isBuiltInFolder)
            #expect(VaultListItem(id: "1", itemType: .group(group, 0)).isEmptyPassYTypeCard)
        }
    }
}
