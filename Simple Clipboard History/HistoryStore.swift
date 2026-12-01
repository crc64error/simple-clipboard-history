// Import Foundation for file management, JSON encoding, and Data types
import Foundation
// Import CryptoKit for AES-GCM encryption (Apple's modern cryptography framework)
import CryptoKit
// Split-list bytes use the same AES-GCM helper as the iPhone store. This
// file still owns the Mac history key and the history.enc format.
import ClipboardCore
// Import Security for Keychain access (where we store the encryption key)
import Security
// Import os for logging Keychain failures without ever logging clipboard text
import os

// MARK: - HistoryStore

/// Persists clipboard history to disk with encryption, so history survives
/// app restarts and logouts ("saving through logins").
///
/// Security Design:
/// - History is serialized to JSON, then encrypted with AES-GCM (256-bit key)
///   before ever touching the disk. The plaintext is never written out.
/// - The encryption key is generated once and stored in the data-protection
///   Keychain (the same kind of item iOS uses). The key is marked
///   "this device only" and is readable after the first unlock. A Mac App
///   Store build is re-signed by Apple, so a legacy login-keychain item
///   whose access list is tied to a development signature can stop opening.
///   The data-protection Keychain does not use that signature ACL.
/// - The encrypted file lives in Application Support. Inside the App Sandbox
///   that directory is the container path:
///   ~/Library/Containers/com.xxaix.Simple-Clipboard-History/Data/Library/Application Support/Simple Clipboard History/history.enc
///   FileManager returns that path automatically. History written by an
///   older unsandboxed build is not migrated; a sandboxed install starts fresh.
///
/// Why encrypt at all?
/// Clipboard history often contains sensitive data (passwords, 2FA codes,
/// personal info). A plaintext file on disk could be read by any process or
/// person with access to the drive. Encrypting at rest means the file is
/// useless without the key in the user's Keychain.
///
/// Export compliance: this uses only Apple's CryptoKit and Keychain, and only
/// to protect data that stays on this Mac. That is exempt encryption, which
/// is why the app sets ITSAppUsesNonExemptEncryption to NO.
final class HistoryStore {

    // MARK: - Properties

    /// Identifies our key in the Keychain. Service + account together form
    /// the unique lookup for a "generic password" Keychain item.
    private let keychainService = "com.xxaix.Simple-Clipboard-History"
    private let keychainAccount = "history-encryption-key"

    /// Logs OSStatus codes only. Never pass clipboard contents or key bytes here.
    private let logger = Logger(subsystem: "com.xxaix.Simple-Clipboard-History", category: "HistoryStore")

    /// The location of the encrypted history file on disk.
    ///
    /// Computed property because the Application Support path is resolved
    /// at runtime. Creates the app's subdirectory if it doesn't exist yet.
    /// Under the App Sandbox this is inside the app container, which is the
    /// only Application Support directory the sandbox allows without an
    /// extra entitlement.
    private var fileURL: URL? {
        // Find the user's Application Support directory.
        // Sandboxed: .../Containers/<bundle id>/Data/Library/Application Support
        guard let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first else { return nil }

        // Our app's own subdirectory within Application Support
        let directory = appSupport.appendingPathComponent("Simple Clipboard History", isDirectory: true)

        // Create the directory if needed (does nothing if it already exists)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        // The encrypted history file. ".enc" extension signals it's not plaintext.
        return directory.appendingPathComponent("history.enc")
    }

    // MARK: - Public Methods

    /// Encrypts and saves the clipboard history to disk.
    ///
    /// Called whenever history changes (new item copied, item deleted, history
    /// cleared). Failures are logged and otherwise ignored: persistence is a
    /// convenience feature, and the in-memory history keeps working even if
    /// saving fails. The log line never includes the clipboard text.
    ///
    /// - Parameter items: The current clipboard history to persist
    func save(_ items: [ClipboardManager.ClipboardItem]) {
        guard let url = fileURL else {
            logger.error("Application Support directory is unavailable; history was not saved")
            return
        }
        guard let key = encryptionKey() else { return }

        do {
            // Step 1: Serialize the history array to JSON data
            let json = try JSONEncoder().encode(items)

            // Step 2: Encrypt the JSON with AES-GCM
            // AES-GCM is "authenticated encryption" - it both hides the content
            // AND detects tampering (a modified file will fail to decrypt)
            let sealedBox = try AES.GCM.seal(json, using: key)

            // Step 3: Write the combined ciphertext (nonce + encrypted data + auth tag)
            // .atomic writes to a temp file first, then renames - prevents a
            // half-written file if the app crashes mid-save.
            // An atomic rename does not read file timestamps, so it is not a
            // required-reason API.
            guard let combined = sealedBox.combined else { return }
            try combined.write(to: url, options: .atomic)
        } catch {
            logger.error("Failed to save encrypted history: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Loads and decrypts the clipboard history from disk.
    ///
    /// Called once at app launch to restore the previous session's history.
    ///
    /// - Returns: The saved history, or an empty array if no file exists,
    ///   the file is corrupted, or the encryption key is unavailable.
    func load() -> [ClipboardManager.ClipboardItem] {
        guard let url = fileURL,
              let key = encryptionKey(),
              FileManager.default.fileExists(atPath: url.path),
              let combined = try? Data(contentsOf: url) else { return [] }

        do {
            // Reverse the save process: parse the sealed box, decrypt, decode JSON
            let sealedBox = try AES.GCM.SealedBox(combined: combined)
            let json = try AES.GCM.open(sealedBox, using: key)
            return try JSONDecoder().decode([ClipboardManager.ClipboardItem].self, from: json)
        } catch {
            // Corrupted file or key mismatch - start with empty history rather than crash
            logger.error("Failed to decrypt history; starting empty")
            return []
        }
    }

    /// Deletes the encrypted history file from disk.
    ///
    /// Called when the user clears history, to ensure no stale encrypted
    /// copy remains on disk.
    func deleteFile() {
        guard let url = fileURL else { return }
        try? FileManager.default.removeItem(at: url)
        // Split lists live in a sibling file so the history array (and its
        // 10-item cap) stays what it was. Clearing history clears both.
        if let listsURL = listsFileURL {
            try? FileManager.default.removeItem(at: listsURL)
        }
    }

    /// Loads split lists saved beside history. A missing file is an empty
    /// book, not an error. A decrypt failure also returns an empty book and
    /// leaves `history.enc` alone.
    func loadSplitLists() -> [SplitListRecord] {
        guard let url = listsFileURL,
              FileManager.default.fileExists(atPath: url.path),
              let key = encryptionKey(),
              let combined = try? Data(contentsOf: url) else {
            return []
        }
        do {
            return try SplitListFile.open(combined, using: key)
        } catch {
            logger.error("Failed to decrypt split lists; leaving history as it is")
            return []
        }
    }

    /// Writes split lists with the history key. An empty book deletes the
    /// file so a cleared list does not leave ciphertext behind.
    func saveSplitLists(_ lists: [SplitListRecord]) {
        guard let url = listsFileURL else {
            logger.error("Application Support directory is unavailable; split lists were not saved")
            return
        }
        if lists.isEmpty {
            try? FileManager.default.removeItem(at: url)
            return
        }
        guard let key = encryptionKey() else { return }
        do {
            let combined = try SplitListFile.seal(lists, using: key)
            try combined.write(to: url, options: .atomic)
        } catch {
            logger.error("Failed to save encrypted split lists: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// `lists.enc` next to `history.enc`. Touching `fileURL` creates the
    /// Application Support directory when it is missing.
    private var listsFileURL: URL? {
        guard let historyURL = fileURL else { return nil }
        return historyURL.deletingLastPathComponent().appendingPathComponent("lists.enc")
    }

    // MARK: - Encryption Key Management

    /// Retrieves the encryption key from the Keychain, creating it on first use.
    ///
    /// The key lives in the data-protection Keychain. That means:
    /// - The key survives app restarts and system reboots
    /// - The key is readable after the first unlock of this Mac
    /// - The key does not migrate to another Mac through a backup
    /// - Other users on the same Mac cannot read it
    ///
    /// A failed read (other than "not found") does not create a second key.
    /// Creating one we cannot store, or replacing a key we failed to read,
    /// would make the existing history file undecryptable.
    ///
    /// - Returns: The 256-bit AES key, or nil if Keychain access fails
    private func encryptionKey() -> SymmetricKey? {
        switch lookupKey() {
        case .found(let key):
            return key
        case .notFound:
            return createAndStoreKey()
        case .failed(let status):
            logger.error("Keychain read failed (\(status)); history will not be saved until the next successful read")
            return nil
        }
    }

    /// Result of looking up the existing key. Kept separate from creation so a
    /// transient Keychain error cannot mint a new key over the real one.
    private enum KeyLookup {
        case found(SymmetricKey)
        case notFound
        case failed(OSStatus)
    }

    /// Shared query fields. Every read and write sets
    /// `kSecUseDataProtectionKeychain`, or the two calls look in different
    /// keychains and the key we just stored is invisible on the next launch.
    private func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecUseDataProtectionKeychain as String: true
        ]
    }

    /// Reads the key bytes. Does not create an item.
    private func lookupKey() -> KeyLookup {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        switch status {
        case errSecSuccess:
            guard let keyData = result as? Data, !keyData.isEmpty else {
                return .failed(status)
            }
            return .found(SymmetricKey(data: keyData))
        case errSecItemNotFound:
            return .notFound
        default:
            return .failed(status)
        }
    }

    /// Generates a 256-bit key and stores it. On a duplicate-item race
    /// (the read missed an item that exists), reads that item instead of
    /// returning nil and silently skipping every save.
    private func createAndStoreKey() -> SymmetricKey? {
        let newKey = SymmetricKey(size: .bits256)
        let keyData = newKey.withUnsafeBytes { Data($0) }

        var addQuery = baseQuery()
        addQuery[kSecValueData as String] = keyData
        // After first unlock: a login item can read the key once the user
        // has unlocked the Mac. This-device-only: the key is not copied to
        // a different Mac by an encrypted backup.
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly

        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        if addStatus == errSecSuccess {
            return newKey
        }

        if addStatus == errSecDuplicateItem, case .found(let existing) = lookupKey() {
            logger.notice("Keychain already had an encryption key; using the stored one")
            return existing
        }

        logger.error("Keychain add failed (\(addStatus)); history will not be saved this launch")
        return nil
    }
}
