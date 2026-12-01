import CryptoKit
import Foundation
import os

public enum HistorySaveResult: Equatable, Sendable {
    case saved([ClipboardItem])
    case rejected(HistoryRejection)
    case unavailable
}

/// AES-GCM history file in the App Group container.
///
/// Same construction as the Mac `HistoryStore`: JSON, then AES-GCM, then an
/// atomic write. The key lives in `KeychainKeyStore`. The Mac class is not
/// replaced by this one. When the Mac target adopts the package later, point
/// it at a store configured with its existing file URL and Keychain service
/// and keep the iOS file where it is until a real sync exists.
public final class HistoryStore: @unchecked Sendable {
    private let logger = Logger(subsystem: AppIdentity.keychainService, category: "HistoryStore")
    private let lock = NSLock()
    private let coordinator = NSFileCoordinator()
    private let fileURL: URL?
    private let keyStore: any EncryptionKeyStore
    private let defaults: UserDefaults

    /// Human-readable problem from the last read or write. Never contains
    /// clipboard text or key bytes. Nil when the last call succeeded.
    public private(set) var lastProblem: String?

    public init(
        fileURL: URL?,
        keyStore: any EncryptionKeyStore,
        defaults: UserDefaults
    ) {
        self.fileURL = fileURL
        self.keyStore = keyStore
        self.defaults = defaults
    }

    public convenience init() {
        self.init(
            fileURL: AppIdentity.historyFileURL(),
            keyStore: KeychainKeyStore(),
            defaults: SharedSettings.defaults
        )
    }

    public func load() -> [ClipboardItem] {
        withLock {
            guard let fileURL else {
                lastProblem = "The App Group container is not available. Enable App Group \(AppIdentity.appGroupID) on the app and the share extension."
                return []
            }
            lastProblem = nil
            return readUnlocked(at: fileURL).items
        }
    }

    public func loadLists() -> [SplitListRecord] {
        withLock {
            guard let fileURL else { return [] }
            return readUnlocked(at: fileURL).lists
        }
    }

    /// Replaces the split lists and writes them with the current history items.
    /// Lists whose source item is no longer in history are dropped here, so a
    /// deleted or trimmed item cannot leave a list behind.
    @discardableResult
    public func saveLists(_ lists: [SplitListRecord]) -> Bool {
        let saved: Bool = withLock {
            guard let fileURL else {
                lastProblem = "The App Group container is not available. Enable App Group \(AppIdentity.appGroupID) on the app and the share extension."
                return false
            }
            var stored = readUnlocked(at: fileURL)
            if lastProblem != nil {
                return false
            }
            stored.lists = lists
            do {
                try writeUnlocked(stored, to: fileURL)
                lastProblem = nil
                return true
            } catch {
                if lastProblem == nil {
                    lastProblem = "The split list could not be saved."
                }
                logger.error("Failed to save split lists: \(error.localizedDescription, privacy: .public)")
                return false
            }
        }
        if saved {
            HistoryChangeNotifier.post()
        }
        return saved
    }

    @discardableResult
    public func add(_ rawText: String) -> HistorySaveResult {
        switch HistoryList.normalize(rawText) {
        case .failure(let reason):
            return .rejected(reason)
        case .success(let text):
            let outcome: HistorySaveResult = withLock {
                guard let fileURL else {
                    lastProblem = "The App Group container is not available. Enable App Group \(AppIdentity.appGroupID) on the app and the share extension."
                    return .unavailable
                }
                var stored = readUnlocked(at: fileURL)
                stored.items = HistoryList.inserting(
                    normalized: text,
                    into: stored.items,
                    limit: SharedSettings.historyLimit(in: defaults)
                )
                do {
                    try writeUnlocked(stored, to: fileURL)
                    lastProblem = nil
                    return .saved(stored.items)
                } catch {
                    if lastProblem == nil {
                        lastProblem = "History could not be saved. Check Keychain Sharing for \(AppIdentity.keychainGroupSuffix)."
                    }
                    logger.error("Failed to save encrypted history: \(error.localizedDescription, privacy: .public)")
                    return .unavailable
                }
            }
            if case .saved = outcome {
                HistoryChangeNotifier.post()
            }
            return outcome
        }
    }

    @discardableResult
    public func delete(id: UUID) -> HistorySaveResult {
        let outcome: (HistorySaveResult, Bool) = withLock {
            guard let fileURL else {
                lastProblem = "The App Group container is not available."
                return (.unavailable, false)
            }
            var stored = readUnlocked(at: fileURL)
            if lastProblem != nil {
                return (.unavailable, false)
            }
            let items = HistoryList.removing(id: id, from: stored.items)
            guard items.count != stored.items.count else {
                return (.saved(stored.items), false)
            }
            stored.items = items
            do {
                try writeUnlocked(stored, to: fileURL)
                lastProblem = nil
                return (.saved(items), true)
            } catch {
                lastProblem = "History could not be saved."
                logger.error("Failed to save after delete: \(error.localizedDescription, privacy: .public)")
                return (.unavailable, false)
            }
        }
        if outcome.1 {
            HistoryChangeNotifier.post()
        }
        return outcome.0
    }

    public func clear() {
        let didDelete: Bool = withLock {
            guard let fileURL else { return false }
            var coordinationError: NSError?
            coordinator.coordinate(writingItemAt: fileURL, options: .forDeleting, error: &coordinationError) { url in
                try? FileManager.default.removeItem(at: url)
            }
            lastProblem = nil
            return coordinationError == nil
        }
        if didDelete {
            HistoryChangeNotifier.post()
        }
    }

    /// Drops rows past the current limit. Used when the user lowers the cap.
    @discardableResult
    public func trimToCurrentLimit() -> HistorySaveResult {
        let outcome: (HistorySaveResult, Bool) = withLock {
            guard let fileURL else { return (.unavailable, false) }
            var stored = readUnlocked(at: fileURL)
            if lastProblem != nil {
                return (.unavailable, false)
            }
            let trimmed = HistoryList.trimmed(stored.items, limit: SharedSettings.historyLimit(in: defaults))
            guard trimmed.count != stored.items.count else {
                return (.saved(stored.items), false)
            }
            stored.items = trimmed
            do {
                try writeUnlocked(stored, to: fileURL)
                return (.saved(trimmed), true)
            } catch {
                logger.error("Failed to trim history: \(error.localizedDescription, privacy: .public)")
                return (.unavailable, false)
            }
        }
        if outcome.1 {
            HistoryChangeNotifier.post()
        }
        return outcome.0
    }

    public static func items(fromJSON data: Data) -> [ClipboardItem]? {
        storedHistory(fromJSON: data)?.items
    }

    static func storedHistory(fromJSON data: Data) -> StoredHistory? {
        let decoder = JSONDecoder()
        if let envelope = try? decoder.decode(ClipboardItem.Envelope.self, from: data),
           envelope.schemaVersion >= 1 {
            return StoredHistory(items: envelope.items, lists: envelope.splitLists)
        }
        if let items = try? decoder.decode([ClipboardItem].self, from: data) {
            return StoredHistory(items: items, lists: [])
        }
        return nil
    }

    // MARK: - Private

    private func readUnlocked(at fileURL: URL) -> StoredHistory {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            lastProblem = nil
            return StoredHistory()
        }
        guard let key = keyStore.encryptionKey() else {
            lastProblem = "The encryption key is not in the Keychain. Enable Keychain Sharing for \(AppIdentity.keychainGroupSuffix) on the app and the share extension, then run again."
            return StoredHistory()
        }

        var combined: Data?
        var coordinationError: NSError?
        coordinator.coordinate(readingItemAt: fileURL, options: [], error: &coordinationError) { url in
            combined = try? Data(contentsOf: url)
        }
        guard let combined else {
            lastProblem = "The history file could not be read."
            return StoredHistory()
        }

        do {
            let sealedBox = try AES.GCM.SealedBox(combined: combined)
            let json = try AES.GCM.open(sealedBox, using: key)
            guard let stored = Self.storedHistory(fromJSON: json) else {
                throw HistoryStoreError.unreadable
            }
            lastProblem = nil
            return stored
        } catch {
            quarantine(fileURL)
            lastProblem = "Saved history could not be decrypted. The unreadable file was renamed beside it, and new items will start a fresh history."
            logger.error("Failed to decrypt history; the file was renamed and left in place")
            return StoredHistory()
        }
    }

    private func writeUnlocked(_ stored: StoredHistory, to fileURL: URL) throws {
        guard let key = keyStore.encryptionKey() else {
            throw HistoryStoreError.unavailable
        }
        let sourceIDs = Set(stored.items.map(\.id))
        let lists = stored.lists.filter { sourceIDs.contains($0.sourceItemID) }
        let envelope = ClipboardItem.Envelope(items: stored.items, splitLists: lists)
        let json = try JSONEncoder().encode(envelope)
        let sealedBox = try AES.GCM.seal(json, using: key)
        guard let combined = sealedBox.combined else {
            throw HistoryStoreError.unavailable
        }

        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        var coordinationError: NSError?
        var writeError: Error?
        coordinator.coordinate(writingItemAt: fileURL, options: .forReplacing, error: &coordinationError) { url in
            do {
                try combined.write(to: url, options: .atomic)
            } catch {
                writeError = error
            }
        }
        if let coordinationError { throw coordinationError }
        if let writeError { throw writeError }
    }

    /// Moves a file we cannot decrypt so the next save does not destroy the
    /// bytes. The name is a timestamp, not the clipboard contents.
    private func quarantine(_ fileURL: URL) {
        let stamp = Int(Date().timeIntervalSince1970)
        let destination = fileURL.deletingLastPathComponent()
            .appendingPathComponent("history-ios.unreadable-\(stamp).enc")
        var coordinationError: NSError?
        coordinator.coordinate(
            writingItemAt: fileURL,
            options: .forMoving,
            error: &coordinationError
        ) { [coordinator] url in
            do {
                try FileManager.default.moveItem(at: url, to: destination)
                coordinator.item(at: url, didMoveTo: destination)
            } catch {
                // Leave the original in place. The next read will try again.
            }
        }
    }

    private func withLock<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }
}

struct StoredHistory: Equatable {
    var items: [ClipboardItem] = []
    var lists: [SplitListRecord] = []
}

private enum HistoryStoreError: Error {
    case unavailable
    case unreadable
}
