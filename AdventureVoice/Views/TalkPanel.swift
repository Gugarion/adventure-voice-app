import SwiftUI

/// The mic's part of the screen, the same on every phone. While listening: whether it still hears you, and the
/// newest words. Then the whole reply, waiting a moment before it goes. Listening about to start: Not now.
struct TalkPanel: View {
    enum Showing: Equatable {
        case listening(ListenState, heard: String)
        case sending(String, seconds: Int)
        case soon
    }

    let showing: Showing
    var meter: MicMeter? = nil
    let cancel: () -> Void
    var send: () -> Void = {}
    var edit: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch showing {
            case .listening(let state, let heard):
                status(state.label) {
                    if let meter, state != .finishing { MicLevel(meter: meter) } else { Image(systemName: "waveform") }
                }
                if !heard.isEmpty { words(heard) }
                ButtonRow {
                    Button("Cancel", role: .cancel, action: cancel).pill()
                    if !heard.isEmpty && state != .finishing { Button("Done", action: send).pill(prominent: true) }
                }
            case .sending(let reply, let seconds):
                status("Mic off. Sending in \(seconds)") { Image(systemName: "paperplane") }
                words(reply)
                ButtonRow {
                    Button("Cancel", role: .destructive, action: cancel).pill()
                    Button("Edit", action: edit).pill()
                    Button("Send now", action: send).pill(prominent: true)
                }
            case .soon:
                status("Listening in a moment") { Image(systemName: "waveform") }
                Button("Not now", action: cancel).pill()
            }
        }
        .font(.footnote)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10))
    }

    private func status<Icon: View>(_ text: String, @ViewBuilder icon: () -> Icon) -> some View {
        HStack(spacing: 8) {
            icon().accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline.weight(.semibold))
    }

    /// All of it: a long reply scrolls, and stays at the newest words.
    private func words(_ text: String) -> some View {
        ViewThatFits(in: .vertical) {
            line(text)
            ScrollView { line(text) }.defaultScrollAnchor(.bottom)
        }
        .frame(maxHeight: 130)
    }

    private func line(_ text: String) -> some View {
        Text(text).font(.callout).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A waveform that fills as the player gets louder: the mic really hears them.
private struct MicLevel: View {
    @ObservedObject var meter: MicMeter

    var body: some View {
        Image(systemName: "waveform", variableValue: max(0.15, meter.loudness))
    }
}
