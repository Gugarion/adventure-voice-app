import Foundation

/// Heights and weights in the units a player reads and types them in. A height is saved in centimetres; a weight in the
/// unit it was typed in, so it always comes back as it went in. Words that are more than a number and its unit ("as
/// tall as a door") are never converted.
enum BodyUnits {
    /// The body traits that have units.
    static let keys: Set<String> = ["height", "weight"]
    private static let cmPerInch = 2.54, kgPerPound = 0.45359237
    private static let heights = 2.0...2000.0, weights = 0.1...100_000.0

    // MARK: Reading

    /// Centimetres, when the text is a height and nothing else.
    static func centimetres(_ text: String) -> Double? {
        let end = #"(?:\s+(?:tall|high))?\s*\.?$"#
        if let g = groups(#"^([\d.,]+)\s*(cm|centimet(?:er|re)s?|m|met(?:er|re)s?)"# + end, text), let n = number(g[1]) {
            return g[2]?.lowercased().hasPrefix("c") == true ? n : n * 100
        }
        if let g = groups(#"^(\d+)\s*(?:ft|feet|foot|['’′])\.?(?:\s*([\d.,]+)\s*(?:in|inch|inches|["”″])?\.?)?"# + end, text), let feet = number(g[1]) {
            return (feet * 12 + (g[2] == nil ? 0 : number(g[2]) ?? 0)) * cmPerInch
        }
        return nil
    }

    /// Kilograms, and whether it was said in pounds, when the text is a weight and nothing else.
    static func weight(_ text: String) -> (kg: Double, pounds: Bool)? {
        guard let g = groups(#"^([\d.,]+)\s*(kgs?|kilos?|kilograms?|lbs?|pounds?)\s*\.?$"#, text), let n = number(g[1]) else { return nil }
        let pounds = g[2].map { "lp".contains($0.lowercased().prefix(1)) } ?? false
        return (pounds ? n * kgPerPound : n, pounds)
    }

    /// A weight in the words it's saved with, or nil when it isn't one.
    static func checkedWeight(_ text: String) -> String? {
        guard let g = weight(text), weights.contains(g.kg) else { return nil }
        return g.pounds ? "\(plain(g.kg / kgPerPound)) lb" : "\(plain(g.kg)) kg"
    }

    // MARK: Showing and typing

    /// The value in the units asked for. `imperial`: feet and inches, or pounds.
    static func shown(_ key: String, _ value: String, imperial: Bool) -> String {
        guard let f = fields(key, value, imperial: imperial) else { return value }
        if key == "weight" { return f.first + (imperial ? " lb" : " kg") }
        return (imperial ? "\(f.first) ft \(f.second) in" : "\(f.first) cm") + " tall"
    }

    /// What the number fields hold for a value; nil when it isn't just a number and its unit. `second`: the inches.
    static func fields(_ key: String, _ value: String, imperial: Bool) -> (first: String, second: String)? {
        switch key {
        case "height":
            guard let cm = centimetres(value), heights.contains(cm) else { return nil }
            guard imperial else { return ("\(Int(cm.rounded()))", "") }
            let inches = Int((cm / cmPerInch).rounded())
            return ("\(inches / 12)", "\(inches % 12)")
        case "weight":
            guard let w = weight(value), weights.contains(w.kg) else { return nil }
            // In the unit it was typed in it's the same number; in the other one a whole number is near enough.
            let n = imperial ? w.kg / kgPerPound : w.kg
            return (w.pounds == imperial ? plain(n) : plain(n < 10 ? n : n.rounded()), "")
        default: return nil
        }
    }

    /// The value to save for what was typed, or nil while it isn't a height or a weight.
    static func typed(_ key: String, _ first: String, _ second: String = "", imperial: Bool) -> String? {
        let a = first.trimmingCharacters(in: .whitespaces), b = second.trimmingCharacters(in: .whitespaces)
        if key == "weight" { return checkedWeight(a + (imperial ? " lb" : " kg")) }
        var cm: Double?
        if !imperial {
            cm = number(a)
        } else if !(a.isEmpty && b.isEmpty), let feet = a.isEmpty ? 0 : number(a), let inches = b.isEmpty ? 0 : number(b),
                  a.isEmpty || inches < 12 {      // "0 ft 70 in" is typed as only inches
            cm = (feet * 12 + inches) * cmPerInch
        }
        guard let cm, heights.contains(cm) else { return nil }
        return "\(Int(cm.rounded())) cm tall"
    }

    // MARK: Numbers

    /// "82", "82.5", and "82,5" as much of the world types it. "1,200" is twelve hundred.
    private static func number(_ text: String?) -> Double? {
        guard var t = text, !t.isEmpty else { return nil }
        if t.range(of: #"^\d{1,3}(?:,\d{3})+(?:\.\d+)?$"#, options: .regularExpression) != nil { t = t.replacingOccurrences(of: ",", with: "") }
        guard t.range(of: #"^\d+(?:[.,]\d+)?$"#, options: .regularExpression) != nil else { return nil }
        return Double(t.replacingOccurrences(of: ",", with: "."))
    }

    /// At most one decimal, and none for a whole number.
    private static func plain(_ n: Double) -> String {
        let tenths = Int((n * 10).rounded())
        return tenths % 10 == 0 ? "\(tenths / 10)" : "\(tenths / 10).\(tenths % 10)"
    }

    private static func groups(_ pattern: String, _ text: String) -> [String?]? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: text).map { String(text[$0]) } }
    }
}
