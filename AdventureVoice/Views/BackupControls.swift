import SwiftUI
import UniformTypeIdentifiers

/// "Back up all stories" and "Import a story backup", in Settings > Stories and backups.
struct BackupControls: View {
    var canBackUp = true
    var onRestore: () -> Void = {}
    @State private var message: String?
    @Environment(\.windows) private var windows

    var body: some View {
        Button("Back up all stories", systemImage: "externaldrive") {
            do {
                windows.exportFile(BackupDocument(data: try StoryBackup.export()), name: StoryBackup.filename(for: nil)) { result in
                    if case .failure(let e) = result { message = "Couldn't save the backup: \(e.localizedDescription)" }
                    else { message = "Backup saved." }
                }
            } catch {
                message = error.localizedDescription
            }
        }
        .disabled(!canBackUp)
        Button("Import a story backup", systemImage: "arrow.down.doc") {
            windows.importFile([.json]) { url in
                let ok = url.startAccessingSecurityScopedResource()
                defer { if ok { url.stopAccessingSecurityScopedResource() } }
                do {
                    message = try StoryBackup.restore(try Data(contentsOf: url)).summary
                } catch {
                    message = error.localizedDescription
                }
                onRestore()
            }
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
