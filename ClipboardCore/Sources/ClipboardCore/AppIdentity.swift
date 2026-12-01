import Foundation

/// Identifiers shared by the iPhone app and the share extension.
///
/// The Mac app keeps its own Keychain service (`com.xxaix.Simple-Clipboard-History`)
/// and does not join this App Group. Using a distinct service here means an
/// iPhone app running on Apple silicon cannot pick up the Mac key, and the
/// Mac app cannot see this one.
public enum AppIdentity {
    public static let appGroupID = "group.com.xxaix.Simple-Clipboard-History"

    /// Must match DEVELOPMENT_TEAM. `kSecAttrAccessGroup` wants the team
    /// prefix plus the Keychain Sharing group, which is the expanded form of
    /// `$(AppIdentifierPrefix)com.xxaix.Simple-Clipboard-History.shared`.
    public static let teamID = "UURCK7YHDX"
    public static let keychainGroupSuffix = "com.xxaix.Simple-Clipboard-History.shared"
    public static let keychainAccessGroup = "\(teamID).\(keychainGroupSuffix)"

    public static let keychainService = "com.xxaix.Simple-Clipboard-History.iOS"
    public static let keychainAccount = "history-encryption-key"

    /// Darwin notification posted after a successful save. The app and the
    /// extension are different processes, so UserDefaults and the file do
    /// not notify each other on their own. This name is local to the device.
    public static let historyDidChangeNotification = "com.xxaix.Simple-Clipboard-History.iOS.historyDidChange"

    /// Encrypted history inside the App Group container.
    /// The Mac file is `history.enc` in Application Support. Different name
    /// and different container, so the two apps never write the same file.
    public static let historyFileName = "history-ios.enc"

    public static func historyFileURL() -> URL? {
        guard let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: appGroupID
        ) else {
            return nil
        }
        return container.appendingPathComponent(historyFileName)
    }
}
