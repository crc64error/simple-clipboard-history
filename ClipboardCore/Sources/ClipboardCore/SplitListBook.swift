import Foundation

/// One split list, stored beside history and attached to one history item.
///
/// The values here are the ones still in the list. `sourceText` is the
/// original clipboard string, so changing the separator splits that string
/// again instead of the leftover rows. `totalInSource` is the full count
/// before the 128 cap. The list is not a history row and does not count
/// toward the history limit.
public struct SplitListRecord: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var sourceItemID: UUID
    public var sourceText: String
    public var separator: ListSeparator
    public var values: [String]
    public var totalInSource: Int

    public init(
        id: UUID = UUID(),
        sourceItemID: UUID,
        sourceText: String,
        separator: ListSeparator,
        values: [String],
        totalInSource: Int
    ) {
        self.id = id
        self.sourceItemID = sourceItemID
        self.sourceText = sourceText
        self.separator = separator
        self.values = values
        self.totalInSource = totalInSource
    }

    public var isCapped: Bool {
        totalInSource > ListParser.maxValues
    }

    /// Exact caption from the feature: only when the source was longer than the cap.
    public var capCaption: String? {
        guard isCapped else { return nil }
        return "Showing \(ListParser.maxValues) of \(totalInSource)"
    }
}

/// In-memory list records. Persistence is the caller's job (the encrypted
/// history store on each platform).
public struct SplitListBook: Equatable, Sendable {
    public private(set) var lists: [SplitListRecord]

    public init(lists: [SplitListRecord] = []) {
        self.lists = lists
    }

    public func list(id: UUID) -> SplitListRecord? {
        lists.first { $0.id == id }
    }

    public func list(forSourceItemID sourceItemID: UUID) -> SplitListRecord? {
        lists.first { $0.sourceItemID == sourceItemID }
    }

    /// Returns the list already attached to this history item.
    /// If there is none, splits `text` and stores that list.
    /// Returns nil when the text is not a list (fewer than two values).
    /// An existing list is not rebuilt, so "Paste and remove" progress stays.
    @discardableResult
    public mutating func listForSource(
        id sourceItemID: UUID,
        text: String,
        newID: UUID = UUID()
    ) -> SplitListRecord? {
        if let existing = list(forSourceItemID: sourceItemID) {
            return existing
        }
        guard let parsed = ListParser.parseAutomatically(text) else { return nil }
        let record = SplitListRecord(
            id: newID,
            sourceItemID: sourceItemID,
            sourceText: text,
            separator: parsed.separator,
            values: parsed.values,
            totalInSource: parsed.totalCount
        )
        lists.append(record)
        return record
    }

    /// Re-splits the original source text with a separator the user picked.
    /// This replaces the current rows, including ones already removed.
    @discardableResult
    public mutating func setSeparator(_ separator: ListSeparator, listID: UUID) -> SplitListRecord? {
        guard let index = lists.firstIndex(where: { $0.id == listID }) else { return nil }
        let parsed = ListParser.parse(lists[index].sourceText, separator: separator)
        lists[index].separator = separator
        lists[index].values = parsed.values
        lists[index].totalInSource = parsed.totalCount
        return lists[index]
    }

    /// Removes one value after it was pasted, when "Paste and remove" is on.
    /// The record stays when the last value is removed so the window can say
    /// "All items used" instead of rebuilding the list from the source.
    @discardableResult
    public mutating func removeValue(at valueIndex: Int, listID: UUID) -> SplitListRecord? {
        guard let index = lists.firstIndex(where: { $0.id == listID }) else { return nil }
        guard lists[index].values.indices.contains(valueIndex) else { return lists[index] }
        lists[index].values.remove(at: valueIndex)
        return lists[index]
    }

    public mutating func removeLists(forSourceItemID sourceItemID: UUID) {
        lists.removeAll { $0.sourceItemID == sourceItemID }
    }

    public mutating func removeAll() {
        lists.removeAll()
    }

    /// Drops lists whose history item is gone (deleted, cleared, or trimmed
    /// off the end of history).
    public mutating func prune(keepingSourceIDs sourceIDs: Set<UUID>) {
        lists.removeAll { !sourceIDs.contains($0.sourceItemID) }
    }
}
