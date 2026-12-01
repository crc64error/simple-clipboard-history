import ClipboardCore
import SwiftUI
import UIKit

/// Share sheet entry. The user already chose the text or link, so this does
/// not read the general pasteboard and does not ask for Face ID. Saving goes
/// through the same encrypted App Group file as the app.
@MainActor
public final class ShareViewController: UIViewController {
    private let model = ShareModel()
    private let store = HistoryStore()
    private var didStartLoad = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        model.onCancel = { [weak self] in
            Task { @MainActor in
                self?.extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
            }
        }
        model.onSave = { [weak self] in
            Task { @MainActor in
                self?.save()
            }
        }

        let host = UIHostingController(rootView: ShareSaveView(model: model))
        addChild(host)
        host.view.backgroundColor = .systemBackground
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        host.didMove(toParent: self)
        preferredContentSize = CGSize(width: 0, height: 360)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !didStartLoad else { return }
        didStartLoad = true
        Task { await loadInput() }
    }

    private func loadInput() async {
        let items = extensionContext?.inputItems as? [NSExtensionItem] ?? []
        let providers = items.flatMap { $0.attachments ?? [] }
        let extracted = await SharedTextExtractor.extract(from: providers)
        await MainActor.run {
            model.isLoading = false
            switch extracted {
            case .text(let text):
                switch HistoryList.normalize(text) {
                case .success(let normalized):
                    model.preview = normalized
                case .failure(.empty):
                    model.message = "No text or link was found."
                case .failure(.tooLarge):
                    model.message = "That text is too long to save."
                }
            case .sensitive:
                model.message = "This item is marked private and was not saved."
            case .empty:
                model.message = "No text or link was found. Share a selection or a link."
            }
        }
    }

    private func save() {
        guard let preview = model.preview, !model.isSaving else { return }
        model.isSaving = true
        let result = store.add(preview)
        model.isSaving = false
        switch result {
        case .saved:
            extensionContext?.completeRequest(returningItems: [], completionHandler: nil)
        case .rejected(.empty):
            model.preview = nil
            model.message = "No text or link was found."
        case .rejected(.tooLarge):
            model.preview = nil
            model.message = "That text is too long to save."
        case .unavailable:
            model.message = store.lastProblem ?? "Couldn't save. Check the App Group and Keychain Sharing capabilities on the extension."
        }
    }
}
