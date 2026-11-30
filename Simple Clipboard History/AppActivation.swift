// Import Cocoa for NSApp and NSRunningApplication.
import Cocoa

// MARK: - AppActivation

/// Focus changes for a menu-bar app on macOS 14 and later.
///
/// `NSApp.activate(ignoringOtherApps:)` is deprecated, and on macOS 14 and
/// later the flag is ignored. Activation is a request. A hotkey utility
/// names the frontmost app when it asks to become key, and yields before
/// it hands focus back so ⌘V reaches the app the user was typing in.
enum AppActivation {

    /// Asks macOS to make this app active so a window can become key.
    static func activateOurApp(from frontmost: NSRunningApplication?) {
        let current = NSRunningApplication.current
        if let frontmost, frontmost.processIdentifier != current.processIdentifier {
            current.activate(from: frontmost, options: [])
        } else {
            NSApp.activate()
        }
    }

    /// Hands focus to another app. Returns whether the system accepted it.
    ///
    /// False when there is no other app. Callers then keep the copied text
    /// on the clipboard and tell the user to press ⌘V.
    @discardableResult
    static func handOff(to app: NSRunningApplication?) -> Bool {
        let current = NSRunningApplication.current
        guard let app, app.processIdentifier != current.processIdentifier else {
            return false
        }
        NSApp.yieldActivation(to: app)
        return app.activate(from: current, options: [])
    }
}
