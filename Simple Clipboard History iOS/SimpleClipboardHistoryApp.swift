import SwiftUI

/// iPhone clipboard history. The Mac menu bar app is a separate target and
/// does not use this entry point.
@main
struct SimpleClipboardHistoryApp: App {
    @StateObject private var model = HistoryModel()

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
        }
    }
}
