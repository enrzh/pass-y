import BitwardenKit
import BitwardenResources
import SwiftUI

// MARK: - OfflineCopyView

/// The read-only iCloud offline copy viewer: pick a copy, enter the master password, browse and copy values.
///
struct OfflineCopyView: View {
    // MARK: Properties

    /// The store.
    @ObservedObject var store: Store<OfflineCopyState, OfflineCopyAction, OfflineCopyEffect>

    /// Whether the master password field has focus.
    @FocusState private var isPasswordFocused: Bool

    // MARK: View

    var body: some View {
        NavigationStack(path: store.binding(get: \.navigationPath, send: OfflineCopyAction.navigationPathChanged)) {
            content
                .navigationTitle(Localizations.offlineCopy)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(Localizations.close) { store.send(.close) }
                            .accessibilityIdentifier("OfflineCopyCloseButton")
                    }
                    if store.state.phase == .open {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button {
                                store.send(.lock)
                            } label: {
                                Label(Localizations.lock, systemImage: "lock")
                            }
                            .accessibilityIdentifier("OfflineCopyLockButton")
                        }
                    }
                }
                .navigationDestination(for: String.self) { id in
                    if let item = store.state.item(id: id) {
                        OfflineCopyItemView(item: item, store: store)
                    }
                }
        }
        .task { await store.perform(.appeared) }
        .toast(store.binding(get: \.toast, send: OfflineCopyAction.toastShown))
    }

    // MARK: Private Views

    /// The page of the current phase.
    @ViewBuilder private var content: some View {
        switch store.state.phase {
        case .loading:
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .passYGroupedBackground()
        case .empty:
            PassYEmptyState(
                Localizations.noOfflineCopyFound,
                systemImage: "icloud.slash",
                message: store.state.list.pendingDownloads > 0
                    ? Localizations.offlineCopyDownloading
                    : Localizations.noOfflineCopyFoundMessage,
                identifier: "OfflineCopyEmptyState",
            ) {
                AsyncButton(Localizations.tryAgain) { await store.perform(.refresh) }
                    .accessibilityIdentifier("OfflineCopyRefreshButton")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .passYGroupedBackground()
        case .choose:
            chooseList
        case .locked:
            lockedForm
        case .open:
            itemList
        }
    }

    /// The list of copies (more than one account).
    private var chooseList: some View {
        Form {
            Section {
                ForEach(store.state.list.copies) { copy in
                    PassYRow(
                        title: .init(text: copy.email, identifier: "OfflineCopyEmail"),
                        subtitles: [.make(copy.serverURL), .make(Self.savedText(copy))],
                        showsDisclosure: true,
                    ) {
                        PassYIconTile(systemImage: "icloud.fill", tint: .blue)
                    }
                    .passYRowButton(identifier: "OfflineCopyCell") { store.send(.selectCopy(copy)) }
                }
            } header: {
                Text(Localizations.chooseOfflineCopy)
            }
        }
    }

    /// The master password page of the picked copy.
    private var lockedForm: some View {
        Form {
            Section {
                PassYHeroHeader(
                    mark: .symbol("icloud.fill", .blue),
                    title: Localizations.offlineCopy,
                    message: Localizations.offlineCopyUnlockMessage,
                    titleIdentifier: "OfflineCopyTitle",
                )
            }
            .passYPlainListRow()

            if let copy = store.state.selectedCopy {
                Section {
                    PassYValueRow(Localizations.email, value: copy.email, identifier: "OfflineCopyAccount")
                    if let server = copy.serverURL {
                        PassYValueRow(Localizations.server, value: server)
                    }
                    PassYValueRow(Localizations.offlineCopySaved, value: Self.dateText(copy.createdDate))
                    PassYValueRow(Localizations.items, value: "\(copy.itemCount)")
                }
            }

            Section {
                PassYPasswordField(
                    Localizations.masterPassword,
                    text: store.binding(get: \.masterPassword, send: OfflineCopyAction.masterPasswordChanged),
                    isRevealed: store.state.isPasswordRevealed,
                    fieldIdentifier: "OfflineCopyMasterPasswordField",
                ) { store.send(.revealPasswordChanged($0)) }
                    .focused($isPasswordFocused)
                    .submitLabel(.go)
                    .onSubmit { Task { await store.perform(.open) } }
            } footer: {
                if let message = store.state.errorMessage {
                    Text(message)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("OfflineCopyErrorMessage")
                } else {
                    Text(Localizations.offlineCopyReadOnlyFooter)
                }
            }

            PassYActionStack {
                AsyncButton {
                    await store.perform(.open)
                } label: {
                    if store.state.isOpening {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                    } else {
                        Text(Localizations.openCopy)
                            .frame(maxWidth: .infinity)
                    }
                }
                .passYButtonStyle(.primary, fillsWidth: true)
                .disabled(!store.state.isOpenButtonEnabled)
                .accessibilityIdentifier("OfflineCopyOpenButton")

                if store.state.list.copies.count > 1 {
                    Button(Localizations.chooseOfflineCopy) { store.send(.chooseAnotherCopy) }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("OfflineCopyChooseButton")
                }

                AsyncButton(Localizations.deleteCopy, role: .destructive) {
                    await store.perform(.deleteCopyTapped)
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("OfflineCopyDeleteButton")
            }
        }
        .onAppear { isPasswordFocused = true }
    }

    /// The items of the open copy.
    private var itemList: some View {
        List {
            if store.state.undecryptableItemCount > 0 {
                Section {
                    Label(
                        Localizations.offlineCopyUndecryptableX("\(store.state.undecryptableItemCount)"),
                        systemImage: "exclamationmark.triangle.fill",
                    )
                    .foregroundStyle(.orange)
                }
            }
            Section {
                ForEach(store.state.filteredItems) { item in
                    NavigationLink(value: item.id) {
                        PassYRow(
                            title: .init(text: item.name, identifier: "OfflineCopyItemName"),
                            subtitles: [.make(item.subtitle), .make(item.folderName)],
                        ) {
                            PassYIconTile(systemImage: item.systemImage, tint: .accentColor)
                        }
                    }
                    .accessibilityIdentifier("OfflineCopyItemCell")
                }
            } footer: {
                if let copy = store.state.selectedCopy {
                    Text(Localizations.offlineCopyReadOnlyX(Self.dateText(copy.createdDate)))
                }
            }
        }
        .overlay {
            if store.state.filteredItems.isEmpty {
                PassYEmptyState(
                    store.state.items.isEmpty ? Localizations.noItems : Localizations.thereAreNoItemsThatMatchTheSearch,
                    systemImage: store.state.items.isEmpty ? "tray" : "magnifyingglass",
                )
                .passYEmptyListState()
            }
        }
        .searchable(
            text: store.binding(get: \.searchText, send: OfflineCopyAction.searchTextChanged),
            prompt: Localizations.search,
        )
        .task { await store.perform(.streamTotpCodes) }
    }

    // MARK: Helpers

    /// A date as shown in the viewer.
    static func dateText(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .shortened)
    }

    /// The "saved" line of a copy.
    static func savedText(_ copy: OfflineCopySummary) -> String {
        "\(Localizations.offlineCopySaved): \(dateText(copy.createdDate))"
    }
}

// MARK: - OfflineCopyItemView

/// The read-only page of one item of an open offline copy.
///
struct OfflineCopyItemView: View {
    // MARK: Properties

    /// The item.
    let item: OfflineCopyItem

    /// The viewer's store.
    @ObservedObject var store: Store<OfflineCopyState, OfflineCopyAction, OfflineCopyEffect>

    /// The revealed secret fields.
    @SwiftUI.State private var revealed = Set<Int>()

    // MARK: View

    var body: some View {
        Form {
            Section {
                ForEach(item.fields) { field in
                    row(for: field)
                }
            }
            if let notes = item.notes {
                Section(Localizations.notes) {
                    Text(notes)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("OfflineCopyNotes")
                }
            }
            if let folder = item.folderName {
                Section {
                    PassYValueRow(Localizations.folder, value: folder)
                }
            }
        }
        .navigationTitle(item.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: Private

    /// The row of a field.
    @ViewBuilder
    private func row(for field: OfflineCopyField) -> some View {
        switch field.kind {
        case .text, .website:
            PassYCopyRow(
                field.title,
                value: field.value,
                identifier: "OfflineCopyFieldValue",
                layout: field.value.count > 40 || field.value.contains("\n") ? .stacked : .inline,
            ) { store.send(.copyField(field)) }
        case .secret:
            PassYCopyRow(
                field.title,
                value: field.value,
                secret: .init(isRevealed: revealed.contains(field.id)) {
                    if revealed.contains(field.id) { revealed.remove(field.id) } else { revealed.insert(field.id) }
                },
                identifier: "OfflineCopySecretValue",
                layout: field.value.count > 40 ? .stacked : .inline,
            ) { store.send(.copyField(field)) }
        case .totp:
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let code = store.state.totpCodes[field.value]
                PassYCopyRow(
                    field.title,
                    value: code?.displayCode ?? "–",
                    identifier: "OfflineCopyTotpValue",
                    isMonospaced: true,
                    spellsOut: true,
                ) {
                    if let code {
                        Text("\(Self.secondsLeft(code, now: context.date)) s")
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                } copy: {
                    store.send(.copyField(field))
                }
            }
        }
    }

    /// The seconds until a code changes.
    static func secondsLeft(_ code: TOTPCodeModel, now: Date) -> Int {
        let period = max(Int(code.period), 1)
        return period - Int(now.timeIntervalSince1970) % period
    }
}
