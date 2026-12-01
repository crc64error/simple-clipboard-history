import ClipboardCore
import SwiftUI

/// One history item, split into rows. Tapping a row copies that value the
/// same way the history list copies a whole item. iOS cannot type into the
/// app you came from, so there is no Paste Automatically path here.
struct SplitListView: View {
    @ObservedObject var model: HistoryModel
    let source: ClipboardItem
    @Environment(\.dismiss) private var dismiss

    @State private var record: SplitListRecord?
    @State private var pasteAndRemove = SharedSettings.splitListPasteAndRemove()

    var body: some View {
        Group {
            if let record {
                list(record)
            } else {
                ContentUnavailableView(
                    "Not a list",
                    systemImage: "list.bullet",
                    description: Text("This item does not contain separators to split on.")
                )
            }
        }
        .navigationTitle("Split List")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            record = model.ensureSplitList(for: source)
        }
        .overlay(alignment: .bottom) {
            if let toast = model.toast {
                Text(toast)
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.thinMaterial, in: Capsule())
                    .padding(.bottom, 12)
            }
        }
    }

    @ViewBuilder
    private func list(_ record: SplitListRecord) -> some View {
        List {
            Section {
                Picker("Separator", selection: separatorBinding(record)) {
                    ForEach(ListSeparator.allCases, id: \.self) { separator in
                        Text(separator.title).tag(separator)
                    }
                }
                Toggle("Paste and remove", isOn: pasteAndRemoveBinding)
            } footer: {
                if let caption = record.capCaption {
                    Text(caption)
                } else {
                    Text("Tap a value to copy it. Paste and remove is off until you turn it on.")
                }
            }

            if record.values.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("All items used")
                            .font(.headline)
                        Button("Close") {
                            dismiss()
                        }
                    }
                    .padding(.vertical, 8)
                }
            } else {
                Section {
                    ForEach(Array(record.values.enumerated()), id: \.offset) { index, value in
                        Button {
                            self.record = model.copySplitValue(value, listID: record.id, index: index)
                        } label: {
                            Text(value)
                                .foregroundStyle(.primary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func separatorBinding(_ record: SplitListRecord) -> Binding<ListSeparator> {
        Binding(
            get: { record.separator },
            set: { separator in
                self.record = model.updateSplitSeparator(separator, listID: record.id)
            }
        )
    }

    private var pasteAndRemoveBinding: Binding<Bool> {
        Binding(
            get: { pasteAndRemove },
            set: { value in
                pasteAndRemove = value
                SharedSettings.setSplitListPasteAndRemove(value)
            }
        )
    }
}
