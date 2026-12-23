import SwiftUI

/// The reviewer's tips on a description, in a form: each problem and what to do about it, the suggested wording
/// to use, and a way to keep one's own. Advice only, so keeping one's own is always one tap.
struct DescriptionTipsSection: View {
    let review: DescriptionCheck.Review
    var keepTitle = "Keep mine"
    /// Takes the suggested wording; nil when there's no wording to use (a story change).
    var use: ((String) -> Void)?
    var keep: () -> Void

    var body: some View {
        Section {
            ForEach(review.tips) { tip in
                VStack(alignment: .leading, spacing: 3) {
                    Text(tip.problem).font(.callout)
                    if !tip.fix.isEmpty { Text(tip.fix).font(.caption).foregroundStyle(.secondary) }
                }
            }
            if let rewrite = review.rewrite, let use {
                Text(rewrite).font(.callout).italic()
                    .accessibilityLabel("Suggested wording: \(rewrite)")
                Button { use(rewrite) } label: {
                    Label("Use this wording", systemImage: "checkmark").oneLine()
                }
            }
            Button(action: keep) {
                // Its icon only beside "Use this wording", so the two line up.
                if review.rewrite != nil, use != nil {
                    Label(keepTitle, systemImage: "arrow.uturn.backward").oneLine()
                } else {
                    Text(keepTitle).oneLine()
                }
            }
        } header: {
            Label("Tips from the DM", systemImage: "lightbulb").labelStyle(.snug)
        } footer: {
            Text("Just advice on what the painter or the DM might get wrong. It's your call.")
        }
    }
}

/// Instant hints under a description as it's typed (DescriptionCheck.quick), before anything is sent anywhere.
struct QuickTipRows: View {
    let text: String
    let field: DescriptionCheck.Field

    var body: some View {
        ForEach(DescriptionCheck.quick(text, field: field).prefix(2)) { tip in
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tip.problem)
                    if !tip.fix.isEmpty { Text(tip.fix).foregroundStyle(.secondary) }
                }
            } icon: {
                Image(systemName: "lightbulb").foregroundStyle(.theme(.accent))
            }
            .font(.caption)
        }
    }
}

/// A look's mark in the Looks list when "Review everything" found tips on it.
struct TipBadge: View {
    let count: Int

    var body: some View {
        Label(count == 1 ? "1 tip" : "\(count) tips", systemImage: "lightbulb")
            .labelStyle(.snug).font(.caption2.bold()).foregroundStyle(.theme(.accent)).oneLine()
    }
}
