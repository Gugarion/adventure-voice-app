import Foundation

// The text tokenizer of the on-phone picture model (FLUX.2 klein 4B uses the Qwen3 tokenizer).
// Adapted from mlx-swift-image by Nordlate Oy (MIT license, see THIRD_PARTY_NOTICES.md).

/// Byte-level BPE for the Qwen tokenizer files that ship with the picture model: NFC, added-token splitting,
/// the Qwen split regex, byte-level mapping and BPE merges, then right truncation and padding to 512 tokens.
final class KleinTokenizer {
    static let maxLength = 512
    static let padTokenID: Int64 = 151_643      // <|endoftext|>

    private let vocab: [String: Int]
    private let mergeRanks: [String: Int]
    private let addedTokens: [(content: [UInt8], id: Int)]
    private let splitRegex: NSRegularExpression
    private static let byteToChar: [String] = bytesToUnicode()
    private var wordCache: [String: [Int]] = [:]

    init(folder: URL) throws {
        func bad(_ why: String) -> PhonePainterError { .damaged("the text tokenizer \(why)") }
        guard let root = try? JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("tokenizer.json"))) as? [String: Any],
              let model = root["model"] as? [String: Any], model["type"] as? String == "BPE",
              let vocab = model["vocab"] as? [String: Int], let mergesJSON = model["merges"] as? [Any],
              let added = root["added_tokens"] as? [[String: Any]],
              let pre = root["pre_tokenizer"] as? [String: Any], let parts = pre["pretokenizers"] as? [[String: Any]],
              let pattern = parts.compactMap({ ($0["pattern"] as? [String: String])?["Regex"] }).first
        else { throw bad("file is missing or not in the expected format") }
        var ranks: [String: Int] = [:]
        for (rank, entry) in mergesJSON.enumerated() {
            // Newer files store merges as ["a", "b"], older ones as "a b".
            if let pair = entry as? [String], pair.count == 2 { ranks[pair[0] + " " + pair[1]] = rank }
            else if let line = entry as? String { ranks[line] = rank }
        }
        guard !ranks.isEmpty else { throw bad("has no merges") }
        self.vocab = vocab
        self.mergeRanks = ranks
        self.addedTokens = added.compactMap { e in
            guard let content = e["content"] as? String, let id = e["id"] as? Int else { return nil }
            return (Array(content.utf8), id)
        }
        do { splitRegex = try NSRegularExpression(pattern: pattern) } catch { throw bad("split pattern doesn't compile") }
    }

    /// The Qwen3 chat template with the generation prompt and thinking turned off, as the model was trained.
    static func renderChat(_ prompt: String) -> String {
        "<|im_start|>user\n" + prompt + "<|im_end|>\n<|im_start|>assistant\n<think>\n\n</think>\n\n"
    }

    /// True when the whole prompt, in its chat template, is read: past `maxLength` the end is cut off.
    func fits(_ prompt: String) -> Bool {
        encode(Self.renderChat(prompt)).count <= Self.maxLength
    }

    /// Token ids and attention mask, both 512 long.
    func tokenize(_ prompt: String) -> (ids: [Int32], mask: [Int32]) {
        var ids = encode(Self.renderChat(prompt)).map(Int32.init)
        if ids.count > Self.maxLength { ids.removeSubrange(Self.maxLength...) }
        let valid = ids.count
        ids += [Int32](repeating: Int32(Self.padTokenID), count: Self.maxLength - valid)
        let mask = [Int32](repeating: 1, count: valid) + [Int32](repeating: 0, count: Self.maxLength - valid)
        return (ids, mask)
    }

    func encode(_ text: String) -> [Int] {
        var ids: [Int] = []
        let units = Array(text.utf8)
        var plainStart = 0, i = 0
        func flush(_ end: Int) {
            if end > plainStart { ids += encodePlain(String(decoding: units[plainStart..<end], as: UTF8.self)) }
        }
        while i < units.count {
            var best: (id: Int, length: Int)?
            if units[i] == UInt8(ascii: "<") {
                for t in addedTokens where t.content.count <= units.count - i && units[i..<(i + t.content.count)].elementsEqual(t.content) {
                    if best == nil || t.content.count > best!.length { best = (t.id, t.content.count) }
                }
            }
            if let best {
                flush(i)
                ids.append(best.id)
                i += best.length
                plainStart = i
            } else {
                i += 1
            }
        }
        flush(units.count)
        return ids
    }

    private func encodePlain(_ text: String) -> [Int] {
        let normalized = text.precomposedStringWithCanonicalMapping
        let ns = normalized as NSString
        var pieces: [String] = []
        var last = 0
        for m in splitRegex.matches(in: normalized, range: NSRange(location: 0, length: ns.length)) {
            if m.range.location > last { pieces.append(ns.substring(with: NSRange(location: last, length: m.range.location - last))) }
            if m.range.length > 0 { pieces.append(ns.substring(with: m.range)) }
            last = m.range.location + m.range.length
        }
        if last < ns.length { pieces.append(ns.substring(from: last)) }
        return pieces.flatMap { bpe($0.utf8.map { Self.byteToChar[Int($0)] }.joined()) }
    }

    private func bpe(_ word: String) -> [Int] {
        if let cached = wordCache[word] { return cached }
        var parts = word.unicodeScalars.map { String($0) }
        while parts.count > 1 {
            var bestRank = Int.max, bestIndex = -1
            for i in 0..<(parts.count - 1) {
                if let rank = mergeRanks[parts[i] + " " + parts[i + 1]], rank < bestRank { bestRank = rank; bestIndex = i }
            }
            if bestIndex < 0 { break }
            parts[bestIndex] += parts[bestIndex + 1]
            parts.remove(at: bestIndex + 1)
        }
        let ids = parts.compactMap { vocab[$0] }
        wordCache[word] = ids
        return ids
    }

    /// GPT-2's byte-to-character table: printable bytes map to themselves, the rest to U+0100 upward.
    private static func bytesToUnicode() -> [String] {
        let printable = Array(33...126) + Array(161...172) + Array(174...255)
        var table = [String](repeating: "", count: 256)
        for b in printable { table[b] = String(UnicodeScalar(UInt8(b))) }
        var extra = 0
        for b in 0..<256 where table[b].isEmpty {
            table[b] = String(UnicodeScalar(UInt32(256 + extra))!)
            extra += 1
        }
        return table
    }
}
