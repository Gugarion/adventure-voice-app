import CoreImage.CIFilterBuiltins
import SwiftUI

extension JoinAddress {
    /// This build's web address for join links (JOIN_LINK_ADDRESS in project.yml). Nil while it is still the
    /// placeholder, and then the app shows and sends only the links it always did. docs/join-links.md says how
    /// to turn it on.
    static let current = JoinAddress(configured: Bundle.main.object(forInfoDictionaryKey: "JoinLinkAddress") as? String)
}

/// A join link, as the host shows it or as this phone was opened with. Every way in (a scanned QR code, a tapped
/// link, a universal link, a pasted link) is read by JoinLink.parse, and JoinLink decides which link to show.
struct Invite: Equatable, Identifiable {
    var target: JoinTarget
    var id: String { JoinLink.appLink(target).absoluteString }

    /// From a turn notice: straight back to this phone's seat.
    var rejoin: RejoinLink? {
        if case .rejoin(let link) = target { return link }
        return nil
    }

    init(_ target: JoinTarget) {
        self.target = target
    }

    init?(_ url: URL) {
        guard let t = JoinLink.parse(url, address: .current) else { return nil }
        target = t
    }

    /// What the QR code holds: the https link once the build has a web address, else the app's own link.
    var shown: URL { JoinLink.linkToShow(target, address: .current) }
    /// A link that opens when tapped in a chat app, or nil when there isn't one to send.
    var shareable: URL? { JoinLink.linkToShare(target, address: .current) }

    /// Sent when there is no tappable link: where to tap, since an app's own link isn't tappable in most chat apps.
    static let howToJoin = "Join my Adventure Together game: open Adventure Together and tap Join a friend's game. Be in the same room as me."

    /// A QR code of the link, for a friend to scan with their camera.
    func qrImage() -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(shown.absoluteString.utf8)
        filter.correctionLevel = "M"
        guard let out = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
              let cg = CIContext().createCGImage(out, from: out.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// The host's invite for phones in the same room: a QR code to scan, and a link to send when there is one
/// that opens when tapped.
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
                if let link = invite.shareable {
                    Text("Friends scan this with their iPhone camera, or tap the link you send them.")
                        .multilineTextAlignment(.center).foregroundStyle(.secondary)
                    ShareLink(item: link, message: Text("Join my Adventure Together game. Be in the same room as me.")) {
                        Label("Send invite link", systemImage: "square.and.arrow.up")
                    }
                    .pill(prominent: true)
                } else {
                    Text("Friends scan this with their iPhone camera, or open the app and tap Join a friend's game.")
                        .multilineTextAlignment(.center).foregroundStyle(.secondary)
                    ShareLink(item: Invite.howToJoin) {
                        Label("Send how to join", systemImage: "square.and.arrow.up")
                    }
                    .pill(prominent: true)
                }
            }
            .padding(24)
            .navigationTitle("Invite")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}
