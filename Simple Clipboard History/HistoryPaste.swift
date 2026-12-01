import Cocoa

// MARK: - HistoryPaste

/// Copies text and then follows the Paste Automatically setting.
///
/// The history window and the split-list window both use this. The order
/// matches the history window: put the text on the clipboard, run the
/// caller's close step (the history window closes; the list window does
/// not), hand focus back, then either show "Copied — press ⌘V" or, only
/// when Paste Automatically is already on, post the same ⌘V as before.
/// This does not add a copy hotkey and does not post a keystroke unless
/// that existing setting is on.
enum HistoryPaste {

    /// - Parameter beforeHandoff: Runs after the clipboard write and before
    ///   focus is returned. The history window closes itself here.
    static func deliver(
        text: String,
        clipboardManager: ClipboardManager,
        previousApplication: NSRunningApplication?,
        beforeHandoff: () -> Void = {}
    ) {
        clipboardManager.copyPlainText(text)
        beforeHandoff()

        let handedOff = AppActivation.handOff(to: previousApplication)
        let autoPaste = UserDefaults.standard.bool(forKey: Preferences.pasteAutomatically)
        if autoPaste && handedOff && AccessibilityPermission.isTrusted {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                simulatePaste()
            }
        } else {
            CopyFeedbackHUD.show()
        }
    }

    /// Same session-tap ⌘V the history window used. Called only after Paste
    /// Automatically is on and Accessibility trust was confirmed.
    private static func simulatePaste() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let keyVDown = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: true)
        let keyVUp = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: false)
        keyVDown?.flags = .maskCommand
        keyVUp?.flags = .maskCommand
        keyVDown?.post(tap: .cgSessionEventTap)
        keyVUp?.post(tap: .cgSessionEventTap)
    }
}
