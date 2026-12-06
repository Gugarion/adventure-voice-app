import SwiftUI
import UIKit

extension FaceRGB {
    var color: Color { Color(red: r, green: g, blue: b) }
}

extension FaceShape {
    /// The outline at a size (the art is drawn in a 100 by 100 square).
    func path(side: CGFloat) -> Path {
        let k = Double(side) / 100
        var p = Path()
        for s in segs {
            switch s {
            case .move(let x, let y): p.move(to: CGPoint(x: x * k, y: y * k))
            case .line(let x, let y): p.addLine(to: CGPoint(x: x * k, y: y * k))
            case .quad(let cx, let cy, let x, let y):
                p.addQuadCurve(to: CGPoint(x: x * k, y: y * k), control: CGPoint(x: cx * k, y: cy * k))
            case .cubic(let ax, let ay, let bx, let by, let x, let y):
                p.addCurve(to: CGPoint(x: x * k, y: y * k), control1: CGPoint(x: ax * k, y: ay * k),
                           control2: CGPoint(x: bx * k, y: by * k))
            case .close: p.closeSubpath()
            }
        }
        return p
    }
}

/// One reaction face, drawn from a player's recipe: flat colours and a bold outline, so the expression reads
/// at emoji size. Nothing is painted or loaded; the shapes come from FaceArt.
struct DrawnFace: View {
    let recipe: FaceRecipe
    let expression: FaceExpression
    var size: CGFloat = 26
    var who: String?                    // whose reaction it is, for VoiceOver ("Ben, rolling eyes")

    var body: some View {
        let shapes = Array(FaceArt.shapes(recipe, expression).enumerated())
        ZStack {
            ForEach(shapes, id: \.offset) { item in
                let path = item.element.path(side: size)
                if let fill = item.element.fill { path.fill(fill.color) }
                if let stroke = item.element.stroke, item.element.width > 0 {
                    path.stroke(stroke.color, style: StrokeStyle(lineWidth: CGFloat(item.element.width) * size / 100,
                                                                 lineCap: .round, lineJoin: .round))
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(who.map { "\($0), \(expression.label.lowercased())" } ?? expression.label)
        .accessibilityAddTraits(.isImage)
    }
}

/// A reaction: the player's own drawn face for it at a table, else the emoji.
struct ReactionFace: View {
    let emoji: String
    let recipe: FaceRecipe?
    var size: CGFloat = 26
    var who: String?                    // whose reaction it is, for VoiceOver

    var body: some View {
        if let recipe, let e = FaceExpression.from(emoji: emoji) {
            DrawnFace(recipe: recipe, expression: e, size: size, who: who)
        } else if let who {
            Text(emoji).font(.system(size: size * 0.8))
                .accessibilityLabel("\(who), \(FaceExpression.from(emoji: emoji)?.label.lowercased() ?? emoji)")
        } else {
            Text(emoji).font(.system(size: size * 0.8))
        }
    }
}

/// One reaction in a react menu: the player's drawn face as its icon at a table, else the emoji.
struct ReactionMenuButton: View {
    let emoji: String
    let recipe: FaceRecipe?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if let recipe, let e = FaceExpression.from(emoji: emoji), let icon = Self.icon(recipe, e) {
                Label { Text(e.label) } icon: { Image(uiImage: icon) }
            } else {
                Text(ReactionFaceRules.menuTitle(emoji))
            }
        }
    }

    /// The face as a menu icon, in its own colours (menus draw icons as one-colour templates otherwise).
    @MainActor static func icon(_ recipe: FaceRecipe, _ e: FaceExpression) -> UIImage? {
        let renderer = ImageRenderer(content: DrawnFace(recipe: recipe, expression: e, size: 30))
        renderer.scale = UIScreen.main.scale
        return renderer.uiImage?.withRenderingMode(.alwaysOriginal)
    }
}

/// A player's reaction faces on their page: all of them as the table sees them, and the way to change them.
struct FaceEditorSection: View {
    let face: FaceRecipe?               // what the table sees now (nil: a story played alone has no faces)
    let isOwn: Bool                     // the player made it themselves
    let save: (FaceRecipe?) -> Void     // nil: back to the face made from their character
    @State private var editing = false
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 40

    var body: some View {
        if let face {
            Section {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: size + 6))], spacing: 10) {
                    ForEach(FaceExpression.allCases, id: \.self) { e in
                        DrawnFace(recipe: face, expression: e, size: size)
                    }
                }
                .padding(.vertical, 4)
                // The editor's sheet belongs to this one button. On the section it would be put on every row,
                // and several sheets on one switch open and close each other at once.
                Button("Change this face", systemImage: "paintbrush") { editing = true }
                    .sheet(isPresented: $editing) {
                        FaceEditor(start: face) { save($0) }
                    }
                if isOwn {
                    Button("Use the character's face", systemImage: "arrow.uturn.backward") { save(nil) }
                }
            } header: {
                Text("Reaction faces")
            } footer: {
                Text(isOwn ? "Reactions at the table show as this face, which was made by hand."
                           : "Reactions at the table show as this face. It's made from the character's look; change anything that's off.")
            }
        }
    }
}

/// Builds a reaction face from parts: colours, hair, ears, beard, horns, one item and one mark, with the
/// result shown live.
struct FaceEditor: View {
    @State private var draft: FaceRecipe
    let done: (FaceRecipe) -> Void
    @Environment(\.dismiss) private var dismiss
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 44

    init(start: FaceRecipe, done: @escaping (FaceRecipe) -> Void) {
        _draft = State(initialValue: start.normalized())
        self.done = done
    }

    private static let preview: [FaceExpression] = [.smiling, .tearsOfJoy, .loudlyCrying, .thinking, .angry, .heartEyes]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: size + 6))], spacing: 10) {
                        ForEach(Self.preview, id: \.self) { e in DrawnFace(recipe: draft, expression: e, size: size) }
                    }
                    .padding(.vertical, 4)
                }
                Section("Head") {
                    ColorPicker("Skin, fur or scales", selection: colour(\.skin), supportsOpacity: false)
                    picker("Ears", FaceParts.ears, \.ears)
                    Toggle("Animal muzzle", isOn: $draft.muzzle)
                    picker("Horns", FaceParts.horns, \.horns)
                }
                Section("Hair") {
                    picker("Hair", FaceParts.hair, \.hair)
                    if draft.hair != "bald" { ColorPicker("Hair colour", selection: colour(\.hairColor), supportsOpacity: false) }
                    picker("Beard", FaceParts.beard, \.beard)
                    if draft.beard != "none" { ColorPicker("Beard colour", selection: beardColour, supportsOpacity: false) }
                }
                Section("Extras") {
                    picker("Wears", FaceParts.item, \.item)
                    if draft.item != "none" { ColorPicker("Its colour", selection: colour(\.itemColor), supportsOpacity: false) }
                    picker("Mark", FaceParts.mark, \.mark)
                }
            }
            .navigationTitle("Reaction face")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { done(draft.normalized()); dismiss() } }
            }
        }
    }

    private func picker(_ title: String, _ parts: [String], _ key: WritableKeyPath<FaceRecipe, String>) -> some View {
        Picker(title, selection: Binding(get: { draft[keyPath: key] }, set: { draft[keyPath: key] = $0 })) {
            ForEach(parts, id: \.self) { Text(FaceParts.label($0)).tag($0) }
        }
    }

    private func colour(_ key: WritableKeyPath<FaceRecipe, String>) -> Binding<Color> {
        Binding(get: { Self.color(draft[keyPath: key]) }, set: { draft[keyPath: key] = Self.hex($0) })
    }

    private var beardColour: Binding<Color> {
        Binding(get: { Self.color(draft.beardColor ?? draft.hairColor) }, set: { draft.beardColor = Self.hex($0) })
    }

    static func color(_ hex: String) -> Color {
        FaceColor.rgb(hex).map { Color(red: $0.r, green: $0.g, blue: $0.b) } ?? .gray
    }

    static func hex(_ color: Color) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
        return FaceColor.hex(Double(r), Double(g), Double(b))
    }
}
