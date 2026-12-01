import CryptoKit
import Foundation
import os
import Security

public protocol EncryptionKeyStore: Sendable {
    func encryptionKey() -> SymmetricKey?
}

/// In-memory key for tests and for a caller that already has the key.
public struct EphemeralKeyStore: EncryptionKeyStore, Sendable {
    private let key: SymmetricKey

    public init(key: SymmetricKey) {
        self.key = key
    }

    public func encryptionKey() -> SymmetricKey? {
        key
    }
}

/// 256-bit AES key in the data-protection Keychain, shared with the extension
/// through the Keychain Sharing group.
///
/// A failed read does not mint a second key. A duplicate add (the extension
/// and the app creating the key at the same moment) reads the item that won.
/// This matches the Mac `HistoryStore`, plus `kSecAttrAccessGroup`.
public final class KeychainKeyStore: EncryptionKeyStore, @unchecked Sendable {
    private let logger = Logger(subsystem: AppIdentity.keychainService, category: "Keychain")

    public init() {}

    public func encryptionKey() -> SymmetricKey? {
        switch lookupKey() {
        case .found(let key):
            return key
        case .notFound:
            return createAndStoreKey()
        case .failed(let status):
            logger.error("Keychain read failed (\(status, privacy: .public)); history will not be saved until the next successful read")
            return nil
        }
    }

    private enum KeyLookup {
        case found(SymmetricKey)
        case notFound
        case failed(OSStatus)
    }

    private func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: AppIdentity.keychainService,
            kSecAttrAccount as String: AppIdentity.keychainAccount,
            kSecAttrAccessGroup as String: AppIdentity.keychainAccessGroup,
            kSecUseDataProtectionKeychain as String: true
        ]
    }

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

    private func createAndStoreKey() -> SymmetricKey? {
        let newKey = SymmetricKey(size: .bits256)
        let keyData = newKey.withUnsafeBytes { Data($0) }

        var addQuery = baseQuery()
        addQuery[kSecValueData as String] = keyData
        // After first unlock so the share sheet can save once the phone has
        // been unlocked. This-device-only so the key is not copied into
        // iCloud Keychain. Sync, if it is added later, needs its own key
        // decision; v1 does not sync.
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly

        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        if addStatus == errSecSuccess {
            return newKey
        }
        if addStatus == errSecDuplicateItem, case .found(let existing) = lookupKey() {
            logger.notice("Keychain already had an encryption key; using the stored one")
            return existing
        }
        logger.error("Keychain add failed (\(addStatus, privacy: .public)); history will not be saved this launch")
        return nil
    }
}
