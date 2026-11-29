import BitwardenSdk
import Foundation

extension Cipher {
    // MARK: Properties

    /// Whether the cipher is normally hidden for flows by being archived or deleted.
    var isHidden: Bool {
        archivedDate != nil || deletedDate != nil
    }

    // MARK: Methods

    /// Whether the cipher belongs to a group.
    /// - Parameter group: The group to filter.
    /// - Returns: `true` if the cipher belongs to the group, `false` otherwise.
    func belongsToGroup(_ group: VaultListGroup) -> Bool {
        switch group {
        case .archive:
            archivedDate != nil
        case .bankAccount:
            type == .bankAccount
        case .card:
            type == .card
        case let .collection(id, _, _):
            collectionIds.contains(id)
        case .driversLicense:
            type == .driversLicense
        case let .folder(id, _):
            folderId == id
        case .identity:
            type == .identity
        case .login:
            type == .login
        case .noFolder:
            folderId == nil
        case .passport:
            type == .passport
        case .secureNote:
            type == .secureNote
        case .sshKey:
            type == .sshKey
        case .totp:
            // Blob-encrypted ciphers store `login` within the encrypted `data` blob, so whether a
            // cipher has a TOTP key can only be determined after decryption.
            type == .login
        case .trash:
            deletedDate != nil
        }
    }

    /// The same encrypted item with another ID and revision date (neither is part of the encryption).
    func copy(id: String?, revisionDate: Date) -> Cipher {
        Cipher(
            id: id,
            organizationId: organizationId,
            folderId: folderId,
            collectionIds: collectionIds,
            key: key,
            name: name,
            notes: notes,
            type: type,
            login: login,
            identity: identity,
            card: card,
            secureNote: secureNote,
            sshKey: sshKey,
            bankAccount: bankAccount,
            driversLicense: driversLicense,
            passport: passport,
            favorite: favorite,
            reprompt: reprompt,
            organizationUseTotp: organizationUseTotp,
            edit: edit,
            permissions: permissions,
            viewPassword: viewPassword,
            localData: localData,
            attachments: attachments,
            fields: fields,
            passwordHistory: passwordHistory,
            creationDate: creationDate,
            deletedDate: deletedDate,
            revisionDate: revisionDate,
            archivedDate: archivedDate,
            data: data,
            partialData: partialData,
        )
    }
}
