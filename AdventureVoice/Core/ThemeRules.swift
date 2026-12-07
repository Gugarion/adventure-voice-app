import Foundation

/// How the app looks: a theme is a name, eight colours for dark and eight for light, and a type style. Themes are
/// plain data so every app (iPhone now, Android and others later) draws the same ones from the same record. A few
/// come built in; players and hosts make their own from exact colours (ThemeStore keeps them). Themes only change
/// colour and font family, never sizes, spacing or button shapes, so the layout rules keep holding.
struct Theme: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var dark: ThemePalette
    var light: ThemePalette
    var type: ThemeType = .standard

    /// The colours for one appearance.
    func palette(dark isDark: Bool) -> ThemePalette { isDark ? dark : light }

    var builtIn: Bool { Theme.defaults.contains { $0.id == id } }

    static let maxNameLength = 40
}

/// What a colour is for. Every colour the app draws comes from one of these.
enum ThemeRole: String, Codable, CaseIterable, Identifiable {
    case background, card, text, quietText, accent, onAccent, alert, success
    var id: String { rawValue }

    var title: String {
        switch self {
        case .background: return "Background"
        case .card: return "Cards"
        case .text: return "Text"
        case .quietText: return "Quiet text"
        case .accent: return "Accent"
        case .onAccent: return "Text on accent"
        case .alert: return "Warnings"
        case .success: return "Done and ready"
        }
    }
}

/// The type families a theme can use. They are the phone's own families, so they grow with the player's text
/// size and need no bundled fonts: Storybook is a serif, Terminal a monospaced face.
enum ThemeType: String, Codable, CaseIterable, Identifiable {
    case standard, storybook, rounded, terminal
    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: return "Standard"
        case .storybook: return "Storybook"
        case .rounded: return "Rounded"
        case .terminal: return "Terminal"
        }
    }
}

/// Eight colours as hex ("#RRGGBB").
struct ThemePalette: Codable, Hashable {
    var background: String
    var card: String
    var text: String
    var quietText: String
    var accent: String
    var onAccent: String
    var alert: String
    var success: String

    subscript(role: ThemeRole) -> String {
        get {
            switch role {
            case .background: return background
            case .card: return card
            case .text: return text
            case .quietText: return quietText
            case .accent: return accent
            case .onAccent: return onAccent
            case .alert: return alert
            case .success: return success
            }
        }
        set {
            switch role {
            case .background: background = newValue
            case .card: card = newValue
            case .text: text = newValue
            case .quietText: quietText = newValue
            case .accent: accent = newValue
            case .onAccent: onAccent = newValue
            case .alert: alert = newValue
            case .success: success = newValue
            }
        }
    }

    /// The colour for a role, read safely (a bad hex reads as mid grey rather than failing).
    func rgb(_ role: ThemeRole) -> ThemeColor { ThemeColor(hex: self[role]) ?? ThemeColor(r: 0.5, g: 0.5, b: 0.5) }

    var isDark: Bool { rgb(.background).luminance < 0.18 }
}

/// One colour, each channel 0...1.
struct ThemeColor: Hashable {
    var r: Double, g: Double, b: Double

    init(r: Double, g: Double, b: Double) {
        self.r = min(1, max(0, r)); self.g = min(1, max(0, g)); self.b = min(1, max(0, b))
    }

    /// "#RRGGBB" or "RRGGBB"; nil for anything else.
    init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(r: Double((v >> 16) & 0xFF) / 255, g: Double((v >> 8) & 0xFF) / 255, b: Double(v & 0xFF) / 255)
    }

    var hex: String {
        func c(_ x: Double) -> Int { Int((x * 255).rounded()) }
        return String(format: "#%02X%02X%02X", c(r), c(g), c(b))
    }

    static let white = ThemeColor(r: 1, g: 1, b: 1)
    static let black = ThemeColor(r: 0, g: 0, b: 0)

    /// Relative luminance (WCAG 2).
    var luminance: Double {
        func lin(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }

    /// The WCAG contrast ratio of two colours, 1...21.
    func contrast(with o: ThemeColor) -> Double {
        let a = luminance, b = o.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// Part way towards another colour (0: this one, 1: the other).
    func mixed(with o: ThemeColor, _ t: Double) -> ThemeColor {
        ThemeColor(r: r + (o.r - r) * t, g: g + (o.g - g) * t, b: b + (o.b - b) * t)
    }

    // Hue, saturation and lightness, for nudging a colour lighter or darker while keeping its hue.
    var hsl: (h: Double, s: Double, l: Double) {
        let mx = max(r, g, b), mn = min(r, g, b), l = (mx + mn) / 2
        guard mx != mn else { return (0, 0, l) }
        let d = mx - mn
        let s = l > 0.5 ? d / (2 - mx - mn) : d / (mx + mn)
        var h: Double
        if mx == r { h = (g - b) / d + (g < b ? 6 : 0) } else if mx == g { h = (b - r) / d + 2 } else { h = (r - g) / d + 4 }
        h /= 6
        return (h, s, l)
    }

    init(h: Double, s: Double, l: Double) {
        guard s > 0 else { self.init(r: l, g: l, b: l); return }
        func f(_ p: Double, _ q: Double, _ t0: Double) -> Double {
            var t = t0
            if t < 0 { t += 1 }
            if t > 1 { t -= 1 }
            if t < 1.0 / 6 { return p + (q - p) * 6 * t }
            if t < 1.0 / 2 { return q }
            if t < 2.0 / 3 { return p + (q - p) * (2.0 / 3 - t) * 6 }
            return p
        }
        let q = l < 0.5 ? l * (1 + s) : l + s - l * s
        let p = 2 * l - q
        self.init(r: f(p, q, h + 1.0 / 3), g: f(p, q, h), b: f(p, q, h - 1.0 / 3))
    }

    /// The nearest colour of the same hue that reads against `background` at `ratio` or better: lighter on a
    /// dark background, darker on a light one. Itself when it already passes.
    func readable(on background: ThemeColor, ratio: Double = ThemeRules.minimumContrast) -> ThemeColor {
        if contrast(with: background) >= ratio { return self }
        let (h, s, l0) = hsl
        let up = background.luminance < 0.5        // go lighter on dark backgrounds
        var l = l0
        for _ in 0..<100 {
            l += up ? 0.01 : -0.01
            if l < 0 || l > 1 { break }
            let c = ThemeColor(h: h, s: s, l: l)
            if c.contrast(with: background) >= ratio { return c }
        }
        let plain = up ? ThemeColor.white : ThemeColor.black
        return plain.contrast(with: background) >= ratio ? plain : (up ? .black : .white)
    }
}

/// Checks and helpers for themes: contrast, the quick fill from two colours, and making the other appearance.
enum ThemeRules {
    /// WCAG AA for ordinary text. Every pair below is text or a control drawn on its background, so all use it.
    static let minimumContrast = 4.5

    /// The colour pairs that must read: (in front, behind).
    static let pairs: [(ThemeRole, ThemeRole)] = [
        (.text, .background), (.text, .card),
        (.quietText, .background), (.quietText, .card),
        (.accent, .background), (.accent, .card),
        (.onAccent, .accent),
        (.alert, .background), (.success, .background),
    ]

    /// A pair that is hard to read, with its ratio and a nearby colour that reads well.
    struct Problem: Hashable {
        var front: ThemeRole
        var back: ThemeRole
        var ratio: Double
        var suggestion: String
    }

    static func problems(_ p: ThemePalette) -> [Problem] {
        pairs.compactMap { front, back in
            let f = p.rgb(front), b = p.rgb(back)
            let ratio = f.contrast(with: b)
            guard ratio < minimumContrast else { return nil }
            return Problem(front: front, back: back, ratio: ratio, suggestion: suggestion(front, back, in: p).hex)
        }
    }

    /// A colour for `front` that reads on `back` and, where it sits on both background and cards, on both.
    private static func suggestion(_ front: ThemeRole, _ back: ThemeRole, in p: ThemePalette) -> ThemeColor {
        if front == .onAccent {
            let a = p.rgb(.accent)
            return ThemeColor.white.contrast(with: a) >= ThemeColor.black.contrast(with: a) ? .white : .black
        }
        var c = p.rgb(front).readable(on: p.rgb(back))
        if back == .background || back == .card, [.text, .quietText, .accent].contains(front) {
            let other = back == .background ? p.rgb(.card) : p.rgb(.background)
            c = c.readable(on: other)
        }
        return c
    }

    /// Every hard pair changed to its suggestion, in an order that settles (accent before the text on it).
    static func fixed(_ p: ThemePalette) -> ThemePalette {
        var out = p
        for _ in 0..<3 {
            let found = problems(out)
            if found.isEmpty { break }
            for role in [ThemeRole.text, .quietText, .accent, .alert, .success, .onAccent] {
                if let pr = problems(out).first(where: { $0.front == role }) { out[role] = pr.suggestion }
            }
        }
        return out
    }

    /// Quick mode: a whole palette from just an accent and a background. The other six colours are worked out to
    /// match, and every pair reads.
    static func fill(accent: String, background: String) -> ThemePalette {
        let bg = ThemeColor(hex: background) ?? .black
        let dark = bg.luminance < 0.18
        let card = dark ? bg.mixed(with: .white, 0.08) : (bg.luminance > 0.9 ? bg.mixed(with: .black, 0.05) : bg.mixed(with: .white, 0.45))
        let text = dark ? ThemeColor.white.mixed(with: bg, 0.08) : ThemeColor.black.mixed(with: bg, 0.12)
        let quiet = text.mixed(with: bg, 0.38)
        let a = ThemeColor(hex: accent) ?? (dark ? ThemeColor(r: 1, g: 0.6, b: 0.1) : ThemeColor(r: 0.7, g: 0.35, b: 0))
        let alert = dark ? ThemeColor(r: 1, g: 0.42, b: 0.37) : ThemeColor(r: 0.72, g: 0.11, b: 0.11)
        let success = dark ? ThemeColor(r: 0.36, g: 0.82, b: 0.54) : ThemeColor(r: 0.15, g: 0.45, b: 0.2)
        let p = ThemePalette(background: bg.hex, card: card.hex, text: text.hex, quietText: quiet.hex, accent: a.hex,
                             onAccent: "#FFFFFF", alert: alert.hex, success: success.hex)
        return fixed(p)
    }

    /// The other appearance worked out from one palette: a dark palette gives a light one with the same hue and
    /// accent family, and the other way round.
    static func otherAppearance(of p: ThemePalette) -> ThemePalette {
        let bg = p.rgb(.background)
        let (h, s, _) = bg.hsl
        let newBg = p.isDark ? ThemeColor(h: h, s: min(s, 0.35), l: 0.96) : ThemeColor(h: h, s: min(s, 0.5), l: 0.08)
        return fill(accent: p.accent, background: newBg.hex)
    }

    /// A theme name trimmed to its limit, never empty.
    static func cleanName(_ name: String) -> String {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? "My theme" : String(t.prefix(Theme.maxNameLength))
    }
}

extension Theme {
    /// The theme every phone starts on and falls back to: how the app has always looked.
    static let ember = Theme(
        id: "ember", name: "Ember",
        dark: ThemePalette(background: "#000000", card: "#1C1C1E", text: "#FFFFFF", quietText: "#A1A1A6",
                           accent: "#FF9F0A", onAccent: "#000000", alert: "#FF6961", success: "#30D158"),
        light: ThemePalette(background: "#F2F2F7", card: "#FFFFFF", text: "#000000", quietText: "#5E5E63",
                            accent: "#A84E00", onAccent: "#FFFFFF", alert: "#C41E1E", success: "#1E7A34"),
        type: .standard)

    /// The built-in themes, Ember first. Custom ones are made from any of these.
    static let defaults: [Theme] = [
        ember,
        Theme(id: "parchment", name: "Parchment",
              dark: ThemePalette(background: "#1E1812", card: "#2B231A", text: "#F3E9D6", quietText: "#BDAE94",
                                 accent: "#E07A5F", onAccent: "#1E1812", alert: "#FF7B6B", success: "#8FCB7A"),
              light: ThemePalette(background: "#F4ECDC", card: "#FBF6EC", text: "#2B2116", quietText: "#65553F",
                                  accent: "#8E2B1C", onAccent: "#FFFFFF", alert: "#A3201A", success: "#3D6B2A"),
              type: .storybook),
        Theme(id: "starlight", name: "Starlight",
              dark: ThemePalette(background: "#050B16", card: "#0E1A2C", text: "#E6F1FF", quietText: "#93A7C2",
                                 accent: "#4FD8EB", onAccent: "#04121A", alert: "#FF7A85", success: "#5EE3A1"),
              light: ThemePalette(background: "#EEF4FB", card: "#FFFFFF", text: "#0A1626", quietText: "#4A5A70",
                                  accent: "#006A7A", onAccent: "#FFFFFF", alert: "#B3202E", success: "#14713F"),
              type: .terminal),
        Theme(id: "abyss", name: "Abyss",
              dark: ThemePalette(background: "#0A0708", card: "#170F11", text: "#ECE3E3", quietText: "#A39495",
                                 accent: "#E5484D", onAccent: "#0A0708", alert: "#FF8A65", success: "#7BC67E"),
              light: ThemePalette(background: "#F1ECEC", card: "#FBF8F8", text: "#1A1112", quietText: "#5E4F51",
                                  accent: "#9B1C22", onAccent: "#FFFFFF", alert: "#9A3412", success: "#2F6B33"),
              type: .storybook),
        Theme(id: "tidewater", name: "Tidewater",
              dark: ThemePalette(background: "#06171C", card: "#0D252C", text: "#E4F2F0", quietText: "#93B1AE",
                                 accent: "#D9A441", onAccent: "#06171C", alert: "#FF7E6E", success: "#4FD1B0"),
              light: ThemePalette(background: "#EAF3F2", card: "#FFFFFF", text: "#0B2226", quietText: "#46605F",
                                  accent: "#006B6B", onAccent: "#FFFFFF", alert: "#B42318", success: "#1E6B47"),
              type: .standard),
        Theme(id: "neon-rain", name: "Neon Rain",
              dark: ThemePalette(background: "#0B0614", card: "#170E26", text: "#F1E9FF", quietText: "#A99BC2",
                                 accent: "#FF4FD8", onAccent: "#0B0614", alert: "#FF8C66", success: "#48E5C2"),
              light: ThemePalette(background: "#F3EEFA", card: "#FFFFFF", text: "#170E26", quietText: "#584B6E",
                                  accent: "#A3127F", onAccent: "#FFFFFF", alert: "#B42318", success: "#0F6E5A"),
              type: .terminal),
        Theme(id: "fable", name: "Fable",
              dark: ThemePalette(background: "#14122A", card: "#211E3D", text: "#FFF8E7", quietText: "#BDB6D6",
                                 accent: "#FFC93C", onAccent: "#14122A", alert: "#FF8A80", success: "#7EE08A"),
              light: ThemePalette(background: "#FFF8E7", card: "#FFFFFF", text: "#2A2140", quietText: "#615777",
                                  accent: "#7A4BD0", onAccent: "#FFFFFF", alert: "#B3261E", success: "#2E7D32"),
              type: .rounded),
        Theme(id: "sharp", name: "Sharp",
              dark: ThemePalette(background: "#000000", card: "#141414", text: "#FFFFFF", quietText: "#D0D0D0",
                                 accent: "#6CB4FF", onAccent: "#000000", alert: "#FF8080", success: "#5CFF8F"),
              light: ThemePalette(background: "#FFFFFF", card: "#F2F2F2", text: "#000000", quietText: "#333333",
                                  accent: "#0047B3", onAccent: "#FFFFFF", alert: "#A30000", success: "#006622"),
              type: .standard),
    ]
}
