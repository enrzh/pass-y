import BitwardenKit
import BitwardenResources
import SwiftUI

// MARK: - CustomizeView

/// The Customize screen ("Anpassen"): the device's layout preferences of the vault home, kept to one screen. It shows
/// a small live preview, the card colours and "Hide empty cards", and opens three pages for the longer lists: Cards
/// (every type and folder as a card or a folder row, and their order), Sections (shown, order, collapsed when opened)
/// and Rows (user names, icons, website icons, badges). A plain grouped list of system controls; it edits
/// `PassYLayoutStore` directly (local preferences only, no processor). Reached from Settings and from the long-press
/// menus of the home.
///
struct CustomizeView: View {
    // MARK: Types

    /// A page opened from the Customize screen.
    enum Page: Equatable {
        case cards
        case sections
        case rows
    }

    // MARK: Properties

    /// The preferences being edited.
    let layout: PassYLayoutStore

    /// The existing "Show website icons" setting (reused, not duplicated).
    let webIcons: PassYWebIconsSetting

    /// The folders of the vault (in memory while the screen is shown).
    var folders = PassYCustomizeFolders()

    /// Opens a page (the coordinator pushes it on the navigation stack).
    var open: (Page) -> Void = { _ in }

    // MARK: View

    var body: some View {
        List {
            Section {
                CustomizeHomePreview(layout: layout, folders: folders.elements)
                    .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
            }
            Section {
                HStack {
                    Text(Localizations.tileColors)
                    Spacer()
                    Picker(Localizations.tileColors, selection: binding(\.home.cardColors)) {
                        Text(Localizations.tileColorsColorful).tag(PassYLayoutPreferences.CardColors.colorful)
                        Text(Localizations.tileColorsFilled).tag(PassYLayoutPreferences.CardColors.filled)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    .accessibilityIdentifier("CustomizeCardColorsPicker")
                }
                Toggle(Localizations.hideEmptyCards, isOn: binding(\.home.hidesEmptyCards))
                    .accessibilityIdentifier("CustomizeHideEmptyCardsToggle")
            }
            Section {
                pageRow(Localizations.cards, value: cardsValue, page: .cards, id: "CustomizeCardsButton")
                pageRow(Localizations.homeSections, value: sectionsValue, page: .sections, id: "CustomizeSectionsButton")
                pageRow(Localizations.customizeRows, value: nil, page: .rows, id: "CustomizeRowsButton")
            } footer: {
                Text(Localizations.customizeDescription)
            }
            Section {
                Button(Localizations.resetToDefaults, role: .destructive) {
                    withAnimation { layout.reset() }
                }
                .disabled(layout.isDefault)
                .accessibilityIdentifier("CustomizeResetButton")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(Localizations.customize)
        .navigationBarTitleDisplayMode(.inline)
        .task { await webIcons.load() }
        .task { await folders.load() }
    }

    /// "8 of 14": cards out of all types and folders.
    private var cardsValue: String {
        let elements = layout.preferences.orderedElements(folders: folders.ids)
        let cards = elements.count { layout.preferences.isCard($0) }
        return Localizations.countOfTotal(cards, elements.count)
    }

    /// The number of shown sections.
    private var sectionsValue: String {
        String(layout.preferences.orderedSections.count { layout.preferences.isSectionVisible($0) })
    }

    /// A row that opens a page.
    private func pageRow(_ title: String, value: String?, page: Page, id: String) -> some View {
        Button {
            open(page)
        } label: {
            HStack {
                Text(title).foregroundStyle(Color.primary)
                Spacer()
                if let value {
                    Text(value).foregroundStyle(.secondary)
                }
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityIdentifier(id)
    }

    /// A binding to one preference.
    private func binding<Value>(_ keyPath: WritableKeyPath<PassYLayoutPreferences, Value>) -> Binding<Value> {
        layout.binding(keyPath)
    }

    /// The display name of a home section.
    static func sectionName(_ id: String) -> String {
        switch id {
        case PassYLayoutPreferences.recentlyUsedSectionId: Localizations.recentlyUsed
        case PassYLayoutPreferences.typeRowsSectionId: Localizations.types
        case "Favorites": Localizations.favorites
        case "Folders": Localizations.myFolders
        case "NoFolder": Localizations.folderNone
        case "Collections": Localizations.sharedFolders
        default: id
        }
    }
}

// MARK: - Reorder button

/// The Reorder / Done button of a Customize page (navigation bar): turns the drag handles on and off. Outside of
/// reorder mode rows cannot be moved, not even with a long press.
private struct CustomizeReorderButton: View {
    @Binding var isReordering: Bool

    var body: some View {
        Button(isReordering ? Localizations.done : Localizations.reorder) {
            withAnimation { isReordering.toggle() }
        }
        .fontWeight(isReordering ? .semibold : .regular)
        .accessibilityIdentifier("CustomizeReorderButton")
    }
}

// MARK: - CustomizeCardsView

/// Customize › Cards: every type and folder is a card (on) or a folder row (off); Reorder changes the order.
struct CustomizeCardsView: View {
    let layout: PassYLayoutStore

    var folders = PassYCustomizeFolders()

    /// Whether the drag handles are on.
    @SwiftUI.State var isReordering = false

    var body: some View {
        let elements = layout.preferences.orderedElements(folders: folders.ids)
        List {
            Section {
                ForEach(elements, id: \.self) { id in
                    Toggle(isOn: Binding(
                        get: { layout.preferences.isCard(id) },
                        set: { layout.preferences.setCard(id, $0) },
                    )) {
                        label(id)
                    }
                    .accessibilityIdentifier("CustomizeTileToggle_\(id)")
                }
                .onMove(perform: isReordering ? { source, destination in
                    layout.preferences.moveElements(folders: folders.ids, fromOffsets: source, toOffset: destination)
                } : nil)
            } footer: {
                Text(Localizations.cardsFooter)
            }
        }
        .listStyle(.insetGrouped)
        .environment(\.editMode, .constant(isReordering ? .active : .inactive))
        .navigationTitle(Localizations.cards)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { CustomizeReorderButton(isReordering: $isReordering) }
        }
        .task { await folders.load() }
    }

    /// The name and icon of a home element.
    @ViewBuilder
    private func label(_ id: String) -> some View {
        if let group = VaultListGroup(passYTileIdentifier: id) {
            Label {
                Text(group.name)
            } icon: {
                PassYIconTile(systemImage: group.tileSymbol, tint: group.tileColor, size: PassYDesign.IconSize.small)
            }
        } else {
            Label {
                Text(folders.name(of: id) ?? id)
            } icon: {
                PassYIconTile(systemImage: "folder.fill", tint: .blue, size: PassYDesign.IconSize.small)
            }
        }
    }
}

// MARK: - CustomizeSectionsView

/// Customize › Sections: one list for shown (switch), collapsed when the vault opens (chevron) and order (Reorder).
struct CustomizeSectionsView: View {
    let layout: PassYLayoutStore

    /// Whether the drag handles are on.
    @SwiftUI.State var isReordering = false

    var body: some View {
        List {
            Section {
                ForEach(layout.preferences.orderedSections, id: \.self) { id in
                    HStack(spacing: 12) {
                        collapseButton(id)
                        Toggle(CustomizeView.sectionName(id), isOn: Binding(
                            get: { layout.preferences.isSectionVisible(id) },
                            set: { layout.preferences.setSection(id, visible: $0) },
                        ))
                        .accessibilityIdentifier("CustomizeSectionToggle_\(id)")
                    }
                }
                .onMove(perform: isReordering ? { source, destination in
                    layout.preferences.moveSections(fromOffsets: source, toOffset: destination)
                } : nil)
            } footer: {
                Text(Localizations.homeSectionsFooter)
            }
        }
        .listStyle(.insetGrouped)
        .environment(\.editMode, .constant(isReordering ? .active : .inactive))
        .navigationTitle(Localizations.homeSections)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { CustomizeReorderButton(isReordering: $isReordering) }
        }
    }

    /// The chevron that marks a section as collapsed when the vault opens (pointing right) or open (down).
    private func collapseButton(_ id: String) -> some View {
        let collapsed = layout.home.collapsedSections.contains(id)
        return Button {
            layout.preferences.setSection(id, collapsed: !collapsed)
        } label: {
            Image(systemName: "chevron.right")
                .rotationEffect(.degrees(collapsed ? 0 : 90))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(collapsed ? Color.accentColor : Color.secondary)
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
                .animation(.snappy, value: collapsed)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Localizations.collapsedWhenOpened)
        .accessibilityValue(collapsed ? Localizations.on : Localizations.off)
        .accessibilityIdentifier("CustomizeSectionCollapsed_\(id)")
    }
}

// MARK: - CustomizeRowsView

/// Customize › Rows: what a list row shows (user name, icon, website icon) and its badges.
struct CustomizeRowsView: View {
    let layout: PassYLayoutStore

    /// The existing "Show website icons" setting (reused, not duplicated).
    let webIcons: PassYWebIconsSetting

    var body: some View {
        List {
            Section {
                Toggle(Localizations.showUserNames, isOn: layout.binding(\.rows.showsSubtitle))
                    .accessibilityIdentifier("CustomizeShowSubtitleToggle")
                Toggle(Localizations.showIconTiles, isOn: layout.binding(\.rows.showsIcon))
                    .accessibilityIdentifier("CustomizeShowIconToggle")
                Toggle(Localizations.showWebsiteIcons, isOn: Binding(
                    get: { webIcons.isOn },
                    set: { webIcons.set($0) },
                ))
                .disabled(!layout.rows.showsIcon)
                .accessibilityIdentifier("CustomizeShowWebIconsToggle")
            } header: {
                Text(Localizations.customizeRowsDisplay)
            }
            Section {
                Toggle(Localizations.showFavoriteStar, isOn: layout.binding(\.rows.showsFavoriteBadge))
                    .accessibilityIdentifier("CustomizeFavoriteBadgeToggle")
                Toggle(Localizations.showSharedMark, isOn: layout.binding(\.rows.showsSharedBadge))
                    .accessibilityIdentifier("CustomizeSharedBadgeToggle")
                Toggle(Localizations.showAttachmentMark, isOn: layout.binding(\.rows.showsAttachmentBadge))
                    .accessibilityIdentifier("CustomizeAttachmentBadgeToggle")
            } header: {
                Text(Localizations.customizeRowsBadges)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(Localizations.customizeRows)
        .navigationBarTitleDisplayMode(.inline)
        .task { await webIcons.load() }
    }
}

// MARK: - PassYLayoutStore + binding

extension PassYLayoutStore {
    /// A binding to one preference.
    @MainActor
    func binding<Value>(_ keyPath: WritableKeyPath<PassYLayoutPreferences, Value>) -> Binding<Value> {
        Binding(
            get: { self.preferences[keyPath: keyPath] },
            set: { value in
                var preferences = self.preferences
                preferences[keyPath: keyPath] = value
                self.preferences = preferences
            },
        )
    }
}

// MARK: - PassYCustomizeFolders

/// The top-level folders of the vault for Customize (identifier `folder:<id>` and name), read when the screen
/// appears and kept in memory only while it is shown. Nested folders are opened from their parent, so only top-level
/// folders can be cards (like the folder rows of the home).
@MainActor
@Observable
final class PassYCustomizeFolders {
    /// One folder.
    struct Element: Equatable, Sendable {
        let id: String
        let name: String
    }

    /// The folders, by name.
    private(set) var elements: [Element] = []

    /// The element identifiers of the folders.
    var ids: [String] { elements.map(\.id) }

    @ObservationIgnored private let read: () async -> [Element]

    /// Creates the folders of the app's vault repository.
    convenience init(vaultRepository: VaultRepository) {
        self.init {
            let folders = (try? await vaultRepository.fetchFolders()) ?? []
            return folders.asNestedNodes().rootNodes.compactMap { node in
                node.node.id.map { Element(id: VaultListGroup.folderElementPrefix + $0, name: node.name) }
            }
        }
    }

    /// Creates folders from a reader (previews and tests; default: none).
    init(elements: [Element] = [], read: @escaping () async -> [Element] = { [] }) {
        self.elements = elements
        self.read = read
    }

    /// Reads the folders.
    func load() async {
        let loaded = await read()
        if !loaded.isEmpty || elements.isEmpty { elements = loaded }
    }

    /// The name of a folder element.
    func name(of id: String) -> String? {
        elements.first { $0.id == id }?.name
    }
}

// MARK: - PassYWebIconsSetting

/// The existing app-wide "Show website icons" setting (`StateService`), so Customize shows the same switch value as
/// Settings › Appearance instead of a second preference.
@MainActor
@Observable
final class PassYWebIconsSetting {
    /// Whether website icons are shown.
    private(set) var isOn = true

    @ObservationIgnored private let read: () async -> Bool
    @ObservationIgnored private let write: (Bool) async -> Void

    /// Creates the setting on the app's state service.
    convenience init(stateService: StateService) {
        self.init(
            read: { await stateService.getShowWebIcons() },
            write: { await stateService.setShowWebIcons($0) },
        )
    }

    /// Creates the setting from a reader and a writer (previews and tests).
    init(isOn: Bool = true, read: @escaping () async -> Bool, write: @escaping (Bool) async -> Void) {
        self.isOn = isOn
        self.read = read
        self.write = write
    }

    /// Reads the stored value.
    func load() async {
        isOn = await read()
    }

    /// Changes the value and stores it.
    func set(_ value: Bool) {
        isOn = value
        Task { await write(value) }
    }
}

// MARK: - VaultListGroup + tile identifier

extension VaultListGroup {
    /// The home tile of a Customize tile identifier (`tileIdentifier`), `nil` for an unknown one.
    init?(passYTileIdentifier id: String) {
        switch id {
        case "archive": self = .archive
        case "bankAccount": self = .bankAccount
        case "card": self = .card
        case "driversLicense": self = .driversLicense
        case "identity": self = .identity
        case "login": self = .login
        case "passport": self = .passport
        case "secureNote": self = .secureNote
        case "sshKey": self = .sshKey
        case "totp": self = .totp
        case "trash": self = .trash
        default: return nil
        }
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Customize") {
    NavigationStack {
        CustomizeView(
            layout: PassYLayoutStore(appSettingsStore: nil),
            webIcons: PassYWebIconsSetting(read: { true }, write: { _ in }),
        )
    }
}
#endif
