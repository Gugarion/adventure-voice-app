import SwiftUI
import UniformTypeIdentifiers

/// "Back up all stories" and "Import a story backup", the same in the Library and in Settings.
struct BackupControls: View {
    var canBackUp = true
    var onRestore: () -> Void = {}
    @State private var exportDoc: BackupDocument?
    @State private var exportName = ""
    @State private var importing = false
    @State private var message: String?

    var body: some View {
        Button("Back up all stories", systemImage: "externaldrive") {
            do {
                exportName = StoryBackup.filename(for: nil)
                exportDoc = BackupDocument(data: try StoryBackup.export())
            } catch {
                message = error.localizedDescription
            }
        }
        .disabled(!canBackUp)
        .fileExporter(isPresented: Binding(get: { exportDoc != nil }, set: { if !$0 { exportDoc = nil } }),
                      document: exportDoc, contentType: .json, defaultFilename: exportName) { result in
            if case .failure(let e) = result { message = "Couldn't save the backup: \(e.localizedDescription)" }
            else { message = "Backup saved." }
        }
        Button("Import a story backup", systemImage: "arrow.down.doc") { importing = true }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                guard case .success(let url) = result else { return }
                let ok = url.startAccessingSecurityScopedResource()
                defer { if ok { url.stopAccessingSecurityScopedResource() } }
                do {
                    message = try StoryBackup.restore(try Data(contentsOf: url)).summary
                } catch {
                    message = error.localizedDescription
                }
                onRestore()
            }
        if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
    }
}

extension StoryBackup.ImportResult {
    var summary: String {
        var parts = ["Restored \(stories) \(stories == 1 ? "story" : "stories")"]
        if universes > 0 { parts.append("\(universes) \(universes == 1 ? "universe" : "universes")") }
        if voices > 0 { parts.append("\(voices) \(voices == 1 ? "voice" : "voices")") }
        return parts.joined(separator: " and ") + "."
            + (skipped > 0 ? " \(skipped) already on this phone were left as they are." : "")
    }
}
