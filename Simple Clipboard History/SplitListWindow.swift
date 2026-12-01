import Cocoa
import ClipboardCore

// MARK: - SplitListWindow

/// Floating panel of one history item split into values.
///
/// Unlike the history window, this stays open after a click and after it
/// loses key focus. The user may paste several values, in any order, and
/// the other app has to be frontmost while this panel remains.
/// Closing it does not clear the list. "Paste and remove" does.
final class SplitListWindow: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {

    private let clipboardManager: ClipboardManager
    private let previousApplication: NSRunningApplication?
    private var record: SplitListRecord

    private var tableView: NSTableView!
    private var separatorPopup: NSPopUpButton!
    private var pasteAndRemoveCheckbox: NSButton!
    private var capLabel: NSTextField!
    private var emptyLabel: NSTextField!
    private var closeButton: NSButton!

    /// Called when the user closes the panel, including the Close button
    /// shown after every value has been used.
    var onClose: (() -> Void)?

    init(
        clipboardManager: ClipboardManager,
        sourceItem: ClipboardManager.ClipboardItem,
        previousApplication: NSRunningApplication?
    ) {
        self.clipboardManager = clipboardManager
        self.previousApplication = previousApplication
        // ensureSplitList creates the record the first time and returns the
        // saved one after that, so removed values are not filled back in.
        self.record = clipboardManager.ensureSplitList(for: sourceItem)
            ?? SplitListRecord(
                sourceItemID: sourceItem.id,
                sourceText: sourceItem.content,
                separator: .newline,
                values: [],
                totalInSource: 0
            )

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 460),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Split List"
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isReleasedWhenClosed = false
        window.isRestorable = false

        super.init(window: window)
        window.delegate = self
        setupUI()
        centerWindow()
        reload()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func windowWillClose(_ notification: Notification) {
        onClose?()
    }

    private func setupUI() {
        guard let content = window?.contentView else { return }
        let width = content.bounds.width

        separatorPopup = NSPopUpButton(frame: NSRect(x: 16, y: content.bounds.height - 48, width: 160, height: 26))
        separatorPopup.autoresizingMask = [.minYMargin]
        for separator in ListSeparator.allCases {
            separatorPopup.addItem(withTitle: separator.title)
            separatorPopup.lastItem?.representedObject = separator.rawValue
        }
        separatorPopup.target = self
        separatorPopup.action = #selector(separatorChanged)
        content.addSubview(separatorPopup)

        pasteAndRemoveCheckbox = NSButton(
            checkboxWithTitle: "Paste and remove",
            target: self,
            action: #selector(pasteAndRemoveChanged)
        )
        pasteAndRemoveCheckbox.frame = NSRect(x: 188, y: content.bounds.height - 48, width: 176, height: 26)
        pasteAndRemoveCheckbox.autoresizingMask = [.minYMargin]
        pasteAndRemoveCheckbox.state = UserDefaults.standard.bool(forKey: Preferences.splitListPasteAndRemove) ? .on : .off
        content.addSubview(pasteAndRemoveCheckbox)

        capLabel = NSTextField(labelWithString: "")
        capLabel.frame = NSRect(x: 16, y: content.bounds.height - 72, width: width - 32, height: 18)
        capLabel.autoresizingMask = [.width, .minYMargin]
        capLabel.font = NSFont.systemFont(ofSize: 12)
        capLabel.textColor = .secondaryLabelColor
        content.addSubview(capLabel)

        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: width, height: content.bounds.height - 84))
        scroll.autoresizingMask = [.width, .height]
        scroll.hasVerticalScroller = true
        tableView = NSTableView(frame: scroll.bounds)
        tableView.headerView = nil
        tableView.delegate = self
        tableView.dataSource = self
        tableView.target = self
        tableView.action = #selector(rowClicked)
        tableView.rowHeight = 36
        tableView.usesAlternatingRowBackgroundColors = true
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("ValueColumn"))
        column.width = width
        tableView.addTableColumn(column)
        scroll.documentView = tableView
        content.addSubview(scroll)

        emptyLabel = NSTextField(labelWithString: "All items used")
        emptyLabel.frame = NSRect(x: 16, y: content.bounds.midY, width: width - 32, height: 24)
        emptyLabel.alignment = .center
        emptyLabel.font = NSFont.systemFont(ofSize: 15, weight: .medium)
        emptyLabel.autoresizingMask = [.width, .minYMargin, .maxYMargin]
        emptyLabel.isHidden = true
        content.addSubview(emptyLabel)

        closeButton = NSButton(title: "Close", target: self, action: #selector(closeClicked))
        closeButton.frame = NSRect(x: (width - 80) / 2, y: content.bounds.midY - 40, width: 80, height: 28)
        closeButton.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin, .maxYMargin]
        closeButton.isHidden = true
        content.addSubview(closeButton)

        window?.makeFirstResponder(tableView)
    }

    private func centerWindow() {
        guard let window = window, let screen = NSScreen.main else { return }
        let visible = screen.visibleFrame
        let frame = window.frame
        window.setFrameOrigin(NSPoint(
            x: visible.midX - frame.width / 2,
            y: visible.midY - frame.height / 2
        ))
    }

    private func reload() {
        if let saved = clipboardManager.splitList(for: record.sourceItemID), saved.id == record.id {
            record = saved
        }
        selectSeparator(record.separator)
        capLabel.stringValue = record.capCaption ?? ""
        let empty = record.values.isEmpty
        tableView.enclosingScrollView?.isHidden = empty
        emptyLabel.isHidden = !empty
        closeButton.isHidden = !empty
        tableView.reloadData()
    }

    private func selectSeparator(_ separator: ListSeparator) {
        let titles = ListSeparator.allCases.map(\.title)
        if let index = titles.firstIndex(of: separator.title) {
            separatorPopup.selectItem(at: index)
        }
    }

    @objc private func separatorChanged() {
        guard let raw = separatorPopup.selectedItem?.representedObject as? String,
              let separator = ListSeparator(rawValue: raw),
              let updated = clipboardManager.updateSplitListSeparator(separator, listID: record.id) else {
            return
        }
        record = updated
        reload()
    }

    @objc private func pasteAndRemoveChanged() {
        let enabled = pasteAndRemoveCheckbox.state == .on
        UserDefaults.standard.set(enabled, forKey: Preferences.splitListPasteAndRemove)
    }

    @objc private func rowClicked() {
        let row = tableView.clickedRow
        guard record.values.indices.contains(row) else { return }
        let value = record.values[row]
        // Same copy / optional ⌘V path as a history row. This panel stays open.
        HistoryPaste.deliver(
            text: value,
            clipboardManager: clipboardManager,
            previousApplication: previousApplication
        )
        guard pasteAndRemoveCheckbox.state == .on else { return }
        if let updated = clipboardManager.removeSplitListValue(listID: record.id, at: row) {
            record = updated
        } else {
            record.values = []
        }
        reload()
    }

    @objc private func closeClicked() {
        close()
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        record.values.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard record.values.indices.contains(row) else { return nil }
        let cell = NSTableCellView()
        let label = NSTextField(labelWithString: record.values[row])
        label.frame = NSRect(x: 12, y: 8, width: tableView.bounds.width - 24, height: 20)
        label.font = NSFont.systemFont(ofSize: 13)
        label.lineBreakMode = .byTruncatingTail
        cell.addSubview(label)
        cell.textField = label
        return cell
    }
}
