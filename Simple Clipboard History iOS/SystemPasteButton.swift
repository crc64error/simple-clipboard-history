import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// System paste button. Tapping it calls `paste(itemProviders:)` on the
/// target without the "Allow Paste" prompt that a direct `UIPasteboard`
/// read can show.
///
/// The target has to be a `UIResponder` with a `pasteConfiguration`. A plain
/// object crashes with "pasteItemProviders: must be overridden".
struct SystemPasteButton: UIViewRepresentable {
    var onPaste: ([NSItemProvider]) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPaste: onPaste)
    }

    func makeUIView(context: Context) -> PasteContainerView {
        let view = PasteContainerView()
        view.onPaste = { context.coordinator.onPaste($0) }
        return view
    }

    func updateUIView(_ uiView: PasteContainerView, context: Context) {
        context.coordinator.onPaste = onPaste
        uiView.onPaste = { context.coordinator.onPaste($0) }
    }

    final class Coordinator {
        var onPaste: ([NSItemProvider]) -> Void
        init(onPaste: @escaping ([NSItemProvider]) -> Void) {
            self.onPaste = onPaste
        }
    }
}

final class PasteContainerView: UIView {
    var onPaste: ([NSItemProvider]) -> Void = { _ in }
    private let pasteControl: UIPasteControl

    override init(frame: CGRect) {
        let configuration = UIPasteControl.Configuration()
        configuration.displayMode = .iconAndLabel
        configuration.cornerStyle = .capsule
        configuration.baseBackgroundColor = UIColor(red: 0.290, green: 0.565, blue: 0.886, alpha: 1)
        configuration.baseForegroundColor = .white
        pasteControl = UIPasteControl(configuration: configuration)
        super.init(frame: frame)
        // Accepted types live on the target, not on the control. The control
        // stays disabled until the pasteboard has one of these.
        pasteConfiguration = UIPasteConfiguration(acceptableTypeIdentifiers: [
            UTType.plainText.identifier,
            UTType.utf8PlainText.identifier,
            UTType.url.identifier,
            UTType.text.identifier
        ])
        pasteControl.target = self
        addSubview(pasteControl)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let fitting = pasteControl.sizeThatFits(CGSize(width: bounds.width, height: 44))
        let width = min(max(fitting.width, 140), max(bounds.width, 140))
        let height = max(fitting.height, 36)
        pasteControl.frame = CGRect(
            x: (bounds.width - width) / 2,
            y: (bounds.height - height) / 2,
            width: width,
            height: height
        )
    }

    override func paste(itemProviders: [NSItemProvider]) {
        onPaste(itemProviders)
    }
}
