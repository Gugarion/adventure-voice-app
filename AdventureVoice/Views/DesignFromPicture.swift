import SwiftUI

/// "Describe it from a picture" for a shared design: the player picks or takes a picture of a sigil, a uniform or
/// a building, Claude writes the design's description from it, and that description fills the look field for the
/// player to read and change before saving. The picture itself is never kept or sent to the painter: tested in
/// ComfyUI with Qwen Image Edit, a design picture given as a reference did worse than the words alone.
struct DesignFromPictureSection: View {
    @ObservedObject var session: GameSession
    var name: String
    var form: SharedDesignRules.Form
    @Binding var look: String
    @State private var describing = false
    @State private var failed = false

    /// Hidden on phones without an Anthropic key (joined players), which can't ask Claude.
    var body: some View {
        if !session.settings.apiKey.isEmpty { section }
    }

    private var section: some View {
        Section {
            if describing {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Describing the picture...").font(.caption)
                }
            } else {
                CharacterPhotoButtons(hasPhoto: false, forDesign: true) { jpeg in describe(jpeg) }
            }
            if failed {
                Text("Couldn't describe that picture. Try another one, or write the look yourself.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        } header: {
            Text("From a picture")
        } footer: {
            Text("Claude writes the look above from the picture; you can change it before saving. Only the words are kept, not the picture.")
        }
    }

    private func describe(_ jpeg: Data) {
        describing = true
        failed = false
        Task {
            let words = await session.designLookFromPicture(jpeg, name: name, form: form, currentLook: look)
            await MainActor.run {
                describing = false
                if let words { look = words } else { failed = true }
            }
        }
    }
}
