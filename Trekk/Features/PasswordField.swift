import SwiftUI
import UIKit

/// Every password in Trekk is typed here. It is UIKit's field, because SwiftUI's SecureField empties itself at the
/// first key after it gets the keyboard back, and showing the text means swapping it for another field.
struct PasswordField: View {
    let title: String
    /// Shown while empty, when that isn't the title.
    var prompt: String?
    @Binding var text: String
    var isNew = false
    var returnKey = UIReturnKeyType.next
    var onSubmit: () -> Void = {}
    @State private var isVisible = false

    var body: some View {
        HStack(spacing: 4) {
            PasswordInput(title: title, prompt: prompt ?? title, text: $text, isVisible: isVisible, isNew: isNew, returnKey: returnKey, onSubmit: onSubmit)
            Button { isVisible.toggle() } label: {
                Image(systemName: isVisible ? "eye.slash" : "eye").foregroundStyle(Theme.muted).frame(width: 44, height: 44).contentShape(.rect)
            }
            .buttonStyle(.press)
            .accessibilityLabel(isVisible ? "Hide password" : "Show password")
            .padding(.trailing, -10)  // the icon lines up with the clear buttons, the touch area reaches further
        }
        .onDisappear { isVisible = false }
    }
}

private struct PasswordInput: UIViewRepresentable {
    let title: String
    let prompt: String
    @Binding var text: String
    let isVisible: Bool
    let isNew: Bool
    let returnKey: UIReturnKeyType
    let onSubmit: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> KeepingTextField {
        let field = KeepingTextField()
        field.isSecureTextEntry = true
        field.textContentType = isNew ? .newPassword : .password
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.smartQuotesType = .no
        field.smartDashesType = .no
        field.smartInsertDeleteType = .no
        field.font = .preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.textColor = UIColor(Theme.text)
        // As pale as the other fields' in Light, where iOS's own grey is hard to read.
        field.attributedPlaceholder = NSAttributedString(string: prompt, attributes: [.foregroundColor: UIColor { traits in
            traits.userInterfaceStyle == .light ? UIColor(Theme.muted).resolvedColor(with: traits) : .placeholderText
        }])
        field.accessibilityLabel = title
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed), for: .editingChanged)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateUIView(_ field: KeepingTextField, context: Context) {
        context.coordinator.parent = self
        // Only a change from outside, such as clearing the form. Setting the same text would move the cursor.
        if field.text != text { field.text = text }
        if field.isSecureTextEntry == isVisible { field.setVisible(isVisible) }
        if field.returnKeyType != returnKey { field.returnKeyType = returnKey }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: KeepingTextField, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 200, height: max(44, uiView.intrinsicContentSize.height))
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: PasswordInput

        init(_ parent: PasswordInput) { self.parent = parent }

        @objc func changed(_ field: KeepingTextField) {
            guard !field.isKeeping else { return }
            let typed = field.text ?? ""
            let isFilled = typed.count > parent.text.count + 1
            parent.text = typed
            // A password filled in by iOS comes in black, for a yellow field, until the text is set again.
            if isFilled { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { if field.text == typed { field.setAgain() } } }
        }

        func textFieldShouldReturn(_ field: UITextField) -> Bool {
            parent.onSubmit()
            return false
        }
    }
}

/// iOS marks a hidden field to be emptied by the next key, each time it gets the keyboard or is hidden again. Typing
/// the same text back in uses that mark up, so the user's next key changes only what they meant.
private final class KeepingTextField: UITextField {
    private(set) var isKeeping = false

    override func becomeFirstResponder() -> Bool {
        let wasEditing = isFirstResponder
        let isNow = super.becomeFirstResponder()
        if isNow, !wasEditing { keepText() }
        return isNow
    }

    func setVisible(_ isVisible: Bool) {
        let from = selectedTextRange.map { offset(from: beginningOfDocument, to: $0.start) }
        let to = selectedTextRange.map { offset(from: beginningOfDocument, to: $0.end) }
        isSecureTextEntry = !isVisible
        if isFirstResponder { keepText() }
        guard let from, let to, let start = position(from: beginningOfDocument, offset: from),
              let end = position(from: beginningOfDocument, offset: to) else { return }
        selectedTextRange = textRange(from: start, to: end)
    }

    func setAgain() {
        let selection = selectedTextRange
        let text = text
        self.text = nil
        self.text = text
        selectedTextRange = selection
        if isFirstResponder { keepText() }
    }

    private func keepText() {
        guard isSecureTextEntry, let text, !text.isEmpty else { return }
        isKeeping = true
        self.text = ""
        insertText(text)
        isKeeping = false
    }
}
