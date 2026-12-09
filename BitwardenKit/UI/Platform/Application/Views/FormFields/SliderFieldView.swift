import BitwardenResources
import SwiftUI

// MARK: - SliderField

/// The data necessary for displaying a `SliderFieldView`.
///
public struct SliderField<State>: Equatable, Identifiable {
    // MARK: Properties

    /// A key path for updating the backing value for the slider field.
    public let keyPath: WritableKeyPath<State, Double>

    /// The range of allowable values for the slider.
    public let range: ClosedRange<Double>

    /// The accessibility id for the slider. The `title` will be used as the accessibility id
    /// if this is `nil`.
    public let sliderAccessibilityId: String?

    /// The accessibility id for the slider value. The `id` will be used as the accessibility id
    /// if this is `nil`.
    public let sliderValueAccessibilityId: String?

    /// The distance between each valid value.
    public let step: Double

    /// The title of the field.
    public let title: String

    /// The current slider value.
    public let value: Double

    // MARK: Identifiable

    public var id: String {
        "SliderField-\(title)"
    }

    // MARK: Initializer

    /// Initializes a `SliderField`.
    ///
    /// - Parameters:
    ///   - keyPath: A key path for updating the backing value for the slider field.
    ///   - range: The range of allowable values for the slider.
    ///   - sliderAccessibilityId: The accessibility ID for the slider.
    ///     The `title` will be used as the accessibility ID if this is `nil`.
    ///   - sliderValueAccessibilityId: The accessibility ID for the slider value.
    ///     The `id` will be used as the accessibility ID if this is `nil`.
    ///   - step: The distance between each valid value.
    ///   - title: The title of the field.
    ///   - value: The current slider value.
    public init(
        keyPath: WritableKeyPath<State, Double>,
        range: ClosedRange<Double>,
        sliderAccessibilityId: String?,
        sliderValueAccessibilityId: String?,
        step: Double,
        title: String,
        value: Double,
    ) {
        self.keyPath = keyPath
        self.range = range
        self.sliderAccessibilityId = sliderAccessibilityId
        self.sliderValueAccessibilityId = sliderValueAccessibilityId
        self.step = step
        self.title = title
        self.value = value
    }
}

// MARK: - SliderFieldView
