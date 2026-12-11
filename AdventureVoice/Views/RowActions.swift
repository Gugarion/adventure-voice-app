import SwiftUI

// A row's actions, always in sight. Swipes and long-presses were found by nobody (a note waiting for the DM, a theme
// or a change on a look could only go by swiping), so every row with actions shows a "…" button, and one list of
// actions feeds all four places: the "…" menu, the long-press menu, the swipe (a shortcut, Core/RowActionRules.swift)
// and the row's VoiceOver actions. RowActionRulesTests keeps `.swipeActions`, `.onDelete` and row `.contextMenu`
// out of everything else.

/// One thing a row can do.
struct RowAction: Identifiable {
    /// Asked before the action runs (`windows.ask`, from the screen's root), for anything that can't be undone.
    struct Confirm {
        let title: String
        var message: String? = nil
        var button: String
    }

    let title: String
    let systemImage: String
    var destructive = false
    var confirm: Confirm? = nil
    /// Off for actions only the menus carry (a submenu, or one rarely used).
    var inSwipe = true
    var disabled = false
    /// A submenu, in the "…" and long-press menus only.
    var choices: [RowAction] = []
    /// Tells apart actions whose titles can match (choices named by the player, like two universes of one name).
    var key: String? = nil
    var run: () -> Void = {}

    var id: String { key ?? title }

    /// A destructive action that asks first: `title` names it ("Delete"), `ask` is the question.
    static func remove(_ title: String = "Remove", systemImage: String = "trash", ask: String, message: String? = nil,
                       button: String? = nil, run: @escaping () -> Void) -> RowAction {
        RowAction(title: title, systemImage: systemImage, destructive: true,
                  confirm: Confirm(title: ask, message: message, button: button ?? title), run: run)
    }

    /// A destructive action whose screen asks the question itself (its own dialog on the screen's root).
    static func removeAsked(_ title: String, systemImage: String = "trash", run: @escaping () -> Void) -> RowAction {
        RowAction(title: title, systemImage: systemImage, destructive: true, run: run)
    }
}

extension View {
    /// Gives a row its actions. With `button` (the default) the "…" button goes at the row's trailing edge; a row that
    /// is a NavigationLink or a Button puts `RowActionsButton` inside its label instead (so its own tap keeps working
    /// and the chevron stays last) and passes `button: false`.
    func rowActions(_ name: String, _ actions: [RowAction], button: Bool = true) -> some View {
        modifier(RowActionsModifier(name: name, actions: actions, button: button))
    }
}

/// The "…" button: a menu of all of a row's actions.
struct RowActionsButton: View {
    let name: String
    let actions: [RowAction]
    @Environment(\.windows) private var windows

    var body: some View {
        Menu {
            RowActionItems(actions: actions, windows: windows)
        } label: {
            Image(systemName: "ellipsis.circle").imageScale(.large).frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.borderless)      // its own tap, not the row's
        .accessibilityLabel("Actions for \(name)")
    }
}

/// The menu items for a row's actions (the "…" menu and the long-press menu).
private struct RowActionItems: View {
    let actions: [RowAction]
    let windows: Windows

    var body: some View {
        ForEach(actions) { a in
            if a.choices.isEmpty {
                Button(a.title, systemImage: a.systemImage, role: a.destructive ? .destructive : nil) {
                    RowActionsModifier.perform(a, windows)
                }
                .disabled(a.disabled)
            } else {
                Menu(a.title, systemImage: a.systemImage) {
                    ForEach(a.choices) { c in
                        Button(c.title, role: c.destructive ? .destructive : nil) { RowActionsModifier.perform(c, windows) }
                            .disabled(c.disabled)
                    }
                }
                .disabled(a.disabled)
            }
        }
    }
}

private struct RowActionsModifier: ViewModifier {
    let name: String
    let actions: [RowAction]
    let button: Bool
    @Environment(\.windows) private var windows

    func body(content: Content) -> some View {
        if actions.isEmpty {
            content
        } else {
            let swipe = RowActionRules.swipe(actions.map {
                RowActionRules.Item(destructive: $0.destructive, inSwipe: $0.inSwipe && $0.choices.isEmpty && !$0.disabled)
            }).map { actions[$0] }
            row(content)
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    ForEach(swipe) { a in
                        // No destructive role here: in a swipe that slides the row away before the question is answered.
                        Button(a.title, systemImage: a.systemImage) { Self.perform(a, windows) }
                            .tint(ThemeStyle.theme(a.destructive ? .alert : .accent))
                    }
                }
                .contextMenu { RowActionItems(actions: actions, windows: windows) }
                .accessibilityActions {
                    // VoiceOver already offers the swipe's actions; these add the rest, so none is listed twice.
                    ForEach(actions.filter { a in !a.disabled && !swipe.contains { $0.id == a.id } }) { a in
                        if a.choices.isEmpty {
                            Button(a.title) { Self.perform(a, windows) }
                        } else {
                            ForEach(a.choices.filter { !$0.disabled }) { c in
                                Button("\(a.title): \(c.title)") { Self.perform(c, windows) }
                            }
                        }
                    }
                }
        }
    }

    @ViewBuilder private func row(_ content: Content) -> some View {
        if button {
            HStack {
                content
                Spacer(minLength: 0)
                RowActionsButton(name: name, actions: actions)
            }
        } else {
            content
        }
    }

    /// Runs an action, asking first when it says so.
    @MainActor static func perform(_ a: RowAction, _ windows: Windows) {
        guard let c = a.confirm else { return a.run() }
        windows.ask(Question(title: c.title, message: c.message,
                             choices: [.init(title: c.button, role: .destructive, action: a.run), .cancel()]))
    }
}
