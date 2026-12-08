import Combine
import Foundation

/// The guided tour on screen, if any. The rules are shared (Core/GuidedTours.swift) and what this phone has seen
/// is in Engine/TourStore.swift; this only holds the tour being shown so the screens can draw it
/// (Views/TourViews.swift).
@MainActor
final class TourGuide: ObservableObject {
    static let shared = TourGuide()
    @Published private(set) var run: TourRun?
    @Published private(set) var progress: TourProgress
    private let store: TourStore

    init(store: TourStore = .shared) {
        self.store = store
        progress = store.progress
    }

    /// Something that can start a tour happened. A tour already showing carries on; the layout tests never get one.
    func trigger(_ t: TourTrigger) {
        guard run == nil, !TestLaunch.layoutGallery, let tour = store.tour(for: t) else { return }
        run = TourRun(tour)
    }

    /// Starts a tour whether or not it was seen before (the tutorial always shows the basics).
    func start(_ id: TourID) {
        guard !TestLaunch.layoutGallery else { return }
        run = TourRun(TourCatalog.tour(id))
    }

    func next() {
        guard var r = run else { return }
        if r.next() { run = r } else { end(.finished) }
    }

    func back() { run?.back() }

    func skip() { end(.skipped) }

    /// The player did something a step may be waiting for.
    func happened(_ event: TourEvent) {
        guard var r = run else { return }
        if r.happened(event) { run = r } else { end(.finished) }
    }

    /// The screen a tour runs on closed before the tour ended: it stops for now and comes back next time.
    func leave(_ id: TourID) {
        if run?.tour.id == id { run = nil }
    }

    /// The Library's "Not now" on the tutorial offer.
    func skipTutorial() {
        store.ended(.basics, .skipped)
        progress = store.progress
    }

    /// Settings > Guided tours.
    func showAgain(_ ids: [TourID]) {
        store.showAgain(ids)
        progress = store.progress
    }

    private func end(_ how: TourEnd) {
        if let id = run?.tour.id { store.ended(id, how) }
        run = nil
        progress = store.progress
    }
}
