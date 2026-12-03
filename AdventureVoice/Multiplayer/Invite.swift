import CoreImage.CIFilterBuiltins
import SwiftUI

/// An invite to a game in the same room: a QR code of adventurevoice://join (scanning it opens the join screen,
/// which looks for the host's table nearby), and a message telling friends where to tap in the app. Friends
/// elsewhere get the iCloud invite.
struct Invite: Equatable, Identifiable {
    var rejoin: RejoinLink? = nil          // from a turn notice: straight back to this phone's seat
    var id: String { rejoin?.url.absoluteString ?? "join" }

    var url: URL { URL(string: "adventurevoice://join")! }

    init() {}

    init(rejoin: RejoinLink) {
        self.rejoin = rejoin
    }

    init?(_ url: URL) {
        if let link = RejoinLink(url) { rejoin = link; return }
        guard url.scheme == "adventurevoice", url.host == "join" else { return nil }
    }

    /// What's sent: where to tap, since a custom link isn't tappable in most messaging apps.
    static let message = "Join my Adventure Together game: open Adventure Together and tap Join a friend's game. Be in the same room as me."


    /// A QR code of the link, for a friend to scan with their camera.
    func qrImage() -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        filter.correctionLevel = "M"
        guard let out = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
              let cg = CIContext().createCGImage(out, from: out.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// The host's invite: a QR code to scan and a link to send.
struct InviteView: View {
    let invite: Invite
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                if let qr = invite.qrImage() {
                    Image(uiImage: qr).interpolation(.none).resizable().scaledToFit()
                        .frame(maxWidth: 260)
                        .accessibilityLabel("QR code of the invite link")
                }
                Text("Friends scan this with their iPhone camera, or open the app and tap Join a friend's game.")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary)
                ShareLink(item: Invite.message) {
                    Label("Send how to join", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(24)
            .navigationTitle("Invite")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}
