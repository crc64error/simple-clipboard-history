// Import Cocoa for the first-launch and Help windows.
import Cocoa

// MARK: - InfoWindow

/// Shared layout for the welcome and Help windows.
///
/// Both are plain titled windows: a heading, wrapping body text, and buttons.
/// The window is resized to the text so nothing is clipped.
enum InfoWindow {

    /// Creates a floating window and installs the text. The caller owns it.
    static func make(
        title: String,
        heading: String,
        message: String,
        primaryTitle: String,
        primaryAction: Selector,
        secondaryTitle: String? = nil,
        secondaryAction: Selector? = nil,
        target: AnyObject
    ) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 360),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = title
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isReleasedWhenClosed = false
        window.isRestorable = false

        guard let content = window.contentView else { return window }

        let headingField = NSTextField(wrappingLabelWithString: heading)
        headingField.font = NSFont.systemFont(ofSize: 18, weight: .semibold)
        headingField.preferredMaxLayoutWidth = 472

        let bodyField = NSTextField(wrappingLabelWithString: message)
        bodyField.font = NSFont.systemFont(ofSize: 13)
        bodyField.textColor = .labelColor
        bodyField.preferredMaxLayoutWidth = 472

        let primary = NSButton(title: primaryTitle, target: target, action: primaryAction)
        primary.bezelStyle = .rounded
        primary.keyEquivalent = "\r"

        let buttonRow = NSStackView()
        buttonRow.orientation = .horizontal
        buttonRow.spacing = 8
        buttonRow.alignment = .centerY
        // A low-hugging spacer pushes the buttons to the trailing edge.
        let spacer = NSView()
        spacer.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        buttonRow.addArrangedSubview(spacer)
        if let secondaryTitle, let secondaryAction {
            let secondary = NSButton(title: secondaryTitle, target: target, action: secondaryAction)
            secondary.bezelStyle = .rounded
            buttonRow.addArrangedSubview(secondary)
        }
        buttonRow.addArrangedSubview(primary)

        let stack = NSStackView(views: [headingField, bodyField, buttonRow])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)

        // Leading alignment sizes each row to its intrinsic width. Pin the
        // text and the button row to the stack so the text wraps at the
        // window width and the spacer can push the buttons to the right.
        headingField.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        bodyField.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        buttonRow.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

        // Pin the stack inside the content view. The content view keeps the
        // autoresizing mask the window gives it; a fixed content size leaves
        // room for the wrapped text (preferredMaxLayoutWidth is 472).
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -20)
        ])

        window.setContentSize(NSSize(width: 520, height: 620))
        window.center()
        return window
    }
}

// MARK: - WelcomeWindowController

/// Shown once, the first time the app launches.
///
/// A menu-bar app with LSUIElement does not appear in the Dock, so App Review
/// needs a normal window that explains where the app went. The same window
/// explains the macOS 15.4 pasteboard alert before that alert can appear:
/// clipboard monitoring does not start until this window is dismissed.
final class WelcomeWindowController: NSWindowController, NSWindowDelegate {

    /// True until the user has dismissed the window once.
    static var shouldShow: Bool {
        !UserDefaults.standard.bool(forKey: Preferences.hasShownWelcome)
    }

    private let onDismiss: () -> Void
    private var didDismiss = false

    init(onDismiss: @escaping () -> Void) {
        self.onDismiss = onDismiss
        // super.init has to run before self can be a button target.
        super.init(window: nil)
        let window = InfoWindow.make(
            title: "Welcome to Simple Clipboard History",
            heading: "This app lives in the menu bar",
            message: """
            Look for the clipboard icon at the top of the screen. There is no Dock icon. The menu on that icon has Show History, About, and Help.

            Simple Clipboard History keeps your last 10 copied text items on this Mac. History is encrypted with Apple's CryptoKit before it is written to disk, and the key stays in the Keychain. Nothing is collected or sent off this Mac.

            macOS will ask for permission to read the clipboard. Choose Always Allow so new copies can be saved without a prompt every time. You can change this later in System Settings → Privacy & Security → Paste from Other Apps. The app appears in that list after the first prompt.

            Press ⇧⌘V to open history. Choosing an item copies it — then press ⌘V to paste. Paste Automatically is off until you turn it on in the menu.
            """,
            primaryTitle: "Continue",
            primaryAction: #selector(continueClicked),
            secondaryTitle: "Open Pasteboard Settings",
            secondaryAction: #selector(openPasteboardSettings),
            target: self
        )
        self.window = window
        window.delegate = self
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Brings the window forward. Called from applicationDidFinishLaunching.
    func present() {
        AppActivation.activateOurApp(from: NSWorkspace.shared.frontmostApplication)
        showWindow(nil)
        window?.center()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        finish()
    }

    @objc private func continueClicked() {
        window?.close()
    }

    @objc private func openPasteboardSettings() {
        NSWorkspace.shared.open(SystemSettings.pasteboard)
    }

    /// Records that the window was shown, then lets the app start monitoring.
    /// The close button counts as dismissing it.
    private func finish() {
        guard !didDismiss else { return }
        didDismiss = true
        UserDefaults.standard.set(true, forKey: Preferences.hasShownWelcome)
        onDismiss()
    }

}

// MARK: - HelpWindowController

/// In-app help, opened from the status menu and the app's Help menu.
///
/// The text stays in the app. There is no support website request and no
/// network call.
final class HelpWindowController: NSWindowController {

    init() {
        super.init(window: nil)
        self.window = InfoWindow.make(
            title: "Simple Clipboard History Help",
            heading: "How to use Simple Clipboard History",
            message: """
            The clipboard icon in the menu bar opens the menu. Show History, or press ⇧⌘V, lists your last 10 text copies.

            Press 1–9 or 0, double-click a row, or press Return to choose an item. That copies it. Press ⌘V in the app you were using. Turn on Paste Automatically in the menu if you want the app to send ⌘V for you. That setting is off until you turn it on, and it needs Accessibility permission. If permission is missing, the app copies the item and shows “Copied — press ⌘V”.

            The trash icon, or the Delete key, removes one item. Clear History removes every item, including the encrypted copy on disk. Clear on Screen Lock does that when the screen locks (Control-Command-Q), not when the display only goes to sleep.

            Require Authentication asks for Touch ID, Apple Watch, or your password before showing history. Launch at Login is off until you turn it on.

            If the menu says clipboard access is off, open System Settings → Privacy & Security → Paste from Other Apps and choose Always Allow.

            History never leaves this Mac. It is encrypted with CryptoKit. The key is in the Keychain. The app does not use the network.
            """,
            primaryTitle: "Close",
            primaryAction: #selector(closeHelp),
            target: self
        )
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func closeHelp() {
        window?.close()
    }
}
