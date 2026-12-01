// Import Cocoa framework - provides all the UI and application foundation classes for macOS
import Cocoa
import ClipboardCore
// Import ServiceManagement - provides APIs for managing login items and launch services
import ServiceManagement

// MARK: - AppDelegate

/// The main application delegate that manages the app's lifecycle and coordinates all components.
///
/// Key Responsibilities:
/// - Sets up the menu bar interface (status bar item)
/// - Manages clipboard monitoring through ClipboardManager
/// - Handles global keyboard shortcuts through HotKeyManager
/// - Provides UI for viewing and selecting clipboard history
/// - Manages "Launch at Login" functionality
///
/// The @main attribute marks this as the entry point for the application.
/// NSApplicationDelegate is a protocol that receives notifications about the app's lifecycle.
@main
class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {

    // MARK: - Properties

    /// The status bar item that appears in the macOS menu bar.
    /// Optional because it might fail to create (though this is rare).
    var statusItem: NSStatusItem?

    /// Manages clipboard monitoring and maintains history of copied items.
    /// Uses implicitly unwrapped optional (!) because it's initialized in applicationDidFinishLaunching
    /// and will always exist after that point.
    var clipboardManager: ClipboardManager!

    /// Manages the global keyboard shortcut (Shift+Command+V).
    /// Implicitly unwrapped because it's initialized at startup and always exists after.
    var hotKeyManager: HotKeyManager!

    /// The floating window that displays clipboard history.
    /// Optional because the window is only created when the user requests to see history,
    /// and is nil when not displayed.
    var historyWindow: ClipboardHistoryWindow?

    /// The split-list panel. Kept here, not on the history window, because
    /// the history window closes itself as soon as this panel becomes key.
    var splitListWindow: SplitListWindow?

    /// Gates history access behind Touch ID / Apple Watch / password.
    /// See AuthManager for how the timeout-based re-authentication works.
    let authManager = AuthManager()

    /// First-launch window. Kept until the user dismisses it so the
    /// controller (and its window) are not released early.
    var welcomeController: WelcomeWindowController?

    /// Help window. Reused so Help doesn't stack a new window each time.
    var helpController: HelpWindowController?

    /// The pasteboard-access row is hidden until macOS says reads are denied.
    private let clipboardAccessItemIdentifier = NSUserInterfaceItemIdentifier("clipboardAccessStatus")
    private let clipboardAccessSeparatorIdentifier = NSUserInterfaceItemIdentifier("clipboardAccessSeparator")

    // MARK: - Application Lifecycle

    /// Called when the application finishes launching and is ready to run.
    ///
    /// This is where we set up all the components of our app:
    /// 1. Configure the app to run as a menu bar app (no dock icon)
    /// 2. Create the status bar item with icon and menu
    /// 3. Initialize clipboard monitoring
    /// 4. Register global keyboard shortcuts
    ///
    /// - Parameter notification: Contains information about the launch (we don't use it here)
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Configure app to be an "accessory" - this means:
        // - No dock icon (the app only appears in the menu bar)
        // - Can't be brought to front via Cmd+Tab
        // - Perfect for background utilities like clipboard managers
        // LSUIElement is also set in Info.plist so the Dock icon does not
        // flash before this line runs.
        NSApp.setActivationPolicy(.accessory)

        // Create a status bar item (the icon in the menu bar)
        // variableLength means the width adjusts to fit the content
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        // Set the icon for the status bar item
        // Using SF Symbols (systemSymbolName) for a native macOS look
        if let button = statusItem?.button {
            button.image = NSImage(
                systemSymbolName: "doc.on.clipboard",
                accessibilityDescription: "Clipboard History"
            )
        }

        // Create the menu that appears when clicking the status bar icon
        let menu = NSMenu()
        menu.delegate = self

        // Shown only when System Settings is set to always deny clipboard reads.
        // Hidden by default so a normal menu doesn't lead with an error.
        let accessItem = NSMenuItem(
            title: "Clipboard access is off — open Settings",
            action: #selector(openPasteboardSettings),
            keyEquivalent: ""
        )
        accessItem.identifier = clipboardAccessItemIdentifier
        accessItem.toolTip = "macOS is blocking clipboard reads. Choose Always Allow for Simple Clipboard History."
        accessItem.isHidden = true
        menu.addItem(accessItem)

        let accessSeparator = NSMenuItem.separator()
        accessSeparator.identifier = clipboardAccessSeparatorIdentifier
        accessSeparator.isHidden = true
        menu.addItem(accessSeparator)

        // Add menu items:
        // - #selector() converts a Swift method name to an Objective-C selector
        // - keyEquivalent is the keyboard shortcut (empty string means none)
        menu.addItem(NSMenuItem(
            title: "Show History (⇧⌘V)",
            action: #selector(showHistory),
            keyEquivalent: ""
        ))

        // Clear History menu item for security
        menu.addItem(NSMenuItem(
            title: "Clear History",
            action: #selector(clearHistory),
            keyEquivalent: ""
        ))

        // Add a visual separator line
        menu.addItem(NSMenuItem.separator())

        // Clear on Screen Lock toggle (security feature)
        menu.addItem(NSMenuItem(
            title: "Clear on Screen Lock",
            action: #selector(toggleClearOnLock),
            keyEquivalent: ""
        ))

        // Require Authentication submenu (security feature)
        // Lets the user choose when viewing history requires Touch ID /
        // Apple Watch / password: never, every time, or after a grace period
        let authMenuItem = NSMenuItem(title: "Require Authentication", action: nil, keyEquivalent: "")
        let authSubmenu = NSMenu()

        // Each option's tag stores its timeout in seconds (-1 = off, 0 = always)
        // The tag is how setAuthTimeout knows which option was clicked
        let authOptions: [(title: String, seconds: Int)] = [
            ("Off", -1),
            ("Every Time", 0),
            ("After 1 Minute", 60),
            ("After 15 Minutes", 900),
            ("After 1 Hour", 3600)
        ]
        for option in authOptions {
            let item = NSMenuItem(
                title: option.title,
                action: #selector(setAuthTimeout(_:)),
                keyEquivalent: ""
            )
            item.tag = option.seconds
            authSubmenu.addItem(item)
        }
        authMenuItem.submenu = authSubmenu
        menu.addItem(authMenuItem)

        // Launch at Login toggle
        menu.addItem(NSMenuItem(
            title: "Launch at Login",
            action: #selector(toggleLaunchAtLogin),
            keyEquivalent: ""
        ))

        // Off by default. Basic history never needs Accessibility; only this
        // opt-in setting synthesizes ⌘V.
        menu.addItem(NSMenuItem(
            title: "Paste Automatically",
            action: #selector(togglePasteAutomatically),
            keyEquivalent: ""
        ))

        menu.addItem(NSMenuItem.separator())

        // About and Help live in the status menu because a menu-bar app
        // (LSUIElement) does not show the Dock or the usual app menu.
        menu.addItem(NSMenuItem(
            title: "About Simple Clipboard History",
            action: #selector(showAbout(_:)),
            keyEquivalent: ""
        ))
        menu.addItem(NSMenuItem(
            title: "Help",
            action: #selector(showHelp(_:)),
            keyEquivalent: ""
        ))

        menu.addItem(NSMenuItem.separator())

        // Quit menu item - uses system's terminate method
        // keyEquivalent "q" means Cmd+Q will trigger this
        menu.addItem(NSMenuItem(
            title: "Quit",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        ))

        // Attach the menu to our status bar item
        statusItem?.menu = menu

        // Set the initial state of the "Launch at Login" menu item
        updateLaunchAtLoginMenuItem()

        // Set the initial state of the "Clear on Screen Lock" menu item
        updateClearOnLockMenuItem()

        // Set the initial checkmark in the "Require Authentication" submenu
        updateAuthTimeoutMenuItems()

        // Paste Automatically is off until the user turns it on.
        updatePasteAutomaticallyMenuItem()

        // Create the clipboard monitor and restore saved history.
        // Polling starts below, after the welcome window on a first launch,
        // so the pasteboard privacy alert is not the first thing on screen.
        clipboardManager = ClipboardManager()

        // Register the global hotkey (Shift+Command+V)
        // The closure (code in { }) is what happens when the hotkey is pressed
        // [weak self] prevents a retain cycle (memory leak) by not strongly capturing self
        hotKeyManager = HotKeyManager()
        hotKeyManager.registerHotKey { [weak self] in
            // self? is optional chaining - only calls showHistory if self still exists
            self?.showHistory()
        }

        // Screen lock, not display sleep. screensDidSleepNotification fires
        // when the display turns off, including when the Mac is still unlocked.
        // com.apple.screenIsLocked is the distributed notification posted for
        // a real lock (Control-Command-Q, or sleep that actually locks).
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(screenDidLock),
            name: Notification.Name("com.apple.screenIsLocked"),
            object: nil,
            suspensionBehavior: .deliverImmediately
        )

        // Restore history now, but don't read the live pasteboard until the
        // welcome window has explained the privacy alert. A later launch
        // starts monitoring immediately.
        clipboardManager.onAccessDeniedChange = { [weak self] _ in
            self?.updateClipboardAccessMenuItem()
        }
        updateClipboardAccessMenuItem()

        if WelcomeWindowController.shouldShow {
            showWelcome()
        } else {
            clipboardManager.startMonitoring()
        }
    }

    // MARK: - Menu Actions

    /// Displays the clipboard history window.
    ///
    /// This method is called when:
    /// - User clicks "Show History" in the menu bar menu
    /// - User presses the global hotkey (Shift+Command+V)
    ///
    /// The @objc attribute is required because this method is called via Objective-C's
    /// selector mechanism (used by NSMenuItem's action property).
    @objc func showHistory() {
        // IMPORTANT: Capture which application currently has focus BEFORE anything else -
        // before the authentication prompt appears AND before we show our window.
        // We'll need to return focus to this app after the user selects an item to paste.
        let previousApp = NSWorkspace.shared.frontmostApplication

        // Check whether the user needs to authenticate first (Touch ID / Apple
        // Watch / password). If the "Require Authentication" setting is Off or
        // the user authenticated recently, this calls back immediately with true.
        // The callback always runs on the main thread, so UI work is safe.
        authManager.authenticateIfNeeded { [weak self] success in
            // Only show history if authentication succeeded (or wasn't needed).
            // If the user cancelled or failed auth, do nothing - their history
            // stays hidden.
            guard success, let self = self else { return }

            self.presentHistoryWindow(previousApp: previousApp)
        }
    }

    /// Creates and presents the history window.
    ///
    /// Separated from showHistory() because the window can only be shown
    /// AFTER the authentication check completes (which may be asynchronous
    /// if the system prompt is displayed).
    ///
    /// - Parameter previousApp: The app that had focus before the user invoked
    ///   the history window (captured before any prompts appeared)
    private func presentHistoryWindow(previousApp: NSRunningApplication?) {
        // Close any existing history window first
        // This ensures we only have one window open at a time
        historyWindow?.close()

        // Create a new history window, passing in our clipboard manager
        // and the previously active application so it can restore focus later
        historyWindow = ClipboardHistoryWindow(
            clipboardManager: clipboardManager,
            previousApplication: previousApp
        )
        historyWindow?.onSplitItem = { [weak self] item in
            // Next turn, so the history row button finishes before its window
            // resigns key and closes.
            DispatchQueue.main.async {
                self?.presentSplitList(for: item, previousApp: previousApp)
            }
        }

        // Ask to become the active app before making the window key, so number
        // keys reach the list. On macOS 14 and later this is a request, and
        // the frontmost app is named as the source of that request.
        AppActivation.activateOurApp(from: previousApp)

        // Show the window (makes it visible)
        // showWindow is a method on NSWindowController that shows its managed window
        historyWindow?.showWindow(nil)

        // Bring the window to the front and make it the key window (receives keyboard input)
        // Note: makeKeyAndOrderFront is a method on NSWindow, not NSWindowController
        // So we access it through the window property
        historyWindow?.window?.makeKeyAndOrderFront(nil)
    }

    /// Shows the values inside one history item. Copying a value uses the
    /// same Paste Automatically path as choosing the whole item. There is
    /// no new hotkey.
    private func presentSplitList(for item: ClipboardManager.ClipboardItem, previousApp: NSRunningApplication?) {
        guard ListParser.canSplit(item.content) else { return }
        let panel = SplitListWindow(
            clipboardManager: clipboardManager,
            sourceItem: item,
            previousApplication: previousApp
        )
        panel.onClose = { [weak self] in
            self?.splitListWindow = nil
        }
        splitListWindow = panel
        panel.showWindow(nil)
        panel.window?.makeKeyAndOrderFront(nil)
    }

    /// Sets the authentication timeout from a "Require Authentication" menu selection.
    ///
    /// The menu item's tag holds the timeout in seconds (-1 = off, 0 = every time).
    ///
    /// - Parameter sender: The clicked submenu item
    @objc func setAuthTimeout(_ sender: NSMenuItem) {
        authManager.timeout = TimeInterval(sender.tag)

        // If the user just turned the feature on or shortened the window,
        // make it take effect immediately rather than honoring an old grace period
        authManager.lockNow()

        // Move the checkmark to the newly selected option
        updateAuthTimeoutMenuItems()
    }

    /// Updates the checkmarks in the "Require Authentication" submenu so the
    /// currently active option shows a check.
    ///
    /// Called at launch and after the user picks a different option.
    func updateAuthTimeoutMenuItems() {
        // Find the submenu by walking the menu structure
        guard let menu = statusItem?.menu,
              let authItem = menu.item(withTitle: "Require Authentication"),
              let submenu = authItem.submenu else { return }

        // Check the item whose tag matches the current setting, uncheck the rest
        let currentTimeout = Int(authManager.timeout)
        for item in submenu.items {
            item.state = item.tag == currentTimeout ? .on : .off
        }
    }

    /// Toggles the "Launch at Login" setting.
    ///
    /// Uses macOS's ServiceManagement framework to register/unregister the app
    /// as a login item. This is the modern way to handle launch at login
    /// (available in macOS 13+).
    ///
    /// If the operation fails, displays an alert to the user.
    @objc func toggleLaunchAtLogin() {
        // Check current status - is the app already set to launch at login?
        let currentStatus = SMAppService.mainApp.status == .enabled

        // Try to update the setting
        // 'do-catch' handles errors that might occur
        do {
            if currentStatus {
                // Currently enabled, so disable it
                try SMAppService.mainApp.unregister()
            } else {
                // Currently disabled, so enable it
                try SMAppService.mainApp.register()
            }

            // Update the menu item to show the new state (checkmark on/off)
            updateLaunchAtLoginMenuItem()

        } catch {
            // If something went wrong, show an error dialog
            // NSAlert is a standard macOS dialog box
            let alert = NSAlert()
            alert.messageText = "Failed to update launch at login"
            alert.informativeText = error.localizedDescription
            alert.alertStyle = .warning

            // runModal() displays the alert and waits for user to dismiss it
            alert.runModal()
        }
    }

    /// Updates the checkmark state of the "Launch at Login" menu item.
    ///
    /// This is called after toggling the setting or when the app first launches
    /// to ensure the menu item accurately reflects the current state.
    func updateLaunchAtLoginMenuItem() {
        // Try to get the menu and find the "Launch at Login" item
        // Using 'if let' for safe optional unwrapping
        if let menu = statusItem?.menu,
           let item = menu.item(withTitle: "Launch at Login") {
            // Set the menu item's state to show a checkmark (on) or no checkmark (off)
            // Uses a ternary operator: condition ? valueIfTrue : valueIfFalse
            item.state = SMAppService.mainApp.status == .enabled ? .on : .off
        }
    }

    /// Clears all clipboard history.
    ///
    /// This is a manual security action that immediately deletes all stored
    /// clipboard items from memory. Useful when you've copied sensitive data
    /// (passwords, credit cards, etc.) and want to ensure it's removed.
    @objc func clearHistory() {
        clipboardManager.clearHistory()
        splitListWindow?.close()
        splitListWindow = nil
    }

    /// Toggles the "Clear on Screen Lock" security setting.
    ///
    /// When enabled, clipboard history is automatically cleared when the
    /// screen locks. Display sleep alone does not clear it: the Mac may
    /// still be unlocked. This prevents sensitive data from being accessible
    /// if someone else unlocks the Mac later.
    ///
    /// The preference is saved using UserDefaults so it persists across app launches.
    @objc func toggleClearOnLock() {
        // Get current setting (default is false if never set)
        let currentSetting = UserDefaults.standard.bool(forKey: Preferences.clearOnScreenLock)

        // Toggle it
        UserDefaults.standard.set(!currentSetting, forKey: Preferences.clearOnScreenLock)

        // Update the menu item checkmark
        updateClearOnLockMenuItem()
    }

    /// Updates the checkmark state of the "Clear on Screen Lock" menu item.
    ///
    /// Called after toggling the setting or when the app first launches
    /// to ensure the menu item reflects the saved preference.
    func updateClearOnLockMenuItem() {
        // Get the saved preference (defaults to false)
        let isEnabled = UserDefaults.standard.bool(forKey: Preferences.clearOnScreenLock)

        // Find the menu item and update its checkmark
        if let menu = statusItem?.menu,
           let item = menu.item(withTitle: "Clear on Screen Lock") {
            item.state = isEnabled ? .on : .off
        }
    }

    /// Called when the screen actually locks.
    ///
    /// The notification is `com.apple.screenIsLocked`. It fires when:
    /// - The user locks the screen (Control-Command-Q)
    /// - The lock screen comes up after sleep or the screen saver
    ///
    /// It does not fire for display sleep while the session stays unlocked.
    /// Clearing on that notification was wrong: closing the lid or letting
    /// the display sleep wiped history even though nobody had locked the Mac.
    ///
    /// Re-authentication is separate from clearing. The grace period is
    /// dropped on every lock, even when "Clear on Screen Lock" is off, so
    /// unlocking the Mac does not leave history open. The history window is
    /// closed so its contents are not left up over the lock screen.
    @objc func screenDidLock() {
        historyWindow?.close()
        historyWindow = nil
        splitListWindow?.close()
        splitListWindow = nil

        // Check if the user has enabled the "clear on lock" feature
        let shouldClear = UserDefaults.standard.bool(forKey: Preferences.clearOnScreenLock)

        // If enabled, clear the history and any split lists (memory and the
        // encrypted files). The history cap is not involved.
        if shouldClear {
            clipboardManager.clearHistory()
        }

        // Always require re-authentication after the screen locks (if the
        // "Require Authentication" feature is enabled). Someone unlocking
        // the Mac later shouldn't inherit an old authentication grace period.
        // This is not tied to display sleep.
        authManager.lockNow()
    }

    /// Called just before the application terminates.
    ///
    /// This is our chance to clean up resources. We stop monitoring the clipboard
    /// to properly invalidate the timer and release resources.
    ///
    /// - Parameter notification: Contains information about termination (unused here)
    func applicationWillTerminate(_ notification: Notification) {
        // Stop the clipboard monitoring timer
        clipboardManager.stopMonitoring()
        DistributedNotificationCenter.default().removeObserver(self)
    }

    // MARK: - Welcome, About, and Help

    /// Shows the first-launch window. Clipboard polling starts when it closes,
    /// so the explanation is on screen before macOS can show the pasteboard alert.
    private func showWelcome() {
        let controller = WelcomeWindowController { [weak self] in
            self?.clipboardManager.startMonitoring()
            self?.updateClipboardAccessMenuItem()
            // Drop the controller after windowWillClose returns. Releasing it
            // inside that callback releases the window mid-close.
            DispatchQueue.main.async {
                self?.welcomeController = nil
            }
        }
        welcomeController = controller
        controller.present()
    }

    /// Standard About panel. The copyright and version come from Info.plist.
    @objc func showAbout(_ sender: Any?) {
        AppActivation.activateOurApp(from: NSWorkspace.shared.frontmostApplication)
        let credits = NSAttributedString(
            string: "History stays on this Mac, encrypted with CryptoKit. Nothing is collected or sent off the device.",
            attributes: [
                .font: NSFont.systemFont(ofSize: 11),
                .foregroundColor: NSColor.labelColor
            ]
        )
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }

    /// In-app help. No network request.
    @objc func showHelp(_ sender: Any?) {
        if helpController == nil {
            helpController = HelpWindowController()
        }
        AppActivation.activateOurApp(from: NSWorkspace.shared.frontmostApplication)
        helpController?.showWindow(nil)
        helpController?.window?.makeKeyAndOrderFront(nil)
    }

    // MARK: - Paste Automatically

    /// Toggles synthesized ⌘V. Off by default.
    ///
    /// Turning it on asks for Accessibility permission. If the prompt does
    /// not appear (the App Sandbox often suppresses it) or the user has not
    /// granted access yet, the preference is still saved and every paste
    /// falls back to copying plus the "Copied — press ⌘V" HUD.
    @objc func togglePasteAutomatically() {
        let currentlyOn = UserDefaults.standard.bool(forKey: Preferences.pasteAutomatically)
        if currentlyOn {
            UserDefaults.standard.set(false, forKey: Preferences.pasteAutomatically)
            updatePasteAutomaticallyMenuItem()
            return
        }

        let trusted = AccessibilityPermission.promptIfNeeded()
        UserDefaults.standard.set(true, forKey: Preferences.pasteAutomatically)
        updatePasteAutomaticallyMenuItem()
        if !trusted {
            AccessibilityPermission.showDeniedGuidance()
        }
    }

    /// Puts a check next to Paste Automatically when the setting is on.
    func updatePasteAutomaticallyMenuItem() {
        let isOn = UserDefaults.standard.bool(forKey: Preferences.pasteAutomatically)
        if let menu = statusItem?.menu,
           let item = menu.item(withTitle: "Paste Automatically") {
            item.state = isOn ? .on : .off
        }
    }

    // MARK: - Clipboard access status

    /// Refreshes checkmarks and the pasteboard-denied row when the menu opens.
    @objc func menuWillOpen(_ menu: NSMenu) {
        clipboardManager?.refreshAccessStatus()
        updateClipboardAccessMenuItem()
        updatePasteAutomaticallyMenuItem()
        updateLaunchAtLoginMenuItem()
        updateClearOnLockMenuItem()
        updateAuthTimeoutMenuItems()
    }

    /// Shows or hides the "clipboard access is off" row.
    func updateClipboardAccessMenuItem() {
        guard let menu = statusItem?.menu else { return }
        let denied = clipboardManager?.isAccessDenied ?? false
        menu.item(withIdentifier: clipboardAccessItemIdentifier)?.isHidden = !denied
        menu.item(withIdentifier: clipboardAccessSeparatorIdentifier)?.isHidden = !denied
    }

    /// Opens Privacy & Security → Paste from Other Apps.
    @objc func openPasteboardSettings() {
        NSWorkspace.shared.open(SystemSettings.pasteboard)
    }
}
