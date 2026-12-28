import SwiftUI
import UIKit

// MARK: - SelectableNotesView

/// Read-only notes that support native text selection inside the item list.
struct SelectableNotesView: UIViewRepresentable {
    /// Routes the system Copy command through the same pasteboard policy as the copy button.
    final class TextView: UITextView, UITextViewDelegate {
        /// Copies the selected text.
        var onCopy: ((String) -> Void)?

        override func copy(_ sender: Any?) {
            // For bidirectional text, selectedRange can include unselected gaps.
            copySelection(selectedRanges)
        }

        func copySelection(_ ranges: [NSRange]) {
            let source = textStorage.string as NSString
            var selection = ""
            for range in ranges.sorted(by: { $0.location < $1.location }) {
                guard (0 ... source.length).contains(range.location),
                      (0 ... (source.length - range.location)).contains(range.length) else { return }
                selection += source.substring(with: range)
            }
            if !selection.isEmpty { onCopy?(selection) }
        }

        override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
            allows(action) && super.canPerformAction(action, withSender: sender)
        }

        func textView(
            _ textView: UITextView,
            editMenuForTextIn range: NSRange,
            suggestedActions: [UIMenuElement],
        ) -> UIMenu? {
            UIMenu(children: suggestedActions.flatMap(allowedCommands))
        }

        private func allowedCommands(_ element: UIMenuElement) -> [UICommand] {
            if let menu = element as? UIMenu { return menu.children.flatMap(allowedCommands) }
            guard let command = element as? UICommand, allows(command.action) else { return [] }
            return [command]
        }

        private func allows(_ action: Selector) -> Bool {
            action == #selector(copy(_:)) || action == #selector(select(_:)) || action == #selector(selectAll(_:))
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
        textView.delegate = textView
        textView.isAccessibilityElement = true
        textView.isEditable = false
        textView.isSelectable = true
        textView.textDragInteraction?.isEnabled = false
        textView.writingToolsBehavior = .none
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
        if !textView.textStorage.string.utf16.elementsEqual(notes.utf16) {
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
