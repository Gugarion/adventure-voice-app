import SwiftUI

/// The host's status strip: everything that used to stack up above the text box, one line at a time.
struct HostStatusStrip: View {
    @ObservedObject var session: GameSession
    @ObservedObject var narrator: Narrator
    @ObservedObject private var downloads = VoiceDownloads.shared
    let open: (NoticeLink) -> Void
    let openArc: (UUID) -> Void

    init(session: GameSession, open: @escaping (NoticeLink) -> Void, openArc: @escaping (UUID) -> Void) {
        self._session = ObservedObject(wrappedValue: session)
        self._narrator = ObservedObject(wrappedValue: session.phoneNarrator)
        self.open = open
        self.openArc = openArc
    }

    var body: some View {
        StatusStrip(lines: lines)
            .task(id: session.notice) {
                // A notice is announced for VoiceOver, and left up longer while it's on or when it opens something.
                guard let notice = session.notice else { return }
                UIAccessibility.post(notification: .announcement, argument: notice)
                let seconds = PictureNotice.seconds(linked: session.noticeOpens != nil, voiceOver: UIAccessibility.isVoiceOverRunning)
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                if session.notice == notice { session.notice = nil }
            }
    }

    private var lines: [StatusLine] {
        var out: [StatusLine] = []
        if let e = session.error { out.append(errorLine(e)) }
        if let p = session.arcToOffer, session.privateScreen == nil {
            let id = p.id
            out.append(StatusLine(id: "arc", rank: .needsYou, icon: "sparkles",
                                  text: "\(p.name), your character's arc card is ready",
                                  detail: "What they want, and who they're tied to.",
                                  actions: [.init(title: "Open", prominent: true) { openArc(id) }]))
        }
        out += undoLines + messageLines + roundLines
        if let n = session.notice {
            // Tapping a notice that names a picture, a look or a page opens it.
            let tap: (() -> Void)? = session.noticeOpens.map { link in
                { session.notice = nil; open(link) }
            }
            out.append(StatusLine(id: "notice", rank: .notice, icon: "info.circle", text: n, tap: tap, close: { session.notice = nil }))
        }
        for e in TTSEngine.allCases {
            guard let p = downloads.progress[e] else { continue }
            out.append(StatusLine(id: "download-\(e)", rank: .download, icon: "arrow.down.circle",
                                  text: "Downloading the \(e.displayName) voice: \(Int(p * 100))%", progress: p))
        }
        if let p = narrator.preparing {
            out.append(StatusLine(id: "narration", rank: .narration, icon: "waveform", text: NarrationPrep.caption(p),
                                  progress: p.textDone ? Double(p.ready) / Double(max(p.total, 1)) : -1))
        }
        if !session.artJobs.isEmpty {
            let n = session.artJobs.count
            out.append(StatusLine(id: "painting", rank: .painting, icon: "paintbrush",
                                  text: PCReachRules.statusLine(count: n, unreachable: session.onPC && session.pcUnreachable),
                                  tap: { open(.painting) }))
        }
        return out
    }

    private func errorLine(_ e: String) -> StatusLine {
        var actions: [StatusLine.Action] = []
        if session.turnFailed { actions.append(.init(title: "Try again", prominent: true) { session.retryTurn() }) }
        return StatusLine(id: "error", rank: .error, icon: "exclamationmark.triangle.fill", text: e,
                          actions: actions, close: { session.error = nil })
    }

    /// Someone wants to take back a move, or the table is asked before an undo.
    private var undoLines: [StatusLine] {
        guard let u = session.undoProposal else { return [] }
        if let by = u.by, let host = session.party.hostID, u.waitingOn.contains(host) {
            let who = session.party.player(by)?.name ?? "A player"
            return [StatusLine(id: "undo", rank: .needsYou, icon: "arrow.uturn.backward",
                               text: "\(who) wants to take back their last move.",
                               actions: [.init(title: "Allow", prominent: true) { session.agreeToUndo(by: host) },
                                         .init(title: "Keep it") { session.objectToUndo(by: nil) }])]
        }
        let names = u.waitingOn.compactMap { session.party.player($0)?.name }
        return [StatusLine(id: "undo", rank: .round, icon: "clock",
                           text: "Waiting for \(TableActivityStatus.names(names)) to agree",
                           detail: (u.redo ? "A new DM reply to " : "Going back to ") + u.label + ". It undoes their turn, so they're asked first.",
                           actions: [.init(title: "Cancel") { session.objectToUndo(by: nil) }])]
    }

    /// Private messages waiting for players on this phone: a line to open them, never a sheet that opens by itself.
    private var messageLines: [StatusLine] {
        guard session.party.isMultiplayer else { return [] }
        let waiting = session.party.players.filter { !$0.unread.isEmpty && !session.table.hasPhone($0.id) && $0.deviceID == nil }
        return waiting.map { p in
            let n = p.unread.count
            let id = p.id
            return StatusLine(id: "inbox-\(id)", rank: .privateMessage, icon: "lock.fill",
                              text: n == 1 ? "1 private message for \(p.name)" : "\(n) private messages for \(p.name)",
                              actions: [.init(title: "Open") { session.privateScreen = GameSession.PrivateScreen(playerID: id) }])
        }
    }

    /// The round in play: who the table waits on, with "Go on without them"; and the DM's reply, with Cancel.
    private var roundLines: [StatusLine] {
        var out: [StatusLine] = []
        if session.turnRunning {
            out.append(StatusLine(id: "turn", rank: .round, icon: "ellipsis.bubble", text: "The DM is replying",
                                  actions: [.init(title: "Cancel turn") { session.cancelTurn() }]))
        }
        let party = session.party
        guard party.isMultiplayer, party.reaction == nil else { return out }
        let goOn = StatusLine.Action(title: "Go on without them") { session.resolveEncounter() }
        let canGoOn = !session.declarations.isEmpty && !session.isBusy
        if party.mode.isOneShot || party.mode == .encounter {
            let declared = Set(session.declarations.keys)
            let waiting = (TableMoveRules.waitingFor(party, declared: declared) + session.awaitedMovers).map(\.name)
            let players = Set(party.present.map(\.id)).union(declared).union(session.awaitedMovers.map(\.id)).count
            let title = party.mode == .encounter
                ? "Encounter: \(declared.count) of \(players) moves in"
                : party.mode.label + (party.planSpan.map { ": \($0)" } ?? "")
            out.append(StatusLine(id: "round", rank: .round, icon: "person.3.sequence", text: title,
                                  detail: waiting.isEmpty ? nil : "Waiting for: " + waiting.joined(separator: ", "),
                                  ends: party.mode.isOneShot ? session.planEnds : nil,
                                  actions: canGoOn ? [goOn] : []))
        } else if party.mode == .spotlight, let p = party.player(party.spotlightID) {
            out.append(StatusLine(id: "round", rank: .round, icon: "light.overhead.right", text: "Spotlight on \(p.name)"))
        }
        return out
    }
}
