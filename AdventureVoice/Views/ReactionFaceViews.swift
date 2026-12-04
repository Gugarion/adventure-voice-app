import SwiftUI
import UIKit

/// A reaction: the player's painted face for it when there is one, else the emoji.
struct ReactionFace: View {
    let emoji: String
    let url: URL?
    var size: CGFloat = 26

    var body: some View {
        if let url, let image = UIImage(contentsOfFile: url.path) {
            Image(uiImage: image).resizable().scaledToFill()
                .frame(width: size, height: size)
                .clipShape(Circle())
                .accessibilityLabel(FaceExpression.from(emoji: emoji)?.label ?? emoji)
        } else {
            Text(emoji).font(.system(size: size * 0.8))
        }
    }
}

/// One reaction in a react menu. Once the player's face for it is painted, the face is its icon (each face as
/// soon as it's done, not only once the whole set is); until then it's the emoji.
struct ReactionMenuButton: View {
    let emoji: String
    let url: URL?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if let icon = url.flatMap(Self.icon) {
                Label { Text(FaceExpression.from(emoji: emoji)?.label ?? emoji) } icon: { Image(uiImage: icon) }
            } else {
                Text(ReactionFaceRules.menuTitle(emoji))
            }
        }
    }

    /// The face at menu-icon size, in its own colours (menus draw icons as one-colour templates otherwise).
    static func icon(_ url: URL) -> UIImage? {
        guard let face = UIImage(contentsOfFile: url.path) else { return nil }
        let side: CGFloat = 30
        let small = UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { _ in
            face.draw(in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        return small.withRenderingMode(.alwaysOriginal)
    }
}

/// A player's painted faces. Tapping one that came out badly paints just that one again (its old picture is
/// deleted). Faces waiting to be painted show as their emoji with a spinner.
struct FaceRedoSection: View {
    let faces: [(emoji: String, url: URL)]
    let waiting: [String]
    let canRedo: Bool
    let redo: (String) -> Void
    @State private var asking: String?
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 56

    var body: some View {
        if !faces.isEmpty || !waiting.isEmpty {
            Section {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: size + 8))], spacing: 12) {
                    ForEach(faces, id: \.emoji) { f in
                        Button { asking = f.emoji } label: { ReactionFace(emoji: f.emoji, url: f.url, size: size) }
                            .buttonStyle(.plain)
                            .disabled(!canRedo)
                            .accessibilityHint(canRedo ? "Paints this face again" : "")
                    }
                    ForEach(waiting, id: \.self) { e in
                        ZStack {
                            Text(e).font(.system(size: size * 0.6)).opacity(0.4)
                            ProgressView()
                        }
                        .frame(width: size, height: size)
                        .accessibilityLabel("\(FaceExpression.from(emoji: e)?.label ?? e), being painted")
                    }
                }
                .padding(.vertical, 4)
            } header: {
                Text("Your faces")
            } footer: {
                Text(canRedo ? "Tap a face that came out badly to paint just that one again." : "Faces can be painted again once pictures are set up (Settings > Pictures).")
            }
            .confirmationDialog("Paint this face again?", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }),
                                titleVisibility: .visible, presenting: asking) { e in
                Button("Paint \(FaceExpression.from(emoji: e)?.label.lowercased() ?? e) again") { redo(e) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("The old picture is deleted and a new one is painted.")
            }
        }
    }
}

/// A player's own reaction faces, painted from a photo of their face: they agree first, then pick the photo,
/// and can delete the photo and the faces at any time.
struct OwnFaceSection: View {
    let painted: Int?                   // nil: no photo given; else how many faces are painted so far
    let total: Int
    let keptOn: String                  // "this phone" or "the host's phone"
    let pick: (Data) -> Void
    let delete: () -> Void
    @State private var consent = false

    var body: some View {
        Section {
            if let n = painted {
                Text(n >= total ? "Your faces are ready." : "\(n) of \(total) faces painted so far.").font(.callout)
                Button("Delete my photo and faces", systemImage: "trash", role: .destructive, action: delete)
            } else {
                Toggle("Paint my reaction faces from a photo of me", isOn: $consent)
                if consent { CharacterPhotoButtons(hasPhoto: false, describedByAI: false, onPick: pick) }
            }
        } header: {
            Text("Your reaction faces")
        } footer: {
            Text("Reactions show as little portraits of your character, painted from their reference sheet. Until your character has them, they can show your own face instead, painted in the story's style. The photo stays on \(keptOn), is never put in iCloud or shown to anyone, and is used only to paint the faces.")
        }
    }
}

/// Settings > Pictures: reaction faces on or off, and the six extra ones.
struct ReactionFaceToggles: View {
    @EnvironmentObject private var s: AppSettings
    @AppStorage(ReactionFaceArt.onKey) private var on = true
    @AppStorage(ReactionFaceArt.extrasKey) private var extras = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle("Reaction faces", isOn: $on)
            if on { Toggle("More reaction faces", isOn: $extras) }
            Text(on ? "Paints \(extras ? 18 : 12) small faces for each player's character, from its reference sheet, after the story's other pictures. A new sheet replaces them. Starts the next time a story opens."
                    : "Reactions show as plain emoji.")
                .font(.caption).foregroundStyle(.secondary)
            if on && !s.usesReferenceSheets {
                // Said plainly, so it's never a mystery why reactions stay plain emoji.
                Text(ReactionFaceArt.needsSetup).font(.caption).foregroundStyle(.orange)
            }
        }
    }
}
