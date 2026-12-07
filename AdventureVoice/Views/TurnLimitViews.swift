import SwiftUI

// MARK: The length limit on a player's turn (the rules are in Core/TypedText.swift)

/// Under a player's text box: how many characters are used, shown only near the limit, in red past it.
struct TurnLimitCounter: View {
    let text: String

    var body: some View {
        if let counter = TypedText.counter(text) {
            Text(counter)
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(TypedText.isOverLimit(text) ? .theme(.alert) : .theme(.quietText))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .accessibilityLabel(TypedText.isOverLimit(text) ? TypedText.tooLong : counter)
        }
    }
}

extension Binding where Value == String {
    /// For a player's text box: typing stops at the limit. Text put in another way (a dictation) is never cut;
    /// past the limit it can only get shorter, so the player trims it.
    var turnLimited: Binding<String> {
        Binding(get: { wrappedValue }, set: { wrappedValue = TypedText.accept($0, was: wrappedValue) })
    }
}
