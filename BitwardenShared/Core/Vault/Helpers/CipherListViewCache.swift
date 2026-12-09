import BitwardenSdk
import Foundation

// MARK: - CipherListViewCache

/// A cache of decrypted `CipherListView`s of the active user, so that the vault list, the group lists and the search
/// do not decrypt the whole vault in the SDK again on every keystroke or list rebuild.
///
/// An entry is only used for a cipher that is **equal** (all fields, encrypted) to the one that was decrypted, so an
/// edit, a sync that changed the cipher or a changed attachment never returns stale data. The cache is additionally
/// invalidated as a whole on:
///   - a sync that fetched the vault (`invalidate()`, organization keys and collection permissions can change what
///     a decryption yields without changing the encrypted cipher),
///   - locking or logging out (`invalidate(userId:)`, called when the user's SDK client is removed),
///   - an account switch (the cache holds one user, a different user id starts empty).
///
/// Decryption failures are never cached. A pass never evicts entries of ciphers it did not see (it may work on a subset
/// of the vault); entries of deleted ciphers are never served and are dropped with the next invalidation.
final class CipherListViewCache: @unchecked Sendable {
    // MARK: Types

    /// Identifies the state of the cache a lookup was made against. A `store` with an outdated token (the cache was
    /// invalidated or switched user while a decryption was in flight) is dropped, so a late result can't repopulate
    /// the cache after a lock or logout.
    struct Token: Equatable {
        /// The user the token belongs to.
        let userId: String

        /// The generation of the cache when the token was issued.
        let generation: Int
    }

    private struct Entry {
        let cipher: Cipher
        let view: CipherListView
    }

    // MARK: Properties

    /// The most entries the cache holds; a bigger cache is emptied at the start of the next pass. Well above the
    /// size of a large vault, so it only bounds what deletions leave behind.
    static let maxEntries = 50000

    /// The number of cached entries.
    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return entries.count
    }

    /// The user the entries belong to.
    var cachedUserId: String? {
        lock.lock()
        defer { lock.unlock() }
        return userId
    }

    /// The cached entries by cipher id.
    private var entries = [String: Entry]()

    /// Incremented by every invalidation.
    private var generation = 0

    /// The lock that guards the state.
    private let lock = NSLock()

    /// The user the entries belong to.
    private var userId: String?

    // MARK: Methods

    /// Invalidates the entries of every user (a sync fetched the vault).
    func invalidate() {
        lock.lock()
        defer { lock.unlock() }
        reset()
    }

    /// Invalidates the entries of a user (locked or logged out). Does nothing if the cache holds another user.
    ///
    /// - Parameter userId: The user whose entries to drop.
    func invalidate(userId: String) {
        lock.lock()
        defer { lock.unlock() }
        if self.userId == userId {
            reset()
        }
    }

    /// Starts a pass over `ciphers` for `userId`: switches the cache to that user (dropping the entries of any other
    /// user). `ciphers` may be a subset of the vault; entries of other ciphers are kept.
    ///
    /// - Parameters:
    ///   - userId: The active user.
    ///   - ciphers: All ciphers of the vault that the pass works on.
    /// - Returns: The token to use for the lookups and stores of this pass.
    ///
    func beginPass(userId: String, ciphers: [Cipher]) -> Token {
        lock.lock()
        defer { lock.unlock() }
        if self.userId != userId {
            reset()
            self.userId = userId
        }
        // A pass can work on a subset of the vault (a group list, a pre-filtered list), so it must never prune the
        // entries it did not see: that would evict ciphers that the next full pass needs again. Entries of deleted
        // ciphers are never served (a cipher is only served from an equal entry), they only hold memory until the
        // next sync, lock or logout drops the cache. `maxEntries` bounds that memory.
        if entries.count > Self.maxEntries {
            entries = [:]
        }
        return Token(userId: userId, generation: generation)
    }

    /// The decrypted views of `ciphers` that the cache holds for exactly these ciphers.
    ///
    /// - Parameters:
    ///   - ciphers: The encrypted ciphers.
    ///   - token: The token of the current pass.
    /// - Returns: For each cipher its cached view, or `nil` if the cipher has to be decrypted.
    ///
    func views(for ciphers: [Cipher], token: Token) -> [CipherListView?] {
        lock.lock()
        defer { lock.unlock() }
        guard token.generation == generation, token.userId == userId else {
            return [CipherListView?](repeating: nil, count: ciphers.count)
        }
        return ciphers.map { cipher in
            guard let id = cipher.id, let entry = entries[id], entry.cipher == cipher else { return nil }
            return entry.view
        }
    }

    /// The decrypted view of `cipher`, if the cache holds one for exactly this cipher.
    func view(for cipher: Cipher, token: Token) -> CipherListView? {
        views(for: [cipher], token: token)[0]
    }

    /// Caches decrypted views.
    ///
    /// - Parameters:
    ///   - decrypted: The ciphers and their decrypted views.
    ///   - token: The token of the pass that decrypted them. Ignored if the cache was invalidated since.
    ///
    func store(_ decrypted: [(cipher: Cipher, view: CipherListView)], token: Token) {
        lock.lock()
        defer { lock.unlock() }
        guard token.generation == generation, token.userId == userId else { return }
        for (cipher, view) in decrypted {
            guard let id = cipher.id else { continue }
            entries[id] = Entry(cipher: cipher, view: view)
        }
    }

    // MARK: Private

    /// Drops all entries. The caller holds the lock.
    private func reset() {
        generation += 1
        entries = [:]
        userId = nil
    }
}
