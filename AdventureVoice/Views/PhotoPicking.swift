import PhotosUI
import SwiftUI
import UIKit

/// "Take a photo" and "Choose from library" buttons. Hands back the kept copy: upright, about one megapixel, JPEG.
struct CharacterPhotoButtons: View {
    var hasPhoto: Bool
    var onPick: (Data) -> Void
    @State private var item: PhotosPickerItem?
    @State private var camera = false

    var body: some View {
        if UIImagePickerController.isSourceTypeAvailable(.camera) {
            Button(hasPhoto ? "Take a new photo" : "Take a photo", systemImage: "camera") { camera = true }
                .fullScreenCover(isPresented: $camera) {
                    CameraPicker { image in
                        camera = false
                        if let image, let jpeg = PhotoPrep.jpeg(image) { onPick(jpeg) }
                    }
                    .ignoresSafeArea()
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
