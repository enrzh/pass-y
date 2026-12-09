import BitwardenResources
import Foundation
import SwiftUI

// MARK: - ImageStyle

/// A struct containing configuration properties for applying common properties to images across
/// the app.
///
public struct ImageStyle: Sendable {
    // MARK: Properties

    /// The foreground color of the image.
    let color: Color

    /// Whether the image should scale with font size changes.
    let scaleWithFont: Bool

    /// The width of the image.
    let width: CGFloat

    /// The height of the image.
    let height: CGFloat
}

public extension ImageStyle {
    /// An `ImageStyle` for applying common properties to an image in a floating action button.
    static let floatingActionButton = ImageStyle(
        color: SharedAsset.Colors.buttonFilledForeground.swiftUIColor,
        scaleWithFont: false,
        width: 32,
        height: 32,
    )

    /// An `ImageStyle` for applying common properties for icons within a toolbar.
    ///
    /// - Size: 19x19pt
    /// - Color: `Asset.Colors.iconSecondary`
    ///
    static let toolbarIcon = ImageStyle(
        color: SharedAsset.Colors.iconSecondary.swiftUIColor,
        scaleWithFont: false,
        width: 24,
        height: 24,
    )

    /// An `ImageStyle` for applying common properties to a circular accessory icon.
    ///
    /// - Size: 16x16pt
    /// - Color: Defaults to `Asset.Colors.iconSecondary`
    ///
    /// - Parameters:
    ///   - color: The foreground color of the image. Defaults to `Asset.Colors.iconPrimary`.
    ///   - scaleWithFont: Whether the image should scale with font size changes.
    ///
    static func accessoryIcon16(
        color: Color = SharedAsset.Colors.iconPrimary.swiftUIColor,
        scaleWithFont: Bool = false,
    ) -> ImageStyle {
        ImageStyle(color: color, scaleWithFont: scaleWithFont, width: 16, height: 16)
    }
}

// MARK: - Image

public extension Image {
    /// A view extension that applies common image properties based on a style.
    ///
    /// - Parameter style: The configuration used to set common image properties.
    /// - Returns: The wrapped view modified with the common image modifiers applied.
    ///
    @MainActor
    func imageStyle(_ style: ImageStyle) -> some View {
        resizable()
            .frame(width: style.width, height: style.height, scaleWithFont: style.scaleWithFont)
            .tint(style.color)
    }
}

// MARK: - View

public extension View {
}
