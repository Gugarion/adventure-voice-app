import SwiftUI

/// A scene painted again: the picture in use and the new painting, one under the other, and which to keep. The one
/// not kept is deleted (RepaintRules). Plain values in, so the layout gallery can show it too.
struct RepaintCompare: View {
    let now: URL
    let new: URL
    let description: String
    let keepNew: () -> Void
    let keepOld: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            picture("Now", now)
            picture("New painting", new)
            ButtonRow {
                Button("Keep new", systemImage: "checkmark.circle", action: keepNew).pill(prominent: true)
                Button("Keep old", systemImage: "arrow.uturn.backward", action: keepOld).pill()
            }
            Text("Tap a picture to look closely. The one you don't keep is deleted.")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func picture(_ title: String, _ url: URL) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.bold())
            StoredImage(url: url, fit: true, viewable: true, description: "\(title): \(description)")
                .frame(maxWidth: .infinity).frame(height: 200)
        }
    }
}

/// The comparison in a window of its own, opened from the stage. It closes on the player's choice, or on Done with
/// nothing chosen: the new painting keeps waiting.
struct RepaintCompareWindow: View {
    let now: URL
    let new: URL
    let description: String
    let keep: (_ new: Bool) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                RepaintCompare(now: now, new: new, description: description,
                               keepNew: { keep(true); dismiss() }, keepOld: { keep(false); dismiss() })
                    .padding()
            }
            .navigationTitle("New painting")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
