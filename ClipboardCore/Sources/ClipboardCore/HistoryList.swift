import Foundation

public enum HistoryRejection: Equatable, Sendable {
    case empty
    case tooLarge
}

/// Pure list rules: trim, cap, and move a duplicate to the front.
/// No file or Keychain access, so tests can run them directly.
public enum HistoryList {
    public static let defaultLimit = 50
    public static let limitChoices = [10, 25, 50, 100, 200]
    /// Stops one accidental paste of a huge document from growing the file
    /// without a bound. The Mac app does not cap; this limit is iOS-only.
    public static let maxCharacters = 100_000

    public static func clampedLimit(_ value: Int) -> Int {
        if value < 1 { return defaultLimit }
        return min(value, 500)
    }

    public static func normalize(_ raw: String) -> Result<String, HistoryRejection> {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return .failure(.empty) }
        if text.count > maxCharacters { return .failure(.tooLarge) }
        return .success(text)
    }

    /// Inserts `text`, which must already be normalized.
    /// The same text keeps its `id` and `createdAt` and moves to index 0.
    public static func inserting(
        normalized text: String,
        into items: [ClipboardItem],
        limit: Int,
        now: Date = Date(),
        newID: UUID = UUID()
    ) -> [ClipboardItem] {
        let capped = clampedLimit(limit)
        var updated = items
        if let index = updated.firstIndex(where: { $0.text == text }) {
            var existing = updated.remove(at: index)
            existing.updatedAt = now
            updated.insert(existing, at: 0)
        } else {
            updated.insert(
                ClipboardItem(id: newID, text: text, createdAt: now, updatedAt: now),
                at: 0
            )
        }
        return trimmed(updated, limit: capped)
    }

    public static func removing(id: UUID, from items: [ClipboardItem]) -> [ClipboardItem] {
        items.filter { $0.id != id }
    }

    public static func trimmed(_ items: [ClipboardItem], limit: Int) -> [ClipboardItem] {
        let capped = clampedLimit(limit)
        guard items.count > capped else { return items }
        return Array(items.prefix(capped))
    }
}
