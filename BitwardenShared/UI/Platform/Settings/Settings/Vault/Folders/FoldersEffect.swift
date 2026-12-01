// MARK: - FoldersEffect

/// Effects that can be processed by an `FoldersProcessor`.
enum FoldersEffect {
    /// The page was dragged down to sync.
    case refresh

    /// Start reading the stream of folders.
    case streamFolders
}
