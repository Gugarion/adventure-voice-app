import Foundation

// What the story says about its pictures, the same on every platform. The painting itself is the shell's
// (PicturesPort; on iPhone, App/ArtQueue.swift).
extension GameSession {
    var onPC: Bool { settings.backendKind == .comfyUI }
    /// A notice that opens what it talks about when it's tapped: the picture that was made, the look it names.
    func tell(_ text: String, opens link: NoticeLink?) {
        noticeLink = link.map { LinkedNotice(text: text, link: $0) }
        notice = text
    }
    /// What the notice showing now opens: only the one `tell` gave it, never a later notice's.
    var noticeOpens: NoticeLink? { noticeLink?.opens(shown: notice) }
    /// What paints the pictures, for status lines: "your PC", "this iPhone", or the web generator.
    var painter: String {
        switch settings.backendKind {
        case .comfyUI: "your PC"
        case .phone: "this iPhone"
        default: "the picture generator"
        }
    }
    /// The same, to start a sentence: "Your PC", "This iPhone".
    var painterAtStart: String { painter.prefix(1).uppercased() + painter.dropFirst() }
    /// Roughly how long redrawing `count` pictures takes with the current painter.
    func redrawEstimate(_ count: Int) -> String {
        LookRules.estimate(count, each: settings.backendKind == .phone ? LookRules.minutesOnPhone : LookRules.minutesEach)
    }
    func updateLook(key: String, look: String) {
        guard let i = visualGuide.entries.firstIndex(where: { $0.key == key }) else { return }
        guard visualGuide.entries[i].look != look else { return }
        let old = visualGuide.entries[i]
        visualGuide.entries[i].setAnchor(look)
        _ = visualGuide.entries[i].settleBody(after: old, clock: visualGuide.clock)
        store.saveVisualGuide(visualGuide, for: story)
    }
}
