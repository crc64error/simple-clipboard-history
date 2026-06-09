// Import Foundation for file management, JSON encoding, and Data types
import Foundation
// Import CryptoKit for AES-GCM encryption (Apple's modern cryptography framework)
import CryptoKit
// Import Security for Keychain access (where we store the encryption key)
import Security

// MARK: - HistoryStore

/// Persists clipboard history to disk with encryption, so history survives
/// app restarts and logouts ("saving through logins").
///
/// Security Design:
/// - History is serialized to JSON, then encrypted with AES-GCM (256-bit key)
///   before ever touching the disk. The plaintext is never written out.
/// - The encryption key is generated once and stored in the user's login
///   Keychain. The Keychain is encrypted by macOS and unlocked by the user's
///   login password, so the key (and therefore the history) is only readable
///   when the user is logged in.
/// - The encrypted file lives in ~/Library/Application Support/Simple Clipboard History/
///
/// Why encrypt at all?
/// Clipboard history often contains sensitive data (passwords, 2FA codes,
/// personal info). A plaintext file on disk could be read by any process or
/// person with access to the drive. Encrypting at rest means the file is
/// useless without the key in the user's Keychain.
final class HistoryStore {

    // MARK: - Properties

    /// Identifies our key in the Keychain. Service + account together form
    /// the unique lookup for a "generic password" Keychain item.
    private let keychainService = "com.xxaix.Simple-Clipboard-History"
    private let keychainAccount = "history-encryption-key"

    /// The location of the encrypted history file on disk.
    ///
    /// Computed property because the Application Support path is resolved
    /// at runtime. Creates the app's subdirectory if it doesn't exist yet.
    private var fileURL: URL? {
        // Find the user's Application Support directory (~/Library/Application Support)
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
    /// cleared). Failures are silent by design: persistence is a convenience
    /// feature, and the in-memory history keeps working even if saving fails.
    ///
    /// - Parameter items: The current clipboard history to persist
    func save(_ items: [ClipboardManager.ClipboardItem]) {
        guard let url = fileURL, let key = encryptionKey() else { return }

        do {
            // Step 1: Serialize the history array to JSON data
            let json = try JSONEncoder().encode(items)

            // Step 2: Encrypt the JSON with AES-GCM
            // AES-GCM is "authenticated encryption" - it both hides the content
            // AND detects tampering (a modified file will fail to decrypt)
            let sealedBox = try AES.GCM.seal(json, using: key)

            // Step 3: Write the combined ciphertext (nonce + encrypted data + auth tag)
            // .atomic writes to a temp file first, then renames - prevents a
            // half-written file if the app crashes mid-save
            guard let combined = sealedBox.combined else { return }
            try combined.write(to: url, options: .atomic)
        } catch {
            // Persistence is best-effort; the in-memory history is unaffected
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
              let combined = try? Data(contentsOf: url) else { return [] }

        do {
            // Reverse the save process: parse the sealed box, decrypt, decode JSON
            let sealedBox = try AES.GCM.SealedBox(combined: combined)
            let json = try AES.GCM.open(sealedBox, using: key)
            return try JSONDecoder().decode([ClipboardManager.ClipboardItem].self, from: json)
        } catch {
            // Corrupted file or key mismatch - start with empty history rather than crash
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
    }

    // MARK: - Encryption Key Management

    /// Retrieves the encryption key from the Keychain, creating it on first use.
    ///
    /// The key lives in the user's login Keychain, which macOS encrypts with
    /// the user's login password. This means:
    /// - The key survives app restarts and system reboots
    /// - The key is only accessible while the user is logged in
    /// - Other users on the same Mac cannot read it
    ///
    /// - Returns: The 256-bit AES key, or nil if Keychain access fails
    private func encryptionKey() -> SymmetricKey? {
        // First, try to find an existing key in the Keychain
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,  // Standard secret storage type
            kSecAttrService as String: keychainService,      // Our app's identifier
            kSecAttrAccount as String: keychainAccount,      // This specific key's name
            kSecReturnData as String: true,                  // We want the actual key bytes back
            kSecMatchLimit as String: kSecMatchLimitOne      // Only need one result
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        // If we found an existing key, use it
        if status == errSecSuccess, let keyData = result as? Data {
            return SymmetricKey(data: keyData)
        }

        // No existing key - generate a new random 256-bit key
        let newKey = SymmetricKey(size: .bits256)

        // Extract the raw bytes so we can store them in the Keychain
        let keyData = newKey.withUnsafeBytes { Data($0) }

        // Store the new key in the Keychain for future launches
        let addQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecValueData as String: keyData
        ]
        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)

        // Only return the key if we successfully stored it
        // (otherwise we'd encrypt with a key we can never recover)
        return addStatus == errSecSuccess ? newKey : nil
    }
}
