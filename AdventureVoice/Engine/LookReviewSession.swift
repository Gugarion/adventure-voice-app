import Foundation

// "Review everything" (Core/LookReview.swift): the whole visual guide and its reference pictures go to the
// stronger reviewing model in one request; the looks with tips are marked in Looks, and Apply all takes every
// suggestion at once, with Undo. Host only (the key is on the host's phone). Advice: nothing is changed until
// the host taps Apply all.
extension GameSession {
    /// The most reference pictures sent with one review, and the largest file sent as one.
    static let reviewPictures = 12
    static let reviewPictureBytes = 3_500_000

    func reviewEverything() {
        guard !checkingLooks, !visualGuide.entries.isEmpty else { return }
        guard !settings.apiKey.isEmpty else { quickCheckEverything(); return }
        checkingLooks = true
        let guide = visualGuide
        // Picture checks: the reference sheets, kinds first, then the people in the latest scenes.
        var pictured: [String] = []
        var pictures: [DMPart] = []
        let order = guide.entries.filter { $0.kind == KindRules.kind } + guide.entries.filter { $0.kind != KindRules.kind }
        for e in order where pictured.count < Self.reviewPictures {
            guard let file = e.referenceImage, let data = try? Data(contentsOf: store.imageURL(file, story: story)),
                  data.count <= Self.reviewPictureBytes else { continue }
            pictured.append(e.key)
            pictures.append(.picture(DMPicture(data: data, mediaType: file.lowercased().hasSuffix(".png") ? "image/png" : "image/jpeg")))
        }
        let text = LookReview.request(guide: guide, painter: settings.backendKind, pictured: pictured,
                                      gaps: LookUpkeep.gaps(guide: guide, now: storyNow, limit: 20), world: world)
        let ask = DMRequest(instructions: DMInstructions(LookReview.rules), messages: [DMMessage(.table, [.text(text)] + pictures)], maxReply: 8000)
        let reviewer = settings.reviewer
        Task {
            let reply = try? await reviewer.stream(ask) { _ in }
            checkingLooks = false
            guard let reply, reply.stop != .refused else {
                notice = "The review didn't come back. Try again in a moment."
                return
            }
            let r = LookReview.parse(reply.text, guide: guide)
            var found: [String: DescriptionCheck.Checked] = [:]
            for item in r.items {
                guard let e = visualGuide.entry(item.key) else { continue }
                found[item.key] = DescriptionCheck.Checked(text: e.look, review: DescriptionCheck.Review(tips: item.tips, rewrite: item.rewrite))
            }
            lookTips = found
            lookReview = r.isEmpty ? nil : r
            notice = r.isEmpty ? "Every look reads well for the painter."
                : "\(r.items.count) look\(r.items.count == 1 ? " has" : "s have") tips" + (r.newKinds.isEmpty ? "" : ", and \(r.newKinds.count) new people to add") + ". They're marked in Looks."
        }
    }

    /// Takes every suggestion of the last review at once. The DM is told in one note; sheets of changed looks
    /// are painted again; Undo puts the guide back as it was.
    func applyReview() {
        guard let r = lookReview else { return }
        let before = visualGuide
        let result = LookReview.applied(r, to: before)
        guard !result.changed.isEmpty else { lookReview = nil; return }
        reviewUndo = before
        let stale = result.changed.filter { before.entry($0)?.sheet == true }
        replaceVisualGuide(result.guide, changedSheets: stale)
        for k in result.changed { lookTips[k] = nil }
        lookReview = nil
        let names = result.changed.compactMap { result.guide.entry($0)?.name }
        addHostNote("The host took the review's suggestions for: \(names.joined(separator: ", ")). They're saved: narrate to match, and don't send them again with save_looks.")
        if result.changed.count == 1 { offerRedraw(key: result.changed[0]) }
    }

    /// Without a key: the free quick checks on the art style and every look.
    private func quickCheckEverything() {
        var found: [String: DescriptionCheck.Checked] = [:]
        let style = DescriptionCheck.quick(visualGuide.style, field: .style)
        if !style.isEmpty { found[DescriptionCheck.styleKey] = DescriptionCheck.Checked(text: visualGuide.style, review: DescriptionCheck.Review(tips: style)) }
        for e in visualGuide.entries where !e.look.isEmpty {
            let tips = DescriptionCheck.quick(e.look, field: .look(kind: e.kind))
            if !tips.isEmpty { found[e.key] = DescriptionCheck.Checked(text: e.look, review: DescriptionCheck.Review(tips: tips)) }
        }
        lookTips = found
        notice = found.isEmpty ? "Every look reads well for the painter." : "\(found.count) look\(found.count == 1 ? " has" : "s have") tips. They're marked in Looks."
    }

    /// Puts the guide back as it was before Apply all.
    func undoReview() {
        guard let g = reviewUndo else { return }
        let changed = g.entries.filter { $0 != visualGuide.entry($0.key) }.map(\.key)
        replaceVisualGuide(g, changedSheets: changed.filter { g.entry($0)?.sheet == true })
        reviewUndo = nil
        addHostNote("The host undid the review's suggestions; the looks are as they were before.")
    }
}
