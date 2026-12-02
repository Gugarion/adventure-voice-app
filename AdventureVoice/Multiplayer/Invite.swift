import CoreImage.CIFilterBuiltins
import SwiftUI

/// An invite to a game as a link (and a QR code of it): adventurevoice://join, with the relay's address and
/// table code when the friend plays from elsewhere. Opening it fills in the join screen.
struct Invite: Equatable, Identifiable {
    var relay: String?
    var code: String?
    var rejoin: RejoinLink? = nil          // from a turn alert: straight back to this phone's seat
    var id: String { (relay ?? "") + (code ?? "") + (rejoin?.url.absoluteString ?? "") }

    var url: URL {
        var c = URLComponents()
        c.scheme = "adventurevoice"
        c.host = "join"
        if let relay, let code { c.queryItems = [URLQueryItem(name: "relay", value: relay), URLQueryItem(name: "code", value: code)] }
        return c.url ?? URL(string: "adventurevoice://join")!
    }

    init(relay: String? = nil, code: String? = nil) {
        self.relay = relay
        self.code = code
    }

    init(rejoin: RejoinLink) {
        self.rejoin = rejoin
    }

    init?(_ url: URL) {
        if let link = RejoinLink(url) { rejoin = link; return }
        guard url.scheme == "adventurevoice", url.host == "join" else { return nil }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        relay = items.first { $0.name == "relay" }?.value
        code = items.first { $0.name == "code" }?.value
    }

    /// The message that goes with the link.
    var message: String {
        relay == nil
            ? "Join my Adventure Together game: open this link on your iPhone, or open the app and tap Join a friend's game. Be in the same room as me."
            : "Join my Adventure Together game from anywhere: open this link on your iPhone, or in the app tap Join a friend's game > Anywhere, live and enter\nRelay address: \(relay ?? "")\nTable code: \(code ?? "")"
    }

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
                Text("Friends scan this with their iPhone camera, or you send them the link.")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary)
                ShareLink(item: invite.url, message: Text(invite.message)) {
                    Label("Send the invite link", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.borderedProminent)
                if invite.relay != nil {
                    Text("Anyone with the link can join this table, so send it only to the players.")
                        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
            }
            .padding(24)
            .navigationTitle("Invite")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}
