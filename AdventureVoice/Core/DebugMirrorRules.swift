import Foundation

/// Settings > Developer > "Send pictures to my PC (for debugging)": each picture the host phone paints, sent to
/// the PC helper (tools/pc-helper, POST /debug/picture) with the words and inputs that made it, so a picture
/// can be looked into on the PC without a story backup. Off by default. Never critical: the app doesn't wait
/// for it, and a failed send is dropped.
enum DebugMirrorRules {
    /// The UserDefaults switch.
    static let key = "debugMirrorPictures"
    /// Reference pictures go as JPEGs no bigger than this on their longer edge.
    static let referenceSide = 768
    /// The helper's paths.
    static let picturePath = "debug/picture"
    static let storyPath = "debug/story"

    /// What kind of picture a job paints, in the order the art queue decides it.
    static func jobKind(_ job: PendingArt) -> String {
        if job.world != nil { return "lore" }
        if job.key != nil {
            if job.fix != nil { return "fix" }
            if job.layer != nil { return "layer" }
            if job.draft == true { return "draft" }
            return "sheet"
        }
        return "scene"
    }

    /// The body sent for one picture. `prompt` holds the picture request's fields (nil when the picture was
    /// collected from the PC later and the request is gone), `sentText` the final words the painter got,
    /// `picture` the PNG and `references` the reference pictures as JPEGs, in order.
    static func payload(storyID: UUID, storyTitle: String, job: PendingArt, by: String, sentText: String?,
                        prompt: [String: JSON]?, picture: Data?, references: [Data], sent: Date = Date()) -> JSON {
        var o: [String: JSON] = [
            "story": .object(["id": .string(storyID.uuidString), "title": .string(storyTitle)]),
            "tag": .string(job.tag),
            "kind": .string(jobKind(job)),
            "by": .string(by),
            "sent": .string(ISO8601DateFormatter().string(from: sent)),
            "collected": .bool(prompt == nil),
            "references": .array(references.map { .string($0.base64EncodedString()) }),
        ]
        o["job"] = jobJSON(job)
        o["sentText"] = sentText.map(JSON.string) ?? .null
        o["prompt"] = prompt.map(JSON.object) ?? .null
        o["picture"] = picture.map { .string($0.base64EncodedString()) } ?? .null
        return .object(o)
    }

    /// Every field of the job, as it is stored with the story.
    static func jobJSON(_ job: PendingArt) -> JSON {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        guard let data = try? e.encode(job), let json = JSON.parse(data) else { return .null }
        return json
    }

    /// Name/look pairs as a list of objects.
    static func pairs(_ list: [(name: String, look: String)]) -> JSON {
        .array(list.map { .object(["name": .string($0.name), "look": .string($0.look)]) })
    }
}
