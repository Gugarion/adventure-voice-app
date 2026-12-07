import PhotosUI
import SwiftUI
import UIKit

/// "Take a photo" and "Choose from library" buttons. Hands back the kept copy: upright, about one megapixel, JPEG.
/// A character photo is sent to Anthropic once so Claude can describe the person, so before the first one this
/// phone asks for a clear yes (`describedByAI`). A photo used only as a reference picture is never sent, so it skips the question.
/// A picture a shared design is described from (`forDesign`) asks the same yes, worded for a picture that isn't kept.
struct CharacterPhotoButtons: View {
    var hasPhoto: Bool
    var describedByAI = true
    var forDesign = false
    var onPick: (Data) -> Void
    @State private var item: PhotosPickerItem?
    @Environment(\.windows) private var windows
    @AppStorage(PhotoConsent.key) private var agreed = false

    var body: some View {
        if describedByAI && !agreed {
            Button(forDesign ? "Use a picture" : "Use a photo", systemImage: forDesign ? "photo" : "person.crop.square") {
                windows.ask(Question(title: forDesign ? "Send pictures to Anthropic?" : "Send photos to Anthropic?",
                                     message: forDesign ? PhotoConsent.designExplanation : PhotoConsent.explanation,
                                     choices: [.init(title: "Allow") { agreed = true }, .cancel()], alert: true))
            }
        } else {
            pickers
        }
    }

    @ViewBuilder private var pickers: some View {
        if UIImagePickerController.isSourceTypeAvailable(.camera) {
            Button(hasPhoto ? "Take a new photo" : "Take a photo", systemImage: "camera") {
                windows.showFull { CameraWindow(onPick: onPick) }
            }
        }
        PhotosPicker(selection: $item, matching: .images) {
            Label(hasPhoto ? "Choose another photo" : "Choose from library", systemImage: "photo.on.rectangle")
        }
        .onChange(of: item) { _, picked in
            guard let picked else { return }
            item = nil
            Task {
                guard let data = try? await picked.loadTransferable(type: Data.self), let image = UIImage(data: data),
                      let jpeg = PhotoPrep.jpeg(image) else { return }
                await MainActor.run { onPick(jpeg) }
            }
        }
    }
}

/// The one yes a phone gives before character photos are described by Claude.
enum PhotoConsent {
    static let key = "photo.describeConsent"
    static let explanation = "A character photo is sent once to Anthropic, the company that makes Claude, so it can write a description of the person for the pictures. After that it's kept only on the phone that paints the pictures (and on the PC that paints them, if one does). At a shared table that's the host's phone, and the host can see the photo. It's never shown to the other players. A photo can be removed at any time."
    static let designExplanation = "A picture you pick for a shared design is sent once to Anthropic, the company that makes Claude, so it can write a description of the design. Only that description is kept; the picture isn't saved. Character photos you add later are sent the same way, so they can be described."
    /// Footer wording for the screens that take a photo.
    static let footer = "The photo is sent once to Anthropic to be described, then kept only on the phone that paints the pictures (and the PC, if one paints them). It's never shown to other players."
}

/// The camera, full screen; closes itself once a photo is taken or it's cancelled.
private struct CameraWindow: View {
    let onPick: (Data) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        CameraPicker { image in
            dismiss()
            if let image, let jpeg = PhotoPrep.jpeg(image) { onPick(jpeg) }
        }
        .ignoresSafeArea()
    }
}

/// The system camera. Hands back the photo, or nil when cancelled.
private struct CameraPicker: UIViewControllerRepresentable {
    var done: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let done: (UIImage?) -> Void
        init(done: @escaping (UIImage?) -> Void) { self.done = done }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            done(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { done(nil) }
    }
}
