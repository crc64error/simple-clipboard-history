import Foundation

/// One saved clipboard string.
///
/// Newest items stay at the front of the array. Equality is the full value,
/// not the text alone: "the same words" is decided by `HistoryList`, which
/// keeps the original `id` when that text is copied again. A future iCloud
/// record can use `id` (or `syncIdentifier`, once sync assigns one) without
/// a migration that invents new ids for every row.
public struct ClipboardItem: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var text: String
    /// When this text was first stored.
    public var createdAt: Date
    /// When this text was last moved to the front.
    public var updatedAt: Date
    /// Reserved for a future CloudKit record name. v1 always stores nil.
    /// iCloud sync is intentionally not implemented.
    public var syncIdentifier: String?

    public init(
        id: UUID = UUID(),
        text: String,
        createdAt: Date,
        updatedAt: Date,
        syncIdentifier: String? = nil
    ) {
        self.id = id
        self.text = text
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.syncIdentifier = syncIdentifier
    }

    /// On-disk envelope. `schemaVersion` is 1. A later sync or Mac import
    /// can bump it and branch in `HistoryStore` instead of guessing.
    ///
    /// `splitLists` is optional on disk so a file written before split lists
    /// still opens. Lists are not items and do not count toward the history cap.
    public struct Envelope: Codable, Equatable, Sendable {
        public static let currentSchemaVersion = 1
        public var schemaVersion: Int
        public var items: [ClipboardItem]
        public var splitLists: [SplitListRecord]

        public init(
            schemaVersion: Int = currentSchemaVersion,
            items: [ClipboardItem],
            splitLists: [SplitListRecord] = []
        ) {
            self.schemaVersion = schemaVersion
            self.items = items
            self.splitLists = splitLists
        }

        private enum CodingKeys: String, CodingKey {
            case schemaVersion
            case items
            case splitLists
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? Self.currentSchemaVersion
            items = try container.decode([ClipboardItem].self, forKey: .items)
            splitLists = try container.decodeIfPresent([SplitListRecord].self, forKey: .splitLists) ?? []
        }

        public func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(schemaVersion, forKey: .schemaVersion)
            try container.encode(items, forKey: .items)
            try container.encode(splitLists, forKey: .splitLists)
        }
    }
}

extension ClipboardItem {
    private enum CodingKeys: String, CodingKey {
        case id
        case text
        case content
        case createdAt
        case timestamp
        case updatedAt
        case syncIdentifier
    }

    /// Accepts this package's keys and the Mac app's `content` / `timestamp`
    /// pair. The Mac target does not call this. It is here so a later shared
    /// store can open today's `history.enc` after decrypting it.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        if let text = try container.decodeIfPresent(String.self, forKey: .text) {
            self.text = text
        } else {
            text = try container.decode(String.self, forKey: .content)
        }
        if let createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) {
            self.createdAt = createdAt
        } else {
            createdAt = try container.decode(Date.self, forKey: .timestamp)
        }
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
        syncIdentifier = try container.decodeIfPresent(String.self, forKey: .syncIdentifier)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(text, forKey: .text)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(updatedAt, forKey: .updatedAt)
        try container.encodeIfPresent(syncIdentifier, forKey: .syncIdentifier)
    }
}
