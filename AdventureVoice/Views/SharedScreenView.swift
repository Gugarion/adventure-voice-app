import SwiftUI
import UIKit

/// The room's shared screen ("party mode"): an iPhone or iPad joined with the display role, often mirrored to a TV
/// with AirPlay. It shows the story to everyone, big enough to read from across the room: the scene's picture,
/// the story as it arrives, whose turn it is, the options with live votes, and how to join. It has no controls
/// that act for a player (every phone is a controller) and is never sent anything private (TableWire.forDisplay).
/// It keeps the device awake while it's shown.
struct SharedScreenView: View {
    @ObservedObject var guest: TableGuest
    let state: TableState
    @State private var joinCode = Invite(.nearby).qrImage()     // made once, not with every word that arrives

    var body: some View {
        SharedScreenBoard(view: SharedScreen.view(state), picture: pictureURL, joinCode: joinCode)
            .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    /// The scene's picture, once it has arrived from the host's phone.
    private var pictureURL: URL? {
        _ = guest.pictureTick
        guard let story = state.storyID, let p = SharedScreen.view(state).picture, TablePictures.has(p.id, story: story) else { return nil }
        return TablePictures.url(p.id, story: story)
    }
}

/// What the shared screen draws, from its view of the table (SharedScreen.View). Side by side in landscape (the
/// picture and the votes on one side, the story on the other), one above the other in portrait. Sizes follow the
/// screen, so a mirrored TV reads the same as an iPad on a shelf.
struct SharedScreenBoard: View {
    let view: SharedScreen.View
    let picture: URL?
    let joinCode: UIImage?

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height
            let unit = max(15, min(geo.size.width, geo.size.height) / (wide ? 26 : 22))
            Group {
                if view.phase == .waiting {
                    waiting(unit: unit, wide: wide)
                } else if wide {
                    HStack(alignment: .top, spacing: unit * 1.5) {
                        VStack(alignment: .leading, spacing: unit) {
                            pictureBox(height: geo.size.height * 0.5)
                            decisions(unit: unit)
                            Spacer(minLength: 0)
                            joinCorner(unit: unit)
                        }
                        .frame(width: geo.size.width * 0.42)
                        story(unit: unit)
                    }
                } else {
                    VStack(alignment: .leading, spacing: unit) {
                        pictureBox(height: geo.size.height * 0.3)
                        story(unit: unit)
                        decisions(unit: unit)
                        joinCorner(unit: unit)
                    }
                }
            }
            .padding(unit)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
        .background(Color(.systemBackground))
    }

    // MARK: Pieces

    @ViewBuilder private func pictureBox(height: CGFloat) -> some View {
        if let picture {
            StoredImage(url: picture, fit: true, description: "Picture of this scene")
                .frame(maxWidth: .infinity)
                .frame(height: height)
        }
    }

    /// The story so far this turn: the moves it answers (with their fate checks), then the DM's words as they
    /// arrive, kept scrolled to the newest line.
    private func story(unit: CGFloat) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: unit * 0.8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(view.title).font(.system(size: unit * 1.1, weight: .bold))
                        Spacer(minLength: unit)
                        Text("Chapter \(view.chapter)").font(.system(size: unit * 0.8)).foregroundStyle(.secondary)
                    }
                    ForEach(Array(view.lead.enumerated()), id: \.offset) { _, m in moveLine(m, unit: unit) }
                    if !view.story.isEmpty {
                        Text(view.story)
                            .font(.system(size: unit * 1.15))
                            .lineSpacing(unit * 0.25)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(Array(view.notes.enumerated()), id: \.offset) { _, note in
                        Label(note, systemImage: "text.bubble")
                            .font(.system(size: unit * 0.8))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if view.phase == .thinking {
                        Label("The DM is thinking...", systemImage: "ellipsis.bubble")
                            .font(.system(size: unit))
                            .foregroundStyle(.secondary)
                    }
                    if let clock = view.clock {
                        Label(clock, systemImage: "hourglass").font(.system(size: unit * 0.9)).foregroundStyle(.orange)
                    }
                    if view.chapterEnded {
                        Text("End of chapter \(view.chapter)").font(.system(size: unit * 1.1, weight: .semibold))
                    }
                    ForEach(Array(view.since.enumerated()), id: \.offset) { _, m in moveLine(m, unit: unit) }
                    Color.clear.frame(height: 1).id("end")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: view.story) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
            .onChange(of: view.since.count) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
        }
    }

    private func moveLine(_ m: SharedScreen.Move, unit: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: unit * 0.2) {
            Text(m.text)
                .font(.system(size: unit * 0.95))
                .padding(unit * 0.5)
                .background(Color.orange.opacity(0.18), in: RoundedRectangle(cornerRadius: unit * 0.5))
            if let fate = m.fate {
                Text(fate).font(.system(size: unit * 0.85, weight: .semibold)).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Whose turn it is, the options with their votes, and any other vote that's open.
    private func decisions(unit: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: unit * 0.5) {
            if let turn = view.turn {
                Label(turn, systemImage: "person.3.sequence")
                    .font(.system(size: unit, weight: .semibold))
            }
            ForEach(Array(view.options.enumerated()), id: \.offset) { _, o in optionRow(o, unit: unit) }
            ForEach(view.votes, id: \.self) { v in
                Label(v, systemImage: "hand.raised").font(.system(size: unit * 0.85)).foregroundStyle(.secondary)
            }
        }
    }

    private func optionRow(_ o: SharedScreen.Option, unit: CGFloat) -> some View {
        HStack(alignment: .top, spacing: unit * 0.5) {
            Text(o.letter.isEmpty ? "DM" : o.letter)
                .font(.system(size: unit, weight: .bold))
                .frame(width: unit * 1.6, height: unit * 1.6)
                .background(o.leading ? Color.accentColor : Color.secondary.opacity(0.2), in: Circle())
                .foregroundStyle(o.leading ? Color.white : Color.primary)
                .accessibilityHidden(o.letter.isEmpty)
            VStack(alignment: .leading, spacing: unit * 0.15) {
                Text(o.text).font(.system(size: unit * 0.95)).fixedSize(horizontal: false, vertical: true)
                if !o.voters.isEmpty {
                    Text(SharedScreen.joined(o.voters)).font(.system(size: unit * 0.75)).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: unit * 0.3)
            if let count = o.count {
                Text("\(count)")
                    .font(.system(size: unit * 1.1, weight: .bold).monospacedDigit())
                    .accessibilityLabel(count == 1 ? "1 vote" : "\(count) votes")
            }
        }
        .padding(unit * 0.4)
        .background(o.leading ? Color.accentColor.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: unit * 0.5))
        .accessibilityElement(children: .combine)
    }

    /// Before the story starts: the table, who is here, and a big way in for newcomers.
    private func waiting(unit: CGFloat, wide: Bool) -> some View {
        let layout = wide ? AnyLayout(HStackLayout(spacing: unit * 2)) : AnyLayout(VStackLayout(spacing: unit * 1.5))
        return layout {
            VStack(alignment: wide ? .leading : .center, spacing: unit * 0.8) {
                Text(view.title).font(.system(size: unit * 1.8, weight: .bold)).multilineTextAlignment(wide ? .leading : .center)
                Text("Waiting for the story to start").font(.system(size: unit * 1.1)).foregroundStyle(.secondary)
                if !view.players.isEmpty {
                    Text("At the table: " + SharedScreen.joined(view.players))
                        .font(.system(size: unit))
                        .multilineTextAlignment(wide ? .leading : .center)
                }
            }
            joinBox(unit: unit, size: unit * 9)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func joinCorner(unit: CGFloat) -> some View {
        joinBox(unit: unit * 0.7, size: unit * 4)
    }

    /// The QR code to scan, with the words for anyone who'd rather open the app.
    private func joinBox(unit: CGFloat, size: CGFloat) -> some View {
        HStack(spacing: unit * 0.6) {
            if let joinCode {
                Image(uiImage: joinCode).interpolation(.none).resizable().scaledToFit()
                    .frame(width: size, height: size)
                    .accessibilityLabel("QR code to join this table")
            }
            Text("Join on your phone: scan this, or open Adventure Together and tap Join a friend's game.")
                .font(.system(size: unit * 0.8))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
