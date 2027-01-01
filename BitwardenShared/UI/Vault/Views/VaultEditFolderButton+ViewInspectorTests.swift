// swiftlint:disable:this file_name
import BitwardenResources
import ViewInspectorTestHelpers
import XCTest

@testable import BitwardenShared

// MARK: - VaultEditFolderButtonViewInspectorTests

class VaultEditFolderButtonViewInspectorTests: BitwardenTestCase {
    /// The menu entry of a folder the user created reports the folder.
    @MainActor
    func test_button_userFolder() throws {
        let item = VaultListItem(
            id: "folder-1",
            itemType: .group(.folder(id: "folder-1", name: "Test Folder"), 2),
        )
        var edited: VaultListItem?
        let subject = VaultEditFolderButton(item: item) { edited = $0 }

        try subject.inspect().find(button: Localizations.editFolder).tap()

        XCTAssertEqual(edited, item)
    }

    /// "No folder" has no edit entry.
    @MainActor
    func test_button_noFolder() {
        let item = VaultListItem(id: "fixed", itemType: .group(.noFolder, 2))
        let subject = VaultEditFolderButton(item: item) { _ in }

        XCTAssertThrowsError(try subject.inspect().find(button: Localizations.editFolder))
    }
}
