import Foundation

/// Where a downloaded model's folder is saved. iOS can move the app's home folder when the app is updated, so a
/// full path saved by an earlier build may point nowhere and the model looks missing. Folders are saved
/// relative to the home folder instead, and a full path from an earlier build is moved over to this install.
enum ModelPaths {
    static func stored(_ path: String, home: String) -> String {
        let prefix = home.hasSuffix("/") ? home : home + "/"
        return path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : path
    }

    static func resolve(_ stored: String, home: String) -> String {
        let base = home.hasSuffix("/") ? home : home + "/"
        guard stored.hasPrefix("/") else { return base + stored }
        if let r = stored.range(of: #"/Application/[0-9A-Fa-f-]{36}/"#, options: .regularExpression) {
            return base + stored[r.upperBound...]
        }
        return stored
    }
}
