import ClipboardCore
import Foundation
import LocalAuthentication

/// Gates the history list behind Face ID, Touch ID, or the device passcode.
///
/// This is the Mac `AuthManager` with two iOS differences:
/// - The timeout is stored in the App Group suite (`SharedSettings`), not in
///   `UserDefaults.standard`. The Mac keys are a different store.
/// - The iPhone app calls `lockNow()` when protected data becomes unavailable,
///   which is the device-lock signal. The grace period itself stays in memory
///   and is cleared by that call, by a relaunch, and never by merely switching
///   apps. Switching away and back inside the grace period does not prompt.
///
/// `deviceOwnerAuthentication` accepts biometrics or the passcode. If the
/// phone has no passcode at all, `canEvaluatePolicy` fails and history stays
/// available, matching the Mac app. Face ID still needs
/// `NSFaceIDUsageDescription` on the app target. The share extension does not
/// link this type and does not ask before saving.
public final class AuthManager {
    public static let timeoutOff = SharedSettings.lockTimeoutOff
    public static let timeoutAlways = SharedSettings.lockTimeoutAlways

    private let defaults: UserDefaults
    private var lastAuthDate: Date?

    public init(defaults: UserDefaults = SharedSettings.defaults) {
        self.defaults = defaults
    }

    public var timeout: TimeInterval {
        get { SharedSettings.lockTimeout(in: defaults) }
        set { SharedSettings.setLockTimeout(newValue, in: defaults) }
    }

    public func lockNow() {
        lastAuthDate = nil
    }

    /// The completion is called on the main queue. `true` means the list may
    /// be shown. A synchronous `true` is possible when the lock is off or the
    /// grace period still covers this call.
    public func authenticateIfNeeded(completion: @escaping (Bool) -> Void) {
        if timeout == Self.timeoutOff {
            completion(true)
            return
        }

        if let lastAuthDate, timeout > 0,
           Date().timeIntervalSince(lastAuthDate) < timeout {
            completion(true)
            return
        }

        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            completion(true)
            return
        }

        context.evaluatePolicy(
            .deviceOwnerAuthentication,
            localizedReason: "view your clipboard history"
        ) { [weak self] success, _ in
            DispatchQueue.main.async {
                if success {
                    self?.lastAuthDate = Date()
                }
                completion(success)
            }
        }
    }
}
