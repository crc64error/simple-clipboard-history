import ClipboardAuth
import ClipboardCore
import SwiftUI
import UIKit

/// In-memory view of the shared history, plus the lock and the paste actions.
///
/// Capture never runs in the background. iOS only allows a pasteboard read
/// while the app is frontmost, and this type only reads after an unlock when
/// "Check clipboard when opened" is on. The system Paste button is the path
/// that does not prompt.
@MainActor
final class HistoryModel: ObservableObject {
    @Published private(set) var items: [ClipboardItem] = []
    @Published private(set) var isUnlocked = false
    @Published private(set) var isAuthenticating = false
    /// True while the list must not be on screen (app switcher, device lock,
    /// or waiting for Face ID). Independent of the grace period.
    @Published private(set) var contentsHidden = true
    @Published private(set) var containerAvailable = true
    @Published var statusMessage: String?
    @Published var toast: String?
    @Published var autoCheckOnOpen: Bool
    @Published var historyLimit: Int
    @Published var lockTimeout: TimeInterval

    private let store: HistoryStore
    private let auth: AuthManager
    private var changeObserver: HistoryChangeObserver?
    private var toastGeneration = 0
    private var isCapturing = false

    init() {
        let defaults = SharedSettings.defaults
        store = HistoryStore()
        auth = AuthManager(defaults: defaults)
        autoCheckOnOpen = SharedSettings.autoCheckOnOpen(in: defaults)
        historyLimit = SharedSettings.historyLimit(in: defaults)
        lockTimeout = SharedSettings.lockTimeout(in: defaults)
        containerAvailable = AppIdentity.historyFileURL() != nil
        changeObserver = HistoryChangeObserver { [weak self] in
            Task { @MainActor in
                self?.reloadFromStore()
            }
        }
    }

    func scenePhaseChanged(_ phase: ScenePhase) {
        switch phase {
        case .active:
            unlockIfNeeded()
        case .inactive, .background:
            // Hide rows before iOS snapshots the app. Leave the grace period
            // alone so a quick app switch does not ask again.
            contentsHidden = true
        @unknown default:
            contentsHidden = true
        }
    }

    func unlockIfNeeded() {
        guard !isAuthenticating else { return }
        isAuthenticating = true
        auth.authenticateIfNeeded { [weak self] granted in
            // AuthManager always calls back on the main queue, including the
            // paths that return immediately. assumeIsolated keeps that update
            // synchronous so a second scene callback in the same turn sees
            // the finished state instead of a stuck "waiting" flag.
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isAuthenticating = false
                self.isUnlocked = granted
                self.contentsHidden = !granted
                guard granted else { return }
                self.reloadFromStore()
                self.autoCheckIfEnabled()
            }
        }
    }

    /// Device lock. Mirrors the Mac app clearing its grace period when the
    /// screen locks. Switching apps does not call this.
    func lockAfterDeviceLock() {
        auth.lockNow()
        contentsHidden = true
        if auth.timeout != AuthManager.timeoutOff {
            isUnlocked = false
        }
    }

    func reloadFromStore() {
        containerAvailable = AppIdentity.historyFileURL() != nil
        items = store.load()
        statusMessage = store.lastProblem
    }

    func importFromPasteControl(_ providers: [NSItemProvider]) {
        // Read marker types now, while UIKit is still inside the paste
        // button's action. A later Task is too late to touch the general
        // pasteboard without risking a prompt.
        let markers = providers.flatMap(\.registeredTypeIdentifiers)
            + UIPasteboard.general.itemProviders.flatMap(\.registeredTypeIdentifiers)
        let changeCount = UIPasteboard.general.changeCount
        Task {
            let capture = await PasteboardCapture.fromProviders(providers, typeIdentifiers: markers)
            addFromCapture(capture)
            SharedSettings.setLastHandledChangeCount(changeCount)
        }
    }

    func copyToPasteboard(_ item: ClipboardItem) {
        copyPlainText(item.text)
    }

    /// Copies one split-list value the same way a history row copies: onto
    /// the clipboard, with feedback, and without reading the pasteboard.
    /// iOS has no Paste Automatically setting, so this does not type into
    /// another app. When Paste and remove is on, the row is dropped after
    /// the copy. The returned record is the list after that change.
    @discardableResult
    func copySplitValue(_ value: String, listID: UUID, index: Int) -> SplitListRecord? {
        copyPlainText(value)
        guard SharedSettings.splitListPasteAndRemove() else {
            return splitList(id: listID)
        }
        var book = SplitListBook(lists: store.loadLists())
        _ = book.removeValue(at: index, listID: listID)
        guard store.saveLists(book.lists) else {
            statusMessage = store.lastProblem
            return splitList(id: listID)
        }
        return book.list(id: listID)
    }

    func canSplit(_ item: ClipboardItem) -> Bool {
        ListParser.canSplit(item.text)
    }

    func ensureSplitList(for item: ClipboardItem) -> SplitListRecord? {
        var book = SplitListBook(lists: store.loadLists())
        let before = book.lists
        let record = book.listForSource(id: item.id, text: item.text)
        if book.lists != before, !store.saveLists(book.lists) {
            statusMessage = store.lastProblem
        }
        return record
    }

    func updateSplitSeparator(_ separator: ListSeparator, listID: UUID) -> SplitListRecord? {
        var book = SplitListBook(lists: store.loadLists())
        _ = book.setSeparator(separator, listID: listID)
        guard store.saveLists(book.lists) else {
            statusMessage = store.lastProblem
            return splitList(id: listID)
        }
        return book.list(id: listID)
    }

    func splitList(id: UUID) -> SplitListRecord? {
        SplitListBook(lists: store.loadLists()).list(id: id)
    }

    private func copyPlainText(_ text: String) {
        UIPasteboard.general.string = text
        // Our own write bumps the change count. Remember it so auto-check
        // does not treat the copy as a new external clipboard.
        SharedSettings.setLastHandledChangeCount(UIPasteboard.general.changeCount)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        UIAccessibility.post(notification: .announcement, argument: "Copied")
        showToast("Copied")
    }

    func delete(_ id: UUID) {
        apply(store.delete(id: id))
    }

    func clear() {
        store.clear()
        items = []
        statusMessage = store.lastProblem
        showToast("History cleared")
    }

    func setHistoryLimit(_ value: Int) {
        let clamped = HistoryList.clampedLimit(value)
        historyLimit = clamped
        SharedSettings.setHistoryLimit(clamped)
        apply(store.trimToCurrentLimit())
    }

    func setAutoCheckOnOpen(_ value: Bool) {
        autoCheckOnOpen = value
        SharedSettings.setAutoCheckOnOpen(value)
        if value && isUnlocked && !contentsHidden {
            autoCheckIfEnabled()
        }
    }

    func setLockTimeout(_ value: TimeInterval) {
        lockTimeout = value
        auth.timeout = value
    }

    func autoCheckIfEnabled() {
        guard autoCheckOnOpen, isUnlocked, !contentsHidden, !isCapturing else { return }
        isCapturing = true
        Task {
            defer { isCapturing = false }
            if let result = PasteboardCapture.fromGeneralPasteboard() {
                addFromCapture(result)
            }
        }
    }

    private func addFromCapture(_ result: CaptureResult) {
        switch result {
        case .text(let text):
            apply(store.add(text))
        case .sensitive:
            showToast("Skipped a private clipboard item")
        case .empty:
            showToast("Nothing to save")
        case .tooLarge:
            showToast("That text is too long to save")
        }
    }

    private func apply(_ result: HistorySaveResult) {
        switch result {
        case .saved(let items):
            self.items = items
            statusMessage = store.lastProblem
        case .rejected(.empty):
            showToast("Nothing to save")
        case .rejected(.tooLarge):
            showToast("That text is too long to save")
        case .unavailable:
            statusMessage = store.lastProblem ?? "Couldn't save history."
        }
    }

    private func showToast(_ text: String) {
        toastGeneration += 1
        let generation = toastGeneration
        toast = text
        Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if generation == self.toastGeneration {
                self.toast = nil
            }
        }
    }
}
