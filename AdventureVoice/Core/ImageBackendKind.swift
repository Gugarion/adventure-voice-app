import Foundation

/// Which picture engine Settings picked. Only the choice lives here; the engines themselves are on the phone.
enum ImageBackendKind: String, CaseIterable, Identifiable {
    case phone, apple, web, comfyUI = "pc", off
    var id: String { rawValue }
    var label: String {
        switch self {
        case .phone: "On this iPhone"
        case .apple: "Apple Image Playground"
        case .web: "Free web service (pollinations.ai)"
        case .comfyUI: "My PC"
        case .off: "Off"
        }
    }
    /// Apple only allows its generator through its own on-screen sheet, so it can't run unattended.
    var isAutomatic: Bool { self == .phone || self == .web || self == .comfyUI }
}
