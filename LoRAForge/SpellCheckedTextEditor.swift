import SwiftUI

/// A plain-text editor with continuous spellchecking.
///
/// With `macros` set, it is a prompt editor: each `<Name>` reference is coloured (accent when
/// the macro exists, orange when it doesn't) and is never marked as misspelled.
///
/// Automatic correction, smart quotes, smart dashes and text replacement are off: captions and
/// prompts are model input, where curly quotes or a silent correction change what is trained
/// or generated. Misspellings are still underlined and right-click offers suggestions.
#if os(macOS)
import AppKit

struct SpellCheckedTextEditor: NSViewRepresentable {
    @Binding var text: String
    var macros: [ProjectMacro]? = nil

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        guard let textView = scrollView.documentView as? NSTextView else { return scrollView }
        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.font = Coordinator.font
        textView.textColor = .textColor
        textView.backgroundColor = .textBackgroundColor
        textView.drawsBackground = true
        textView.textContainerInset = NSSize(width: 0, height: 4)
        textView.isContinuousSpellCheckingEnabled = true
        textView.isGrammarCheckingEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.string = text
        context.coordinator.highlight(textView)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        let macrosChanged = coordinator.parent.macros != macros
        coordinator.parent = self
        guard let textView = scrollView.documentView as? NSTextView else { return }
        if textView.string != text {
            // Changed from outside (Insert macro, auto-caption): keep the cursor where it was,
            // clamped to the new length.
            let selection = textView.selectedRange()
            textView.string = text
            let length = (text as NSString).length
            textView.setSelectedRange(NSRange(location: min(selection.location, length), length: 0))
            coordinator.highlight(textView)
        } else if macrosChanged {
            coordinator.highlight(textView)
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        static let font = NSFont.systemFont(ofSize: NSFont.systemFontSize)

        var parent: SpellCheckedTextEditor

        init(_ parent: SpellCheckedTextEditor) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            parent.text = textView.string
            highlight(textView)
        }

        /// Colours macro references. Only colours change, so undo and the text are untouched.
        func highlight(_ textView: NSTextView) {
            guard let macros = parent.macros, let storage = textView.textStorage else { return }
            let full = NSRange(location: 0, length: storage.length)
            storage.beginEditing()
            storage.addAttribute(.foregroundColor, value: NSColor.textColor, range: full)
            for reference in MacroExpander.referenceRanges(in: textView.string) {
                let color: NSColor = MacroExpander.isDefined(reference.name, in: macros)
                    ? .controlAccentColor : .systemOrange
                storage.addAttribute(.foregroundColor, value: color, range: reference.range)
            }
            storage.endEditing()
            // Typing just after a reference would otherwise continue in its colour.
            textView.typingAttributes = [.font: Self.font, .foregroundColor: NSColor.textColor]
        }

        /// Drops misspellings inside macro references: names like `<her-his>` are not words.
        func textView(
            _ view: NSTextView,
            didCheckTextIn range: NSRange,
            types checkingTypes: NSTextCheckingTypes,
            options: [NSSpellChecker.OptionKey: Any],
            results: [NSTextCheckingResult],
            orthography: NSOrthography,
            wordCount: Int
        ) -> [NSTextCheckingResult] {
            guard parent.macros != nil else { return results }
            let references = MacroExpander.referenceRanges(in: view.string).map(\.range)
            guard !references.isEmpty else { return results }
            return results.filter { result in
                result.resultType != .spelling
                    || !references.contains { NSIntersectionRange($0, result.range).length > 0 }
            }
        }
    }
}
#else
struct SpellCheckedTextEditor: View {
    @Binding var text: String
    var macros: [ProjectMacro]? = nil

    var body: some View {
        TextEditor(text: $text)
            .font(.body)
    }
}
#endif
