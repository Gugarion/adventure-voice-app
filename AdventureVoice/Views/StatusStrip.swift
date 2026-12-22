import SwiftUI

/// One line in the status strip above the text box: an error, something waiting on this player, a notice,
/// a download, narration being prepared, pictures painting. Decisions go under the story, not here.
struct StatusLine: Identifiable {
    struct Action {
        let title: String
        var prominent = false
        let run: () -> Void
    }

    let id: String
    let rank: StatusRank
    let icon: String
    let text: String
    var detail: String? = nil
    var progress: Double? = nil        // 0...1, or below 0 while there's nothing to count yet
    var ends: Date? = nil              // a countdown, when there's a time limit
    var actions: [Action] = []
    var tap: (() -> Void)? = nil
    var close: (() -> Void)? = nil

    var tint: Color {
        switch rank {
        case .error: return .red
        case .needsYou, .privateMessage: return .orange
        default: return .secondary
        }
    }
}

/// The status strip: one line at a time, most urgent first, with "2 more" to see the rest.
struct StatusStrip: View {
    let lines: [StatusLine]
    @State private var expanded = false

    var body: some View {
        let ordered = StatusStripRules.ordered(lines) { $0.rank }
        let count = StatusStripRules.shown(ordered.count, expanded: expanded)
        if !ordered.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(ordered.prefix(count)) { StatusLineView(line: $0) }
                if let more = StatusStripRules.moreLabel(total: ordered.count, expanded: expanded) {
                    Button(more) { withAnimation { expanded.toggle() } }
                        .font(.caption)
                        .buttonStyle(.borderless)
                        .oneLine()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct StatusLineView: View {
    let line: StatusLine

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: line.icon).foregroundStyle(line.tint).frame(width: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(line.text).font(.callout).lineLimit(3)
                if let d = line.detail { Text(d).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                progressBar
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { line.tap?() }
            .accessibilityAddTraits(line.tap == nil ? [] : .isButton)
            // A line that opens something shows it, unless its own buttons are the way in.
            if line.tap != nil, line.actions.isEmpty {
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            if let ends = line.ends { CountdownText(ends: ends).font(.caption.monospacedDigit()) }
            ForEach(line.actions.indices, id: \.self) { i in actionButton(line.actions[i]) }
            if let close = line.close {
                Button(action: close) { Image(systemName: "xmark").frame(width: 44, height: 44) }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Close")
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 4)
        .frame(minHeight: 44)
        .background(line.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder private var progressBar: some View {
        if let p = line.progress {
            if p < 0 { ProgressView().controlSize(.small) } else { ProgressView(value: min(p, 1)) }
        }
    }

    @ViewBuilder private func actionButton(_ a: StatusLine.Action) -> some View {
        if a.prominent {
            Button(a.title, action: a.run).pill(prominent: true)
        } else {
            Button(a.title, action: a.run).pill()
        }
    }
}

/// The "..." at the end of a DM turn: the same things a long press on the passage offers, plus the ones for the
/// latest turn (read it again, skip this moment).
struct TurnActionsMenu: View {
    var ask: () -> Void
    var copy: () -> Void
    var revise: (title: String, run: () -> Void)? = nil
    var picture: (() -> Void)? = nil
    var pictures = PictureActions()
    var readAgain: (() -> Void)? = nil
    var stopReading: (() -> Void)? = nil
    var skip: (() -> Void)? = nil
    var report: String? = nil          // the passage, for "Report a problem with this"
    @Environment(\.openURL) private var openURL

    var body: some View {
        Menu {
            Button("Ask about this", systemImage: "questionmark.bubble", action: ask)
            Button("Copy", systemImage: "doc.on.doc", action: copy)
            if let revise { Button(revise.title, systemImage: "pencil.line", action: revise.run) }
            if let picture { Button("Ask for a picture", systemImage: "paintbrush", action: picture) }
            pictures.buttons
            if let stopReading {
                Button("Stop reading", systemImage: "speaker.slash", action: stopReading)
            } else if let readAgain {
                Button("Read it again", systemImage: "arrow.counterclockwise", action: readAgain)
            }
            if let skip { Button("Skip this moment...", systemImage: "forward", action: skip) }
            if let report, let url = SupportMail.report(report) {
                Button("Report a problem with this", systemImage: "exclamationmark.bubble") { openURL(url) }
            }
        } label: {
            Image(systemName: "ellipsis.circle").frame(width: 44, height: 44)
        }
        .accessibilityLabel("More for this part of the story")
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

/// The support address from this build's settings (never written into the code), for reporting a story passage.
enum SupportMail {
    static var address: String? {
        guard let s = Bundle.main.object(forInfoDictionaryKey: "SupportEmail") as? String, s.contains("@") else { return nil }
        return s
    }

    /// A new email with the passage in it. Nothing is sent until the player sends it from Mail.
    static func report(_ passage: String) -> URL? {
        guard let address else { return nil }
        var c = URLComponents()
        c.scheme = "mailto"
        c.path = address
        let body = "What's wrong with this part of the story?\n\n\n---\n" + String(passage.prefix(1500))
        c.queryItems = [URLQueryItem(name: "subject", value: "Report: a story passage"), URLQueryItem(name: "body", value: body)]
        return c.url
    }

    static var url: URL? { address.flatMap { URL(string: "mailto:" + $0) } }
}

/// The voice commands, from the story menu's Talk section.
struct CommandsSheet: View {
    let showHost: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VoiceCommandsView(showHost: showHost)
                .toolbar { Button("Done") { dismiss() } }
        }
        .presentationDetents([.medium, .large])
    }
}

/// The question before a skip vote starts, the same on every phone.
enum SkipConfirmation {
    static func question(skip: @escaping () -> Void) -> Question {
        Question(title: "Ask the table to skip this moment?",
                 message: "Everyone votes. If most agree, the DM moves past this moment, no reason needed.",
                 choices: [.init(title: "Ask to skip", action: skip), .cancel()])
    }
}

/// The talk button: a mic, an up arrow while listening (send what I said), a stop square while the story is
/// read. Tinted with a badge while hands-free is on; touch and hold to switch hands-free.
struct MicButton: View {
    enum Mode { case idle, listening, reading }
    let state: Mode
    let handsFree: Bool
    var disabled = false
    let tap: () -> Void
    let setHandsFree: (Bool) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var symbol: String {
        switch state {
        case .idle: return "mic.circle.fill"
        case .listening: return "arrow.up.circle.fill"
        case .reading: return "stop.circle.fill"
        }
    }

    private var label: String {
        switch state {
        case .idle: return "Talk"
        case .listening: return "Send what I said"
        case .reading: return "Stop reading"
        }
    }

    var body: some View {
        Menu {
            Toggle("Hands-free", systemImage: "ear", isOn: Binding(get: { handsFree }, set: setHandsFree))
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 40))
                .symbolEffect(.pulse, isActive: state == .listening && !reduceMotion)
                .foregroundStyle(handsFree ? .theme(.success) : .theme(.accent))
                .overlay(alignment: .topTrailing) {
                    if handsFree {
                        Image(systemName: "ear.fill").font(.caption2).padding(3)
                            .background(.theme(.success), in: Circle()).foregroundStyle(.theme(.background))
                            .offset(x: 4, y: -4)
                    }
                }
        } primaryAction: {
            tap()
        }
        .disabled(disabled)
        .accessibilityLabel(label)
        .accessibilityValue(handsFree ? "Hands-free on" : "")
        .accessibilityHint("Touch and hold to switch hands-free")
    }
}
