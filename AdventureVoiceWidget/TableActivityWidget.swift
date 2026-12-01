import ActivityKit
import SwiftUI
import WidgetKit

@main
struct AdventureVoiceWidgets: WidgetBundle {
    var body: some Widget { TableActivityWidget() }
}

/// "Your turn · 2 waiting" on the Lock Screen and in the Dynamic Island while a table is open.
struct TableActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TableActivityAttributes.self) { context in
            LockScreenTable(table: context.attributes.table, status: context.state)
                .widgetURL(URL(string: context.attributes.link))
                .activityBackgroundTint(Color.black.opacity(0.75))
                .activitySystemActionForegroundColor(.orange)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: context.state.symbol).foregroundStyle(.orange).font(.title2)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if let ends = context.state.ends, ends > Date() {
                        Text(timerInterval: Date()...ends, countsDown: true).monospacedDigit().frame(width: 52)
                    }
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.attributes.table).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.state.headline).font(.headline).lineLimit(1)
                }
            } compactLeading: {
                Image(systemName: context.state.symbol).foregroundStyle(.orange)
            } compactTrailing: {
                Text(context.state.short).lineLimit(1).frame(maxWidth: 64)
            } minimal: {
                Image(systemName: context.state.symbol).foregroundStyle(.orange)
            }
            .widgetURL(URL(string: context.attributes.link))
        }
    }
}

private struct LockScreenTable: View {
    let table: String
    let status: TableActivityStatus

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: status.symbol).font(.title).foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(status.headline).font(.headline)
                Text(table).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if let ends = status.ends, ends > Date() {
                Text(timerInterval: Date()...ends, countsDown: true).font(.title3).monospacedDigit().frame(width: 64)
            }
        }
        .padding()
    }
}

private extension TableActivityStatus {
    var symbol: String {
        switch phase {
        case .yourTurn: return "person.wave.2.fill"
        case .waiting: return "hourglass"
        case .dmTelling: return "book.fill"
        case .vote: return "hand.raised.fill"
        }
    }
}
