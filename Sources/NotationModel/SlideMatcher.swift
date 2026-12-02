import Foundation

/// Where a ProPresenter slide lands in a song: one verse, one or more consecutive lines.
public struct LinePosition: Equatable, Sendable, CustomStringConvertible {
    public var verse: Int
    public var lines: ClosedRange<Int>
    public init(verse: Int, lines: ClosedRange<Int>) { self.verse = verse; self.lines = lines }
    public var description: String { "v\(verse) L\(lines.lowerBound + 1)" + (lines.count > 1 ? "–\(lines.upperBound + 1)" : "") }
}

public struct SlideMatch: Equatable, Sendable {
    public var position: LinePosition
    /// 0...1 word-sequence similarity between the slide text and the matched lyric lines.
    public var score: Double
}

/// Maps slide text to the verse/lines of a song by comparing word sequences.
/// Slide text and notation lyrics come from different sources, so matching is fuzzy:
/// punctuation, case, hyphenation and small wording differences are tolerated.
public struct SlideMatcher {
    /// Lyric words per verse per line.
    let table: [Int: [[String]]]
    public let lineCount: Int
    public let verses: [Int]
    public var maxLinesPerSlide = 4
    public var threshold = 0.55

    public init(score: MEIScore) {
        let lc = score.lines.count
        var t: [Int: [[String]]] = [:]
        let vs = score.verseNumbers.isEmpty ? [1] : score.verseNumbers
        for v in vs { t[v] = (0..<lc).map { Self.words(score.lyricText(verse: v, line: $0)) } }
        table = t; lineCount = lc; verses = vs
    }

    init(table: [Int: [[String]]]) {
        self.table = table
        verses = table.keys.sorted()
        lineCount = table.values.first?.count ?? 0
    }

    public static func words(_ s: String) -> [String] {
        let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .init(identifier: "en"))
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "-", with: "")   // "Beth-le-hem" and "Bethlehem" compare equal
            .replacingOccurrences(of: "'", with: "")
        return folded.lowercased().components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
    }

    /// Best match for the slide, preferring positions just after `previous` when scores tie
    /// (refrain lines are identical in every verse).
    public func match(slideText: String, previous: LinePosition? = nil) -> SlideMatch? {
        let target = Self.words(slideText)
        guard !target.isEmpty, lineCount > 0 else { return nil }
        var best: (SlideMatch, Double)?
        for v in verses {
            guard let lines = table[v] else { continue }
            for start in 0..<lineCount {
                var acc: [String] = []
                for count in 1...min(maxLinesPerSlide, lineCount - start) {
                    acc += lines[start + count - 1]
                    if acc.count > target.count * 2 + 4 { break }
                    let s = Self.similarity(acc, target)
                    let pos = LinePosition(verse: v, lines: start...(start + count - 1))
                    let rank = s + Self.continuityBonus(pos, after: previous)
                    if best == nil || rank > best!.1 { best = (SlideMatch(position: pos, score: s), rank) }
                }
            }
        }
        guard let b = best, b.0.score >= threshold else { return nil }
        return b.0
    }

    /// Small bonus that only decides between near-equal scores.
    static func continuityBonus(_ p: LinePosition, after prev: LinePosition?) -> Double {
        guard let prev else { return p.verse == 1 ? 0.001 : 0 }
        if p.verse == prev.verse && p.lines.lowerBound == prev.lines.upperBound + 1 { return 0.02 }
        if p.verse == prev.verse + 1 && p.lines.lowerBound == 0 { return 0.015 }
        if p.verse == prev.verse { return 0.01 }
        return 0
    }

    /// Dice coefficient on the longest common subsequence of words.
    static func similarity(_ a: [String], _ b: [String]) -> Double {
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        var prev = [Int](repeating: 0, count: b.count + 1), cur = prev
        for i in 1...a.count {
            for j in 1...b.count {
                cur[j] = a[i - 1] == b[j - 1] ? prev[j - 1] + 1 : max(prev[j], cur[j - 1])
            }
            swap(&prev, &cur)
        }
        return 2 * Double(prev[b.count]) / Double(a.count + b.count)
    }
}

/// Picks the song for a ProPresenter presentation name.
public enum SongResolver {
    public static func song(forPresentation name: String, in songs: [SongInfo]) -> SongInfo? {
        let target = Library.slug(name)
        guard !target.isEmpty else { return nil }
        var best: (SongInfo, Double)?
        for s in songs {
            for candidate in [s.title] + s.aliases {
                let c = Library.slug(candidate)
                let score: Double
                if c == target { score = 1 }
                else if target.contains(c) || c.contains(target) { score = 0.9 }
                else { score = SlideMatcher.similarity(c.split(separator: "-").map(String.init), target.split(separator: "-").map(String.init)) }
                if best == nil || score > best!.1 { best = (s, score) }
            }
        }
        return (best?.1 ?? 0) >= 0.6 ? best?.0 : nil
    }
}
