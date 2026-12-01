import ClipboardCore
import SwiftUI

struct HistoryView: View {
    @ObservedObject var model: HistoryModel
    @State private var query = ""
    @State private var confirmClear = false
    @State private var splitSource: ClipboardItem?

    private var filtered: [ClipboardItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return model.items }
        return model.items.filter { $0.text.localizedCaseInsensitiveContains(trimmed) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        SystemPasteButton { providers in
                            model.importFromPasteControl(providers)
                        }
                        .frame(height: 52)
                        Text("Tap Paste to save the current clipboard. That button does not ask for an extra paste permission. It stays dim until the clipboard has text or a link.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
                }

                Section {
                    if filtered.isEmpty {
                        Text(model.items.isEmpty
                             ? "Nothing saved yet. Copy text, tap Paste, or choose Save to Clipboard History in another app’s share sheet."
                             : "No matches.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(filtered) { item in
                            Button {
                                model.copyToPasteboard(item)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.text)
                                        .lineLimit(3)
                                        .foregroundStyle(.primary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    Text(item.updatedAt, style: .relative)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Copies this item")
                            .swipeActions(edge: .leading) {
                                if model.canSplit(item) {
                                    Button {
                                        splitSource = item
                                    } label: {
                                        Label("Split into list", systemImage: "list.bullet")
                                    }
                                    .tint(.accentColor)
                                }
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    model.delete(item.id)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                            .contextMenu {
                                if model.canSplit(item) {
                                    Button("Split into list") {
                                        splitSource = item
                                    }
                                }
                                Button("Copy") {
                                    model.copyToPasteboard(item)
                                }
                                Button("Delete", role: .destructive) {
                                    model.delete(item.id)
                                }
                            }
                        }
                    }
                } header: {
                    Text("Saved")
                }
            }
            .navigationTitle("Clipboard")
            .searchable(text: $query, prompt: "Search history")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Clear", role: .destructive) {
                        confirmClear = true
                    }
                    .disabled(model.items.isEmpty)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        SettingsView(model: model)
                    } label: {
                        Image(systemName: "gearshape")
                            .accessibilityLabel("Settings")
                    }
                }
            }
            .confirmationDialog(
                "Clear all saved items?",
                isPresented: $confirmClear,
                titleVisibility: .visible
            ) {
                Button("Clear History", role: .destructive) {
                    model.clear()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This deletes the encrypted history and any split lists on this iPhone. It does not clear the system clipboard.")
            }
            .navigationDestination(item: $splitSource) { item in
                SplitListView(model: model, source: item)
            }
            .overlay(alignment: .bottom) {
                if let toast = model.toast {
                    Text(toast)
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.thinMaterial, in: Capsule())
                        .padding(.bottom, 12)
                        .accessibilityAddTraits(.isStaticText)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let status = model.statusMessage {
                    Text(status)
                        .font(.footnote)
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(.yellow.opacity(0.2))
                }
            }
            .refreshable {
                model.reloadFromStore()
            }
        }
    }
}
