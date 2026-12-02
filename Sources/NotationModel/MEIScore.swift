import Foundation

/// An MEI document with the operations the companion needs: finding display lines (systems),
/// reading lyrics per verse and line, and the small set of note edits allowed on the day.
///
/// MEI is the app's canonical format: Verovio reads and writes it natively and keeps each element's
/// `xml:id` in the SVG it draws, so a click on a rendered note maps straight back to the note here.
public final class MEIScore {
    public let document: XMLDocument

    public init(xml: String) throws {
        document = try XMLDocument(xmlString: xml, options: [.nodePreserveWhitespace])
    }

    public init(contentsOf url: URL) throws {
        document = try XMLDocument(contentsOf: url, options: [.nodePreserveWhitespace])
    }

    public var xmlString: String { document.xmlString(options: [.nodePrettyPrint]) }

    public func copy() -> MEIScore {
        // XMLDocument copies are deep.
        try! MEIScore(xml: document.xmlString)
    }

    // MARK: - Element helpers

    static func children(_ e: XMLElement, named name: String? = nil) -> [XMLElement] {
        (e.children ?? []).compactMap { $0 as? XMLElement }.filter { name == nil || $0.localName == name }
    }

    static func descendants(_ e: XMLElement, named name: String) -> [XMLElement] {
        var out: [XMLElement] = []
        func walk(_ x: XMLElement) {
            for c in children(x) {
                if c.localName == name { out.append(c) }
                walk(c)
            }
        }
        walk(e)
        return out
    }

    static func xmlID(_ e: XMLElement) -> String? {
        e.attribute(forName: "xml:id")?.stringValue ?? e.attribute(forLocalName: "id", uri: "http://www.w3.org/XML/1998/namespace")?.stringValue
    }

    static func attr(_ e: XMLElement, _ name: String) -> String? { e.attribute(forName: name)?.stringValue }

    static func setAttr(_ e: XMLElement, _ name: String, _ value: String?) {
        if let value {
            if let a = e.attribute(forName: name) { a.stringValue = value }
            else { e.addAttribute(XMLNode.attribute(withName: name, stringValue: value) as! XMLNode) }
        } else {
            e.removeAttribute(forName: name)
        }
    }

    var root: XMLElement { document.rootElement()! }

    public func element(withID id: String) -> XMLElement? {
        var found: XMLElement?
        func walk(_ x: XMLElement) {
            if found != nil { return }
            if Self.xmlID(x) == id { found = x; return }
            for c in Self.children(x) { walk(c) }
        }
        walk(root)
        return found
    }

    // MARK: - Lines (systems)

    /// Measures in display order, grouped into lines at each `<sb/>` / `<pb/>`.
    public var lines: [[XMLElement]] {
        var result: [[XMLElement]] = [[]]
        func walk(_ x: XMLElement) {
            for c in Self.children(x) {
                switch c.localName {
                case "measure": result[result.count - 1].append(c)
                case "sb", "pb": if !result[result.count - 1].isEmpty { result.append([]) }
                case "section", "ending", "expansion": walk(c)
                default:
                    // mdiv / score / body wrappers
                    if ["music", "body", "mdiv", "score"].contains(c.localName ?? "") { walk(c) }
                }
            }
        }
        walk(root)
        return result.filter { !$0.isEmpty }
    }

    /// 1-based measure index range (position in document order) for a line, as Verovio's `select` expects.
    public func measureRange(line: Int) -> ClosedRange<Int>? {
        let ls = lines
        guard line >= 0, line < ls.count else { return nil }
        let before = ls[..<line].reduce(0) { $0 + $1.count }
        return (before + 1)...(before + ls[line].count)
    }

    // MARK: - Lyrics

    /// Verse numbers present, ascending.
    public var verseNumbers: [Int] {
        let ns = Self.descendants(root, named: "verse").compactMap { Self.attr($0, "n").flatMap(Int.init) ?? 1 }
        return Array(Set(ns)).sorted()
    }

    /// Syllables of one verse in one line, in reading order, with their word positions.
    public func syllables(verse: Int, line: Int) -> [(text: String, wordpos: String?)] {
        let ls = lines
        guard line >= 0, line < ls.count else { return [] }
        var out: [(String, String?)] = []
        for measure in ls[line] {
            // Pick the staff carrying most syllables of this verse (usually the top staff).
            var best: [(String, String?)] = []
            for staff in Self.children(measure, named: "staff") {
                var syls: [(String, String?)] = []
                for v in Self.descendants(staff, named: "verse") where (Self.attr(v, "n").flatMap(Int.init) ?? 1) == verse {
                    for syl in Self.descendants(v, named: "syl") {
                        syls.append((syl.stringValue ?? "", Self.attr(syl, "wordpos")))
                    }
                }
                if syls.count > best.count { best = syls }
            }
            out += best
        }
        return out
    }

    /// Plain text of a verse's line, words joined from syllables ("Si-lent night" -> "Silent night").
    /// Falls back to verse 1 for refrain lines that carry a single shared lyric.
    public func lyricText(verse: Int, line: Int) -> String {
        var syls = syllables(verse: verse, line: line)
        if syls.isEmpty, verse != 1 { syls = syllables(verse: 1, line: line) }
        var text = ""
        for (s, pos) in syls {
            text += s.trimmingCharacters(in: .whitespaces)
            if pos == "i" || pos == "m" { continue }
            text += " "
        }
        return text.trimmingCharacters(in: .whitespaces)
    }

    /// Whether a line has its own lyrics for the verse (false for shared refrain lines).
    public func hasOwnLyrics(verse: Int, line: Int) -> Bool { !syllables(verse: verse, line: line).isEmpty }

    /// A copy containing only one verse's lyrics, renumbered as verse 1, so the renderer
    /// draws a single lyric line. Refrain lines without that verse keep verse 1's text.
    public func singleVerse(_ verse: Int) -> MEIScore {
        let c = copy()
        for (lineIndex, measures) in c.lines.enumerated() {
            let own = c.hasOwnLyrics(verse: verse, line: lineIndex)
            let keep = own ? verse : 1
            for m in measures {
                for v in Self.descendants(m, named: "verse") {
                    let n = Self.attr(v, "n").flatMap(Int.init) ?? 1
                    if n == keep { Self.setAttr(v, "n", "1") }
                    else { (v.parent as? XMLElement)?.removeChild(at: v.index) }
                }
            }
        }
        return c
    }

    /// Removes harmony (chord symbols) and the like that don't belong on a congregation screen.
    public func strippingForDisplay() -> MEIScore {
        let c = copy()
        for name in ["harm", "fb", "fing"] {
            for e in Self.descendants(c.root, named: name) { (e.parent as? XMLElement)?.removeChild(at: e.index) }
        }
        c.placeSlursByVoice()
        return c
    }

    /// Hymnal placement: slurs in a staff's first layer (melody, tenor, or a single chordal voice) curve above,
    /// slurs in later layers (alto, bass) curve below. Verovio otherwise follows the stems, which puts a melody
    /// slur under the chord, between the noteheads and the lyrics. An explicit `curvedir` is kept.
    func placeSlursByVoice() {
        var layerOf: [String: Int] = [:]
        var chords: Set<String> = []
        for layer in Self.descendants(root, named: "layer") {
            let n = Int(Self.attr(layer, "n") ?? "1") ?? 1
            for name in ["note", "chord", "rest"] {
                for e in Self.descendants(layer, named: name) {
                    guard let id = Self.xmlID(e) else { continue }
                    layerOf[id] = n
                    if name == "chord", Self.children(e, named: "note").count > 1 { chords.insert(id) }
                }
            }
        }
        func dir(_ d: String) -> XMLNode { XMLNode.attribute(withName: "curvedir", stringValue: d) as! XMLNode }
        for slur in Self.descendants(root, named: "slur") where Self.attr(slur, "curvedir") == nil {
            guard let start = Self.attr(slur, "startid")?.trimmingCharacters(in: CharacterSet(charactersIn: "#")),
                  let n = layerOf[start] else { continue }
            slur.addAttribute(dir(n == 1 ? "above" : "below"))
            // A chord carrying two voices (melody + alto, tenor + bass) gets a slur for each, as hymnals print it.
            if n == 1, chords.contains(start), let parent = slur.parent as? XMLElement,
               let twin = slur.copy() as? XMLElement {
                twin.removeAttribute(forName: "curvedir"); twin.addAttribute(dir("below"))
                if let id = Self.xmlID(slur) {
                    twin.removeAttribute(forName: "xml:id")
                    twin.addAttribute(XMLNode.attribute(withName: "xml:id", stringValue: id + "-below") as! XMLNode)
                }
                parent.insertChild(twin, at: slur.index + 1)
            }
        }
    }
}
