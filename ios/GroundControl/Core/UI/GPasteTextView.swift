import Inject
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct GPasteTextView: View {
    @Binding var text: String
    @Binding var focused: Bool
    let placeholder: String
    var lines: ClosedRange<Int> = 1...6
    var onPasteImages: ([Data]) -> Void

    @ObserveInjection var inject
    var body: some View {
        GPasteTextViewRepresentable(text: $text, focused: $focused, lines: lines, onPasteImages: onPasteImages)
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text(placeholder)
                        .font(Theme.Font.input)
                        .foregroundStyle(Theme.Color.textFaint)
                        .lineLimit(1)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .accessibilityLabel(placeholder)
        .enableInjection()
    }
}

private struct GPasteTextViewRepresentable: UIViewRepresentable {
    static let font = UIFont(name: "Inter-Regular", size: Theme.Font.Size.lg.rawValue) ?? .systemFont(ofSize: Theme.Font.Size.lg.rawValue)
    static let lineSpacing: CGFloat = 4

    @Binding var text: String
    @Binding var focused: Bool
    let lines: ClosedRange<Int>
    let onPasteImages: ([Data]) -> Void

    static var attributes: [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = lineSpacing
        return [
            .font: font,
            .foregroundColor: UIColor(Theme.Color.text),
            .paragraphStyle: paragraph,
        ]
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> GPasteUITextView {
        let view = GPasteUITextView()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.font = Self.font
        view.textColor = UIColor(Theme.Color.text)
        view.tintColor = UIColor(Theme.Color.accent)
        view.typingAttributes = Self.attributes
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.isScrollEnabled = false
        view.showsVerticalScrollIndicator = false
        view.keyboardAppearance = .dark
        view.adjustsFontForContentSizeCategory = false
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultHigh, for: .vertical)
        view.attributedText = NSAttributedString(string: text, attributes: Self.attributes)
        return view
    }

    func updateUIView(_ view: GPasteUITextView, context: Context) {
        context.coordinator.parent = self
        view.onPasteImages = onPasteImages
        if view.text != text {
            view.attributedText = NSAttributedString(string: text, attributes: Self.attributes)
            view.typingAttributes = Self.attributes
        }
        if focused, !view.isFirstResponder {
            DispatchQueue.main.async {
                if self.focused, view.window != nil, !view.isFirstResponder { view.becomeFirstResponder() }
            }
        } else if !focused, view.isFirstResponder {
            DispatchQueue.main.async {
                if !self.focused, view.isFirstResponder { view.resignFirstResponder() }
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView view: GPasteUITextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0, width.isFinite else { return nil }
        let lineHeight = Self.font.lineHeight
        let minHeight = lineHeight * CGFloat(lines.lowerBound) + Self.lineSpacing * CGFloat(lines.lowerBound - 1)
        let maxHeight = lineHeight * CGFloat(lines.upperBound) + Self.lineSpacing * CGFloat(lines.upperBound - 1)
        let fitting = view.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        let scrolls = fitting > maxHeight + 0.5
        if view.isScrollEnabled != scrolls {
            DispatchQueue.main.async { view.isScrollEnabled = scrolls }
        }
        return CGSize(width: width, height: min(max(fitting, minHeight), maxHeight).rounded(.up))
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: GPasteTextViewRepresentable

        init(_ parent: GPasteTextViewRepresentable) {
            self.parent = parent
        }

        func textViewDidChange(_ textView: UITextView) {
            if parent.text != textView.text { parent.text = textView.text }
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            if !parent.focused { parent.focused = true }
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            if parent.focused { parent.focused = false }
        }
    }
}

final class GPasteUITextView: UITextView {
    var onPasteImages: (([Data]) -> Void)?

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(paste(_:)), onPasteImages != nil, UIPasteboard.general.hasImages {
            return true
        }
        return super.canPerformAction(action, withSender: sender)
    }

    override func paste(_ sender: Any?) {
        let pasteboard = UIPasteboard.general
        guard let onPasteImages, pasteboard.hasImages else {
            super.paste(sender)
            return
        }
        let images = Self.imageData(in: pasteboard)
        if pasteboard.hasStrings { super.paste(sender) }
        if !images.isEmpty { onPasteImages(images) }
    }

    private static func imageData(in pasteboard: UIPasteboard) -> [Data] {
        pasteboard.items.compactMap { item in
            let imageKeys = item.keys.filter { UTType($0)?.conforms(to: .image) == true }
            for key in imageKeys {
                if let data = item[key] as? Data { return data }
            }
            for key in imageKeys {
                if let image = item[key] as? UIImage, let data = image.pngData() { return data }
            }
            return nil
        }
    }
}
