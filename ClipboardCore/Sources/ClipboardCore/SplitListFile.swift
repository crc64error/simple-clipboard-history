import CryptoKit
import Foundation

/// Encrypts split lists with the same AES-GCM construction as history.
///
/// The Mac app writes this blob to `lists.enc` next to `history.enc`, using
/// the history key. The iPhone app stores the same records inside the history
/// envelope instead of a second file. Either way the lists are not history
/// rows, and they use the key that is already in the Keychain.
public enum SplitListFile {
    public static func seal(_ lists: [SplitListRecord], using key: SymmetricKey) throws -> Data {
        let json = try JSONEncoder().encode(lists)
        let sealed = try AES.GCM.seal(json, using: key)
        guard let combined = sealed.combined else {
            throw SplitListFileError.sealFailed
        }
        return combined
    }

    public static func open(_ combined: Data, using key: SymmetricKey) throws -> [SplitListRecord] {
        let sealed = try AES.GCM.SealedBox(combined: combined)
        let json = try AES.GCM.open(sealed, using: key)
        return try JSONDecoder().decode([SplitListRecord].self, from: json)
    }
}

public enum SplitListFileError: Error {
    case sealFailed
}
