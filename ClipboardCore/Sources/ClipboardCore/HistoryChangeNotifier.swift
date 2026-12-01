import Foundation

/// Cross-process ping. The share extension posts it after a save. The app
/// observes it and reloads. Delivery is synchronous on the posting thread,
/// so the observer must not call back into `HistoryStore` until it has
/// hopped off that call — the store may still be holding its lock.
public enum HistoryChangeNotifier {
    public static func post() {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName(AppIdentity.historyDidChangeNotification as CFString),
            nil,
            nil,
            true
        )
    }
}

public final class HistoryChangeObserver {
    private let handler: () -> Void

    public init(handler: @escaping () -> Void) {
        self.handler = handler
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            Unmanaged.passUnretained(self).toOpaque(),
            Self.callback,
            AppIdentity.historyDidChangeNotification as CFString,
            nil,
            .deliverImmediately
        )
    }

    public func invalidate() {
        CFNotificationCenterRemoveObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            Unmanaged.passUnretained(self).toOpaque(),
            CFNotificationName(AppIdentity.historyDidChangeNotification as CFString),
            nil
        )
    }

    deinit {
        invalidate()
    }

    private static let callback: CFNotificationCallback = { _, observer, _, _, _ in
        guard let observer else { return }
        let box = Unmanaged<HistoryChangeObserver>.fromOpaque(observer).takeUnretainedValue()
        box.handler()
    }
}
