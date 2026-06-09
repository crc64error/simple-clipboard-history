// Import Foundation for Date and UserDefaults
import Foundation
// Import LocalAuthentication for Touch ID / Apple Watch / password authentication
import LocalAuthentication

// MARK: - AuthManager

/// Gates access to clipboard history behind Apple's system authentication
/// (Touch ID, Apple Watch, or the user's account password).
///
/// How it works:
/// - The user picks a timeout in the menu bar (Off, Always, 1 min, 15 min, 1 hour)
/// - After a successful authentication, we remember the time
/// - The next time the user opens the history window, we only re-prompt if
///   more time than the timeout has passed since the last success
/// - Locking the screen immediately requires re-authentication
///
/// This uses the same system prompt as Apple Pay and password managers, via
/// the LocalAuthentication framework. The .deviceOwnerAuthentication policy
/// accepts Touch ID, a paired Apple Watch, or the account password - so it
/// works on every Mac, with or without a Touch ID sensor.
final class AuthManager {

    // MARK: - Timeout Setting

    /// UserDefaults key for the user's chosen timeout.
    static let timeoutKey = "historyLockTimeout"

    /// Special timeout values (stored as seconds in UserDefaults):
    /// - `timeoutOff` (-1): never require authentication
    /// - `timeoutAlways` (0): require authentication every time
    /// - Any positive value: require authentication after that many seconds
    static let timeoutOff: TimeInterval = -1
    static let timeoutAlways: TimeInterval = 0

    /// The user's chosen timeout in seconds. Defaults to 15 minutes.
    ///
    /// Stored in UserDefaults so it persists across launches, just like the
    /// existing "Clear on Screen Lock" preference.
    var timeout: TimeInterval {
        get {
            // object(forKey:) returns nil if never set, letting us supply a
            // default. (double(forKey:) would return 0, which means "Always".)
            guard let value = UserDefaults.standard.object(forKey: Self.timeoutKey) as? TimeInterval else {
                return 900  // Default: 15 minutes
            }
            return value
        }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.timeoutKey)
        }
    }

    // MARK: - State

    /// When the user last authenticated successfully.
    /// nil means "not authenticated yet" (at launch, or after locking).
    private var lastAuthDate: Date?

    // MARK: - Public Methods

    /// Immediately requires re-authentication on the next history access.
    ///
    /// Called when the screen locks, so someone returning to an unlocked Mac
    /// can't view history that was unlocked before the screen lock.
    func lockNow() {
        lastAuthDate = nil
    }

    /// Checks whether authentication is needed and, if so, shows the system
    /// authentication prompt (Touch ID / Apple Watch / password).
    ///
    /// The completion handler is always called on the main thread, with:
    /// - true: access granted (no auth needed, or auth succeeded)
    /// - false: access denied (user cancelled or failed authentication)
    ///
    /// - Parameter completion: Called with the result; safe to do UI work in
    func authenticateIfNeeded(completion: @escaping (Bool) -> Void) {
        // Feature disabled - always allow
        if timeout == Self.timeoutOff {
            completion(true)
            return
        }

        // Still within the grace period from the last successful auth - allow
        // (A timeout of 0 / "Always" never enters this branch, so it prompts every time)
        if let lastAuth = lastAuthDate, timeout > 0,
           Date().timeIntervalSince(lastAuth) < timeout {
            completion(true)
            return
        }

        // A fresh LAContext is required for each authentication attempt -
        // contexts cannot be reused after evaluatePolicy completes
        let context = LAContext()

        // Verify the Mac can actually authenticate (has a password set, etc.)
        // If it can't, allow access rather than locking the user out of
        // their own history forever.
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            completion(true)
            return
        }

        // Show the system authentication prompt.
        // .deviceOwnerAuthentication accepts Touch ID, Apple Watch, or password.
        // The reason string appears in the prompt: "Simple Clipboard History is
        // trying to view your clipboard history."
        context.evaluatePolicy(
            .deviceOwnerAuthentication,
            localizedReason: "view your clipboard history"
        ) { [weak self] success, _ in
            // evaluatePolicy calls back on a private background queue -
            // hop to the main thread before touching state or doing UI work
            DispatchQueue.main.async {
                if success {
                    // Remember when this auth happened, starting the grace period
                    self?.lastAuthDate = Date()
                }
                completion(success)
            }
        }
    }
}
