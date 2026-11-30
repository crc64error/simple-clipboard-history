// Import Cocoa for the guidance alert and for opening System Settings.
import Cocoa
// Import ApplicationServices for the Accessibility trust check.
// Carbon hotkeys do not need this. Only synthesized ⌘V does.
import ApplicationServices

// MARK: - AccessibilityPermission

/// Asks for Accessibility permission when the user turns on Paste Automatically.
///
/// Posting a synthetic ⌘V requires the user to enable the app under
/// Privacy & Security → Accessibility. The basic clipboard history path
/// never calls this. Inside the App Sandbox the system prompt is not
/// guaranteed to appear, so a denial falls back to copy-only behavior
/// and this type explains how to turn the permission on by hand.
enum AccessibilityPermission {

    /// True when this process may post synthetic key events.
    static var isTrusted: Bool {
        AXIsProcessTrusted()
    }

    /// Returns the current trust state. When the app is not yet trusted,
    /// passes `kAXTrustedCheckOptionPrompt` so macOS can show its prompt.
    ///
    /// The call returns immediately. If a prompt is shown, the result is
    /// still false until the user enables the app and this is checked again.
    @discardableResult
    static func promptIfNeeded() -> Bool {
        // The constant is an Unmanaged CFString owned by the system.
        // takeUnretainedValue borrows it; we must not release it.
        let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [promptKey: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    /// Explains the permission and offers to open the Accessibility pane.
    ///
    /// Shown when the user opts in but trust is not granted yet. Paste
    /// still works as a copy: the history window tells them to press ⌘V.
    static func showDeniedGuidance() {
        let alert = NSAlert()
        alert.messageText = "Accessibility permission needed to paste automatically"
        alert.informativeText = "Paste Automatically sends ⌘V to the app you were using. macOS only allows that after you enable Simple Clipboard History under System Settings → Privacy & Security → Accessibility. If no prompt appeared, open that pane and turn the app on. Until then, choosing an item copies it so you can press ⌘V yourself."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Open Accessibility Settings")
        alert.addButton(withTitle: "Not Now")

        // An accessory app has no Dock icon. Activate so the alert is visible.
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(SystemSettings.accessibility)
        }
    }
}
