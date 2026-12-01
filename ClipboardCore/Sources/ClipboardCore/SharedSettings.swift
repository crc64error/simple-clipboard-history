import Foundation

/// Settings the app and the share extension both read.
///
/// Stored in the App Group suite, not `UserDefaults.standard`, so the
/// extension honors the history limit the user picked in the app. The Mac
/// app's keys live in the standard suite and are untouched.
///
/// `CA92.1` in the privacy manifests covers this: the values stay inside
/// this app and its extension.
public enum SharedSettings {
    public static let suiteName = AppIdentity.appGroupID

    public enum Key {
        public static let historyLimit = "historyItemLimit"
        public static let autoCheckOnOpen = "autoCheckOnOpen"
        public static let lockTimeout = "historyLockTimeout"
        public static let lastHandledChangeCount = "lastHandledPasteboardChangeCount"
        /// When true, pasting a value from a split list removes that row.
        /// Missing means off.
        public static let splitListPasteAndRemove = "splitListPasteAndRemove"
    }

    /// Same sentinels as the Mac `AuthManager`.
    public static let lockTimeoutOff: TimeInterval = -1
    public static let lockTimeoutAlways: TimeInterval = 0
    public static let lockTimeoutDefault: TimeInterval = 900

    public static var defaults: UserDefaults {
        UserDefaults(suiteName: suiteName) ?? .standard
    }

    public static func historyLimit(in defaults: UserDefaults = defaults) -> Int {
        guard defaults.object(forKey: Key.historyLimit) != nil else {
            return HistoryList.defaultLimit
        }
        return HistoryList.clampedLimit(defaults.integer(forKey: Key.historyLimit))
    }

    public static func setHistoryLimit(_ value: Int, in defaults: UserDefaults = defaults) {
        defaults.set(HistoryList.clampedLimit(value), forKey: Key.historyLimit)
    }

    public static func autoCheckOnOpen(in defaults: UserDefaults = defaults) -> Bool {
        // Missing means off. A fresh install never reads the pasteboard by itself.
        defaults.bool(forKey: Key.autoCheckOnOpen)
    }

    public static func setAutoCheckOnOpen(_ value: Bool, in defaults: UserDefaults = defaults) {
        defaults.set(value, forKey: Key.autoCheckOnOpen)
    }

    public static func lockTimeout(in defaults: UserDefaults = defaults) -> TimeInterval {
        // `double(forKey:)` returns 0 when the key is missing, and 0 means
        // "ask every time". Check for a stored object first, same as the Mac app.
        guard defaults.object(forKey: Key.lockTimeout) != nil else {
            return lockTimeoutDefault
        }
        return defaults.double(forKey: Key.lockTimeout)
    }

    public static func setLockTimeout(_ value: TimeInterval, in defaults: UserDefaults = defaults) {
        defaults.set(value, forKey: Key.lockTimeout)
    }

    /// Nil until the app has accepted or skipped a pasteboard generation.
    /// Stored so the next launch does not ask again for the same clipboard.
    public static func lastHandledChangeCount(in defaults: UserDefaults = defaults) -> Int? {
        guard defaults.object(forKey: Key.lastHandledChangeCount) != nil else { return nil }
        return defaults.integer(forKey: Key.lastHandledChangeCount)
    }

    public static func setLastHandledChangeCount(_ value: Int?, in defaults: UserDefaults = defaults) {
        if let value {
            defaults.set(value, forKey: Key.lastHandledChangeCount)
        } else {
            defaults.removeObject(forKey: Key.lastHandledChangeCount)
        }
    }

    public static func splitListPasteAndRemove(in defaults: UserDefaults = defaults) -> Bool {
        defaults.bool(forKey: Key.splitListPasteAndRemove)
    }

    public static func setSplitListPasteAndRemove(_ value: Bool, in defaults: UserDefaults = defaults) {
        defaults.set(value, forKey: Key.splitListPasteAndRemove)
    }
}
