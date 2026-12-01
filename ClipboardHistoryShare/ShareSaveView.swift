import SwiftUI

final class ShareModel: ObservableObject {
    @Published var preview: String?
    @Published var message: String?
    @Published var isLoading = true
    @Published var isSaving = false
    var onCancel: () -> Void = {}
    var onSave: () -> Void = {}
}

struct ShareSaveView: View {
    @ObservedObject var model: ShareModel

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                if model.isLoading {
                    ProgressView("Reading…")
                        .frame(maxWidth: .infinity, alignment: .center)
                } else if let preview = model.preview {
                    Text(preview)
                        .lineLimit(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text(model.message ?? "Nothing to save.")
                        .foregroundStyle(.secondary)
                }
                if model.preview != nil, let message = model.message {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding()
            .navigationTitle("Save to Clipboard History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: model.onCancel)
                        .disabled(model.isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: model.onSave)
                        .disabled(model.preview == nil || model.isSaving)
                }
            }
        }
    }
}
