import ClipboardCore
import SwiftUI
import UIKit

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject var model: HistoryModel

    var body: some View {
        Group {
            if !model.containerAvailable {
                SetupRequiredView()
            } else if model.isUnlocked && !model.contentsHidden {
                HistoryView(model: model)
            } else {
                LockView(model: model)
            }
        }
        .onAppear {
            guard model.containerAvailable else { return }
            model.scenePhaseChanged(scenePhase)
        }
        .onChange(of: scenePhase) { _, phase in
            guard model.containerAvailable else { return }
            model.scenePhaseChanged(phase)
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: UIApplication.protectedDataWillBecomeUnavailableNotification
            )
        ) { _ in
            model.lockAfterDeviceLock()
        }
    }
}

struct LockView: View {
    @ObservedObject var model: HistoryModel

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "lock.doc")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            Text("Clipboard History")
                .font(.title2.weight(.semibold))
            Text("Unlock with Face ID or your passcode to see saved items.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if model.isAuthenticating {
                ProgressView("Waiting for Face ID or passcode")
                    .padding(.top, 8)
            } else {
                Button("Unlock") {
                    model.unlockIfNeeded()
                }
                .buttonStyle(.borderedProminent)
                .padding(.top, 8)
            }
            Spacer()
            Text("After you unlock, history stays open for the grace period in Settings. Locking the iPhone asks again. If this iPhone has no passcode, history stays unlocked.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
    }
}

struct SetupRequiredView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("App Group isn't available")
                .font(.title2.weight(.semibold))
            Text("The encrypted history file lives in an App Group the share extension can write. This build could not open that container.")
            Text("In Xcode, select both the iOS app target and ClipboardHistoryShare. On Signing & Capabilities, set team \(AppIdentity.teamID), add App Group \(AppIdentity.appGroupID), and add Keychain Sharing group \(AppIdentity.keychainGroupSuffix). Then run again.")
            Text("IOS.md in the repo has the full steps.")
                .foregroundStyle(.secondary)
        }
        .padding(24)
    }
}
