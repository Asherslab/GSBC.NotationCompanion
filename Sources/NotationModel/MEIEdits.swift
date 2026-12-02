import Foundation

/// The small, on-the-day edits the built-in editor allows. Anything structural (bars, voices,
/// beams) belongs in MuseScore, which opens and saves the same MEI file.
public enum MEIEdit: Equatable, Sendable {
    /// Move a note by diatonic steps (+1 = up one line/space). ±7 = octave.
    case step(noteID: String, by: Int)
    /// Written accidental: "s", "f", "n", or nil to remove.
    case accidental(noteID: String, accid: String?)
    /// Duration: 1 = whole, 2 = half, 4 = quarter, 8, 16, 32. Applies to the note's chord if it has one.
    case duration(noteID: String, dur: Int)
    /// Toggle a single augmentation dot.
    case toggleDot(noteID: String)
    /// Replace a note with a rest (or drop it from a chord).
    case toRest(noteID: String)
    /// Replace a syllable's text.
    case syllable(sylID: String, text: String)
}

public enum MEIEditError: Error, Equatable {
    case notFound(String)
    case notANote(String)
    case invalid(String)
}

extension MEIScore {
    private static let steps = ["c", "d", "e", "f", "g", "a", "b"]

    public func apply(_ edit: MEIEdit) throws {
        switch edit {
        case let .step(id, by):
            let note = try note(id)
            guard let pname = Self.attr(note, "pname"), let i = Self.steps.firstIndex(of: pname),
                  let oct = Self.attr(note, "oct").flatMap(Int.init) else { throw MEIEditError.invalid("note has no pitch") }
            let absolute = oct * 7 + i + by
            Self.setAttr(note, "pname", Self.steps[((absolute % 7) + 7) % 7])
            Self.setAttr(note, "oct", String(Int((Double(absolute) / 7).rounded(.down))))
            // The key signature applies again at the new pitch; a stale gestural accidental would not.
            Self.setAttr(note, "accid.ges", nil)
            Self.setAttr(note, "pnum", nil)

        case let .accidental(id, accid):
            let note = try note(id)
            for a in Self.children(note, named: "accid") { note.removeChild(at: a.index) }
            Self.setAttr(note, "accid", accid)
            Self.setAttr(note, "accid.ges", nil)

        case let .duration(id, dur):
            guard [1, 2, 4, 8, 16, 32].contains(dur) else { throw MEIEditError.invalid("duration \(dur)") }
            let target = try durationCarrier(id)
            Self.setAttr(target, "dur", String(dur))
            if let note = element(withID: id), note !== target { Self.setAttr(note, "dur", nil) }

        case let .toggleDot(id):
            let target = try durationCarrier(id)
            let dots = Self.attr(target, "dots").flatMap(Int.init) ?? 0
            Self.setAttr(target, "dots", dots > 0 ? nil : "1")

        case let .toRest(id):
            let note = try note(id)
            if let chord = note.parent as? XMLElement, chord.localName == "chord" {
                let notes = Self.children(chord, named: "note")
                if notes.count > 1 { chord.removeChild(at: note.index); return }
                try replaceWithRest(chord)
            } else {
                try replaceWithRest(note)
            }

        case let .syllable(id, text):
            guard let syl = element(withID: id), syl.localName == "syl" else { throw MEIEditError.notFound(id) }
            syl.stringValue = text
        }
    }

    private func note(_ id: String) throws -> XMLElement {
        guard let e = element(withID: id) else { throw MEIEditError.notFound(id) }
        guard e.localName == "note" else { throw MEIEditError.notANote(id) }
        return e
    }

    /// Durations live on the chord when a note is part of one.
    private func durationCarrier(_ id: String) throws -> XMLElement {
        let n = try note(id)
        if let chord = n.parent as? XMLElement, chord.localName == "chord" { return chord }
        return n
    }

    private func replaceWithRest(_ e: XMLElement) throws {
        guard let parent = e.parent as? XMLElement else { throw MEIEditError.invalid("no parent") }
        let rest = XMLElement(name: "rest")
        let durSource = e.localName == "note" ? (Self.attr(e, "dur") != nil ? e : (e.parent as? XMLElement) ?? e) : e
        Self.setAttr(rest, "dur", Self.attr(durSource, "dur") ?? Self.attr(e, "dur"))
        Self.setAttr(rest, "dots", Self.attr(durSource, "dots"))
        if let id = Self.xmlID(e) { Self.setAttr(rest, "xml:id", id + "-rest") }
        // Keep lyrics attached to the element if any? Lyrics on a rest are meaningless: drop them.
        parent.replaceChild(at: e.index, with: rest)
    }
}
