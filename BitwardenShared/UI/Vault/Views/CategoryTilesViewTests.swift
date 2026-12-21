import SwiftUI
import Testing

@testable import BitwardenShared

// MARK: - CategoryTilesViewTests

/// The column count of the home cards: cards fill the width on wide pages, phones keep two columns.
struct CategoryTilesViewTests {
    /// Exhaustive over every page width from 0 to 1400 pt and 0 to 14 cards: at least one column; never more columns
    /// than cards (at least two); the columns fit at 160 pt; a column more would not fit or would be empty.
    @Test
    func columnCountFillsTheWidthWithoutEmptyColumns() {
        typealias Tiles = CategoryTilesView<EmptyView>
        for width in 0 ... 1400 {
            for count in 0 ... 14 {
                let columns = Tiles.columnCount(forWidth: CGFloat(width), count: count)
                let needed = CGFloat(columns) * 160 + CGFloat(columns - 1) * 12
                #expect(columns >= 1)
                #expect(columns <= max(count, 2))
                #expect(columns == 1 || needed <= CGFloat(width), "width \(width), count \(count): \(columns)")
                let oneMore = CGFloat(columns + 1) * 160 + CGFloat(columns) * 12
                #expect(oneMore > CGFloat(width) || columns == max(count, 2), "width \(width), count \(count)")
            }
        }
    }

    /// Phone widths (iPhone SE to Pro Max, list insets taken off) keep the two columns of the adaptive grid.
    @Test
    func phonesKeepTwoColumns() {
        for width in 332 ... 400 {
            #expect(CategoryTilesView<EmptyView>.columnCount(forWidth: CGFloat(width), count: 5) == 2)
        }
    }
}
