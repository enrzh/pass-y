import BitwardenKit
import BitwardenResources
import BitwardenSdk
import Foundation

// MARK: - OfflineCopyItem

/// An item of an opened offline copy as the read-only viewer shows it. Lives in memory only while the copy is open.
///
struct OfflineCopyItem: Equatable, Identifiable {
    /// The item ID.
    let id: String

    /// The item name.
    let name: String

    /// The line below the name (username, card brand, e-mail address ...).
    let subtitle: String?

    /// The SF Symbol of the item type.
    let systemImage: String

    /// The folder name, `nil` for no folder.
    let folderName: String?

    /// The fields shown on the detail page, in order.
    let fields: [OfflineCopyField]

    /// The notes.
    let notes: String?

    /// Whether the item matches a search text (name, subtitle, folder, websites).
    func matches(_ searchText: String) -> Bool {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        let haystack = [name, subtitle, folderName] + fields.filter { $0.kind == .website }.map(\.value)
        return haystack.contains { $0?.localizedStandardContains(query) == true }
    }
}

// MARK: - OfflineCopyField

/// A field of an item in the viewer.
///
struct OfflineCopyField: Equatable, Identifiable {
    /// The kind of a field.
    enum Kind: Equatable {
        /// A plain value.
        case text

        /// A value hidden until revealed (password, card number, hidden custom field ...).
        case secret

        /// A website.
        case website

        /// A TOTP key; the viewer shows the current code, never the key.
        case totp
    }

    /// The position on the detail page.
    let id: Int

    /// The label.
    let title: String

    /// The value (for `.totp` the key).
    let value: String

    /// The kind.
    let kind: Kind
}

// MARK: - Mapping

extension OfflineCopyItem {
    /// Creates the viewer item of a decrypted cipher.
    ///
    /// - Parameters:
    ///   - cipher: The decrypted cipher.
    ///   - folderNames: The folder names by ID.
    ///
    init(cipher: CipherView, folderNames: [String: String]) {
        var fields = [(String, String?, OfflineCopyField.Kind)]()
        var subtitle: String?
        switch cipher.type {
        case .login:
            subtitle = cipher.login?.username
            fields.append((Localizations.username, cipher.login?.username, .text))
            fields.append((Localizations.password, cipher.login?.password, .secret))
            fields.append((Localizations.verificationCode, cipher.login?.totp, .totp))
            for uri in cipher.login?.uris ?? [] {
                fields.append((Localizations.website, uri.uri, .website))
            }
        case .card:
            subtitle = cipher.card?.brand
            fields.append((Localizations.cardholderName, cipher.card?.cardholderName, .text))
            fields.append((Localizations.number, cipher.card?.number, .secret))
            fields.append((Localizations.brand, cipher.card?.brand, .text))
            let expiration = [cipher.card?.expMonth, cipher.card?.expYear].compactMap { $0?.nilIfEmpty }
            let expirationText = expiration.isEmpty ? nil : expiration.joined(separator: "/")
            fields.append((Localizations.expiration, expirationText, .text))
            fields.append((Localizations.securityCode, cipher.card?.code, .secret))
        case .identity:
            let identity = cipher.identity
            let name = [identity?.title, identity?.firstName, identity?.middleName, identity?.lastName]
                .compactMap { $0?.nilIfEmpty }.joined(separator: " ")
            subtitle = name.nilIfEmpty ?? identity?.email
            fields.append((Localizations.name, name, .text))
            fields.append((Localizations.username, identity?.username, .text))
            fields.append((Localizations.company, identity?.company, .text))
            fields.append((Localizations.email, identity?.email, .text))
            fields.append((Localizations.phone, identity?.phone, .text))
            let cityLine = [identity?.postalCode, identity?.city, identity?.state].compactMap { $0?.nilIfEmpty }
                .joined(separator: " ")
            let address = [identity?.address1, identity?.address2, identity?.address3, cityLine, identity?.country]
                .compactMap { $0?.nilIfEmpty }.joined(separator: "\n")
            fields.append((Localizations.address, address, .text))
            fields.append((Localizations.passportNumber, identity?.passportNumber, .secret))
            fields.append((Localizations.licenseNumber, identity?.licenseNumber, .secret))
        case .sshKey:
            fields.append((Localizations.publicKey, cipher.sshKey?.publicKey, .text))
            fields.append((Localizations.fingerprint, cipher.sshKey?.fingerprint, .text))
            fields.append((Localizations.privateKey, cipher.sshKey?.privateKey, .secret))
        default:
            break
        }
        for field in cipher.fields ?? [] where field.type != .linked {
            let booleanText = field.value == "true" ? Localizations.on : Localizations.off
            let value = field.type == .boolean ? booleanText : field.value
            let title = field.name?.nilIfEmpty ?? Localizations.customFields
            fields.append((title, value, field.type == .hidden ? .secret : .text))
        }

        self.init(
            id: cipher.id ?? UUID().uuidString,
            name: cipher.name,
            subtitle: subtitle?.nilIfEmpty,
            systemImage: Self.systemImage(for: cipher.type),
            folderName: cipher.folderId.flatMap { folderNames[$0] },
            fields: fields
                .compactMap { field -> (String, String, OfflineCopyField.Kind)? in
                    guard let value = field.1?.nilIfEmpty else { return nil }
                    return (field.0, value, field.2)
                }
                .enumerated()
                .map { index, field in OfflineCopyField(id: index, title: field.0, value: field.1, kind: field.2) },
            notes: cipher.notes?.nilIfEmpty,
        )
    }

    /// The SF Symbol of an item type.
    static func systemImage(for type: BitwardenSdk.CipherType) -> String {
        switch type {
        case .login: "globe"
        case .secureNote: "note.text"
        case .card: "creditcard.fill"
        case .identity: "person.text.rectangle.fill"
        case .sshKey: "key.horizontal.fill"
        default: "doc.text.fill"
        }
    }
}
