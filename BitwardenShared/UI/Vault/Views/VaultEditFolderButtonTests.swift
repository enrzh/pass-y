import BitwardenSdk
import Testing

@testable import BitwardenShared

// MARK: - VaultEditFolderButtonTests

struct VaultEditFolderButtonTests {
    /// A folder the user created can be edited.
    @Test
    func editableFolderId_userFolder() {
        let item = VaultListItem(
            id: "folder-1",
            itemType: .group(.folder(id: "folder-1", name: "Test Folder"), 2),
        )
        #expect(item.editableFolderId == "folder-1")
    }

    /// The fixed rows ("No folder", every type, archive, trash) and collections can't be edited.
    @Test(arguments: [
        VaultListGroup.archive,
        .bankAccount,
        .card,
        .collection(id: "collection-1", name: "Test Collection", organizationId: "org-1"),
        .driversLicense,
        .identity,
        .login,
        .noFolder,
        .passport,
        .secureNote,
        .sshKey,
        .totp,
        .trash,
    ])
    func editableFolderId_fixedGroup(group: VaultListGroup) {
        #expect(VaultListItem(id: "fixed", itemType: .group(group, 1)).editableFolderId == nil)
    }

    /// An item inside a folder is not a folder.
    @Test
    func editableFolderId_cipher() throws {
        let item = try #require(VaultListItem(cipherListView: .fixture(id: "1", folderId: "folder-1")))
        #expect(item.editableFolderId == nil)
    }
}
