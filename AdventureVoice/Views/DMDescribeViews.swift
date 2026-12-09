import SwiftUI

/// "Let the DM describe it" under a look that's being written: the DM writes it to fit the story, into the box
/// above, where the player can change it, ask again for a different take, or save it (with the usual tips).
/// Hidden on phones without an Anthropic key (joined players), which can't ask Claude. A section of the editor's
/// Form: it opens no window of its own.
struct DMDescribeSection: View {
    @ObservedObject var session: GameSession
    var name: String
    var kind: String
    var form: String? = nil
    @Binding var look: String
    @State private var writing = false
    @State private var failed = false
    @State private var tried: [String] = []          // the DM's earlier takes, so asking again gives a new one
    @State private var original = ""                // what the player had written before the DM's takes

    var body: some View {
        if !session.settings.apiKey.isEmpty { section }
    }

    private var label: String {
        if !tried.isEmpty { return "Ask the DM again" }
        return DMDescribe.isThin(look) ? "Let the DM describe it" : "Let the DM rewrite it"
    }

    private var section: some View {
        Section {
            if writing {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("The DM is writing...").font(.caption)
                }
            } else {
                Button(action: describe) {
                    Label(label, systemImage: "sparkles").oneLine()
                }
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if failed {
                Text("The DM couldn't write it just now. Try again in a moment, or write it yourself.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        } footer: {
            Text("The DM writes it to fit the story, from what the table knows. Change it as you like before saving.")
        }
    }

    private func describe() {
        guard !writing else { return }
        writing = true
        failed = false
        let current = look
        // Asking again over the DM's own take, unchanged, starts again from what the player had written before it;
        // anything the player wrote or changed is built on.
        let unchanged = tried.last.map { DescriptionCheck.same($0, current) } ?? false
        if !unchanged { original = current }
        Task {
            let words = await session.describeLook(name: name, kind: kind, form: form, current: original, tried: tried)
            await MainActor.run {
                writing = false
                if let words {
                    tried.append(words)
                    look = words
                } else {
                    failed = true
                }
            }
        }
    }
}
