import SwiftUI

// Button labels never wrap onto a second line ("Paint / again"). Every bordered button goes through `pill`,
// which keeps its label on one line and gives it its room before captions beside it; a single button
// wider than the screen shrinks its text a little rather than wrap. Rows of buttons go in a `ButtonRow`, which
// stacks them when they don't fit side by side at the player's text size. ButtonLabelRulesTests fails the build
// if a bordered style is set any other way.

extension View {
    /// The app's bordered button look, label on one line. `wraps: true` is only for buttons whose label is
    /// meant to be read as text, such as a story option.
    @ViewBuilder
    func pill(prominent: Bool = false, wraps: Bool = false) -> some View {
        let styled = Group {
            if prominent { self.buttonStyle(.borderedProminent) } else { self.buttonStyle(.bordered) }
        }
        if wraps { styled } else { styled.oneLine() }
    }

    /// A short label (a button, chip or badge) on one line, taking its room before the text beside it.
    func oneLine() -> some View {
        lineLimit(1).minimumScaleFactor(0.8).layoutPriority(1)
    }
}

/// Buttons side by side when they fit at the player's text size, one under another when they don't.
struct ButtonRow<Content: View>: View {
    var spacing: CGFloat = 8
    @ViewBuilder var content: Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: spacing) { content }
            VStack(alignment: .leading, spacing: spacing) { content }
        }
    }
}
