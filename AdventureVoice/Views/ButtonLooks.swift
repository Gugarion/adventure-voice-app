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
        if wraps { styled.labelStyle(.snug) } else { styled.labelStyle(.snug).oneLine() }
    }

    /// A short label (a button, chip or badge) on one line, taking its room before the text beside it.
    func oneLine() -> some View {
        lineLimit(1).minimumScaleFactor(0.8).layoutPriority(1)
    }

    /// The words of a list row that is one label: one line, and as many as they need at the accessibility text
    /// sizes, where one line would cut them.
    func rowLabel() -> some View { modifier(RowLabel()) }
}

private struct RowLabel: ViewModifier {
    @Environment(\.dynamicTypeSize) private var textSize

    func body(content: Content) -> some View {
        content.lineLimit(textSize.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.8).layoutPriority(1)
    }
}

/// An icon right beside its words. A list spreads a plain `Label` over its wide icon column, which is right for a
/// row that is one label, and wrong for a small label under a row's title or inside a button: those are `snug`.
struct SnugLabelStyle: LabelStyle {
    var iconLast = false

    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            if !iconLast { configuration.icon }
            configuration.title
            if iconLast { configuration.icon }
        }
    }
}

extension LabelStyle where Self == SnugLabelStyle {
    static var snug: SnugLabelStyle { SnugLabelStyle() }
    /// The icon after the words, for an arrow that points onward.
    static var snugIconLast: SnugLabelStyle { SnugLabelStyle(iconLast: true) }
}

extension View {
    /// The line under a list row starts where the row does, not at the first words after an icon inside it.
    func fullSeparator() -> some View {
        alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }
}

/// A list row that opens a page, with how many things are on it: icon, title, count, and the arrow last.
struct CountedLabel: View {
    let title: String
    let systemImage: String
    let count: Int

    var body: some View {
        HStack {
            Label(title, systemImage: systemImage)
            Spacer(minLength: 8)
            if count > 0 { Text(count, format: .number).foregroundStyle(.secondary).monospacedDigit().fixedSize() }
        }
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

/// A button label that drops to a shorter wording when the long one won't fit across at the player's text
/// size ("Go on without them" becomes "Go on"), instead of being cut off with "…".
struct FitLabel: View {
    let long: String
    let short: String
    var systemImage: String?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            label(long)
            label(short)
        }
    }

    @ViewBuilder private func label(_ text: String) -> some View {
        if let systemImage { Label(text, systemImage: systemImage).lineLimit(1) } else { Text(text).lineLimit(1) }
    }
}

extension FitLabel {
    /// The host's way past players who haven't answered.
    static func goOn(icon: Bool = true) -> FitLabel {
        FitLabel(long: "Go on without them", short: "Go on", systemImage: icon ? "forward.end" : nil)
    }
}

/// An option's letter (A, B, C…) in its column, growing with the text size so it's never clipped.
struct OptionLetter: View {
    let letter: String
    @ScaledMetric(relativeTo: .body) private var width: CGFloat = 22

    init(_ letter: String) { self.letter = letter }

    var body: some View {
        Text(letter).bold().lineLimit(1).fixedSize().frame(minWidth: width, alignment: .leading)
    }
}
