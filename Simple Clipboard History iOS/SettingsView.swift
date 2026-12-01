import ClipboardCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: HistoryModel

    private let timeouts: [(label: String, value: TimeInterval)] = [
        ("Off", SharedSettings.lockTimeoutOff),
        ("Every time", SharedSettings.lockTimeoutAlways),
        ("After 1 minute", 60),
        ("After 15 minutes", 900),
        ("After 1 hour", 3600)
    ]

    var body: some View {
        Form {
            Section {
                Picker("Keep", selection: limitBinding) {
                    ForEach(HistoryList.limitChoices, id: \.self) { count in
                        Text("\(count) items").tag(count)
                    }
                }
            } header: {
                Text("History")
            } footer: {
                Text("Newest items stay. Lowering this removes the oldest saved items. The default is \(HistoryList.defaultLimit).")
            }

            Section {
                Toggle("Check clipboard when opened", isOn: autoCheckBinding)
            } header: {
                Text("Capture")
            } footer: {
                Text("Off by default. When on, opening the app reads the clipboard if it has text or a link. iOS may ask you to allow pasting. Items marked concealed, transient, or auto-generated are skipped when that marker is visible. The Paste button above the list never uses this switch.")
            }

            Section {
                Picker("Require authentication", selection: timeoutBinding) {
                    ForEach(timeouts, id: \.value) { option in
                        Text(option.label).tag(option.value)
                    }
                }
            } header: {
                Text("Lock")
            } footer: {
                Text("Same choices as the Mac app. A successful unlock starts the grace period. Locking the iPhone ends it. The timer is forgotten when the app quits. Off leaves history unlocked. If this iPhone has no passcode, the system cannot ask, and history stays unlocked.")
            }

            Section {
                LabeledContent("Storage", value: "On this iPhone")
                LabeledContent("Sync", value: "Not in this version")
            } footer: {
                Text("History is AES-GCM encrypted. The key is in the Keychain and is not synced. Nothing is sent off the device. iCloud sync is left for later; each item already has a stable id for that.")
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var limitBinding: Binding<Int> {
        Binding(
            get: { model.historyLimit },
            set: { model.setHistoryLimit($0) }
        )
    }

    private var autoCheckBinding: Binding<Bool> {
        Binding(
            get: { model.autoCheckOnOpen },
            set: { model.setAutoCheckOnOpen($0) }
        )
    }

    private var timeoutBinding: Binding<TimeInterval> {
        Binding(
            get: { model.lockTimeout },
            set: { model.setLockTimeout($0) }
        )
    }
}
