import Foundation

public struct LRCLine: Sendable, Equatable {
    public let time: Double
    public let text: String
    public let normalized: String
    public let isBoundary: Bool
    public var estimatedEnd: Double

    public init(time: Double, text: String, normalized: String, isBoundary: Bool, estimatedEnd: Double) {
        self.time = time
        self.text = text
        self.normalized = normalized
        self.isBoundary = isBoundary
        self.estimatedEnd = estimatedEnd
    }
}

public enum LRCLIBChorusDetector {
    private static let creditPrefixes: [String] = [
        "作词", "作曲", "编曲", "制作人", "监制", "混音", "母带", "录音", "和声", "吉他", "贝斯", "鼓",
        "词：", "曲：", "词:", "曲:", "演唱：", "演唱:", "歌手：", "歌手:", "专辑：", "专辑:",
        "lyricist", "composer", "arranged by", "produced by", "written by", "music by",
        "mixed by", "mastered by", "vocal", "ti:", "ar:", "al:", "by:"
    ]

    public static func parseLRC(_ lrc: String, trackDuration: Double) -> [LRCLine] {
        guard let regex = try? NSRegularExpression(pattern: #"\[(\d{1,3}):(\d{2})(?:[\.:](\d{1,3}))?\]"#) else {
            return []
        }

        var rawEntries: [(time: Double, text: String)] = []
        for rawLine in lrc.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }

            let nsLine = line as NSString
            let matches = regex.matches(in: line, range: NSRange(location: 0, length: nsLine.length))
            if matches.isEmpty { continue }

            let lastMatchEnd = matches.last!.range.location + matches.last!.range.length
            let lyricText = nsLine.substring(from: lastMatchEnd).trimmingCharacters(in: .whitespacesAndNewlines)

            for match in matches {
                let minStr = nsLine.substring(with: match.range(at: 1))
                let secStr = nsLine.substring(with: match.range(at: 2))
                guard let mins = Double(minStr), let secs = Double(secStr) else { continue }
                var frac = 0.0
                if match.range(at: 3).location != NSNotFound {
                    let fracStr = nsLine.substring(with: match.range(at: 3))
                    if let fVal = Double(fracStr) {
                        let denom = pow(10.0, Double(fracStr.count))
                        frac = fVal / denom
                    }
                }
                let t = mins * 60.0 + secs + frac
                if trackDuration > 0 && t > trackDuration + 2.0 { continue }
                rawEntries.append((time: t, text: lyricText))
            }
        }

        rawEntries.sort { $0.time < $1.time }
        if rawEntries.isEmpty { return [] }

        var parsed: [LRCLine] = []
        parsed.reserveCapacity(rawEntries.count)

        for i in 0..<rawEntries.count {
            let entry = rawEntries[i]
            let nextTime: Double
            if i + 1 < rawEntries.count {
                nextTime = min(rawEntries[i + 1].time, entry.time + 10.0)
            } else {
                nextTime = trackDuration > entry.time
                    ? min(trackDuration, entry.time + 5.0)
                    : entry.time + 4.0
            }

            let isBoundary = entry.text.isEmpty
            let norm = isBoundary ? "" : TextNormalizer.normalize(entry.text)
            if !isBoundary && isCreditLine(entry.text, time: entry.time) {
                continue
            }

            parsed.append(LRCLine(
                time: entry.time,
                text: entry.text,
                normalized: norm,
                isBoundary: isBoundary,
                estimatedEnd: max(entry.time + 1.0, nextTime)
            ))
        }

        // Keep only non-boundary vocal lines, having already used boundary lines for exact estimatedEnd
        return parsed.filter { !$0.isBoundary && !$0.normalized.isEmpty }
    }

    public static func detectChorus(
        syncedLyrics: String,
        trackDuration: Double,
        maxChorusDuration: Double = 60.0
    ) -> ChorusWindow? {
        let lines = parseLRC(syncedLyrics, trackDuration: trackDuration)
        guard lines.count >= 6 else { return nil }

        let effectiveDuration = trackDuration > 0 ? trackDuration : (lines.last?.estimatedEnd ?? 200.0)
        let introCutoff = min(15.0, effectiveDuration * 0.10)

        // Filter indices starting after intro
        let vocalLines = lines.filter { $0.time >= introCutoff }
        guard vocalLines.count >= 6 else { return nil }

        let n = vocalLines.count
        var simMatrix = Array(repeating: Array(repeating: false, count: n), count: n)
        for i in 0..<n {
            for j in (i + 1)..<n {
                if linesMatch(vocalLines[i].normalized, vocalLines[j].normalized) {
                    simMatrix[i][j] = true
                }
            }
        }

        struct CandidateBlock {
            let startIdx: Int
            let endIdx: Int
            let matchedCount: Int
            let partnerStartIdx: Int
        }

        var rawBlocks: [CandidateBlock] = []
        var visited = Set<Int>()

        for i in 0..<max(0, n - 3) {
            for j in (i + 3)..<n {
                guard simMatrix[i][j] else { continue }
                // Require occurrences to be reasonably separated in time (not back-to-back echo lines)
                guard vocalLines[j].time - vocalLines[i].time >= 16.0 else { continue }
                // Skip if part of an existing diagonal run
                if i > 0 && j > 0 && simMatrix[i - 1][j - 1] { continue }

                let key = i * 10000 + j
                if visited.contains(key) { continue }

                var offset = 0
                var matched = 0
                var lastMatchedOffset = 0
                var consecutiveMisses = 0

                while (i + offset) < j && (j + offset) < n {
                    if simMatrix[i + offset][j + offset] {
                        matched += 1
                        lastMatchedOffset = offset
                        consecutiveMisses = 0
                        visited.insert((i + offset) * 10000 + (j + offset))
                    } else {
                        consecutiveMisses += 1
                        if consecutiveMisses > 1 { break }
                    }
                    offset += 1
                }

                let endIdx = i + lastMatchedOffset
                let span = vocalLines[endIdx].estimatedEnd - vocalLines[i].time
                if matched >= 3 || (matched >= 2 && span >= 14.0) {
                    rawBlocks.append(CandidateBlock(
                        startIdx: i,
                        endIdx: endIdx,
                        matchedCount: matched,
                        partnerStartIdx: j
                    ))
                }
            }
        }

        guard !rawBlocks.isEmpty else { return nil }

        // Count how many distinct later repeats each first-occurrence block has
        struct ScoredBlock {
            let start: Double
            let end: Double
            let score: Double
        }

        var best: ScoredBlock?

        for block in rawBlocks {
            let rangeA = block.startIdx...block.endIdx
            let repeatCount = rawBlocks.filter { other in
                let overlapStart = max(rangeA.lowerBound, other.startIdx)
                let overlapEnd = min(rangeA.upperBound, other.endIdx)
                guard overlapEnd >= overlapStart else { return false }
                let overlap = overlapEnd - overlapStart + 1
                return Double(overlap) / Double(rangeA.count) >= 0.55
            }.count + 1

            let refined = refineBlockRange(
                lines: vocalLines,
                startIdx: block.startIdx,
                endIdx: block.endIdx,
                maxDuration: maxChorusDuration
            )

            let startTime = vocalLines[refined.startIdx].time
            let endTime = min(vocalLines[refined.endIdx].estimatedEnd, effectiveDuration - 0.5)
            let span = endTime - startTime
            guard span >= 12.0, span <= effectiveDuration * 0.65 else { continue }

            let slice = vocalLines[refined.startIdx...refined.endIdx]
            let uniqueCount = Set(slice.map(\.normalized)).count
            let diversity = Double(uniqueCount) / Double(max(1, slice.count))

            var score = Double(min(slice.count, 12)) * 1.4
            score += Double(min(repeatCount, 4)) * 3.2
            score *= (0.45 + 0.55 * diversity)

            if span >= 22.0 && span <= 58.0 {
                score += 5.0
            } else if span >= 16.0 && span < 22.0 {
                score += 2.5
            }

            let startRatio = startTime / effectiveDuration
            if startRatio >= 0.16 && startRatio <= 0.56 {
                score += 4.5
            } else if startRatio > 0.56 && startRatio <= 0.72 {
                score += 1.5
            } else if startRatio > 0.72 {
                score -= 2.0
            }

            if best == nil || score > best!.score {
                best = ScoredBlock(start: startTime, end: endTime, score: score)
            }
        }

        guard let winner = best else { return nil }
        return ChorusWindow(
            start: round(winner.start * 100) / 100,
            end: round(winner.end * 100) / 100,
            source: .lrclib
        )
    }

    /// If a repeated block bundles Pre-Chorus + Chorus (> maxDuration, e.g. 85s in Jay Chou's 晴天),
    /// split at the clearest vocal pause (>= 4.5s) to isolate the core chorus climax.
    private static func refineBlockRange(
        lines: [LRCLine],
        startIdx: Int,
        endIdx: Int,
        maxDuration: Double
    ) -> (startIdx: Int, endIdx: Int) {
        let fullSpan = lines[endIdx].estimatedEnd - lines[startIdx].time
        guard fullSpan > maxDuration else {
            return (startIdx, endIdx)
        }

        var bestSplitIdx: Int?
        var largestGap = 0.0

        if endIdx - startIdx >= 4 {
            for k in (startIdx + 1)..<(endIdx - 1) {
                let gap = lines[k + 1].time - lines[k].time
                let tailSpan = lines[endIdx].estimatedEnd - lines[k + 1].time
                let tailCount = endIdx - (k + 1) + 1
                if gap >= 4.5 && tailSpan >= 22.0 && tailSpan <= maxDuration + 4.0 && tailCount >= 3 {
                    if gap > largestGap {
                        largestGap = gap
                        bestSplitIdx = k + 1
                    }
                }
            }
        }

        if let split = bestSplitIdx {
            return (split, endIdx)
        }

        // Otherwise trim cleanly at the last lyric line boundary within maxDuration
        var trimmedEnd = endIdx
        while trimmedEnd > startIdx + 2 && (lines[trimmedEnd].estimatedEnd - lines[startIdx].time) > maxDuration {
            trimmedEnd -= 1
        }
        return (startIdx, trimmedEnd)
    }

    private static func linesMatch(_ a: String, _ b: String) -> Bool {
        guard a.count >= 4, b.count >= 4 else { return false }
        if a == b { return true }
        return TextNormalizer.diceSimilarity(a, b) >= 0.72
    }

    private static func isCreditLine(_ text: String, time: Double) -> Bool {
        let lower = TextNormalizer.toSimplifiedChinese(text).lowercased().trimmingCharacters(in: .whitespaces)
        for prefix in creditPrefixes {
            if lower.hasPrefix(prefix) || (time < 25.0 && lower.contains(prefix)) {
                return true
            }
        }
        // Filter lines like "晴天 - 周杰伦" at the very start
        if time < 12.0 && (lower.contains(" - ") || lower.contains("—")) && lower.count < 40 {
            return true
        }
        return false
    }
}
