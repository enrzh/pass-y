// swiftlint:disable:this file_name
import BitwardenKit
import BitwardenKitMocks
import BitwardenResources
import BitwardenSdk
import ViewInspector
import XCTest

@testable import BitwardenShared
@testable import BitwardenSharedMocks

// MARK: - VaultGroupViewTests

class VaultGroupViewTests: BitwardenTestCase {
    // MARK: Properties

    var processor: MockProcessor<VaultGroupState, VaultGroupAction, VaultGroupEffect>!
    var subject: VaultGroupView!
    var timeProvider: MockTimeProvider!

    // MARK: Setup & Teardown

    override func setUp() {
        super.setUp()
        processor = MockProcessor(
            state: VaultGroupState(
                itemTypesUserCanCreate: CipherType.canCreateCases,
                searchVaultFilterType: .allVaults,
                vaultFilterType: .allVaults,
            ),
        )
        timeProvider = MockTimeProvider(.mockTime(Date(year: 2023, month: 12, day: 31)))
        subject = VaultGroupView(
            store: Store(processor: processor),
            timeProvider: timeProvider,
        )
    }

    override func tearDown() {
        super.tearDown()
        processor = nil
        subject = nil
        timeProvider = nil
    }

    // MARK: Tests

    /// "N Items" is the navigation subtitle; there is no extra count row in the list.
    @MainActor
    func test_itemCount_noCountRow() throws {
        processor.state.loadingState = .data([
            VaultListSection(
                id: "1",
                items: [try XCTUnwrap(VaultListItem(cipherListView: .fixture(id: "1", name: "A")))],
                name: "Items",
            ),
        ])
        XCTAssertThrowsError(try subject.inspect().find(viewWithAccessibilityIdentifier: "ItemCountHeader"))
    }

    /// Tapping the add item button dispatches the `.addItemPressed` action.
    @MainActor
    func test_addItemEmptyStateButton_tap() throws {
        processor.state.loadingState = .data([])
        let button = try subject.inspect().find(button: Localizations.addLogin)
        try button.tap()
        XCTAssertEqual(processor.dispatchedActions.last, .addItemPressed(nil))
    }

    /// Tapping an item in the add item menu dispatches the `.addItemPressed` action.
    @MainActor
    func test_addItemEmptyStateButton_hidden_restrictItemPolicy_enabled() throws {
        processor.state.loadingState = .data([])
        processor.state.group = .card
        processor.state.itemTypesUserCanCreate = [.login, .identity, .secureNote]
        XCTAssertThrowsError(try subject.inspect().find(button: Localizations.addCard))
    }

    /// Add item floating action button is hidden when in card group and restrict item policy is enabled.
    @MainActor
    func test_addItemFloatingActionButton_hidden_restrictItemPolicy_enabled() async throws {
        processor.state.loadingState = .data([])
        processor.state.group = .card
        processor.state.itemTypesUserCanCreate = [.login, .identity, .secureNote]

        XCTAssertThrowsError(
            try subject.inspect().find(
                floatingActionButtonWithAccessibilityIdentifier: "AddItemFloatingActionButton",
            ),
        )
    }

    /// Tapping an item in the add item menu dispatches the `.addItemPressed` action.
    @MainActor
    func test_addItemMenuEmptyState_tap() throws {
        processor.state.loadingState = .data([])
        processor.state.group = .folder(id: "1", name: "Folder")
        let button = try subject.inspect()
            .find(viewWithAccessibilityIdentifier: "AddItemButton")
            .find(button: Localizations.typeSecureNote)
        try button.tap()
        XCTAssertEqual(processor.dispatchedActions.last, .addItemPressed(.secureNote))
    }

    /// Shows the trash with one item.
    @MainActor
    private func setUpTrash() -> VaultListItem {
        let item = VaultListItem.fixture(cipherListView: .fixture(id: "1", name: "Item", deletedDate: .now))
        processor.state.group = .trash
        processor.state.loadingState = .data([VaultListSection(id: "Items", items: [item], name: Localizations.items)])
        return item
    }

    /// The long-press menu of an item in the trash: Restore, Archive and Delete permanently, in this order.
    @MainActor
    func test_trashItem_contextMenu() throws {
        let item = setUpTrash()
        var pressed = [String]()
        let menu = try VaultItemOptionsMenuContent(
            kinds: item.moreOptionsActionKinds(hasPremium: true),
            item: item,
            onSelect: { pressed.append("\($0)") },
            onDelete: { pressed.append("delete") },
            onTrashAction: { pressed.append("\($0)") },
        ).inspect()

        try menu.find(button: Localizations.restore).tap()
        try menu.find(button: Localizations.archive).tap()
        try menu.find(button: Localizations.view).tap()
        try menu.find(button: Localizations.deletePermanently).tap()

        XCTAssertEqual(pressed, ["restore", "archive", "view", "delete"])
        XCTAssertThrowsError(try menu.find(button: Localizations.delete))
    }

    /// The menu handlers of a row in the trash reach the processor (ViewInspector cannot open the context menu itself).
    @MainActor
    func test_trashItem_contextMenu_effects() throws {
        let item = setUpTrash()
        let row = try subject.inspect().find(VaultListItemRowView.self).actualView()
        let onTrashAction = try XCTUnwrap(row.onTrashAction)

        onTrashAction(.restore)
        waitFor(processor.effects.last == .restoreItems([item]))
        onTrashAction(.archive)
        waitFor(processor.effects.last == .archiveItems([item]))
        try XCTUnwrap(row.onDelete)()
        waitFor(processor.effects.last == .deleteItems([item]))
    }

    /// The swipe buttons of an item and what they report.
    @MainActor
    private func swipeActions(
        for item: VaultListItem,
        pressed: @escaping (String) -> Void = { _ in },
    ) -> VaultRowSwipeActionsContent {
        VaultRowSwipeActionsContent(
            item: item,
            hasPremium: true,
            delete: { pressed("delete") },
            perform: { pressed("\($0)") },
            trashAction: { pressed("\($0)") },
        )
    }

    /// The swipe actions in the trash: Delete, and a More menu with the entries of the long-press menu.
    @MainActor
    func test_trashItem_swipeActions() throws {
        var pressed = [String]()
        let content = try swipeActions(for: setUpTrash()) { pressed.append($0) }.inspect()
        let more = try content.find(ViewType.Menu.self)
        try more.find(button: Localizations.restore).tap()
        try more.find(button: Localizations.archive).tap()
        try more.find(button: Localizations.deletePermanently).tap()
        try content.find(button: Localizations.delete).tap()
        XCTAssertEqual(pressed, ["restore", "archive", "delete", "delete"])
    }

    /// Without the delete permission neither the swipe button, the More menu nor the long-press handler offers a delete,
    /// in and outside the trash; without the restore permission there is no Restore and no Archive in the trash.
    @MainActor
    func test_swipeActions_permissions() throws {
        for deletedDate in [nil, Date.now] {
            let item = VaultListItem.fixture(cipherListView: .fixture(
                id: "1",
                name: "Item",
                permissions: CipherPermissions(delete: false, restore: false),
                deletedDate: deletedDate,
            ))
            let content = try swipeActions(for: item).inspect()
            XCTAssertThrowsError(try content.find(button: Localizations.delete))
            XCTAssertThrowsError(try content.find(button: Localizations.deletePermanently))
            XCTAssertThrowsError(try content.find(button: Localizations.restore))
            if deletedDate != nil { XCTAssertThrowsError(try content.find(button: Localizations.archive)) }

            processor.state.loadingState = .data([VaultListSection(id: "Items", items: [item], name: "Items")])
            XCTAssertNil(try subject.inspect().find(VaultListItemRowView.self).actualView().onDelete)
        }
    }

    /// Outside the trash the More menu has no delete of its own (the swipe button is beside it).
    @MainActor
    func test_item_swipeActions() throws {
        let content = try swipeActions(for: .fixture(cipherListView: .fixture(id: "1", name: "Item"))).inspect()
        XCTAssertNoThrow(try content.find(button: Localizations.delete))
        XCTAssertThrowsError(try content.find(ViewType.Menu.self).find(button: Localizations.delete))
        XCTAssertThrowsError(try content.find(button: Localizations.deletePermanently))
    }

    /// The Select mode buttons are disabled for a selection the user has no permission for.
    @MainActor
    func test_selectModeButtons_permissions() throws {
        let buttons = PassYSelectModeButtons(
            isSelecting: true, selectionIsEmpty: false, canDelete: false, canRestore: false, canArchive: false,
            folders: [], move: { _ in }, restore: {}, archive: {}, delete: {}, toggle: {},
        )
        for identifier in ["SelectRestoreButton", "SelectArchiveButton", "SelectDeleteButton"] {
            XCTAssertTrue(
                try buttons.inspect().find(viewWithAccessibilityIdentifier: identifier).button().isDisabled(),
                identifier,
            )
        }
    }

    /// Outside the trash the menu has no Restore and a plain Delete.
    @MainActor
    func test_item_contextMenu_noTrashActions() throws {
        let item = VaultListItem.fixture(cipherListView: .fixture(id: "1", name: "Item"))
        let menu = try VaultItemOptionsMenuContent(
            kinds: item.moreOptionsActionKinds(hasPremium: true),
            item: item,
            onSelect: { _ in },
            onDelete: {},
            onTrashAction: { _ in },
        ).inspect()
        XCTAssertThrowsError(try menu.find(button: Localizations.restore))
        XCTAssertThrowsError(try menu.find(button: Localizations.deletePermanently))
        XCTAssertNoThrow(try menu.find(button: Localizations.delete))
    }

    /// The Select mode buttons of the trash: Restore, Archive and Delete, no Move; disabled without a selection.
    @MainActor
    func test_selectModeButtons_trash() throws {
        var pressed = [String]()
        func buttons(selectionIsEmpty: Bool) -> PassYSelectModeButtons {
            PassYSelectModeButtons(
                isSelecting: true,
                selectionIsEmpty: selectionIsEmpty,
                showsMove: false,
                folders: [],
                move: { _ in pressed.append("move") },
                restore: { pressed.append("restore") },
                archive: { pressed.append("archive") },
                delete: { pressed.append("delete") },
                toggle: { pressed.append("toggle") },
            )
        }
        let identifiers = ["SelectRestoreButton", "SelectArchiveButton", "SelectDeleteButton"]
        for identifier in identifiers {
            let enabled = try buttons(selectionIsEmpty: false).inspect()
                .find(viewWithAccessibilityIdentifier: identifier).button()
            try enabled.tap()
            let disabled = try buttons(selectionIsEmpty: true).inspect()
                .find(viewWithAccessibilityIdentifier: identifier).button()
            XCTAssertTrue(disabled.isDisabled())
        }
        XCTAssertEqual(pressed, ["restore", "archive", "delete"])
        XCTAssertThrowsError(
            try buttons(selectionIsEmpty: false).inspect().find(viewWithAccessibilityIdentifier: "SelectMoveButton"),
        )
    }

    /// Tapping a vault item dispatches the `.itemPressed` effect.
    @MainActor
    func test_vaultItem_tap() throws {
        let item = VaultListItem.fixture(cipherListView: .fixture(name: "Item"))
        let section = VaultListSection(id: "Items", items: [item], name: Localizations.items)
        processor.state.loadingState = .data([section])
        // The row button is the button around the item name (not a swipe or menu button).
        let button = try subject.inspect().find(text: "Item").find(ViewType.Button.self, relation: .parent)
        try button.tap()
        waitFor(processor.effects.last == .itemPressed(item))
        XCTAssertEqual(processor.effects.last, .itemPressed(item))
    }

    /// Tapping the vault item copy totp button dispatches the `.copyTOTPCode` action.
    @MainActor
    func test_vaultItem_copyTOTPButton_tap() throws {
        processor.state.loadingState = .data(
            [
                VaultListSection(
                    id: "Items",
                    items: [
                        .fixtureTOTP(
                            totp: .fixture(
                                timeProvider: timeProvider,
                            ),
                        ),
                    ],
                    name: Localizations.items,
                ),
            ],
        )
        // PassYDesign: a tap on a code row copies (no separate copy button).
        let button = try subject.inspect().find(buttonWithAccessibilityIdentifier: "VaultListItemRowButton")
        try button.tap()
        waitFor(!processor.dispatchedActions.isEmpty)
        XCTAssertEqual(processor.dispatchedActions.last, .copyTOTPCode("123456"))
    }

    /// ui-r6: list rows have a disclosure chevron and no "..." button; the options live in the context menu and
    /// the swipe actions.
    @MainActor
    func test_vaultItem_noMoreButton_hasChevron() throws {
        let item = VaultListItem.fixture()
        let section = VaultListSection(id: "Items", items: [item], name: Localizations.items)
        processor.state.loadingState = .data([section])
        XCTAssertThrowsError(try subject.inspect().find(asyncButtonWithAccessibilityLabel: Localizations.moreOptions))
        XCTAssertNoThrow(try subject.inspect().find(viewWithAccessibilityIdentifier: "CipherDisclosureChevron"))
    }

    /// ui-r8: the identifier `VaultListItemRowButton` (used by the UI tests and VoiceOver users of the identifier) sits
    /// on the tappable row button of the group list, the item name stays its label, and a tap reaches the processor.
    @MainActor
    func test_vaultItem_rowButtonKeepsIdentifierAndLabel() throws {
        let item = VaultListItem.fixture(cipherListView: .fixture(name: "Item"))
        processor.state.loadingState = .data([VaultListSection(id: "Items", items: [item], name: Localizations.items)])
        let button = try subject.inspect().find(text: "Item").find(ViewType.Button.self, relation: .parent)
        XCTAssertEqual(try button.accessibilityIdentifier(), "VaultListItemRowButton")
        try button.tap()
        waitFor(processor.effects.last == .itemPressed(item))
        XCTAssertEqual(processor.effects.last, .itemPressed(item))
    }

    /// ui-r8: a folder row of the group list has the same identifier and hit area.
    @MainActor
    func test_folderRow_keepsIdentifier() throws {
        let folder = VaultListItem.fixtureGroup(group: .folder(id: "1", name: "Folder"), count: 2)
        processor.state.loadingState = .data([VaultListSection(id: "Items", items: [folder], name: Localizations.items)])
        XCTAssertNoThrow(try subject.inspect().find(buttonWithAccessibilityIdentifier: "VaultListItemRowButton"))
    }
}
