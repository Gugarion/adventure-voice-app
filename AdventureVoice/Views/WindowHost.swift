import SwiftUI
import UniformTypeIdentifiers

/// Windows (sheets and full-screen covers) and questions (alerts and confirmation dialogs) open from the root of a
/// screen, never from somewhere inside it.
///
/// SwiftUI ties a window or question to the view that carries its modifier, and closes it when that view goes away
/// or is copied. Inside a screen that happens all the time, so a window put there opened and closed again at once:
/// - on a Section, ForEach or Group the modifier is copied onto every row, and the copies open and close each other
///   (the face editor; New shared design from a look, build 47);
/// - on a row in a List or Form, a page of a picture carousel or a branch of an `if`, it closes when the row is
///   redrawn or scrolled away, or the branch flips;
/// - asked for while another one is still closing, it's dropped.
///
/// So:
/// - A screen's own windows and questions go on the root of its `body` (its NavigationStack, or the List, Form or
///   stack at the top), with `.window`, `.fullWindow`, `.alert` and `.confirmationDialog`.
/// - Anything used inside a screen (a picture, a row, a card, a section, buttons) asks the screen instead:
///   `@Environment(\.windows) private var windows`, then `windows.show { ... }`, `windows.showFull { ... }` or
///   `windows.ask(Question(...))`.
/// - Every window gets a host of its own (`.window` and `.fullWindow` add it), so whatever opens from inside a
///   window opens on top of it. One host shows one thing at a time: anything asked for meanwhile waits its turn.
///
/// WindowRulesTests reads the source and fails the build when a window or question is put anywhere else, and the
/// layout UI tests open the important ones and check they stay open.
@MainActor
final class WindowHost: ObservableObject {
    struct Shown: Identifiable {
        let id = UUID()
        let content: AnyView
        let onDismiss: (() -> Void)?
        var theme: Theme? = nil         // the theme of the screen that asked for it, so a story's windows match it
    }

    @Published var sheet: Shown?
    @Published var cover: Shown?
    @Published var question: Question?
    @Published var importing: FileImport?
    private var picking: FileImport?               // the same, kept until the file is handed over
    @Published var exporting: FileExport?
    private var saving: FileExport?
    private(set) var title = ""                    // the question's, kept while it closes
    private var waiting: [() -> Void] = []          // asked for while something here was showing or closing
    private var closing = false
    private var closed: (() -> Void)?               // the onDismiss of what is showing

    /// After an alert or dialog, UIKit needs its closing animation to finish before anything else can open.
    static let afterQuestion: UInt64 = 400_000_000

    func show<V: View>(onDismiss: (() -> Void)? = nil, theme: Theme? = nil, @ViewBuilder _ content: () -> V) {
        let s = Shown(content: AnyView(content()), onDismiss: onDismiss, theme: theme)
        open { self.closed = onDismiss; self.sheet = s }
    }

    func showFull<V: View>(onDismiss: (() -> Void)? = nil, theme: Theme? = nil, @ViewBuilder _ content: () -> V) {
        let s = Shown(content: AnyView(content()), onDismiss: onDismiss, theme: theme)
        open { self.closed = onDismiss; self.cover = s }
    }

    func ask(_ q: Question) {
        open { self.title = q.title; self.question = q }
    }

    func importFile(_ f: FileImport) {
        open { self.picking = f; self.importing = f }
    }

    /// The file the Files picker picked, for what asked for it (whether the picker has closed yet or not).
    func imported(_ url: URL) {
        let f = picking
        picking = nil
        f?.done(url)
    }

    func exportFile(_ f: FileExport) {
        open { self.saving = f; self.exporting = f }
    }

    func exported(_ result: Result<URL, Error>) {
        let f = saving
        saving = nil
        f?.done(result)
    }

    private var busy: Bool {
        closing || sheet != nil || cover != nil || question != nil || importing != nil || exporting != nil
    }

    private func open(_ action: @escaping () -> Void) {
        if busy { waiting.append(action) } else { action() }
    }

    /// A sheet or cover has finished closing.
    func windowClosed() {
        let done = closed
        closed = nil
        done?()
        next()
    }

    /// A question was answered or dismissed; its closing animation is still running.
    func questionClosed() {
        closing = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: Self.afterQuestion)
            closing = false
            next()
        }
    }

    private func next() {
        guard !busy, !waiting.isEmpty else { return }
        waiting.removeFirst()()
    }

    var exportShown: Binding<Bool> {
        Binding(get: { self.exporting != nil },
                set: { if !$0, self.exporting != nil { self.exporting = nil; self.questionClosed() } })
    }

    var importShown: Binding<Bool> {
        Binding(get: { self.importing != nil },
                set: { if !$0, self.importing != nil { self.importing = nil; self.questionClosed() } })
    }

    func questionShown(alert: Bool) -> Binding<Bool> {
        Binding(get: { self.question.map { $0.alert == alert } ?? false },
                set: { if !$0, self.question?.alert == alert { self.question = nil; self.questionClosed() } })
    }
}

/// The Files picker for one file.
struct FileImport {
    let types: [UTType]
    let done: (URL) -> Void            // only when a file was picked
}

/// The Files picker for saving a JSON file (a backup).
struct FileExport {
    let document: BackupDocument
    let name: String
    let done: (Result<URL, Error>) -> Void
}

/// An alert or a confirmation dialog: a title, an optional message and its buttons.
struct Question: Identifiable {
    struct Choice: Identifiable {
        let id = UUID()
        let title: String
        var role: ButtonRole? = nil
        var action: () -> Void = {}

        static func cancel(_ title: String = "Cancel", action: @escaping () -> Void = {}) -> Choice {
            Choice(title: title, role: .cancel, action: action)
        }
    }

    let id = UUID()
    let title: String
    var message: String? = nil
    let choices: [Choice]
    /// A centred alert; otherwise the choices come up from the bottom (a confirmation dialog).
    var alert = false
}

/// What a view inside a screen uses to open a window or ask a question: `@Environment(\.windows)`.
struct Windows {
    fileprivate let host: WindowHost?
    /// The theme of the screen asking (set by `.themed`), so its windows open in it.
    var theme: Theme? = nil

    @MainActor func show<V: View>(onDismiss: (() -> Void)? = nil, @ViewBuilder _ content: () -> V) {
        guard let host else { return missing() }
        host.show(onDismiss: onDismiss, theme: theme, content)
    }

    @MainActor func showFull<V: View>(onDismiss: (() -> Void)? = nil, @ViewBuilder _ content: () -> V) {
        guard let host else { return missing() }
        host.showFull(onDismiss: onDismiss, theme: theme, content)
    }

    @MainActor func ask(_ q: Question) {
        guard let host else { return missing() }
        host.ask(q)
    }

    /// The Files picker; `done` gets the file picked, if one is.
    @MainActor func importFile(_ types: [UTType], done: @escaping (URL) -> Void) {
        guard let host else { return missing() }
        host.importFile(FileImport(types: types, done: done))
    }

    /// The Files picker to save a JSON file under `name`.
    @MainActor func exportFile(_ document: BackupDocument, name: String, done: @escaping (Result<URL, Error>) -> Void) {
        guard let host else { return missing() }
        host.exportFile(FileExport(document: document, name: name, done: done))
    }

    private func missing() {
        assertionFailure("No window host above this view: the app's root and every window have one (.hostsWindows()).")
    }
}

private struct WindowsKey: EnvironmentKey {
    static let defaultValue = Windows(host: nil)
}

extension EnvironmentValues {
    var windows: Windows {
        get { self[WindowsKey.self] }
        set { self[WindowsKey.self] = newValue }
    }
}

private struct HostsWindows: ViewModifier {
    @StateObject private var host = WindowHost()
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        content
            .environment(\.windows, Windows(host: host, theme: theme))
            .modifier(ThemeSurface())                   // every window is drawn in the theme it opened in
            .sheet(item: $host.sheet, onDismiss: { host.windowClosed() }) { $0.content.hostsWindows().environment(\.theme, $0.theme ?? theme) }
            .fullScreenCover(item: $host.cover, onDismiss: { host.windowClosed() }) { $0.content.hostsWindows().environment(\.theme, $0.theme ?? theme) }
            .confirmationDialog(host.title, isPresented: host.questionShown(alert: false),
                                titleVisibility: .visible, presenting: host.question) { q in
                ForEach(q.choices) { c in Button(c.title, role: c.role, action: c.action) }
            } message: { q in
                if let m = q.message { Text(m) }
            }
            .alert(host.title, isPresented: host.questionShown(alert: true), presenting: host.question) { q in
                ForEach(q.choices) { c in Button(c.title, role: c.role, action: c.action) }
            } message: { q in
                if let m = q.message { Text(m) }
            }
            .fileImporter(isPresented: host.importShown, allowedContentTypes: host.importing?.types ?? []) { result in
                if case .success(let url) = result { host.imported(url) }
            }
            .fileExporter(isPresented: host.exportShown, document: host.exporting?.document, contentType: .json,
                          defaultFilename: host.exporting?.name) { host.exported($0) }
    }
}

extension View {
    /// Where the windows and questions asked for inside this view open. The app's root has one, and so does every
    /// window opened with `.window`, `.fullWindow` or `windows.show`.
    func hostsWindows() -> some View { modifier(HostsWindows()) }

    /// A screen's own sheet. Use it only on the root of a screen's `body` (see WindowHost).
    func window<V: View>(isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil,
                         @ViewBuilder content: @escaping () -> V) -> some View {
        sheet(isPresented: isPresented, onDismiss: onDismiss) { content().hostsWindows() }
    }

    func window<Item: Identifiable, V: View>(item: Binding<Item?>, onDismiss: (() -> Void)? = nil,
                                             @ViewBuilder content: @escaping (Item) -> V) -> some View {
        sheet(item: item, onDismiss: onDismiss) { content($0).hostsWindows() }
    }

    /// A screen's own full-screen cover. Use it only on the root of a screen's `body` (see WindowHost).
    func fullWindow<V: View>(isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil,
                             @ViewBuilder content: @escaping () -> V) -> some View {
        fullScreenCover(isPresented: isPresented, onDismiss: onDismiss) { content().hostsWindows() }
    }

    func fullWindow<Item: Identifiable, V: View>(item: Binding<Item?>, onDismiss: (() -> Void)? = nil,
                                                 @ViewBuilder content: @escaping (Item) -> V) -> some View {
        fullScreenCover(item: item, onDismiss: onDismiss) { content($0).hostsWindows() }
    }
}
