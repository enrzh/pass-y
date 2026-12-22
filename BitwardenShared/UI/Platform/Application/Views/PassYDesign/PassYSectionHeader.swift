import SwiftUI

// MARK: - PassYSectionHeader

/// The header of a card section: the title in sentence case (no upper-casing), an optional count and, for collapsible
/// sections, a chevron in a round button tile. A collapsible header is one button (at least 44 pt high) that toggles
/// the section; its label reads the title and the number of items. A collapsed section shows its header as a card row
/// (`isCardRow`, see `PassYCollapsibleSection`), so it reads as a control and not as a heading of nothing.
///
/// ```swift
/// Section { rows } header: { PassYSectionHeader("Folders", count: 4) }
/// Section { rows } header: {
///     PassYSectionHeader("Favorites", count: 3, isExpanded: expanded, identifier: "SectionExpandButton_fav") { toggle() }
/// }
/// ```
///
struct PassYSectionHeader: View {
    // MARK: Properties

    /// The title.
    let title: String

    /// The number shown at the trailing edge, `nil` for none.
    var count: Int?

    /// For collapsible sections: whether the section is expanded (`nil`: not collapsible).
    var isExpanded: Bool?

    /// The spoken label of the count ("3 items"), `nil` for the plain number.
    var countLabel: String?

    /// The accessibility identifier of the toggle button.
    var identifier: String?

    /// Toggles the section (collapsible sections only).
    var toggle: (() -> Void)?

    /// The side of the round chevron tile (grows with the header text).
    @ScaledMetric(relativeTo: .subheadline) private var chevronTileSide: CGFloat = 24

    /// Whether the header is drawn as the only row of a collapsed card (primary title colour, row insets of the list
    /// cell) instead of above the card.
    var isCardRow = false

    // MARK: Initialization

    /// Creates a section header.
    ///
    /// - Parameters:
    ///   - title: The title.
    ///   - count: The number shown at the trailing edge.
    ///   - countLabel: The spoken label of the count.
    ///   - isExpanded: For collapsible sections: whether the section is expanded.
    ///   - identifier: The accessibility identifier of the toggle button.
    ///   - isCardRow: Whether the header is drawn as the only row of a collapsed card.
    ///   - toggle: Toggles the section.
    ///
    init(
        _ title: String,
        count: Int? = nil,
        countLabel: String? = nil,
        isExpanded: Bool? = nil,
        identifier: String? = nil,
        isCardRow: Bool = false,
        toggle: (() -> Void)? = nil,
    ) {
        self.title = title
        self.count = count
        self.countLabel = countLabel
        self.isExpanded = isExpanded
        self.identifier = identifier
        self.isCardRow = isCardRow
        self.toggle = toggle
    }

    // MARK: View

    var body: some View {
        if let toggle, let isExpanded {
            Button(action: toggle) {
                toggleContent(isExpanded: isExpanded)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(identifier ?? "")
            .accessibilityLabel(spokenLabel)
            .accessibilityValue(isExpanded ? Text("Expanded") : Text("Collapsed"))
        } else {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spokenLabel)
                .accessibilityAddTraits(.isHeader)
        }
    }

    /// What VoiceOver reads: the title and the count.
    private var spokenLabel: String {
        guard let count else { return title }
        return "\(title), \(countLabel ?? "\(count)")"
    }

    /// The visible header of a collapsible section: the title, the count and the chevron in a round tile (the same
    /// grey fill as the controls of the system), at least 44 pt high and tappable across the whole width.
    private func toggleContent(isExpanded: Bool) -> some View {
        HStack(spacing: PassYDesign.Spacing.small) {
            Text(title)
                .foregroundStyle(isCardRow ? Color.primary : Color(.label).opacity(0.75))
            Spacer(minLength: PassYDesign.Spacing.small)
            if let count {
                Text("\(count)")
                    .monospacedDigit()
                    .foregroundStyle(isCardRow ? Color.secondary : Color(.label).opacity(0.75))
            }
            Image(systemName: "chevron.down")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .rotationEffect(.degrees(isExpanded ? 0 : -90))
                .animation(.snappy, value: isExpanded)
                .frame(width: chevronTileSide, height: chevronTileSide)
                .background(Color(.tertiarySystemFill), in: Circle())
        }
        .textCase(nil)
        .passYFont(.sectionHeader)
        // As a card row it is as high as a list row and fills the cell, so the whole card is the button.
        .padding(.vertical, isCardRow ? PassYDesign.Row.verticalPadding : 0)
        .frame(maxWidth: .infinity, minHeight: isCardRow ? PassYDesign.Row.minHeight : Self.minimumHeight)
        .contentShape(Rectangle())
    }

    /// The minimum height of a collapsible header above its card (the minimum touch target).
    private static let minimumHeight: CGFloat = 44

    /// The visible header of a section that does not collapse.
    private var content: some View {
        HStack(spacing: PassYDesign.Spacing.small) {
            Text(title)
            Spacer(minLength: PassYDesign.Spacing.small)
            if let count {
                Text("\(count)")
                    .monospacedDigit()
            }
        }
        .textCase(nil)
        .passYFont(.sectionHeader)
        // The secondary label colour is too light on the grouped background (contrast audit).
        .foregroundStyle(Color(.label).opacity(0.75))
        .contentShape(Rectangle())
    }
}

// MARK: - PassYCollapsibleSection

/// A card section that the user can collapse with its header (`PassYSectionHeader`). Expanded: the header above the
/// card with the rows. Collapsed: the header becomes the card's only row, a white card row with the chevron, so the
/// closed section still looks like something to tap.
///
/// ```swift
/// PassYCollapsibleSection(
///     title: "Favorites", count: 3, isExpanded: expanded, identifier: "SectionExpandButton_fav", toggle: { toggle() },
/// ) {
///     ForEach(items) { row($0) }
/// }
/// ```
///
struct PassYCollapsibleSection<Content: View>: View {
    /// The title.
    let title: String

    /// The number of rows.
    let count: Int

    /// The spoken label of the count ("3 items").
    var countLabel: String?

    /// Whether the section is expanded.
    let isExpanded: Bool

    /// The accessibility identifier of the toggle button.
    let identifier: String

    /// Toggles the section.
    let toggle: () -> Void

    /// The rows (only built while the section is expanded).
    @ViewBuilder let content: () -> Content

    var body: some View {
        Section {
            if isExpanded {
                content()
            } else {
                header(isCardRow: true)
                    .listRowInsets(EdgeInsets(
                        top: 0,
                        leading: PassYDesign.Spacing.large,
                        bottom: 0,
                        trailing: PassYDesign.Spacing.large,
                    ))
            }
        } header: {
            if isExpanded {
                header(isCardRow: false)
            }
        }
    }

    /// The header, above the card or as its only row.
    private func header(isCardRow: Bool) -> some View {
        PassYSectionHeader(
            title,
            count: count,
            countLabel: countLabel,
            isExpanded: isExpanded,
            identifier: identifier,
            isCardRow: isCardRow,
            toggle: toggle,
        )
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Section headers") {
    List {
        Section {
            Text("Row")
        } header: {
            PassYSectionHeader("Folders", count: 4)
        }
        Section {
            Text("Row")
        } header: {
            PassYSectionHeader("Favorites", count: 3, isExpanded: true) {}
        }
        PassYCollapsibleSection(
            title: "No folder", count: 12, isExpanded: false, identifier: "SectionExpandButton_NoFolder", toggle: {},
        ) {
            Text("Row")
        }
    }
    .passYCardList(reservesBottomBarSpace: false)
}
#endif
