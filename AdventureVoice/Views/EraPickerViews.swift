import SwiftUI

/// The choice of when a new story takes place, in a universe with two or more eras (Core/UniverseEras.swift). Shows
/// only each era's title and summary: what else is different by then stays a surprise.
struct EraPicker: View {
    let eras: [UniverseEra]
    @Binding var choice: String

    var body: some View {
        Section {
            Picker("Era", selection: $choice) {
                ForEach(eras) { era in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(era.title)
                        if !era.summary.isEmpty {
                            Text(era.summary).font(.caption).foregroundStyle(.theme(.quietText))
                        }
                    }
                    .tag(era.id)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } header: {
            Text("When it takes place")
        } footer: {
            Text("The world, its people and their looks are as they were then. A story stays in its era.")
        }
    }
}
