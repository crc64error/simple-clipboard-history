// Import Cocoa for the non-activating panel that confirms a copy.
import Cocoa

// MARK: - CopyFeedbackHUD

/// A small confirmation that appears when an item was copied and not auto-pasted.
///
/// The panel never becomes key (`nonactivatingPanel`) and ignores clicks, so
/// focus can stay in the app the user was typing in. They press ⌘V themselves.
enum CopyFeedbackHUD {

    /// The message shown for the default, copy-only path.
    static let message = "Copied — press ⌘V"

    /// Kept alive until the panel hides itself. A panel with no owner closes.
    private static var panel: NSPanel?

    /// Cancelled when a newer confirmation replaces one that is still visible.
    private static var dismissWork: DispatchWorkItem?

    /// Shows `message` near the menu bar for a moment.
    static func show(_ message: String = CopyFeedbackHUD.message) {
        dismissWork?.cancel()

        let panel = makePanel(message: message)
        if let screen = NSScreen.main ?? panel.screen {
            let visible = screen.visibleFrame
            let size = panel.frame.size
            // Sit just under the menu bar, centered, so it reads as status
            // and not as a document window.
            panel.setFrameOrigin(NSPoint(
                x: visible.midX - size.width / 2,
                y: visible.maxY - size.height - 12
            ))
        }

        panel.orderFrontRegardless()
        self.panel = panel

        let work = DispatchWorkItem {
            panel.orderOut(nil)
            if self.panel === panel {
                self.panel = nil
            }
        }
        dismissWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: work)
    }

    /// Builds a borderless HUD panel. The caller positions and shows it.
    private static func makePanel(message: String) -> NSPanel {
        let width: CGFloat = 240
        let height: CGFloat = 44

        let background = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        background.material = .hudWindow
        background.blendingMode = .behindWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 10
        background.layer?.masksToBounds = true

        let label = NSTextField(labelWithString: message)
        label.frame = background.bounds.insetBy(dx: 12, dy: 8)
        label.autoresizingMask = [.width, .height]
        label.alignment = .center
        label.font = NSFont.systemFont(ofSize: 15, weight: .medium)
        label.textColor = .labelColor
        background.addSubview(label)

        let panel = NSPanel(
            contentRect: background.bounds,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.contentView = background
        return panel
    }
}
