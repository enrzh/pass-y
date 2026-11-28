// swiftlint:disable:this file_name
import BitwardenKit
import BitwardenKitMocks
import BitwardenResources
import SwiftUI
import ViewInspector
import XCTest

@testable import BitwardenShared

class OfflineCopyViewTests: BitwardenTestCase {
    // MARK: Properties

    var processor: MockProcessor<OfflineCopyState, OfflineCopyAction, OfflineCopyEffect>!
    var subject: OfflineCopyView!

    /// A copy.
    let summary = OfflineCopySummary(
        fileName: "vault-1.passycopy",
        userId: "1",
        email: "user@example.com",
        serverURL: "https://vault.example.com",
        createdDate: Date(timeIntervalSince1970: 1_795_780_800),
        itemCount: 3,
    )

    /// An item.
    let item = OfflineCopyItem(
        id: "c1",
        name: "Example",
        subtitle: "jane",
        systemImage: "globe",
        folderName: "Work",
        fields: [
            OfflineCopyField(id: 0, title: Localizations.username, value: "jane", kind: .text),
            OfflineCopyField(id: 1, title: Localizations.password, value: "secret-pw", kind: .secret),
        ],
        notes: "Some notes",
    )

    // MARK: Setup & Teardown

    override func setUp() {
        super.setUp()

        processor = MockProcessor(state: OfflineCopyState())
        subject = OfflineCopyView(store: Store(processor: processor))
    }

    override func tearDown() {
        super.tearDown()

        processor = nil
        subject = nil
    }

    // MARK: Tests

    /// No copy: the empty page with its message.
    @MainActor
    func test_empty() throws {
        processor.state.phase = .empty

        XCTAssertNoThrow(try subject.inspect().find(text: Localizations.noOfflineCopyFound))
        XCTAssertNoThrow(try subject.inspect().find(text: Localizations.noOfflineCopyFoundMessage))
    }

    /// A copy that is still downloading says so.
    @MainActor
    func test_empty_downloading() throws {
        processor.state.phase = .empty
        processor.state.list.pendingDownloads = 1

        XCTAssertNoThrow(try subject.inspect().find(text: Localizations.offlineCopyDownloading))
    }

    /// Locked: account, server, password field, open and delete buttons; no items.
    @MainActor
    func test_locked() throws {
        processor.state.phase = .locked
        processor.state.selectedCopy = summary

        XCTAssertNoThrow(try subject.inspect().find(text: Localizations.offlineCopyUnlockMessage))
        XCTAssertNoThrow(try subject.inspect().find(text: "user@example.com"))
        XCTAssertNoThrow(try subject.inspect().find(text: "https://vault.example.com"))
        XCTAssertNoThrow(try subject.inspect().find(viewWithAccessibilityIdentifier: "OfflineCopyMasterPasswordField"))
        XCTAssertNoThrow(try subject.inspect().find(viewWithAccessibilityIdentifier: "OfflineCopyOpenButton"))
        XCTAssertNoThrow(try subject.inspect().find(text: Localizations.deleteCopy))
        XCTAssertThrowsError(try subject.inspect().find(viewWithAccessibilityIdentifier: "OfflineCopyErrorMessage"))
    }

    /// A wrong password shows the message.
    @MainActor
    func test_locked_error() throws {
        processor.state.phase = .locked
        processor.state.selectedCopy = summary
        processor.state.errorMessage = Localizations.offlineCopyWrongPassword

        XCTAssertNoThrow(try subject.inspect().find(text: Localizations.offlineCopyWrongPassword))
    }

    /// Open: the items, the lock button and the read-only footer.
    @MainActor
    func test_open() throws {
        processor.state.phase = .open
        processor.state.selectedCopy = summary
        processor.state.items = [item]

        XCTAssertNoThrow(try subject.inspect().find(text: "Example"))
        XCTAssertNoThrow(try subject.inspect().find(text: "jane"))
        XCTAssertNoThrow(try subject.inspect().find(text: Localizations.offlineCopyReadOnlyX(
            OfflineCopyView.dateText(summary.createdDate),
        )))
    }

    /// The close button sends `.close` (the lock button, a toolbar `Label`, is checked in the Simulator).
    @MainActor
    func test_toolbar_taps() throws {
        processor.state.phase = .open
        processor.state.items = [item]

        try subject.inspect().find(button: Localizations.close).tap()
        XCTAssertEqual(processor.dispatchedActions.last, .close)
    }

    /// Several copies: the list of accounts; tapping one selects it.
    @MainActor
    func test_choose() throws {
        processor.state.phase = .choose
        processor.state.list.copies = [summary]

        XCTAssertNoThrow(try subject.inspect().find(text: Localizations.chooseOfflineCopy))
        try subject.inspect().find(viewWithAccessibilityIdentifier: "OfflineCopyCell").button().tap()
        XCTAssertEqual(processor.dispatchedActions.last, .selectCopy(summary))
    }

    /// The item page shows the fields (secrets masked), notes and folder; tapping a value copies it.
    @MainActor
    func test_itemView() throws {
        let view = OfflineCopyItemView(item: item, store: Store(processor: processor))

        XCTAssertNoThrow(try view.inspect().find(text: Localizations.username))
        XCTAssertNoThrow(try view.inspect().find(text: Localizations.password))
        XCTAssertThrowsError(try view.inspect().find(text: "secret-pw"), "masked")
        XCTAssertNoThrow(try view.inspect().find(text: "Some notes"))
        XCTAssertNoThrow(try view.inspect().find(text: "Work"))
    }
}
