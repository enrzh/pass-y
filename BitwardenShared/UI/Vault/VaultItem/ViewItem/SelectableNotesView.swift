import SwiftUI
import UIKit

// MARK: - SelectableNotesView

/// Read-only notes that support native text selection inside the item list.
struct SelectableNotesView: UIViewRepresentable {
    /// Routes the system Copy command through the same pasteboard policy as the copy button.
    final class TextView: UITextView {
        /// Copies the selected text.
        var onCopy: ((String) -> Void)?

        override func copy(_ sender: Any?) {
            guard selectedRange.length > 0, let text, let range = Range(selectedRange, in: text) else { return }
            onCopy?(String(text[range]))
        }
    }

    /// The full note, including line breaks.
    let notes: String

    /// Copies a selection from the note.
    let onCopy: (String) -> Void

    func makeUIView(context: Context) -> TextView {
        makeTextView()
    }

    /// Creates a text view that leaves scrolling to the surrounding list.
    func makeTextView() -> TextView {
        let textView = TextView()
        textView.isAccessibilityElement = true
        textView.isEditable = false
        textView.isSelectable = true
        textView.isScrollEnabled = false
        textView.backgroundColor = .clear
        textView.textColor = .label
        textView.font = .preferredFont(forTextStyle: .body)
        textView.adjustsFontForContentSizeCategory = true
        textView.textContainerInset = .zero
        textView.textContainer.lineFragmentPadding = 0
        textView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return textView
    }

    func updateUIView(_ uiView: TextView, context: Context) {
        update(uiView)
    }

    /// Assigning text resets the selection, so leave it intact during unrelated updates.
    func update(_ textView: TextView) {
        textView.onCopy = onCopy
        if textView.text != notes {
            textView.text = notes
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: TextView, context: Context) -> CGSize? {
        guard let width = proposal.width else { return nil }
        return fittingSize(for: uiView, width: width)
    }

    /// Measures the full text at the width proposed by the list.
    func fittingSize(for textView: TextView, width: CGFloat) -> CGSize {
        let size = textView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: size.height)
    }
}
