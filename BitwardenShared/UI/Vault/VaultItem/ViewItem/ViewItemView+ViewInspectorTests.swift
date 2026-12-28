// swiftlint:disable:this file_name
import BitwardenKit
import BitwardenKitMocks
import BitwardenResources
import BitwardenSdk
import SwiftUI
import ViewInspector
import XCTest

// swiftlint:disable file_length

@testable import BitwardenShared
@testable import BitwardenSharedMocks

// MARK: - ViewItemViewTests

class ViewItemViewTests: BitwardenTestCase { // swiftlint:disable:this type_body_length
    // MARK: Properties

    var mockPresentTime = Date(year: 2023, month: 12, day: 31, minute: 0, second: 41)
    var timeProvider: TimeProvider!
    var processor: MockProcessor<ViewItemState, ViewItemAction, ViewItemEffect>!
    var subject: ViewItemView!

    // MARK: Setup & Teardown

    override func setUp() {
        super.setUp()
        let state = ViewItemState()
        processor = MockProcessor(state: state)
        let store = Store(processor: processor)
        timeProvider = MockTimeProvider(.mockTime(mockPresentTime))
        subject = ViewItemView(store: store, timeProvider: timeProvider)
    }

    override func tearDown() {
        super.tearDown()
        processor = nil
        subject = nil
        timeProvider = nil
    }

    // MARK: Tests

    /// Tapping the check password button dispatches the `.checkPasswordPressed` action.
    @MainActor
    func test_checkPasswordButton_tap() async throws {
        let loginState = CipherItemState(
            existing: .loginFixture(
                login: .fixture(
                    password: "password",
                ),
                name: "Name",
                revisionDate: Date(),
            ),
            hasPremium: true,
        )!
        processor.state.loadingState = .data(loginState)
        let button = try subject.inspect().find(passYInlineButtonRow: Localizations.checkPasswordForDataBreaches)
        await button.perform()
        XCTAssertEqual(processor.effects.last, .checkPasswordPressed)
    }

    /// ui-r6 (Apple style): the login rows have no copy icon; copying is a tap on the row or the context menu.
    @MainActor
    func test_loginRows_haveNoCopyIcons() throws {
        let loginState = CipherItemState(
            existing: .loginFixture(
                login: .fixture(password: "password", username: "username"),
                name: "Name",
                revisionDate: Date(),
            ),
            hasPremium: true,
        )!
        processor.state.loadingState = .data(loginState)
        XCTAssertThrowsError(try subject.inspect().find(viewWithAccessibilityIdentifier: "LoginCopyUsernameButton"))
        XCTAssertThrowsError(try subject.inspect().find(viewWithAccessibilityIdentifier: "LoginCopyPasswordButton"))
        // PassYDesign forms: the password has an eye button (no copy icons).
        XCTAssertNoThrow(try subject.inspect().find(viewWithAccessibilityIdentifier: "ShowLoginPasswordButton"))
    }

    /// Tapping the username row itself (not only the copy icon) copies the username.
    @MainActor
    func test_usernameRow_tapToCopy() throws {
        let loginState = CipherItemState(
            existing: .loginFixture(
                login: .fixture(
                    username: "username",
                ),
                name: "Name",
                revisionDate: Date(),
            ),
            hasPremium: true,
        )!
        processor.state.loadingState = .data(loginState)
        let value = try subject.inspect().find(viewWithAccessibilityIdentifier: "LoginUsernameEntry")
        // The tap gesture sits on the row container: walk up from the value text until one handles it.
        var node = try value.parent()
        var tapped = false
        for _ in 0 ..< 12 where !tapped {
            if (try? node.callOnTapGesture()) != nil { tapped = true } else if let next = try? node.parent() { node = next } else { break }
        }
        XCTAssertTrue(tapped, "no ancestor of the username value handles a tap")
        XCTAssertTrue(processor.dispatchedActions.contains(.copyPressed(value: "username", field: .username)))
    }

    /// Tapping the password row copies the password.
    @MainActor
    func test_passwordRow_tapToCopy() throws {
        let loginState = CipherItemState(
            existing: .loginFixture(
                login: .fixture(password: "password"),
                revisionDate: Date(),
            ),
            hasPremium: true,
        )!
        processor.state.loadingState = .data(loginState)
        let value = try subject.inspect().find(viewWithAccessibilityIdentifier: "LoginPasswordEntry")
        var node = try value.parent()
        var tapped = false
        for _ in 0 ..< 12 where !tapped {
            if (try? node.callOnTapGesture()) != nil { tapped = true } else if let next = try? node.parent() { node = next } else { break }
        }
        XCTAssertTrue(tapped, "no ancestor of the password value handles a tap")
        XCTAssertTrue(processor.dispatchedActions.contains(.copyPressed(value: "password", field: .password)))
    }

    /// Tapping the copy uri button dispatches the `.copyPressed` action along with the uri.
    @MainActor
    func test_copyUriButton_tap() throws {
        let loginState = CipherItemState(
            existing: .loginFixture(
                login: .fixture(
                    uris: [
                        .fixture(uri: "www.example.com", match: nil),
                    ],
                ),
                name: "Name",
                revisionDate: Date(),
            ),
            hasPremium: true,
        )!
        processor.state.loadingState = .data(loginState)
        try subject.inspect().tapPassYCopyRow(valueIdentifier: "LoginUriEntry")
        XCTAssertTrue(processor.dispatchedActions.contains(.copyPressed(value: "www.example.com", field: .uri)))
    }

    /// Tapping the copy notes button dispatches the `.copyPressed` action along with the notes.
    @MainActor
    func test_copyNotesButton_tap() throws {
        let loginState = CipherItemState(
            existing: .loginFixture(
                name: "Name",
                notes: "Notes",
                revisionDate: Date(),
            ),
            hasPremium: true,
        )!
        processor.state.loadingState = .data(loginState)
        let button = try subject.inspect().find(buttonWithAccessibilityIdentifier: "CopyNotesButton")
        try button.tap()
        XCTAssertEqual(processor.dispatchedActions, [.copyPressed(value: "Notes", field: .notes)])
    }

    /// The system Copy command sends only the selected UTF-16 range, including line breaks.
    @MainActor
    func test_copyNotes_selection() throws {
        var state = loginState()
        let selection = "Grüße 👩‍🚀\n你好"
        state.notes = "🌙 Before \(selection) after"
        processor.state.loadingState = .data(state)
        let view = try subject.inspect().find(SelectableNotesView.self).actualView()
        let textView = view.makeTextView()
        view.update(textView)
        textView.selectedRange = (state.notes as NSString).range(of: selection)

        textView.copy(nil)

        XCTAssertEqual(processor.dispatchedActions, [.copyPressed(value: selection, field: .notes)])
    }

    /// Disjoint ranges can arrive in visual order. Never copy the text between them.
    @MainActor
    func test_copyNotes_disjointRanges() {
        var copies = [String]()
        let view = SelectableNotesView(notes: "🌙 אב private גד") { copies.append($0) }
        let textView = view.makeTextView()
        view.update(textView)
        let source = view.notes as NSString

        textView.copySelection([source.range(of: "גד"), source.range(of: "אב")])

        XCTAssertEqual(copies, ["אבגד"])
    }

    /// The edit menu and responder chain must both exclude other ways to send the selection.
    @MainActor
    func test_notes_restrictsActions() throws {
        let view = SelectableNotesView(notes: "First second") { _ in }
        let textView = view.makeTextView()
        view.update(textView)
        textView.selectedRange = NSRange(location: 0, length: 5)
        let allowed = [
            UICommand(title: "Copy", action: #selector(UIResponderStandardEditActions.copy(_:))),
            UICommand(title: "Select", action: #selector(UIResponderStandardEditActions.select(_:))),
            UICommand(title: "Select All", action: #selector(UIResponderStandardEditActions.selectAll(_:))),
        ]
        let blocked = ["_share:", "_lookup:", "_translate:", "_searchWeb:", "cut:", "paste:"]
        for name in blocked {
            XCTAssertFalse(textView.canPerformAction(NSSelectorFromString(name), withSender: nil), name)
        }
        let commands = blocked.map { UICommand(title: $0, action: NSSelectorFromString($0)) }
        let menu = try XCTUnwrap(textView.delegate?.textView?(
            textView,
            editMenuForTextIn: textView.selectedRange,
            suggestedActions: [
                UIMenu(children: commands + allowed),
                UIAction(title: "Share") { _ in },
            ],
        ))
        XCTAssertEqual(menu.children.map(\.title), ["Copy", "Select", "Select All"])
    }

    @MainActor
    func test_notes_disablesDragAndWritingTools() {
        let textView = SelectableNotesView(notes: "First") { _ in }.makeTextView()
        XCTAssertFalse(textView.textDragInteraction?.isEnabled ?? false)
        XCTAssertEqual(textView.writingToolsBehavior, .none)
    }

    @MainActor
    func test_notes_updatesCanonicallyEquivalentText() {
        let view = SelectableNotesView(notes: "Caf\u{E9}") { _ in }
        let textView = view.makeTextView()
        view.update(textView)
        let updated = SelectableNotesView(notes: "Cafe\u{301}") { _ in }

        updated.update(textView)

        XCTAssertEqual(Array(textView.text.utf16), Array(updated.notes.utf16))
    }

    /// An insertion point alone must never copy the whole note.
    @MainActor
    func test_copyNotes_emptySelection() throws {
        processor.state.loadingState = .data(loginState())
        let view = try subject.inspect().find(SelectableNotesView.self).actualView()
        let textView = view.makeTextView()
        view.update(textView)
        textView.selectedRange = NSRange(location: 2, length: 0)

        textView.copy(nil)

        XCTAssertTrue(processor.dispatchedActions.isEmpty)
    }

    /// Unrelated state updates preserve the current selection.
    @MainActor
    func test_notes_updatePreservesSelection() {
        let view = SelectableNotesView(notes: "First second") { _ in }
        let textView = view.makeTextView()
        view.update(textView)
        let selection = NSRange(location: 6, length: 6)
        textView.selectedRange = selection

        view.update(textView)

        XCTAssertEqual(textView.selectedRange, selection)
    }

    /// The list row grows with wrapped lines and larger Dynamic Type sizes.
    @MainActor
    func test_notes_heightGrowsWithTextAndFont() {
        let view = SelectableNotesView(notes: "First") { _ in }
        let textView = view.makeTextView()
        view.update(textView)
        XCTAssertTrue(textView.adjustsFontForContentSizeCategory)
        XCTAssertFalse(textView.isScrollEnabled)
        textView.font = .preferredFont(
            forTextStyle: .body,
            compatibleWith: .init(preferredContentSizeCategory: .large),
        )
        let shortHeight = view.fittingSize(for: textView, width: 180).height

        let longer = SelectableNotesView(notes: String(repeating: "First second ", count: 10)) { _ in }
        longer.update(textView)
        let wrappedHeight = longer.fittingSize(for: textView, width: 180).height
        XCTAssertGreaterThan(wrappedHeight, shortHeight)

        textView.font = .preferredFont(
            forTextStyle: .body,
            compatibleWith: .init(preferredContentSizeCategory: .accessibilityLarge),
        )
        XCTAssertGreaterThan(longer.fittingSize(for: textView, width: 180).height, wrappedHeight)
    }

    /// Tapping the dismiss button dispatches the `.dismissPressed` action.
    @MainActor
    func test_dismissButton_tap() throws {
        let button = try subject.inspect().findCloseToolbarButton()
        try button.tap()
        XCTAssertEqual(processor.dispatchedActions.last, .dismissPressed)
    }

    /// Tapping the download attachment button dispatches the `.downloadAttachment(_)` action.
    @MainActor
    func test_downloadAttachmentButton_tap() throws {
        let state = try XCTUnwrap(CipherItemState(
            existing: .fixture(attachments: [.fixture(id: "2")]),
            hasPremium: true,
        ))
        processor.state.loadingState = .data(state)
        let button = try subject.inspect().find(buttonWithAccessibilityIdentifier: "CipherAttachment")
        try button.tap()
        XCTAssertEqual(processor.dispatchedActions.last, .downloadAttachment(.fixture(id: "2")))
    }

    /// Tapping the edit toolbar button dispatches the `.editPressed` action.`
    @MainActor
    func test_editToolbarButton() async throws {
        let fab = try subject.inspect().find(ViewType.Button.self) { view in
            try view.accessibilityIdentifier() == "EditItemButton"
        }
        try fab.tap()
        XCTAssertEqual(processor.dispatchedActions.last, .editPressed)
    }

    /// The edit toolbar button is hidden if the item has been deleted.
    @MainActor
    func test_editToolbarButton_hidden_cipherDeleted() async throws {
        processor.state.loadingState = .data(CipherItemState(existing: .fixture(deletedDate: .now), hasPremium: true)!)
        XCTAssertThrowsError(try subject.inspect().find(ViewType.Button.self) { view in
            try view.accessibilityIdentifier() == "EditItemButton"
        })
    }

    /// Tapping the password history button dispatches the `passwordHistoryPressed` action.
    @MainActor
    func test_passwordHistoryButton_tap() throws {
        processor.state.loadingState = .data(loginState())
        let button = try subject.inspect().find(buttonWithAccessibilityIdentifier: "PasswordHistoryButton")
        try button.tap()
        XCTAssertEqual(processor.dispatchedActions.last, .passwordHistoryPressed)
    }

    /// Tapping the copy name button dispatches the `.copyPressed` action with the name.
    @MainActor
    func test_copyNameButton_tap() throws {
        processor.state.loadingState = .data(identityState())
        try subject.inspect().tapPassYCopyRow(valueIdentifier: "ItemNameEntry")
        XCTAssertTrue(processor.dispatchedActions.contains(.copyPressed(
            value: "Dr First Middle Last",
            field: .identityName,
        )))
    }

    /// Tapping the copy identity username button dispatches the `.copyPressed` action with the identity username.
    @MainActor
    func test_copyIdentityUsernameButton_tap() throws {
        processor.state.loadingState = .data(identityState())
        try subject.inspect().tapPassYCopyRow(valueIdentifier: "IdentityUsernameEntry")
        XCTAssertTrue(processor.dispatchedActions.contains(.copyPressed(
            value: "userName",
            field: .username,
        )))
    }

    /// Tapping the copy company button dispatches the `.copyPressed` action with the company.
    @MainActor
    func test_copyCompanyButton_tap() throws {
        processor.state.loadingState = .data(identityState())
        try subject.inspect().tapPassYCopyRow(valueIdentifier: "IdentityCompanyEntry")
        XCTAssertTrue(processor.dispatchedActions.contains(.copyPressed(
            value: "Company name",
            field: .company,
        )))
    }

    /// Tapping the copy ssn button dispatches the `.copyPressed` action with the social security number.
    @MainActor
    func test_copySsnButton_tap() throws {
        processor.state.loadingState = .data(identityState())
        try subject.inspect().tapPassYCopyRow(valueIdentifier: "IdentitySsnEntry")
        XCTAssertTrue(processor.dispatchedActions.contains(.copyPressed(
            value: "12-345-6789",
            field: .socialSecurityNumber,
        )))
    }

    /// Tapping the copy passport number button dispatches the `.copyPressed` action with the passport number.
    @MainActor
    func test_copyPassportButton_tap() throws {
        processor.state.loadingState = .data(identityState())
        try subject.inspect().tapPassYCopyRow(valueIdentifier: "IdentityPassportNumberEntry")
        XCTAssertTrue(processor.dispatchedActions.contains(.copyPressed(
            value: "passport #",
            field: .passportNumber,
        )))
    }

    /// Tapping the copy license number button dispatches the `.copyPressed` action with the license number.
    @MainActor
    func test_copyLicenseNumberButton_tap() throws {
        processor.state.loadingState = .data(identityState())
        try subject.inspect().tapPassYCopyRow(valueIdentifier: "IdentityLicenseNumberEntry")
        XCTAssertTrue(processor.dispatchedActions.contains(.copyPressed(
            value: "license #",
            field: .licenseNumber,
        )))
    }

    /// Tapping the copy phone button dispatches the `.copyPressed` action with the phone.
    @MainActor
    func test_copyPhoneButton_tap() throws {
        processor.state.loadingState = .data(identityState())
        try subject.inspect().tapPassYCopyRow(valueIdentifier: "IdentityPhoneEntry")
        XCTAssertTrue(processor.dispatchedActions.contains(.copyPressed(
            value: "(123) 456-7890",
            field: .phone,
        )))
    }

    /// Tapping the copy email button dispatches the `.copyPressed` action with the email.
    @MainActor
    func test_copyEmailButton_tap() throws {
        processor.state.loadingState = .data(identityState())
        try subject.inspect().tapPassYCopyRow(valueIdentifier: "IdentityEmailEntry")
        XCTAssertTrue(processor.dispatchedActions.contains(.copyPressed(
            value: "hello@email.com",
            field: .email,
        )))
    }

    /// Tapping the copy fullAddress button dispatches the `.copyPressed` action with the full address.
    @MainActor
    func test_copyAddressButton_tap() throws {
        processor.state.loadingState = .data(identityState())
        try subject.inspect().tapPassYCopyRow(valueIdentifier: "IdentityAddressOneEntry")
        XCTAssertTrue(processor.dispatchedActions.contains(.copyPressed(
            value: "123 street\naddress2\naddress3\nCity, State, 1234\ncountry",
            field: .fullAddress,
        )))
    }

    /// Tapping the toggle to display multiple collections dispatches the `.toggleDisplayMultipleCollections` effect.
    @MainActor
    func test_toggleDisplayMultipleCollectionsButton_tap() async throws {
        var cipherState = loginState(collectionIds: ["1", "2"])
        cipherState.allUserCollections = [
            .fixture(id: "1"),
            .fixture(id: "2"),
            .fixture(id: "3"),
        ]
        cipherState.isShowingMultipleCollections = true
        processor.state.loadingState = .data(cipherState)
        let button = try subject.inspect().find(button: Localizations.showLess)
        try button.tap()
        try await waitForAsync { self.processor.effects.contains(.toggleDisplayMultipleCollections) }
        XCTAssertTrue(processor.effects.contains(.toggleDisplayMultipleCollections))
    }

    /// Tapping the "Premium subscription required" button dispatches the `.premiumSubscriptionRequiredTapped` action.
    @MainActor
    func test_premiumSubscriptionRequiredButton_tap() throws {
        processor.state.loadingState = .data(loginState(hasPremium: false))
        try subject.inspect().tapPassYCopyRow(valueIdentifier: "PremiumSubscriptionRequiredButton")
        XCTAssertEqual(processor.dispatchedActions.last, .premiumSubscriptionRequiredTapped)
    }

    // MARK: Snapshots

    func identityState() -> CipherItemState {
        var cipherState = CipherItemState(
            existing: .fixture(
                id: "1234",
                name: "identity example",
                type: .identity,
            ),
            hasPremium: true,
        )!
        cipherState.folderId = "1"
        cipherState.folders = [.custom(.fixture(id: "1", name: "Folder"))]
        cipherState.folderName = "Folder"
        cipherState.notes = "Notes"
        cipherState.updatedDate = Date(year: 2023, month: 11, day: 11, hour: 9, minute: 41)
        cipherState.identityState = .fixture(
            title: .custom(.dr),
            firstName: "First",
            lastName: "Last",
            middleName: "Middle",
            userName: "userName",
            company: "Company name",
            socialSecurityNumber: "12-345-6789",
            passportNumber: "passport #",
            licenseNumber: "license #",
            email: "hello@email.com",
            phone: "(123) 456-7890",
            address1: "123 street",
            address2: "address2",
            address3: "address3",
            cityOrTown: "City",
            state: "State",
            postalCode: "1234",
            country: "country",
        )
        return cipherState
    }

    func loginState( // swiftlint:disable:this function_body_length
        canViewPassword: Bool = true,
        collectionIds: [String] = ["1", "2"],
        isFavorite: Bool = false,
        isPasswordVisible: Bool = true,
        hasPremium: Bool = true,
        hasTotp: Bool = true,
    ) -> CipherItemState {
        var cipherState = CipherItemState(
            existing: .fixture(
                collectionIds: collectionIds,
                favorite: isFavorite,
                id: "fake-id",
            ),
            hasPremium: hasPremium,
        )!
        cipherState.accountHasPremium = hasPremium
        cipherState.allUserCollections = [
            .fixture(id: "1", name: "Collection 1"),
            .fixture(id: "2", name: "Collection 2"),
        ]
        cipherState.collectionIds = collectionIds
        cipherState.folderId = "1"
        cipherState.folders = [.custom(.fixture(id: "1", name: "Folder"))]
        cipherState.folderName = "Folder"
        cipherState.name = "Example"
        cipherState.notes = "Notes"
        cipherState.organizationName = "Organization"
        cipherState.updatedDate = Date(year: 2023, month: 11, day: 11, hour: 9, minute: 41)
        cipherState.loginState.canViewPassword = canViewPassword
        cipherState.loginState.fido2Credentials = [.fixture()]
        cipherState.loginState.isPasswordVisible = isPasswordVisible
        cipherState.loginState.password = "Password1234!"
        cipherState.loginState.passwordHistoryCount = 4
        cipherState.loginState.passwordUpdatedDate = Date(year: 2023, month: 11, day: 11, hour: 9, minute: 41)
        cipherState.loginState.username = "email@example.com"
        if hasTotp {
            cipherState.loginState.totpState = .init(
                authKeyModel: .init(authenticatorKey: .standardTotpKey),
                codeModel: .init(
                    code: "032823",
                    codeGenerationDate: Date(year: 2023, month: 12, day: 31, minute: 0, second: 33),
                    period: 30,
                ),
            )
        }
        cipherState.loginState.uris = [
            UriState(
                matchType: .custom(.startsWith),
                uri: "https://www.example.com",
            ),
            UriState(
                matchType: .custom(.exact),
                uri: "https://www.example.com/account/login",
            ),
        ]

        cipherState.customFieldsState.customFields = [
            CustomFieldState(
                linkedIdType: nil,
                name: "Text",
                type: .text,
                value: "Value",
            ),
            CustomFieldState(
                linkedIdType: nil,
                name: "Text empty",
                type: .text,
                value: nil,
            ),
            CustomFieldState(
                isPasswordVisible: false,
                linkedIdType: nil,
                name: "Hidden Hidden",
                type: .hidden,
                value: "pa$$w0rd",
            ),
            CustomFieldState(
                isPasswordVisible: true,
                linkedIdType: nil,
                name: "Hidden Shown",
                type: .hidden,
                value: "pa$$w0rd",
            ),
            CustomFieldState(
                linkedIdType: nil,
                name: "Boolean True",
                type: .boolean,
                value: "true",
            ),
            CustomFieldState(
                linkedIdType: nil,
                name: "Boolean False",
                type: .boolean,
                value: "false",
            ),
            CustomFieldState(
                linkedIdType: .loginUsername,
                name: "Linked",
                type: .linked,
                value: nil,
            ),
        ]
        return cipherState
    }

    // MARK: Private

    /// Creates a `CipherItemState` for an SSH key item.
    /// - Parameters:
    ///   - canViewPrivateKey: Whether the private key can be viewed.
    ///   - isPrivateKeyVisible: Whether the private key is visible
    /// - Returns: The `CipherItemState` for SSH key item.
    private func sshKeyCipherItemState(canViewPrivateKey: Bool, isPrivateKeyVisible: Bool) -> CipherItemState {
        var state = CipherItemState(
            existing: .fixture(
                id: "fake-id",
                type: .sshKey,
            ),
            hasPremium: true,
        )!
        state.name = "Example"
        state.type = .sshKey
        state.sshKeyState = SSHKeyItemState(
            canViewPrivateKey: canViewPrivateKey,
            isPrivateKeyVisible: isPrivateKeyVisible,
            privateKey: "ajsdfopij1ZXCVZXC12312QW",
            publicKey: "ssh-ed25519 AAAAA/asdjfoiwejrpo23323j23ASdfas",
            keyFingerprint: "SHA-256:2qwer233ADJOIq1adfweqe21321qw",
        )
        return state
    }
}
