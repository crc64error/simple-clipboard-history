import ClipboardCore
import UIKit

enum CaptureResult: Equatable {
    case text(String)
    case sensitive
    case empty
    case tooLarge
}

/// Reads that can show the system paste prompt live in `fromGeneralPasteboard`,
/// and only run after the user turns auto-check on.
/// `fromProviders` is for item providers the system already handed us (the
/// Paste button, or a share).
enum PasteboardCapture {
    /// Nil means "nothing new", including a denied prompt or an unchanged
    /// change count. Callers should not toast for nil.
    @MainActor
    static func fromGeneralPasteboard() -> CaptureResult? {
        let board = UIPasteboard.general
        let change = board.changeCount
        if SharedSettings.lastHandledChangeCount() == change {
            return nil
        }
        // `hasStrings` / `hasURLs` do not show the paste prompt.
        guard board.hasStrings || board.hasURLs else {
            SharedSettings.setLastHandledChangeCount(change)
            return nil
        }

        // The next lines can show "Allow Paste". The setting that got us
        // here is off unless the user turned it on.
        let identifiers = board.itemProviders.flatMap(\.registeredTypeIdentifiers)
        if PasteboardHygiene.containsSensitiveMarker(identifiers) {
            SharedSettings.setLastHandledChangeCount(change)
            return .sensitive
        }

        let raw = board.string ?? board.url?.absoluteString
        SharedSettings.setLastHandledChangeCount(board.changeCount)
        guard let raw else {
            // Denied, or the pasteboard changed under us. Don't ask again
            // until the clipboard changes.
            return nil
        }
        return classify(raw)
    }

    static func fromProviders(
        _ providers: [NSItemProvider],
        typeIdentifiers: [String]
    ) async -> CaptureResult {
        let extracted = await SharedTextExtractor.extract(
            from: providers,
            typeIdentifiers: typeIdentifiers
        )
        switch extracted {
        case .sensitive:
            return .sensitive
        case .empty:
            return .empty
        case .text(let text):
            return classify(text)
        }
    }

    private static func classify(_ raw: String) -> CaptureResult {
        switch HistoryList.normalize(raw) {
        case .success(let text):
            return .text(text)
        case .failure(.empty):
            return .empty
        case .failure(.tooLarge):
            return .tooLarge
        }
    }
}
