// Import Foundation for UserDefaults keys. The values are plain strings so
// existing installs keep "Clear on Screen Lock" and the auth timeout.
import Foundation

// MARK: - Preferences

/// UserDefaults keys for settings this app stores itself.
///
/// CA92.1 in PrivacyInfo.xcprivacy covers these reads and writes: the values
/// are only used by this app, and nothing here is shared with another app
/// or sent off the Mac.
enum Preferences {
    /// When true, clipboard history is deleted on a real screen lock.
    /// Absent means off. `bool(forKey:)` returns false for a missing key.
    static let clearOnScreenLock = "clearOnScreenLock"

    /// When true, choosing a history item synthesizes ⌘V.
    /// Absent means off, so a fresh install never needs Accessibility.
    static let pasteAutomatically = "pasteAutomatically"

    /// Set after the first-launch window is dismissed.
    static let hasShownWelcome = "hasShownWelcome"

    /// When true, choosing a row in a split list removes that row after the
    /// copy. Absent means off. Same UserDefaults reason as the other keys.
    static let splitListPasteAndRemove = "splitListPasteAndRemove"
}

// MARK: - System Settings

/// Local URL schemes that open a Privacy & Security pane.
///
/// These are not network calls. System Settings handles them on this Mac.
enum SystemSettings {
    /// Privacy & Security → Paste from Other Apps.
    static let pasteboard = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Pasteboard")!

    /// Privacy & Security → Accessibility.
    static let accessibility = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
}
