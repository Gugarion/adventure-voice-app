import SwiftUI

// MARK: The length limit on a player's words (the rules are in Core/TypedText.swift)

/// Under a player's text box: how many characters are used, shown only near the limit, in red past it.
struct TurnLimitCounter: View {
    let text: String
    var limit = TypedText.limit

    var body: some View {
        let over = TypedText.isOverLimit(text, limit: limit)
        if let counter = TypedText.counter(text, limit: limit) {
            Text(counter)
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(over ? .theme(.alert) : .theme(.quietText))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .accessibilityLabel(counter)
        }
    }
}
