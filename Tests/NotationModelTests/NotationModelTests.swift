import XCTest
@testable import NotationModel

/// Two lines (system break after measure 1), two verses, one chord, one single note.
let fixture = """
<?xml version="1.0" encoding="UTF-8"?>
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.1"><music><body><mdiv><score>
<scoreDef><staffGrp><staffDef n="1" lines="5" clef.shape="G" clef.line="2"/></staffGrp></scoreDef>
<section>
 <measure n="1" xml:id="m1"><staff n="1"><layer n="1">
  <chord xml:id="c1" dur="4"><note xml:id="n1" pname="d" oct="4"/><note xml:id="n2" pname="f" oct="4"/>
   <verse n="1"><syl xml:id="s1" wordpos="i" con="d">Si</syl></verse><verse n="2"><syl xml:id="s2">Son</syl></verse></chord>
  <note xml:id="n3" pname="g" oct="4" dur="4"><verse n="1"><syl wordpos="t">lent</syl></verse><verse n="2"><syl>of</syl></verse></note>
  <note xml:id="n4" pname="b" oct="4" dur="2" accid.ges="f"><verse n="1"><syl>night,</syl></verse><verse n="2"><syl>God,</syl></verse></note>
 </layer></staff></measure>
 <sb/>
 <measure n="2" xml:id="m2"><staff n="1"><layer n="1">
  <note xml:id="n5" pname="c" oct="5" dur="1"><verse n="1"><syl>Glo-</syl></verse></note>
 </layer></staff></measure>
</section></score></mdiv></body></music></mei>
"""

final class MEIScoreTests: XCTestCase {
    func testLinesAndRanges() throws {
        let s = try MEIScore(xml: fixture)
        XCTAssertEqual(s.lines.count, 2)
        XCTAssertEqual(s.measureRange(line: 0), 1...1)
        XCTAssertEqual(s.measureRange(line: 1), 2...2)
        XCTAssertNil(s.measureRange(line: 2))
    }

    func testLyricsJoinSyllablesAndFallBackForRefrain() throws {
        let s = try MEIScore(xml: fixture)
        XCTAssertEqual(s.verseNumbers, [1, 2])
        XCTAssertEqual(s.lyricText(verse: 1, line: 0), "Silent night,")
        XCTAssertEqual(s.lyricText(verse: 2, line: 0), "Son of God,")
        // Line 2 has only verse 1: verse 2 falls back to it (shared refrain).
        XCTAssertFalse(s.hasOwnLyrics(verse: 2, line: 1))
        XCTAssertEqual(s.lyricText(verse: 2, line: 1), "Glo-")
    }

    func testSingleVerseKeepsOnlyThatVerseAsVerseOne() throws {
        let v2 = try MEIScore(xml: fixture).singleVerse(2)
        XCTAssertEqual(v2.verseNumbers, [1])
        XCTAssertEqual(v2.lyricText(verse: 1, line: 0), "Son of God,")
        XCTAssertEqual(v2.lyricText(verse: 1, line: 1), "Glo-", "refrain line keeps verse 1's text")
    }

    func testStepMovesDiatonicallyAcrossOctaves() throws {
        let s = try MEIScore(xml: fixture)
        try s.apply(.step(noteID: "n4", by: 1))   // B4 -> C5
        XCTAssertEqual(s.element(withID: "n4")?.attribute(forName: "pname")?.stringValue, "c")
        XCTAssertEqual(s.element(withID: "n4")?.attribute(forName: "oct")?.stringValue, "5")
        XCTAssertNil(s.element(withID: "n4")?.attribute(forName: "accid.ges"), "stale gestural accidental is dropped")
        try s.apply(.step(noteID: "n4", by: -2))  // C5 -> A4
        XCTAssertEqual(s.element(withID: "n4")?.attribute(forName: "pname")?.stringValue, "a")
        XCTAssertEqual(s.element(withID: "n4")?.attribute(forName: "oct")?.stringValue, "4")
        try s.apply(.step(noteID: "n1", by: -7))  // D4 -> D3
        XCTAssertEqual(s.element(withID: "n1")?.attribute(forName: "oct")?.stringValue, "3")
    }

    func testDurationAndDotGoOnTheChord() throws {
        let s = try MEIScore(xml: fixture)
        try s.apply(.duration(noteID: "n1", dur: 2))
        try s.apply(.toggleDot(noteID: "n2"))
        XCTAssertEqual(s.element(withID: "c1")?.attribute(forName: "dur")?.stringValue, "2")
        XCTAssertEqual(s.element(withID: "c1")?.attribute(forName: "dots")?.stringValue, "1")
        try s.apply(.toggleDot(noteID: "n2"))
        XCTAssertNil(s.element(withID: "c1")?.attribute(forName: "dots"))
    }

    func testToRestDropsChordNoteThenReplacesLoneNote() throws {
        let s = try MEIScore(xml: fixture)
        try s.apply(.toRest(noteID: "n1"))
        XCTAssertNil(s.element(withID: "n1"))
        XCTAssertNotNil(s.element(withID: "c1"), "chord survives with its other note")
        try s.apply(.toRest(noteID: "n3"))
        XCTAssertEqual(s.element(withID: "n3-rest")?.localName, "rest")
        XCTAssertEqual(s.element(withID: "n3-rest")?.attribute(forName: "dur")?.stringValue, "4")
    }

    func testAccidentalAndSyllableEdits() throws {
        let s = try MEIScore(xml: fixture)
        try s.apply(.accidental(noteID: "n3", accid: "s"))
        XCTAssertEqual(s.element(withID: "n3")?.attribute(forName: "accid")?.stringValue, "s")
        try s.apply(.syllable(sylID: "s1", text: "Ho"))
        XCTAssertEqual(s.lyricText(verse: 1, line: 0), "Holent night,")
        XCTAssertThrowsError(try s.apply(.step(noteID: "s1", by: 1)))
    }
}

final class SlideMatcherTests: XCTestCase {
    func matcher() -> SlideMatcher {
        SlideMatcher(table: [
            1: [["silent", "night", "holy", "night"], ["all", "is", "calm", "all", "is", "bright"], ["gloria"]],
            2: [["shepherds", "quake", "at", "the", "sight"], ["glories", "stream", "from", "heaven", "afar"], ["gloria"]],
        ])
    }

    func testMatchesSingleAndMultipleLines() {
        let m = matcher()
        XCTAssertEqual(m.match(slideText: "Silent night, holy night!")?.position, LinePosition(verse: 1, lines: 0...0))
        XCTAssertEqual(m.match(slideText: "Silent night, holy night\nAll is calm, all is bright")?.position,
                       LinePosition(verse: 1, lines: 0...1))
        XCTAssertEqual(m.match(slideText: "Shepherds quake at the sight")?.position.verse, 2)
    }

    func testToleratesWordingAndHyphenation() {
        XCTAssertEqual(matcher().match(slideText: "Glo-ries stream from heav'n afar")?.position, LinePosition(verse: 2, lines: 1...1))
    }

    func testRefrainFollowsPreviousVerse() {
        let m = matcher()
        let after2 = m.match(slideText: "Gloria", previous: LinePosition(verse: 2, lines: 1...1))
        XCTAssertEqual(after2?.position, LinePosition(verse: 2, lines: 2...2))
        let after1 = m.match(slideText: "Gloria", previous: LinePosition(verse: 1, lines: 1...1))
        XCTAssertEqual(after1?.position, LinePosition(verse: 1, lines: 2...2))
    }

    func testRejectsUnrelatedText() {
        XCTAssertNil(matcher().match(slideText: "Welcome to our carols service"))
        XCTAssertNil(matcher().match(slideText: ""))
    }

    func testSongResolver() {
        let songs = [SongInfo(id: "silent-night", title: "Silent Night, Holy Night"), SongInfo(id: "joy", title: "Joy to the World", aliases: ["Joy To The World (Carols)"])]
        XCTAssertEqual(SongResolver.song(forPresentation: "Silent Night", in: songs)?.id, "silent-night")
        XCTAssertEqual(SongResolver.song(forPresentation: "Joy To The World (Carols)", in: songs)?.id, "joy")
        XCTAssertNil(SongResolver.song(forPresentation: "Announcements", in: songs))
    }
}

final class StyleTests: XCTestCase {
    func testHexRoundTrip() {
        XCTAssertEqual(RGBA(hex: "#FF8000")?.hex, "#FF8000")
        XCTAssertEqual(RGBA(hex: "#FF800080")?.hex, "#FF800080")
        XCTAssertNil(RGBA(hex: "nope"))
    }
}
