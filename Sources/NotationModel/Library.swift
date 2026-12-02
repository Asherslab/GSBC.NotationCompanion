import Foundation

/// Song metadata stored next to the score as `song.json`.
public struct SongInfo: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    /// Other names a ProPresenter presentation might use for this song.
    public var aliases: [String]
    /// Where the notation came from (e.g. "DigitalSongsAndHymns slides, OMR + review").
    public var source: String?
    /// Hymnal number for cross-reference (e.g. "Majesty Hymns 219").
    public var hymnal: String?
    /// Transposition applied at render time, as Verovio accepts it ("M2", "-m3", or a key like "D").
    public var transpose: String?
    /// Who approved the notation, and when. Unapproved songs show a warning in the operator UI.
    public var approvedBy: String?
    public var approvedAt: Date?

    public init(id: String, title: String, aliases: [String] = [], source: String? = nil, hymnal: String? = nil) {
        self.id = id; self.title = title; self.aliases = aliases; self.source = source; self.hymnal = hymnal
    }
}

/// A song on disk: `<library>/<id>/song.json` + `score.mei`, with previous versions in `history/`.
public struct Song: Identifiable {
    public var info: SongInfo
    public let score: MEIScore
    public let folder: URL
    public var id: String { info.id }

    public init(info: SongInfo, score: MEIScore, folder: URL) {
        self.info = info; self.score = score; self.folder = folder
    }
}

public final class Library {
    public let root: URL
    private let fm = FileManager.default

    public init(root: URL) throws {
        self.root = root
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
    }

    public static var defaultRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("GSBC.NotationCompanion/Library", isDirectory: true)
    }

    public func songIDs() -> [String] {
        ((try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [])
            .filter { fm.fileExists(atPath: $0.appendingPathComponent("song.json").path) }
            .map { $0.lastPathComponent }
            .sorted()
    }

    public func load(_ id: String) throws -> Song {
        let folder = root.appendingPathComponent(id, isDirectory: true)
        let info = try JSONDecoder.library.decode(SongInfo.self, from: Data(contentsOf: folder.appendingPathComponent("song.json")))
        let score = try MEIScore(contentsOf: folder.appendingPathComponent("score.mei"))
        return Song(info: info, score: score, folder: folder)
    }

    public func loadAll() -> [Song] { songIDs().compactMap { try? load($0) } }

    /// Saves metadata and score. The previous score is kept in `history/` so on-the-day edits can be reviewed or reverted.
    @discardableResult
    public func save(info: SongInfo, score: MEIScore, note: String? = nil) throws -> Song {
        let folder = root.appendingPathComponent(info.id, isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let scoreURL = folder.appendingPathComponent("score.mei")
        if fm.fileExists(atPath: scoreURL.path) {
            let history = folder.appendingPathComponent("history", isDirectory: true)
            try fm.createDirectory(at: history, withIntermediateDirectories: true)
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let suffix = note.map { "-" + Self.slug($0).prefix(40) } ?? ""
            try fm.copyItem(at: scoreURL, to: history.appendingPathComponent("\(stamp)\(suffix).mei"))
        }
        try Data(score.xmlString.utf8).write(to: scoreURL, options: .atomic)
        try JSONEncoder.library.encode(info).write(to: folder.appendingPathComponent("song.json"), options: .atomic)
        return Song(info: info, score: score, folder: folder)
    }

    public func history(of id: String) -> [URL] {
        let h = root.appendingPathComponent(id).appendingPathComponent("history")
        return ((try? fm.contentsOfDirectory(at: h, includingPropertiesForKeys: nil)) ?? []).sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    public static func slug(_ s: String) -> String {
        let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .init(identifier: "en"))
        let parts = folded.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        return parts.joined(separator: "-")
    }
}

extension JSONEncoder {
    static var library: JSONEncoder {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]; e.dateEncodingStrategy = .iso8601; return e
    }
}

extension JSONDecoder {
    static var library: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }
}
