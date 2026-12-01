import Foundation

/// Which character separates values in a split list.
///
/// Automatic choice, in order: a line break, then a tab, then a semicolon,
/// then a comma. The list window can switch this after the list exists.
public enum ListSeparator: String, Codable, CaseIterable, Hashable, Sendable {
    case newline
    case tab
    case semicolon
    case comma

    public var title: String {
        switch self {
        case .newline: return "Newlines"
        case .tab: return "Tabs"
        case .semicolon: return "Semicolons"
        case .comma: return "Commas"
        }
    }
}

/// The result of splitting one clipboard string.
public struct ListParseResult: Equatable, Sendable {
    public var separator: ListSeparator
    /// Values kept for the list. Never more than `ListParser.maxValues`.
    public var values: [String]
    /// How many non-empty values the source contained before the cap.
    public var totalCount: Int

    public var isCapped: Bool {
        totalCount > values.count
    }
}

/// Splits clipboard text into list values.
///
/// Empty pieces are dropped and each value is trimmed. A quoted CSV field
/// stays one value, so `"Smith, John"` is not broken on the comma inside
/// the quotes. Doubled quotes inside a quoted field become one quote.
public enum ListParser {
    public static let maxValues = 128

    /// True when automatic splitting would produce at least two values.
    /// A plain sentence, or `"hello,"` with nothing after the comma, is not
    /// a list and should not offer the action.
    public static func canSplit(_ text: String) -> Bool {
        parseAutomatically(text) != nil
    }

    /// Picks a separator and splits. Nil when there is no separator, or when
    /// trimming and dropping blanks leaves fewer than two values.
    public static func parseAutomatically(_ text: String) -> ListParseResult? {
        guard let separator = detectSeparator(text) else { return nil }
        let result = parse(text, separator: separator)
        guard result.values.count >= 2 else { return nil }
        return result
    }

    /// Splits with a chosen separator. Used when the user overrides the
    /// automatic choice. This can return fewer than two values.
    public static func parse(_ text: String, separator: ListSeparator) -> ListParseResult {
        let fields = splitFields(text, separator: separator)
        let cleaned = fields
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return ListParseResult(
            separator: separator,
            values: Array(cleaned.prefix(maxValues)),
            totalCount: cleaned.count
        )
    }

    /// Newlines win if any line break is present, then tabs, semicolons, commas.
    public static func detectSeparator(_ text: String) -> ListSeparator? {
        if text.contains("\n") || text.contains("\r") {
            return .newline
        }
        if text.contains("\t") {
            return .tab
        }
        if text.contains(";") {
            return .semicolon
        }
        if text.contains(",") {
            return .comma
        }
        return nil
    }

    /// Quote-aware scan. A separator inside double quotes does not split.
    /// `""` inside quotes is an escaped quote. A line break is `\n`, `\r\n`, or `\r`.
    private static func splitFields(_ text: String, separator: ListSeparator) -> [String] {
        let characters = Array(text)
        var fields: [String] = []
        var current = ""
        var inQuotes = false
        var index = 0

        func push() {
            fields.append(current)
            current = ""
        }

        while index < characters.count {
            let character = characters[index]

            if inQuotes {
                if character == "\"" {
                    if index + 1 < characters.count && characters[index + 1] == "\"" {
                        current.append("\"")
                        index += 2
                    } else {
                        inQuotes = false
                        index += 1
                    }
                } else {
                    current.append(character)
                    index += 1
                }
                continue
            }

            if character == "\"" {
                inQuotes = true
                index += 1
                continue
            }

            if let consumed = separatorLength(character, at: index, in: characters, separator: separator) {
                push()
                index += consumed
                continue
            }

            current.append(character)
            index += 1
        }

        push()
        return fields
    }

    /// How many characters this separator occupies at `index`, or nil if
    /// the character is not the separator.
    private static func separatorLength(
        _ character: Character,
        at index: Int,
        in characters: [Character],
        separator: ListSeparator
    ) -> Int? {
        switch separator {
        case .newline:
            if character == "\r" {
                if index + 1 < characters.count && characters[index + 1] == "\n" {
                    return 2
                }
                return 1
            }
            if character == "\n" {
                return 1
            }
            return nil
        case .tab:
            return character == "\t" ? 1 : nil
        case .semicolon:
            return character == ";" ? 1 : nil
        case .comma:
            return character == "," ? 1 : nil
        }
    }
}
