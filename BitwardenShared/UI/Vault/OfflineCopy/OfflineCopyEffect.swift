// MARK: - OfflineCopyEffect

/// Effects of the iCloud offline copy viewer.
///
enum OfflineCopyEffect: Equatable {
    /// The viewer appeared: find the copies, follow the app's background and foreground changes.
    case appeared

    /// The "Delete copy" button was tapped (asks first).
    case deleteCopyTapped

    /// The open button was tapped.
    case open

    /// Look for copies again (for example after iCloud downloaded one).
    case refresh

    /// Keeps the verification codes current while the copy is open.
    case streamTotpCodes
}
