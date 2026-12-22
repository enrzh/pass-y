import BitwardenKit
import BitwardenResources
import SwiftUI

// MARK: - CustomizeHomePreview

/// The live preview at the top of Customize, kept to about a third of a phone screen so the settings start above the
/// fold: one row of the home cards in the chosen order and colours, the first folder row (sample count, never vault
/// data; folder names are the vault's own, on this device only) and a sample item row drawn by the real row component
/// with the chosen options. Like the home, the item row stands above the folder row when "Recently used" is shown
/// before the folder row's section. Decorative: hidden from VoiceOver and UI test queries (the controls below
/// describe everything), and its text stops growing at the large Dynamic Type size so it stays a small preview.
struct CustomizeHomePreview: View {
    /// The preferences shown.
    let layout: PassYLayoutStore

    /// The top-level folders of the vault.
    var folders: [PassYCustomizeFolders.Element] = []

    /// At most this many cards are drawn (one row of the grid).
    private static let maxCards = 2

    var body: some View {
        let preferences = layout.preferences
        let elements = PassYLayoutPreferences.knownTiles + folders.map(\.id)
        let split = preferences.partitionCards(elements, id: { $0 })
        let folderRow = split.rows.first
        let itemRowFirst = Self.showsItemRowFirst(preferences, folderRow: folderRow)
        VStack(alignment: .leading, spacing: PassYDesign.Spacing.small) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(Array(split.cards.prefix(Self.maxCards)), id: \.self) { id in
                    miniCard(id)
                }
            }

            VStack(spacing: 0) {
                if itemRowFirst {
                    itemRow
                }
                if let folderRow {
                    if itemRowFirst { Divider() }
                    self.folderRow(folderRow)
                    if !itemRowFirst { Divider() }
                }
                if !itemRowFirst {
                    itemRow
                }
            }
            .padding(.horizontal, PassYDesign.Spacing.medium)
            .background(
                Color(.secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: PassYDesign.Radius.large, style: .continuous),
            )
        }
        .padding(PassYDesign.Spacing.small)
        .background(
            Color(.systemGroupedBackground),
            in: RoundedRectangle(cornerRadius: PassYDesign.Radius.large, style: .continuous),
        )
        // Same environment as the vault pages, from the same store: the preview follows every change at once.
        .passYLayoutEnvironment(layout)
        .dynamicTypeSize(...DynamicTypeSize.large)
        .animation(.snappy, value: preferences)
        .allowsHitTesting(false)
        // One ignored element, then hidden: inside a list cell a plain `accessibilityHidden` left the children exposed.
        .accessibilityElement(children: .ignore)
        .accessibilityHidden(true)
    }

    /// The sample item row (a favourite login with attachments, badges as chosen).
    private var itemRow: some View {
        PassYRow(
            title: "GitHub",
            subtitles: ["octo@example.test"],
            showsDisclosure: true,
        ) {
            PassYIconTile(letter: "GitHub")
        } titleAccessory: {
            PreviewBadges()
        }
    }

    /// The row of a home element shown as a folder row (a type or a folder).
    private func folderRow(_ id: String) -> some View {
        let group = group(for: id)
        return PassYRow(title: .init(text: group.name), showsDisclosure: true) {
            PassYIconTile(systemImage: group.tileSymbol, tint: group.tileColor)
        } trailing: {
            Text(Self.sampleCount(group), format: .number)
                .passYFont(.rowValue)
                .foregroundStyle(.secondary)
        }
    }

    /// Whether the item row stands above the folder row, as on the home: "Recently used" is shown and comes before
    /// the section of the folder row (Types for a type, My folders for a folder or "No folder"; no folder row: first).
    static func showsItemRowFirst(_ preferences: PassYLayoutPreferences, folderRow: String?) -> Bool {
        let recent = PassYLayoutPreferences.recentlyUsedSectionId
        guard preferences.isSectionVisible(recent) else { return false }
        guard let folderRow else { return true }
        let section = PassYLayoutPreferences.isFolderElement(folderRow)
            ? PassYHomeArrangement.foldersSectionId
            : PassYLayoutPreferences.typeRowsSectionId
        let order = preferences.orderedSections
        guard let recentIndex = order.firstIndex(of: recent), let sectionIndex = order.firstIndex(of: section) else {
            return false
        }
        return recentIndex < sectionIndex
    }

    /// The group drawn for an element (a folder for folder elements).
    private func group(for id: String) -> VaultListGroup {
        VaultListGroup(passYTileIdentifier: id)
            ?? .folder(id: id, name: folders.first { $0.id == id }?.name ?? Localizations.folder)
    }

    /// A small card.
    private func miniCard(_ id: String) -> some View {
        let group = group(for: id)
        return CategoryTile(group: group, count: Self.sampleCount(group), colors: layout.home.cardColors)
            .dynamicTypeSize(...DynamicTypeSize.large)
    }

    /// A fixed sample count per tile (never vault data).
    private static func sampleCount(_ group: VaultListGroup) -> Int {
        switch group {
        case .login: 42
        case .totp: 6
        case .card: 3
        case .identity: 2
        case .secureNote: 5
        case .trash: 1
        case .folder: 4
        default: 0
        }
    }
}

/// The sample badges of the preview row (favourite and attachments), filtered like the vault rows.
private struct PreviewBadges: View {
    @Environment(\.passYBadgeOptions) private var options

    var body: some View {
        if options.favorite {
            PassYBadge(systemImage: "star.fill", tint: .yellow, label: Localizations.favorite)
        }
        if options.shared {
            PassYBadge(systemImage: "person.2.fill", label: Localizations.shared)
        }
        if options.attachments {
            PassYBadge(systemImage: "paperclip", label: Localizations.attachments)
        }
    }
}
