import SwiftUI

// What a guided tour looks like on an iPhone (the rules are in Core/GuidedTours.swift): a card at the top of the
// screen with the step's words and its buttons, and a glowing outline around the part of the screen it's about.
// - A screen that can show a tour puts `.tourCard()` on the root of its body.
// - A part of a screen a step points at carries `.tourSpot(.options)` (and so on). A step whose spot isn't on
//   screen still shows its card.
// The card is part of the screen, not a window, so it never covers or closes the screen's own windows.

extension View {
    /// Shows the tour that's running, if any, as a card above this screen's content.
    func tourCard() -> some View { modifier(TourCardSlot()) }

    /// Outlines this view while the tour's step points at `spot`. `active: false` for all but one copy of a view
    /// that repeats (only the latest turn is "the story").
    func tourSpot(_ spot: TourSpot, active: Bool = true) -> some View { modifier(TourSpotMark(spot: spot, active: active)) }
}

private struct TourCardSlot: ViewModifier {
    @ObservedObject private var guide = TourGuide.shared

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .top, spacing: 0) {
            if let run = guide.run {
                TourCard(run: run, next: guide.next, back: guide.back, skip: guide.skip)
                    .padding(.horizontal)
                    .padding(.vertical, 6)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.default, value: guide.run)
        // VoiceOver moves to the card when a step changes.
        .onChange(of: guide.run?.step) { _, step in
            if step != nil { UIAccessibility.post(notification: .layoutChanged, argument: nil) }
        }
    }
}

/// One step of a tour.
struct TourCard: View {
    let run: TourRun
    var next: () -> Void = {}
    var back: () -> Void = {}
    var skip: () -> Void = {}

    var body: some View {
        let step = run.step
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(step.title).font(.headline)
                Spacer(minLength: 8)
                Text(run.position).font(.caption).foregroundStyle(.theme(.quietText)).oneLine()
            }
            // At the largest text sizes the words scroll inside the card, so the card never takes the whole screen.
            ScrollView {
                Text(step.text).font(.callout).frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: 180)
            .fixedSize(horizontal: false, vertical: true)
            if step.waitsFor != nil {
                Label("Try it, or tap Next", systemImage: "hand.tap").font(.caption).foregroundStyle(.theme(.accent))
            }
            // Next is always there, also on a step that waits for the player to try something: a tour never holds
            // anyone up (build 53: stuck on "Or do anything you like").
            ButtonRow {
                Button("Skip tour", action: skip).pill()
                if !run.isFirst { Button("Back", action: back).pill() }
                Button(run.isLast ? "Done" : "Next", action: next).pill(prominent: true)
            }
        }
        .padding(12)
        .background(.theme(.card), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(.theme(.accent, 0.6), lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tour, step \(run.position)")
    }
}

private struct TourSpotMark: ViewModifier {
    let spot: TourSpot
    let active: Bool
    @ObservedObject private var guide = TourGuide.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var glow = false

    func body(content: Content) -> some View {
        let shown = active && guide.run?.step.spot == spot
        content.overlay {
            if shown {
                RoundedRectangle(cornerRadius: 12)
                    .stroke(.theme(.accent), lineWidth: 3)
                    .padding(-4)
                    .opacity(reduceMotion ? 1 : (glow ? 1 : 0.35))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .onAppear {
                        guard !reduceMotion else { return }
                        withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { glow = true }
                    }
                    .onDisappear { glow = false }
            }
        }
    }
}

/// A tutorial: the made-up story on the normal play screen, with its tour over it. The basics open from the welcome
/// screen, the Library's offer and Settings > Guided tours; the kingdom tutorial from Settings > Guided tours. Leaving
/// the kingdom tutorial asks whether to keep the kingdom as a story of the player's own.
struct TutorialView: View {
    let kind: TutorialOnPhone.Kind
    @StateObject private var session: GameSession
    @Environment(\.dismiss) private var dismiss
    @State private var askKeep = false

    init(settings: AppSettings, kind: TutorialOnPhone.Kind = .basics) {
        self.kind = kind
        _session = StateObject(wrappedValue: TutorialOnPhone.makeSession(settings: settings, kind: kind))
    }

    var body: some View {
        NavigationStack {
            PlayView(session: session)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Leave", systemImage: "xmark") {
                            if kind == .kingdom && !session.world.entries.isEmpty { askKeep = true } else { dismiss() }
                        }
                        .accessibilityLabel("Leave the tutorial")
                    }
                }
        }
        .confirmationDialog("Keep this kingdom?", isPresented: $askKeep, titleVisibility: .visible) {
            Button("Keep it as a new story") {
                TutorialOnPhone.keepKingdom(session)
                dismiss()
            }
            Button("Leave without keeping", role: .destructive) { dismiss() }
            Button("Stay", role: .cancel) {}
        } message: {
            Text("Everything the tutorial saved goes into a new story in your Library, played with your own DM. The tutorial's turns stay behind.")
        }
        .onAppear { TourGuide.shared.start(kind.tour) }
        .onDisappear {
            TourGuide.shared.leave(kind.tour)
            TutorialOnPhone.cleanUp()
        }
    }
}

/// Settings > Guided tours: play the tutorial again, and bring back the host and player tours.
struct GuidedToursSettingsView: View {
    var canPlayTutorial = true          // not from inside a story, where its narration would play over this one
    @EnvironmentObject private var s: AppSettings
    @ObservedObject private var guide = TourGuide.shared
    @Environment(\.windows) private var windows

    var body: some View {
        Form {
            Section {
                Button("Play the tutorial", systemImage: "graduationcap") {
                    windows.showFull { TutorialView(settings: s).environmentObject(s) }
                }
                .disabled(!canPlayTutorial)
                Button("Build a kingdom", systemImage: "crown") {
                    windows.showFull { TutorialView(settings: s, kind: .kingdom).environmentObject(s) }
                }
                .disabled(!canPlayTutorial)
            } footer: {
                Text(canPlayTutorial
                     ? "Two short made-up stories. The first shows the basics; the second builds a kingdom with you and shows how the DM keeps its world, looks and changes. They run on your phone: no API key, no cost and no pictures."
                     : "Open Settings from the Library to play the tutorials.")
            }
            Section {
                ForEach([TourID.host, .player, .universes], id: \.self) { id in
                    LabeledContent(TourCatalog.tour(id).title) {
                        if guide.progress.hasEnded(id) {
                            Button("Show again") { guide.showAgain([id]) }.oneLine()
                        } else {
                            Text("Shows next time").foregroundStyle(.theme(.quietText)).oneLine()
                        }
                    }
                }
            } header: {
                Text("Tours")
            } footer: {
                Text("Each tour shows once: the first time you host a story with friends, the first time you join someone else's, and the first time a shared universe opens.")
            }
        }
        .navigationTitle("Guided tours")
    }
}
