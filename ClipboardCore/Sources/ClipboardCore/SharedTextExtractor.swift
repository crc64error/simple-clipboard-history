import Foundation
import UniformTypeIdentifiers

public enum ExtractedText: Equatable, Sendable {
    case text(String)
    case sensitive
    case empty
}

/// Pulls a string or a URL out of item providers.
///
/// Used by the system paste button and by the share extension. Callers that
/// can see pasteboard type identifiers should pass them in `typeIdentifiers`
/// so a concealed or transient marker skips the load. The secret itself is
/// not what we store; we return `.sensitive` and the caller drops it.
public enum SharedTextExtractor {
    public static func extract(
        from providers: [NSItemProvider],
        typeIdentifiers: [String]? = nil
    ) async -> ExtractedText {
        let markers = typeIdentifiers ?? providers.flatMap(\.registeredTypeIdentifiers)
        if PasteboardHygiene.containsSensitiveMarker(markers) {
            return .sensitive
        }

        var text: String?
        var urlString: String?

        for provider in providers {
            if text == nil {
                text = await loadString(provider, types: [
                    UTType.plainText.identifier,
                    UTType.utf8PlainText.identifier
                ])
            }
            if urlString == nil && provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                urlString = await loadString(provider, types: [UTType.url.identifier])
            }
        }

        if text == nil && urlString == nil {
            for provider in providers {
                text = await loadString(provider, types: [UTType.text.identifier])
                if text != nil { break }
            }
        }

        if let text, !text.isEmpty {
            return .text(text)
        }
        if let urlString, !urlString.isEmpty {
            return .text(urlString)
        }
        return .empty
    }

    private static func loadString(_ provider: NSItemProvider, types: [String]) async -> String? {
        for type in types where provider.hasItemConformingToTypeIdentifier(type) {
            let item = await loadItem(provider, typeIdentifier: type)
            if let string = string(from: item) {
                return string
            }
        }
        return nil
    }

    private static func loadItem(_ provider: NSItemProvider, typeIdentifier: String) async -> Any? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: typeIdentifier, options: nil) { item, _ in
                continuation.resume(returning: item)
            }
        }
    }

    private static func string(from item: Any?) -> String? {
        let raw: String?
        switch item {
        case let string as String:
            raw = string
        case let data as Data:
            raw = String(data: data, encoding: .utf8)
        case let url as URL:
            raw = url.absoluteString
        default:
            raw = nil
        }
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
