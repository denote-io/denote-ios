import SwiftUI
import UIKit

/// Edits raw Markdown, with headings, emphasis, code and links styled while typing.
struct MarkdownTextView: UIViewRepresentable {
    let model: EditorModel

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.tintColor = .accent
        view.textContainerInset = UIEdgeInsets(top: 12, left: 14, bottom: 32, right: 14)
        view.alwaysBounceVertical = true
        view.keyboardDismissMode = .interactive
        view.smartDashesType = .no
        view.smartQuotesType = .no
        view.accessibilityIdentifier = "editor"
        view.accessibilityLabel = "Note text"
        view.registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: UITextView, _) in
            context.coordinator.style(view)
        }
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        view.isEditable = model.canEdit
        context.coordinator.fill(view)
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        private let model: EditorModel
        private var filledFrom = 0
        private var restyling: Task<Void, Never>?

        init(model: EditorModel) { self.model = model }

        /// Shows text loaded from disk. Text the user typed already is in the view.
        func fill(_ view: UITextView) {
            guard filledFrom != model.loads else { return }
            let isFirst = filledFrom == 0
            filledFrom = model.loads
            let cursor = view.selectedRange.location
            view.text = model.content
            view.undoManager?.removeAllActions()
            style(view)
            view.selectedRange = NSRange(location: isFirst ? 0 : min(cursor, view.textStorage.length), length: 0)
            if isFirst, model.content.isEmpty {
                Task { view.becomeFirstResponder() }
            }
        }

        func textViewDidChange(_ view: UITextView) {
            model.edit(view.text)
            restyling?.cancel()
            guard view.textStorage.length > MarkdownStyle.instantLimit else { return style(view) }
            restyling = Task {
                try? await Task.sleep(for: .milliseconds(300))
                if !Task.isCancelled { style(view) }
            }
        }

        func style(_ view: UITextView) {
            // Changing attributes would end the composition of, for example, Japanese input.
            guard view.markedTextRange == nil else { return }
            MarkdownStyle.apply(to: view.textStorage)
            view.typingAttributes = MarkdownStyle.base
        }
    }
}

enum MarkdownStyle {
    /// Up to this length the text is restyled on every keystroke, in UTF-16 units.
    static let instantLimit = 20_000
    /// Longer notes stay plain, so typing never waits for styling.
    private static let limit = 500_000
    private static let headings: [UIFont.TextStyle] = [.title1, .title2, .title3, .headline, .subheadline, .footnote]

    static var base: [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 4
        return [.font: UIFont.preferredFont(forTextStyle: .body), .foregroundColor: UIColor.ink, .paragraphStyle: paragraph]
    }

    static func apply(to storage: NSTextStorage) {
        storage.beginEditing()
        defer { storage.endEditing() }
        storage.setAttributes(base, range: NSRange(location: 0, length: storage.length))
        guard storage.length <= limit else { return }
        for span in MarkdownSource.spans(in: storage.string) {
            switch span.kind {
            case .heading(let level):
                let font = UIFont.preferredFont(forTextStyle: headings[level - 1])
                storage.addAttribute(.font, value: font.adding(.traitBold), range: span.range)
            case .bold:
                add(.traitBold, to: storage, in: span.range)
            case .italic:
                add(.traitItalic, to: storage, in: span.range)
            case .quote:
                add(.traitItalic, to: storage, in: span.range)
                storage.addAttribute(.foregroundColor, value: UIColor.mutedInk, range: span.range)
            case .code:
                let size = UIFont.preferredFont(forTextStyle: .callout).pointSize
                storage.addAttributes([
                    .font: UIFont.monospacedSystemFont(ofSize: size, weight: .regular),
                    .backgroundColor: UIColor.codeFill,
                ], range: span.range)
            case .link:
                storage.addAttributes([
                    .foregroundColor: UIColor.accent,
                    .underlineStyle: NSUnderlineStyle.single.rawValue,
                ], range: span.range)
            case .syntax:
                storage.addAttribute(.foregroundColor, value: UIColor.mutedInk, range: span.range)
            }
        }
    }

    /// Keeps the size of a heading when part of it is bold or italic.
    private static func add(_ trait: UIFontDescriptor.SymbolicTraits, to storage: NSTextStorage, in range: NSRange) {
        storage.enumerateAttribute(.font, in: range) { value, range, _ in
            guard let font = value as? UIFont else { return }
            storage.addAttribute(.font, value: font.adding(trait), range: range)
        }
    }
}

private extension UIFont {
    func adding(_ trait: UIFontDescriptor.SymbolicTraits) -> UIFont {
        let traits = fontDescriptor.symbolicTraits.union(trait)
        return fontDescriptor.withSymbolicTraits(traits).map { UIFont(descriptor: $0, size: 0) } ?? self
    }
}
