import Foundation

public enum TextNormalizer {
    private static let traditionalToSimplified = StringTransform(rawValue: "Hant-Hans")

    private static let versionKeywords: [(tag: String, patterns: [String])] = [
        ("live", ["live", "现场", "演唱会", "concert", "tour", "unplugged", "session"]),
        ("remix", ["remix", "mix", "dj", "mashup", "edit", "club", "bootleg"]),
        ("instrumental", ["instrumental", "karaoke", "伴奏", "纯音乐", "off vocal", "inst.", "inst)"]),
        ("cover", ["cover", "翻唱", "原唱", "翻自"]),
        ("acoustic", ["acoustic", "木吉他", "不插电", "piano ver", "钢琴版"]),
        ("speed", ["sped up", "slowed", "nightcore", "0.8x", "加速版", "降调"]),
        ("mv", ["mv版", "mv ver", "music video"])
    ]

    public static func toSimplifiedChinese(_ input: String) -> String {
        input.applyingTransform(traditionalToSimplified, reverse: false) ?? input
    }

    /// Removes trailing noise such as "(feat. ...)", "[Remastered]", "- Single" while keeping base song name.
    public static func cleanBaseTitle(_ title: String) -> String {
        var s = toSimplifiedChinese(title)
        let patterns = [
            #"\s*[\(\[（【](?:feat\.?|ft\.?|featuring|remaster(?:ed)?(?:\s*\d{4})?|explicit|clean|single|deluxe|bonus track|official\s+.*|original\s+.*)[\)\]）】]"#,
            #"\s*-\s*(?:single|remaster(?:ed)?(?:\s*\d{4})?|radio edit|album version|explicit)$"#
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let range = NSRange(s.startIndex..., in: s)
                s = regex.stringByReplacingMatches(in: s, options: [], range: range, withTemplate: "")
            }
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Lowercase, Traditional->Simplified, strip whitespace and punctuation for robust comparison.
    public static func normalize(_ input: String) -> String {
        let simplified = toSimplifiedChinese(input)
            .folding(options: [.diacriticInsensitive, .widthInsensitive, .caseInsensitive], locale: .current)
        var scalars = String.UnicodeScalarView()
        for scalar in simplified.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                scalars.append(scalar)
            }
        }
        return String(scalars)
    }

    public static func canonicalTrackKey(name: String, artist: String, duration: Double) -> String {
        let normArtist = normalize(artist)
        let normTitle = normalize(cleanBaseTitle(name))
        // Bucket duration to nearest 2 seconds to tolerate tiny metadata differences across sources
        let durBucket = Int((max(0, duration) / 2.0).rounded()) * 2
        return "\(normArtist)|\(normTitle)|\(durBucket)"
    }

    public static func neighborTrackKeys(name: String, artist: String, duration: Double) -> [String] {
        let normArtist = normalize(artist)
        let normTitle = normalize(cleanBaseTitle(name))
        let durBucket = Int((max(0, duration) / 2.0).rounded()) * 2
        return [
            "\(normArtist)|\(normTitle)|\(max(0, durBucket - 2))",
            "\(normArtist)|\(normTitle)|\(durBucket + 2)"
        ]
    }

    public static func splitArtists(_ artistString: String) -> [String] {
        var s = toSimplifiedChinese(artistString)
        let separators = [" feat. ", " feat ", " ft. ", " ft ", " featuring ", " & ", "、", "，", ",", "/", " / ", " x ", " × ", " and "]
        for sep in separators {
            s = s.replacingOccurrences(of: sep, with: "|", options: .caseInsensitive)
        }
        return s
            .split(separator: "|")
            .map { normalize(String($0)) }
            .filter { !$0.isEmpty }
    }

    public static func detectVersionTags(_ text: String) -> Set<String> {
        let lower = toSimplifiedChinese(text).lowercased()
        var tags = Set<String>()
        for entry in versionKeywords {
            for pat in entry.patterns {
                if pat.allSatisfy({ $0.isASCII && $0.isLetter }) {
                    // Word boundary check for pure ASCII words (avoid matching "deliver" as "live")
                    let regexPat = "(?:^|[^a-z])" + NSRegularExpression.escapedPattern(for: pat) + "(?:$|[^a-z])"
                    if lower.range(of: regexPat, options: .regularExpression) != nil {
                        tags.insert(entry.tag)
                        break
                    }
                } else if lower.contains(pat) {
                    tags.insert(entry.tag)
                    break
                }
            }
        }
        return tags
    }

    /// Character bigram Dice similarity in [0, 1]. Works well across CJK and Latin scripts.
    public static func diceSimilarity(_ a: String, _ b: String) -> Double {
        if a.isEmpty && b.isEmpty { return 1.0 }
        if a.isEmpty || b.isEmpty { return 0.0 }
        if a == b { return 1.0 }

        let charsA = Array(a)
        let charsB = Array(b)
        if charsA.count < 2 || charsB.count < 2 {
            return a == b ? 1.0 : 0.0
        }

        var countsA: [String: Int] = [:]
        for i in 0..<(charsA.count - 1) {
            let gram = String([charsA[i], charsA[i + 1]])
            countsA[gram, default: 0] += 1
        }

        var intersection = 0
        for i in 0..<(charsB.count - 1) {
            let gram = String([charsB[i], charsB[i + 1]])
            if let remaining = countsA[gram], remaining > 0 {
                intersection += 1
                countsA[gram] = remaining - 1
            }
        }

        return Double(2 * intersection) / Double((charsA.count - 1) + (charsB.count - 1))
    }

    /// Strict artist verification so covers like "晴天 (原唱 周杰伦) - RyaVocal" are rejected.
    public static func artistsMatch(
        trackArtist: String,
        candidateArtists: [String],
        candidateTitle: String
    ) -> Bool {
        let targetTokens = splitArtists(trackArtist)
        let candTokens = candidateArtists.flatMap { splitArtists($0) }
        guard !targetTokens.isEmpty, !candTokens.isEmpty else { return false }

        // If candidate title explicitly credits "原唱" / "翻唱" / "cover" and artist isn't exact, reject
        let lowerTitle = toSimplifiedChinese(candidateTitle).lowercased()
        let looksLikeCoverTitle = lowerTitle.contains("原唱") || lowerTitle.contains("翻唱") || lowerTitle.contains("翻自")

        var matched = false
        for t in targetTokens {
            for c in candTokens {
                if t == c {
                    matched = true
                    break
                }
                // Allow containment only for multi-character tokens (e.g. "周杰伦jaychou" vs "周杰伦")
                if min(t.count, c.count) >= 2 && (t.contains(c) || c.contains(t)) {
                    matched = true
                    break
                }
                if min(t.count, c.count) >= 4 && diceSimilarity(t, c) >= 0.78 {
                    matched = true
                    break
                }
            }
            if matched { break }
        }

        if looksLikeCoverTitle && !matched {
            return false
        }
        return matched
    }

    public static func titleSimilarity(trackTitle: String, candidateTitle: String) -> Double {
        let a = normalize(cleanBaseTitle(trackTitle))
        let b = normalize(cleanBaseTitle(candidateTitle))
        if a.isEmpty || b.isEmpty { return 0.0 }
        if a == b { return 1.0 }
        // Handle slight parenthetical suffix differences (e.g. "十年" vs "十年 (国语版)")
        let rawSim = diceSimilarity(a, b)
        let strippedCand = normalize(stripAllParentheses(toSimplifiedChinese(candidateTitle)))
        let strippedTarget = normalize(stripAllParentheses(toSimplifiedChinese(trackTitle)))
        if !strippedCand.isEmpty && strippedCand == strippedTarget {
            return 0.95
        }
        return max(rawSim, diceSimilarity(strippedTarget, strippedCand) * 0.92)
    }

    public static func stripAllParentheses(_ input: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"\s*[\(\[（【][^\)\]）】]*[\)\]）】]"#) else {
            return input
        }
        let range = NSRange(input.startIndex..., in: input)
        return regex.stringByReplacingMatches(in: input, options: [], range: range, withTemplate: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
