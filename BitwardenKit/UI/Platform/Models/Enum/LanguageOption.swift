import BitwardenResources
import Foundation

// MARK: - LanguageOption

/// An enum listing all the language options, either default (system settings) or any of the currently available
/// localizable files.
public enum LanguageOption: Equatable, Sendable {
    /// Use the system settings.
    case `default`

    /// Specify the language using the language code.
    case custom(languageCode: String)

    // MARK: Type Properties

    /// All the language options.
    public static let allCases: [LanguageOption] = [.default] + languageCodes.map { .custom(languageCode: $0) }

    /// Ideally we could dynamically fetch all the language codes available as localizable files
    /// by calling `Bundle.main.localizations`, but since the Bundle currently doesn't
    /// return reliable results for some reason, we have to hard-code the languages for now.
    ///
    /// These languages should also be specified in the application's `Info.plist` file.
    private static let languageCodes =
        [
            "ar",
            "bn",
            "de",
            "en",
            "es",
            "fr",
            "hi",
            "id",
            "ja",
            "pt",
            "pt-BR",
            "ru",
            "zh-Hans",
            "zh-Hant",
        ]

    // MARK: Properties

    /// The title of the language option as it appears in the list of options.
    public var title: String {
        switch self {
        case .default:
            Localizations.defaultSystem
        case let .custom(languageCode: languageCode):
            // Create a Locale using the language code in order to extract
            // its full reader-friendly name.
            Locale(identifier: languageCode)
                .localizedString(forIdentifier: languageCode)?
                .localizedCapitalized ??
                Locale.current
                .localizedString(forIdentifier: languageCode)?
                .localizedCapitalized ?? ""
        }
    }

    /// The two letter language code representation of the language, or `nil` for the system default.
    public var value: String? {
        switch self {
        case .default:
            nil
        case let .custom(languageCode: languageCode):
            languageCode
        }
    }

    // MARK: Initialization

    /// Initialize a `LanguageOption`.`
    ///
    /// An unknown language code (for example, a language that is no longer shipped but was saved
    /// by an earlier version) falls back to the system default.
    ///
    /// - Parameter languageCode: The language code of the custom selection, or `nil` for default.
    ///
    public init(_ languageCode: String?) {
        if let languageCode, Self.languageCodes.contains(languageCode) {
            self = .custom(languageCode: languageCode)
        } else {
            self = .default
        }
    }
}

// MARK: - Identifiable

extension LanguageOption: Identifiable {
    public var id: String {
        switch self {
        case .default:
            "default"
        case let .custom(languageCode: languageCode):
            languageCode
        }
    }
}

// MARK: - Hashable

extension LanguageOption: Hashable {}
