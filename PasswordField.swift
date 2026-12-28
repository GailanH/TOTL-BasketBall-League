import SwiftUI

/// A SecureField with a show/hide toggle, plus optional focus-chaining support so it can
/// participate in a form's "Return moves to next field" flow like any other TextField.
struct PasswordField<Field: Hashable>: View {
    let title: String
    @Binding var text: String
    var focusedField: FocusState<Field?>.Binding
    let fieldID: Field
    var submitLabel: SubmitLabel = .next
    var onSubmit: () -> Void = {}

    @State private var isRevealed = false

    private var prompt: Text { Text(title).foregroundColor(TOTLColor.textMuted) }

    var body: some View {
        HStack {
            Group {
                if isRevealed {
                    TextField(title, text: $text, prompt: prompt)
                } else {
                    SecureField(title, text: $text, prompt: prompt)
                }
            }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .focused(focusedField, equals: fieldID)
            .submitLabel(submitLabel)
            .onSubmit(onSubmit)

            Button {
                isRevealed.toggle()
            } label: {
                Image(systemName: isRevealed ? "eye.slash" : "eye")
                    .foregroundColor(TOTLColor.textMuted)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isRevealed ? "Hide password" : "Show password")
        }
    }
}
